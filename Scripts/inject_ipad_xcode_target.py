#!/usr/bin/env python3
"""Inject iPadOS target and multiplatform kit settings into iRASPA.xcodeproj."""
from pathlib import Path
import re

PBX = Path("/Users/dubbelda/Research/iRASPA-COCOA/iRASPA.xcodeproj/project.pbxproj")
text = PBX.read_text()

def add_file(file_ref_id, build_id, name, group_id, sources_id, extra_group=None):
    global text
    fileref = f'\t\t{file_ref_id} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {name}; sourceTree = "<group>"; }};\n'
    build = f'\t\t{build_id} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_ref_id} /* {name} */; }};\n'
    if fileref not in text:
        text = text.replace("/* Begin PBXFileReference section */\n", "/* Begin PBXFileReference section */\n" + fileref)
    if build not in text:
        text = text.replace("/* Begin PBXBuildFile section */\n", "/* Begin PBXBuildFile section */\n" + build)
    marker = f"{group_id} /*"
    # insert into group children after children = (
    pattern = "(" + group_id + r" /\*[^*]+\*/ = \{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = \(\n)"
    repl = r"\1\t\t\t\t" + file_ref_id + " /* " + name + " */,\n"
    text, n = re.subn(pattern, repl, text, count=1)
    spattern = "(" + sources_id + r" /\* Sources \*/ = \{\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = \(\n)"
    srepl = r"\1\t\t\t\t" + build_id + " /* " + name + " in Sources */,\n"
    text, n2 = re.subn(spattern, srepl, text, count=1)

# MathKit PlatformColor
add_file("A10PAD000000000000000001", "A10PAD000000000000000002", "PlatformColor.swift",
         "939B205B1EF2C81A0061DE8D", "9383881C1E26A4FB00112FBA")
# iRASPAKit DocumentContext + PlatformStubs
add_file("A10PAD000000000000000003", "A10PAD000000000000000004", "DocumentContext.swift",
         "930DD6101E26B96A00B8FE9B", "930DD60A1E26B96A00B8FE9B")
add_file("A10PAD000000000000000005", "A10PAD000000000000000006", "PlatformStubs.swift",
         "930DD6101E26B96A00B8FE9B", "930DD60A1E26B96A00B8FE9B")

KIT_BUNDLES = [
    "nl.darkwing.MathKit",
    "nl.darkwing.SymmetryKit",
    "nl.darkwing.SimulationKit",
    "nl.darkwing.RenderKit",
    "nl.darkwing.iRASPAKit",
    "nl.darkwing.BinaryCodable",
    "nl.darkwing.ZIPFoundation",
    "nl.darkwing.OperationKit",
    "nl.darkwing.LogViewKit",
    "nl.darkwing.CatchObjectiveCExceptions",
]

IOS_KEYS = """\t\t\t\tSUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx";
\t\t\t\tSUPPORTS_MACCATALYST = NO;
\t\t\t\tSDKROOT = auto;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 26.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
"""

# Insert iOS keys into kit target configurations
def inject_ios_into_configs(src: str) -> str:
    # Split by XCBuildConfiguration
    parts = re.split(r"(?=\t\t[0-9A-F]+ /\* \w+ \*/ = \{\n\t\t\tisa = XCBuildConfiguration;)", src)
    out = []
    for part in parts:
        if "isa = XCBuildConfiguration;" in part and any(b in part for b in KIT_BUNDLES):
            if "SUPPORTED_PLATFORMS" not in part:
                part = part.replace(
                    "\t\t\t\tSKIP_INSTALL = YES;\n",
                    "\t\t\t\tSKIP_INSTALL = YES;\n" + IOS_KEYS,
                    1,
                )
                if "SUPPORTED_PLATFORMS" not in part:
                    part = part.replace(
                        "\t\t\t\tPRODUCT_NAME = \"$(TARGET_NAME)\";\n",
                        "\t\t\t\tPRODUCT_NAME = \"$(TARGET_NAME)\";\n" + IOS_KEYS,
                        1,
                    )
            # runpath
            if '"@executable_path/Frameworks"' not in part and "LD_RUNPATH_SEARCH_PATHS" in part:
                part = part.replace(
                    '"@loader_path/Frameworks",\n',
                    '"@loader_path/Frameworks",\n\t\t\t\t\t"@executable_path/Frameworks",\n',
                    1,
                )
        out.append(part)
    return "".join(out)

text = inject_ios_into_configs(text)

# --- iPad app target ---
IPAD_SOURCES = [
    "AppDelegate.swift",
    "SceneDelegate.swift",
    "DocumentBrowserViewController.swift",
    "iRASPAUIDocument.swift",
    "MainSplitViewController.swift",
    "ProjectTreeViewController.swift",
    "RenderHostViewController.swift",
    "AppearanceInspectorViewController.swift",
    "StructureInspectorViewController.swift",
    "CloudGalleryViewController.swift",
    "ExportController.swift",
    "LogViewController.swift",
]

# IDs
APP_FILE = "A10IPAD0000000000000001"  # iRASPA-iPad.app
GROUP = "A10IPAD0000000000000002"
TARGET = "A10IPAD0000000000000003"
SOURCES_PHASE = "A10IPAD0000000000000004"
FRAMEWORKS_PHASE = "A10IPAD0000000000000005"
RESOURCES_PHASE = "A10IPAD0000000000000006"
EMBED_PHASE = "A10IPAD0000000000000007"
CONFIG_LIST = "A10IPAD0000000000000008"
CONFIG_DBG = "A10IPAD0000000000000009"
CONFIG_REL = "A10IPAD000000000000000A"
PLIST_REF = "A10IPAD000000000000000B"
ENT_REF = "A10IPAD000000000000000C"

src_ids = []
for i, name in enumerate(IPAD_SOURCES):
    fr = f"A10IPADS{i:02d}00000000000001"
    bd = f"A10IPADS{i:02d}00000000000002"
    src_ids.append((fr, bd, name))

frameworks = [
    ("930DD48B1E26A80E00B8FE9B", "SimulationKit.framework", "930DD48A1E26A80E00B8FE9B"),
    ("930DD4BF1E26AA0100B8FE9B", "SymmetryKit.framework", "930DD4BE1E26AA0100B8FE9B"),
    ("930DD5121E26B2CC00B8FE9B", "RenderKit.framework", "930DD5111E26B2CC00B8FE9B"),
    ("930DD60F1E26B96A00B8FE9B", "iRASPAKit.framework", "930DD60E1E26B96A00B8FE9B"),
    ("938388211E26A4FB00112FBA", "MathKit.framework", "938388201E26A4FB00112FBA"),
    ("93CE77EA1EA0EA3900D068E1", "CatchObjectiveCExceptions.framework", "93CE77E91EA0EA3900D068E1"),
    ("93BF25EF1EE71DC200128CD4", "OperationKit.framework", "93BF25EE1EE71DC200128CD4"),
    ("93B5EE601FC33588009922F2", "LogViewKit.framework", "93B5EE5F1FC33588009922F2"),
    ("93F697B42181D9C1003273A8", "ZIPFoundation.framework", "93F697B32181D9C1003273A8"),
    ("93F3A59D21874A15008E41A2", "BinaryCodable.framework", "93F3A59C21874A15008E41A2"),
]

fw_build = []
fw_embed = []
deps = []
for i, (fref, fname, tid) in enumerate(frameworks):
    bid = f"A10IPADFW{i:02d}000000000001"
    eid = f"A10IPADFW{i:02d}000000000002"
    did = f"A10IPADDP{i:02d}000000000001"
    cid = f"A10IPADDP{i:02d}000000000002"
    fw_build.append((bid, fref, fname))
    fw_embed.append((eid, fref, fname))
    deps.append((did, cid, tid, fname))

# PBXBuildFile
bf = "/* Begin PBXBuildFile section */\n"
for fr, bd, name in src_ids:
    bf += f"\t\t{bd} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fr} /* {name} */; }};\n"
for bid, fref, fname in fw_build:
    bf += f"\t\t{bid} /* {fname} in Frameworks */ = {{isa = PBXBuildFile; fileRef = {fref} /* {fname} */; }};\n"
for eid, fref, fname in fw_embed:
    bf += f"\t\t{eid} /* {fname} in Embed Frameworks */ = {{isa = PBXBuildFile; fileRef = {fref} /* {fname} */; settings = {{ATTRIBUTES = (CodeSignOnCopy, RemoveHeadersOnCopy, ); }}; }};\n"
text = text.replace("/* Begin PBXBuildFile section */\n", bf)

# File refs
frs = "/* Begin PBXFileReference section */\n"
frs += f'\t\t{APP_FILE} /* iRASPA-iPad.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = "iRASPA-iPad.app"; sourceTree = BUILT_PRODUCTS_DIR; }};\n'
frs += f'\t\t{PLIST_REF} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};\n'
frs += f'\t\t{ENT_REF} /* iRASPA-iPad.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = "iRASPA-iPad.entitlements"; sourceTree = "<group>"; }};\n'
for fr, bd, name in src_ids:
    frs += f'\t\t{fr} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {name}; sourceTree = "<group>"; }};\n'
text = text.replace("/* Begin PBXFileReference section */\n", frs)

# Group
children = "\n".join([f"\t\t\t\t{fr} /* {name} */," for fr, bd, name in src_ids])
group = f"""		{GROUP} /* iRASPA-iPad */ = {{
			isa = PBXGroup;
			children = (
{children}
				{PLIST_REF} /* Info.plist */,
				{ENT_REF} /* iRASPA-iPad.entitlements */,
			);
			path = "iRASPA-iPad";
			sourceTree = "<group>";
		}};
"""
text = text.replace("/* Begin PBXGroup section */\n", "/* Begin PBXGroup section */\n" + group)
text = text.replace(
    "\t\t\t\t9383880A1E26A4A800112FBA /* iRASPA */,\n",
    f"\t\t\t\t9383880A1E26A4A800112FBA /* iRASPA */,\n\t\t\t\t{GROUP} /* iRASPA-iPad */,\n",
)
text = text.replace(
    "\t\t\t\t938388081E26A4A800112FBA /* iRASPA.app */,\n",
    f"\t\t\t\t938388081E26A4A800112FBA /* iRASPA.app */,\n\t\t\t\t{APP_FILE} /* iRASPA-iPad.app */,\n",
)

# Target dependencies
dep_block = "/* Begin PBXTargetDependency section */\n"
for did, cid, tid, fname in deps:
    dep_block += f"""		{did} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {tid} /* {fname.replace('.framework','')} */;
			targetProxy = {cid} /* PBXContainerItemProxy */;
		}};
"""
text = text.replace("/* Begin PBXTargetDependency section */\n", dep_block)

proxy_block = "/* Begin PBXContainerItemProxy section */\n"
for did, cid, tid, fname in deps:
    proxy_block += f"""		{cid} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = 938388001E26A4A800112FBA /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {tid};
			remoteInfo = {fname.replace('.framework','')};
		}};
"""
text = text.replace("/* Begin PBXContainerItemProxy section */\n", proxy_block)

# Native target
src_list = "\n".join([f"\t\t\t\t{bd} /* {name} in Sources */," for fr, bd, name in src_ids])
fw_list = "\n".join([f"\t\t\t\t{bid} /* {fname} in Frameworks */," for bid, fref, fname in fw_build])
emb_list = "\n".join([f"\t\t\t\t{eid} /* {fname} in Embed Frameworks */," for eid, fref, fname in fw_embed])
dep_list = "\n".join([f"\t\t\t\t{did} /* PBXTargetDependency */," for did, cid, tid, fname in deps])

native = f"""		{TARGET} /* iRASPA-iPad */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {CONFIG_LIST} /* Build configuration list for PBXNativeTarget "iRASPA-iPad" */;
			buildPhases = (
				{SOURCES_PHASE} /* Sources */,
				{FRAMEWORKS_PHASE} /* Frameworks */,
				{RESOURCES_PHASE} /* Resources */,
				{EMBED_PHASE} /* Embed Frameworks */,
			);
			buildRules = (
			);
			dependencies = (
{dep_list}
			);
			name = "iRASPA-iPad";
			productName = "iRASPA-iPad";
			productReference = {APP_FILE} /* iRASPA-iPad.app */;
			productType = "com.apple.product-type.application";
		}};
"""
text = text.replace("/* End PBXNativeTarget section */", native + "/* End PBXNativeTarget section */")

# Phases
phases = f"""		{SOURCES_PHASE} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{src_list}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{FRAMEWORKS_PHASE} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
{fw_list}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{RESOURCES_PHASE} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{EMBED_PHASE} /* Embed Frameworks */ = {{
			isa = PBXCopyFilesBuildPhase;
			buildActionMask = 2147483647;
			dstPath = "";
			dstSubfolderSpec = 10;
			files = (
{emb_list}
			);
			name = "Embed Frameworks";
			runOnlyForDeploymentPostprocessing = 0;
		}};
"""
text = text.replace("/* End PBXSourcesBuildPhase section */", phases + "/* End PBXSourcesBuildPhase section */")

# Project targets + attributes
text = text.replace(
    "\t\t\t\t938388071E26A4A800112FBA /* iRASPA */,\n",
    f"\t\t\t\t938388071E26A4A800112FBA /* iRASPA */,\n\t\t\t\t{TARGET} /* iRASPA-iPad */,\n",
)
text = text.replace(
    "\t\t\t\tTargetAttributes = {\n",
    f"""\t\t\t\tTargetAttributes = {{
					{TARGET} = {{
						CreatedOnToolsVersion = 16.0;
						DevelopmentTeam = 24U2ZRZ6SC;
						ProvisioningStyle = Automatic;
					}};
""",
)

# Configs
cfg = f"""		{CONFIG_DBG} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_ENTITLEMENTS = "iRASPA-iPad/iRASPA-iPad.entitlements";
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 148;
				DEVELOPMENT_TEAM = 24U2ZRZ6SC;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = "iRASPA-iPad/Info.plist";
				IPHONEOS_DEPLOYMENT_TARGET = 26.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 2.3.7;
				PRODUCT_BUNDLE_IDENTIFIER = nl.darkwing.iRASPA.macOS;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SDKROOT = iphoneos;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Debug;
		}};
		{CONFIG_REL} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_ENTITLEMENTS = "iRASPA-iPad/iRASPA-iPad.entitlements";
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 148;
				DEVELOPMENT_TEAM = 24U2ZRZ6SC;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = "iRASPA-iPad/Info.plist";
				IPHONEOS_DEPLOYMENT_TARGET = 26.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 2.3.7;
				PRODUCT_BUNDLE_IDENTIFIER = nl.darkwing.iRASPA.macOS;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SDKROOT = iphoneos;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Release;
		}};
"""
text = text.replace("/* End XCBuildConfiguration section */", cfg + "/* End XCBuildConfiguration section */")

clist = f"""		{CONFIG_LIST} /* Build configuration list for PBXNativeTarget "iRASPA-iPad" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{CONFIG_DBG} /* Debug */,
				{CONFIG_REL} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
"""
text = text.replace("/* End XCConfigurationList section */", clist + "/* End XCConfigurationList section */")

PBX.write_text(text)
print("pbxproj updated, size", len(text))