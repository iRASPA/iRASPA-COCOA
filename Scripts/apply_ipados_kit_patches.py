#!/usr/bin/env python3
"""Apply iPadOS Phase 0 mechanical patches to iRASPA-COCOA."""
from pathlib import Path
import re

ROOT = Path("/Users/dubbelda/Research/iRASPA-COCOA")

PLATFORM_IMPORT = """#if os(macOS)
import AppKit
#else
import UIKit
#endif"""

KIT_DIRS = [
    ROOT / "MathKit",
    ROOT / "SymmetryKit",
    ROOT / "SimulationKit",
    ROOT / "RenderKit",
    ROOT / "iRASPAKit",
    ROOT / "BinaryCodable",
    ROOT / "ZIPFoundation",
    ROOT / "OperationKit",
    ROOT / "LogViewKit",
    ROOT / "CatchObjectiveCExceptions",
]


def wrap_macos(path: Path):
    text = path.read_text()
    if "#if os(macOS)" in text and text.rstrip().endswith("#endif"):
        return
    # Insert after the last import line in the header region
    lines = text.splitlines(keepends=True)
    last_import = -1
    for i, line in enumerate(lines):
        if line.startswith("import ") or line.startswith("#if") or line.startswith("#else") or line.startswith("#endif"):
            last_import = i
        elif last_import >= 0 and line.strip() and not line.startswith("//") and not line.startswith("import"):
            break
    if last_import < 0:
        lines.insert(0, "#if os(macOS)\n")
        lines.append("\n#endif\n")
    else:
        lines.insert(last_import + 1, "\n#if os(macOS)\n")
        if not text.endswith("\n"):
            lines.append("\n")
        lines.append("#endif\n")
    path.write_text("".join(lines))


def replace_import_cocoa(path: Path):
    text = path.read_text()
    original = text
    text = text.replace("import Cocoa\n", PLATFORM_IMPORT + "\n")
    text = text.replace("import AppKit\n", PLATFORM_IMPORT + "\n")
    if text != original:
        path.write_text(text)


def replace_calibrated(path: Path):
    text = path.read_text()
    new = text.replace("calibratedRed:", "red:")
    if new != text:
        path.write_text(new)


def main():
    # Umbrella headers
    headers = [
        "MathKit/MathKit.h",
        "RenderKit/RenderKit.h",
        "BinaryCodable/BinaryCodable.h",
        "CatchObjectiveCExceptions/CatchObjectiveCExceptions.h",
        "OperationKit/OperationKit.h",
        "LogViewKit/LogViewKit.h",
        "SimulationKit/SimulationKit.h",
        "SymmetryKit/SymmetryKit.h",
        "iRASPAKit/iRASPAKit.h",
        "ZIPFoundation/ZIPFoundation.h",
    ]
    old = "#import <Cocoa/Cocoa.h>"
    new = """#import <Foundation/Foundation.h>
#if TARGET_OS_OSX
#import <Cocoa/Cocoa.h>
#elif TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#endif"""
    for rel in headers:
        p = ROOT / rel
        t = p.read_text()
        if old in t:
            p.write_text(t.replace(old, new))

    # Kit import Cocoa / calibratedRed
    for d in KIT_DIRS:
        for p in d.rglob("*.swift"):
            replace_import_cocoa(p)
            replace_calibrated(p)

    # Also calibratedRed in Mac app (harmless, uses NSColor(red:) which exists)
    for p in (ROOT / "iRASPA").rglob("*.swift"):
        replace_calibrated(p)

    # NSDocumentController -> DocumentContext in iRASPAKit
    needle = "(NSDocumentController.shared.currentDocument as? ForceFieldViewer)?.forceFieldSets"
    repl = "DocumentContext.forceFieldSets"
    for p in (ROOT / "iRASPAKit").rglob("*.swift"):
        t = p.read_text()
        if needle in t:
            p.write_text(t.replace(needle, repl))

    # available OSX -> multiplatform
    for d in KIT_DIRS:
        for p in d.rglob("*.swift"):
            t = p.read_text()
            n = t.replace("#available(OSX 11.0, *)", "#available(macOS 11.0, iOS 14.0, *)")
            n = n.replace("#available(OSX 10.15, *)", "#available(macOS 10.15, iOS 13.0, *)")
            if n != t:
                p.write_text(n)

    macos_only = [
        ROOT / "iRASPAKit/NSSquareButton.swift",
        ROOT / "iRASPAKit/NSAlphaColorWell.swift",
        ROOT / "iRASPAKit/MyNSClipView.swift",
        ROOT / "iRASPAKit/ProjectProgressIndicator.swift",
        ROOT / "iRASPAKit/ProgressIndicatorProtocol.swift",
        ROOT / "LogViewKit/LineNumberView.swift",
        ROOT / "LogViewKit/LogScriptTextView.swift",
        ROOT / "LogViewKit/LineNumberRulerView.swift",
        ROOT / "LogViewKit/PythonScriptTextView.swift",
    ]
    for p in macos_only:
        wrap_macos(p)

    # NetworkObserver
    p = ROOT / "OperationKit/NetworkObserver.swift"
    t = p.read_text().replace("import Cocoa\n", "import Foundation\n")
    p.write_text(t)

    # iRASPADocument: register DocumentContext
    doc = ROOT / "iRASPA/iRASPADocument.swift"
    t = doc.read_text()
    if "DocumentContext.forceFieldViewer" not in t:
        t = t.replace(
            "windowController.currentDocument = self\n",
            "windowController.currentDocument = self\n      DocumentContext.forceFieldViewer = self\n",
        )
        doc.write_text(t)

    print("kit patches applied")


if __name__ == "__main__":
    main()
