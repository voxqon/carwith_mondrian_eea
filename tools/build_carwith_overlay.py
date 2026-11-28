"""Build the read-only APatch layer containing just the original service JAR."""

import argparse
import hashlib
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
JAR_SOURCE = ROOT / "payloads/miui.car.server.jar"
JAR_SHA = "292e38490c907831a0cfde59db383418da34b32d0d102a52ca6ce98e190285f3"
LAYER_JAR = "system_ext/framework/miui.car.server.jar"


def build_layer(image, mkfs=None):
    mkfs = mkfs or os.environ.get("EROFS_MKFS") or shutil.which("mkfs.erofs")
    if not mkfs:
        raise ValueError("Set EROFS_MKFS to mkfs.erofs with --file-contexts support")
    image = image.resolve()
    image.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="cw-erofs-") as temporary:
        stage = Path(temporary)
        source = stage / "source"
        target = source / LAYER_JAR
        target.parent.mkdir(parents=True)
        jar = JAR_SOURCE.read_bytes()
        if hashlib.sha256(jar).hexdigest() != JAR_SHA:
            raise ValueError("Original service JAR hash mismatch")
        target.write_bytes(jar)
        for directory in (source, target.parent.parent, target.parent):
            directory.chmod(0o755)
        target.chmod(0o644)
        contexts = stage / "file_contexts"
        contexts.write_text("/.* u:object_r:system_file:s0\n", encoding="ascii")
        subprocess.run([
            mkfs, "-b4096", "--all-root", "-T1793318400", "-U3ed095d0-12a6-4f9a-94b2-3eeb94a37fb7",
            f"--file-contexts={contexts}", str(image), str(source),
        ], check=True)
    data = image.read_bytes()
    # EROFS can store the final block inline, apart from the rest of the JAR.
    full_blocks = len(jar) // 4096 * 4096
    if data[1024:1028] != bytes.fromhex("e2e1f5e0") or (
        jar[:full_blocks] not in data or jar[full_blocks:] not in data
    ):
        raise ValueError("APatch image does not contain the original uncompressed service JAR")
    return data


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "dist/carwith-layer.img")
    parser.add_argument("--mkfs")
    args = parser.parse_args()
    data = build_layer(args.output, args.mkfs)
    print(f"{hashlib.sha256(data).hexdigest()}  {args.output}")
