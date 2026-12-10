import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'aimbot_connection.py'
spec = importlib.util.spec_from_file_location('connection', SCRIPT)
connection = importlib.util.module_from_spec(spec)
spec.loader.exec_module(connection)


class ConnectionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="aimbot 'paths' ")
        self.root = Path(self.temp.name)
        self.program = self.root / 'program.py'
        self.program.write_text('print("ready")\n')
        self.config = self.root / 'custom.yaml'
        self.config.write_text('auto_fire: false\n')
        self.settings = dict(connection.DEFAULTS, project_dir=str(self.root), program='program.py',
                             config='custom.yaml', build_command='')
        self.path = self.root / 'connection.json'

    def tearDown(self):
        self.temp.cleanup()

    def save(self):
        self.path.write_text(json.dumps(self.settings))

    def test_paths_resolve_against_selected_project(self):
        self.save()
        _, repo, program, config = connection.load(self.path)
        self.assertEqual(repo, self.root)
        self.assertEqual(program, self.program)
        self.assertEqual(config, self.config)
        connection.validate_program(program)

    def test_missing_folder_config_and_wrong_types_have_clear_errors(self):
        for key, value in [('project_dir', '/not-an-aimbot-folder'), ('config', 'missing.yaml'), ('program', 5), ('debug_draw', 'yes')]:
            with self.subTest(key=key):
                original = self.settings[key]
                self.settings[key] = value
                self.save()
                with self.assertRaises(ValueError):
                    connection.load(self.path)
                self.settings[key] = original

    def test_native_program_needs_execute_permission(self):
        native = self.root / 'client'
        native.write_text('client')
        with self.assertRaisesRegex(ValueError, 'chmod'):
            connection.validate_program(native)

    def test_optional_configuration(self):
        self.settings['config'] = ''
        self.save()
        self.assertIsNone(connection.load(self.path)[3])

    def run_build(self, command):
        self.settings['build_command'] = command
        self.save()
        status = self.root / 'build-status.json'
        result = subprocess.run([sys.executable, str(SCRIPT), '--settings', str(self.path),
                                 '--status-file', str(status)], capture_output=True, text=True)
        return result, json.loads(status.read_text()), status.with_suffix('.log')

    def test_build_runs_in_selected_folder_and_failed_build_keeps_diagnostics(self):
        result, status, log = self.run_build('test "$PWD" = "$JNU_REPO" && printf build-ready')
        self.assertEqual(result.returncode, 0)
        self.assertEqual(status['phase'], 'done')
        self.assertEqual(log.read_text(), 'build-ready')
        result, status, log = self.run_build('echo compiler-failed; exit 7')
        self.assertEqual(result.returncode, 1)
        self.assertEqual(status['phase'], 'failed')
        self.assertIn('7', status['message'])
        self.assertIn('compiler-failed', log.read_text())

    def test_missing_binary_is_not_reported_ready(self):
        self.settings['program'] = 'missing-client'
        self.save()
        result = subprocess.run([sys.executable, str(SCRIPT), '--settings', str(self.path), '--check'],
                                capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)


if __name__ == '__main__':
    unittest.main()
