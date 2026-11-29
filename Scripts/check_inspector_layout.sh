#!/bin/bash
#
# Lay out every cell of an inspector storyboard and report the ones whose rows overlap or spill out
# of their grid.
#
# Interface Builder checks the frames it stored at design time, which are often right even when the
# layout the app produces is not, so these faults reach the user rather than the build. This walks
# each cell through Scripts/measure_inspector_cell.py and Scripts/measure_inspector_cell.swift.
#
#   Scripts/check_inspector_layout.sh iRASPA/Base.lproj/StructureAppearanceDetail.storyboard
#
set -u

storyboard="${1:?usage: check_inspector_layout.sh <storyboard> [width]}"
width="${2:-523}"
scratch="$(mktemp -d)"
trap 'rm -rf "${scratch}"' EXIT

harness="${scratch}/measure_cell"
swiftc -O Scripts/measure_inspector_cell.swift -o "${harness}" || exit 1

suspect=0
checked=0

for identifier in $(rg -o 'tableCellView identifier="([^"]*)"' -r '$1' "${storyboard}" | sort -u)
do
  xib="${scratch}/${identifier}.xib"
  nib="${scratch}/${identifier}.nib"

  python3 Scripts/measure_inspector_cell.py "${storyboard}" "${identifier}" "${xib}" >/dev/null 2>&1 || continue
  ibtool --errors --warnings --compile "${nib}" "${xib}" >/dev/null 2>&1 || continue

  report="$("${harness}" "${nib}" "${width}" 2>/dev/null)" || continue
  checked=$((checked + 1))

  # A row above the top of its grid, one overlapping the row before it, or content past the bottom:
  # each of these is content the enclosing box will clip.
  faults="$(printf '%s\n' "${report}" | rg 'OVERLAPS THE ROW ABOVE|past the bottom of the grid|^row [0-9]+: -')"
  if [ -n "${faults}" ]
  then
    suspect=$((suspect + 1))
    echo "== ${identifier}"
    printf '%s\n' "${report}" | rg -B2 'OVERLAPS THE ROW ABOVE|past the bottom of the grid|^row [0-9]+: -' | sed 's/^/   /'
  fi
done

echo
echo "laid out ${checked} cells, ${suspect} with rows that overlap or spill out"
