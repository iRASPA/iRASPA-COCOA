# Wyckoff letter verification against Volume A

All **3,467 coordinate families** in SymmetryKit match the reference letters and multiplicities for 230 space groups across 530 Hall settings.

The reference is T. Hahn (ed.), *International Tables for Crystallography*, Vol. A, *Space-Group Symmetry*, fifth edition, Springer, 2005, ISBN 0-7923-6590-9. Page numbers below are printed page numbers. The setting conventions follow Tables 2.2.16.1 (p. 39) and 4.3.2.1 (pp. 63–66). The fifth edition uses the double-glide symbol e for groups 67 and 68.

| Reference coordinates | Hall settings | Families | Mismatches after correction |
|---|---:|---:|---:|
| Printed for that setting | 306 | 2,195 | 0 |
| Transformed from a printed setting | 224 | 1,272 | 0 |
| **Total** | **530** | **3,467** | **0** |

## Verification method

1. Read the first fractional coordinate triplet, letter and multiplicity for each position in the printed tables. Keep free coordinates symbolic. For No. 47, Hall 227, the general position is `8α` (p. 263). The Swift lookup now returns Greek alpha in place of ASCII `A`.
2. For alternate settings, transform the printed coordinates by the signed axis permutation, preserving cell and origin choice. Check that conjugating all source operations produces the entire target operation set. The 224 transformed settings inherit the source letters. Volume A does not list them separately.
3. For each family, apply every symmetry operation including centring translations. Reduce translations modulo the lattice and canonicalize the affine parameters. Match the resulting orbit to exactly one Swift entry and compare the letter and multiplicity. The comparison covered all 3,467 distinct entries.
4. Evaluate the printed or transformed coordinates with two parameter triples, (0.13729, 0.25831, 0.39471) and (0.21613, 0.35281, 0.46573). The compiled Swift lookup returned the expected letter and multiplicity at each point. All 121,350 symmetry images, including repeats, returned the same position.

This comparison covers Wyckoff assignments in the cited edition. It does not check the typography of directional site-symmetry symbols, the ordering of equivalent coordinates, or later editions.

## Regression checks

Run `python3 -B Scripts/derive_wyckoff_positions.py` with cctbx installed. Before writing Swift, the generator compares its assignments with a SHA-256 digest calculated from the independently read reference families. Each UTF-8 line contains the Hall number, letter, multiplicity and Python tuple of canonical affine rows, separated by spaces and terminated by LF. Records are sorted by Hall number and letter. The digest covers all 3,467 assignments. A change to the canonical representation requires comparing the affected families again before updating the digest.

`SKWyckoffPositionTests.testInternationalTablesAssignments` checks 130 reference points in 47 settings independently of the generated representatives. The orbit test checks the geometry and lookup for every family. The reference book and temporary extraction files are excluded from the repository.

## Corrections found by the full comparison

The original 96 disputed assignments included 90 differences. Checking the complete table revealed another 34 differences in 17 settings, including three already in the disputed set. In total, 124 families in 44 settings needed reassignment, plus the separate change from `A` to `α`.

| Group | Printed Hall settings | Additional settings by basis change | Swapped letters | Vol. A pp. |
|---:|---|---|---|---|
| 12 | 64, 65, 67, 68 | 70, 71 | `c` and `d` | 171, 175 |
| 14 | 82, 83, 85, 86 | 88, 89 | `b` and `d` | 187, 191 |
| 15 | 91, 97 | 100, 103, 106 | `c` and `d` | 195, 199 |

## Original 33 disputed settings

The table below records the assignments **before correction**. Each pair of letter strings refers to the same physical families in the same order. Hall 94 required a four-way reassignment. For example, its original 4a is now 4c. The printed 4c representative (0, ¼, ¼) on p. 195 becomes (¼, ¾, 0) under (c, −b, a).

The basis column gives the new axes in terms of the source axes with the origin held fixed. For example, (c, −b, a) gives fractional coordinates (z, −y, x).

| Hall | Group | Source Hall | Basis | Vol. A p. | Original | Vol. A | Original result |
|---:|---:|---:|---|---:|---|---|---|
| 65 | 12 | 65 | direct | 171 | `ef` | `fe` | Differ |
| 68 | 12 | 68 | direct | 175 | `ef` | `fe` | Differ |
| 71 | 12 | 65 | (b, c, a) | 171 | `ef` | `fe` | Differ |
| 73 | 13 | 73 | direct | 179 | `ef` | `fe` | Differ |
| 76 | 13 | 76 | direct | 183 | `ef` | `fe` | Differ |
| 79 | 13 | 73 | (b, c, a) | 179 | `ef` | `fe` | Differ |
| 92 | 15 | 92 | direct | 195 | `cd` | `dc` | Differ |
| 93 | 15 | 90 | (c, −b, a) | 193 | `cd` | `cd` | Agree |
| 94 | 15 | 91 | (c, −b, a) | 195 | `abcd` | `cdba` | Differ |
| 95 | 15 | 92 | (c, −b, a) | 195 | `cd` | `dc` | Differ |
| 98 | 15 | 98 | direct | 199 | `cd` | `dc` | Differ |
| 99 | 15 | 96 | (b, a, −c) | 197 | `cd` | `cd` | Agree |
| 101 | 15 | 98 | (b, a, −c) | 199 | `cd` | `dc` | Differ |
| 104 | 15 | 92 | (b, c, a) | 195 | `cd` | `dc` | Differ |
| 105 | 15 | 90 | (−b, a, c) | 193 | `cd` | `cd` | Agree |
| 107 | 15 | 92 | (−b, a, c) | 195 | `cd` | `dc` | Differ |
| 317 | 67 | 316 | (b, a, −c) | 311 | `cdefhijkmn` | `efcdjkhinm` | Differ |
| 324 | 68 | 322 | (b, a, −c) | 313 | `cdef` | `dcfe` | Differ |
| 325 | 68 | 323 | (b, a, −c) | 315 | `cdef` | `dcfe` | Differ |
| 328 | 68 | 322 | (−c, b, a) | 313 | `cdef` | `dcfe` | Differ |
| 329 | 68 | 323 | (−c, b, a) | 315 | `ab` | `ba` | Differ |
| 332 | 68 | 322 | (a, −c, b) | 313 | `cdef` | `dcfe` | Differ |
| 333 | 68 | 323 | (a, −c, b) | 315 | `ab` | `ba` | Differ |
| 342 | 73 | 341 | (b, a, −c) | 329 | `abcd` | `badc` | Differ |
| 344 | 74 | 343 | (b, a, −c) | 331 | `abcdfghi` | `dcbagfih` | Differ |
| 346 | 74 | 343 | (−c, b, a) | 331 | `cd` | `dc` | Differ |
| 348 | 74 | 343 | (a, −c, b) | 331 | `cd` | `dc` | Differ |
| 416 | 134 | 416 | direct | 463 | `efkl` | `felk` | Differ |
| 420 | 137 | 420 | direct | 471 | `ab` | `ba` | Differ |
| 422 | 138 | 422 | direct | 475 | `cdgh` | `dchg` | Differ |
| 495 | 201 | 495 | direct | 617 | `bc` | `cb` | Differ |
| 521 | 224 | 521 | direct | 685 | `ij` | `ji` | Differ |
| 522 | 224 | 522 | direct | 687 | `ij` | `ji` | Differ |
