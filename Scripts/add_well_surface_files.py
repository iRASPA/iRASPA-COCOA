#!/usr/bin/env python3
"""Registers SKMetalWellSurface.swift with the SimulationKit target in iRASPA.xcodeproj.

Anchors every insertion on the existing SKMetalMarchingCubes128 entries, so the script fails loudly
rather than silently corrupting the project file if the layout ever changes.
"""

import sys
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent / "iRASPA.xcodeproj" / "project.pbxproj"

SWIFT_REF = "93AA0002000000000000W001"
SWIFT_BUILD = "93AA0002000000000000W002"

MARCHING_CUBES_BUILD = "\t\t937479531FB9ECF7008C4411 /* SKMetalMarchingCubes128.swift in Sources */ = {isa = PBXBuildFile; fileRef = 937479521FB9ECF7008C4411 /* SKMetalMarchingCubes128.swift */; };"
MARCHING_CUBES_REF = "\t\t937479521FB9ECF7008C4411 /* SKMetalMarchingCubes128.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = SKMetalMarchingCubes128.swift; sourceTree = \"<group>\"; };"

INSERTIONS = [
    # (anchor line, lines to insert after it)
    (
        MARCHING_CUBES_BUILD,
        [f"\t\t{SWIFT_BUILD} /* SKMetalWellSurface.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {SWIFT_REF} /* SKMetalWellSurface.swift */; }};"],
    ),
    (
        MARCHING_CUBES_REF,
        [f"\t\t{SWIFT_REF} /* SKMetalWellSurface.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = SKMetalWellSurface.swift; sourceTree = \"<group>\"; }};"],
    ),
    # SimulationKit group
    (
        "\t\t\t\t937479521FB9ECF7008C4411 /* SKMetalMarchingCubes128.swift */,",
        [f"\t\t\t\t{SWIFT_REF} /* SKMetalWellSurface.swift */,"],
    ),
    # SimulationKit Sources build phase
    (
        "\t\t\t\t937479531FB9ECF7008C4411 /* SKMetalMarchingCubes128.swift in Sources */,",
        [f"\t\t\t\t{SWIFT_BUILD} /* SKMetalWellSurface.swift in Sources */,"],
    ),
]


def main() -> int:
    text = PROJECT.read_text()

    for identifier in (SWIFT_REF, SWIFT_BUILD):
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
    print("added SKMetalWellSurface.swift to SimulationKit")
    return 0


if __name__ == "__main__":
    sys.exit(main())
