#!/usr/bin/env python3
"""Adds the "Blocking Pockets" root item to the Appearance inspector storyboard.

The outside-surface cell is cloned from the adsorption one rather than written out by hand, so the two
sections cannot drift apart in layout; only the object identifiers, the action selectors and the colour
well defaults are rewritten. The volumetric data cell loses its "Show Blocking Pockets" row and gets
"Apply Blocking Pockets" moved up underneath "Show Grid Data".

The script is idempotent-hostile on purpose: it refuses to run twice so a half-applied edit is visible.
"""

import re
import sys
from pathlib import Path

STORYBOARD = Path(__file__).resolve().parent.parent / "iRASPA" / "Base.lproj" / "StructureAppearanceDetail.storyboard"

SOURCE_CELL_OPEN = '<tableCellView identifier="AdsorptionFrontSurfaceCell" id="L7H-iC-Dof" userLabel="Adsorption Front Surface Cell">'
ANNOTATION_GROUP_OPEN = '<tableCellView identifier="AnnotationVisualAppearanceGroup" id="TDk-3Q-oyW" userLabel="Annotation Appearance Group">'

# Every object identifier of the adsorption outside-surface cell, mapped onto a blocking pocket one.
IDENTIFIERS = {
    "L7H-iC-Dof": "BkP-Fs-cel", "uC5-6Y-BOc": "BkP-Fs-stk", "Yh2-SE-hS4": "BkP-Fs-box",
    "6KW-X9-CtZ": "BkP-Fs-ctv", "2Pm-Kx-3ML": "BkP-Fs-grd",
    "Ozq-UF-yae": "BkP-Fs-r00", "Qkn-zH-pvk": "BkP-Fs-r10", "A7u-ES-j3L": "BkP-Fs-r20",
    "JIR-YG-WhH": "BkP-Fs-r30", "sHJ-Qx-25C": "BkP-Fs-r40", "rP3-58-0dY": "BkP-Fs-r50",
    "RVX-sD-LOS": "BkP-Fs-c00", "gUC-JK-swb": "BkP-Fs-c10", "axI-O6-jBN": "BkP-Fs-c20",
    "Lfj-ME-rgf": "BkP-Fs-c30",
    "Ads-FS-Amb-CY": "BkP-Fs-y00", "Ads-FS-Dif-CY": "BkP-Fs-y10", "Ads-FS-Spc-CY": "BkP-Fs-y20",
    "Tzc-8G-zqk": "BkP-Fs-g00", "e2P-X3-c5X": "BkP-Fs-g01", "9Sg-fJ-5Qn": "BkP-Fs-g02", "dHw-aV-zRB": "BkP-Fs-g03",
    "0xj-aC-dAt": "BkP-Fs-g10", "Ood-ZI-8VG": "BkP-Fs-g11", "uec-JE-VcR": "BkP-Fs-g12", "wrE-Io-ath": "BkP-Fs-g13",
    "6Kz-sv-6yJ": "BkP-Fs-g20", "Wrx-Fi-neP": "BkP-Fs-g21", "QGX-aE-7ji": "BkP-Fs-g22", "hud-Au-Lm1": "BkP-Fs-g23",
    "gHC-N9-OIu": "BkP-Fs-g30", "sUY-O7-vbi": "BkP-Fs-g31", "KxN-91-mcH": "BkP-Fs-g32", "EPm-bx-zli": "BkP-Fs-g33",
    "adF-vZ-FQ5": "BkP-Fs-g40", "UQf-Lh-Pmf": "BkP-Fs-g41", "Uwx-8T-ovp": "BkP-Fs-g42", "cWx-6r-4vP": "BkP-Fs-g43",
    "fwK-y7-CvW": "BkP-Fs-g50", "Enh-wk-yCS": "BkP-Fs-g51", "nUc-Dm-r8Y": "BkP-Fs-g52", "K95-B2-Fiq": "BkP-Fs-g53",
    "I3q-HE-IOr": "BkP-Fs-hdb", "Kl4-HX-HyG": "BkP-Fs-hdc", "MB1-F4-jOM": "BkP-Fs-hda",
    "BUd-rH-WZW": "BkP-Fs-exl", "C4F-mR-Wqd": "BkP-Fs-exc",
    "C8E-BD-C5o": "BkP-Fs-ext", "YjA-wc-19s": "BkP-Fs-exf", "jvw-9i-JXD": "BkP-Fs-exn", "CHK-hR-DZd": "BkP-Fs-exa",
    "ONR-ns-d5y": "BkP-Fs-exs", "MXM-Pu-1Qa": "BkP-Fs-exd", "Ord-QK-Ylm": "BkP-Fs-exb",
    "Eg1-69-Bkr": "BkP-Fs-aml", "8iy-di-Ufc": "BkP-Fs-amc",
    "YOo-Tt-yvk": "BkP-Fs-amt", "JcC-Xh-MvI": "BkP-Fs-amf", "BSZ-0E-DNf": "BkP-Fs-amn", "kql-nH-llG": "BkP-Fs-ama",
    "pDe-5X-1Lo": "BkP-Fs-ams", "KfX-Jn-Ui5": "BkP-Fs-amd", "XZs-91-JPl": "BkP-Fs-amb",
    "SLC-3s-3nv": "BkP-Fs-amw", "AQd-Mx-r0A": "BkP-Fs-ame",
    "oAy-y1-zcz": "BkP-Fs-dfl", "Df4-cu-Yqn": "BkP-Fs-dfc",
    "EYn-lb-H01": "BkP-Fs-dft", "wzh-aj-5TE": "BkP-Fs-dff", "VqO-Fo-sNH": "BkP-Fs-dfn", "jn0-8P-N70": "BkP-Fs-dfa",
    "hyw-LZ-QQN": "BkP-Fs-dfs", "xhC-Gt-gYS": "BkP-Fs-dfd", "oma-8d-jYH": "BkP-Fs-dfb",
    "iAu-Us-S0v": "BkP-Fs-dfw", "CP0-Zk-bvw": "BkP-Fs-dfe",
    "e0N-TL-cio": "BkP-Fs-spl", "bca-zz-KOf": "BkP-Fs-spc",
    "xAf-Ct-q9O": "BkP-Fs-spt", "rdb-8B-pL9": "BkP-Fs-spf", "UIB-tZ-YOq": "BkP-Fs-spn", "iaf-Si-1td": "BkP-Fs-spa",
    "brb-4Z-wtr": "BkP-Fs-sps", "2WN-gW-VjO": "BkP-Fs-spd", "HqF-yR-VAK": "BkP-Fs-spb",
    "Hqr-jf-I2U": "BkP-Fs-spw", "p7h-aw-QVa": "BkP-Fs-spe",
    "rTz-yq-ebS": "BkP-Fs-shl", "KZZ-4u-w8e": "BkP-Fs-shc",
    "DRM-X2-3YS": "BkP-Fs-sht", "efu-n0-aPP": "BkP-Fs-shf", "fOe-3K-eBk": "BkP-Fs-shn", "5XI-i6-HoY": "BkP-Fs-sha",
    "o78-nS-q78": "BkP-Fs-shs", "gqm-7L-bZj": "BkP-Fs-shd", "Tf0-r8-wDo": "BkP-Fs-shb",
    "DU4-7p-kdP": "BkP-Fs-b00", "O49-Vr-cIq": "BkP-Fs-b01", "VNq-qP-DPs": "BkP-Fs-b02", "swc-od-jbb": "BkP-Fs-b03",
    "Hx3-eJ-t32": "BkP-Fs-k00", "YVP-eM-ZB3": "BkP-Fs-k01", "bn9-Ij-V6l": "BkP-Fs-k02", "pgA-jc-1HI": "BkP-Fs-k03",
}

SELECTORS = {
    "toggleAdsorptionSurfaceFrontSideHDR:": "toggleBlockingPocketsFrontSideHDR:",
    "changeAdsorptionSurfaceFrontSideHDRExporeTextField:": "changeBlockingPocketsFrontSideHDRExposureTextField:",
    "changeAdsorptionSurfaceFrontSideExposureSlider:": "changeBlockingPocketsFrontSideExposureSlider:",
    "changeAdsorptionSurfaceFrontSideAmbientTextField:": "changeBlockingPocketsFrontSideAmbientTextField:",
    "changeAdsorptionSurfaceFrontSideAmbientIntensitySlider:": "changeBlockingPocketsFrontSideAmbientIntensitySlider:",
    "changeAdsorptionSurfaceFrontSideAmbientColor:": "changeBlockingPocketsFrontSideAmbientColor:",
    "changeAdsorptionSurfaceFrontSideDiffuseTextField:": "changeBlockingPocketsFrontSideDiffuseTextField:",
    "changeAdsorptionSurfaceFrontSideDiffuseIntensitySlider:": "changeBlockingPocketsFrontSideDiffuseIntensitySlider:",
    "changeAdsorptionSurfaceFrontSideDiffuseColor:": "changeBlockingPocketsFrontSideDiffuseColor:",
    "changeAdsorptionSurfaceFrontSideSpecularTextField:": "changeBlockingPocketsFrontSideSpecularTextField:",
    "changeAdsorptionSurfaceFrontSideSpecularIntensitySlider:": "changeBlockingPocketsFrontSideSpecularIntensitySlider:",
    "changeAdsorptionSurfaceFrontSideSpecularColor:": "changeBlockingPocketsFrontSideSpecularColor:",
    "changeAdsorptionSurfaceFrontSideShininessTextField:": "changeBlockingPocketsFrontSideShininessTextField:",
    "changeAdsorptionSurfaceFrontSideShininessSlider:": "changeBlockingPocketsFrontSideShininessSlider:",
}

# The colour wells, in the order they appear in the cell, seeded with the material defaults of Structure.
WELL_COLORS = [
    '<color key="color" red="0.0" green="0.0" blue="0.0" alpha="1" colorSpace="calibratedRGB"/>',
    '<color key="color" red="0.2" green="0.65" blue="0.85" alpha="1" colorSpace="calibratedRGB"/>',
    '<color key="color" red="0.92" green="0.92" blue="0.92" alpha="1" colorSpace="calibratedRGB"/>',
]

INDENT = " " * 56

GROUP_CELL = f'''{INDENT}<tableCellView identifier="BlockingPocketsVisualAppearanceGroup" id="BkP-Gr-cel" userLabel="Blocking Pockets Appearance Group">
{INDENT}    <rect key="frame" x="1" y="5378" width="495" height="16"/>
{INDENT}    <autoresizingMask key="autoresizingMask" flexibleMaxX="YES" flexibleMinY="YES"/>
{INDENT}    <subviews>
{INDENT}        <stackView distribution="fill" orientation="vertical" alignment="leading" spacing="0.0" horizontalStackHuggingPriority="249.99998474121094" verticalStackHuggingPriority="249.99998474121094" detachesHiddenViews="YES" translatesAutoresizingMaskIntoConstraints="NO" id="BkP-Gr-stk">
{INDENT}            <rect key="frame" x="13" y="0.0" width="462" height="16"/>
{INDENT}            <subviews>
{INDENT}                <textField focusRingType="none" verticalHuggingPriority="750" horizontalCompressionResistancePriority="250" translatesAutoresizingMaskIntoConstraints="NO" id="BkP-Gr-tfd">
{INDENT}                    <rect key="frame" x="-2" y="0.0" width="107" height="16"/>
{INDENT}                    <textFieldCell key="cell" lineBreakMode="truncatingTail" allowsUndo="NO" sendsActionOnEndEditing="YES" title="Blocking Pockets" id="BkP-Gr-tcl">
{INDENT}                        <font key="font" metaFont="system"/>
{INDENT}                        <color key="textColor" name="controlTextColor" catalog="System" colorSpace="catalog"/>
{INDENT}                        <color key="backgroundColor" name="controlColor" catalog="System" colorSpace="catalog"/>
{INDENT}                    </textFieldCell>
{INDENT}                </textField>
{INDENT}            </subviews>
{INDENT}            <visibilityPriorities>
{INDENT}                <integer value="1000"/>
{INDENT}            </visibilityPriorities>
{INDENT}            <customSpacing>
{INDENT}                <real value="3.4028234663852886e+38"/>
{INDENT}            </customSpacing>
{INDENT}        </stackView>
{INDENT}    </subviews>
{INDENT}    <constraints>
{INDENT}        <constraint firstAttribute="trailing" secondItem="BkP-Gr-stk" secondAttribute="trailing" constant="20" symbolic="YES" id="BkP-Gr-cn1"/>
{INDENT}        <constraint firstItem="BkP-Gr-stk" firstAttribute="leading" secondItem="BkP-Gr-cel" secondAttribute="leading" constant="13" id="BkP-Gr-cn2"/>
{INDENT}        <constraint firstItem="BkP-Gr-stk" firstAttribute="top" secondItem="BkP-Gr-cel" secondAttribute="top" id="BkP-Gr-cn3"/>
{INDENT}        <constraint firstAttribute="bottom" secondItem="BkP-Gr-stk" secondAttribute="bottom" id="BkP-Gr-cn4"/>
{INDENT}    </constraints>
{INDENT}    <connections>
{INDENT}        <outlet property="textField" destination="BkP-Gr-tfd" id="BkP-Gr-out"/>
{INDENT}    </connections>
{INDENT}</tableCellView>'''

PROPERTIES_CELL = f'''{INDENT}<tableCellView identifier="BlockingPocketsPropertiesCell" id="BkP-Pr-cel" userLabel="Blocking Pockets Properties Cell">
{INDENT}    <rect key="frame" x="1" y="5338" width="495" height="40"/>
{INDENT}    <autoresizingMask key="autoresizingMask" flexibleMaxX="YES" flexibleMinY="YES"/>
{INDENT}    <subviews>
{INDENT}        <stackView distribution="fill" orientation="vertical" alignment="leading" spacing="7" horizontalStackHuggingPriority="240" verticalStackHuggingPriority="240" horizontalHuggingPriority="240" verticalHuggingPriority="240" detachesHiddenViews="YES" translatesAutoresizingMaskIntoConstraints="NO" id="BkP-Pr-stk">
{INDENT}            <rect key="frame" x="8" y="4" width="467" height="32"/>
{INDENT}            <subviews>
{INDENT}                <button tag="1" horizontalHuggingPriority="260" verticalHuggingPriority="260" translatesAutoresizingMaskIntoConstraints="NO" id="BkP-Pr-btn">
{INDENT}                    <rect key="frame" x="0.0" y="0.0" width="158" height="32"/>
{INDENT}                    <buttonCell key="cell" type="check" title="Show Blocking Pockets" bezelStyle="regularSquare" imagePosition="left" alignment="left" inset="2" id="BkP-Pr-bcl">
{INDENT}                        <behavior key="behavior" changeContents="YES" doesNotDimImage="YES" lightByContents="YES"/>
{INDENT}                        <font key="font" metaFont="system"/>
{INDENT}                    </buttonCell>
{INDENT}                    <connections>
{INDENT}                        <action selector="toggleShowBlockingPockets:" target="A5d-Ag-J3w" id="BkP-Pr-act"/>
{INDENT}                    </connections>
{INDENT}                </button>
{INDENT}            </subviews>
{INDENT}            <visibilityPriorities>
{INDENT}                <integer value="1000"/>
{INDENT}            </visibilityPriorities>
{INDENT}            <customSpacing>
{INDENT}                <real value="3.4028234663852886e+38"/>
{INDENT}            </customSpacing>
{INDENT}        </stackView>
{INDENT}    </subviews>
{INDENT}    <constraints>
{INDENT}        <constraint firstItem="BkP-Pr-stk" firstAttribute="leading" secondItem="BkP-Pr-cel" secondAttribute="leading" constant="8" id="BkP-Pr-cn1"/>
{INDENT}        <constraint firstItem="BkP-Pr-stk" firstAttribute="top" secondItem="BkP-Pr-cel" secondAttribute="top" constant="4" id="BkP-Pr-cn2"/>
{INDENT}        <constraint firstAttribute="bottom" secondItem="BkP-Pr-stk" secondAttribute="bottom" constant="4" id="BkP-Pr-cn3"/>
{INDENT}        <constraint firstAttribute="trailing" secondItem="BkP-Pr-stk" secondAttribute="trailing" constant="20" symbolic="YES" id="BkP-Pr-cn4"/>
{INDENT}    </constraints>
{INDENT}</tableCellView>'''


def find_single(lines, needle):
    matches = [i for i, line in enumerate(lines) if needle in line]
    if len(matches) != 1:
        raise SystemExit(f"error: expected exactly one line containing, found {len(matches)}:\n  {needle}")
    return matches[0]


def extract_cell(lines, open_index):
    """Returns the line range of the tableCellView that opens at open_index."""
    indent = len(lines[open_index]) - len(lines[open_index].lstrip())
    closing = " " * indent + "</tableCellView>"
    for i in range(open_index + 1, len(lines)):
        if lines[i] == closing:
            return open_index, i + 1
    raise SystemExit("error: unterminated tableCellView")


def clone_front_surface_cell(block):
    text = "\n".join(block)

    for old, new in IDENTIFIERS.items():
        pattern = re.compile(rf'(?<=")({re.escape(old)})(?=")')
        text, count = pattern.subn(new, text)
        if count == 0:
            raise SystemExit(f"error: identifier {old} not found in the adsorption outside surface cell")

    for old, new in SELECTORS.items():
        if old not in text:
            raise SystemExit(f"error: selector {old} not found in the adsorption outside surface cell")
        text = text.replace(old, new)

    text = text.replace('identifier="AdsorptionFrontSurfaceCell"', 'identifier="BlockingPocketsFrontSurfaceCell"')
    text = text.replace('userLabel="Adsorption Front Surface Cell"', 'userLabel="Blocking Pockets Front Surface Cell"')
    text = text.replace('userLabel="Grid View Front Surface"', 'userLabel="Grid View Blocking Pockets Surface"')

    lines = text.split("\n")
    well = 0
    for i, line in enumerate(lines):
        if '<color key="color"' in line:
            if well >= len(WELL_COLORS):
                raise SystemExit("error: more colour wells than expected")
            indent = line[: len(line) - len(line.lstrip())]
            lines[i] = indent + WELL_COLORS[well]
            well += 1
    if well != len(WELL_COLORS):
        raise SystemExit(f"error: expected {len(WELL_COLORS)} colour wells, found {well}")

    return lines


def move_apply_row(lines):
    """Drops the "Show Blocking Pockets" row and lifts "Apply Blocking Pockets" under "Show Grid Data"."""
    rows_start = find_single(lines, '<gridRow id="Blk-Sh-ow0"/>')
    apply_row = find_single(lines, '<gridRow id="Blk-Ap-ly0"/>')
    if apply_row != rows_start + 1:
        raise SystemExit("error: the blocking pocket rows are no longer adjacent")

    apply_row_line = lines[apply_row]
    del lines[rows_start : apply_row + 1]

    show_grid_row = find_single(lines, '<gridRow id="ncA-GB-Ycz"/>')
    lines.insert(show_grid_row + 1, apply_row_line)

    # the cells of the removed row go with it
    show_cells_start = find_single(lines, '<gridCell row="Blk-Sh-ow0" column="OhW-Iw-Tbh"')
    show_cells_end = find_single(lines, '<gridCell row="Blk-Sh-ow0" column="8wk-Gx-Y8W"')
    del lines[show_cells_start : show_cells_end + 1]

    return lines


def main() -> int:
    lines = STORYBOARD.read_text().split("\n")

    if any("BkP-" in line for line in lines):
        print("error: the blocking pockets cells are already present; nothing to do")
        return 1

    source_open = find_single(lines, SOURCE_CELL_OPEN)
    source_start, source_end = extract_cell(lines, source_open)
    front_surface_cell = clone_front_surface_cell(lines[source_start:source_end])

    lines = move_apply_row(lines)

    annotation_open = find_single(lines, ANNOTATION_GROUP_OPEN)
    lines[annotation_open:annotation_open] = [GROUP_CELL, PROPERTIES_CELL] + front_surface_cell

    STORYBOARD.write_text("\n".join(lines))
    print("added the Blocking Pockets group, properties cell and outside surface cell")
    print("moved Apply Blocking Pockets underneath Show Grid Data")
    return 0


if __name__ == "__main__":
    sys.exit(main())
