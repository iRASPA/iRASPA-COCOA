#!/usr/bin/env python3
"""Registers the blocking-pocket shader with the RenderKit target in iRASPA.xcodeproj.

Adds MetalBlockingPocketsShader.swift and BlockingPocketShader.metal, anchoring every insertion on
the existing unit cell sphere shader entries, so the script fails loudly rather than silently
corrupting the project file if the layout ever changes.
"""

import sys
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent / "iRASPA.xcodeproj" / "project.pbxproj"

SWIFT_REF = "93AA0003000000000000B001"
SWIFT_BUILD = "93AA0003000000000000B002"
METAL_REF = "93AA0003000000000000B003"
METAL_BUILD = "93AA0003000000000000B004"

SWIFT_ANCHOR_BUILD = "\t\t93793AEF21C7C060004CAD9C /* MetalUnitCellSphereShader.swift in Sources */ = {isa = PBXBuildFile; fileRef = 93793AEE21C7C060004CAD9C /* MetalUnitCellSphereShader.swift */; };"
SWIFT_ANCHOR_REF = "\t\t93793AEE21C7C060004CAD9C /* MetalUnitCellSphereShader.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = MetalUnitCellSphereShader.swift; sourceTree = \"<group>\"; };"
METAL_ANCHOR_BUILD = "\t\t930DD5EC1E26B62E00B8FE9B /* UnitCellShader.metal in Sources */ = {isa = PBXBuildFile; fileRef = 930DD5E31E26B62E00B8FE9B /* UnitCellShader.metal */; };"
METAL_ANCHOR_REF = "\t\t930DD5E31E26B62E00B8FE9B /* UnitCellShader.metal */ = {isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = sourcecode.metal; path = UnitCellShader.metal; sourceTree = \"<group>\"; };"

INSERTIONS = [
    # (anchor line, lines to insert after it)
    (
        SWIFT_ANCHOR_BUILD,
        [f"\t\t{SWIFT_BUILD} /* MetalBlockingPocketsShader.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {SWIFT_REF} /* MetalBlockingPocketsShader.swift */; }};"],
    ),
    (
        METAL_ANCHOR_BUILD,
        [f"\t\t{METAL_BUILD} /* BlockingPocketShader.metal in Sources */ = {{isa = PBXBuildFile; fileRef = {METAL_REF} /* BlockingPocketShader.metal */; }};"],
    ),
    (
        SWIFT_ANCHOR_REF,
        [f"\t\t{SWIFT_REF} /* MetalBlockingPocketsShader.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = MetalBlockingPocketsShader.swift; sourceTree = \"<group>\"; }};"],
    ),
    (
        METAL_ANCHOR_REF,
        [f"\t\t{METAL_REF} /* BlockingPocketShader.metal */ = {{isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = sourcecode.metal; path = BlockingPocketShader.metal; sourceTree = \"<group>\"; }};"],
    ),
    # RenderObjects group
    (
        "\t\t\t\t93793AEE21C7C060004CAD9C /* MetalUnitCellSphereShader.swift */,",
        [f"\t\t\t\t{SWIFT_REF} /* MetalBlockingPocketsShader.swift */,"],
    ),
    # Shaders group
    (
        "\t\t\t\t930DD5E31E26B62E00B8FE9B /* UnitCellShader.metal */,",
        [f"\t\t\t\t{METAL_REF} /* BlockingPocketShader.metal */,"],
    ),
    # RenderKit Sources build phase
    (
        "\t\t\t\t93793AEF21C7C060004CAD9C /* MetalUnitCellSphereShader.swift in Sources */,",
        [f"\t\t\t\t{SWIFT_BUILD} /* MetalBlockingPocketsShader.swift in Sources */,"],
    ),
    (
        "\t\t\t\t930DD5EC1E26B62E00B8FE9B /* UnitCellShader.metal in Sources */,",
        [f"\t\t\t\t{METAL_BUILD} /* BlockingPocketShader.metal in Sources */,"],
    ),
]


def main() -> int:
    text = PROJECT.read_text()

    for identifier in (SWIFT_REF, SWIFT_BUILD, METAL_REF, METAL_BUILD):
        if identifier in text:
            print(f"error: identifier {identifier} already present; nothing to do")
            return 1

    lines = text.split("\n")
    for anchor, additions in INSERTIONS:
        matches = [i for i, line in enumerate(lines) if line == anchor]
        if len(matches) != 1:
            print(f"error: expected exactly one anchor, found {len(matches)}:\n  {anchor}")
            return 1
        index = matches[0]
        lines[index + 1 : index + 1] = additions

    PROJECT.write_text("\n".join(lines))
    print("added MetalBlockingPocketsShader.swift and BlockingPocketShader.metal to RenderKit")
    return 0


if __name__ == "__main__":
    sys.exit(main())
