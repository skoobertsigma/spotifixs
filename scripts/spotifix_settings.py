"""Check the shared Spotifix settings in all release builds."""
from pathlib import Path
import plistlib
import re
import sys


def verify_package(archive, app):
    names = archive.namelist()
    root, = (name[:-len("Info.plist")] for name in names
             if name.startswith("Payload/") and name.endswith(".app/Info.plist") and name.count("/") == 2)
    launch = root + "SpotifixLaunch.storyboardc/"
    if (app.get("UILaunchStoryboardName") != "SpotifixLaunch" or launch + "Info.plist" not in names or
            not any(name.startswith(launch) and name.endswith(".nib") for name in names)):
        raise ValueError("Missing Spotifix launch screen")
    print("Verified Spotifix launch screen")
    tunnel_files = ("/libsgwg.dylib", "/WireGuard-THIRD_PARTY_LICENSES.txt")
    if "RetrineWireGuardTarget" in app or any(name.endswith(tunnel_files) for name in names):
        raise ValueError("Spotifix package includes the app-local tunnel")
    dylib, = (name for name in names if name.endswith("/Frameworks/spotifyglass.dylib"))
    verify_code(archive.read(dylib))
    flags, = (name for name in names if name.endswith("/Retrine.bundle/flags.plist"))
    catalog = plistlib.loads(archive.read(flags))
    if not catalog.get("flags") or "switches" in catalog:
        raise ValueError("Missing or restricted flag catalog")
    print("Verified Labs, All flags, device controls and the Spotifix DJ and AutoMix editor")


def verify_code(code):
    # Never print a match, including on failure. API keys belong in each user's Keychain.
    if re.search(rb"sk-(?:proj-|svcacct-)?[A-Za-z0-9_-]{32,}", code):
        raise ValueError("Possible embedded API credential in Spotifix")
    for marker in (b"SGWGSettingsController", b"settings.main.wireguard.title", b"settings.automix.showprogress.title",
                   b"settings.automix.showqueue.title", b"settings.automix.artwork.title", b"settings.automix.player.footer",
                   b"settings.mod.keychain.alert.message", b"SGRMixWatcher", b"SGRMixStageView",
                   b"SGTransitionMonitor", b"SGAutoMixStartTransitionObserver", b"SGTransitionGlow\x00"):
        if marker in code:
            raise ValueError(f"Unexpected Spotifix build feature {marker!r}")
    for name in ("lock_screen", "live_activity", "pip", "airpods_gestures", "vibrations", "backup", "about",
                 "labs", "all_flags", "dj", "automix"):
        if f"settings.main.{name}.title".encode() not in code:
            raise ValueError(f"Missing settings entry {name}")
    for marker in (b"SGLaunchWave", b"sg.action.pulse", b"SGFlagsPage", b"settings.labs.title", b"SGAutoMixEditor", b"menu.automix_transition",
                   b"settings.automix.pairs", b"settings.automix.duration", b"settings.automix.tempo",
                   b"settings.automix.your_transitions", b"settings.mod.keychain.alert.personal",
                   b"settings.mixdj.transitions", b"settings.mixdj.show"):
        if marker not in code:
            raise ValueError(f"Missing Spotifix build feature {marker!r}")


if __name__ == "__main__":
    verify_code(Path(sys.argv[1]).read_bytes())
