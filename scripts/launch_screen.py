"""Install the static first frame displayed by iOS before Spotifix can animate."""
import argparse
from pathlib import Path
import plistlib
import shutil
import subprocess


NAME = "SpotifixLaunch"
SOURCE = Path(__file__).resolve().parents[1] / "plist" / f"{NAME}.storyboard"
COMPILED = f"{NAME}.storyboardc"
LAUNCH_KEYS = {"UILaunchStoryboardName", "UILaunchStoryboards", "UILaunchScreen", "UILaunchScreens",
               "UILaunchImageFile", "UILaunchImages"}


def check_storyboard(folder):
    if not (folder / "Info.plist").is_file() or not any(folder.glob("*.nib")):
        raise ValueError(f"Missing or incomplete launch storyboard at {folder}")


def compile_storyboard(destination, sdk="iphoneos"):
    folder = destination / COMPILED
    subprocess.run(["xcrun", "--sdk", sdk, "ibtool", "--target-device", "iphone", "--target-device", "ipad",
                    "--minimum-deployment-target", "16.0", "--compile", folder, SOURCE], check=True)
    check_storyboard(folder)


def install(app, kit=None, sdk="iphoneos"):
    if kit is None:
        compile_storyboard(app, sdk)
    else:
        check_storyboard(kit / COMPILED)
        shutil.copytree(kit / COMPILED, app / COMPILED)

    path = app / "Info.plist"
    data = path.read_bytes()
    info = plistlib.loads(data)
    # More specific keys (e.g. UILaunchStoryboardName~ipad) override the shared one.
    for key in list(info):
        if key.partition("~")[0].partition("-")[0] in LAUNCH_KEYS:
            del info[key]
    info["UILaunchStoryboardName"] = NAME
    fmt = plistlib.FMT_BINARY if data.startswith(b"bplist") else plistlib.FMT_XML
    path.write_bytes(plistlib.dumps(info, fmt=fmt, sort_keys=False))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--kit", type=Path)
    parser.add_argument("--sdk", default="iphoneos", choices=("iphoneos", "iphonesimulator"))
    args = parser.parse_args()
    install(args.app, args.kit, args.sdk)
