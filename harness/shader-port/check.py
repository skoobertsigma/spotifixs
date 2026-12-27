#!/usr/bin/env python3
"""Check bundled effects against the on-device Workshop loader, without requiring Metal."""
from collections import Counter
from hashlib import sha256
import json
import re
import struct
from pathlib import Path


TWEAK = Path(__file__).resolve().parents[2] / "tweak"
WORKSHOP = TWEAK / "CloverShaders"
CINEMA = TWEAK / "layout/Library/Application Support/Retrine.bundle/ChromaShaders"
CARDS = CINEMA.parent / "CinemaCards"
ORIGINALS = CINEMA.parent / "SpotifixLyrics"
SCENE_LOOPS = {"Pulp Fiction", "Portrait of a Lady on Fire", "Whiplash", "The Matrix",
               "Neon Genesis Evangelion", "The End of Evangelion"}


def check(path, condition, message):
    if not condition:
        raise ValueError(f"{path.relative_to(TWEAK)}: {message}")


def validate(path, kind):
    package = json.loads(path.read_text(encoding="utf-8"))
    if kind == "LockScreen":
        style = package["style"]
        css = style["css"]
        check(path, style["engine"] == 1 and css and "<" not in css and len(css) <= 131072,
              "unsupported lock screen style")
        check(path, len(style.get("template") or "") <= 32768, "template too large")
        return style["id"]

    shader = package["shader"]
    manifest = shader["manifest"]
    expected = "lyrics" if kind == "Lyrics" else "player"
    check(path, manifest.get("kind", "player").lower() == expected, "incorrect picker")
    prefix = "chromaLine" if expected == "lyrics" else "chroma"
    for stage in ("Vertex", "Fragment"):
        check(path, prefix + stage in shader["msl"], "missing " + prefix + stage)
    slots = set()
    for image in manifest.get("images", []):
        slot, name = image["slot"], image["file"]
        check(path, slot in range(4) and slot not in slots, "invalid or repeated image slot")
        slots.add(slot)
        check(path, name and Path(name).name == name and not name.startswith("."), "invalid filename")
        asset = next((p for folder in (shader["id"], path.stem, "")
                      if (p := path.parent / folder / name).is_file()), None)
        check(path, asset, f"missing {name}")
        if image.get("hash"):
            check(path, sha256(asset.read_bytes()).hexdigest() == image["hash"], f"{name} hash mismatch")
    if path.parent == ORIGINALS:
        source = shader["msl"]
        check(path, not slots and shader.get("passes", {}).get("background") is True and
              all("chromaBackground" + stage in source for stage in ("Vertex", "Fragment")),
              "expected a self-contained lyric visualiser with a background pass")
        check(path, "audio" in manifest["uses"] and "chromaSoundTexture [[texture(3)]]" in source and
              "chromaSoundTexture.sample(" in source, "missing live sound input")
        # Only bundled backgrounds opt in to individual rows of the audio
        # texture. Keep the text-only pass independent of the sound feed.
        words, _, backdrop = source.partition("fragment float4 chromaBackgroundFragment")
        row = ".75f" if path.stem == "Trace" else ".25f"
        taps = re.findall(r"chromaSoundTexture\.sample\([^\n]+?,\s*(\.\d+f)\)", backdrop)
        check(path, "chromaSoundTexture" not in words and taps and set(taps) == {row} and
              len(taps) == source.count("chromaSoundTexture.") and manifest.get("backgroundScale") == .2,
              "update the renderer's audio rows or background resolution for this effect")
        check(path, manifest.get("smoothAudio") is True and manifest["font"].get("system") is True
              and manifest["params"][-1]["type"] == "toggle" and "f.paramSlots[1].z" in source,
              "missing native lyric styling or visualiser switch")
        check(path, "chromaWordTexture" in source and "chromaLineDataTexture" in source and
              "line.now" in source and "f.reduceMotion" in source,
              "missing word timing or reduced motion handling")
        check(path, [(p["id"], p["slot"]) for p in manifest["params"]] ==
              [("light", 0), ("atmosphere", 3), ("response", 4), ("tint", 5), ("visualiser", 6)],
              "lyric controls no longer match the uniform layout")
        check(path, shader["id"] == "spotifix.lyrics." + path.stem.lower() and
              manifest["name"] == path.stem and 0 < manifest["fps"] <= 30,
              "unexpected visualiser identity or frame rate")
    if kind == "Cinema" and path.stem in SCENE_LOOPS:
        check(path, manifest.get("sceneClip") is True and "chromaClipTexture" in shader["msl"]
              and "u.clipReady" in shader["msl"], "no movie sampler or built-in fallback")
        clip = path.with_suffix("") / "Scene.mp4"
        check(path, clip.is_file(), "missing bundled loop")
        # Require the movie header before the frames. The native store harness
        # checks the actual tracks with AVFoundation.
        with clip.open("rb") as stream:
            header = stream.read(65536)
        check(clip, header[4:8] == b"ftyp" and 0 < header.find(b"moov") < header.find(b"mdat")
              and b"vide" in header and b"soun" not in header[:header.find(b"mdat")],
              "expected a silent fast-start MP4")
    if shader["id"] == "spotifix.cinema.vol3.case":
        check(path, manifest.get("danceRig") is True and manifest.get("sceneClip") is True,
              "Twist Contest needs both its dance rig and the optional clip input")
        check(path, slots == {0, 1, 2, 3}, "missing dance layer")
        for slot, name, width, height in ((2, "Steps.png", 700, 1280), (3, "Count.png", 257, 32)):
            layer = next(i for i in manifest["images"] if i["slot"] == slot)
            check(path, layer["file"] == name and layer.get("hash"), f"missing {name} or hash")
            header = (path.with_suffix("") / name).read_bytes()[:26]
            check(path, header[:8] == b"\x89PNG\r\n\x1a\n" and
                  struct.unpack_from(">IIBB", header, 16) == (width, height, 8, 2),
                  f"expected {width} by {height} RGB8 for {name}")
    return shader["id"]


def check_poster(path):
    # Baseline or progressive JPEG. Keep this harness dependency-free on CI.
    image = path.read_bytes()
    check(path, image.startswith(b"\xff\xd8") and image.endswith(b"\xff\xd9"), "invalid JPEG")
    pos = 2
    while pos + 9 <= len(image) and image[pos] == 0xff:
        marker, length = struct.unpack_from(">BH", image, pos + 1)
        if marker in (0xc0, 0xc2):
            height, width = struct.unpack_from(">HH", image, pos + 5)
            check(path, width >= 480 and width * 4 == height * 3, "expected a 3:4 poster at least 480 px wide")
            return
        if marker == 0xda or length < 2:
            break
        pos += length + 2
    check(path, False, "no JPEG frame header")


def check_catalog(groups):
    path = CARDS / "catalog.json"
    catalog = json.loads(path.read_text(encoding="utf-8"))
    check(path, set(catalog["cinema"]) == groups["Cinema"], "cinema and catalog IDs differ")
    check(path, len(catalog["workshop"]) == 25 and set(catalog["workshop"]) <= groups["Player"],
          "curated collections must refer to the full Workshop library")
    check(path, set(catalog["workshop"].values()) ==
          {"Listening Room", "Atmospheres", "Typography", "Visualizers"}, "unrecognized or empty collection")
    editions = catalog["editions"]
    check(path, len(editions) == 3 and {s["album"] for s in editions.values()} ==
          {"Messages", "Duotone", "Newspaper"}, "invalid classic card set")
    for identifier, style in editions.items():
        check(path, identifier.startswith("style:") and identifier in groups["LockScreen"] and
              style["align"] in {"left", "center"} and style["font"] and
              all(re.fullmatch(r"[0-9A-F]{6}", style[key]) for key in ("accent", "ink")),
              "invalid native card or missing Workshop original")
    # The loader keeps the original IDs for existing native card selections.
    groups["LockScreen"].update("workshop:" + identifier for identifier in editions)
    posters, themes = set(), set()
    for style in catalog["cinema"].values():
        name = style["poster"]
        check(path, name not in posters and re.fullmatch(r"[a-z0-9]+[.]jpg", name), "invalid or duplicate poster")
        check(path, style["align"] in {"left", "center"} and style["font"] and
              all(re.fullmatch(r"[0-9A-F]{6}", style[key]) for key in ("accent", "ink")), "invalid typography")
        check(path, style["theme"] and style["theme"] not in themes, "missing or repeated art direction")
        themes.add(style["theme"])
        lift = style.get("lift", 0)
        check(path, type(lift) is int and 0 <= lift <= 96, "poster offset exceeds the foreground")
        check(path, isinstance(style.get("bright", False), bool), "invalid contrast flag")
        posters.add(name)
        check_poster(CARDS / name)
    check(path, posters == {p.name for p in CARDS.glob("*.jpg")}, "unused poster")
    return len(posters)


def main():
    seen, counts = set(), Counter()
    groups = {k: set() for k in ("Player", "Cinema", "LockScreen")}
    for root in (WORKSHOP, CINEMA):
        for path in sorted(root.rglob("*.json")):
            check(path, path.parent.parent == root, "outside the loader’s search depth")
            kind = "Cinema" if root == CINEMA else path.parent.name
            identifier = validate(path, kind)
            key = ("Player" if kind == "Cinema" else kind, identifier)
            check(path, identifier and key not in seen, "missing or duplicate identifier")
            seen.add(key)
            if kind in groups:
                groups[kind].add(("style:" if kind == "LockScreen" else "workshop:") + identifier)
            counts[kind] += 1
    originals = sorted(ORIGINALS.glob("*.json"))
    check(ORIGINALS, {path.stem for path in originals} == {"Trace", "Levels", "Iris"},
          "missing or unrecognised lyric visualiser")
    for path in originals:
        key = ("Lyrics", validate(path, "Lyrics"))
        check(path, key not in seen, "duplicate lyric identifier")
        seen.add(key)
    counts["Visualisers"] = len(originals)
    for kind, expected in {"Player": 163, "Cinema": 20, "Lyrics": 36, "LockScreen": 27}.items():
        check(WORKSHOP, counts[kind] == expected, f"expected {expected} {kind} entries, found {counts[kind]}")
    clips = list(CINEMA.rglob("*.mp4"))
    check(CINEMA, len(clips) == len(SCENE_LOOPS) and {f.parent.name for f in clips} == SCENE_LOOPS,
          "unexpected, duplicate or missing video file")
    counts["Scene loops"] = len(clips)
    counts["Cinema cards"] = check_catalog(groups)
    counts["Lock Screen classics"] = len(groups["LockScreen"]) - counts["LockScreen"]
    for font in (WORKSHOP / "Fonts").rglob("*.ttf"):
        check(font, (font.parent / "OFL.txt").is_file(), "missing font licence")
        counts["Fonts"] += 1
    for kind in ("Player", "Cinema", "Lyrics", "Visualisers", "Cinema cards", "Scene loops",
                 "LockScreen", "Lock Screen classics", "Fonts"):
        check(WORKSHOP, counts[kind], f"no {kind} entries")
        print(f"{kind} {counts[kind]}")


if __name__ == "__main__":
    main()
