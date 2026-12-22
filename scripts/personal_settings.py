"""Check the settings and player features in a packaged personal build."""
import plistlib


def verify_package(archive, app):
    names = archive.namelist()
    tunnel_files = ("/libsgwg.dylib", "/WireGuard-THIRD_PARTY_LICENSES.txt")
    if "RetrineWireGuardTarget" in app or any(name.endswith(tunnel_files) for name in names):
        raise ValueError("Personal package includes the app-local tunnel")
    dylib, = (name for name in names if name.endswith("/Frameworks/spotifyglass.dylib"))
    code = archive.read(dylib)
    for marker in (b"SGWGSettingsController", b"settings.main.wireguard.title", b"settings.automix.showprogress.title",
                   b"settings.automix.showqueue.title", b"settings.automix.artwork.title", b"settings.automix.player.footer"):
        if marker in code:
            raise ValueError(f"Unexpected personal build feature {marker!r}")
    for name in ("lock_screen", "live_activity", "pip", "airpods_gestures", "vibrations", "backup", "about",
                 "labs", "all_flags", "dj", "automix"):
        if f"settings.main.{name}.title".encode() not in code:
            raise ValueError(f"Missing settings entry {name}")
    for marker in (b"SGFlagsPage", b"settings.labs.title", b"SGAutoMixEditor", b"menu.automix_transition",
                   b"settings.automix.pairs", b"settings.automix.duration", b"settings.automix.tempo",
                   b"settings.mixdj.transitions", b"settings.mixdj.show"):
        if marker not in code:
            raise ValueError(f"Missing personal build feature {marker!r}")
    flags, = (name for name in names if name.endswith("/Retrine.bundle/flags.plist"))
    catalog = plistlib.loads(archive.read(flags))
    if not catalog.get("flags") or "switches" in catalog:
        raise ValueError("Missing or restricted flag catalog")
    print("Verified Labs, All flags, device controls and the Spotifix DJ and AutoMix editor")
