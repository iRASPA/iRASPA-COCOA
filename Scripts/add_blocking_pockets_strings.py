#!/usr/bin/env python3
"""Localizes the "Blocking Pockets" root item of the Appearance inspector in every locale.

The outside-surface labels are the same words as in the adsorption cell, so their translations are read
back out of each locale rather than written here; only "Blocking Pockets" itself is new. The checkbox
that moved out of the volumetric data cell keeps its translation under its new object identifier.
"""

import re
import sys
from pathlib import Path

LOCALES = Path(__file__).resolve().parent.parent / "iRASPA"
FILENAME = "StructureAppearanceDetail.strings"

GROUP_TITLE = {
    "ar": "الجيوب المانعة",
    "de": "Blockierungstaschen",
    "el": "Θύλακοι αποκλεισμού",
    "en": "Blocking Pockets",
    "es": "Bolsas de bloqueo",
    "fa": "حفره‌های مسدودکننده",
    "fr": "Poches de blocage",
    "he": "כיסי חסימה",
    "hi": "अवरोधक पॉकेट",
    "it": "Tasche di blocco",
    "ja": "ブロッキングポケット",
    "ko": "차단 포켓",
    "nl": "Blokkeerholtes",
    "pt-PT": "Bolsas de Bloqueio",
    "ru": "Блокирующие полости",
    "tr": "Bloke Edici Boşluklar",
    "zh-Hans": "阻塞空腔",
}

# new object identifier -> (class, English text, object identifier to take the translation from)
CLONED = [
    ("BkP-Pr-bcl", "NSButtonCell", "Show Blocking Pockets", "Blk-Sh-cel"),
    ("BkP-Fs-box", "NSBox", "Outside surface", "Yh2-SE-hS4"),
    ("BkP-Fs-hdc", "NSButtonCell", "High Dynamic Range", "Kl4-HX-HyG"),
    ("BkP-Fs-exc", "NSTextFieldCell", "Exposure", "C4F-mR-Wqd"),
    ("BkP-Fs-amc", "NSTextFieldCell", "Ambient Light Intensity", "8iy-di-Ufc"),
    ("BkP-Fs-dfc", "NSTextFieldCell", "Diffuse Light Intensity", "Df4-cu-Yqn"),
    ("BkP-Fs-spc", "NSTextFieldCell", "Specular Light Intensity", "bca-zz-KOf"),
    ("BkP-Fs-shc", "NSTextFieldCell", "Shininess", "KZZ-4u-w8e"),
]

# the checkbox that stays behind in the volumetric data cell, reinserted so that it lands in sort order
APPLY = ("Blk-Ap-cel", "NSButtonCell", "Apply Blocking Pockets")

ASSIGNMENT = re.compile(r'^"([^"]+)"\s*=\s*"(.*)";\s*$')


def parse(text):
    """Splits a .strings file into (key, [lines]) blocks, in file order."""
    blocks = []
    current = []
    for line in text.split("\n"):
        if not line.strip():
            continue
        current.append(line)
        match = ASSIGNMENT.match(line)
        if match:
            blocks.append((match.group(1), current))
            current = []
    if current:
        raise SystemExit(f"error: trailing lines without an assignment: {current}")
    return blocks


def value_of(blocks, key):
    for block_key, lines in blocks:
        if block_key == key:
            return ASSIGNMENT.match(lines[-1]).group(2)
    return None


def block_for(identifier, class_name, english, translation):
    return (
        f"{identifier}.title",
        [
            f'/* Class = "{class_name}"; title = "{english}"; ObjectID = "{identifier}"; */',
            f'"{identifier}.title" = "{translation}";',
        ],
    )


def insert_sorted(blocks, new_block):
    key = new_block[0].lower()
    for index, (block_key, _) in enumerate(blocks):
        if block_key.lower() > key:
            blocks.insert(index, new_block)
            return
    blocks.append(new_block)


def main() -> int:
    for locale, group_title in sorted(GROUP_TITLE.items()):
        path = LOCALES / f"{locale}.lproj" / FILENAME
        if not path.exists():
            print(f"error: {path} does not exist")
            return 1

        blocks = parse(path.read_text())

        if any(key.startswith("BkP-") for key, _ in blocks):
            print(f"error: {locale} already has the blocking pockets entries; nothing to do")
            return 1

        additions = [block_for("BkP-Gr-tcl", "NSTextFieldCell", "Blocking Pockets", group_title)]
        for identifier, class_name, english, source in CLONED:
            translation = value_of(blocks, f"{source}.title")
            if translation is None:
                print(f"error: {locale} has no translation of {english} under {source}")
                return 1
            additions.append(block_for(identifier, class_name, english, translation))

        apply_translation = value_of(blocks, f"{APPLY[0]}.title")
        if apply_translation is None:
            print(f"error: {locale} has no translation of {APPLY[2]}")
            return 1

        # the checkbox moved to a cell of its own, so its old identifier goes away
        blocks = [(key, lines) for key, lines in blocks if key not in ("Blk-Sh-cel.title", "Blk-Ap-cel.title")]
        additions.append(block_for(*APPLY, apply_translation))

        for addition in additions:
            insert_sorted(blocks, addition)

        path.write_text("\n\n".join("\n".join(lines) for _, lines in blocks) + "\n")
        print(f"localized the blocking pockets labels in {locale}")

    return 0


if __name__ == "__main__":
    sys.exit(main())
