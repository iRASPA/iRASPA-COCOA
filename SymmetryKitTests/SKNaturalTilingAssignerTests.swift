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
  private func loadCrystal(subdirectory: String, fileName: String) throws -> (atoms: [SKAsymmetricAtom], cell: SKCell, bonds: [SKBondNode])
  {
    let bundle: Bundle = Bundle(for: type(of: self))
    let url: URL
    if let bundled: URL = bundle.url(forResource: "SpglibTestData/\(subdirectory)/\(fileName)", withExtension: nil)
    {
      url = bundled
    }
    else
    {
      let fallbackPath: String = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("SpglibTestData/\(subdirectory)/\(fileName)").path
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

  private func loadZeolite(fileName: String) throws -> (atoms: [SKAsymmetricAtom], cell: SKCell, bonds: [SKBondNode])
  {
    return try loadCrystal(subdirectory: "zeolites", fileName: fileName)
  }

  private func loadZIF(fileName: String) throws -> (atoms: [SKAsymmetricAtom], cell: SKCell, bonds: [SKBondNode])
  {
    return try loadCrystal(subdirectory: "zifs", fileName: fileName)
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

  func testZIFNaturalTilingsOnBundledZIFs() throws
  {
    let cases: [(fileName: String, expectedSignature: String)] = [
      ("ZIF-7.cif", "[4^6.6^8]"),                                  // SOD
      ("ZIF-9.cif", "[4^6.6^8]"),                                  // SOD
      ("ZIF-71.cif", "3[4^8.8^2] + [4^12.6^8.8^6]"),               // RHO
      ("ZIF-93.cif", "3[4^8.8^2] + [4^12.6^8.8^6]"),               // RHO
      ("ZIF-20.cif", "3[4^6] + [4^6.6^8] + [4^12.6^8.8^6]"),       // LTA
      ("ZIF-68.cif", "[4^6.6^2] + [4^3.8^3.12^2] + [4^9.6^2.8^3]"),// GME
      ("ZIF-3.cif", "[4^2.6^2] + [6^2.8^2] + [4^2.8^4]"),          // DFT
      ("ZIF-4.cif", "[4^2.6^8]")                                   // CAG
    ]

    for item in cases
    {
      let crystal = try loadZIF(fileName: item.fileName)
      guard let net: SKNaturalTilingAssigner.ExtractedNet = SKNaturalTilingAssigner.extractZIFNet(from: crystal.atoms, cell: crystal.cell, bonds: crystal.bonds) else
      {
        XCTFail("Failed to extract ZIF net for \(item.fileName)")
        continue
      }
      guard let mapped: SKNaturalTilingAssigner.MappedTiling = SKNaturalTilingAssigner.compute(extractedNet: net) else
      {
        XCTFail("Failed to compute natural tiling for \(item.fileName)")
        continue
      }
      XCTAssertTrue(mapped.tiling.isSpaceFilling, "\(item.fileName) should yield a space-filling tiling")
      XCTAssertEqual(mapped.tiling.signature, item.expectedSignature, "Unexpected tiling signature for \(item.fileName)")

      let totalVolume: Double = mapped.tiling.tiles.reduce(0.0) { $0 + $1.volume }
      XCTAssertEqual(totalVolume, crystal.cell.volume, accuracy: crystal.cell.volume * 1e-4, "Volume conservation failed for \(item.fileName)")

      // Verify organic linker atoms are mapped onto tiles alongside metal nodes.
      for tileIdx in mapped.tiling.tiles.indices
      {
        let elements: Set<Int> = Set(mapped.tileAsymmetricAtomIndices[tileIdx].map { crystal.atoms[$0].elementIdentifier })
        XCTAssertTrue(elements.contains(7) && elements.contains(6), "\(item.fileName) tile \(tileIdx) should include imidazolate C/N atoms")
      }
    }
  }

  func testPerovskiteCoordinationOctahedra()
  {
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet

    func makeAtom(_ z: Int, _ pos: SIMD3<Double>) -> SKAsymmetricAtom
    {
      let a: SKAsymmetricAtom = SKAsymmetricAtom(displayName: elements[z].chemicalSymbol, elementId: z, uniqueForceFieldName: elements[z].chemicalSymbol, position: pos, charge: 0.0, color: NSColor.white, drawRadius: 1.0, bondDistanceCriteria: elements[z].covalentRadius, occupancy: 1.0)
      let copy: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: a, position: pos)
      copy.type = .copy
      a.copies = [copy]
      return a
    }

    // 1. Cubic SrTiO3 (a = 3.905 A): 1 TiO6 octahedron, exact volume = (4/3)*(a/2)^3
    let a: Double = 3.905
    let cellCubic: SKCell = SKCell(a: a, b: a, c: a, alpha: 90.0 * .pi / 180.0, beta: 90.0 * .pi / 180.0, gamma: 90.0 * .pi / 180.0)
    let srTiO3Atoms: [SKAsymmetricAtom] = [
      makeAtom(38, SIMD3<Double>(0.0, 0.0, 0.0)), // Sr
      makeAtom(22, SIMD3<Double>(0.5, 0.5, 0.5)), // Ti
      makeAtom(8,  SIMD3<Double>(0.0, 0.5, 0.5)), // O1
      makeAtom(8,  SIMD3<Double>(0.5, 0.0, 0.5)), // O2
      makeAtom(8,  SIMD3<Double>(0.5, 0.5, 0.0))  // O3
    ]
    let srTiO3Bonds: [SKBondNode] = SKBondSearch.bonds(cell: cellCubic, atoms: srTiO3Atoms.flatMap{$0.copies})
    guard let mappedCubic: SKCoordinationPolyhedraAssigner.MappedPolyhedra = SKCoordinationPolyhedraAssigner.computePerovskiteOctahedra(from: srTiO3Atoms, cell: cellCubic, bonds: srTiO3Bonds) else
    {
      XCTFail("Expected TiO6 octahedron for cubic SrTiO3")
      return
    }
    XCTAssertEqual(mappedCubic.polyhedronTypes.count, 1)
    XCTAssertEqual(mappedCubic.polyhedronTypes[0].label, "TiO6")
    XCTAssertEqual(mappedCubic.polyhedronTypes[0].countPerUnitCell, 1)
    XCTAssertEqual(mappedCubic.polyhedra[0].faces.count, 8)
    let expectedVolume: Double = (4.0 / 3.0) * pow(a * 0.5, 3.0)
    XCTAssertEqual(mappedCubic.polyhedra[0].volume, expectedVolume, accuracy: 1e-4)
    XCTAssertEqual(mappedCubic.polyhedra[0].averageBondLength, a * 0.5, accuracy: 1e-4)

    // 2. Double perovskite Sr2FeMoO6 (2x2x2 rocksalt-ordered B/B' sublattice, slightly tilted O):
    //    4 FeO6 + 4 MoO6 octahedra
    let a2: Double = 7.89
    let cellDouble: SKCell = SKCell(a: a2, b: a2, c: a2, alpha: 90.0 * .pi / 180.0, beta: 90.0 * .pi / 180.0, gamma: 90.0 * .pi / 180.0)
    var doubleAtoms: [SKAsymmetricAtom] = []
    for ix in 0..<2
    {
      for iy in 0..<2
      {
        for iz in 0..<2
        {
          let base: SIMD3<Double> = SIMD3<Double>(Double(ix) * 0.5, Double(iy) * 0.5, Double(iz) * 0.5)
          doubleAtoms.append(makeAtom(38, base))
          let bZ: Int = ((ix + iy + iz) % 2 == 0) ? 26 : 42 // Fe vs Mo
          doubleAtoms.append(makeAtom(bZ, base + SIMD3<Double>(0.25, 0.25, 0.25)))
          // Slight Glazer-style transverse oxygen tilt
          let tilt: Double = ((ix + iy + iz) % 2 == 0) ? 0.015 : -0.015
          doubleAtoms.append(makeAtom(8, base + SIMD3<Double>(0.0, 0.25 + tilt, 0.25)))
          doubleAtoms.append(makeAtom(8, base + SIMD3<Double>(0.25, 0.0, 0.25 + tilt)))
          doubleAtoms.append(makeAtom(8, base + SIMD3<Double>(0.25 + tilt, 0.25, 0.0)))
        }
      }
    }
    let doubleBonds: [SKBondNode] = SKBondSearch.bonds(cell: cellDouble, atoms: doubleAtoms.flatMap{$0.copies})
    guard let mappedDouble: SKCoordinationPolyhedraAssigner.MappedPolyhedra = SKCoordinationPolyhedraAssigner.computePerovskiteOctahedra(from: doubleAtoms, cell: cellDouble, bonds: doubleBonds) else
    {
      XCTFail("Expected FeO6 + MoO6 octahedra for double perovskite Sr2FeMoO6")
      return
    }
    XCTAssertEqual(mappedDouble.polyhedronTypes.map{$0.label}, ["FeO6", "MoO6"])
    XCTAssertEqual(mappedDouble.polyhedronTypes.map{$0.countPerUnitCell}, [4, 4])
    XCTAssertTrue(mappedDouble.polyhedra.allSatisfy{$0.faces.count == 8})

    // 3. Rocksalt MgO (every O bridges 6 Mg): must be rejected as non-perovskite (nil)
    let aMgO: Double = 4.212
    let cellMgO: SKCell = SKCell(a: aMgO, b: aMgO, c: aMgO, alpha: 90.0 * .pi / 180.0, beta: 90.0 * .pi / 180.0, gamma: 90.0 * .pi / 180.0)
    let mgOAtoms: [SKAsymmetricAtom] = [
      makeAtom(12, SIMD3<Double>(0.0, 0.0, 0.0)),
      makeAtom(12, SIMD3<Double>(0.5, 0.5, 0.0)),
      makeAtom(12, SIMD3<Double>(0.5, 0.0, 0.5)),
      makeAtom(12, SIMD3<Double>(0.0, 0.5, 0.5)),
      makeAtom(8,  SIMD3<Double>(0.5, 0.5, 0.5)),
      makeAtom(8,  SIMD3<Double>(0.0, 0.0, 0.5)),
      makeAtom(8,  SIMD3<Double>(0.0, 0.5, 0.0)),
      makeAtom(8,  SIMD3<Double>(0.5, 0.0, 0.0))
    ]
    let mgOBonds: [SKBondNode] = SKBondSearch.bonds(cell: cellMgO, atoms: mgOAtoms.flatMap{$0.copies})
    XCTAssertNil(SKCoordinationPolyhedraAssigner.computePerovskiteOctahedra(from: mgOAtoms, cell: cellMgO, bonds: mgOBonds), "Rocksalt MgO must not be misclassified as perovskite octahedra")

    // 4. Cubic halide perovskite CsPbI3 (a = 6.29 A, Pb–I = 3.145 A > 3.0 A grid cutoff):
    //    must still find 1 PbI6 octahedron via fallback distance search
    let aPbI: Double = 6.29
    let cellPbI: SKCell = SKCell(a: aPbI, b: aPbI, c: aPbI, alpha: 90.0 * .pi / 180.0, beta: 90.0 * .pi / 180.0, gamma: 90.0 * .pi / 180.0)
    let csPbI3Atoms: [SKAsymmetricAtom] = [
      makeAtom(55, SIMD3<Double>(0.0, 0.0, 0.0)), // Cs
      makeAtom(82, SIMD3<Double>(0.5, 0.5, 0.5)), // Pb
      makeAtom(53, SIMD3<Double>(0.0, 0.5, 0.5)), // I1
      makeAtom(53, SIMD3<Double>(0.5, 0.0, 0.5)), // I2
      makeAtom(53, SIMD3<Double>(0.5, 0.5, 0.0))  // I3
    ]
    let csPbI3Bonds: [SKBondNode] = SKBondSearch.bonds(cell: cellPbI, atoms: csPbI3Atoms.flatMap{$0.copies})
    guard let mappedPbI: SKCoordinationPolyhedraAssigner.MappedPolyhedra = SKCoordinationPolyhedraAssigner.computePerovskiteOctahedra(from: csPbI3Atoms, cell: cellPbI, bonds: csPbI3Bonds) else
    {
      XCTFail("Expected PbI6 octahedron for cubic CsPbI3")
      return
    }
    XCTAssertEqual(mappedPbI.polyhedronTypes.map{$0.label}, ["PbI6"])
    XCTAssertEqual(mappedPbI.polyhedra[0].faces.count, 8)
    XCTAssertEqual(mappedPbI.polyhedra[0].averageBondLength, aPbI * 0.5, accuracy: 1e-4)
  }

  func testMOFMetalCoordinationPolyhedra() throws
  {
    // 1. IRMOF-1: Zn4O clusters -> 32 ZnO4 tetrahedra (4 faces each)
    let irmof = try loadCrystal(subdirectory: "mofs", fileName: "IRMOF-1.cif")
    guard let irmofMapped = SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: irmof.atoms, cell: irmof.cell, bonds: irmof.bonds) else
    {
      XCTFail("Expected ZnO4 coordination polyhedra for IRMOF-1")
      return
    }
    XCTAssertEqual(irmofMapped.polyhedronTypes.map{$0.label}, ["ZnO4"])
    XCTAssertEqual(irmofMapped.polyhedronTypes[0].countPerUnitCell, 32)
    XCTAssertEqual(irmofMapped.polyhedronTypes[0].coordinationNumber, 4)
    XCTAssertTrue(irmofMapped.polyhedra.allSatisfy{$0.faces.count == 4 && $0.volume > 3.0 && $0.volume < 4.5})

    // 2. Cu-BTC (HKUST-1): dehydrated Cu2(COO)4 paddlewheels -> 48 square-planar CuO4 plates (2 faces)
    let cubtc = try loadCrystal(subdirectory: "mofs", fileName: "Cu-BTC.cif")
    guard let cubtcMapped = SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: cubtc.atoms, cell: cubtc.cell, bonds: cubtc.bonds) else
    {
      XCTFail("Expected CuO4 paddlewheel coordination polyhedra for Cu-BTC")
      return
    }
    XCTAssertEqual(cubtcMapped.polyhedronTypes.map{$0.label}, ["CuO4"])
    XCTAssertEqual(cubtcMapped.polyhedronTypes[0].countPerUnitCell, 48)
    XCTAssertTrue(cubtcMapped.polyhedra.allSatisfy{$0.faces.count == 2 && $0.faces[0].fractionalVertices.count == 4})

    // 3. MgMOF-74: 18 MgO5 square-pyramidal coordination polyhedra
    let mof74 = try loadCrystal(subdirectory: "mofs", fileName: "MgMOF-74.cif")
    guard let mof74Mapped = SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: mof74.atoms, cell: mof74.cell, bonds: mof74.bonds) else
    {
      XCTFail("Expected MgO5 coordination polyhedra for MgMOF-74")
      return
    }
    XCTAssertEqual(mof74Mapped.polyhedronTypes.map{$0.label}, ["MgO5"])
    XCTAssertEqual(mof74Mapped.polyhedronTypes[0].countPerUnitCell, 18)
    XCTAssertEqual(mof74Mapped.polyhedronTypes[0].coordinationNumber, 5)
    XCTAssertTrue(mof74Mapped.polyhedra.allSatisfy{$0.faces.count >= 5 && $0.volume > 4.5})

    // 4. MIL-53(Cr)ht: 4 CrO6 octahedra (8 faces)
    let mil53 = try loadCrystal(subdirectory: "mofs", fileName: "MIL-53(Cr)ht.cif")
    guard let mil53Mapped = SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: mil53.atoms, cell: mil53.cell, bonds: mil53.bonds) else
    {
      XCTFail("Expected CrO6 octahedra for MIL-53(Cr)ht")
      return
    }
    XCTAssertEqual(mil53Mapped.polyhedronTypes.map{$0.label}, ["CrO6"])
    XCTAssertEqual(mil53Mapped.polyhedronTypes[0].countPerUnitCell, 4)
    XCTAssertTrue(mil53Mapped.polyhedra.allSatisfy{$0.faces.count == 8 && $0.volume > 8.0})

    // 5. MIL-100-primitive: mixed CrFO5 (octahedral) + CrO5 (5-coord) trimers in 1:2 ratio
    let mil100 = try loadCrystal(subdirectory: "mofs", fileName: "MIL-100-primitive.cif")
    guard let mil100Mapped = SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: mil100.atoms, cell: mil100.cell, bonds: mil100.bonds) else
    {
      XCTFail("Expected CrFO5 + CrO5 polyhedra for MIL-100-primitive")
      return
    }
    XCTAssertEqual(mil100Mapped.polyhedronTypes.map{$0.label}, ["CrFO5", "CrO5"])
    XCTAssertEqual(mil100Mapped.polyhedronTypes.map{$0.countPerUnitCell}, [68, 136])

    // 6. MOF-70: heavy-metal Pb(II) -> 4 PbO6 coordination polyhedra
    let mof70 = try loadCrystal(subdirectory: "mofs", fileName: "MOF-70.cif")
    guard let mof70Mapped = SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: mof70.atoms, cell: mof70.cell, bonds: mof70.bonds) else
    {
      XCTFail("Expected PbO6 coordination polyhedra for MOF-70")
      return
    }
    XCTAssertEqual(mof70Mapped.polyhedronTypes.map{$0.label}, ["PbO6"])
    XCTAssertEqual(mof70Mapped.polyhedronTypes[0].countPerUnitCell, 4)

    // 7. Synthetic ZrO8 square antiprism (as in UiO-66): 8 O around Zr -> 10 faces (2 squares + 8 triangles)
    let cellZr: SKCell = SKCell(a: 12.0, b: 12.0, c: 12.0, alpha: 90.0 * .pi / 180.0, beta: 90.0 * .pi / 180.0, gamma: 90.0 * .pi / 180.0)
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    func makeFracAtom(_ z: Int, _ frac: SIMD3<Double>) -> SKAsymmetricAtom
    {
      let a: SKAsymmetricAtom = SKAsymmetricAtom(displayName: elements[z].chemicalSymbol, elementId: z, uniqueForceFieldName: elements[z].chemicalSymbol, position: frac, charge: 0.0, color: .gray, drawRadius: 1.0, bondDistanceCriteria: elements[z].covalentRadius, occupancy: 1.0)
      a.copies = [SKAtomCopy(asymmetricParentAtom: a, position: frac)]
      return a
    }
    let center: SIMD3<Double> = SIMD3<Double>(6.0, 6.0, 6.0)
    let rHoriz: Double = 1.85
    let zOff: Double = 1.20
    var zrAtoms: [SKAsymmetricAtom] = [makeFracAtom(40, cellZr.convertToFractional(center))]
    for i in 0..<4
    {
      let phiTop: Double = Double(i) * .pi * 0.5
      let phiBot: Double = phiTop + .pi * 0.25
      zrAtoms.append(makeFracAtom(8, cellZr.convertToFractional(center + SIMD3<Double>(rHoriz * cos(phiTop), rHoriz * sin(phiTop), zOff))))
      zrAtoms.append(makeFracAtom(8, cellZr.convertToFractional(center + SIMD3<Double>(rHoriz * cos(phiBot), rHoriz * sin(phiBot), -zOff))))
    }
    let zrBonds: [SKBondNode] = SKBondSearch.bonds(cell: cellZr, atoms: zrAtoms.flatMap{$0.copies})
    guard let zrMapped = SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: zrAtoms, cell: cellZr, bonds: zrBonds) else
    {
      XCTFail("Expected ZrO8 square antiprism polyhedron")
      return
    }
    XCTAssertEqual(zrMapped.polyhedronTypes.map{$0.label}, ["ZrO8"])
    XCTAssertEqual(zrMapped.polyhedronTypes[0].coordinationNumber, 8)
    let zrFaces: [SKCoordinationPolyhedraAssigner.Face] = zrMapped.polyhedra[0].faces
    XCTAssertEqual(zrFaces.count, 10, "Square antiprism should merge the 2 square faces + 8 triangular faces")
    XCTAssertEqual(zrFaces.filter{$0.fractionalVertices.count == 4}.count, 2)
    XCTAssertEqual(zrFaces.filter{$0.fractionalVertices.count == 3}.count, 8)
    XCTAssertGreaterThan(zrMapped.polyhedra[0].volume, 18.0)
  }
}
