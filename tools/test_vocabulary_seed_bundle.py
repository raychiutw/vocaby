import hashlib
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SEED = ROOT / "Vocaby/Resources/VocabularySeed.json"
SCRIPT = ROOT / "tools/compress_vocabulary_seed.sh"


class VocabularySeedBundleTests(unittest.TestCase):
    def compress(self, source, directory):
        archive = Path(directory) / "VocabularySeed.json.lzfse"
        checksum = Path(directory) / "VocabularySeed.json.sha256"
        result = subprocess.run(
            ["/bin/sh", str(SCRIPT), str(source), str(archive), str(checksum)],
            capture_output=True,
            text=True,
        )
        return result, archive, checksum

    def test_compressed_seed_decompresses_to_the_exact_source_bytes(self):
        with tempfile.TemporaryDirectory() as directory:
            result, archive, checksum = self.compress(SEED, directory)
            self.assertEqual(result.returncode, 0, result.stderr)

            restored = Path(directory) / "restored.json"
            subprocess.run(
                ["/usr/bin/compression_tool", "-decode", "-a", "lzfse",
                 "-i", str(archive), "-o", str(restored)],
                check=True,
            )
            source = SEED.read_bytes()
            self.assertTrue(restored.read_bytes() == source, "解壓後與原檔不一致")
            self.assertEqual(
                checksum.read_text().strip(), hashlib.sha256(source).hexdigest()
            )
            self.assertLess(archive.stat().st_size, 6_000_000)

    def test_missing_or_empty_source_fails_the_build_step(self):
        with tempfile.TemporaryDirectory() as directory:
            empty = Path(directory) / "empty.json"
            empty.touch()
            for source in (Path(directory) / "missing.json", empty):
                with self.subTest(source=source.name):
                    result, archive, checksum = self.compress(source, directory)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertFalse(archive.exists())
                    self.assertFalse(checksum.exists())

    def test_app_bundles_only_the_compressed_seed(self):
        project = (ROOT / "Vocaby.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
        self.assertNotIn("VocabularySeed.json in Resources", project)
        self.assertIn("tools/compress_vocabulary_seed.sh", project)


if __name__ == "__main__":
    unittest.main()
