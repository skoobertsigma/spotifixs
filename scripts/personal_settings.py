"""Keep the personal IPA's remote-config overrides limited to its named controls."""
from pathlib import Path
import plistlib
import re
import sys


SOURCES = Path(__file__).resolve().parents[1] / "tweak/Sources"


def switches(sources=SOURCES):
    # These rows store @YES or @NO respectively, and remove the override when disabled.
    # A value forced the other way in All flags would be invisible to the switch.
    allowed = {}
    for layer in ("Native", "Redesigned", "Shared"):
        for path in (sources / layer).rglob("*"):
            if path.suffix not in (".m", ".x") or path == sources / "Shared/Flags/FlagPages.m":
                continue
            text = path.read_text(encoding="utf-8")
            for match in re.finditer(r"\bSG(Flag|Kill)Row\s*\(", text):
                args = re.match(r'SGL\(.*?\),\s*(?:@"(ios-[^"]+)"|(\w+))\s*\)', text[match.end():])
                if not args:
                    raise ValueError(f"Unrecognized remote-config switch in {path.name}")
                key, variable = args.groups()
                if variable:  # The shuffle upsell row also checks its key against the host catalog.
                    key, = re.findall(rf'\b{variable}\s*=\s*@"(ios-[^"]+)"', text)
                allowed[key] = [int(match[1] == "Flag")]
    # The redesigned player's Save button explicitly stores both positions.
    allowed["ios-feature-nowplayingbar.add_button"] = [0, 1]
    return allowed


def trim_catalog(path):
    catalog = plistlib.loads(path.read_bytes())
    allowed = switches()
    catalog["switches"] = allowed
    catalog["flags"] = [row for row in catalog["flags"] if row["key"] in allowed]
    path.write_bytes(plistlib.dumps(catalog, fmt=plistlib.FMT_BINARY))


def verify_package(archive, app):
    names = archive.namelist()
    if "RetrineWireGuardTarget" in app or any(name.endswith(("/libsgwg.dylib", "/WireGuard-THIRD_PARTY_LICENSES.txt")) for name in names):
        raise ValueError("Personal package includes the app-local tunnel")
    dylib, = (name for name in names if name.endswith("/Frameworks/spotifyglass.dylib"))
    code = archive.read(dylib)
    for marker in (b"settings.main.labs.title", b"settings.main.all_flags.title", b"SGFlagsPage",
                   b"SGWGSettingsController", b"ios-creator-impl.is_ai_persona_badge_enabled"):
        if marker in code:
            raise ValueError(f"Unexpected personal build feature {marker!r}")
    for name in ("lock_screen", "live_activity", "pip", "airpods_gestures", "vibrations", "backup", "about"):
        if f"settings.main.{name}.title".encode() not in code:
            raise ValueError(f"Missing settings entry {name}")
    flags, = (name for name in names if name.endswith("/Retrine.bundle/flags.plist"))
    catalog = plistlib.loads(archive.read(flags))
    allowed = switches()
    if catalog.get("switches") != allowed or any(row["key"] not in allowed for row in catalog["flags"]):
        raise ValueError("Unexpected personal flag catalog")
    print("Verified personal settings, device controls and", len(allowed), "named switches")


if __name__ == "__main__":
    trim_catalog(Path(sys.argv[1]))
