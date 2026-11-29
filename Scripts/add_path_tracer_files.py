#!/usr/bin/env python3
"""Registers the path tracer sources with the RenderKit target in iRASPA.xcodeproj.

Anchors every insertion on the existing ribbon shader entries, so the script fails loudly
rather than silently corrupting the project file if the layout ever changes.
"""

import re
import sys
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent / "iRASPA.xcodeproj" / "project.pbxproj"

METAL_REF = "93AA0001000000000000A001"
METAL_BUILD = "93AA0001000000000000A002"
SWIFT_REF = "93AA0001000000000000B001"
SWIFT_BUILD = "93AA0001000000000000B002"
HEADER_REF = "93AA0001000000000000C001"

INSERTIONS = [
    # (anchor line, lines to insert after it)
    (
        "\t\t93C0CA0A1F00000500RIBN01 /* MetalRibbonShader.swift in Sources */ = {isa = PBXBuildFile; fileRef = 93C0CA091F00000500RIBN01 /* MetalRibbonShader.swift */; };",
        [
            f"\t\t{METAL_BUILD} /* PathTracer.metal in Sources */ = {{isa = PBXBuildFile; fileRef = {METAL_REF} /* PathTracer.metal */; }};",
            f"\t\t{SWIFT_BUILD} /* MetalPathTracerShader.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {SWIFT_REF} /* MetalPathTracerShader.swift */; }};",
        ],
    ),
    (
        "\t\t93C0CA091F00000500RIBN01 /* MetalRibbonShader.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = MetalRibbonShader.swift; sourceTree = \"<group>\"; };",
        [
            f"\t\t{METAL_REF} /* PathTracer.metal */ = {{isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = sourcecode.metal; path = PathTracer.metal; sourceTree = \"<group>\"; }};",
            f"\t\t{SWIFT_REF} /* MetalPathTracerShader.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = MetalPathTracerShader.swift; sourceTree = \"<group>\"; }};",
            f"\t\t{HEADER_REF} /* PathTracerCommon.h */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.c.h; path = PathTracerCommon.h; sourceTree = \"<group>\"; }};",
        ],
    ),
    # RenderObjects group
    (
        "\t\t\t\t93C0CA091F00000500RIBN01 /* MetalRibbonShader.swift */,",
        [f"\t\t\t\t{SWIFT_REF} /* MetalPathTracerShader.swift */,"],
    ),
    # Shaders group
    (
        "\t\t\t\t93C0CA071F00000400RIBN01 /* RibbonShader.metal */,",
        [f"\t\t\t\t{METAL_REF} /* PathTracer.metal */,"],
    ),
    (
        "\t\t\t\t93584CC91FFFC56D005F01A7 /* Common.h */,",
        [f"\t\t\t\t{HEADER_REF} /* PathTracerCommon.h */,"],
    ),
    # RenderKit Sources build phase
    (
        "\t\t\t\t93C0CA081F00000400RIBN01 /* RibbonShader.metal in Sources */,",
        [f"\t\t\t\t{METAL_BUILD} /* PathTracer.metal in Sources */,"],
    ),
    (
        "\t\t\t\t93C0CA0A1F00000500RIBN01 /* MetalRibbonShader.swift in Sources */,",
        [f"\t\t\t\t{SWIFT_BUILD} /* MetalPathTracerShader.swift in Sources */,"],
    ),
]


def main() -> int:
    text = PROJECT.read_text()

    for identifier in (METAL_REF, METAL_BUILD, SWIFT_REF, SWIFT_BUILD, HEADER_REF):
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
    print("added PathTracer.metal, PathTracerCommon.h and MetalPathTracerShader.swift to RenderKit")
    return 0


if __name__ == "__main__":
    sys.exit(main())
