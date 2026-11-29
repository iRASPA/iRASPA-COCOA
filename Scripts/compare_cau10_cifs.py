#!/usr/bin/env python3
"""Compare CAU-10 sym CIF (expanded via Hall 426) with the P1 reference CIF."""

from __future__ import annotations

import math
import re
import sys
from collections import Counter
from pathlib import Path

from cctbx import sgtbx

ROOT = Path(__file__).resolve().parents[1]
SETTING_SWIFT = ROOT / "SymmetryKit" / "SKSpaceGroupSetting.swift"
SEITZ_SWIFT = ROOT / "SymmetryKit" / "SKSeitzIntegerMatrix.swift"

ELEMENT_Z = {
    "H": 1,
    "C": 6,
    "N": 7,
    "O": 8,
    "Al": 13,
    "Si": 14,
}

HALL_426 = " I 4bw 2bw -1bw"
PRECISION = 1e-3


def load_hall426_encoding() -> str:
    match = re.search(
        r'spaceGroupHall426 = SKSpaceGroupSetting\(.*?encoding: "([^"]+)"',
        SETTING_SWIFT.read_text(encoding="utf-8"),
        re.DOTALL,
    )
    if not match:
        raise RuntimeError("Hall 426 encoding not found in SKSpaceGroupSetting.swift")
    return match.group(1)


def load_seitz_data() -> list[dict[str, int]]:
    rows = re.findall(
        r'SKOneThirdSeitzMatrix\([^)]*encoding: "([^"]*)"\s*,\s*r1:\s*(-?\d+)\s*,\s*r2:\s*(-?\d+)\s*,\s*r3:\s*(-?\d+)\s*,\s*t:\s*(-?\d+)',
        SEITZ_SWIFT.read_text(encoding="utf-8"),
    )
    seitz_data: dict[int, dict[str, int]] = {}
    for enc, r1, r2, r3, t in rows:
        if len(enc) != 1:
            continue
        idx = ord(enc) - ord("0")
        seitz_data[idx] = {"r1": int(r1), "r2": int(r2), "r3": int(r3), "t": int(t)}
    return seitz_data


def decode_iraspa_matrix(triple: str, seitz_data: dict[int, dict[str, int]]) -> tuple[list[list[int]], list[int]]:
    indices = [ord(c) - ord("0") for c in triple]
    rot = [[0, 0, 0] for _ in range(3)]
    trans = [0, 0, 0]
    for row, idx in enumerate(indices):
        entry = seitz_data[idx]
        rot[0][row] = entry["r1"]
        rot[1][row] = entry["r2"]
        rot[2][row] = entry["r3"]
        trans[row] = entry["t"]
    return rot, trans


def apply_iraspa_encoding(
    encoding: str,
    atoms: list[tuple[int, tuple[float, float, float]]],
    seitz_data: dict[int, dict[str, int]],
) -> list[tuple[int, tuple[float, float, float]]]:
    ops = [decode_iraspa_matrix(encoding[i : i + 3], seitz_data) for i in range(0, len(encoding), 3)]
    expanded: list[tuple[int, tuple[float, float, float]]] = []
    for z, pos in atoms:
        x, y, zf = pos
        for rot, trans in ops:
            nx = rot[0][0] * x + rot[1][0] * y + rot[2][0] * zf + trans[0] / 24.0
            ny = rot[0][1] * x + rot[1][1] * y + rot[2][1] * zf + trans[1] / 24.0
            nz = rot[0][2] * x + rot[1][2] * y + rot[2][2] * zf + trans[2] / 24.0
            expanded.append((z, fract((nx, ny, nz))))
    return expanded


def parse_cif_atoms(path: Path) -> tuple[tuple[float, float, float, float, float, float], list[tuple[int, tuple[float, float, float]]]]:
    text = path.read_text(encoding="utf-8")
    cell = {}
    for key, tag in [
        ("a", r"_cell_length_a\s+([\d.]+)"),
        ("b", r"_cell_length_b\s+([\d.]+)"),
        ("c", r"_cell_length_c\s+([\d.]+)"),
        ("alpha", r"_cell_angle_alpha\s+([\d.]+)"),
        ("beta", r"_cell_angle_beta\s+([\d.]+)"),
        ("gamma", r"_cell_angle_gamma\s+([\d.]+)"),
    ]:
        m = re.search(tag, text)
        if not m:
            raise ValueError(f"{path}: missing {key}")
        cell[key] = float(m.group(1))

    atoms: list[tuple[int, tuple[float, float, float]]] = []
    in_atom_loop = False
    for line in text.splitlines():
        if line.strip() == "loop_":
            in_atom_loop = False
            continue
        if "_atom_site_label" in line:
            in_atom_loop = True
            continue
        if not in_atom_loop:
            continue
        if line.strip().startswith("_"):
            continue
        parts = line.split()
        if len(parts) < 5:
            continue
        symbol = parts[1]
        z = ELEMENT_Z.get(symbol)
        if z is None:
            continue
        x, y, zf = map(float, parts[2:5])
        atoms.append((z, (x, y, zf)))

    return (
        (cell["a"], cell["b"], cell["c"], cell["alpha"], cell["beta"], cell["gamma"]),
        atoms,
    )


def fract(pos: tuple[float, float, float]) -> tuple[float, float, float]:
    x, y, z = pos
    return (x % 1.0, y % 1.0, z % 1.0)


def apply_cctbx(hall: str, atoms: list[tuple[int, tuple[float, float, float]]]) -> list[tuple[int, tuple[float, float, float]]]:
    sg = sgtbx.space_group(hall)
    ops = list(sg.all_ops())
    expanded: list[tuple[int, tuple[float, float, float]]] = []
    for z, pos in atoms:
        for op in ops:
            arr = op.as_double_array()
            x, y, zf = pos
            nx = arr[0] * x + arr[1] * y + arr[2] * zf + arr[9]
            ny = arr[3] * x + arr[4] * y + arr[5] * zf + arr[10]
            nz = arr[6] * x + arr[7] * y + arr[8] * zf + arr[11]
            expanded.append((z, fract((nx, ny, nz))))
    return expanded


def deduplicate(
    atoms: list[tuple[int, tuple[float, float, float]]],
    cell: tuple[float, float, float, float, float, float],
    cutoff: float = 0.3,
) -> list[tuple[int, tuple[float, float, float]]]:
    a, b, c, *_ = cell

    def to_cart(frac: tuple[float, float, float]) -> tuple[float, float, float]:
        x, y, z = frac
        return (x * a, y * b, z * c)

    unique: list[tuple[int, tuple[float, float, float]]] = []
    carts: list[tuple[float, float, float]] = []
    for z, frac_pos in atoms:
        cart = to_cart(frac_pos)
        if any(
            math.dist(cart, uc) < cutoff and z == uz
            for (uz, _), uc in zip(unique, carts)
        ):
            continue
        unique.append((z, frac_pos))
        carts.append(cart)
    return unique


def multiset_key(atoms: list[tuple[int, tuple[float, float, float]]], precision: float) -> Counter:
    keyed = []
    for z, (x, y, zf) in atoms:
        keyed.append(
            (
                z,
                round(x / precision) * precision,
                round(y / precision) * precision,
                round(zf / precision) * precision,
            )
        )
    return Counter(keyed)


def compare_sets(
    name_a: str,
    atoms_a: list[tuple[int, tuple[float, float, float]]],
    name_b: str,
    atoms_b: list[tuple[int, tuple[float, float, float]]],
) -> bool:
    ca = multiset_key(atoms_a, PRECISION)
    cb = multiset_key(atoms_b, PRECISION)
    only_a = ca - cb
    only_b = cb - ca
    print(f"\n{name_a}: {len(atoms_a)} atoms")
    print(f"{name_b}: {len(atoms_b)} atoms")
    print(f"Unique positions match (tol={PRECISION}): {ca == cb}")
    if only_a:
        print(f"  Only in {name_a} ({sum(only_a.values())}):")
        for item, count in sorted(only_a.items())[:10]:
            print(f"    {item} x{count}")
    if only_b:
        print(f"  Only in {name_b} ({sum(only_b.values())}):")
        for item, count in sorted(only_b.items())[:10]:
            print(f"    {item} x{count}")
    return ca == cb


def main() -> int:
    sym_path = Path.home() / "CAU-10-H_DDEC6_RASPA_sym.cif"
    p1_path = Path.home() / "CAU-10-H_DDEC6_RASPA_P1.cif"
    for p in (sym_path, p1_path):
        if not p.exists():
            print(f"Missing file: {p}", file=sys.stderr)
            return 1

    sym_cell, sym_atoms = parse_cif_atoms(sym_path)
    _, p1_atoms = parse_cif_atoms(p1_path)

    print("=== Input ===")
    print(f"sym.cif asymmetric atoms: {len(sym_atoms)}")
    print(f"P1.cif atoms: {len(p1_atoms)}")
    print(f"Hall symbol: {HALL_426.strip()!r}")

    encoding = load_hall426_encoding()
    seitz_data = load_seitz_data()
    print(f"Hall 426 iRASPA encoded operations: {len(encoding) // 3}")

    iraspa_raw = apply_iraspa_encoding(encoding, sym_atoms, seitz_data)
    iraspa_dedup = deduplicate(iraspa_raw, sym_cell)

    expanded_raw = apply_cctbx(HALL_426, sym_atoms)
    expanded_dedup = deduplicate(expanded_raw, sym_cell)

    print("\n=== After iRASPA Hall-426 encoding expansion ===")
    print(f"Raw images: {len(iraspa_raw)}")
    print(f"After deduplication: {len(iraspa_dedup)}")
    iraspa_match = compare_sets("iRASPA sym expanded", iraspa_dedup, "P1 reference", p1_atoms)

    print("\n=== After cctbx expansion of sym.cif (cross-check) ===")
    print(f"Raw images: {len(expanded_raw)}")
    print(f"After deduplication: {len(expanded_dedup)}")
    cctbx_match = compare_sets("cctbx sym expanded", expanded_dedup, "P1 reference", p1_atoms)

    print("\n=== iRASPA encoding vs cctbx ===")
    print(f"Match: {multiset_key(iraspa_dedup, PRECISION) == multiset_key(expanded_dedup, PRECISION)}")

    print("\n=== Element counts ===")
    for label, atoms in [
        ("sym asymmetric", sym_atoms),
        ("iRASPA expanded dedup", iraspa_dedup),
        ("P1", p1_atoms),
    ]:
        counts = Counter(z for z, _ in atoms)
        print(f"{label}: {dict(sorted(counts.items()))}")

    return 0 if iraspa_match else 2


if __name__ == "__main__":
    raise SystemExit(main())
