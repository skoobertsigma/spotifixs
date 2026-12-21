"""Prepare the single password-protected ZIP uploaded by the test workflow."""
import os
from pathlib import Path
import zipfile

import pyzipper


def main():
    password = os.environ.pop("ZIP_PASSWORD", "").encode("utf-8")
    if not password:
        raise SystemExit("Missing test archive password")
    files = list(Path("out").glob("*.ipa"))
    if len(files) != 1 or not files[0].is_file() or files[0].is_symlink():
        raise SystemExit("Expected one built IPA")
    source = files[0]
    with zipfile.ZipFile(source) as app:
        if os.environ.get("REMOVE_PLUGINS") == "true" and any(
            part == "PlugIns" or part.endswith(".appex") for name in app.namelist() for part in name.split("/")
        ):
            raise SystemExit("The build still contains an app extension")

    # IPAs are already compressed. Store the file once, then verify before publishing.
    output = Path("out/Spotifix.zip")
    with pyzipper.AESZipFile(output, "x", compression=pyzipper.ZIP_STORED) as archive:
        archive.setpassword(password)
        archive.setencryption(pyzipper.WZ_AES, nbits=256)
        archive.write(source, "Spotifix.ipa")
    with pyzipper.AESZipFile(output) as archive:
        entry, = archive.infolist()
        if not entry.flag_bits & 1 or entry.wz_aes_strength != 3 or entry.file_size != source.stat().st_size:
            raise SystemExit("Archive protection check failed")
        archive.setpassword(password)
        if archive.testzip() is not None:
            raise SystemExit("Archive integrity check failed")


if __name__ == "__main__":
    main()
