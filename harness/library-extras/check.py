"""Run the portable collection, playlist, version and credit policy tests."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def main():
    here = Path(__file__).resolve().parent
    with tempfile.TemporaryDirectory(prefix="library-extras-") as directory:
        for suite in ("collections", "playlist", "versions", "credits"):
            binary = Path(directory) / (suite + (".exe" if os.name == "nt" else ""))
            subprocess.run(
                [sys.executable, "-m", "ziglang", "cc", "-std=c11", "-Wall", "-Wextra",
                 "-Werror", str(here / (suite + ".c")), "-o", str(binary)],
                check=True,
                cwd=directory,
            )
            subprocess.run([str(binary)], check=True, cwd=directory)


if __name__ == "__main__":
    main()
