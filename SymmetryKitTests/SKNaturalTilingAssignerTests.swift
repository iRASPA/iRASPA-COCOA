//
//  SKNaturalTilingAssignerTests.swift
//  SymmetryKitTests
//

import XCTest
import AppKit
import simd
@testable import SymmetryKit

final class SKNaturalTilingAssignerTests: XCTestCase
{
  private func loadZeolite(fileName: String) throws -> (atoms: [SKAsymmetricAtom], cell: SKCell, bonds: [SKBondNode])
  {
    let bundle: Bundle = Bundle(for: type(of: self))
    let url: URL
    if let bundled: URL = bundle.url(forResource: "SpglibTestData/zeolites/\(fileName)", withExtension: nil)
    {
      url = bundled
    }
    else
    {
      let fallbackPath: String = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("SpglibTestData/zeolites/\(fileName)").path
      url = URL(fileURLWithPath: fallbackPath)
    }

    let data: Data = try Data(contentsOf: url)
    let parser: SKCIFParser = try SKCIFParser(displayName: fileName, data: data, onlyAsymmetricUnit: true, asMolecule: false, asProtein: false)
    try parser.startParsing()
    guard let structure: SKStructure = parser.scene.first?.first,
          let cell: SKCell = structure.cell else
    {
      throw XCTSkip("Could not parse structure from \(fileName)")
    }

    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    let spaceGroup: SKSpacegroup = SKSpacegroup(HallNumber: structure.spaceGroupHallNumber ?? 1)
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atoms
    for atom in asymmetricAtoms
    {
      if atom.elementIdentifier >= 0 && atom.elementIdentifier < elements.count
      {
        atom.bondDistanceCriteria = elements[atom.elementIdentifier].covalentRadius
      }
      var unique: [SIMD3<Double>] = []
      for image in spaceGroup.listOfSymmetricPositions(atom.position)
      {
        let wrapped: SIMD3<Double> = SIMD3<Double>(image.x - floor(image.x), image.y - floor(image.y), image.z - floor(image.z))
        if !unique.contains(where: {existing in
          let delta: SIMD3<Double> = wrapped - existing
          let minimum: SIMD3<Double> = SIMD3<Double>(delta.x - delta.x.rounded(), delta.y - delta.y.rounded(), delta.z - delta.z.rounded())
          return simd_length(minimum) < 1e-3
        })
        {
          unique.append(wrapped)
        }
      }
      atom.copies = unique.map{wrapped in
        let copy: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: atom, position: wrapped)
        copy.type = .copy
        return copy
      }
    }

    let allCopies: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}
    let bonds: [SKBondNode] = SKBondSearch.bonds(cell: cell, atoms: allCopies)
    return (asymmetricAtoms, cell, bonds)
  }

  private func expandToP1(_ atoms: [SKAsymmetricAtom]) -> [SKAsymmetricAtom]
  {
    var result: [SKAsymmetricAtom] = []
    for atom in atoms
    {
      for copy in atom.copies where copy.type == .copy
      {
        let p1Atom: SKAsymmetricAtom = SKAsymmetricAtom(
          displayName: atom.displayName,
          elementId: atom.elementIdentifier,
          uniqueForceFieldName: atom.uniqueForceFieldName,
          position: copy.position,
          charge: atom.charge,
          color: atom.color,
          drawRadius: atom.drawRadius,
          bondDistanceCriteria: atom.bondDistanceCriteria,
          occupancy: atom.occupancy
        )
        let p1Copy: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: p1Atom, position: copy.position)
        p1Copy.type = .copy
        p1Atom.copies = [p1Copy]
        result.append(p1Atom)
      }
    }
    return result
  }

  /// Verifies exact Blatov/IZA space-filling natural tilings on classic, cage, channel, and extra-large-pore zeolites.
  func testNaturalTilingsMatchIZA() throws
  {
    let cases: [(file: String, expectedCounts: [String: Int], expectedSignature: String)] = [
      ("DDR.cif", ["[4^3.5^6.6]": 6, "[5^12]": 9, "[4^3.5^12.6.8^3]": 6], "2[4^3.5^6.6] + 3[5^12] + 2[4^3.5^12.6.8^3]"),
      ("SOD.cif", ["[4^6.6^8]": 2], "[4^6.6^8]"),
      ("LTA-primitive.cif", ["[4^6]": 6, "[4^6.6^8]": 2, "[4^12.6^8.8^6]": 2], "3[4^6] + [4^6.6^8] + [4^12.6^8.8^6]"),
      ("FAU-primitive.cif", ["[4^6.6^2]": 4, "[4^6.6^8]": 2, "[4^18.6^4.12^4]": 2], "2[4^6.6^2] + [4^6.6^8] + [4^18.6^4.12^4]"),
      ("CHA-primitive.cif", ["[4^6.6^2]": 1, "[4^12.6^2.8^6]": 1], "[4^6.6^2] + [4^12.6^2.8^6]"),
      ("RHO-primitive.cif", ["[4^8.8^2]": 3, "[4^12.6^8.8^6]": 1], "3[4^8.8^2] + [4^12.6^8.8^6]"),
      ("MEI.cif", ["[3.4^3.5^3]": 4, "[4^12.5^6.7^6.12^2]": 2], "2[3.4^3.5^3] + [4^12.5^6.7^6.12^2]"),
      ("CFI-primitive.cif", ["[5^2.6^2]": 4, "[4^2.5^6.6^2]": 2, "[6^4.14^2]": 2], "2[5^2.6^2] + [6^4.14^2] + [4^2.5^6.6^2]"),
      ("VFI.cif", ["[6^3]": 18, "[4^2.6^2]": 12, "[6^5]": 4, "[6^9.18^2]": 2], "9[6^3] + 6[4^2.6^2] + 2[6^5] + [6^9.18^2]"),
    ]

    for testCase in cases
    {
      let loaded = try loadZeolite(fileName: testCase.file)
      guard let tiling: SKNaturalTilingAssigner.NaturalTiling = SKNaturalTilingAssigner.compute(from: loaded.atoms, cell: loaded.cell, bonds: loaded.bonds) else
      {
        XCTFail("Expected natural tiling for \(testCase.file)")
        continue
      }

      XCTAssertTrue(tiling.isSpaceFilling, "Expected space-filling natural tiling for \(testCase.file)")
      XCTAssertEqual(tiling.totalVertices - tiling.totalEdges + tiling.totalFaces - tiling.tiles.count, 0, "3-torus Euler balance failed for \(testCase.file)")
      XCTAssertEqual(tiling.dualEdges.count, tiling.totalFaces, "Every active face must yield one dual edge in \(testCase.file)")

      let actualCounts: [String: Int] = Dictionary(uniqueKeysWithValues: tiling.tileTypes.map{($0.faceSymbol, $0.countPerUnitCell)})
      XCTAssertEqual(actualCounts, testCase.expectedCounts, "Tile counts mismatch for \(testCase.file)")
      XCTAssertEqual(tiling.signature, testCase.expectedSignature, "Reduced signature mismatch for \(testCase.file)")

      // Verify positive volumes and unit-cell-centered centroids
      for tile in tiling.tiles
      {
        XCTAssertGreaterThan(tile.volume, 0.0, "Expected positive polyhedral volume in \(testCase.file)")
        XCTAssertGreaterThanOrEqual(tile.centerFractional.x, -1e-9)
        XCTAssertLessThan(tile.centerFractional.x, 1.0 + 1e-9)
        XCTAssertGreaterThanOrEqual(tile.centerFractional.y, -1e-9)
        XCTAssertLessThan(tile.centerFractional.y, 1.0 + 1e-9)
        XCTAssertGreaterThanOrEqual(tile.centerFractional.z, -1e-9)
        XCTAssertLessThan(tile.centerFractional.z, 1.0 + 1e-9)
      }
    }
  }

  /// Verifies that natural tiling is invariant between space-group and P1 representations (including volume sum = cell volume).
  func testSpaceGroupVsP1InvarianceAndVolumeConservation() throws
  {
    for file in ["DDR.cif", "CHA-primitive.cif", "MEI.cif", "LTA-primitive.cif"]
    {
      let loaded = try loadZeolite(fileName: file)
      guard let symTiling: SKNaturalTilingAssigner.NaturalTiling = SKNaturalTilingAssigner.compute(from: loaded.atoms, cell: loaded.cell, bonds: loaded.bonds) else
      {
        XCTFail("Expected symmetric natural tiling for \(file)")
        continue
      }

      let p1Atoms: [SKAsymmetricAtom] = expandToP1(loaded.atoms)
      let p1Bonds: [SKBondNode] = SKBondSearch.bonds(cell: loaded.cell, atoms: p1Atoms.flatMap{$0.copies})
      guard let p1Tiling: SKNaturalTilingAssigner.NaturalTiling = SKNaturalTilingAssigner.compute(from: p1Atoms, cell: loaded.cell, bonds: p1Bonds) else
      {
        XCTFail("Expected P1 natural tiling for \(file)")
        continue
      }

      XCTAssertEqual(symTiling.signature, p1Tiling.signature, "Sym vs P1 signature mismatch for \(file)")
      XCTAssertEqual(symTiling.tiles.count, p1Tiling.tiles.count, "Sym vs P1 tile count mismatch for \(file)")
      XCTAssertEqual(symTiling.dualEdges.count, p1Tiling.dualEdges.count, "Sym vs P1 dual edge count mismatch for \(file)")
      XCTAssertEqual(symTiling.transitivity, p1Tiling.transitivity, "Sym vs P1 transitivity mismatch for \(file)")

      // Space-filling tiles must sum to the unit cell volume!
      let totalTileVolume: Double = symTiling.tiles.reduce(0.0) {$0 + $1.volume}
      let cellVolume: Double = loaded.cell.volume
      XCTAssertEqual(totalTileVolume, cellVolume, accuracy: cellVolume * 0.02, "Sum of natural tile volumes should match unit cell volume for \(file)")
    }
  }

  /// Verifies that `extractNet` + `compute(extractedNet:)` maps each individual P1 cage to its exact T-atoms + bridging oxygens.
  func testMappedTilingAtomCountsInP1() throws
  {
    let loaded = try loadZeolite(fileName: "DDR.cif")
    let p1Atoms: [SKAsymmetricAtom] = expandToP1(loaded.atoms)
    let p1Bonds: [SKBondNode] = SKBondSearch.bonds(cell: loaded.cell, atoms: p1Atoms.flatMap{$0.copies})
    guard let extracted: SKNaturalTilingAssigner.ExtractedNet = SKNaturalTilingAssigner.extractNet(from: p1Atoms, cell: loaded.cell, bonds: p1Bonds),
          let mapped: SKNaturalTilingAssigner.MappedTiling = SKNaturalTilingAssigner.compute(extractedNet: extracted) else
    {
      XCTFail("Expected mapped natural tiling for P1 DDR")
      return
    }

    let expectedPerCageAtoms: [String: Int] = [
      "[4^3.5^6.6]": 16 + 24,        // ddr: 16 T + 24 O = 40
      "[5^12]": 20 + 30,             // mtn: 20 T + 30 O = 50
      "[4^3.5^12.6.8^3]": 34 + 51    // t-ddr: 34 T + 51 O = 85
    ]
    for tileType in mapped.tiling.tileTypes
    {
      guard let expectedAtoms: Int = expectedPerCageAtoms[tileType.faceSymbol] else
      {
        XCTFail("Unexpected DDR tile type \(tileType.faceSymbol)")
        continue
      }
      for tileIndex in tileType.tileIndices
      {
        XCTAssertEqual(mapped.tileAsymmetricAtomIndices[tileIndex].count, expectedAtoms, "Per-cage T+O atom count mismatch for \(tileType.faceSymbol)")
      }
    }
  }
}
