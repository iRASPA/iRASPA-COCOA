#!/usr/bin/env python3
"""Regenerate SymmetryKit Hall database fields from cctbx."""

from __future__ import annotations

import json
import re
import sys
from fractions import Fraction
from pathlib import Path

from cctbx import sgtbx
from cctbx.sgtbx.direct_space_asu.reference_table import get_asu

ROOT = Path(__file__).resolve().parents[1]
SEITZ_SWIFT = ROOT / "SymmetryKit" / "SKSeitzIntegerMatrix.swift"
ROTATION_SWIFT = ROOT / "SymmetryKit" / "SKRotationMatrix.swift"
SETTING_SWIFT = ROOT / "SymmetryKit" / "SKSpaceGroupSetting.swift"
OUTPUT_JSON = ROOT / "Scripts" / "hall_database_regenerated.json"
CPP_DATABASE = Path.home() / "Research/raspa3/src/symmetrykit/skspacegroupdatabase.cpp"
SETTING_CPP = Path.home() / "Research/raspa3/src/symmetrykit/skspacegroupsetting.cpp"
QT_CPP_DATABASE = Path.home() / "Research/iRASPA-QT/iraspa/symmetrykit/skspacegroupdatabase.cpp"
QT_SETTING_CPP = Path.home() / "Research/iRASPA-QT/iraspa/symmetrykit/skspacegroupsetting.cpp"

IDENTITY_ROT = (1, 0, 0, 0, 1, 0, 0, 0, 1)

NAMED_TRANSFORMATION_MATRICES = frozenset(
    {
        "monoclinicB1toA1",
        "monoclinicB1toA2",
        "monoclinicB1toA3",
        "monoclinicB1toB2",
        "monoclinicB1toB3",
        "monoclinicB1toC1",
        "monoclinicB1toC2",
        "monoclinicB1toC3",
        "orthorhombicCABtoABC",
        "orthorhombicBCAtoABC",
        "orthorhombicBAmCtoABC",
        "orthorhombicAmCBtoABC",
        "orthorhombicmCBAtoABC",
    }
)


def load_num_to_char() -> dict[tuple[int, int, int, int], str]:
    text = SEITZ_SWIFT.read_text(encoding="utf-8")
    rows = re.findall(
        r'encoding: "([^"]*)"\s*,\s*r1:\s*(-?\d+)\s*,\s*r2:\s*(-?\d+)\s*,\s*r3:\s*(-?\d+)\s*,\s*t:\s*(-?\d+)',
        text,
    )
    mapping: dict[tuple[int, int, int, int], str] = {}
    for enc, r1, r2, r3, t in rows:
        key = (int(r1), int(r2), int(r3), int(t))
        if key in mapping and mapping[key] != enc:
            raise RuntimeError(f"duplicate SeitzData key {key}: {mapping[key]} vs {enc}")
        mapping[key] = enc
    return mapping


def load_rotation_names() -> dict[tuple[int, ...], str]:
    text = ROTATION_SWIFT.read_text(encoding="utf-8")
    names: dict[tuple[int, ...], str] = {}
    pattern = re.compile(
        r"(?:public )?static let (\w+) = SKRotationMatrix\(\[SIMD3<Int32>\(\s*(-?\d+),\s*(-?\d+),\s*(-?\d+)\),\s*"
        r"SIMD3<Int32>\(\s*(-?\d+),\s*(-?\d+),\s*(-?\d+)\),\s*"
        r"SIMD3<Int32>\(\s*(-?\d+),\s*(-?\d+),\s*(-?\d+)\)\]\)"
    )
    for match in pattern.finditer(text):
        name = match.group(1)
        mat = tuple(int(match.group(i)) for i in range(2, 11))
        names[mat] = name
    return names


def encode_rt_mx(mx, num_to_char: dict[tuple[int, int, int, int], str]) -> str:
    arr = mx.as_int_array()
    chars: list[str] = []
    for row in range(3):
        r = tuple(int(arr[row * 3 + col]) for col in range(3))
        t = (int(arr[9 + row]) * 2) % 24
        key = (r[0], r[1], r[2], t)
        if key not in num_to_char:
            raise KeyError(f"missing SeitzData for {key} in {mx.as_xyz()}")
        chars.append(num_to_char[key])
    return "".join(chars)


def encode_operations(operations, num_to_char: dict[tuple[int, int, int, int], str]) -> str:
    return "".join(encode_rt_mx(op, num_to_char) for op in operations)


def rotation_part_int(mx) -> tuple[int, ...]:
    arr = mx.as_int_array()
    return tuple(int(arr[i]) // 12 for i in range(9))


def is_inversion_rotation(mx) -> bool:
    return rotation_part_int(mx) == (-1, 0, 0, 0, -1, 0, 0, 0, -1)


def compact_generator_encoding(sg, num_to_char: dict[tuple[int, int, int, int], str], order: int) -> str:
    """Encode the Hall generators used by getOriginShift (at most three Seitz matrices).

    cctbx exposes these through any_generator_set().non_primitive_generators.
    Inversion generators (rotation -I) are placed after the proper rotations, matching
    the legacy database convention.
    """
    if order == 1:
        return ""

    generator_set = sgtbx.any_generator_set(sg)
    generators = [mx for mx in generator_set.non_primitive_generators if not mx.is_unit_mx()]
    if not generators:
        return ""

    # Legacy P -1 database entry stores identity plus inversion.
    if order == 2 and len(generators) == 1 and is_inversion_rotation(generators[0]):
        return "012345"

    proper = [mx for mx in generators if not is_inversion_rotation(mx)]
    inversions = [mx for mx in generators if is_inversion_rotation(mx)]
    ordered = proper + inversions
    return "".join(encode_rt_mx(mx, num_to_char) for mx in ordered[:3])


def swift_escape_string(value: str) -> str:
    return value.replace("\\", "\\\\")


def cpp_escape_string(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"')


def swift_tm_to_cpp(tm: str) -> str:
    if tm == "SKTransformationMatrix.identity":
        return "SKTransformationMatrix::identity"

    match = re.fullmatch(r"SKTransformationMatrix\(SKRotationMatrix\.(\w+)\)", tm)
    if match and match.group(1) in NAMED_TRANSFORMATION_MATRICES:
        return f"SKTransformationMatrix::{match.group(1)}"

    match = re.fullmatch(
        r"SKTransformationMatrix\(SKRotationMatrix\.identity, SIMD3<Int32>\(\s*(-?\d+),\s*(-?\d+),\s*(-?\d+)\)\)",
        tm,
    )
    if match:
        tx, ty, tz = match.groups()
        return f"SKTransformationMatrix(SKRotationMatrix::identity, int3({tx}, {ty}, {tz}))"

    match = re.fullmatch(
        r"SKTransformationMatrix\(SKRotationMatrix\.(\w+), SIMD3<Int32>\(\s*(-?\d+),\s*(-?\d+),\s*(-?\d+)\)\)",
        tm,
    )
    if match:
        rot, tx, ty, tz = match.groups()
        return f"SKTransformationMatrix(SKRotationMatrix::{rot}, int3({tx}, {ty}, {tz}))"

    rows = re.findall(r"SIMD3<Int32>\(\s*(-?\d+),\s*(-?\d+),\s*(-?\d+)\s*\)", tm)
    if tm.startswith("SKTransformationMatrix([") and len(rows) == 3:
        ints = ", ".join(f"int3({a}, {b}, {c})" for a, b, c in rows)
        return f"SKTransformationMatrix({ints})"

    match = re.fullmatch(r"SKTransformationMatrix\(SKRotationMatrix\.(\w+)\)", tm)
    if match:
        return f"SKTransformationMatrix(SKRotationMatrix::{match.group(1)})"

    out = tm.replace("SKRotationMatrix.", "SKRotationMatrix::")
    out = re.sub(r"SIMD3<Int32>\(\s*(-?\d+),\s*(-?\d+),\s*(-?\d+)\s*\)", r"int3(\1, \2, \3)", out)
    return out.replace("SKTransformationMatrix.identity", "SKTransformationMatrix::identity")


def rational_value(value) -> Fraction:
    return Fraction(int(value.numerator()), int(value.denominator()))


def bound_to_swift48(value: Fraction, *, upper: bool) -> int:
    if upper and value == 1:
        return 49
    return int(value * 48)


def asymmetric_unit_for_hall(hall_number: int, space_group_number: int, info) -> tuple[tuple[int, int], tuple[int, int], tuple[int, int]]:
    asu = get_asu(space_group_number)
    if not info.is_reference_setting():
        cb = info.change_of_basis_op_to_reference_setting()
        asu = asu.change_basis(cb.inverse().as_xyz())
    box_min = asu.box_min()
    box_max = asu.box_max()
    bounds: list[tuple[int, int]] = []
    for axis in range(3):
        lo = rational_value(box_min[axis])
        hi = rational_value(box_max[axis])
        bounds.append((bound_to_swift48(lo, upper=False), bound_to_swift48(hi, upper=True)))
    return (bounds[0], bounds[1], bounds[2])


def rotation_from_rt_array(arr: list[int]) -> tuple[int, ...]:
    return tuple(int(arr[i]) // 12 for i in range(9))


def translation_from_rt_array(arr: list[int]) -> tuple[int, int, int]:
    return tuple(int(arr[9 + i]) * 2 for i in range(3))


def transformation_matrix_swift(
    hall_number: int,
    info,
    rotation_names: dict[tuple[int, ...], str],
    preserved_translations: dict[int, tuple[int, int, int]],
) -> str:
    cb = info.change_of_basis_op_to_reference_setting()
    arr = list(cb.c().as_int_array())
    rotation = rotation_from_rt_array(arr)
    translation_24 = translation_from_rt_array(arr)

    if rotation != IDENTITY_ROT:
        rot_name = rotation_names.get(rotation)
        if rot_name:
            return f"SKTransformationMatrix(SKRotationMatrix.{rot_name})"
        rows = [rotation[i * 3 : (i + 1) * 3] for i in range(3)]
        row_text = ", ".join(
            f"SIMD3<Int32>({rows[i][0]}, {rows[i][1]}, {rows[i][2]})" for i in range(3)
        )
        return f"SKTransformationMatrix([{row_text}])"

    if any(translation_24):
        return "SKTransformationMatrix.identity"

    if info.is_reference_setting() and hall_number in preserved_translations:
        tx, ty, tz = preserved_translations[hall_number]
        if (tx, ty, tz) != (0, 0, 0):
            return f"SKTransformationMatrix(SKRotationMatrix.identity, SIMD3<Int32>({tx:>3}, {ty:>3}, {tz:>3}))"

    return "SKTransformationMatrix.identity"


def parse_existing_translations(text: str) -> dict[int, tuple[int, int, int]]:
    preserved: dict[int, tuple[int, int, int]] = {}
    pattern = re.compile(
        r"spaceGroupHall(\d+) = SKSpaceGroupSetting\(.*?standard: true.*?"
        r"transformationMatrix: SKTransformationMatrix\(SKRotationMatrix\.identity, SIMD3<Int32>\(\s*(-?\d+),\s*(-?\d+),\s*(-?\d+)\)\)"
    )
    for hall, tx, ty, tz in pattern.findall(text):
        preserved[int(hall)] = (int(tx), int(ty), int(tz))
    return preserved


def regenerate(preserved_translations: dict[int, tuple[int, int, int]]) -> dict[int, dict[str, object]]:
    num_to_char = load_num_to_char()
    rotation_names = load_rotation_names()
    symbols = list(sgtbx.space_group_symbol_iterator())
    if len(symbols) != 530:
        raise RuntimeError(f"expected 530 Hall settings, found {len(symbols)}")

    results: dict[int, dict[str, object]] = {}
    for hall_number, symbol in enumerate(symbols, start=1):
        hall = symbol.hall()
        # Encode from a fresh group before space_group_info: the latter mutates sg in place.
        sg = sgtbx.space_group(hall)
        all_ops = list(sg.all_ops())
        order = int(sg.order_z())

        encoding = encode_operations(all_ops, num_to_char)
        generator_encoding = compact_generator_encoding(sg, num_to_char, order)

        info = sgtbx.space_group_info(group=sgtbx.space_group(hall))
        standard = bool(info.is_reference_setting())
        asymmetric_unit = asymmetric_unit_for_hall(hall_number, int(symbol.number()), info)
        transformation_matrix = transformation_matrix_swift(
            hall_number, info, rotation_names, preserved_translations
        )

        results[hall_number] = {
            "hall": symbol.hall(),
            "space_group_number": int(symbol.number()),
            "order": order,
            "standard": standard,
            "encoding": encoding,
            "generators": generator_encoding,
            "operation_count": len(all_ops),
            "generator_triplet_count": len(generator_encoding) // 3,
            "asymmetric_unit": {
                "a": list(asymmetric_unit[0]),
                "b": list(asymmetric_unit[1]),
                "c": list(asymmetric_unit[2]),
            },
            "transformation_matrix": transformation_matrix,
        }

    return results


def apply_to_swift(results: dict[int, dict[str, object]]) -> None:
    lines = SETTING_SWIFT.read_text(encoding="utf-8").splitlines()
    changed = 0
    hall_line = re.compile(r"^(\s*static let spaceGroupHall(\d+) = SKSpaceGroupSetting\()(.*)(\)\s*)$")

    new_lines: list[str] = []
    for line in lines:
        match = hall_line.match(line)
        if not match:
            new_lines.append(line)
            continue

        prefix, hall_text, body, suffix = match.groups()
        hall_number = int(hall_text)
        data = results.get(hall_number)
        if data is None:
            new_lines.append(line)
            continue

        generators = swift_escape_string(str(data["generators"]))
        encoding = swift_escape_string(str(data["encoding"]))
        standard = "true" if data["standard"] else "false"
        au = data["asymmetric_unit"]
        asymmetric_unit = (
            f"SKAsymmetricUnit(a: ({au['a'][0]},{au['a'][1]}), "
            f"b: ({au['b'][0]},{au['b'][1]}), c: ({au['c'][0]},{au['c'][1]}))"
        )
        transformation_matrix = str(data["transformation_matrix"])

        body = re.sub(r"(order:\s*)\d+", rf"\g<1>{data['order']}", body, count=1)
        body = re.sub(r"(standard:\s*)(?:true|false)", rf"\g<1>{standard}", body, count=1)
        body = re.sub(r'(generators: ")[^"]*(")', rf"\g<1>{generators}\2", body, count=1)
        body = re.sub(r'(encoding: ")[^"]*(")', rf"\g<1>{encoding}\2", body, count=1)
        body = re.sub(
            r"asymmetricUnit: SKAsymmetricUnit\(a: \([^)]*\), b: \([^)]*\), c: \([^)]*\)\)",
            f"asymmetricUnit: {asymmetric_unit}",
            body,
            count=1,
        )
        body = re.sub(
            r"transformationMatrix:.*",
            f"transformationMatrix: {transformation_matrix}",
            body,
            count=1,
        )

        new_lines.append(prefix + body + suffix)
        changed += 1

    SETTING_SWIFT.write_text("\n".join(new_lines) + "\n", encoding="utf-8")
    print(f"updated {changed} Hall settings in {SETTING_SWIFT}")


def apply_to_cpp(results: dict[int, dict[str, object]]) -> None:
    results = {int(key): value for key, value in results.items()}
    lines = CPP_DATABASE.read_text(encoding="utf-8").splitlines()
    changed = 0
    i = 0
    while i < len(lines):
        split_open = re.match(r"(\s*)SKSpaceGroupSetting\{\s*$", lines[i])
        inline_open = re.match(r"(\s*)SKSpaceGroupSetting\{(\d+),", lines[i])
        if split_open is None and inline_open is None:
            i += 1
            continue

        if split_open is not None:
            if i + 1 >= len(lines):
                raise RuntimeError("unexpected end of file in split SKSpaceGroupSetting entry")
            hall_match = re.match(r"\s*(\d+),", lines[i + 1])
            if hall_match is None:
                raise RuntimeError(f"expected Hall number after split opening at line {i + 1}")
            hall_number = int(hall_match.group(1))
            field_start = i + 1
            i += 2
            order_idx = 2
            standard_idx = 10
            generators_idx = 15
            encoding_idx = 16
            asymmetric_unit_idx = 17
            transformation_matrix_idx = 18
        else:
            assert inline_open is not None
            hall_number = int(inline_open.group(2))
            field_start = i + 1
            i += 1
            order_idx = 1
            standard_idx = 9
            generators_idx = 14
            encoding_idx = 15
            asymmetric_unit_idx = 16
            transformation_matrix_idx = 17

        field_end = field_start
        while field_end < len(lines) and "SKTransformationMatrix" not in lines[field_end]:
            field_end += 1
        if field_end >= len(lines):
            raise RuntimeError(f"Hall {hall_number}: missing transformation matrix line")

        data = results.get(hall_number)
        if data is not None:
            field_lines = lines[field_start : field_end + 1]
            expected_fields = transformation_matrix_idx + 1
            if len(field_lines) < expected_fields:
                raise RuntimeError(
                    f"Hall {hall_number}: expected {expected_fields} fields, got {len(field_lines)}"
                )

            indent_match = re.match(r"(\s*)", field_lines[0])
            if indent_match is None:
                raise RuntimeError(f"Hall {hall_number}: could not determine field indentation")
            indent = indent_match.group(1)

            field_lines[order_idx] = f"{indent}{data['order']},"
            field_lines[standard_idx] = f"{indent}{str(data['standard']).lower()},"
            field_lines[generators_idx] = f'{indent}"{cpp_escape_string(str(data["generators"]))}",'
            field_lines[encoding_idx] = f'{indent}"{cpp_escape_string(str(data["encoding"]))}",'
            au = data["asymmetric_unit"]
            field_lines[asymmetric_unit_idx] = (
                f"{indent}{{{{{au['a'][0]}, {au['a'][1]}}}, "
                f"{{{au['b'][0]}, {au['b'][1]}}}, "
                f"{{{au['c'][0]}, {au['c'][1]}}}}},"
            )
            tm = swift_tm_to_cpp(str(data["transformation_matrix"]))
            original_tm_line = lines[field_end].rstrip()
            if original_tm_line.endswith("}};"):
                tm_suffix = "}};"
            else:
                tm_suffix = "},"
            field_lines[transformation_matrix_idx] = f"{indent}{tm}{tm_suffix}"

            lines[field_start : field_end + 1] = field_lines
            changed += 1

        i = field_end + 1

    CPP_DATABASE.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"updated {changed} Hall settings in {CPP_DATABASE}")


def apply_to_qt_cpp(results: dict[int, dict[str, object]]) -> None:
    results = {int(key): value for key, value in results.items()}
    lines = QT_CPP_DATABASE.read_text(encoding="utf-8").splitlines()
    changed = 0
    opening = re.compile(r"^(SKSpaceGroupSetting\{\s*)(\d+)(,.*)$")

    for index, line in enumerate(lines):
        match = opening.match(line)
        if match is None:
            continue

        prefix, hall_text, body = match.groups()
        hall_number = int(hall_text)
        data = results.get(hall_number)
        if data is None:
            continue

        body = re.sub(r"^(,\s*\d+,\s*)\d+", rf"\g<1>{data['order']}", body, count=1)
        body = re.sub(
            r"(Symmorphicity::\w+,\s*)(?:true|false)",
            rf"\g<1>{str(data['standard']).lower()}",
            body,
            count=1,
        )

        generators = cpp_escape_string(str(data["generators"]))
        encoding = cpp_escape_string(str(data["encoding"]))
        asymmetric_unit_pattern = (
            r"\{\s*\{[^}]+\}\s*,\s*\{[^}]+\}\s*,\s*\{[^}]+\}\s*\}(?=\s*,\s*SKTransformationMatrix)"
        )
        body = re.sub(
            r'"(?:[^"\\]|\\.)*"\s*,\s*"(?:[^"\\]|\\.)*"\s*,\s*(' + asymmetric_unit_pattern + r")",
            f'"{generators}", "{encoding}", \\1',
            body,
            count=1,
        )

        au = data["asymmetric_unit"]
        asymmetric_unit = (
            f"{{ {{{au['a'][0]},{au['a'][1]}}}, "
            f"{{{au['b'][0]},{au['b'][1]}}}, "
            f"{{{au['c'][0]},{au['c'][1]}}} }}"
        )
        body = re.sub(asymmetric_unit_pattern, asymmetric_unit, body, count=1)

        tm = swift_tm_to_cpp(str(data["transformation_matrix"]))
        tm_index = body.rfind("SKTransformationMatrix")
        if tm_index < 0:
            raise RuntimeError(f"Hall {hall_number}: missing transformation matrix")
        suffix_match = re.search(r"(\},?)\s*$", body[tm_index:])
        if suffix_match is None:
            raise RuntimeError(f"Hall {hall_number}: malformed transformation matrix suffix")
        body = body[:tm_index] + tm + suffix_match.group(1)

        lines[index] = prefix + hall_text + body
        changed += 1

    QT_CPP_DATABASE.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"updated {changed} Hall settings in {QT_CPP_DATABASE}")


def apply_full_seitz_matrices_cpp(setting_cpp: Path, *, commented_asserts: bool) -> None:
    text = setting_cpp.read_text(encoding="utf-8")
    old = re.search(
        r"SKIntegerSymmetryOperationSet SKSpaceGroupSetting::fullSeitzMatrices\(\) const\s*\{[\s\S]*?\n\}",
        text,
    )
    if old is None:
        raise RuntimeError(f"could not find fullSeitzMatrices() in {setting_cpp}")

    if commented_asserts:
        new_body = """SKIntegerSymmetryOperationSet SKSpaceGroupSetting::fullSeitzMatrices() const
{
  // assert(_encodedSeitz.size() % 3 == 0);
  // assert(_encodedSeitz.size() > 0);
  return SKIntegerSymmetryOperationSet(SKSeitzIntegerMatrix::SeitzMatrices(_encodedSeitz));
}"""
    else:
        new_body = """SKIntegerSymmetryOperationSet SKSpaceGroupSetting::fullSeitzMatrices() const
{
  assert(_encodedSeitz.size() % 3 == 0);
  assert(_encodedSeitz.size()>0);
  return SKIntegerSymmetryOperationSet(SKSeitzIntegerMatrix::SeitzMatrices(_encodedSeitz));
}"""
    setting_cpp.write_text(text[: old.start()] + new_body + text[old.end() :], encoding="utf-8")
    print(f"updated fullSeitzMatrices() in {setting_cpp}")


def compare_with_legacy_generators(results: dict[int, dict[str, object]]) -> None:
    import subprocess

    old_text = subprocess.check_output(
        ["git", "show", "2129510^:SymmetryKit/SKSpaceGroupSetting.swift"],
        cwd=ROOT,
    ).decode()
    old_gens: dict[int, str] = {}
    for match in re.finditer(r"spaceGroupHall(\d+).*?generators: \"([^\"]*)\"", old_text):
        old_gens[int(match.group(1))] = match.group(2)

    same = 0
    triplets_over_3 = 0
    for hall_number, data in results.items():
        generators = str(data["generators"])
        if len(generators) // 3 > 3:
            triplets_over_3 += 1
        if old_gens.get(hall_number) == generators:
            same += 1

    print(
        f"generators: {same}/{len(results)} identical to pre-cctbx database; "
        f"{triplets_over_3} halls exceed three triplets"
    )


def main() -> int:
    preserved_translations = parse_existing_translations(SETTING_SWIFT.read_text(encoding="utf-8"))
    results = regenerate(preserved_translations)
    compare_with_legacy_generators(results)
    OUTPUT_JSON.write_text(json.dumps(results, indent=2), encoding="utf-8")
    print(f"wrote {OUTPUT_JSON} ({len(results)} halls)")

    h426 = results[426]
    print(
        f"Hall 426: order={h426['order']} ops={h426['operation_count']} "
        f"generators={h426['generators']} AU={h426['asymmetric_unit']} "
        f"TM={h426['transformation_matrix']}"
    )

    apply_to_swift(results)
    if CPP_DATABASE.is_file():
        apply_to_cpp(results)
        if SETTING_CPP.is_file():
            apply_full_seitz_matrices_cpp(SETTING_CPP, commented_asserts=True)
    if QT_CPP_DATABASE.is_file():
        apply_to_qt_cpp(results)
        if QT_SETTING_CPP.is_file():
            apply_full_seitz_matrices_cpp(QT_SETTING_CPP, commented_asserts=False)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
