import io
import plistlib
import unittest
import zipfile
from contextlib import redirect_stdout

import spotifix_settings


class SpotifixSettingsTests(unittest.TestCase):
    def setUp(self):
        fields = ("lock_screen", "live_activity", "pip", "airpods_gestures", "vibrations", "backup", "about",
                  "labs", "all_flags", "dj", "automix")
        self.code = b" ".join(f"settings.main.{key}.title".encode() for key in fields) + (
            b" SGElisionLaunch\x00_TtC30ContainerUI_RootUIInternalImpl20LaunchViewController\x00"
            b" sg.action.pulse SGFlagsPage settings.labs.title SGAutoMixEditor menu.automix_transition settings.automix.pairs"
            b" settings.automix.duration settings.automix.tempo settings.mixdj.transitions settings.mixdj.show"
            b" settings.automix.your_transitions settings.mod.keychain.alert.personal")
        self.catalog = {"flags": [{"key": "ios-experiment.other"}]}

    def verify(self, code=None, tunnel=False, app=None, compiled=True, host=b""):
        root = "Payload/Host.app/"
        info = {"CFBundleExecutable": "Player", "UILaunchStoryboardName": "SpotifixLaunch", **(app or {})}
        with zipfile.ZipFile(io.BytesIO(), "w") as archive:
            archive.writestr(root + "Info.plist", plistlib.dumps(info))
            archive.writestr(root + "Player", host)
            archive.writestr(root + "SpotifixLaunch.storyboardc/Info.plist", plistlib.dumps({}))
            if compiled:
                archive.writestr(root + "SpotifixLaunch.storyboardc/View.nib", b"view")
            archive.writestr(root + "Frameworks/spotifyglass.dylib", self.code if code is None else code)
            if tunnel:
                archive.writestr(root + "Frameworks/libsgwg.dylib", b"")
            archive.writestr(root + "Retrine.bundle/flags.plist", plistlib.dumps(self.catalog))
            spotifix_settings.verify_package(archive, info)

    def test_launch_screen_and_motion_are_packaged_together(self):
        with self.assertRaisesRegex(ValueError, "launch screen"):
            self.verify(compiled=False)
        with self.assertRaisesRegex(ValueError, "launch screen"):
            self.verify(app={"UILaunchStoryboardName": "LaunchScreen"})
        for marker in (b"SGElisionLaunch", spotifix_settings.LAUNCH_CONTROLLER, b"sg.action.pulse"):
            with self.subTest(marker=marker), self.assertRaisesRegex(ValueError, "Missing Spotifix"):
                self.verify(self.code.replace(marker, b"gone"))
        with self.assertRaisesRegex(ValueError, "Unexpected Spotifix"):
            self.verify(self.code + b" SGLaunchWave")

    def test_host_controller_is_reported_independently_of_tweak(self):
        marker = spotifix_settings.LAUNCH_CONTROLLER
        for host, expected in ((b"x" * (1024 * 1024 - 7) + marker, "present"),
                               (marker[:-1] + b"Helper\x00", "absent"), (b"Unknown", "absent")):
            with self.subTest(expected=expected), redirect_stdout(io.StringIO()) as out:
                self.verify(host=host)
                self.assertIn("Host launch controller " + expected, out.getvalue())

    def test_distinguish_launch_window_from_animation_identifier(self):
        with redirect_stdout(io.StringIO()) as out:
            self.verify(host=b"MainWindowAnimationView\x00spotify:internal:launch-logo\x00")
        self.assertIn("Host MainWindow absent", out.getvalue())
        self.assertIn("Host MainWindowAnimationView present", out.getvalue())
        self.assertIn("Host launch-logo present", out.getvalue())
        self.assertIn("Host launch controller absent", out.getvalue())

    def test_keep_editor_dj_device_controls_and_experiments(self):
        self.verify(self.code + b" SGTransitionGlowPlace SGTransitionGlowRemove SGTransitionGlowSetScrubbing")
        for marker in (b"airpods_gestures", b"settings.main.labs.title", b"SGFlagsPage", b"SGAutoMixEditor",
                       b"menu.automix_transition", b"settings.automix.pairs", b"settings.mixdj.show"):
            with self.subTest(marker=marker), self.assertRaises(ValueError):
                self.verify(self.code.replace(marker, b"gone"))
        self.catalog["switches"] = {}
        with self.assertRaises(ValueError):
            self.verify()

    def test_embedded_key_fails_without_echoing_its_value(self):
        dummy = b"sk-proj-" + b"x" * 50
        with self.assertRaisesRegex(ValueError, "embedded API credential") as raised:
            self.verify(self.code + dummy)
        self.assertNotIn(dummy.decode(), str(raised.exception))

    def test_reject_legacy_previews_and_tunnel(self):
        for marker in (b"SGWGSettingsController", b"settings.automix.showprogress.title",
                       b"settings.automix.showqueue.title", b"settings.automix.artwork.title",
                       b"settings.mod.keychain.alert.message", b"SGRMixWatcher", b"SGRMixStageView",
                       b"SGTransitionMonitor", b"SGAutoMixStartTransitionObserver", b"SGTransitionGlow\x00"):
            with self.subTest(marker=marker), self.assertRaises(ValueError):
                self.verify(self.code + marker)
        with self.assertRaises(ValueError):
            self.verify(tunnel=True)
        with self.assertRaises(ValueError):
            self.verify(app={"RetrineWireGuardTarget": {}})
