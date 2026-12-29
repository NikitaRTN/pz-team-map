from pathlib import Path
import tempfile
import unittest

import build_workshop
import publish_workshop
from workshop_layout import APP_ID, ITEM_ID, MOD_ID


class WorkshopScriptsTest(unittest.TestCase):
    def test_build_and_verify_artifact(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "pkg"
            build_workshop.build(out, repo=build_workshop.ROOT, require_luac=False)
            revision = (out / "revision.txt").read_text(encoding="ascii").strip()
            content_dir, preview_path = publish_workshop.verify_artifact(out, revision)
            self.assertTrue((content_dir / "mods" / MOD_ID / "42" / "mod.info").is_file())
            self.assertFalse((content_dir / "mods" / MOD_ID / "README.md").exists())
            self.assertFalse((content_dir / "mods" / MOD_ID / "scripts").exists())
            self.assertIsNotNone(preview_path)
            self.assertTrue(preview_path.is_file())
            self.assertLessEqual(preview_path.stat().st_size, 1_024_000)

            # Tampering with preview.png must fail verification.
            orig_preview = preview_path.read_bytes()
            preview_path.write_bytes(orig_preview + b"x")
            with self.assertRaises(SystemExit):
                publish_workshop.verify_artifact(out, revision)
            preview_path.write_bytes(orig_preview)

            # Tampering with a packaged file must fail SHA-256 verification.
            mod_info = content_dir / "mods" / MOD_ID / "42" / "mod.info"
            mod_info.write_text(mod_info.read_text(encoding="utf-8") + "\n# tampered\n", encoding="utf-8")
            with self.assertRaises(SystemExit):
                publish_workshop.verify_artifact(out, revision)

    def test_workshop_upload_confirmed(self):
        with tempfile.TemporaryDirectory() as tmp:
            log = Path(tmp) / "workshop_log.txt"
            log.write_text("older line\n", encoding="utf-8")
            before = publish_workshop.workshop_log_state(log)
            self.assertFalse(publish_workshop.workshop_upload_confirmed(log, before))

            with log.open("a", encoding="utf-8") as f:
                f.write(f"[AppID {APP_ID}] Upload starting for workshop item {ITEM_ID} by AppID {APP_ID}\n")
                f.write(f"[AppID {APP_ID}] Upload finished for workshop item {ITEM_ID} : OK\n")
            self.assertTrue(publish_workshop.workshop_upload_confirmed(log, before))

    def test_changenote_sanitizes_quotes(self):
        revision = build_workshop.git_head(build_workshop.ROOT)
        note = publish_workshop.commit_changenote(revision)
        self.assertNotIn('"', note)
        self.assertIn(f"Git {revision[:12]}", note)


if __name__ == "__main__":
    unittest.main()
