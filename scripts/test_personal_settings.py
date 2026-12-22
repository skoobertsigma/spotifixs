import io
from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
import zipfile

import personal_settings


class PersonalSettingsTests(unittest.TestCase):
    def test_named_switches_survive_without_experiments(self):
        kept = "ios-feature-lockscreen.like_dislike_enabled"
        lab = "ios-feature-sleeptimer.enable_fade_out"
        original = {"schemaVersion": 1, "flags": [{"key": k} for k in (kept, lab, "ios-experiment.other")]}
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "flags.plist"
            path.write_bytes(plistlib.dumps(original))
            personal_settings.trim_catalog(path)
            catalog = plistlib.loads(path.read_bytes(), fmt=plistlib.FMT_BINARY)
        self.assertEqual(catalog["schemaVersion"], 1)
        self.assertEqual(catalog["flags"], [{"key": kept}])
        allowed = catalog["switches"]
        self.assertNotIn(lab, allowed)
        self.assertNotIn("ios-experiment.other", allowed)
        self.assertEqual(allowed[kept], [1])
        self.assertEqual(allowed["ios-feature-canvas.canvas_enabled"], [0])
        self.assertEqual(allowed["ios-feature-shuffletoggleupsell.is_enabled_pt2"], [0])
        self.assertEqual(allowed["ios-feature-nowplayingbar.add_button"], [0, 1])

    @patch.object(personal_settings, "switches", return_value={"ios-test.named": [1]})
    def test_packaged_feature_checks(self, switches):
        fields = ("lock_screen", "live_activity", "pip", "airpods_gestures", "vibrations", "backup", "about")
        code = b" ".join(f"settings.main.{key}.title".encode() for key in fields)

        def verify(binary=code, tunnel=False, app=None, flags=()):
            with zipfile.ZipFile(io.BytesIO(), "w") as archive:
                archive.writestr("Host.app/Frameworks/spotifyglass.dylib", binary)
                if tunnel:
                    archive.writestr("Host.app/Frameworks/libsgwg.dylib", b"")
                archive.writestr("Host.app/Retrine.bundle/flags.plist", plistlib.dumps({
                    "switches": switches(), "flags": flags}))
                personal_settings.verify_package(archive, app or {})

        verify()
        for marker in (b"settings.main.labs.title", b"SGFlagsPage", b"SGWGSettingsController"):
            with self.subTest(marker=marker), self.assertRaises(ValueError):
                verify(code + marker)
        with self.assertRaises(ValueError):
            verify(code.replace(b"airpods_gestures", b"gone"))
        with self.assertRaises(ValueError):
            verify(tunnel=True)
        with self.assertRaises(ValueError):
            verify(app={"RetrineWireGuardTarget": {}})
        with self.assertRaises(ValueError):
            verify(flags=[{"key": "ios-experiment.other"}])
