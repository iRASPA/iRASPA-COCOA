#!/usr/bin/env python3
"""Regenerate the static Wyckoff table from SymmetryKit's Seitz operations.

All geometry uses exact integer arithmetic in units of 1/24 of a cell.
As in regenerate_hall_database.py, cctbx is used only at generation time.
Verified Volume A assignments take precedence over cctbx naming.
"""
import ast
import hashlib
import re
from functools import lru_cache
from pathlib import Path

from cctbx import sgtbx

KIT = Path(__file__).resolve().parents[1] / "SymmetryKit"
AXES = range(3)
IDENTITY = ((1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0))


def settings():
    """Decode the same three row codes per operation as SKSeitzIntegerMatrix."""
    text = (KIT / "SKSeitzIntegerMatrix.swift").read_text()
    rows = {ast.literal_eval(key): tuple(map(int, row)) for key, *row in re.findall(
        r'encoding: ("[^"]*")\s*,\s*r1:\s*(-?\d+)\s*,\s*r2:\s*(-?\d+)\s*,\s*r3:\s*(-?\d+)\s*,\s*t:\s*(\d+)', text)}
    for line in (KIT / "SKSpaceGroupSetting.swift").read_text().splitlines():
        if "static let spaceGroupHall" not in line:
            continue
        hall = int(re.search(r'spaceGroupHall(\d+)', line)[1])
        if not hall:
            continue
        codes = ast.literal_eval(line.split("encoding: ")[1].split(",")[0])
        operations = [tuple(rows[c] for c in codes[i:i+3]) for i in range(0, len(codes), 3)]
        point_group = int(re.search(r'pointGroupNumber:\s*(\d+)', line)[1])
        yield hall, operations, point_group


def compose(left, right):
    """Compose affine maps, reducing translations modulo one lattice period."""
    result = []
    for a, b, c, t in left:
        row = [a*x + b*y + c*z for x, y, z in zip(*right)]
        row[3] = (row[3] + t) % 24
        result.append(tuple(row))
    return tuple(result)


@lru_cache(None)
def canonical(flat):
    """Make an affine point, line or plane independent of its parameterization.

    Choose the first unit coordinate of a primitive direction (line) or
    normal (plane). These exist for every flat in the 530 Hall settings.
    """
    *columns, offset = zip(*flat)
    basis = [v for v in columns if any(v)]
    if not basis:
        return flat
    if len(basis) == 3:
        return IDENTITY
    if len(basis) == 1:
        direction = basis[0]
        i = next(i for i in AXES if abs(direction[i]) == 1)
        result = []
        for j in AXES:
            scale = direction[j] * direction[i]
            row = [0, 0, 0, (offset[j] - scale * offset[i]) % 24]
            row[i] = scale
            result.append(tuple(row))
        return tuple(result)
    (a, b, c), (d, e, f) = basis
    normal = (b*f - c*e, c*d - a*f, a*e - b*d)
    i = next(i for i in AXES if abs(normal[i]) == 1)
    row = [-v * normal[i] for v in normal]
    row[i] = 0
    row.append(sum(x*y for x, y in zip(normal, offset)) * normal[i] % 24)
    result = list(IDENTITY)
    result[i] = tuple(row)
    return tuple(result)


def fixed_parts(flat, operation):
    """Intersect flat(u) with operation(flat(u)) = flat(u) modulo the lattice.

    Eliminate a free coordinate and recurse on the remaining equations. A
    pivot of magnitude n gives n branches modulo 24, e.g. 2x = 0 gives
    both x = 0 and x = 1/2. A nonzero constant residual rules out a branch.
    """
    image = compose(operation, flat)
    if image == flat:
        yield canonical(flat)
        return
    equations = [tuple(x-y for x, y in zip(a, b)) for a, b in zip(image, flat) if a != b]
    if any(not any(eq[:3]) for eq in equations):
        return
    n, i, eq = min((abs(eq[i]), i, eq) for eq in equations for i in AXES if eq[i])
    assert all(v % n == 0 for v in eq) and 24 % n == 0, (flat, operation, eq)
    for branch in range(n):
        row = [-v // eq[i] for v in eq]
        row[i] = 0
        row[3] += branch * (24 // n)
        substitution = list(IDENTITY)
        substitution[i] = tuple(row)
        yield from fixed_parts(compose(flat, substitution), operation)


def families(operations):
    """Close the full cell under fixed-set intersections, once per orbit."""
    pending = {IDENTITY}
    visited = set()
    while pending:
        flat = pending.pop()
        if flat in visited:
            continue
        orbit = {canonical(compose(op, flat)) for op in operations}
        visited.update(orbit)
        representative = min(orbit)
        stabilizer = []
        for op in operations:
            if compose(op, representative) == representative:
                stabilizer.append(op)
            else:
                pending.update(fixed_parts(representative, op))
        assert len(operations) % len(stabilizer) == 0
        yield representative, len(operations) // len(stabilizer), stabilizer


def signature(operations):
    """Point group fingerprint from the determinant and trace of each rotation."""
    rotations = {tuple(row[:3] for row in op) for op in operations}
    result = []
    for (a, b, c), (d, e, f), (g, h, i) in rotations:
        det = a*(e*i - f*h) - b*(d*i - f*g) + c*(d*h - e*g)
        result.append((det, a + e + i))
    return tuple(sorted(result))


LETTERS = "abcdefghijklmnopqrstuvwxyzα"


# Hahn, International Tables for Crystallography A (2005), fifth edition.
# These representatives identify verified families by geometry, so the result
# does not depend on which letter a particular cctbx version gives the family.
# See Tests/WyckoffVerification.md for the printed pages and basis changes.
X, Y, Z = IDENTITY
O, Q, H, T = ((0, 0, 0, t) for t in (0, 6, 12, 18))  # 0, 1/4, 1/2, 3/4
ITA_SITES = {
    64: dict(c=(H,O,H), d=(H,H,H)),
    65: dict(c=(H,O,O), d=(H,H,O), e=(Q,Q,Q), f=(Q,Q,T)),
    67: dict(c=(H,H,O), d=(H,H,H)),
    68: dict(c=(O,H,O), d=(O,H,H), e=(Q,Q,Q), f=(T,Q,Q)),
    73: dict(e=(T,Y,T), f=(T,Y,Q)),
    76: dict(e=(T,T,Z), f=(Q,T,Z)),
    82: dict(b=(O,O,H), d=(H,O,O)),
    83: dict(b=(H,O,H), d=(O,O,H)),
    85: dict(b=(H,O,O), d=(O,H,O)),
    86: dict(b=(H,H,O), d=(H,O,O)),
    91: dict(c=(O,Q,Q), d=(H,Q,T)),
    92: dict(c=(T,Q,T), d=(Q,Q,T)),
    97: dict(c=(Q,O,Q), d=(T,H,Q)),
    98: dict(c=(T,T,Q), d=(T,Q,Q)),
    416: dict(e=(Q,Q,Q), f=(T,T,T), k=(X,(1,0,0,12),Q), l=(X,(1,0,0,12),T)),
    420: dict(a=(O,O,O), b=(O,O,H)),
    422: dict(c=(Q,Q,Q), d=(Q,Q,T), g=(X,X,Q), h=(X,X,T)),
    495: dict(b=(Q,Q,Q), c=(T,T,T)),
    521: dict(i=(Q,Y,(0,-1,0,12)), j=(Q,Y,(0,1,0,12))),
    522: dict(i=(H,Y,(0,1,0,12)), j=(H,Y,(0,-1,0,0))),
}


def verified_letters(hall, symbols, operations, source_halls, previous):
    """Use printed sites or carry a printed setting through its change of basis."""
    symbol = symbols[hall - 1]
    axes = symbol.qualifier()
    if not axes or (symbol.number() <= 15 and axes.startswith(("b", "c"))):
        sites = ITA_SITES.get(hall, {})
    else:
        # Volume A, Tables 2.2.16.1 and 4.3.2.1. Preserve the source
        # cell and origin choice when permuting monoclinic or orthorhombic axes.
        qualifier = ""
        if symbol.number() <= 15:
            direction = axes.rstrip("123")
            qualifier = ("c" if direction == "-c" else "b") + axes[len(direction):]
            axes = {"a": "bca", "-a": "-bac", "-b": "c-ba", "-c": "ba-c"}[direction]
        source = source_halls[symbol.number(), qualifier, symbol.extension()]
        change = tuple(tuple((-1 if axis.startswith("-") else 1) * int(axis[-1] == c)
                             for c in "abc") + (0,) for axis in re.findall("-?[abc]", axes))
        inverse = tuple(tuple(row[i] for row in change) + (0,) for i in AXES)
        transformed = {compose(compose(change, op), inverse) for op in operations[source]}
        if transformed != set(operations[hall]):
            raise ValueError(f"Hall {hall}: basis change from {source} does not reproduce the group")
        sites = {letter: compose(change, flat) for letter, (_, _, flat) in previous[source].items()}

    names = {}
    for letter, site in sites.items():
        flat = min(canonical(compose(op, site)) for op in operations[hall])
        if flat in names:
            raise ValueError(f"Hall {hall}: duplicate International Tables family for {letter}")
        names[flat] = letter
    return names


def conventional_names(hall, symbols):
    # For I 41/a m d origin choice 1, use the conventional 4a at (0,0,0).
    # In choice 2 this is (0,1/4,-1/8), equivalent by inversion to
    # (0,3/4,1/8). cctbx's automatic basis change can select another origin.
    # Volume A, No. 141, pp. 483 and 485.
    reference = 427 if hall == 426 else hall
    group = sgtbx.space_group(symbols[reference - 1].hall())
    info = sgtbx.space_group_info(group=group)
    table = info.wyckoff_table()
    cell = info.any_compatible_unit_cell(1000)

    def letter_for(flat, multiplicity):
        # Distinct generic parameters avoid intersections with more symmetric sites.
        x, y, z = (a*0.13729 + b*0.25831 + c*0.39471 + t/24 for a, b, c, t in flat)
        if hall == 426:
            y += 1/4
            z -= 1/8
        position = table.mapping(cell, (x, y, z), 1e-6).position()
        if position.multiplicity() != multiplicity:
            raise ValueError(f"Hall {hall}: inconsistent multiplicity for {flat}")
        # cctbx uses @ for the 27th position in P m m m.
        return position.letter().replace("@", "α")

    return table.size(), letter_for


# Name each distinct row in the generated Swift table. The last component
# is the translation in twenty-fourths of a lattice vector.
OFFSETS = {
    0: "zero", 2: "twelfth", 3: "eighth", 4: "sixth", 6: "quarter",
    8: "third", 9: "threeEighths", 10: "fiveTwelfths", 12: "half",
    15: "fiveEighths", 16: "twoThirds", 18: "threeQuarters",
    20: "fiveSixths", 21: "sevenEighths",
}
VARIABLES = {(1, 0, 0): "x", (0, 1, 0): "y", (0, 0, 1): "z",
             (-1, 0, 0): "minusX", (0, -1, 0): "minusY", (0, 2, 0): "twiceY"}


def row_name(row):
    if not any(row[:3]):
        return OFFSETS[row[3]]
    return VARIABLES[row[:3]] + {0: "", 6: "PlusQuarter", 12: "PlusHalf"}[row[3]]


def derive():
    groups = list(settings())
    point_groups = {signature(ops): pg for _, ops, pg in groups}
    assert len(point_groups) == 32
    symbols = list(sgtbx.space_group_symbol_iterator())
    operations = {hall: ops for hall, ops, _ in groups}
    source_halls = {(s.number(), s.qualifier(), s.extension()): h for h, s in enumerate(symbols, 1)}
    previous = {}
    for hall, ops, _ in groups:
        count, letter_for = conventional_names(hall, symbols)
        verified = verified_letters(hall, symbols, operations, source_halls, previous)
        positions = {}
        for flat, multiplicity, stabilizer in families(ops):
            letter = verified.pop(flat, None) or letter_for(flat, multiplicity)
            if letter in positions:
                raise ValueError(f"Hall {hall}: duplicate letter {letter}")
            positions[letter] = (multiplicity, point_groups[signature(stabilizer)], flat)
        if verified:
            raise ValueError(f"Hall {hall}: unmatched International Tables sites {verified}")
        if set(positions) != set(LETTERS[:count]):
            raise ValueError(f"Hall {hall}: incomplete letter assignment")
        previous[hall] = positions
        yield hall, positions


def generate():
    data = dict(derive())
    assert sorted(data) == list(range(1, 531))
    assert sum(map(len, data.values())) == 3467
    # Reference digest from the independent Volume A comparison. Include
    # geometry so permutations of equal-multiplicity sites cannot pass silently.
    digest = hashlib.sha256()
    for hall, entries in sorted(data.items()):
        for letter, (multiplicity, _, flat) in sorted(entries.items()):
            digest.update(f"{hall} {letter} {multiplicity} {flat}\n".encode())
    if digest.hexdigest() != "da395d02193b9a5baafc6476dd95ddd507eaf41eb155a2566b5103b019976639":
        raise ValueError("Wyckoff assignments changed. See Tests/WyckoffVerification.md")

    rows = {r for entries in data.values() for _, _, flat in entries.values() for r in flat}
    lines = []
    for row in sorted(rows):
        lines.append(f"    let {row_name(row)} = Row{row}")
    lines.append("")
    for hall, positions in data.items():
        entries = []
        for letter in LETTERS[:len(positions)]:
            multiplicity, point_group, flat = positions[letter]
            entries.append(f"({multiplicity}, {point_group}, {', '.join(map(row_name, flat))})")
        lines.append(f"    add({hall}, " + ", ".join(entries) + ")")
    path = KIT / "SKWyckoffPosition.swift"
    start, end = "    // BEGIN GENERATED TABLE\n", "    // END GENERATED TABLE\n"
    prefix, rest = path.read_text().split(start)
    _, suffix = rest.split(end)
    path.write_text(prefix + start + "\n".join(lines) + "\n" + end + suffix)


if __name__ == "__main__":
    generate()
