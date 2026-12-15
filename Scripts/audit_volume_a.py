#!/usr/bin/env python3
"""Read-only comparison of SKSpaceGroupSetting with Hahn, Volume A (2005).

Requires pypdf 6.18, numpy, cctbx and a local copy of the 910-page PDF.
Only Hall symbol decoding uses cctbx. All reference operations come from the PDF.
"""
import argparse
import ast
import csv
import logging
import re
from collections import Counter
from fractions import Fraction
from itertools import combinations, product
from math import atan2, gcd, prod
from pathlib import Path

KIT = Path(__file__).resolve().parents[1] / 'SymmetryKit'
ZERO = (0, 0, 0)
I = ((1, 0, 0), (0, 1, 0), (0, 0, 1))
IDENTITY = I, ZERO
NEG = tuple(tuple(-v for v in row) for row in I)
ORIGINS = {48, 50, 59, 68, 70, 85, 86, 88, 125, 126, 129, 130, 133, 134, 137,
           138, 141, 142, 201, 203, 222, 224, 227, 228}
RHOMBO = {146, 148, 155, 160, 161, 166, 167}


def hall_keys():
    """Index the settings in Hall order. These keys carry no operation data."""
    for number in range(1, 231):
        axes = ['abc']
        if 3 <= number <= 15:
            directions = 'b -b c -c a -a' if number in (9, 15) else 'b c a'
            choices = [''] if number in (3, 4, 6, 10, 11) else '123'
            axes = [a + c for a in directions.split() for c in choices]
        elif number in (17, 18, 20, 21, 25, 27, 32, 34, 35, 37, 42, 43, 44, 45,
                        49, 50, 55, 56, 58, 59, 65, 66, 72):
            axes = ['abc', 'cab', 'bca']
        elif number in (26, 28, 29, 30, 31, 33, 36, 38, 39, 40, 41, 46, 51, 52,
                        53, 54, 57, 60, 62, 63, 64, 67, 68, 74):
            axes = ['abc', 'ba-c', 'cab', '-cba', 'bca', 'a-cb']
        elif number in (61, 73):
            axes = ['abc', 'ba-c']
        choices = '12' if number in ORIGINS else 'HR' if number in RHOMBO else ['']
        yield from product([number], axes, choices)


KEYS = dict(enumerate(hall_keys(), 1))
INDEX = {key: h for h, key in KEYS.items()}


def basis(h):
    """Tables 2.2.16.1 and 4.3.2.1. Return the printed setting and coordinate map."""
    n, axes, origin = KEYS[h]
    if axes == 'abc' or (n <= 15 and axes[0] in 'bc'):
        return h, I
    source = 'abc'
    if n <= 15:
        direction = axes.rstrip('123')
        source = ('c' if direction == '-c' else 'b') + axes[len(direction):]
        axes = {'a': 'bca', '-a': '-bac', '-b': 'c-ba', '-c': 'ba-c'}[direction]
    matrix = tuple(tuple((-1 if len(axis) == 2 else 1) * int(c == axis[-1])
                         for c in 'abc') for axis in re.findall('-?[abc]', axes))
    return INDEX[n, source, origin], matrix


def transpose(m):
    return tuple(zip(*m))


def dot(row, v):
    return sum(a*b for a, b in zip(row, v))


def apply(m, v):
    return tuple(dot(row, v) for row in m)


def multiply(a, b):
    return tuple(apply(transpose(b), row) for row in a)


def add(a, b):
    return tuple((x+y) % 24 for x, y in zip(a, b))


def compose(a, b):
    r, t = a
    s, u = b
    return multiply(r, s), add(apply(r, u), t)


def transform(ops, m):
    return {(multiply(multiply(m, r), transpose(m)), add(apply(m, t), ZERO)) for r, t in ops}


def fraction(token):
    if token == '0':
        return 0
    numerator, denominator = 24 * int(token[0]), int(token[1:])
    assert numerator % denominator == 0
    return numerator // denominator


def printed_tables(pages):
    # Cell-choice 1 appears twice for some monoclinic settings.
    duplicate = {135, 139, 147, 151, 155, 159, 163, 167, 179, 183, 187, 191, 195, 199, 203, 207}
    printed = iter(h for h in KEYS if basis(h)[0] == h)
    for p in range(122, 726):
        if p in duplicate:
            continue
        chunks = pages[p].split('General:')
        for before, after in zip(chunks, chunks[1:]):
            h = next(printed)
            n, axes, origin = KEYS[h]
            assert int(re.search(r'No\.(\d+)', pages[p][:90])[1]) == n, (p, h)
            context = pages[p-1] + before
            if origin:
                label = {'H': 'HEXAGONALAXES', 'R': 'RHOMBOHEDRALAXES'}.get(origin, 'ORIGINCHOICE'+origin)
                assert label in context, (p, h)
            if 3 <= n <= 15:
                assert 'UNIQUEAXIS'+axes[0] in context
                if len(axes) > 1:
                    assert 'CELLCHOICE'+axes[1] in context
            yield h, p, before, after
    assert next(printed, None) is None


COORD = r'-?[xyz](?:[+-][xy])?(?:\+(?:12|14|34|13|23|16|56))?'
TRIPLE = re.compile(r'\((\d+)\)' + ','.join([f'({COORD})'] * 3))


def operation(coords):
    rows, shifts = [], []
    for s in coords:
        terms = re.findall(r'([+-]?)([xyz])', s)
        rows.append(tuple(sum((-1 if sign == '-' else 1) for sign, v in terms if v == c) for c in 'xyz'))
        offset = re.search(r'\+(\d+)', s)
        shifts.append(fraction(offset[1]) if offset else 0)
    return tuple(rows), tuple(shifts)


def read_ops(before, after):
    order = int(re.match(r'\d+', after)[0])
    header = before.split('Coordinates')[-1]
    vectors = re.findall(r'\((\d+),(\d+),(\d+)\)\+', header)
    centres = [tuple(map(fraction, t)) for t in vectors] or [ZERO]
    cosets = []
    pos = after.index('(1)')
    for i in range(1, order // len(centres) + 1):
        m = TRIPLE.match(after, pos)
        if not m or int(m[1]) != i:
            raise ValueError((i, after[pos-14:pos+50], header[:65]))
        cosets.append(operation(m.groups()[1:]))
        pos = m.end()
    if TRIPLE.match(after, pos):
        raise ValueError('Extra coordinate triplet beyond declared order')
    ops = {(r, add(t, v)) for r, t in cosets for v in centres}
    assert len(ops) == order and IDENTITY in ops
    # Independent cross-check of the numbered general-position triplets.
    selection = before.split('Generatorsselected')[-1].split('Positions')[0]
    generators = [cosets[int(k)-1] for k in re.findall(r'\((\d+)\)', selection)]
    for v in re.findall(r't\((\d+),(\d+),(\d+)\)', selection):
        generators.append((I, tuple(bound(a) % 24 for a in v)))
    assert closure(generators) == ops
    return ops


def vectors(text):
    return [ast.literal_eval(x) for x in re.findall(r'SIMD3<Int32>(\([^)]+\))', text)]


def swift_table():
    seitz = (KIT / 'SKSeitzIntegerMatrix.swift').read_text()
    rows = {ast.literal_eval(code): tuple(map(int, row)) for code, *row in re.findall(
        r'encoding: ("[^"]*")\s*,\s*r1:\s*(-?\d+)\s*,\s*r2:\s*(-?\d+)\s*,\s*r3:\s*(-?\d+)\s*,\s*t:\s*(\d+)', seitz)}

    def decode(text):
        assert len(text) % 3 == 0
        for offset in range(0, len(text), 3):
            block = [rows[c] for c in text[offset:offset+3]]
            yield tuple(row[:3] for row in block), tuple(row[3] % 24 for row in block)

    rotations = (KIT / 'SKRotationMatrix.swift').read_text()
    named = {name: transpose(vectors(cols)) for name, cols in re.findall(
        r'let (\w+)\s*= SKRotationMatrix\((\[SIMD3<Int32>.*?\])\)', rotations)}
    named['identity'] = I
    for line in (KIT / 'SKSpaceGroupSetting.swift').read_text().splitlines():
        match = re.search(r'static let spaceGroupHall(\d+) = SKSpaceGroupSetting\(', line)
        if not match or int(match[1]) == 0:
            continue
        h = int(match[1])
        fields = dict(re.findall(r'(\w+):\s*("(?:\\.|[^"\\])*"|[\w.]+)', line))
        strings = {k: ast.literal_eval(v) for k, v in fields.items() if v.startswith('"')}
        record = {**fields, **strings}
        record['ops'] = list(decode(strings['encoding']))
        record['gens'] = list(decode(strings['generators']))
        record['centre'] = vectors(line.split('symmorphicity:')[0]) or [ZERO]
        record['translations'] = vectors(line.split('latticeTranslations:')[1].split('pointGroupNumber:')[0])
        box, matrix = line.split('asymmetricUnit:')[1].split('transformationMatrix:')
        limits, _, planes = box.partition('planes:')
        record['box'] = tuple(map(int, re.findall(r'-?\d+', limits)))
        record['planes'] = [ast.literal_eval(p) for p in re.findall(r'\.init(\([^)]+\))', planes)]
        assert all(len(p) == 4 for p in record['planes'])
        assert len(record['box']) == 6
        cols = vectors(matrix)
        name = re.search(r'SKRotationMatrix\.(\w+)', matrix)
        if name:
            assert len(cols) <= 1
            record['change'] = named[name[1]], cols[0] if cols else ZERO
        elif len(cols) in (3, 4):
            record['change'] = transpose(cols[:3]), cols[3] if len(cols) == 4 else ZERO
        else:
            assert 'identity' in matrix and len(cols) <= 1
            record['change'] = I, cols[0] if cols else ZERO
        yield h, record


def closure(gens):
    found, pending = {IDENTITY}, [IDENTITY]
    while pending:
        a = pending.pop()
        for b in gens:
            op = compose(a, b)
            if op not in found:
                found.add(op)
                pending.append(op)
        if len(found) > 192:
            raise ValueError('Generator closure exceeds the largest group')
    return found


def references(pages):
    direct = {h: read_ops(b, a) for h, p, b, a in printed_tables(pages)}
    return {h: transform(direct[s], m) for h in KEYS for s, m in [basis(h)]}


def standard_hall(n):
    return next(h for h, (group, axes, e) in KEYS.items()
                if group == n and axes in ('abc', 'b', 'b1') and e not in ('1', 'R'))


def carries(change, source, target):
    # T g = g' T, including the 3-to-1 hexagonal to rhombohedral map.
    return {compose(change, g) for g in source} == {compose(g, change) for g in target}


# Crystallographic classes in International order. The running superscript
# within each Schoenflies class comes from the printed group header.
CLASSES = ('1 -1 2 m 2/m 222 mm2 mmm 4 -4 4/m 422 4mm -42m 4/mmm '
           '3 -3 32 3m -3m 6 -6 6/m 622 6mm -6m2 6/mmm 23 m-3 432 -43m m-3m').split()
SCHOENFLIES = ('C1 Ci C2 Cs C2h D2 C2v D2h C4 S4 C4h D4 C4v D2d D4h '
               'C3 C3i D3 C3v D3d C6 C3h C6h D6 C6v D3h D6h T Th O Td Oh').split()
ORIENTED = {'-4m2': '-42m', '312': '32', '321': '32', '3m1': '3m', '31m': '3m',
            '-3m1': '-3m', '-31m': '-3m', '-62m': '-6m2'}
SYSTEMS = 'Triclinic|Monoclinic|Orthorhombic|Tetragonal|Trigonal|Hexagonal|Cubic'


def header(pages, h, p, before):
    n, axes, origin = KEYS[h]
    # Some single-page entries print the three fields in reverse order.
    title = before if re.search(SYSTEMS, before[:80]) else pages[p-1]
    text, tail = re.split(SYSTEMS, title, maxsplit=1)
    if not text:
        pg, sc, hm = re.fullmatch(r'([346-]+m?)([CD]\d+[d]?)([RP].+)', tail.split('Patterson')[0]).groups()
        text = hm + sc + pg
    matches = []
    for pg in CLASSES + list(ORIENTED):
        index = CLASSES.index(ORIENTED.get(pg, pg))
        sc = SCHOENFLIES[index]
        m = re.fullmatch(r'(.+)' + sc[0] + r'(\d+)' + sc[1:] + pg, text)
        if m:
            matches.append((m[1], index+1, sc + '^' + m[2]))
    if len(matches) != 1:
        raise ValueError((h, p, text, matches))
    hm, pg, sc = matches[0]
    if 3 <= n <= 15:
        if axes[-1] in '23':
            hm = re.search(r'([PABCI][12mabcn/]+)UNIQUEAXIS', before)[1]
        else:
            hm = pages[p-1].split('No.'+str(n))[1].split('Patterson')[0]
    return hm, pg, sc


def change_symbol(hm, m):
    if m == I:
        return hm
    order = [next(i for i, a in enumerate(row) if a) for row in m]
    names = {axis: 'abc'[order.index(i)] for i, axis in enumerate('abc')}
    names.update({k.upper(): v.upper() for k, v in names.items()})
    # For monoclinic 21/m and padded forms like 121 require three tokens.
    component = r'(21?/[mabcn]|21|[12mabcden])'
    components = re.fullmatch(component * 3, hm[1:]).groups()
    return (hm[0] + ''.join(components[i] for i in order)).translate(str.maketrans(names))


def determinant(m):
    a, b, c = m
    return sum(a[i]*(b[j]*c[k] - b[k]*c[j]) for i, j, k in [(0, 1, 2), (1, 2, 0), (2, 0, 1)])


def symmorphicity(ops):
    """Test stabilizers on the 1/24 grid, which includes representatives of
    the fixed-coordinate families in this edition. See Volume A §8.1.6 and
    https://dictionary.iucr.org/Symmorphic_space_groups for Fedorov's split.
    """
    import numpy as np
    # A common point of every proper rotation is necessary for both classes.
    points = np.indices((24, 24, 24), dtype=np.int16).reshape(3, -1)
    rotations = {r for r, t in ops}
    improper = False
    for r in sorted(rotations, key=determinant, reverse=True):
        if r == I:
            continue
        improper |= determinant(r) < 0
        residual = (points - np.asarray(r) @ points) % 24
        fixed = np.zeros(points.shape[1], dtype=bool)
        for s, t in ops:
            if r == s:
                fixed |= (residual == np.array(t)[:, None]).all(axis=0)
        points = points[:, fixed]
        if not points.size:
            return 'hemisymmorphic' if improper else 'asymmorphic'
    return 'symmorphic'


def bound(s):
    if s.startswith('-'):
        return -bound(s[1:])
    return 24 if s == '1' else fraction(s)


def affine_expression(token):
    """Parse one of the linear forms in the printed Volume A inequalities."""
    divisor = 1
    if '/' in token:
        token, denom = token.split('/')
        token = token.strip('()')
        divisor = int(denom)
    terms = re.findall(r'[+-]?[^+-]+', token)
    values = [0, 0, 0, 0]
    for term in terms:
        if term[-1] in 'xyz':
            index = 'xyz'.index(term[-1])
            coefficient = term[:-1]
            values[index] += int(coefficient+'1' if coefficient in ('', '+', '-') else coefficient)
        else:
            # Stacked fractions have no slash in the extracted text.
            sign = -1 if term.startswith('-') else 1
            digits = term.lstrip('+-')
            values[3] += sign * (int(digits)*24 if len(digits) == 1 else fraction(digits))
    return values, divisor


def printed_planes(expr):
    """Expand min/max and paired limits into primitive integer half-spaces."""
    result = set()
    for chain in expr.split(';'):
        parts = chain.split('≤')
        for low, high in zip(parts, parts[1:]):
            lhs = low[4:-1].split(',') if low.startswith('max(') else [low]
            rhs = high[4:-1].split(',') if high.startswith('min(') else [high]
            for a, b in product(lhs, rhs):
                x, u = affine_expression(a)
                y, v = affine_expression(b)
                diff = [i*v - j*u for i, j in zip(x, y)]
                diff[-1] *= -1
                scale = gcd(*diff)
                result.add(tuple(k//scale for k in diff))
    return result


def printed_bounds(text):
    asu = text.split('Asymmetricunit')[-1]
    m = re.match(';'.join(r'(-?\d+)≤' + v + r'≤(-?\d+)' for v in 'xyz'), asu)
    limits = list(map(bound, m.groups()))
    rest = asu[m.end():]
    expr = re.split('Vertices|Symmetryoperations|Generators', rest[1:])[0] if rest.startswith(';') else ''
    return tuple(zip(limits[::2], limits[1::2])), printed_planes(expr)


def rotate_box(bounds, matrix):
    result = []
    for row in matrix:
        i = next(i for i, k in enumerate(row) if k)
        low, high = bounds[i]
        result.append((low, high) if row[i] > 0 else (-high, -low))
    return tuple(result)


def swift_box(encoded):
    # The low bit marks an open end. Report numeric bounds separately.
    for low, high in zip(encoded[::2], encoded[1::2]):
        assert low % 2 == 0 and (high % 2 == 0 or high == 49)
    return tuple((low//2, high//2) for low, high in zip(encoded[::2], encoded[1::2]))


def region_vertices(limits, planes):
    """Enumerate feasible triple intersections in units of 1/24."""
    faces = list(planes)
    for i, (low, high) in enumerate(limits):
        faces.extend([NEG[i] + (-low,), I[i] + (high,)])
    vertices = set()
    for triple in combinations(faces, 3):
        m = [f[:3] for f in triple]
        denominator = determinant(m)
        if denominator == 0:
            continue
        columns = list(transpose(m))
        d = tuple(f[3] for f in triple)
        vertex = tuple(Fraction(determinant(columns[:i] + [d] + columns[i+1:]), denominator)
                       for i in range(3))
        if all(dot(f[:3], vertex) <= f[3] for f in faces):
            vertices.add(vertex)
    return faces, vertices


def volume_times_six(faces, vertices):
    """Triangulate the boundary and sum tetrahedra from one vertex."""
    origin = vertices[0]
    total = 0
    for face in faces:
        points = [v for v in vertices if dot(face[:3], v) == face[3]]
        if len(points) < 3 or origin in points:
            continue
        drop = next(d for d in range(3) if face[d])
        i, j = [k for k in range(3) if k != drop]
        x = sum(v[i] for v in points)
        y = sum(v[j] for v in points)
        n = len(points)
        points.sort(key=lambda v: atan2(n*v[j]-y, n*v[i]-x))
        delta = [tuple(a-b for a, b in zip(v, origin)) for v in points]
        total += sum(abs(determinant((delta[0], a, b))) for a, b in zip(delta[1:], delta[2:]))
    return total


def separated(vertices, image, faces):
    """Separating-axis test. Contact along shared faces or edges is allowed."""
    if any(all(dot(f[:3], p) >= f[3] for p in image) for f in faces):
        return True
    # Cross products of chord pairs include all face normals of both
    # polyhedra and all edge-edge directions required by the test.
    chords = [tuple(x-y for x, y in zip(a, b)) for points in (vertices, image)
              for a, b in combinations(points, 2)]
    for a, b in combinations(chords, 2):
        axis = tuple(a[i]*b[j] - a[j]*b[i] for i, j in [(1, 2), (2, 0), (0, 1)])
        if axis == ZERO:
            continue
        left = [dot(axis, p) for p in vertices]
        right = [dot(axis, p) for p in image]
        if max(left) <= min(right) or max(right) <= min(left):
            return True
    return False


def verify_region(ops, encoded, planes):
    """Check that the periodic symmetry copies tile one cell.

    Equal total volume and disjoint interiors imply coverage for a finite
    union of closed regions on the torus. An open end is allowed only on
    a full period independent of every plane, so it cannot leave a gap.
    """
    limits = swift_box(encoded)
    for i, (lo, hi) in enumerate(limits):
        assert 0 < hi-lo <= 24
        if encoded[2*i+1] % 2:
            assert hi-lo == 24 and not any(p[i] for p in planes)
    faces, exact = region_vertices(limits, planes)
    assert exact and all(v.denominator == 1 for p in exact for v in p)
    vertices = sorted(tuple(map(int, point)) for point in exact)
    if volume_times_six(faces, vertices)*len(ops) != 6*24**3:
        return 'wrong volume'
    for r, t in ops:
        if (r, t) == IDENTITY:
            continue
        rotated = [apply(r, v) for v in vertices]
        # Enumerate just the translations with strictly overlapping boxes.
        shifts = []
        for (lo, hi), values, u in zip(limits, transpose(rotated), t):
            start = (lo - max(values) - u)//24 + 1
            end = (hi - min(values) - u - 1)//24
            shifts.append([u + 24*k for k in range(start, end+1)])
        for shift in product(*shifts):
            image = [tuple(x+y for x, y in zip(v, shift)) for v in rotated]
            if not separated(vertices, image, faces):
                return 'overlap'
    return 'complete'


def centring_name(translations):
    if len(translations) == 1:
        return 'primitive'
    if len(translations) == 3:
        return 'r'
    if len(translations) == 4:
        return 'face'
    v, = translations - {ZERO}
    return 'body' if all(v) else 'abc'[v.index(0)] + '_face'


def hall_operations(name):
    # Decode the supplied symbol, never look up operations by setting number.
    from cctbx import sgtbx
    result = set()
    for op in sgtbx.space_group(name):
        r, t = op.r(), op.t()
        assert r.den() == 1 and 24 % t.den() == 0
        result.add((tuple(tuple(r.num()[3*i:3*i+3]) for i in range(3)),
                    tuple((a * (24 // t.den())) % 24 for a in t.num())))
    return result


def change_status(h, change, ref):
    n, axes, origin = KEYS[h]
    s = standard_hall(n)
    if determinant(change[0]) != (3 if origin == 'R' else 1):
        return 'wrong determinant'
    if carries(change, ref[s], ref[h]):
        return 'match'
    # Diagnostics only. An alternate interpretation is not counted as a pass.
    if n in ORIGINS and carries(change, ref[s-1], ref[h]):
        return 'from origin 1 only'
    if carries((transpose(change[0]), ZERO), ref[h], ref[s]):
        return 'transpose maps back'
    return 'unresolved'


def page_number(text):
    m = re.search(r'(\d{3})$|,p\.(\d{3})\.Copyright', text)
    return int(m[1] or m[2])


def wyckoff_table():
    """Read Swift's affine projectors for the supplemental letter-transfer test."""
    text = (KIT / 'SKWyckoffPosition.swift').read_text()
    rows = {name: ast.literal_eval(value) for name, value in re.findall(r'let (\w+) = Row(\(.*?\))', text)}
    for line in text.splitlines():
        if not line.startswith('    add('):
            continue
        h = int(line.split('(')[1].split(',')[0])
        sites = {}
        for letter, fields in zip('abcdefghijklmnopqrstuvwxyzα', re.findall(r'\(([^()]+)\)', line)):
            mult, _, *names = fields.split(', ')
            block = [rows[name] for name in names]
            sites[letter] = (int(mult), tuple(r[:3] for r in block), tuple(r[3] for r in block))
        yield h, sites


def letter_changes(h, change, ref, sites):
    """Follow a generic point from each standard family through the stored map.

    This is a diagnostic of the map, independent of the operation equality test.
    A change of conventional setting can legitimately permute letters.
    """
    scale = 100000

    def image(r, t, point):
        return tuple((v + a*scale) % (24*scale) for v, a in zip(apply(r, point), t))

    params = tuple(24*x for x in (13729, 25831, 39471))
    changed = []
    for letter, (_, r, t) in sites[standard_hall(KEYS[h][0])].items():
        q = image(*change, image(r, t, params))
        orbit = {image(u, v, q) for u, v in ref[h]}
        matches = [label for label, (mult, u, v) in sites[h].items()
                   if mult == len(orbit) and any(image(u, v, x) == x for x in orbit)]
        if len(matches) != 1:
            raise ValueError((h, letter, matches))
        if matches[0] != letter:
            changed.append(letter + '>' + matches[0])
    return ' '.join(changed) or 'none'


def audit(pages):
    records = dict(swift_table())
    sites = dict(wyckoff_table())
    assert sum(map(len, sites.values())) == 3467
    assert len(KEYS) == len(records) == 530 and records.keys() == KEYS.keys()
    ref = references(pages)
    source = {}
    for h, p, before, after in printed_tables(pages):
        source[h] = (page_number(pages[p]), header(pages, h, p, before),
                     printed_bounds(pages[p-1]+before))
    assert len(source) == 306
    pg_table = {int(i): (name, sc) for i, name, sc in re.findall(
        r'number: *(\d+), symbol: *"([^"]+)", *schoenflies: *"([^"]+)"',
        (KIT / 'SKPointGroup.swift').read_text())}
    for h, (n, axes, origin) in KEYS.items():
        s = records[h]
        original, matrix = basis(h)
        page, (hm, pg, sc), (limits, extra) = source[original]
        hm = change_symbol(hm, matrix)
        limits = rotate_box(limits, matrix)
        expected_planes = {apply(matrix, p[:3]) + (p[3],) for p in extra}
        planes = s['planes']
        box = swift_box(s['box'])
        ops = ref[h]
        volume = prod(b-a for a, b in box)*len(ops)
        translations = {t for r, t in ops if r == I}
        inv = {t for r, t in ops if r == NEG}
        centre, = s['centre']
        generators = s['gens'] + [(I, t) for t in s['translations']]
        qualifier = origin if n in RHOMBO else axes
        stored_axes = s['qualifier'] or 'abc'
        stored_hm = s['HM'].replace(' ', '')
        given = set(s['ops'])
        checks = {
            'index': int(s['number']) == h and int(s['spaceGroupNumber']) == n,
            'setting': stored_axes == qualifier and int(s['ext']) == (int(origin) if n in ORIGINS else 0),
            'standard': s['standard'] == str(h == standard_hall(n)).lower(),
            'order': int(s['order']) == len(s['ops']) == len(ops),
            'operations': given == ops,
            'generators': all(g in ops for g in generators) and closure(generators) == ops,
            'Hall': hall_operations(s['Hall']) == ops,
            'centring': s['centring'] == '.'+centring_name(translations),
            'translations': sorted(s['translations']) == sorted(translations),
            'inversion_at_origin': s['inversionAtOrigin'] == str(ZERO in inv).lower(),
            'inversion_centre': add(centre, centre) in inv if inv else centre == ZERO,
            'point_group': int(s['pointGroupNumber']) == pg and pg_table[pg] == (CLASSES[pg-1], SCHOENFLIES[pg-1]),
            'Schoenflies': s['schoenflies'] == sc,
            'symmorphicity': s['symmorphicity'] == '.' + symmorphicity(ops),
        }
        yield {
            'Hall_number': h, 'group': n, 'axes': axes, 'choice': origin,
            'source_Hall': original, 'Volume_A_page': page, 'order': len(ops),
            'missing_ops': len(ops - given), 'extra_ops': len(given - ops),
            'failed_core_checks': ' '.join(k for k, ok in checks.items() if not ok) or 'none',
            'stored_HM': stored_hm, 'reference_HM': hm,
            'change_from_standard': change_status(h, s['change'], ref),
            'letter_transfers': letter_changes(h, s['change'], ref, sites),
            'box_limits': 'match' if box == limits else 'different',
            'additional_ITA_planes': len(extra),
            'plane_limits': 'match' if sorted(planes) == sorted(expected_planes) else 'different',
            'box_volume': 'equal' if volume == 24**3 else 'larger' if volume > 24**3 else 'smaller',
            'region_coverage': verify_region(ops, s['box'], planes),
        }


def main():
    from pypdf import PdfReader
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('pdf', type=Path)
    parser.add_argument('csv', type=Path)
    args = parser.parse_args()
    if not __debug__:
        raise RuntimeError('Run without -O so reference consistency checks are enabled')
    if args.csv.suffix != '.csv' or args.pdf.resolve() == args.csv.resolve():
        parser.error('Choose a separate .csv output path')
    logging.getLogger('pypdf').setLevel(logging.ERROR)
    pdf = PdfReader(args.pdf)
    if '0-7923-6590-9' not in pdf.pages[4].extract_text():
        raise ValueError('Expected the 2005 corrected reprint of Volume A')
    pages = {p: re.sub(r'\s+', '', pdf.pages[p-1].extract_text()).replace('ø', '-').replace('−', '-')
             for p in range(121, 726)}
    rows = list(audit(pages))
    with args.csv.open('w', newline='', encoding='utf-8') as f:
        writer = csv.DictWriter(f, fieldnames=rows[0].keys(), lineterminator='\n')
        writer.writeheader()
        writer.writerows(rows)
    print(len(rows), 'settings,', sum(r['order'] for r in rows), 'operations')
    for field in ('failed_core_checks', 'change_from_standard', 'box_limits', 'plane_limits', 'region_coverage'):
        print(field, dict(Counter(row[field] for row in rows)))
    print('HM differences', sum(r['stored_HM'] != r['reference_HM'] for r in rows))


if __name__ == '__main__':
    main()
