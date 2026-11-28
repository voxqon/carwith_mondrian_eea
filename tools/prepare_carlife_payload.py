"""Verify the signed Xiaomi CarLife APK and the ARM64 entries Android installs."""

import hashlib
import json
import re
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MODULE = ROOT
SOURCE = ROOT / "payloads/CarLife_xiaomi_8.8.5_274.apk"
CARLIFE_SHA = "9d0b7eee4b1a27eda01fb16051cdfe036cb6a5a73bad9294cade1bb725aab82f"
CARLIFE_CERT = "509e03e376b676b25adc41c3dbda6dfa5d0ff12dba1c8c0ca32ad110eea78667"
CARLIFE_TARGET = "apps/CarLife.apk"
CARLIFE_NATIVE_SHA = "420c6de2436243a6d09889e1d6e50fae5aea6aa3224e8cd007f6c04053f1ba78"


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def native_hashes():
    data = (MODULE / "carlife-native.sha256").read_bytes()
    if sha256(data) != CARLIFE_NATIVE_SHA:
        raise ValueError("CarLife native checksum manifest mismatch")
    return {
        "lib/arm64-v8a/" + name: digest
        for digest, name in (line.split("  ", 1) for line in data.decode("ascii").splitlines())
    }


def prepare():
    data = SOURCE.read_bytes()
    if sha256(data) != CARLIFE_SHA:
        raise ValueError("CarLife input hash mismatch")
    native = {}
    with zipfile.ZipFile(SOURCE) as archive:
        assert archive.testzip() is None
        for name in sorted(archive.namelist()):
            if not name.startswith("lib/"):
                continue
            if not re.fullmatch(r"lib/arm64-v8a/[A-Za-z0-9_.+-]+\.so", name):
                raise ValueError(f"Unexpected native entry: {name}")
            native[name] = sha256(archive.read(name))
    assert len(native) == 49
    assert native == native_hashes(), "CarLife native entry hash mismatch"
    provenance = {
        "package": "com.baidu.carlife.xiaomi",
        "app_name": "智能车载百度CarLife+组件",
        "version_name": "8.8.5",
        "version_code": 274,
        "minimum_version_code_required_by_carwith": 220,
        "sha256": CARLIFE_SHA,
        "signer_certificate_sha256": CARLIFE_CERT,
        "signature_verification": "Android SDK Build-Tools 34.0.0 apksigner: v1 and v2 verified for SDK 23-35",
        "downloaded": "2026-11-28",
        "source_kind": "User-supplied APK from a public Voyager HyperOS Update Telegram post",
        "source_page": "https://t.me/VoyagerMIUIUpdate/17022",
        "source_file_name": "智能车载百度CarLife+组件_8.8.5.apk",
        "publisher_certificate_cross_check": {
            "source_page": "https://carlife.baidu.com/carlife/carowner",
            "store_page": "https://mobile.baidu.com/item?pid=1486333&source=appbaidu",
            "apk_source": "https://gdown.baidu.com/appcenter/pkg/upload/44f05df5003ea4221a7a6697b525d4f8?prodid=2",
            "reference_package": "com.baidu.carlife",
            "reference_version": "8.9.5 (283)",
            "certificate_matches": True,
            "note": "The publisher APK is only a signing reference and is not bundled.",
        },
        "modified_or_resigned": False,
        "extract_native_libs": True,
        "native_library_entries": len(native),
        "native_checksum_sha256": CARLIFE_NATIVE_SHA,
        "device_validation": "Pending",
    }
    return native, provenance


if __name__ == "__main__":
    native, provenance = prepare()
    print(json.dumps({
        "apk_sha256": CARLIFE_SHA,
        "native_entries": len(native),
        "native_checksum_sha256": provenance["native_checksum_sha256"],
    }, indent=2))
