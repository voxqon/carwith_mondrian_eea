"""Build verified install and source archives without modifying a device."""

import argparse
import hashlib
import json
import shutil
import stat
import tempfile
import zipfile
from pathlib import Path
from build_carwith_overlay import JAR_SHA, JAR_SOURCE, build_layer
from prepare_carlife_payload import CARLIFE_SHA, MODULE, ROOT, SOURCE as CARLIFE_SOURCE, prepare

COMPONENTS = ROOT / "payloads"
OUT_DIR = ROOT / "dist"
VERSION = dict(line.split("=", 1) for line in (MODULE / "module.prop").read_text().splitlines())["version"]
STEM = f"CarWith_mondrian_EEA_OS3.0.2.0_v{VERSION}"
PAYLOADS = {
    "product/app/CarWith/CarWith.apk": (
        COMPONENTS / "CarWith_4.0.23-20261016.apk",
        "23bc945cdca484e8a5e52325ccfa33b91dcd09b540000ee994fc9799b4d1b54d",
    ),
    "system_ext/framework/miui.car.server.jar": (JAR_SOURCE, JAR_SHA),
    "product/app/CarLife/CarLife.apk": (CARLIFE_SOURCE, CARLIFE_SHA),
}
CORE_HASHES = {
    "/system/framework/framework.jar": "6e961ac72a73285005fc68c87e714a18b910a5cb6bbfc13d6bc120ad350de5d7",
    "/system/framework/services.jar": "5fea9ffbfcd324a11dca6b5cdb15730d5c33dcd98e3e70ce85d7ca031d4bfd1a",
    "/system_ext/framework/miui-framework.jar": "b69066e56a7f428effaba2ac36e2a0246c8fe2f48e87df705ab0e42562196422",
    "/system_ext/framework/miui-services.jar": "101ab36c77214b7b451828b4a53d7ac0a6590c98183f05e3426bf3f490b47cf1",
}
PINNED_SOURCES = {
    "META-INF/com/google/android/update-binary": "bcf4b1d9913f3af17755569c853e0b5a75b8005f6a18eb3f86dadcc0e968c29d",
    "licenses/Magisk-GPL-3.0.txt": "589ed823e9a84c56feb95ac58e7cf384626b9cbf4fda2a907bc36e103de1bad2",
    "licenses/Lucide-ISC.txt": "1e7290b35280a048667bbf0ebabac1c7fd52a75300e8b2946ac165715997f2bc",
}
# Explicit lists keep local notes, device scripts and temporary files out of releases.
RUNTIME_FILES = (
    "action.sh", "boot-guard.sh", "control.sh", "customize.sh", "lib.sh",
    "module.prop", "post-mount.sh", "service.sh", "skip_mount", "uninstall.sh",
    "META-INF/com/google/android/update-binary",
    "META-INF/com/google/android/updater-script",
    "LICENSE", "THIRD_PARTY_NOTICES.md",
    "licenses/Magisk-GPL-3.0.txt", "licenses/Lucide-ISC.txt",
    "webroot/app.js", "webroot/config.json", "webroot/index.html",
    "webroot/style.css", "webroot/assets/carwith.png", "webroot/assets/icons.svg",
)
BUILD_FILES = (
    "build_carwith_module.py", "build_carwith_overlay.py", "prepare_carlife_payload.py",
    "test_carwith_module.sh", "test_carwith_backend.sh", "test_carwith_install.sh", "test_carwith_webui.cjs",
    "README_carwith.md",
)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read_verified(source, expected):
    data = source.read_bytes()
    if digest(data) != expected:
        raise ValueError(f"Input hash mismatch: {source}")
    return data


def system_payloads():
    native, carlife = prepare()
    payloads = {name: read_verified(source, sha) for name, (source, sha) in PAYLOADS.items()}
    with zipfile.ZipFile(CARLIFE_SOURCE) as archive:
        for name in native:
            target = f"product/app/CarLife/lib/arm64/{Path(name).name}"
            payloads[target] = archive.read(name)
    return payloads, native, carlife


def normalized(path):
    data = path.read_bytes()
    if path.suffix in (".sh", ".md", ".txt", ".json", ".html", ".css", ".js", ".cjs", ".py", ".prop", ".svg", ".sha256") or path.name in ("updater-script", "update-binary", "skip_mount", ".gitignore", ".gitattributes"):
        data = data.replace(b"\r\n", b"\n")
        assert not data.startswith(b"\xef\xbb\xbf"), f"Unexpected BOM: {path}"
    return data


def checksums(contents):
    return "".join(f"{digest(data)}  {name}\n" for name, data in sorted(contents.items())).encode("ascii")


def write_archive(path, contents):
    path.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name, data in sorted(contents.items()):
            info = zipfile.ZipInfo(name, date_time=(2026, 10, 30, 0, 0, 0))
            info.create_system = 3
            mode = 0o755 if name.endswith(".sh") or name.endswith("/update-binary") else 0o644
            info.external_attr = (stat.S_IFREG | mode) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, data, compresslevel=9)
    with zipfile.ZipFile(path) as archive:
        assert archive.testzip() is None
        assert len(archive.namelist()) == len(set(archive.namelist())) == len(contents)
        for name, data in contents.items():
            assert archive.read(name) == data, f"Archive mismatch: {name}"
        if "SHA256SUMS.txt" in contents:
            for line in archive.read("SHA256SUMS.txt").decode().splitlines():
                expected, name = line.split("  ", 1)
                assert digest(archive.read(name)) == expected
    sha = digest(path.read_bytes())
    path.with_suffix(".zip.sha256").write_text(f"{sha}  {path.name}\n", encoding="ascii", newline="\n")
    return {"zip": path.name, "size": path.stat().st_size, "sha256": sha, "entries": len(contents)}


def build_source():
    names = (*RUNTIME_FILES, "README.md", "carlife-native.sha256", ".gitignore", ".gitattributes")
    contents = {name: normalized(MODULE / name) for name in names}
    contents.update({f"tools/{name}": normalized(ROOT / "tools" / name) for name in BUILD_FILES})
    for source, expected in PAYLOADS.values():
        contents[f"payloads/{source.name}"] = read_verified(source, expected)
    return write_archive(OUT_DIR / f"{STEM}_source.zip", contents)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-only", action="store_true", help="Package source and original APK/JAR inputs without EROFS tools")
    args = parser.parse_args()
    for name, expected in PINNED_SOURCES.items():
        if digest(normalized(MODULE / name)) != expected:
            raise ValueError(f"Upstream file hash mismatch: {name}")
    missing = [str(source) for source, _ in PAYLOADS.values() if not source.is_file()]
    if missing:
        parser.error("Missing original inputs (see tools/README_carwith.md):\n" + "\n".join(missing))
    if args.source_only:
        print(json.dumps(build_source(), indent=2))
        return
    system_files, native, carlife = system_payloads()
    payload_contents = {f"overlay/{name}": data for name, data in system_files.items()}
    with tempfile.TemporaryDirectory(prefix="cw-release-") as temporary:
        layer = build_layer(Path(temporary) / "carwith-layer.img", system_files)
    layer_sha = digest(layer)
    payload_contents["carwith-layer.img"] = layer
    payload_contents["carwith-layer.sha256"] = f"{layer_sha}\n".encode("ascii")
    manifest = {
        "module_id": "carwith_mondrian_eea",
        "module_version": VERSION,
        "default_deployment": "on",
        "modified_or_resigned": False,
        "apatch_mount": "Read-only EROFS + OverlayFS for /product/app and /system_ext/framework.",
        "layer_sha256": layer_sha,
        "app_installation": "Original APKs scanned as system apps from /product/app on first reboot.",
        "jar_source_rom": "mondrian_images_OS3.0.8.0.VMNCNXM_20260601.0000.00_15.0_cn_dd8b3061a3.tgz",
        "jar_source_rom_sha256": "bdf0e0889fb4722f15862eaedf1e6e15a4bb84a4cdaf029ebedc3a512922c668",
        "target_rom": "mondrian_eea_global_images_OS3.0.2.0.VMNEUXM_20260319.0000.00_15.0_eea_b3e48db574.tgz",
        "target_rom_sha256": "43f6b6c97db407304ee711d116f231435e65c3aaef92e2bd91f63fdc7964050d",
        "target_core_sha256": CORE_HASHES,
        "carwith": {
            "package": "com.miui.carlink",
            "version_name": "4.0.23-20261016",
            "version_code": 104000023,
            "source_kind": "Original signed APK from an existing installation on the target mondrian EEA.",
            "signer_certificate_sha256": "c9009d01ebf9f5d0302bc71b2fe9aa9a47a432bba17308a3111b75d7b2149025",
        },
        "carlife": carlife,
        "files": [
            {"path": f"/{path}", "sha256": sha, "size": len(system_files[path])}
            for path, (_, sha) in PAYLOADS.items()
        ],
        "carlife_apk_native_entries": [
            {"path": path, "sha256": sha}
            for path, sha in native.items()
        ],
        "validation_scope": "Host checks only for this release; device and head-unit validation pending.",
    }
    contents = {name: normalized(MODULE / name) for name in RUNTIME_FILES}
    contents["carlife-native.sha256"] = normalized(MODULE / "carlife-native.sha256")
    payload_contents["carlife-native.sha256"] = contents["carlife-native.sha256"]
    contents.update(payload_contents)
    contents["payload-manifest.json"] = (json.dumps(manifest, ensure_ascii=False, indent=2) + "\n").encode()
    contents["payload.sha256"] = checksums(payload_contents)
    contents["SHA256SUMS.txt"] = checksums(contents)
    install = write_archive(OUT_DIR / f"{STEM}_Magisk_APatch_WebUI.zip", contents)
    source = build_source()
    shutil.copyfile(MODULE / "README.md", OUT_DIR / "CarWith_Module_使用说明.md")
    report = {
        "install": install, "source": source,
        "payloads_verified": True, "carlife_native_entries_verified": len(native),
        "layer_sha256": layer_sha,
        "archive_checksums_verified": True, "default_deployment": "on", "device_tested": False,
    }
    (OUT_DIR / f"{STEM}_verification.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n"
    )
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
