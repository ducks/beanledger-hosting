import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("update_release", Path(__file__).parents[1] / "scripts/update-release.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

class ReleaseTests(unittest.TestCase):
    def test_success_pins_exact_release(self):
        with tempfile.TemporaryDirectory() as directory:
            release = {"tagName": "v2026.11.28.0", "isDraft": False, "isPrerelease": False,
                       "assets": [{"name": "beanledger.tar.gz", "url":
                       "https://github.com/ducks/beanledger/releases/download/v2026.11.28.0/beanledger.tar.gz"}]}
            with patch.object(module, "ROOT", Path(directory)), patch("sys.argv", ["update-release"]), patch.object(
                module, "run", side_effect=[json.dumps(release), "0" * 52, "sha256-fixture"]
            ):
                module.main()
            self.assertEqual(json.loads((Path(directory) / "release.json").read_text())["version"], "v2026.11.28.0")

    def test_failure_preserves_pin(self):
        with tempfile.TemporaryDirectory() as directory:
            pin = Path(directory) / "release.json"
            pin.write_text("original")
            with patch.object(module, "ROOT", Path(directory)), patch("sys.argv", ["update-release"]), patch.object(
                module, "run", side_effect=subprocess.CalledProcessError(1, "gh")
            ):
                with self.assertRaises(subprocess.CalledProcessError):
                    module.main()
            self.assertEqual(pin.read_text(), "original")

    def test_invalid_version_never_runs_command(self):
        with patch("sys.argv", ["update-release", "--version", "../bad"]), patch.object(module, "run") as run:
            with self.assertRaises(SystemExit):
                module.main()
            run.assert_not_called()

if __name__ == "__main__":
    unittest.main()
