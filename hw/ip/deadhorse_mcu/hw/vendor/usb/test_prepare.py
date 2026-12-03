import hashlib
import importlib.util
import json
import shutil
import tempfile
import unittest
from pathlib import Path


MODULE = Path(__file__).with_name('prepare.py')
SPEC = importlib.util.spec_from_file_location('usb_prepare', MODULE)
PREPARE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PREPARE)
ROOT = Path(__file__).resolve().parents[3]


class UsbPrepareContractTest(unittest.TestCase):
    def setUp(self):
        # Keep the isolated checkout below the real repository so git apply
        # exercises the same repository-parent behavior as production use.
        test_root = PREPARE.ROOT / 'build' / 'usb-prepare-tests'
        test_root.mkdir(parents=True, exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(dir=test_root)
        self.here = Path(self.temp.name) / 'vendor'
        shutil.copytree(MODULE.parent, self.here)
        self.old_here = PREPARE.HERE
        self.old_root = PREPARE.ROOT
        PREPARE.HERE = self.here
        PREPARE.ROOT = Path(self.temp.name)
        self.lock = json.loads((self.here / 'usb.lock.json').read_text())

    def tearDown(self):
        PREPARE.HERE = self.old_here
        PREPARE.ROOT = self.old_root
        self.temp.cleanup()

    def run_prepare(self):
        return PREPARE.prepare('build/vendor/usb')

    def test_license_lf_and_crlf_both_validate(self):
        license_path = self.here / 'LICENSE'
        lf = license_path.read_bytes().replace(b'\r\n', b'\n')
        crlf = lf.replace(b'\n', b'\r\n')
        for data in (lf, crlf):
            license_path.write_bytes(data)
            PREPARE.validate_canonical(
                license_path, self.lock['license_sha256'],
                'USB license mismatch after LF normalization')
        self.assertEqual(
            hashlib.sha256(lf).hexdigest(),
            self.lock['license_sha256'])

    def test_corrupted_license_is_rejected(self):
        license_path = self.here / 'LICENSE'
        license_path.write_bytes(license_path.read_bytes() + b'\nCORRUPTED\n')
        with self.assertRaisesRegex(ValueError, 'USB license mismatch'):
            self.run_prepare()

    def test_corrupted_source_is_rejected(self):
        name = next(iter(self.lock['files']))
        path = self.here / name
        path.write_bytes(path.read_bytes() + b'\nCORRUPTED\n')
        with self.assertRaisesRegex(ValueError, 'USB pristine source mismatch'):
            self.run_prepare()

    def test_corrupted_patch_is_rejected(self):
        entry = self.lock['patches'][0]
        path = self.here / entry['path']
        path.write_bytes(path.read_bytes() + b'\nCORRUPTED\n')
        with self.assertRaisesRegex(ValueError, 'USB patch mismatch'):
            self.run_prepare()

    def test_crlf_prepare_materializes_locked_sources(self):
        for name in self.lock['files']:
            path = self.here / name
            lf = PREPARE.canonicalize_eol(path.read_bytes())
            path.write_bytes(lf.replace(b'\n', b'\r\n'))
        for entry in self.lock['patches']:
            path = self.here / entry['path']
            lf = PREPARE.canonicalize_eol(path.read_bytes())
            path.write_bytes(lf.replace(b'\n', b'\r\n'))
        license_path = self.here / 'LICENSE'
        lf = PREPARE.canonicalize_eol(license_path.read_bytes())
        license_path.write_bytes(lf.replace(b'\n', b'\r\n'))
        output = self.run_prepare()
        self.assertTrue((output / 'rtl/sie.v').is_file())


if __name__ == '__main__':
    unittest.main()
