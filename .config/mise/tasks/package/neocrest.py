#!/usr/bin/env python3
"""Assemble a self-contained, isolated NeoCrest.app for Intel macOS (x86_64)."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))
from chromium_engine import ENGINE_HELPER_KINDS, ENGINE_HELPER_NAME, unknown_engine_helpers  # noqa: E402
import chromium_fork  # noqa: E402


PRODUCT_NAME = "NeoCrest"
BUNDLE_IDENTIFIER = "com.pauldavis.crest.neocrest"
FEED_URL = "https://raw.githubusercontent.com/BigBrotherJu/Crest/updates/neocrest-appcast.xml"
SPARKLE_PUBLIC_ED_KEY = "AyRD5rni5LGF9N7aVokA6E/TGRtHIx9BpPGu3ayU9Y8="
USER_DATA_SUBPATH = "Library/Application Support/NeoCrest/Chromium"

ENGINE_APP_ENTITLEMENTS = {
    "com.apple.security.cs.disable-library-validation": True,
    "com.apple.security.device.audio-input": True,
    "com.apple.security.device.bluetooth": True,
    "com.apple.security.device.camera": True,
    "com.apple.security.device.print": True,
    "com.apple.security.device.usb": True,
    "com.apple.security.personal-information.location": True,
    "com.apple.security.personal-information.photos-library": True,
}
LIBRARY_VALIDATION_ENTITLEMENT = "com.apple.security.cs.disable-library-validation"
JIT_ENTITLEMENT = "com.apple.security.cs.allow-jit"
BUNDLE_SUFFIXES = {".app", ".framework", ".xpc", ".appex", ".plugin", ".docktileplugin", ".bundle"}
MACHO_MAGICS = {b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca"}
ENGINE_ALERTS_HELPER_SUFFIX = "Alerts).app"
ENGINE_PRODUCT_NAMES = ("Chromium", "क्रोमियम")

LAUNCHER_SOURCE = r"""
#include <libgen.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char *argv[]) {
    char exe_buf[PATH_MAX];
    uint32_t size = sizeof(exe_buf);
    if (_NSGetExecutablePath(exe_buf, &size) != 0) {
        fprintf(stderr, "NeoCrest launcher: failed to resolve executable path\n");
        return 1;
    }
    char resolved[PATH_MAX];
    if (!realpath(exe_buf, resolved)) {
        strncpy(resolved, exe_buf, sizeof(resolved) - 1);
        resolved[sizeof(resolved) - 1] = '\0';
    }
    char *dir = dirname(resolved);
    char target[PATH_MAX];
    snprintf(target, sizeof(target), "%s/Chromium", dir);

    bool has_user_data_dir = false;
    char user_data_arg[PATH_MAX + 32];
    char **new_argv = calloc((size_t)argc + 2, sizeof(char *));
    if (!new_argv) {
        return 1;
    }
    new_argv[0] = target;
    int out = 1;
    for (int i = 1; i < argc; i++) {
        const char *dir_val = NULL;
        if (strncmp(argv[i], "--user-data-dir=", 16) == 0) {
            dir_val = argv[i] + 16;
        } else if (strcmp(argv[i], "--user-data-dir") == 0 && i + 1 < argc) {
            dir_val = argv[++i];
        }
        if (dir_val && dir_val[0] != '\0') {
            has_user_data_dir = true;
            if (dir_val[0] == '/') {
                snprintf(user_data_arg, sizeof(user_data_arg), "--user-data-dir=%s", dir_val);
            } else {
                char cwd[PATH_MAX];
                if (getcwd(cwd, sizeof(cwd))) {
                    snprintf(user_data_arg, sizeof(user_data_arg), "--user-data-dir=%s/%s", cwd, dir_val);
                } else {
                    snprintf(user_data_arg, sizeof(user_data_arg), "--user-data-dir=%s", dir_val);
                }
            }
            new_argv[out++] = user_data_arg;
        } else {
            new_argv[out++] = argv[i];
        }
    }

    const char *home = getenv("HOME");
    if (!has_user_data_dir && home && home[0] != '\0') {
        snprintf(user_data_arg, sizeof(user_data_arg), "--user-data-dir=%s/""" + USER_DATA_SUBPATH + r"""", home);
        new_argv[out++] = user_data_arg;
    }
    new_argv[out] = NULL;

    execv(target, new_argv);
    perror("NeoCrest launcher: execv Chromium failed");
    return 127;
}
"""


def is_macho(path: Path) -> bool:
    with path.open("rb") as stream:
        return stream.read(4) in MACHO_MAGICS


def engine_helpers(frameworks: Path):
    return sorted(
        path for path in frameworks.glob("*.framework/Versions/*/Helpers/*.app")
        if not path.parent.parent.is_symlink()
    )


def needs_jit(path: Path) -> bool:
    return path.stem.startswith(ENGINE_HELPER_NAME) and ENGINE_HELPER_KINDS.get(
        path.stem.removeprefix(ENGINE_HELPER_NAME), False
    )


def remove_engine_alerts_helper(frameworks: Path):
    for helper in engine_helpers(frameworks):
        if helper.stem.startswith(ENGINE_HELPER_NAME) and helper.name.endswith(ENGINE_ALERTS_HELPER_SUFFIX):
            shutil.rmtree(helper)


def identify_engine_helpers(frameworks: Path, engine_identity: str, identity: str):
    for helper in engine_helpers(frameworks):
        info_path = helper / "Contents/Info.plist"
        with info_path.open("rb") as stream:
            info = plistlib.load(stream)
        built = info["CFBundleIdentifier"]
        if not built.startswith(f"{engine_identity}.helper"):
            raise SystemExit(f"{helper.name} has unexpected identifier: {built}")
        info["CFBundleIdentifier"] = identity + built.removeprefix(engine_identity)
        with info_path.open("wb") as stream:
            plistlib.dump(info, stream)


def name_engine_helpers(frameworks: Path, product_name: str):
    for helper in engine_helpers(frameworks):
        if not helper.stem.startswith(ENGINE_HELPER_NAME):
            continue
        suffix = helper.stem.removeprefix(ENGINE_HELPER_NAME)
        with (helper / "Contents/Info.plist").open("rb") as stream:
            region = plistlib.load(stream)["CFBundleDevelopmentRegion"]
        strings = helper / f"Contents/Resources/{region}.lproj/InfoPlist.strings"
        strings.parent.mkdir(parents=True, exist_ok=True)
        strings.write_bytes(
            plistlib.dumps({"CFBundleDisplayName": f"{product_name} Helper{suffix}"}, fmt=plistlib.FMT_BINARY)
        )


def name_product_in_localized_info(resources: Path, product_name: str):
    for strings in sorted(resources.glob("*.lproj/InfoPlist.strings")):
        values = json.loads(
            subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(strings)])
        )
        values.pop("CFBundleGetInfoString", None)
        for key, value in values.items():
            if key.endswith("UsageDescription"):
                for name in ENGINE_PRODUCT_NAMES:
                    value = value.replace(name, product_name)
                values[key] = value
        strings.write_bytes(plistlib.dumps(values, fmt=plistlib.FMT_BINARY))


def minimum_system_version(engine_info: dict, ui_info: dict) -> str:
    versions = [info["LSMinimumSystemVersion"] for info in (engine_info, ui_info)]
    for version in versions:
        if not isinstance(version, str) or not re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", version):
            raise ValueError(f"Invalid minimum macOS version: {version!r}")
    return max(versions, key=lambda version: tuple(int(part) for part in version.split(".")))


def is_bundle_executable(path: Path) -> bool:
    if path.parent.name == "MacOS" and path.parent.parent.name == "Contents":
        return True
    return path.parent.parent.name == "Versions" and path.parent.parent.parent.name == f"{path.name}.framework"


def signing_order(output: Path):
    depth = lambda path: len(path.parts)
    code = [path for path in output.rglob("*") if not path.is_symlink()]
    loose = [path for path in code if path.is_file() and is_macho(path) and not is_bundle_executable(path)]
    bundles = [path for path in code if path.is_dir() and path.suffix in BUNDLE_SUFFIXES]
    return sorted(loose, key=depth, reverse=True) + sorted(bundles, key=depth, reverse=True)


def build_launcher(dest: Path, arch: str):
    with tempfile.TemporaryDirectory(prefix="neocrest-launcher-") as tmp:
        src = Path(tmp) / "launcher.c"
        src.write_text(LAUNCHER_SOURCE)
        cmd = [
            "clang",
            "-O2",
            "-Wall",
            "-Wextra",
            "-arch",
            arch,
            "-mmacosx-version-min=15.0",
            str(src),
            "-o",
            str(dest),
        ]
        subprocess.run(cmd, check=True)
    dest.chmod(0o755)


def sign_bundle(output: Path, identity: str):
    def codesign(path: Path, entitlements: dict | None = None):
        command = ["codesign", "--force", "--options", "runtime", "--sign", identity]
        with tempfile.TemporaryDirectory(prefix="neocrest-sign-") as temporary:
            if entitlements:
                plist = Path(temporary) / "entitlements.plist"
                plist.write_bytes(plistlib.dumps(entitlements))
                command += ["--entitlements", str(plist)]
            subprocess.run(command + [str(path)], check=True)

    for path in signing_order(output):
        entitlements = None
        if path.is_dir() and path.suffix in {".app", ".xpc"}:
            entitlements = {LIBRARY_VALIDATION_ENTITLEMENT: True}
            if needs_jit(path):
                entitlements[JIT_ENTITLEMENT] = True
        codesign(path, entitlements)

    # Contents/MacOS/Chromium is a sibling executable alongside CFBundleExecutable (NeoCrest),
    # so sign it explicitly before sealing the outer .app bundle.
    codesign(output / "Contents/MacOS/Chromium", ENGINE_APP_ENTITLEMENTS)
    codesign(output, ENGINE_APP_ENTITLEMENTS)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--browser", required=True, type=Path, help="Prebuilt Chromium.app with Crest overlay")
    parser.add_argument("--ui", required=True, type=Path, help="Built CrestChromiumUIProduct.framework")
    parser.add_argument("--core", required=True, type=Path, help="Published CrestCore.Native.dylib")
    parser.add_argument("--signing-identity", required=True, help="Code signing identity hash/name or '-' for ad-hoc")
    parser.add_argument("--arch", default="x86_64", choices=("x86_64", "arm64"), help="Target architecture")
    parser.add_argument("--output", required=True, type=Path, help="Output NeoCrest.app path")
    args = parser.parse_args()

    repo = Path(__file__).resolve().parents[4]
    browser = args.browser.resolve()
    ui = args.ui.resolve()
    core = args.core.resolve()
    output = args.output.resolve()

    if not args.output.is_absolute():
        raise SystemExit(f"Output path must be absolute: {args.output}")
    if output.suffix != ".app":
        raise SystemExit(f"Output path must end with .app: {output}")
    if output.is_relative_to(Path("/Applications")) or output.is_relative_to(repo):
        raise SystemExit(f"Refusing to package inside /Applications or the repository: {output}")
    if output.exists():
        raise SystemExit(f"Output path already exists: {output}")
    chromium_fork.require_crest_launch(browser)

    output.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["cp", "-cR", str(browser), str(output)], check=True)

    frameworks = output / "Contents/Frameworks"
    subprocess.run(["ditto", str(ui), str(frameworks / ui.name)], check=True)
    shutil.copy2(core, frameworks / "CrestCore.Native.dylib")

    resources = output / "Contents/Resources"
    resources.mkdir(exist_ok=True)
    for resource in (ui / "Resources").iterdir():
        if resource.name == "Info.plist":
            continue
        subprocess.run(["ditto", str(resource), str(resources / resource.name)], check=True)

    sparkle = ui.parent / "Sparkle.framework"
    dock_plugin = ui.parent / "CrestDockTilePlugin.docktileplugin"
    agent_helper = ui.parent / "crest-browser"
    icon = resources / "Crest.icns"

    for required in (sparkle, dock_plugin, agent_helper, icon):
        if not required.exists():
            raise SystemExit(f"Missing required build product: {required}")

    subprocess.run(["ditto", str(sparkle), str(frameworks / "Sparkle.framework")], check=True)
    plugins = output / "Contents/PlugIns"
    plugins.mkdir(exist_ok=True)
    subprocess.run(["ditto", str(dock_plugin), str(plugins / dock_plugin.name)], check=True)
    helpers = output / "Contents/Helpers"
    helpers.mkdir(exist_ok=True)
    shutil.copy2(agent_helper, helpers / agent_helper.name)
    shutil.copy2(icon, resources / "app.icns")

    (resources / "Crest-Native-Host").write_text("Native NeoCrest host composition.\n")
    (resources / "Crest-App-Owned-Host").write_text("NeoCrest starts engines on demand.\n")
    shutil.copy2(repo / "CrestEngines/Chromium/ThirdParty/Mori-LICENSE", resources / "Crest-Mori-LICENSE.txt")

    # Build native launcher wrapper that redirects --user-data-dir to NeoCrest's isolated folder.
    build_launcher(output / "Contents/MacOS" / PRODUCT_NAME, args.arch)

    info_path = output / "Contents/Info.plist"
    with info_path.open("rb") as stream:
        info = plistlib.load(stream)
    engine_identity = info["CFBundleIdentifier"]
    with (ui / "Resources/Info.plist").open("rb") as stream:
        ui_info = plistlib.load(stream)
    with (repo / "CrestMac/Configuration/Crest-Info.plist").open("rb") as stream:
        crest_info = plistlib.load(stream)

    info["CFBundleIdentifier"] = BUNDLE_IDENTIFIER
    info["CFBundleDisplayName"] = PRODUCT_NAME
    info["CFBundleName"] = PRODUCT_NAME
    info["CFBundleExecutable"] = PRODUCT_NAME
    info["CrestChromiumEngineVersion"] = info["CFBundleShortVersionString"]
    info["CFBundleShortVersionString"] = ui_info["CFBundleShortVersionString"]
    info["CFBundleVersion"] = ui_info["CFBundleVersion"]
    info["LSMinimumSystemVersion"] = minimum_system_version(info, ui_info)
    info["CFBundleIconFile"] = "Crest"
    info["CFBundleIconName"] = "Crest"
    info["NSDockTilePlugIn"] = "CrestDockTilePlugin.docktileplugin"
    info["CrestAppIconPreferenceDomain"] = BUNDLE_IDENTIFIER
    info.pop("NSAppleScriptEnabled", None)
    info.pop("OSAScriptingDefinition", None)
    info.pop("CrestCloudKitContainerIdentifier", None)

    for key, value in crest_info.items():
        if isinstance(value, str) and "$(" in value:
            continue
        if (
            key.startswith("SU")
            or key.endswith("UsageDescription")
            or key in ("CFBundleURLTypes", "CFBundleDocumentTypes")
        ):
            info[key] = value

    info["SUFeedURL"] = FEED_URL
    info["SUPublicEDKey"] = SPARKLE_PUBLIC_ED_KEY
    info["CrestDefaultUpdateChannel"] = "stable"
    info["SUEnableAutomaticChecks"] = True
    info["SUAutomaticallyUpdate"] = False

    with info_path.open("wb") as stream:
        plistlib.dump(info, stream)

    if unknown := unknown_engine_helpers(engine_helpers(frameworks)):
        raise SystemExit(f"Unknown engine helpers: {unknown}")
    remove_engine_alerts_helper(frameworks)
    identify_engine_helpers(frameworks, engine_identity, BUNDLE_IDENTIFIER)
    name_engine_helpers(frameworks, PRODUCT_NAME)
    name_product_in_localized_info(resources, PRODUCT_NAME)

    sign_bundle(output, args.signing_identity)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", "--verbose=2", str(output)], check=True)

    for binary in (
        output / "Contents/MacOS" / PRODUCT_NAME,
        output / "Contents/MacOS/Chromium",
        output / "Contents/Frameworks/CrestChromiumUIProduct.framework/CrestChromiumUIProduct",
        output / "Contents/Frameworks/CrestCore.Native.dylib",
    ):
        subprocess.run(["lipo", str(binary), "-verify_arch", args.arch], check=True)

    print(f"Packaged and verified {output} ({args.arch})")


if __name__ == "__main__":
    if sys.platform != "darwin":
        raise SystemExit("package/neocrest.py requires macOS.")
    main()
