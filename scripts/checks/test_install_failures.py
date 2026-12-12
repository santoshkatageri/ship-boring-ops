"""An installer must propagate a failed download even when the receiving shell exits 0."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest

import yaml


class InstallerFailures(unittest.TestCase):
    def test_server_and_agent_propagate_download_failure(self):
        root = Path(__file__).resolve().parents[2]
        with tempfile.TemporaryDirectory() as scratch:
            directory = Path(scratch)
            for name, script in {
                "curl": "#!/bin/sh\nexit 22\n",
                "sh": "#!/bin/sh\n/bin/cat >/dev/null\nexit 0\n",
                "timeout": "#!/bin/sh\nshift\nexec \"$@\"\n",
            }.items():
                path = directory / name
                path.write_text(script)
                path.chmod(0o755)
            env = {**os.environ, "PATH": scratch + os.pathsep + os.environ["PATH"]}
            for role in ["k3s-server", "k3s-agent"]:
                with self.subTest(role=role):
                    tasks = yaml.safe_load((root / f"ansible/roles/{role}/tasks/main.yml").read_text())
                    task = next(item for item in tasks if item["name"].startswith("Install k3s"))
                    command = task["ansible.builtin.shell"].replace("{{ k3s_install_env }}", "INSTALL_K3S_CHANNEL=stable")
                    result = subprocess.run(["/bin/bash", "-c", command], env=env, check=False,
                                            capture_output=True, text=True)
                    self.assertEqual(result.returncode, 22)


if __name__ == "__main__":
    unittest.main()
