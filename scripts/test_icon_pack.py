import plistlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from icon_pack import ROOT, install, install_prebuilt, select_icons


class IconPackTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.stage = self.root / "stage"
        self.stage.mkdir()
        self.one = (ROOT / "Chrome.png").read_bytes()
        self.two = (ROOT / "Disco_Rose.png").read_bytes()
        (self.root / "BuiltIn.png").write_bytes(self.one)

    def choose(self, primary=None):
        return select_icons(self.root, None, primary, self.stage)

    def test_folder_and_skip(self):
        pack = self.root / "Custom"
        pack.mkdir()
        (pack / "New design.PNG").write_bytes(self.two)
        (self.root / "omit.txt").write_text("# skip this one\nBuiltIn.png\n")
        icons, replace = self.choose()
        self.assertFalse(replace)
        self.assertEqual(list(icons), ["Custom_New_design"])
        self.assertEqual(icons["Custom_New_design"].read_bytes(), self.two)
        self.assertEqual(self.choose(pack / "New design.PNG")[0], {})

    def test_archive_and_plist(self):
        (self.root / "omit.txt").write_text("*")
        with zipfile.ZipFile(self.root / "Custom.zip", "w") as archive:
            archive.writestr("A/A B.png", self.one)
            archive.writestr("B/A_B.png", self.two)
            archive.writestr("C/Duplicate.png", self.one)
            archive.writestr("__MACOSX/._x.png", b"ignored")
        icons, replace = self.choose()
        self.assertTrue(replace)
        self.assertEqual(list(icons), ["Custom_A_B", "Custom_A_B_2"])
        section = {"CFBundlePrimaryIcon": {"CFBundleIconName": "Default"}, "CFBundleAlternateIcons": {"old": {}}}
        path = self.root / "Info.plist"
        path.write_bytes(plistlib.dumps({"CFBundleIcons": section, "CFBundleIcons~ipad": section}))
        with patch("icon_pack.shutil.which", return_value="sips"), patch("icon_pack.subprocess.run") as scale:
            install(self.root, icons, replace)
            self.assertEqual(scale.call_count, 6)
        for result in plistlib.loads(path.read_bytes()).values():
            self.assertEqual(result["CFBundlePrimaryIcon"], section["CFBundlePrimaryIcon"])
            self.assertEqual(set(result["CFBundleAlternateIcons"]), set(icons))

    def test_rejects_unsafe_or_invalid_entries(self):
        for name, data in [("../unsafe.png", self.one), ("bad.png", b"oops"),
                           ("tall.png", self.two[:16] + b"\0\0\0\xfe" + self.two[20:])]:
            with zipfile.ZipFile(self.root / "Custom.zip", "w") as archive:
                archive.writestr(name, data)
            with self.assertRaises(ValueError):
                self.choose()
        self.assertEqual(list(self.stage.iterdir()), [])

    def test_collections_preserve_ids_and_deduplicate(self):
        group = self.root / "Collections" / "Finishes"
        group.mkdir(parents=True)
        (group / "BuiltIn.png").write_bytes(self.two)
        (group / "Same.png").write_bytes(self.one)
        icons, _ = self.choose()
        self.assertEqual(list(icons), ["BuiltIn", "SGIcon_Finishes_BuiltIn"])
        self.assertEqual(icons["SGIcon_Finishes_BuiltIn"], group / "BuiltIn.png")
        (self.root / "omit.txt").write_text("SGIcon_Finishes_BuiltIn.png")
        self.assertEqual(list(self.choose()[0]), ["BuiltIn"])
        (self.root / "omit.txt").write_text("*")
        self.assertEqual(self.choose(), ({}, True))

    def test_collection_name_is_unambiguous(self):
        group = self.root / "Collections" / "Two_Parts"
        group.mkdir(parents=True)
        (group / "Blue.png").write_bytes(self.two)
        with self.assertRaisesRegex(ValueError, "collection"):
            self.choose()

    def test_normalized_imports_keep_distinct_variants(self):
        group = self.root / "Collections" / "Characters"
        group.mkdir(parents=True)
        for name in ("Miku_Spotify", "Spotify_Miku", "Hello_Kittify"):
            (self.root / (name + ".png")).write_bytes((ROOT / (name + ".png")).read_bytes())
        for name in ("Miku", "Miku_Alt", "Hello_Kittify"):
            filename = name + ".png"
            (group / filename).write_bytes((ROOT / "Collections" / "Characters" / filename).read_bytes())
        icons, _ = self.choose()
        key = "SGIcon_Characters_Miku"
        self.assertEqual(set(icons), {"BuiltIn", key, key + "_Alt", "Hello_Kittify", "SGIcon_Characters_Hello_Kittify"})
        self.assertEqual(icons[key], self.root / "Miku_Spotify.png")
        self.assertEqual(icons[key + "_Alt"], self.root / "Spotify_Miku.png")
        for primary in (group / "Miku.png", self.root / "Miku_Spotify.png"):
            self.assertEqual(set(self.choose(primary)[0]), set(icons) - {key})
        for omit in ("Miku_Spotify.png", key):
            (self.root / "omit.txt").write_text(omit)
            self.assertEqual(set(self.choose()[0]), set(icons) - {key})

    def test_saved_ids_share_one_icon_in_fresh_and_prebuilt_apps(self):
        alias, key = "Retrine_Cobalt", "SGIcon_Retrine_Cobalt"
        app = self.root / "App"
        app.mkdir()
        info = app / "Info.plist"
        (self.root / (alias + ".png")).write_bytes((ROOT / (alias + ".png")).read_bytes())
        icons, _ = self.choose()
        self.assertEqual(set(icons), {"BuiltIn", key})
        for prebuilt in (False, True):
            info.write_bytes(plistlib.dumps({"CFBundleIcons": {}, "CFBundleIcons~ipad": {}}))
            if prebuilt:
                for name in (key, alias):  # older kit with both encodings
                    for suffix in ("@2x.png", "@3x.png", "@2x~ipad.png"):
                        (self.stage / (name + suffix)).write_bytes(self.one)
                install_prebuilt(app, self.stage)
                self.assertEqual(len(list(app.glob("*.png"))), 3)
                self.assertTrue((app / (key + "@3x.png")).is_file())
            else:
                with patch("icon_pack.render") as scale:
                    install(app, icons, False)
                    scale.assert_called_once_with(app, icons)
            for section in plistlib.loads(info.read_bytes()).values():
                alternates = section["CFBundleAlternateIcons"]
                self.assertEqual(alternates[alias], alternates[key])
                self.assertEqual(alternates[key], {"CFBundleIconFiles": [key]})
        install_prebuilt(app, self.stage, alias)
        for section in plistlib.loads(info.read_bytes()).values():
            self.assertEqual(section["CFBundlePrimaryIcon"], {"CFBundleIconFiles": [key]})
            self.assertNotIn("CFBundleAlternateIcons", section)

    def test_unknown_exclusion(self):
        (self.root / "omit.txt").write_text("BultIn.png")
        with self.assertRaises(ValueError):
            self.choose()

    def test_prebuilt_collections(self):
        app = self.root / "App"
        app.mkdir()
        old = {"CFBundleAlternateIcons": {"Existing": {}}}
        original = plistlib.dumps({"CFBundleIcons": old, "CFBundleIcons~ipad": old}, fmt=plistlib.FMT_BINARY)
        name = "SGIcon_Light_Blue"
        for suffix in ("@2x.png", "@3x.png", "@2x~ipad.png"):
            (self.stage / (name + suffix)).write_bytes(self.one)
        for replace in (False, True):
            if replace:
                (self.stage / ".replace").touch()
            (app / "Info.plist").write_bytes(original)
            install_prebuilt(app, self.stage)
            data = (app / "Info.plist").read_bytes()
            self.assertTrue(data.startswith(b"bplist00"))
            for details in plistlib.loads(data).values():
                self.assertEqual(set(details["CFBundleAlternateIcons"]), {name} if replace else {name, "Existing"})
            self.assertEqual((app / (name + "@2x~ipad.png")).read_bytes(), self.one)

    def test_prebuilt_incomplete(self):
        (self.stage / "Missing@2x.png").write_bytes(self.one)
        with self.assertRaises(FileNotFoundError):
            install_prebuilt(self.root, self.stage)

    def test_release_home_icon(self):
        app = self.root / "App"
        app.mkdir()
        path = app / "Info.plist"
        old = {"CFBundleIdentifier": "app.spotifix.player", "CFBundleIconName": "AppIcon",
               "CFBundleIconFiles": ["AppIcon"], "CFBundleIcons": {
                   "CFBundlePrimaryIcon": {"CFBundleIconName": "AppIcon"},
                   "CFBundleAlternateIcons": {"Disco_Violet": {}, "Existing": {}}}}
        (self.root / "BuiltIn.png").rename(self.root / "Chrome.png")
        (self.root / "Disco_Violet.png").write_bytes((ROOT / "Disco_Violet.png").read_bytes())
        logo = Path("Collections/Spotify/Spotify.png")
        (self.root / logo).parent.mkdir(parents=True)
        (self.root / logo).write_bytes((ROOT / logo).read_bytes())
        icons, _ = self.choose()
        for name, source in icons.items():
            for suffix in ("@2x.png", "@3x.png", "@2x~ipad.png"):
                (self.stage / (name + suffix)).write_bytes(source.read_bytes())
        for prebuilt in (False, True):
            path.write_bytes(plistlib.dumps(old, fmt=plistlib.FMT_BINARY))
            if prebuilt:
                install_prebuilt(app, self.stage, "Disco_Violet")
            else:
                with patch("icon_pack.render") as scale:
                    install(app, icons, False, "Disco_Violet")
                    scale.assert_called_once_with(app, icons)
            info = plistlib.loads(path.read_bytes())
            self.assertEqual(info["CFBundleIdentifier"], "app.spotifix.player")
            self.assertNotIn("CFBundleIconName", info)
            self.assertNotIn("CFBundleIconFiles", info)
            for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
                self.assertEqual(info[key]["CFBundlePrimaryIcon"], {"CFBundleIconFiles": ["Disco_Violet"]})
                self.assertNotIn("Disco_Violet", info[key]["CFBundleAlternateIcons"])
                self.assertIn("Chrome", info[key]["CFBundleAlternateIcons"])
                self.assertEqual(info[key]["CFBundleAlternateIcons"]["SGIcon_Spotify_Spotify"],
                                 {"CFBundleIconFiles": ["SGIcon_Spotify_Spotify"]})
            self.assertIn("Existing", info["CFBundleIcons"]["CFBundleAlternateIcons"])

    def test_primary_outside_custom_gallery(self):
        path = self.root / "Info.plist"
        path.write_bytes(plistlib.dumps({}))
        with patch("icon_pack.render") as scale:
            install(self.root, {}, True, "Disco_Violet")
            scale.assert_called_with(self.root, {"Disco_Violet": ROOT / "Disco_Violet.png"})
        info = plistlib.loads(path.read_bytes())
        self.assertNotIn("CFBundleAlternateIcons", info["CFBundleIcons"])
        with self.assertRaisesRegex(ValueError, "Missing Home Screen icon"):
            install(self.root, {}, True, "../Bad")
