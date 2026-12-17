import base64
import importlib
import json
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

import deploy

if sys.platform == "win32":
    with mock.patch.dict(sys.modules, {"fcntl": types.SimpleNamespace(LOCK_EX=2, LOCK_NB=4,
                                                                      flock=lambda *_: None),
                                      "grp": types.SimpleNamespace(),
                                      "pwd": types.SimpleNamespace()}):
        remote = importlib.import_module("deploy_remote")
else:
    import deploy_remote as remote


def encoded_sources():
    return {filename: base64.b64encode(b"print('new')").decode()
            for filename in remote.SOURCE_FILES}


class ConfigTests(unittest.TestCase):
    def test_cli_preserves_configuration_exception(self):
        with mock.patch.object(sys, "argv", ["deploy.py"]), \
                mock.patch.object(deploy, "load_config", side_effect=ValueError("invalid origin")):
            with self.assertRaisesRegex(ValueError, "invalid origin"):
                deploy.main()

    def test_config_uses_ignored_file_and_environment_override(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / ".env"
            path.write_text("BM_API_SSH=root@example.com\nBM_API_PORT=12345\n", encoding="utf-8")
            config = deploy.load_config(path, {"BM_API_SSH_PORT": "2222", "BM_API_PORT": "18765"})
            self.assertEqual((config["target"], config["ssh_port"], config["port"]),
                             ("root@example.com", 2222, 18765))

    def test_legacy_config_fallback_and_new_config_precedence(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            current, legacy = root / "new.env", root / "old.env"
            legacy.write_text("BM_API_SSH=root@old.example.com\n", encoding="utf-8")
            with mock.patch.object(deploy, "CONFIG_FILE", current), \
                    mock.patch.object(deploy, "LEGACY_CONFIG_FILE", legacy):
                self.assertEqual(deploy.load_config(current, {})["target"], "root@old.example.com")
                current.write_text("BM_API_SSH=root@new.example.com\n", encoding="utf-8")
                self.assertEqual(deploy.load_config(current, {})["target"], "root@new.example.com")

    @mock.patch.dict("os.environ", {"BM_API_SSH": "root@example.com"}, clear=True)
    def test_config_defaults_to_process_environment(self):
        config = deploy.load_config(Path("missing-config"))
        self.assertEqual(config["target"], "root@example.com")
        with self.assertRaises(ValueError):
            deploy.load_config(Path("missing-config"), {})

    def test_invalid_targets_ports_and_overlapping_directories_are_rejected(self):
        for values in (
            {"BM_API_SSH": "-oProxyCommand=bad"},
            {"BM_API_SSH": "root@example.com", "BM_API_PORT": "0"},
            {"BM_API_SSH": "root@example.com", "BM_API_DATA_DIR": "/opt/battlemonster-service/data"},
        ):
            with self.subTest(values=values), self.assertRaises(ValueError):
                deploy.load_config(Path("missing-config"), values)

    @mock.patch("deploy.subprocess.run")
    def test_ssh_receives_all_sources_without_shell_and_verifies_host_key(self, run):
        config = deploy.load_config(Path("missing-config"), {"BM_API_SSH": "root@example.com"})
        deploy.deploy(config)
        args, kwargs = run.call_args
        self.assertIn("StrictHostKeyChecking=yes", args[0])
        self.assertEqual(args[0][-2], "root@example.com")
        payload = json.loads(kwargs["input"])
        sources = payload["sources"]
        self.assertEqual(set(sources), set(deploy.SERVICE_FILES))
        self.assertIn(b"class Service", base64.b64decode(sources["service.py"]))
        self.assertTrue(kwargs["check"])


class RemoteDeploymentTests(unittest.TestCase):
    def test_remote_cli_preserves_input_exception(self):
        with mock.patch.object(remote.json, "load", side_effect=ValueError("invalid payload")):
            with self.assertRaisesRegex(ValueError, "invalid payload"):
                remote.main()

    def test_deploy_preserves_rollback_exception_chain(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target = root / "server.py"
            target.write_bytes(b"old version")
            config = {"sources": encoded_sources(), "port": 18765,
                      "install_dir": "/opt/example", "data_dir": "/var/lib/example"}
            with mock.patch.object(remote, "LOCK", root / "lock"), \
                    mock.patch.object(remote, "PYTHON", sys.executable), \
                    mock.patch.object(remote.os, "geteuid", return_value=0, create=True), \
                    mock.patch.object(remote.os, "fchmod", create=True), \
                    mock.patch.object(remote.subprocess, "run"), \
                    mock.patch.object(remote, "systemctl", return_value="active"), \
                    mock.patch.object(remote, "verify_existing", return_value="server.py"), \
                    mock.patch.object(remote, "prepare_directories", return_value=target), \
                    mock.patch.object(remote, "health", return_value="a" * 32), \
                    mock.patch.object(remote, "wait_for_health", side_effect=[
                        RuntimeError("new failure"), RuntimeError("restore failure")]):
                with self.assertRaisesRegex(RuntimeError, "rollback failed") as error:
                    remote.deploy(config)
                self.assertEqual(str(error.exception.__cause__), "restore failure")
                self.assertEqual(str(error.exception.__cause__.__context__), "new failure")

    def test_existing_unit_must_match_configured_port_and_paths(self):
        config = {"port": 18765, "install_dir": "/opt/example", "data_dir": "/var/lib/example"}
        properties = {
            "LoadState": "loaded", "FragmentPath": str(remote.UNIT),
            "User": remote.SERVICE, "Group": remote.SERVICE,
            "ExecStart": "{ argv[]=/usr/bin/python3 -u /opt/example/server.py "
                         "--host 127.0.0.1 --port 18765 --data-dir /var/lib/example --shared ; }",
        }
        with mock.patch.object(remote, "systemctl", side_effect=lambda *args: properties[args[3]]):
            self.assertEqual(remote.verify_existing(config), "server.py")
            properties["ExecStart"] = properties["ExecStart"].replace("server.py", "local_server.py")
            self.assertEqual(remote.verify_existing(config), "local_server.py")
            config["port"] = 18766
            with self.assertRaisesRegex(RuntimeError, "does not match"):
                remote.verify_existing(config)

    def test_existing_service_success_and_failed_health_restore_code(self):
        for should_fail in (False, True):
            with self.subTest(failed=should_fail), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                target = root / "server.py"
                target.write_bytes(b"old version")
                common = root / "service_common.py"
                common.write_bytes(b"old common")
                service_id = "a" * 32
                calls = []

                def systemctl(*args):
                    calls.append(args)
                    if args == ("show", remote.SERVICE, "-p", "LoadState", "--value"):
                        return "loaded"
                    if args == ("show", remote.SERVICE, "-p", "ActiveState", "--value"):
                        return "active"
                    return "active"

                config = {"sources": encoded_sources(), "port": 18765, "install_dir": "/opt/example",
                          "data_dir": "/var/lib/example"}
                checks = [None]
                if should_fail:
                    checks = [RuntimeError("new version failed"), None]
                with mock.patch.object(remote, "LOCK", root / "lock"), \
                        mock.patch.object(remote, "PYTHON", sys.executable), \
                        mock.patch.object(remote.os, "geteuid", return_value=0, create=True), \
                        mock.patch.object(remote.os, "fchmod", create=True), \
                        mock.patch.object(remote.subprocess, "run"), \
                        mock.patch.object(remote, "systemctl", side_effect=systemctl), \
                        mock.patch.object(remote, "verify_existing", return_value="server.py"), \
                        mock.patch.object(remote, "prepare_directories", return_value=target), \
                        mock.patch.object(remote, "health", return_value=service_id), \
                        mock.patch.object(remote, "wait_for_health", side_effect=checks) as check:
                    if should_fail:
                        with self.assertRaisesRegex(RuntimeError, "rolled back"):
                            remote.deploy(config)
                        self.assertEqual(target.read_bytes(), b"old version")
                        self.assertEqual(common.read_bytes(), b"old common")
                        self.assertFalse((root / "service_mail.py").exists())
                        self.assertEqual(calls.count(("restart", remote.SERVICE)), 2)
                    else:
                        remote.deploy(config)
                        self.assertEqual(target.read_bytes(), b"print('new')")
                        self.assertEqual(common.read_bytes(), b"print('new')")
                    check.assert_called_with(18765, service_id)

    def test_legacy_unit_launcher_and_rollback(self):
        for fail in (False, True):
            with self.subTest(fail=fail), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                legacy = root / remote.LEGACY_ENTRY
                legacy.write_bytes(b"old legacy server")
                target = root / "server.py"
                config = {"sources": encoded_sources(), "port": 18765,
                          "install_dir": "/opt/example", "data_dir": "/var/lib/example"}
                checks = [None]
                if fail:
                    checks = [RuntimeError("new failed"), None]
                with mock.patch.object(remote, "LOCK", root / "lock"), \
                        mock.patch.object(remote, "PYTHON", sys.executable), \
                        mock.patch.object(remote.os, "geteuid", return_value=0, create=True), \
                        mock.patch.object(remote.os, "fchmod", create=True), \
                        mock.patch.object(remote.subprocess, "run"), \
                        mock.patch.object(remote, "systemctl", return_value="active"), \
                        mock.patch.object(remote, "verify_existing", return_value=remote.LEGACY_ENTRY), \
                        mock.patch.object(remote, "prepare_directories", return_value=target), \
                        mock.patch.object(remote, "health", return_value="a" * 32), \
                        mock.patch.object(remote, "wait_for_health", side_effect=checks):
                    if fail:
                        with self.assertRaisesRegex(RuntimeError, "rolled back"):
                            remote.deploy(config)
                        self.assertEqual(legacy.read_bytes(), b"old legacy server")
                        self.assertFalse(target.exists())
                    else:
                        remote.deploy(config)
                        self.assertEqual(legacy.read_bytes(), remote.LEGACY_LAUNCHER)
                        self.assertTrue(target.is_file())

    def test_first_deployment_creates_unit_and_enables_service(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target = root / "server.py"
            config = {"sources": encoded_sources(), "port": 18765,
                      "install_dir": "/opt/example", "data_dir": "/var/lib/example"}
            with mock.patch.object(remote, "LOCK", root / "lock"), \
                    mock.patch.object(remote, "UNIT", root / "service.unit"), \
                    mock.patch.object(remote, "PYTHON", sys.executable), \
                    mock.patch.object(remote.os, "geteuid", return_value=0, create=True), \
                    mock.patch.object(remote.os, "fchmod", create=True), \
                    mock.patch.object(remote.subprocess, "run"), \
                    mock.patch.object(remote, "systemctl", return_value="not-found") as systemctl, \
                    mock.patch.object(remote, "prepare_directories", return_value=target), \
                    mock.patch.object(remote, "wait_for_health"):
                remote.deploy(config)
                self.assertIn("--shared", remote.UNIT.read_text(encoding="utf-8"))
                self.assertEqual(target.read_bytes(), b"print('new')")
                self.assertTrue((root / "service_mail.py").is_file())
                systemctl.assert_any_call("enable", remote.SERVICE)


if __name__ == "__main__":
    unittest.main()
