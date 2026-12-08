#!/usr/bin/env python3
"""Publish the shared API over SSH; target settings live in the ignored .env file."""

from __future__ import annotations

import base64
import argparse
import json
import os
import posixpath
import re
import shlex
import subprocess
import sys
from pathlib import Path

DIRECTORY = Path(__file__).resolve().parent
CONFIG_FILE = DIRECTORY / ".env"
SERVICE_FILES = (
    "local_service_common.py",
    "local_service_mail.py",
    "local_service_market.py",
    "local_service_battle.py",
    "local_service_island.py",
    "local_service_cash.py",
    "local_service.py",
    "local_server.py",
)


def load_config(path: Path = CONFIG_FILE, environ: dict[str, str] | None = None) -> dict:
    values: dict[str, str] = {}
    if path.is_file():
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            if "=" not in line:
                raise ValueError(f"{path}:{number}: expected KEY=value")
            key, value = line.split("=", 1)
            values[key.strip()] = value.strip().strip("\"'")
    if environ is None:
        environ = os.environ
    values.update(environ)
    target = values.get("BM_API_SSH", "")
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_.-]*@[A-Za-z0-9][A-Za-z0-9.-]*", target):
        raise ValueError("BM_API_SSH must be user@hostname or user@IPv4-address")

    def port(key: str, default: str) -> int:
        raw = values.get(key, default)
        if not re.fullmatch(r"[0-9]+", raw) or not 1 <= int(raw) <= 65535:
            raise ValueError(f"{key} must be a port between 1 and 65535")
        return int(raw)

    def remote_path(key: str, default: str) -> str:
        value = values.get(key, default)
        if not re.fullmatch(r"/[A-Za-z0-9_./-]+", value) or \
                posixpath.normpath(value) != value or value == "/":
            raise ValueError(f"{key} must be a normalized absolute Linux path")
        return value

    install = remote_path("BM_API_INSTALL_DIR", "/opt/battlemonster-service")
    data = remote_path("BM_API_DATA_DIR", "/var/lib/battlemonster-service")
    if install == data or install.startswith(data + "/") or data.startswith(install + "/"):
        raise ValueError("installation and data directories must be separate")
    return {"target": target, "ssh_port": port("BM_API_SSH_PORT", "22"),
            "port": port("BM_API_PORT", "18765"), "install_dir": install, "data_dir": data}


def deploy(config: dict) -> None:
    sources = {}
    for filename in SERVICE_FILES:
        source = (DIRECTORY / filename).read_bytes()
        compile(source, filename, "exec")
        sources[filename] = base64.b64encode(source).decode("ascii")
    remote = (DIRECTORY / "deploy_remote.py").read_text(encoding="utf-8")
    payload = json.dumps({**config, "sources": sources}).encode()
    command = "python3 -c " + shlex.quote(remote)
    subprocess.run(
        ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes",
         "-o", "ConnectTimeout=10", "-p", str(config["ssh_port"]), config["target"], command],
        input=payload, check=True, timeout=300,
    )


def main() -> int:
    argparse.ArgumentParser(description="Publish the shared API using tools/local_service/.env").parse_args()
    try:
        config = load_config()
        print(f"Deploying API to {config['target']} (SSH {config['ssh_port']}, "
              f"loopback API {config['port']})", flush=True)
        deploy(config)
    except (OSError, ValueError, SyntaxError, subprocess.SubprocessError) as error:
        print(f"Deployment failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
