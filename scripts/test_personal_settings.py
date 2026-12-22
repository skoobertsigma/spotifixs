import io
import plistlib
import unittest
import zipfile

import personal_settings


class PersonalSettingsTests(unittest.TestCase):
    def setUp(self):
        fields = ("lock_screen", "live_activity", "pip", "airpods_gestures", "vibrations", "backup", "about",
                  "labs", "all_flags", "dj", "automix")
        self.code = b" ".join(f"settings.main.{key}.title".encode() for key in fields) + (
            b" SGFlagsPage settings.labs.title SGAutoMixEditor menu.automix_transition settings.automix.pairs"
            b" settings.automix.duration settings.automix.tempo settings.mixdj.transitions settings.mixdj.show")
        self.catalog = {"flags": [{"key": "ios-experiment.other"}]}

    def verify(self, code=None, tunnel=False, app=None):
        with zipfile.ZipFile(io.BytesIO(), "w") as archive:
            archive.writestr("Host.app/Frameworks/spotifyglass.dylib", self.code if code is None else code)
            if tunnel:
                archive.writestr("Host.app/Frameworks/libsgwg.dylib", b"")
            archive.writestr("Host.app/Retrine.bundle/flags.plist", plistlib.dumps(self.catalog))
            personal_settings.verify_package(archive, app or {})

    def test_keep_editor_dj_device_controls_and_experiments(self):
        self.verify()
        for marker in (b"airpods_gestures", b"settings.main.labs.title", b"SGFlagsPage", b"SGAutoMixEditor",
                       b"menu.automix_transition", b"settings.automix.pairs", b"settings.mixdj.show"):
            with self.subTest(marker=marker), self.assertRaises(ValueError):
                self.verify(self.code.replace(marker, b"gone"))
        self.catalog["switches"] = {}
        with self.assertRaises(ValueError):
            self.verify()

    def test_reject_legacy_previews_and_tunnel(self):
        for marker in (b"SGWGSettingsController", b"settings.automix.showprogress.title",
                       b"settings.automix.showqueue.title", b"settings.automix.artwork.title"):
            with self.subTest(marker=marker), self.assertRaises(ValueError):
                self.verify(self.code + marker)
        with self.assertRaises(ValueError):
            self.verify(tunnel=True)
        with self.assertRaises(ValueError):
            self.verify(app={"RetrineWireGuardTarget": {}})
