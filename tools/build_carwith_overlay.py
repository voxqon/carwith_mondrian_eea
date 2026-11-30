"""Build the read-only APatch layer with the original apps and service JAR."""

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


def build_layer(image, payloads, mkfs=None):
    mkfs = mkfs or os.environ.get("EROFS_MKFS") or shutil.which("mkfs.erofs")
    if not mkfs:
        raise ValueError("Set EROFS_MKFS to mkfs.erofs with --file-contexts support")
    image = image.resolve()
    image.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="cw-erofs-") as temporary:
        stage = Path(temporary)
        source = stage / "source"
        for name, data in payloads.items():
            target = source / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
            target.chmod(0o644)
        for directory in (source, *(path for path in source.rglob("*") if path.is_dir())):
            directory.chmod(0o755)
        contexts = stage / "file_contexts"
        contexts.write_text("/.* u:object_r:system_file:s0\n", encoding="ascii")
        subprocess.run([
            mkfs, "-b4096", "--all-root", "-T1793318400", "-U3ed095d0-12a6-4f9a-94b2-3eeb94a37fb7",
            f"--file-contexts={contexts}", str(image), str(source),
        ], check=True)
    data = image.read_bytes()
    if data[1024:1028] != bytes.fromhex("e2e1f5e0"):
        raise ValueError("Invalid APatch EROFS image")
    return data


if __name__ == "__main__":
    from build_carwith_module import system_payloads

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "dist/carwith-layer.img")
    parser.add_argument("--mkfs")
    args = parser.parse_args()
    data = build_layer(args.output, system_payloads()[0], args.mkfs)
    print(f"{hashlib.sha256(data).hexdigest()}  {args.output}")
