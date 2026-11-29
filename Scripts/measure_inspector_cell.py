#!/usr/bin/env python3
"""Lift one inspector cell out of a storyboard into a standalone xib.

Interface Builder only checks the frames it has stored, so a grid whose rows collapse or overflow
once Auto Layout actually runs draws wrongly in the app while `ibtool` reports nothing. Pulling the
cell out on its own lets a harness instantiate it, lay it out at the width the inspector gives it,
and report where every control ended up.

The cell refers to its view controller for actions and outlets, which do not exist outside the app,
so those references are dropped: nothing here is being clicked, only measured.
"""

import re
import sys
import xml.etree.ElementTree as ElementTree

HEADER = """<?xml version="1.0" encoding="UTF-8"?>
<document type="com.apple.InterfaceBuilder3.Cocoa.XIB" version="3.0" toolsVersion="24412" targetRuntime="MacOSX.Cocoa" propertyAccessControl="none" useAutolayout="YES">
    <dependencies>
        <deployment identifier="macosx"/>
        <plugIn identifier="com.apple.InterfaceBuilder.CocoaPlugin" version="24412"/>
    </dependencies>
    <objects>
        <customObject id="-2" userLabel="File's Owner"/>
        <customObject id="-1" userLabel="First Responder" customClass="FirstResponder"/>
        <customObject id="-3" userLabel="Application" customClass="NSObject"/>
"""

FOOTER = """    </objects>
</document>
"""


def extract(storyboard: str, identifier: str) -> str:
  """The subtree of the cell view with this identifier, as text."""
  opening = re.search(r'[ \t]*<tableCellView identifier="%s"[^>]*>' % re.escape(identifier), storyboard)
  if opening is None:
    raise SystemExit("no cell called %s" % identifier)

  depth = 0
  index = opening.start()
  for match in re.finditer(r"<(/?)tableCellView\b[^>]*?(/?)>", storyboard[opening.start():]):
    if match.group(2) == "/":
      continue
    depth += -1 if match.group(1) else 1
    if depth == 0:
      index = opening.start() + match.end()
      break
  return storyboard[opening.start():index]


def strip_outward_references(cell: str) -> str:
  """Drop the connections to the view controller, which is not part of the extracted subtree."""
  return re.sub(r"[ \t]*<connections>.*?</connections>\n", "", cell, flags=re.DOTALL)


def main() -> None:
  storyboard_path, identifier, output_path = sys.argv[1:4]
  storyboard = open(storyboard_path).read()

  cell = strip_outward_references(extract(storyboard, identifier))
  document = HEADER + cell + "\n" + FOOTER

  # Fail here rather than in ibtool, whose complaint about a malformed document says little.
  ElementTree.fromstring(document)

  open(output_path, "w").write(document)
  print("wrote %s" % output_path)


if __name__ == "__main__":
  main()
