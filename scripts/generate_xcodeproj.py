#!/usr/bin/env python3
"""
Generate a clean, standard Xcode project (GeminiTTS.xcodeproj) and a minimalist
1024x1024 AppIcon PNG without requiring xcodegen or external dependencies.
"""
import hashlib
import os
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP_NAME = "GeminiTTS"
TEST_NAME = "GeminiTTSTests"
BUNDLE_ID = "com.geminitts.studio"


def make_id(seed: str) -> str:
    return hashlib.sha1(seed.encode("utf-8")).hexdigest()[:24].upper()


def generate_app_icon(output_path: Path, size: int = 1024) -> None:
    """Create a crisp minimalist indigo icon with 5 clean rounded waveform bars."""
    bg_r, bg_g, bg_b = 37, 99, 235  # #2563EB (matching AccentColor)
    bar_spec = [
        # (center_x_ratio, height_ratio)
        (0.24, 0.24),
        (0.37, 0.44),
        (0.50, 0.62),
        (0.63, 0.44),
        (0.76, 0.24),
    ]
    bar_w = int(size * 0.072)
    half_w = bar_w / 2.0
    cy = size / 2.0

    rows = []
    for y in range(size):
        row = bytearray(1 + size * 3)
        row[0] = 0  # PNG filter type 0
        # subtle top-to-bottom depth shift (very clean, restrained)
        t = y / (size - 1)
        r_bg = int(bg_r * (1.06 - 0.14 * t))
        g_bg = int(bg_g * (1.06 - 0.14 * t))
        b_bg = min(255, int(bg_b * (1.04 - 0.10 * t)))
        for x in range(size):
            inside_bar = False
            for cx_ratio, h_ratio in bar_spec:
                cx = size * cx_ratio
                half_h = size * h_ratio / 2.0
                dx = abs(x - cx)
                dy = abs(y - cy)
                if dx <= half_w and dy <= half_h:
                    if dy <= half_h - half_w:
                        inside_bar = True
                        break
                    # rounded cap
                    cap_dy = dy - (half_h - half_w)
                    if dx * dx + cap_dy * cap_dy <= half_w * half_w:
                        inside_bar = True
                        break
            idx = 1 + x * 3
            if inside_bar:
                row[idx] = 255
                row[idx + 1] = 255
                row[idx + 2] = 255
            else:
                row[idx] = max(0, min(255, r_bg))
                row[idx + 1] = max(0, min(255, g_bg))
                row[idx + 2] = max(0, min(255, b_bg))
        rows.append(bytes(row))

    raw = b"".join(rows)

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b"")
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(png)


def collect_swift_files(base_dir: Path) -> list[Path]:
    return sorted(base_dir.rglob("*.swift"))


def build_pbxproj() -> str:
    app_dir = ROOT / APP_NAME
    test_dir = ROOT / TEST_NAME

    app_swift_files = collect_swift_files(app_dir)
    test_swift_files = collect_swift_files(test_dir)
    assets_rel = f"{APP_NAME}/Resources/Assets.xcassets"
    info_plist_rel = f"{APP_NAME}/Resources/Info.plist"
    voice_samples_rel = f"{APP_NAME}/Resources/VoiceSamples"

    # Fixed deterministic IDs
    ids = {
        "project": make_id("project"),
        "mainGroup": make_id("mainGroup"),
        "productsGroup": make_id("productsGroup"),
        "appGroup": make_id("appGroup"),
        "testGroup": make_id("testGroup"),
        "appProduct": make_id("appProduct"),
        "testProduct": make_id("testProduct"),
        "appTarget": make_id("appTarget"),
        "testTarget": make_id("testTarget"),
        "appSourcesPhase": make_id("appSourcesPhase"),
        "appResourcesPhase": make_id("appResourcesPhase"),
        "appFrameworksPhase": make_id("appFrameworksPhase"),
        "testSourcesPhase": make_id("testSourcesPhase"),
        "testResourcesPhase": make_id("testResourcesPhase"),
        "testFrameworksPhase": make_id("testFrameworksPhase"),
        "projectConfigList": make_id("projectConfigList"),
        "projectDebug": make_id("projectDebug"),
        "projectRelease": make_id("projectRelease"),
        "appConfigList": make_id("appConfigList"),
        "appDebug": make_id("appDebug"),
        "appRelease": make_id("appRelease"),
        "testConfigList": make_id("testConfigList"),
        "testDebug": make_id("testDebug"),
        "testRelease": make_id("testRelease"),
        "assetsRef": make_id("assetsRef"),
        "assetsBuild": make_id("assetsBuild"),
        "voiceSamplesRef": make_id("voiceSamplesRef"),
        "voiceSamplesBuild": make_id("voiceSamplesBuild"),
        "infoPlistRef": make_id("infoPlistRef"),
        "targetDep": make_id("targetDep"),
        "containerProxy": make_id("containerProxy"),
    }

    file_refs = []
    build_files = []
    app_source_builds = []
    test_source_builds = []

    # Build nested group hierarchy for app & test files
    group_children: dict[str, list[tuple[str, str]]] = {
        APP_NAME: [],
        TEST_NAME: [],
    }
    group_ids: dict[str, str] = {
        APP_NAME: ids["appGroup"],
        TEST_NAME: ids["testGroup"],
    }

    def ensure_group(rel_dir: str) -> str:
        if rel_dir in group_ids:
            return group_ids[rel_dir]
        gid = make_id(f"group:{rel_dir}")
        group_ids[rel_dir] = gid
        group_children[rel_dir] = []
        parent = str(Path(rel_dir).parent)
        parent_gid = ensure_group(parent)
        group_children[parent].append((gid, Path(rel_dir).name))
        return gid

    for path in app_swift_files:
        rel = path.relative_to(ROOT).as_posix()
        fid = make_id(f"fileref:{rel}")
        bid = make_id(f"buildfile:{rel}")
        file_refs.append((fid, path.name, rel, "sourcecode.swift"))
        build_files.append((bid, fid, path.name, "Sources"))
        app_source_builds.append((bid, path.name))
        parent_rel = path.parent.relative_to(ROOT).as_posix()
        ensure_group(parent_rel)
        group_children[parent_rel].append((fid, path.name))

    # Assets, bundled VoiceSamples folder, & Info.plist
    ensure_group(f"{APP_NAME}/Resources")
    file_refs.append((ids["assetsRef"], "Assets.xcassets", assets_rel, "folder.assetcatalog"))
    build_files.append((ids["assetsBuild"], ids["assetsRef"], "Assets.xcassets", "Resources"))
    group_children[f"{APP_NAME}/Resources"].append((ids["assetsRef"], "Assets.xcassets"))

    if (ROOT / voice_samples_rel).exists():
        file_refs.append((ids["voiceSamplesRef"], "VoiceSamples", voice_samples_rel, "folder"))
        build_files.append((ids["voiceSamplesBuild"], ids["voiceSamplesRef"], "VoiceSamples", "Resources"))
        group_children[f"{APP_NAME}/Resources"].append((ids["voiceSamplesRef"], "VoiceSamples"))

    file_refs.append((ids["infoPlistRef"], "Info.plist", info_plist_rel, "text.plist.xml"))
    group_children[f"{APP_NAME}/Resources"].append((ids["infoPlistRef"], "Info.plist"))

    for path in test_swift_files:
        rel = path.relative_to(ROOT).as_posix()
        fid = make_id(f"fileref:{rel}")
        bid = make_id(f"buildfile:{rel}")
        file_refs.append((fid, path.name, rel, "sourcecode.swift"))
        build_files.append((bid, fid, path.name, "Sources"))
        test_source_builds.append((bid, path.name))
        parent_rel = path.parent.relative_to(ROOT).as_posix()
        ensure_group(parent_rel)
        group_children[parent_rel].append((fid, path.name))

    lines = []
    lines.append("// !$*UTF8*$!")
    lines.append("{")
    lines.append("\tarchiveVersion = 1;")
    lines.append("\tclasses = {")
    lines.append("\t};")
    lines.append("\tobjectVersion = 56;")
    lines.append("\tobjects = {")
    lines.append("")

    # PBXBuildFile
    lines.append("/* Begin PBXBuildFile section */")
    for bid, fid, name, phase in build_files:
        lines.append(f"\t\t{bid} /* {name} in {phase} */ = {{isa = PBXBuildFile; fileRef = {fid} /* {name} */; }};")
    lines.append("/* End PBXBuildFile section */")
    lines.append("")

    # PBXContainerItemProxy
    lines.append("/* Begin PBXContainerItemProxy section */")
    lines.append(f"\t\t{ids['containerProxy']} /* PBXContainerItemProxy */ = {{")
    lines.append("\t\t\tisa = PBXContainerItemProxy;")
    lines.append(f"\t\t\tcontainerPortal = {ids['project']} /* Project object */;")
    lines.append("\t\t\tproxyType = 1;")
    lines.append(f"\t\t\tremoteGlobalIDString = {ids['appTarget']};")
    lines.append(f"\t\t\tremoteInfo = {APP_NAME};")
    lines.append("\t\t};")
    lines.append("/* End PBXContainerItemProxy section */")
    lines.append("")

    # PBXFileReference
    lines.append("/* Begin PBXFileReference section */")
    lines.append(f"\t\t{ids['appProduct']} /* {APP_NAME}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {APP_NAME}.app; sourceTree = BUILT_PRODUCTS_DIR; }};")
    lines.append(f"\t\t{ids['testProduct']} /* {TEST_NAME}.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = {TEST_NAME}.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};")
    for fid, name, rel, ftype in file_refs:
        lines.append(f'\t\t{fid} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; name = "{name}"; path = "{rel}"; sourceTree = SOURCE_ROOT; }};')
    lines.append("/* End PBXFileReference section */")
    lines.append("")

    # PBXFrameworksBuildPhase
    lines.append("/* Begin PBXFrameworksBuildPhase section */")
    lines.append(f"\t\t{ids['appFrameworksPhase']} /* Frameworks */ = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};")
    lines.append(f"\t\t{ids['testFrameworksPhase']} /* Frameworks */ = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};")
    lines.append("/* End PBXFrameworksBuildPhase section */")
    lines.append("")

    # PBXGroup
    lines.append("/* Begin PBXGroup section */")
    lines.append(f"\t\t{ids['mainGroup']} = {{")
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    lines.append(f"\t\t\t\t{ids['appGroup']} /* {APP_NAME} */,")
    lines.append(f"\t\t\t\t{ids['testGroup']} /* {TEST_NAME} */,")
    lines.append(f"\t\t\t\t{ids['productsGroup']} /* Products */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")

    lines.append(f"\t\t{ids['productsGroup']} /* Products */ = {{")
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    lines.append(f"\t\t\t\t{ids['appProduct']} /* {APP_NAME}.app */,")
    lines.append(f"\t\t\t\t{ids['testProduct']} /* {TEST_NAME}.xctest */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tname = Products;")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")

    for rel_dir, gid in sorted(group_ids.items()):
        name = Path(rel_dir).name
        lines.append(f"\t\t{gid} /* {name} */ = {{")
        lines.append("\t\t\tisa = PBXGroup;")
        lines.append("\t\t\tchildren = (")
        for cid, cname in group_children[rel_dir]:
            lines.append(f"\t\t\t\t{cid} /* {cname} */,")
        lines.append("\t\t\t);")
        lines.append(f"\t\t\tname = \"{name}\";")
        lines.append("\t\t\tsourceTree = \"<group>\";")
        lines.append("\t\t};")
    lines.append("/* End PBXGroup section */")
    lines.append("")

    # PBXNativeTarget
    lines.append("/* Begin PBXNativeTarget section */")
    lines.append(f"\t\t{ids['appTarget']} /* {APP_NAME} */ = {{")
    lines.append("\t\t\tisa = PBXNativeTarget;")
    lines.append(f"\t\t\tbuildConfigurationList = {ids['appConfigList']} /* Build configuration list for PBXNativeTarget \"{APP_NAME}\" */;")
    lines.append("\t\t\tbuildPhases = (")
    lines.append(f"\t\t\t\t{ids['appSourcesPhase']} /* Sources */,")
    lines.append(f"\t\t\t\t{ids['appFrameworksPhase']} /* Frameworks */,")
    lines.append(f"\t\t\t\t{ids['appResourcesPhase']} /* Resources */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tbuildRules = ();")
    lines.append("\t\t\tdependencies = ();")
    lines.append(f"\t\t\tname = {APP_NAME};")
    lines.append(f"\t\t\tproductName = {APP_NAME};")
    lines.append(f"\t\t\tproductReference = {ids['appProduct']} /* {APP_NAME}.app */;")
    lines.append("\t\t\tproductType = \"com.apple.product-type.application\";")
    lines.append("\t\t};")

    lines.append(f"\t\t{ids['testTarget']} /* {TEST_NAME} */ = {{")
    lines.append("\t\t\tisa = PBXNativeTarget;")
    lines.append(f"\t\t\tbuildConfigurationList = {ids['testConfigList']} /* Build configuration list for PBXNativeTarget \"{TEST_NAME}\" */;")
    lines.append("\t\t\tbuildPhases = (")
    lines.append(f"\t\t\t\t{ids['testSourcesPhase']} /* Sources */,")
    lines.append(f"\t\t\t\t{ids['testFrameworksPhase']} /* Frameworks */,")
    lines.append(f"\t\t\t\t{ids['testResourcesPhase']} /* Resources */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tbuildRules = ();")
    lines.append("\t\t\tdependencies = (")
    lines.append(f"\t\t\t\t{ids['targetDep']} /* PBXTargetDependency */,")
    lines.append("\t\t\t);")
    lines.append(f"\t\t\tname = {TEST_NAME};")
    lines.append(f"\t\t\tproductName = {TEST_NAME};")
    lines.append(f"\t\t\tproductReference = {ids['testProduct']} /* {TEST_NAME}.xctest */;")
    lines.append("\t\t\tproductType = \"com.apple.product-type.bundle.unit-test\";")
    lines.append("\t\t};")
    lines.append("/* End PBXNativeTarget section */")
    lines.append("")

    # PBXProject
    lines.append("/* Begin PBXProject section */")
    lines.append(f"\t\t{ids['project']} /* Project object */ = {{")
    lines.append("\t\t\tisa = PBXProject;")
    lines.append("\t\t\tattributes = {")
    lines.append("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    lines.append("\t\t\t\tLastSwiftUpdateCheck = 1600;")
    lines.append("\t\t\t\tLastUpgradeCheck = 1600;")
    lines.append("\t\t\t\tTargetAttributes = {")
    lines.append(f"\t\t\t\t\t{ids['appTarget']} = {{ CreatedOnToolsVersion = 16.0; }};")
    lines.append(f"\t\t\t\t\t{ids['testTarget']} = {{ CreatedOnToolsVersion = 16.0; TestTargetID = {ids['appTarget']}; }};")
    lines.append("\t\t\t\t};")
    lines.append("\t\t\t};")
    lines.append(f"\t\t\tbuildConfigurationList = {ids['projectConfigList']} /* Build configuration list for PBXProject \"{APP_NAME}\" */;")
    lines.append("\t\t\tcompatibilityVersion = \"Xcode 14.0\";")
    lines.append("\t\t\tdevelopmentRegion = zh-Hans;")
    lines.append("\t\t\thasScannedForEncodings = 0;")
    lines.append("\t\t\tknownRegions = (en, zh-Hans, Base);")
    lines.append(f"\t\t\tmainGroup = {ids['mainGroup']};")
    lines.append(f"\t\t\tproductRefGroup = {ids['productsGroup']} /* Products */;")
    lines.append("\t\t\tprojectDirPath = \"\";")
    lines.append("\t\t\tprojectRoot = \"\";")
    lines.append("\t\t\ttargets = (")
    lines.append(f"\t\t\t\t{ids['appTarget']} /* {APP_NAME} */,")
    lines.append(f"\t\t\t\t{ids['testTarget']} /* {TEST_NAME} */,")
    lines.append("\t\t\t);")
    lines.append("\t\t};")
    lines.append("/* End PBXProject section */")
    lines.append("")

    # PBXResourcesBuildPhase
    lines.append("/* Begin PBXResourcesBuildPhase section */")
    lines.append(f"\t\t{ids['appResourcesPhase']} /* Resources */ = {{")
    lines.append("\t\t\tisa = PBXResourcesBuildPhase;")
    lines.append("\t\t\tbuildActionMask = 2147483647;")
    lines.append("\t\t\tfiles = (")
    lines.append(f"\t\t\t\t{ids['assetsBuild']} /* Assets.xcassets in Resources */,")
    if (ROOT / voice_samples_rel).exists():
        lines.append(f"\t\t\t\t{ids['voiceSamplesBuild']} /* VoiceSamples in Resources */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    lines.append("\t\t};")
    lines.append(f"\t\t{ids['testResourcesPhase']} /* Resources */ = {{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};")
    lines.append("/* End PBXResourcesBuildPhase section */")
    lines.append("")

    # PBXSourcesBuildPhase
    lines.append("/* Begin PBXSourcesBuildPhase section */")
    lines.append(f"\t\t{ids['appSourcesPhase']} /* Sources */ = {{")
    lines.append("\t\t\tisa = PBXSourcesBuildPhase;")
    lines.append("\t\t\tbuildActionMask = 2147483647;")
    lines.append("\t\t\tfiles = (")
    for bid, name in app_source_builds:
        lines.append(f"\t\t\t\t{bid} /* {name} in Sources */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    lines.append("\t\t};")

    lines.append(f"\t\t{ids['testSourcesPhase']} /* Sources */ = {{")
    lines.append("\t\t\tisa = PBXSourcesBuildPhase;")
    lines.append("\t\t\tbuildActionMask = 2147483647;")
    lines.append("\t\t\tfiles = (")
    for bid, name in test_source_builds:
        lines.append(f"\t\t\t\t{bid} /* {name} in Sources */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    lines.append("\t\t};")
    lines.append("/* End PBXSourcesBuildPhase section */")
    lines.append("")

    # PBXTargetDependency
    lines.append("/* Begin PBXTargetDependency section */")
    lines.append(f"\t\t{ids['targetDep']} /* PBXTargetDependency */ = {{")
    lines.append("\t\t\tisa = PBXTargetDependency;")
    lines.append(f"\t\t\ttarget = {ids['appTarget']} /* {APP_NAME} */;")
    lines.append(f"\t\t\ttargetProxy = {ids['containerProxy']} /* PBXContainerItemProxy */;")
    lines.append("\t\t};")
    lines.append("/* End PBXTargetDependency section */")
    lines.append("")

    # XCBuildConfiguration
    common_project_settings = """\
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				COPY_PHASE_STRIP = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
				MTL_FAST_MATH = YES;
				SDKROOT = iphoneos;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";"""

    app_common_settings = f"""\
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				CODE_SIGN_IDENTITY = "";
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				CURRENT_PROJECT_VERSION = 2;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = "{info_plist_rel}";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 1.0.1;
				PRODUCT_BUNDLE_IDENTIFIER = "{BUNDLE_ID}";
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;"""

    test_common_settings = f"""\
				BUNDLE_LOADER = "$(TEST_HOST)";
				CODE_SIGN_IDENTITY = "";
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				GENERATE_INFOPLIST_FILE = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
				PRODUCT_BUNDLE_IDENTIFIER = "{BUNDLE_ID}.tests";
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/{APP_NAME}.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/{APP_NAME}";"""

    lines.append("/* Begin XCBuildConfiguration section */")
    lines.append(f"""\t\t{ids['projectDebug']} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{common_project_settings}
\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;
\t\t\t\tENABLE_TESTABILITY = YES;
\t\t\t\tGCC_OPTIMIZATION_LEVEL = 0;
\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t}};
\t\t\tname = Debug;
\t\t}};""")

    lines.append(f"""\t\t{ids['projectRelease']} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{common_project_settings}
\t\t\t\tDEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
\t\t\t\tENABLE_NS_ASSERTIONS = NO;
\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t\tVALIDATE_PRODUCT = YES;
\t\t\t}};
\t\t\tname = Release;
\t\t}};""")

    lines.append(f"""\t\t{ids['appDebug']} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{app_common_settings}
\t\t\t\tENABLE_TESTABILITY = YES;
\t\t\t}};
\t\t\tname = Debug;
\t\t}};""")

    lines.append(f"""\t\t{ids['appRelease']} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{app_common_settings}
\t\t\t}};
\t\t\tname = Release;
\t\t}};""")

    lines.append(f"""\t\t{ids['testDebug']} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{test_common_settings}
\t\t\t}};
\t\t\tname = Debug;
\t\t}};""")

    lines.append(f"""\t\t{ids['testRelease']} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{test_common_settings}
\t\t\t}};
\t\t\tname = Release;
\t\t}};""")
    lines.append("/* End XCBuildConfiguration section */")
    lines.append("")

    # XCConfigurationList
    lines.append("/* Begin XCConfigurationList section */")
    for list_id, dbg_id, rel_id, desc in [
        (ids["projectConfigList"], ids["projectDebug"], ids["projectRelease"], f'PBXProject "{APP_NAME}"'),
        (ids["appConfigList"], ids["appDebug"], ids["appRelease"], f'PBXNativeTarget "{APP_NAME}"'),
        (ids["testConfigList"], ids["testDebug"], ids["testRelease"], f'PBXNativeTarget "{TEST_NAME}"'),
    ]:
        lines.append(f"""\t\t{list_id} /* Build configuration list for {desc} */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{dbg_id} /* Debug */,
\t\t\t\t{rel_id} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};""")
    lines.append("/* End XCConfigurationList section */")

    lines.append("\t};")
    lines.append(f"\trootObject = {ids['project']} /* Project object */;")
    lines.append("}")
    lines.append("")
    return "\n".join(lines)


def write_shared_scheme() -> None:
    scheme_dir = ROOT / f"{APP_NAME}.xcodeproj" / "xcshareddata" / "xcschemes"
    scheme_dir.mkdir(parents=True, exist_ok=True)
    app_target_id = make_id("appTarget")
    test_target_id = make_id("testTarget")
    scheme_xml = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{app_target_id}"
               BuildableName = "{APP_NAME}.app"
               BlueprintName = "{APP_NAME}"
               ReferencedContainer = "container:{APP_NAME}.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{test_target_id}"
               BuildableName = "{TEST_NAME}.xctest"
               BlueprintName = "{TEST_NAME}"
               ReferencedContainer = "container:{APP_NAME}.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{app_target_id}"
            BuildableName = "{APP_NAME}.app"
            BlueprintName = "{APP_NAME}"
            ReferencedContainer = "container:{APP_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""
    (scheme_dir / f"{APP_NAME}.xcscheme").write_text(scheme_xml, encoding="utf-8")


def main() -> None:
    icon_path = ROOT / APP_NAME / "Resources" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon-1024.png"
    generate_app_icon(icon_path)

    proj_dir = ROOT / f"{APP_NAME}.xcodeproj"
    proj_dir.mkdir(parents=True, exist_ok=True)
    (proj_dir / "project.pbxproj").write_text(build_pbxproj(), encoding="utf-8")
    write_shared_scheme()
    print(f"Generated {proj_dir} and {icon_path}")


if __name__ == "__main__":
    main()
