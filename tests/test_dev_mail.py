from pathlib import Path
import runpy
import unittest
from unittest.mock import patch

mail = runpy.run_path(str(Path(__file__).resolve().parents[1] / 'scripts/install-dev-mail.py'))


class DevMailTest(unittest.TestCase):
    def test_password_goes_only_to_stdin(self):
        password = 'secret-"$%\\value'
        settings = mail['render']('test@example.org', 'sample', password)
        self.assertIn('SMTP_PASSWORD="secret-\\"$%\\\\value"', settings)
        self.assertNotIn('SMTP_URL=', settings)
        with patch('subprocess.run') as run:
            mail['install'](settings)
            self.assertNotIn('secret-', str(run.call_args.args))
            self.assertEqual(run.call_args.kwargs['input'], settings)

    def test_rejects_empty_or_multiline_settings(self):
        for bad in ['', 'a\nORIGIN=other', 'x\r', 'x\0']:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                mail['render']('test@example.org', 'user', bad)
