#!/usr/bin/env python3
"""Insert the "Show/Apply Blocking Pockets" checkbox titles into every
StructureAppearanceDetail.strings localization, directly after the sibling
"Show Grid Data" checkbox entry."""

import pathlib
import re
import sys

ANCHOR = re.compile(r'^"nOa-3D-Seb\.title" = .*;\s*$', re.MULTILINE)

TRANSLATIONS = {
    "en": ("Show Blocking Pockets", "Apply Blocking Pockets"),
    "nl": ("Toon blokkeerholtes", "Gebruik blokkeerholtes"),
    "de": ("Blockierungstaschen anzeigen", "Blockierungstaschen anwenden"),
    "fr": ("Afficher les poches de blocage", "Appliquer les poches de blocage"),
    "es": ("Mostrar bolsas de bloqueo", "Aplicar bolsas de bloqueo"),
    "it": ("Mostra tasche di blocco", "Applica tasche di blocco"),
    "pt-PT": ("Mostrar Bolsas de Bloqueio", "Aplicar Bolsas de Bloqueio"),
    "ru": ("Показать блокирующие полости", "Применить блокирующие полости"),
    "el": ("Εμφάνιση θυλάκων αποκλεισμού", "Εφαρμογή θυλάκων αποκλεισμού"),
    "tr": ("Bloke Edici Boşlukları Göster", "Bloke Edici Boşlukları Uygula"),
    "ja": ("ブロッキングポケットを表示", "ブロッキングポケットを適用"),
    "ko": ("차단 포켓 표시", "차단 포켓 적용"),
    "zh-Hans": ("显示阻塞空腔", "应用阻塞空腔"),
    "ar": ("إظهار الجيوب المانعة", "تطبيق الجيوب المانعة"),
    "he": ("הצג כיסי חסימה", "החל כיסי חסימה"),
    "fa": ("نمایش حفره‌های مسدودکننده", "اعمال حفره‌های مسدودکننده"),
    "hi": ("अवरोधक पॉकेट दिखाएँ", "अवरोधक पॉकेट लागू करें"),
}

ENTRIES = (("Blk-Sh-cel", "Show Blocking Pockets", 0),
           ("Blk-Ap-cel", "Apply Blocking Pockets", 1))


def block(locale):
    lines = []
    for object_id, base_title, index in ENTRIES:
        lines.append('')
        lines.append('/* Class = "NSButtonCell"; title = "%s"; ObjectID = "%s"; */' % (base_title, object_id))
        lines.append('"%s.title" = "%s";' % (object_id, TRANSLATIONS[locale][index]))
    return "\n".join(lines)


def main():
    root = pathlib.Path(__file__).resolve().parent.parent / "iRASPA"
    for locale, _ in sorted(TRANSLATIONS.items()):
        path = root / ("%s.lproj" % locale) / "StructureAppearanceDetail.strings"
        text = path.read_text(encoding="utf-8")
        if "Blk-Sh-cel" in text:
            print("skip (already present): %s" % path.name, locale)
            continue
        match = ANCHOR.search(text)
        if match is None:
            print("anchor not found in %s" % path, file=sys.stderr)
            return 1
        end = match.end()
        path.write_text(text[:end] + block(locale) + text[end:], encoding="utf-8")
        print("updated %s" % locale)
    return 0


if __name__ == "__main__":
    sys.exit(main())
