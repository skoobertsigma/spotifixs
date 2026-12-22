"""Prepare the pinned static iOS ONNX Runtime from Microsoft's NuGet distribution.

    python3 scripts/echo-six-runtime.py /path/to/runtime
    SG_ECHO_ORT=/path/to/runtime make release ...

The six-source weights are never part of the IPA. --test also exercises the
native integration against the published graph on the Mac build host.
"""
import argparse
import hashlib
import io
from pathlib import Path
import platform
import subprocess
import urllib.request
import zipfile

VERSION = "1.23.2"
PACKAGE = f"https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/{VERSION}/microsoft.ml.onnxruntime.{VERSION}.nupkg"
RUNTIME_SHA = "25fe172f7fcdf34f2b5b02c8b997f6b88abc282956849d4af4335af23d0c4e4a"
MODEL = ("https://huggingface.co/StemSplitio/htdemucs-6s-onnx/resolve/"
         "49df9b6989cf2150840ea65b0bef77a2e471b678/htdemucs_6s_fp16weights.onnx")
MODEL_SHA = "7ce55792e2231c93fbf92de95f5fd5b3a5e6c89f7db690dfd693e8f1dce56869"


def checked(url, digest, path):
    if not path.exists() or hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        with urllib.request.urlopen(url, timeout=120) as response:
            data = response.read(140_000_000)
        if hashlib.sha256(data).hexdigest() != digest:
            raise ValueError(f"Unexpected contents of {path.name}")
        path.write_bytes(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--test", action="store_true")
    args = parser.parse_args()
    folder = args.destination.resolve()
    folder.mkdir(parents=True, exist_ok=True)
    package = folder / "runtime.nupkg"
    checked(PACKAGE, RUNTIME_SHA, package)
    with zipfile.ZipFile(package) as outer:
        (folder / "ThirdPartyNotices.txt").write_bytes(outer.read("ThirdPartyNotices.txt"))
        with zipfile.ZipFile(io.BytesIO(outer.read("runtimes/ios/native/onnxruntime.xcframework.zip"))) as ios:
            prefix = "onnxruntime.xcframework/ios-arm64/onnxruntime.framework/"
            (folder / "libEchoSix.a").write_bytes(ios.read(prefix + "onnxruntime"))
            for name in ["onnxruntime_c_api.h", "onnxruntime_ep_c_api.h"]:
                (folder / name).write_bytes(ios.read(prefix + "Headers/" + name))
        if not args.test:
            return
        arch = "arm64" if platform.machine() == "arm64" else "x64"
        dylib = folder / f"libonnxruntime.{VERSION}.dylib"
        dylib.write_bytes(outer.read(f"runtimes/osx-{arch}/native/libonnxruntime.dylib"))
    model = folder / "htdemucs_6s_fp16weights.onnx"
    checked(MODEL, MODEL_SHA, model)
    binary = folder / "six-test"
    subprocess.run(["xcrun", "clang", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror",
                    "-isystem", folder, "harness/echo-stage/six.c", "-DSIX_MODEL=1",
                    "-Wl,-rpath," + str(folder), dylib, "-o", binary], check=True)
    subprocess.run([binary, model], check=True)


if __name__ == "__main__":
    main()
