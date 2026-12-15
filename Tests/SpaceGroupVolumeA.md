# SymmetryKit space-group audit

The 530 stored settings contain **7,388 Seitz operations**. Every operation matches the Volume A reference modulo lattice translations. All 530 settings also pass the standard-to-setting transformation, Hermann–Mauguin name, asymmetric-unit bounds, plane and orbit coverage checks.

[Results for every Hall number](SpaceGroupVolumeA.csv) · [Audit script](../Scripts/audit_volume_a.py) · [Wyckoff verification](WyckoffVerification.md)

## Sources and coverage

The reference is T. Hahn (ed.), *International Tables for Crystallography*, Vol. A, *Space-Group Symmetry*, fifth edition, corrected reprint, Springer, 2005, ISBN 0-7923-6590-9. Page numbers in the CSV refer to the printed general-position tables. The CSV identifies the source setting for each change of basis.

| Source | Settings | Individual operations | Missing | Extra |
|---|---:|---:|---:|---:|
| Printed general positions including centring | 306 | 5,576 | 0 | 0 |
| Transformed printed positions | 224 | 1,812 | 0 | 0 |
| Total | 530 | 7,388 | 0 | 0 |

The script reads the numbered general-position triplets and centring vectors from the PDF. It also checks that the book's selected generators reproduce each printed set. For alternate settings it applies signed permutations following Tables 2.2.16.1 and 4.3.2.1, preserving cell and origin choices. No stored transformation matrix or library-generated operation is used to construct the reference.

The comparison uses exact integer translations in twenty-fourths of a cell. It compares sets, so operation order and equivalent representatives differing by lattice translations do not matter. The compiled Swift framework separately returned the same 7,388 operations and the same 530 matrices as the source decoder.

## Core fields

All 530 settings passed the checks below. The CSV lists exceptions to these checks in `failed_core_checks`. Separate columns record symbol, transformation, letter-transfer and box results.

| Field | Test |
|---|---|
| Number, order, qualifier, origin or H/R choice | Compare the Hall index, printed group number, general multiplicity and setting keys. Normalize empty axes to abc. |
| Standard flag | Check the project's convention of unique b, cell 1, abc, origin 2 and hexagonal axes where applicable. This flag is a project choice. |
| Seitz matrices | Check count, unique operations and exact equality to the reference set. |
| Encoded generators | Check membership and closure together with the stored centring translations. Different valid generating sets are allowed. |
| Hall symbol | Decode the literal string with cctbx and compare its operation set to Volume A. This is a semantic test of the symbol, independent of symbol spelling. |
| Centring and lattice translations | Extract every pure translation from the reference and compare both the centring type and the vectors. |
| Inversion | Check inversion at the origin and verify that twice the stored centre is an allowed inversion translation for centrosymmetric groups. |
| Point group and Schoenflies | Compare the class and superscript with the printed headers and check the Swift point-group index and names. Normalize oriented variants to their class. |
| Symmorphicity | Test for a common fixed site of the point group, then of its proper rotations, on the 1/24 grid. Apply Volume A §8.1.6 and the [IUCr definition of Fedorov's subdivision](https://dictionary.iucr.org/Symmorphic_space_groups). |

## Setting transformations

The field comment in [SKSpaceGroupSetting.swift](../SymmetryKit/SKSpaceGroupSetting.swift#L58) describes a map from the standard setting to the stored setting. The test takes the row with `standard == true` as the source. It uses Swift's column layout and the translation in twenty-fourths. It checks equality of the sets of affine maps `T G_source` and `G_target T` modulo integral translations. It also checks the determinant, including the factor of three for H to R.

All 530 transformations now map the full standard operation set onto the target. Each standard setting maps to itself. For the 24 groups with two origins, the generator takes the vector from origin 1 to origin 2 given in the printed origin-choice-2 header. It adds that vector to choice-2 fractional coordinates when converting to choice 1, then applies the signed axis permutation to both coordinates and shift. The monoclinic cell changes use the coordinate transformation Q from Table 5.1.3.1.

The earlier comparison found 103 operation-set mismatches. Of those, 57 assumed an origin-1 source, 40 required a transpose and reverse direction, and six used identity despite a change of setting. The corrected generator follows the published conventions throughout, including cases where more than one map carries the same operation set onto the target.

The `letter_transfers` column follows a generic point from each standard Wyckoff family through the stored transformation. All 3,467 target families preserve their standard letter. The compiled Swift tests repeat both checks, including the three-to-one conversion from hexagonal to primitive rhombohedral axes.

## Asymmetric units

All 530 settings match the printed or transformed bounds and plane inequalities. The box alone defines the region for 416 settings. The remaining 114 settings contain **309 additional half-spaces**. The CSV records each setting's count in `additional_ITA_planes` and the comparison in `plane_limits`.

[SKAsymmetricUnit](../SymmetryKit/SKAsymmetricUnit.swift) intersects the axis bounds with every stored plane. Each integer tuple `(a, b, c, d)` means `a*x + b*y + c*z <= d/24` in fractional coordinates. For example, Hall 517 (Pm-3m) has the extra conditions y ≤ x and z ≤ y. The point (⅛, ¼, ⅜) lies inside the box and outside the asymmetric unit. Its symmetry equivalent (⅜, ¼, ⅛) lies inside both.

Use `spaceGroup.spaceGroupSetting.asymmetricUnit` for the specific axes and origin. The helper taking only an International number uses SymmetryKit's standard setting, including origin 2 for No. 228. The `contains` and `imageInside` methods consider whole-cell translations. To select a representative of a symmetry orbit, test each symmetry image. A point on a shared face can have several valid representatives.

### Generation and verification

- The generator selects the region for the cell, origin and axis system before permuting axes. It converts reference cuts to integer plane coefficients and supplies the setting-specific inequalities for origin choice 1 and rhombohedral axes. The independent audit expands the chained inequalities and min/max expressions in Volume A into individual planes and compares them with the stored half-spaces.
- Axis bounds use 48ths, with an odd value marking an open endpoint. A full [0, 1) interval drops the duplicate endpoint only if it is independent of every plane. When a plane uses that coordinate, both periodic endpoints are tested. For Hall 461 the shifted image (9/8, 9/8, ⅜) satisfies x + z ≤ 3/2 at equality. Raising z to ½ violates the plane.
- The audit computes vertices from intersections of three boundary planes, triangulates the faces and checks the volume against the reciprocal of the group order. It checks every symmetry copy with a potentially overlapping periodic box for a separating axis. All 530 regions have the required volume and disjoint interiors. Their closed periodic copies therefore cover the unit cell. The `region_coverage` column records the result.
- Swift tests check two generic orbits per setting, a representative of all 3,467 Wyckoff families, and boundary cases including the 6d orbit of Hall 521 (No. 224, origin 1). The compiled axis bounds and coefficients were also compared against the generated JSON.

## Sixth edition (2016)

The [edition notes](https://it.iucr.org/Ac/newedition/) and the [preface, Part 2, item (iv)](https://it.iucr.org/Ac/pre5v0001/) identify a change to the sequence of equivalent coordinate triplets in nine rhombohedral-axis families. The reason is to align their sequence with the hexagonal descriptions. The notice describes no reassignment of letters or multiplicities for those families.

| Group | Hall H → R | Rhombohedral positions |
|---|---|---|
| 148 | 436 → 437 | 3d, 3e |
| 155 | 444 → 445 | 3d, 3e |
| 160 | 450 → 451 | 3b |
| 166 | 458 → 459 | 3d, 3e, 6h |
| 167 | 460 → 461 | 6d |

`testRhombohedralFamiliesReorderedInVolumeA` applies the stored H-to-R transformation to all images of two sample points per family. All 468 image evaluations returned the expected symbol. The distinct periodic image counts matched the R multiplicities. This checks the lookup's independence from triplet order. SymmetryKit stores one representative per family and does not promise the book's enumeration order. The full audit above remains tied to the 2005 reprint.

## IUCr Symmetry Database

The [IUCr Symmetry Database](https://symmdb.iucr.org/) returned HTTP 401 with a licence requirement for the general-position, generator and Wyckoff selectors. **No live records were verified.** The following independent spot checks use the database output published in [de la Flor et al. (2023), Figures 2–5](https://journals.iucr.org/j/issues/2023/06/00/dv5006/index.html). They do not establish full agreement with the online database.

- Pba2 (No. 32, Hall 161) matched all four general-position operations.
- Pmma (No. 51, Hall 239) matched all 12 Wyckoff families by representative, multiplicity, letter and site point-group class. The separate point (2, 5/4, ½) returned 4h with a twofold axis along b. Swift reports the unoriented class.
- F432 (No. 209, Hall 505) and the four published coset representatives gave the expected 384 distinct operations of the half-cell Pm-3m normalizer expressed in the original cell, modulo its integer translations.

## Hermann–Mauguin names

All 530 stored names agree with Volume A. The 36 updated settings use the double glide e and retain the former names as input aliases. The table shows the default axes. For names shared by several settings, the lookup accepts an axis qualifier and, where needed, a combined origin and axis qualifier. For example, `Ccce:2ba-c` and the former `Cccb:2` both select Hall 325.

| No. | Former alias | Stored Volume A name | Settings |
|---:|---|---|---:|
| 39 | Abm2 | Aem2 | 6 |
| 41 | Aba2 | Aea2 | 6 |
| 64 | Cmca | Cmce | 6 |
| 67 | Cmma | Cmme | 6 |
| 68 | Ccca | Ccce | 12 |

## Reproducing the comparison

Run from the repository root with Python 3, pypdf 6.18, NumPy and cctbx installed. Use the 910-page PDF with the ISBN above. The parser depends on this edition's page layout and text encoding.

```sh
python3 -B Scripts/audit_volume_a.py "/path/to/Hahn-2005.pdf" /tmp/SpaceGroupVolumeA.csv
diff -u Tests/SpaceGroupVolumeA.csv /tmp/SpaceGroupVolumeA.csv
```

The script generates the per-setting CSV. The compiled Swift cross-check and the published IUCr examples were separate checks. No PDF, extracted reference tables or database credentials are required in the repository.
