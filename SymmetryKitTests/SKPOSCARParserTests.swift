//
//  SKPOSCARParserTests.swift
//  SymmetryKitTests
//
//  Regression tests for the VASP POSCAR parser, the equivalents of raspa3's tests/symmetrykit-tests/poscar_parser.cpp
//  and of the POSCAR tests in tests/raspa3-tests/symmetry_structure_fixes.cpp. (The port keeps Cartesian positions
//  Cartesian, with 'fractional' false on the atom, where raspa3 converts them to fractional positions.)
//

import XCTest
import simd
import MathKit
@testable import SymmetryKit

final class SKPOSCARParserTests: XCTestCase
{
  private func parse(_ content: String) throws -> SKStructure
  {
    let parser: SKVASPPOSCARParser = try SKVASPPOSCARParser(displayName: "test", data: content.data(using: String.Encoding.utf8)!)
    try parser.startParsing()
    guard let structure: SKStructure = parser.scene.first?.first else
    {
      throw SKParserError.containsNoData
    }
    return structure
  }

  // the position of an atom in fractional coordinates
  private func fractionalPosition(_ atom: SKAsymmetricAtom, _ structure: SKStructure) -> SIMD3<Double>
  {
    return atom.fractional ? atom.position : structure.cell!.unitCell.inverse * atom.position
  }

  private func poscarWith(_ scale: String, _ firstAtomLine: String, mode: String = "Direct") -> String
  {
    return "comment\n" + scale + "\n4.0 0.0 0.0\n0.0 4.0 0.0\n0.0 0.0 4.0\nSn Cl\n1 1\n" + mode + "\n" + firstAtomLine + "\n0.5 0.5 0.5 T T T\n"
  }

  let vasp4Counts: String = """
$cell vectors
1.0
  10.0000000000000000    0.0000000000000000    0.0000000000000000
   0.0000000000000000   10.0000000000000000    0.0000000000000000
   0.0000000000000000    0.0000000000000000   10.0000000000000000
 2 1 3
Direct
  0.1000000000000000    0.2000000000000000    0.3000000000000000 # K1
  0.6000000000000000    0.7000000000000000    0.8000000000000000 # K2
  0.5000000000000000    0.5000000000000000    0.5000000000000000 # Si1
  0.2500000000000000    0.2500000000000000    0.2500000000000000 # O1
  0.7500000000000000    0.7500000000000000    0.2500000000000000 # O2
  0.2500000000000000    0.7500000000000000    0.7500000000000000 # O3

"""

  func testParsesVasp4SpeciesCountsAndStripsInlineComments() throws
  {
    let structure: SKStructure = try parse(vasp4Counts)
    XCTAssertEqual(structure.atoms.count, 6)
    XCTAssertEqual(Set(structure.atoms.map{$0.elementIdentifier}).count, 3)
    // unnamed species take their number in the file for an element
    XCTAssertEqual(structure.atoms.map{$0.elementIdentifier}, [1, 1, 2, 3, 3, 3])
    XCTAssertEqual(structure.cell!.unitCell[0][0], 10.0)
    XCTAssertEqual(structure.atoms[5].position.z, 0.75)
  }

  func testParsesVasp5ElementSymbols() throws
  {
    let structure: SKStructure = try parse("""
VASP5 example
1.0
4.0 0.0 0.0
0.0 4.0 0.0
0.0 0.0 4.0
Sn Cl K
1 2 1
Direct
0.0 0.0 0.0
0.25 0.25 0.25
0.5 0.5 0.5
0.75 0.75 0.75

""")
    XCTAssertEqual(structure.atoms.map{$0.elementIdentifier}, [50, 17, 17, 19])
    XCTAssertEqual(structure.atoms[0].displayName, "Sn")
    XCTAssertTrue(structure.atoms[0].fractional)
  }

  func testParsesVasp4WithCommentLineContainingElementLikeText() throws
  {
    let structure: SKStructure = try parse("""
Si O Al structure with every atom its own species
1.0
   8.0000000000000000    0.0000000000000000    0.0000000000000000
   0.0000000000000000    8.0000000000000000    0.0000000000000000
   0.0000000000000000    0.0000000000000000    8.0000000000000000
 1 1 1 1
Direct
  0.1000000000000000    0.1000000000000000    0.1000000000000000
  0.6000000000000000    0.1000000000000000    0.1000000000000000
  0.1000000000000000    0.6000000000000000    0.1000000000000000
  0.1000000000000000    0.1000000000000000    0.6000000000000000

""")
    XCTAssertEqual(structure.atoms.count, 4)
    XCTAssertEqual(Set(structure.atoms.map{$0.elementIdentifier}).count, 4)
  }

  func testAppliesScaleFactor() throws
  {
    let structure: SKStructure = try parse("scaled cell\n2.0\n1.0 0.0 0.0\n0.0 1.0 0.0\n0.0 0.0 1.0\n1\nDirect\n0.0 0.0 0.0\n")
    let unitCell: double3x3 = structure.cell!.unitCell
    XCTAssertEqual(unitCell[0][0], 2.0)
    XCTAssertEqual(unitCell[1][1], 2.0)
    XCTAssertEqual(unitCell[2][2], 2.0)
  }

  func testParsesSelectiveDynamicsAndCartesianMode() throws
  {
    let structure: SKStructure = try parse("selective dynamics example\n1.0\n4.0 0.0 0.0\n0.0 4.0 0.0\n0.0 0.0 4.0\nFe\n1\nSelective dynamics\nCartesian\n0.0 0.0 0.0 T T F\n")
    XCTAssertEqual(structure.atoms.count, 1)
    XCTAssertEqual(structure.atoms[0].elementIdentifier, 26)
    XCTAssertFalse(structure.atoms[0].fractional)
    XCTAssertEqual(structure.atoms[0].position.x, 0.0, accuracy: 1e-12)
    XCTAssertEqual([structure.atoms[0].isFixed.x, structure.atoms[0].isFixed.y, structure.atoms[0].isFixed.z], [false, false, true])
  }

  // VASP reads the first character of the coordinate-mode line alone: "Cart" is Cartesian as "Cartesian" is.
  func testCoordinateModeIsItsFirstCharacter() throws
  {
    // (in fractional coordinates: 2 Angstrom along an axis of 4 is a half, and a direct 2 is 2)
    for (mode, x) in [("Cart", 0.5), ("cartesian", 0.5), ("K", 0.5), ("Direct", 2.0), ("dir", 2.0)]
    {
      let structure: SKStructure = try parse("coordinate mode\n1.0\n4.0 0.0 0.0\n0.0 4.0 0.0\n0.0 0.0 4.0\nFe\n1\n\(mode)\n2.0 0.0 0.0\n")
      XCTAssertEqual(structure.atoms.count, 1, mode)
      XCTAssertEqual(fractionalPosition(structure.atoms[0], structure).x, x, accuracy: 1e-12, mode)
    }
    XCTAssertThrowsError(try parse("coordinate mode\n1.0\n4.0 0.0 0.0\n0.0 4.0 0.0\n0.0 0.0 4.0\nFe\n1\nReciprocal\n2.0 0.0 0.0\n"))
  }

  func testRejectsMismatchedVasp5SpeciesLines()
  {
    XCTAssertThrowsError(try parse("bad vasp5\n1.0\n1.0 0.0 0.0\n0.0 1.0 0.0\n0.0 0.0 1.0\nSn Cl\n1\nDirect\n0.0 0.0 0.0\n"))
  }

  func testRejectsNegativeSpeciesCounts()
  {
    XCTAssertThrowsError(try parse("cell\n1.0\n4.0 0.0 0.0\n0.0 5.0 0.0\n0.0 0.0 6.0\nSi O\n2 -1\nDirect\n0.1 0.2 0.3\n"))
  }

  func testRejectsATruncatedFile()
  {
    XCTAssertThrowsError(try parse("cell\n1.0\n4.0 0.0 0.0\n0.0 5.0 0.0\n0.0 0.0 6.0\nSi O\n2 1\nDirect\n0.1 0.2 0.3\n"))
    XCTAssertThrowsError(try parse("cell\n1.0\n4.0 0.0 0.0\n0.0 5.0 0.0\n"))
  }

  // VASP species labels with the POTCAR variant ('Fe_pv', 'O_s', and with the hash VASP 5.4 appends): the element is
  // the part before it.
  func testParsesSpeciesLabelsWithPotcarVariants() throws
  {
    let structure: SKStructure = try parse("FeO with POTCAR labels\n1.0\n4.3 0.0 0.0\n0.0 4.3 0.0\n0.0 0.0 4.3\nFe_pv O_s/5ae3c0\n1 1\nDirect\n0.0 0.0 0.0\n0.5 0.5 0.5\n")
    XCTAssertEqual(structure.atoms.map{$0.elementIdentifier}, [26, 8])
    XCTAssertEqual(structure.atoms.map{$0.uniqueForceFieldName}, ["Fe", "O"])
  }

  // A number is the whole token, with the 'D' exponent Fortran writes, and finite.
  func testNumbersAreReadWhole() throws
  {
    let structure: SKStructure = try parse(poscarWith("0.10000000D+01", "0.50000000D-01 +2.5d-1 1.0E-1"))
    XCTAssertEqual(structure.atoms.count, 2)
    XCTAssertEqual(structure.atoms[0].position.x, 0.05)
    XCTAssertEqual(structure.atoms[0].position.y, 0.25)
    XCTAssertEqual(structure.atoms[0].position.z, 0.1)
    XCTAssertEqual(structure.cell!.unitCell[0][0], 4.0)

    XCTAssertEqual(try SKVASPPOSCARParser.parseNumber("-.5", context: ""), -0.5)
    XCTAssertEqual(try SKVASPPOSCARParser.parseNumber("3.", context: ""), 3.0)
    XCTAssertEqual(try SKVASPPOSCARParser.parseNumber("0.0e-999", context: ""), 0.0)

    for (scale, line) in [("nan", "0 0 0"), ("inf", "0 0 0"), ("1.0", "nan 0 0"), ("1.0", "0 inf 0"), ("1.0", "0.5x 0 0"),
                          ("1.0", "0 0 1e999"), ("1.0abc", "0 0 0"), ("1.0", "+-1 0 0"), ("1.0", "0x10 0 0"), ("1.0", "1e-999 0 0")]
    {
      XCTAssertThrowsError(try parse(poscarWith(scale, line)), "\(scale) / \(line)")
    }
  }

  // The selective-dynamics flags are kept: 'F' holds the atom along that lattice vector.
  func testSelectiveDynamicsFlagsFixTheAtom() throws
  {
    let structure: SKStructure = try parse(poscarWith("1.0", "0.0 0.0 0.0 F T .FALSE.", mode: "Selective dynamics\nDirect"))
    XCTAssertEqual(structure.atoms.count, 2)
    XCTAssertEqual([structure.atoms[0].isFixed.x, structure.atoms[0].isFixed.y, structure.atoms[0].isFixed.z], [true, false, true])
    XCTAssertEqual([structure.atoms[1].isFixed.x, structure.atoms[1].isFixed.y, structure.atoms[1].isFixed.z], [false, false, false])

    XCTAssertThrowsError(try parse(poscarWith("1.0", "0.0 0.0 0.0 F T 7", mode: "Selective dynamics\nDirect")))
    XCTAssertThrowsError(try parse(poscarWith("1.0", "0.0 0.0 0.0", mode: "Selective dynamics\nDirect")))
  }

  // Lines that end in a carriage return, with or without a line feed, are the lines of the file.
  func testCarriageReturnLineEnds() throws
  {
    for lineEnd in ["\r", "\r\n"]
    {
      let converted: String = poscarWith("1.0", "0.25 0.5 0.75").replacingOccurrences(of: "\n", with: lineEnd)
      let structure: SKStructure = try parse(converted)
      XCTAssertEqual(structure.atoms.count, 2)
      XCTAssertEqual(structure.atoms[0].position.y, 0.5)
      XCTAssertEqual(structure.atoms[0].elementIdentifier, 50)
    }
  }

  // More unnamed species than there are elements: the ones past the table have no element.
  func testUnnamedSpeciesPastTheTableOfElements() throws
  {
    var content: String = "comment\n1.0\n40.0 0.0 0.0\n0.0 40.0 0.0\n0.0 0.0 40.0\n"
    let numberOfSpecies: Int = 125
    for _ in 0..<numberOfSpecies { content += "1 " }
    content += "\nDirect\n"
    for i in 0..<numberOfSpecies { content += "\(Double(i) / 200.0) 0.0 0.0\n" }

    let structure: SKStructure = try parse(content)
    XCTAssertEqual(structure.atoms.count, numberOfSpecies)
    XCTAssertEqual(structure.atoms[0].elementIdentifier, 1)
    XCTAssertEqual(structure.atoms[117].elementIdentifier, 118)
    XCTAssertEqual(structure.atoms[118].elementIdentifier, 0)
    XCTAssertEqual(structure.atoms[124].elementIdentifier, 0)
  }

  func testBlankCommentNegativeVolumeAndScaledCartesianCoordinates() throws
  {
    // blank comment line, a negative scaling factor (a cell volume of 1000 A^3 from a 2x2x2 cube), Cartesian
    // coordinates scaled like the lattice
    let structure: SKStructure = try parse("\n-1000.0\n2.0 0.0 0.0\n0.0 2.0 0.0\n0.0 0.0 2.0\nSi\n1\nCartesian\n0.5 1.0 1.5\n")
    let cell: double3x3 = structure.cell!.unitCell
    XCTAssertEqual(cell[0][0], 10.0, accuracy: 1e-9)
    XCTAssertEqual(cell.determinant, 1000.0, accuracy: 1e-6)

    XCTAssertEqual(structure.atoms.count, 1)
    // the Cartesian position (0.5, 1, 1.5) scaled by 5 is (2.5, 5, 7.5): fractional (0.25, 0.5, 0.75)
    XCTAssertEqual(structure.atoms[0].position.x, 2.5, accuracy: 1e-9)
    let fractional: SIMD3<Double> = fractionalPosition(structure.atoms[0], structure)
    XCTAssertEqual(fractional.x, 0.25, accuracy: 1e-12)
    XCTAssertEqual(fractional.y, 0.5, accuracy: 1e-12)
    XCTAssertEqual(fractional.z, 0.75, accuracy: 1e-12)
  }

  func testSkipsCommentLinesStripsBangCommentsAndRejectsCellsWithoutVolume() throws
  {
    // comment-only lines between the sections, '!' comments, and the title line itself starting with '#'
    let content: String =
      "# title\n" +
      "1.0  ! the scaling factor\n" +
      "# the lattice\n" +
      "4.0 0.0 0.0\n" +
      "0.0 5.0 0.0 # b\n" +
      "0.0 0.0 6.0 ! c\n" +
      "! two species\n" +
      "Si O\n" +
      "1 1\n" +
      "Direct\n" +
      "# the atoms\n" +
      "0.1 0.2 0.3 ! Si\n" +
      "   # indented comment\n" +
      "0.4 0.5 0.6 # O\n"
    let structure: SKStructure = try parse(content)
    XCTAssertEqual(structure.cell!.unitCell[1][1], 5.0, accuracy: 1e-12)
    XCTAssertEqual(structure.atoms.map{$0.elementIdentifier}, [14, 8])
    XCTAssertEqual(structure.atoms[1].position.z, 0.6, accuracy: 1e-12)

    // a zero scaling factor and linearly dependent lattice vectors gave infinite or NaN coordinates
    XCTAssertThrowsError(try parse("cell\n0.0\n4.0 0.0 0.0\n0.0 5.0 0.0\n0.0 0.0 6.0\nSi\n1\nDirect\n0.1 0.2 0.3\n"))
    XCTAssertThrowsError(try parse("cell\n1.0\n4.0 0.0 0.0\n8.0 0.0 0.0\n0.0 0.0 6.0\nSi\n1\nCartesian\n1.0 2.0 3.0\n"))
    XCTAssertThrowsError(try parse("cell\n-100.0\n4.0 0.0 0.0\n8.0 0.0 0.0\n0.0 0.0 6.0\nSi\n1\nDirect\n0.1 0.2 0.3\n"))
  }

  // The CHGCAR parser reads its structure as a POSCAR, and the grid after it.
  func testChargeDensityFileReadsItsStructureAsAPoscar() throws
  {
    let content: String = "charge\n-64.0\n2.0 0.0 0.0\n0.0 2.0 0.0\n0.0 0.0 2.0\nFe_pv\n1\nDirect\n0.5D+00 0.5 0.5\n\n 2 1 2\n 64.0 128.0 192.0 256.0\n"
    let parser: SKVASPCHGCARParser = try SKVASPCHGCARParser(displayName: "test", data: content.data(using: String.Encoding.utf8)!)
    try parser.startParsing()
    let structure: SKStructure = try XCTUnwrap(parser.scene.first?.first)
    XCTAssertEqual(structure.cell!.unitCell[0][0], 4.0, accuracy: 1e-12)
    XCTAssertEqual(structure.atoms.map{$0.elementIdentifier}, [26])
    XCTAssertEqual(structure.atoms[0].position.x, 0.5)
    XCTAssertEqual(structure.dimensions, SIMD3<Int32>(2, 1, 2))
    // the density is the value over the volume of the cell
    XCTAssertEqual(structure.range.0, 1.0, accuracy: 1e-6)
    XCTAssertEqual(structure.range.1, 4.0, accuracy: 1e-6)
  }
}
