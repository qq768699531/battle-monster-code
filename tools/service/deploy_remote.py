"""Remote half of deploy.py, executed as root over SSH; never edits service data."""

from __future__ import annotations

import base64
import fcntl
import grp
import json
import os
import pwd
import re
import shlex
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

SERVICE = "battlemonster-service"
UNIT = Path("/etc/systemd/system") / f"{SERVICE}.service"
LOCK = Path("/run/lock") / f"{SERVICE}-deploy.lock"
PYTHON = "/usr/bin/python3"
SOURCE_FILES = (
    "service_common.py",
    "service_mail.py",
    "service_market.py",
    "service_battle.py",
    "service_island.py",
    "service_cash.py",
    "service_cloud.py",
    "service.py",
    "server.py",
)
# The existing unit may still execute this historical path. Keep it as a
# launcher rather than rewriting the administrator's unit.
LEGACY_ENTRY = "local_server.py"
LEGACY_LAUNCHER = b"from server import main\n\nif __name__ == '__main__':\n    main()\n"


def systemctl(*args: str) -> str:
    try:
        return subprocess.run(["systemctl", *args], check=True, capture_output=True,
                              text=True, timeout=30).stdout.strip()
    except subprocess.CalledProcessError as error:
        raise RuntimeError(f"systemctl {' '.join(args)}: {error.stderr.strip()}") from error


def health(port: int) -> str:
    with urllib.request.urlopen(f"http://127.0.0.1:{port}/api/v1/health", timeout=2) as response:
        result = json.load(response)
    service_id = result.get("service_id")
    if response.status != 200 or result.get("battle_encounters") is not True or \
            not isinstance(service_id, str) or not re.fullmatch(r"[0-9a-f]{32}", service_id):
        raise RuntimeError("API health response is invalid")
    return service_id


def wait_for_health(port: int, expected: str | None) -> None:
    deadline = time.monotonic() + 15
    while True:
        try:
            service_id = health(port)
            if expected is not None and service_id != expected:
                raise ValueError("service ID changed; refusing to accept a different data store")
            if systemctl("is-active", SERVICE) != "active":
                raise RuntimeError("service is not active")
            return
        except (OSError, RuntimeError) as error:
            if time.monotonic() >= deadline:
                raise RuntimeError(f"health check failed: {error}") from error
            time.sleep(0.5)


def replace_file(path: Path, contents: bytes, mode: int = 0o644) -> None:
    descriptor, temporary = tempfile.mkstemp(prefix=".deploy-", dir=path.parent)
    try:
        with os.fdopen(descriptor, "wb") as stream:
            os.fchmod(stream.fileno(), mode)
            stream.write(contents)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def verify_existing(config: dict) -> str:
    properties = {}
    for key in ("LoadState", "FragmentPath", "User", "Group", "ExecStart"):
        properties[key] = systemctl("show", SERVICE, "-p", key, "--value")
    expected_tail = ["--host", "127.0.0.1", "--port", str(config["port"]),
                     "--data-dir", config["data_dir"], "--shared"]
    match = re.search(r"argv\[\]=(.*?)\s*;", properties["ExecStart"])
    argv = []
    if match:
        argv = shlex.split(match.group(1))
    entry = ""
    if len(argv) >= 3:
        entry = Path(argv[2]).name
    if properties["LoadState"] != "loaded" or properties["FragmentPath"] != str(UNIT) or \
            properties["User"] != SERVICE or properties["Group"] != SERVICE or \
            entry not in ("server.py", LEGACY_ENTRY) or \
            argv != [PYTHON, "-u", f"{config['install_dir']}/{entry}", *expected_tail]:
        raise RuntimeError("existing systemd unit does not match the deployment configuration")
    return entry


def create_unit(config: dict) -> None:
    unit = f"""[Unit]
Description=Battle Monster shared compatibility service
After=network.target

[Service]
Type=simple
User={SERVICE}
Group={SERVICE}
ExecStart={PYTHON} -u {config['install_dir']}/server.py --host 127.0.0.1 --port {config['port']} --data-dir {config['data_dir']} --shared
Restart=on-failure
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths={config['data_dir']}
UMask=0077

[Install]
WantedBy=multi-user.target
"""
    with UNIT.open("x", encoding="utf-8") as file:
        try:
            os.fchmod(file.fileno(), 0o644)
            file.write(unit)
        except OSError:
            UNIT.unlink()
            raise


def prepare_directories(config: dict) -> Path:
    try:
        group = grp.getgrnam(SERVICE)
    except KeyError:
        subprocess.run(["groupadd", "--system", SERVICE], check=True, timeout=30)
        group = grp.getgrnam(SERVICE)
    try:
        account = pwd.getpwnam(SERVICE)
    except KeyError:
        subprocess.run(["useradd", "--system", "--no-create-home", "--shell",
                        "/usr/sbin/nologin", "--gid", SERVICE, SERVICE], check=True, timeout=30)
        account = pwd.getpwnam(SERVICE)
    if account.pw_uid == 0 or group.gr_gid == 0:
        raise RuntimeError("the service account and group must not be root")
    install, data = Path(config["install_dir"]), Path(config["data_dir"])
    for directory in (install, data):
        if directory.is_symlink():
            raise RuntimeError(f"directory must not be a symlink: {directory}")
    install.mkdir(parents=True, exist_ok=True)
    if not data.exists():
        data.mkdir(parents=True, mode=0o700)
        os.chown(data, account.pw_uid, group.gr_gid)
    elif data.stat().st_uid != account.pw_uid:
        raise RuntimeError(f"existing data directory is not owned by {SERVICE}: {data}")
    return install / "server.py"


def restore_files(targets: dict, previous: dict) -> None:
    for filename in reversed(tuple(targets)):
        path = targets[filename]
        old_file = previous[filename]
        if old_file is None:
            path.unlink(missing_ok=True)
        else:
            replace_file(path, old_file[0], old_file[1])


def deploy(config: dict) -> None:
    if os.geteuid() != 0:
        raise RuntimeError("SSH must connect as root")
    if sys.version_info < (3, 10) or not Path(PYTHON).is_file():
        raise RuntimeError("the server requires Python 3.10+ at /usr/bin/python3")
    subprocess.run([PYTHON, "-c", "import sys; assert sys.version_info >= (3, 10)"],
                   check=True, timeout=10)
    encoded_sources = config.get("sources")
    if not isinstance(encoded_sources, dict) or set(encoded_sources) != set(SOURCE_FILES):
        raise RuntimeError("deployment payload does not contain the complete service module set")
    sources = {}
    for filename in SOURCE_FILES:
        source = base64.b64decode(encoded_sources[filename], validate=True)
        compile(source, filename, "exec")
        sources[filename] = source
    with LOCK.open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        state = systemctl("show", SERVICE, "-p", "LoadState", "--value")
        existing = state != "not-found"
        entry = "server.py"
        if existing:
            entry = verify_existing(config)
        elif UNIT.exists() or UNIT.is_symlink():
            raise RuntimeError(f"unloaded unit already exists: {UNIT}")
        old_service_id = None
        was_active = existing and systemctl("show", SERVICE, "-p", "ActiveState", "--value") == "active"
        if was_active:
            old_service_id = health(config["port"])
        target = prepare_directories(config)
        if entry == LEGACY_ENTRY:
            sources[LEGACY_ENTRY] = LEGACY_LAUNCHER
        targets = {filename: target.with_name(filename) for filename in sources}
        previous = {}
        for filename, path in targets.items():
            if path.is_symlink() or (path.exists() and not path.is_file()):
                raise RuntimeError(f"invalid installation file: {path}")
            previous[filename] = None
            if path.exists():
                previous[filename] = (path.read_bytes(), path.stat().st_mode & 0o777)
        if not existing and any(value is not None for value in previous.values()):
            raise RuntimeError(f"refusing to overwrite an unmanaged installation: {target.parent}")
        if was_active and previous[entry] is None:
            raise RuntimeError(f"active service has no installation file: {targets[entry]}")
        created_unit = False
        try:
            for filename in targets:
                replace_file(targets[filename], sources[filename])
            if not existing:
                create_unit(config)
                created_unit = True
                systemctl("daemon-reload")
                systemctl("enable", SERVICE)
            systemctl("restart", SERVICE)
            wait_for_health(config["port"], old_service_id)
        except Exception as error:
            try:
                restore_files(targets, previous)
                if was_active and previous[entry] is not None:
                    systemctl("restart", SERVICE)
                    wait_for_health(config["port"], old_service_id)
                elif existing:
                    systemctl("stop", SERVICE)
                elif created_unit:
                    systemctl("disable", "--now", SERVICE)
                    UNIT.unlink()
                    systemctl("daemon-reload")
            except Exception as rollback_error:
                raise RuntimeError(
                    f"deployment failed: {error}; rollback failed: {rollback_error}"
                ) from rollback_error
            raise RuntimeError(f"deployment failed and code was rolled back: {error}") from error
    print(f"API deployed and healthy on 127.0.0.1:{config['port']}; data preserved.")


def main() -> None:
    deploy(json.load(sys.stdin))


if __name__ == "__main__":
    main()
