//
//  SKCompositeBuildingUnitAssignerTests.swift
//  SymmetryKitTests
//

import XCTest
import AppKit
import simd
@testable import SymmetryKit

final class SKCompositeBuildingUnitAssignerTests: XCTestCase
{
  private let tetrahedralAtomicNumbers: Set<Int> = [4, 5, 12, 13, 14, 15, 22, 25, 26, 27, 30, 31, 32, 33]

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

  private func extractNet(atoms asymmetricAtoms: [SKAsymmetricAtom], bonds: [SKBondNode]) -> (numberOfVertices: Int, links: [SKCompositeBuildingUnitAssigner.Link])
  {
    let activeCopies: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    var indexOfAtom: [ObjectIdentifier: Int] = [:]
    for (index, atom) in activeCopies.enumerated()
    {
      indexOfAtom[ObjectIdentifier(atom)] = index
    }

    var neighbors: [[(index: Int, shift: SIMD3<Int32>)]] = Array(repeating: [], count: activeCopies.count)
    for bond in bonds
    {
      guard let i1: Int = indexOfAtom[ObjectIdentifier(bond.atom1)],
            let i2: Int = indexOfAtom[ObjectIdentifier(bond.atom2)], i1 != i2 else {continue}
      let separation: SIMD3<Double> = activeCopies[i2].position - activeCopies[i1].position
      let shift: SIMD3<Int32> = SIMD3<Int32>(Int32(-separation.x.rounded()), Int32(-separation.y.rounded()), Int32(-separation.z.rounded()))
      neighbors[i1].append((i2, shift))
      neighbors[i2].append((i1, SIMD3<Int32>(0, 0, 0) &- shift))
    }

    var vertexOfAtom: [Int] = Array(repeating: -1, count: activeCopies.count)
    var numberOfVertices: Int = 0
    for index in activeCopies.indices where tetrahedralAtomicNumbers.contains(activeCopies[index].asymmetricParentAtom.elementIdentifier)
    {
      let heavyNeighbors: [Int] = neighbors[index].map{$0.index}.filter{activeCopies[$0].asymmetricParentAtom.elementIdentifier != 1}
      let numberOfOxygens: Int = heavyNeighbors.filter{activeCopies[$0].asymmetricParentAtom.elementIdentifier == 8}.count
      if heavyNeighbors.count <= 4 && numberOfOxygens >= 3
      {
        vertexOfAtom[index] = numberOfVertices
        numberOfVertices += 1
      }
    }

    var indexOfAsymmetricAtom: [ObjectIdentifier: Int] = [:]
    for (index, atom) in asymmetricAtoms.enumerated()
    {
      indexOfAsymmetricAtom[ObjectIdentifier(atom)] = index
    }

    var links: [SKCompositeBuildingUnitAssigner.Link] = []
    for oxygen in activeCopies.indices where activeCopies[oxygen].asymmetricParentAtom.elementIdentifier == 8
    {
      let bridged: [(index: Int, shift: SIMD3<Int32>)] = neighbors[oxygen].filter{vertexOfAtom[$0.index] >= 0}
      guard bridged.count == 2 else {continue}
      let symClass: Int = indexOfAsymmetricAtom[ObjectIdentifier(activeCopies[oxygen].asymmetricParentAtom)] ?? oxygen
      links.append(SKCompositeBuildingUnitAssigner.Link(
        vertex1: vertexOfAtom[bridged[0].index],
        vertex2: vertexOfAtom[bridged[1].index],
        shift: bridged[1].shift &- bridged[0].shift,
        symmetryClass: symClass
      ))
    }
    return (numberOfVertices, links)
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

  /// Verifies exact official IZA CBU detection on classic and complex bundled zeolites.
  func testCompositeBuildingUnitDetectionOnBundledZeolites() throws
  {
    let expected: [(file: String, required: Set<String>, forbidden: Set<String>)] = [
      ("FAU-primitive.cif", ["d6r", "sod"], ["d4r", "mei", "lta"]),
      ("LTA-primitive.cif", ["d4r", "sod", "lta"], ["d6r", "mei"]),
      ("CHA-primitive.cif", ["d6r", "cha"], ["d4r", "sod"]),
      ("DDR.cif", ["ddr", "mtn"], ["d4r", "d6r"]),
      ("RHO-primitive.cif", ["d8r", "lta"], ["d6r", "sod"]),
      ("MFI.cif", ["mor", "cas", "mfi"], ["d4r", "d6r"]),
      ("AFI.cif", ["afi"], ["d6r", "mei"]),
      ("DON.cif", ["afi"], ["d6r", "mei"]),
      ("MEI.cif", ["mei"], ["d4r", "d6r"]),
      ("ITQ-1.cif", ["d6r"], ["d4r", "mei"]),
      ("SOD.cif", ["sod"], ["d4r", "d6r"]),
      ("AFX.cif", ["d6r", "gme"], ["d4r", "sod"]),
      ("LEV-primitive.cif", ["d6r", "lev"], ["d4r", "sod"]),
      ("KFI-primitive.cif", ["d6r", "lta", "pau"], ["d8r", "sod"]),
    ]

    for testCase in expected
    {
      let loaded = try loadZeolite(fileName: testCase.file)
      let net = extractNet(atoms: loaded.atoms, bonds: loaded.bonds)
      let detected: [SKCompositeBuildingUnitAssigner.DetectedUnit] = SKCompositeBuildingUnitAssigner.detect(numberOfVertices: net.numberOfVertices, links: net.links)
      let symbols: Set<String> = Set(detected.map{$0.symbol})
      for req in testCase.required
      {
        XCTAssertTrue(symbols.contains(req), "Expected CBU '\(req)' in \(testCase.file), detected: \(symbols.sorted())")
      }
      for forb in testCase.forbidden
      {
        XCTAssertFalse(symbols.contains(forb), "Unexpected CBU '\(forb)' in \(testCase.file), detected: \(symbols.sorted())")
      }
    }
  }

  /// Verifies disjointness, vertex coverage, and link ownership invariants of `SKCompositeBuildingUnitAssigner.assign`.
  func testCompositeBuildingUnitDisjointPartitionProperties() throws
  {
    for file in ["MEI.cif", "ITQ-1.cif", "DDR.cif", "CHA-primitive.cif", "LTA-primitive.cif"]
    {
      let loaded = try loadZeolite(fileName: file)
      let net = extractNet(atoms: loaded.atoms, bonds: loaded.bonds)
      guard let assignment: SKCompositeBuildingUnitAssigner.Assignment = SKCompositeBuildingUnitAssigner.assign(numberOfVertices: net.numberOfVertices, links: net.links) else
      {
        XCTFail("Expected CBU assignment for \(file)")
        continue
      }

      XCTAssertFalse(assignment.groups.isEmpty, "Expected at least one CBU group for \(file)")
      var seenVertices: Set<Int> = []
      var unitVertexSets: [[Set<Int>]] = []
      for group in assignment.groups
      {
        var setsForGroup: [Set<Int>] = []
        for unit in group.units
        {
          let vSet: Set<Int> = Set(unit)
          XCTAssertEqual(vSet.count, unit.count, "Duplicate vertex inside CBU unit in \(file)")
          XCTAssertTrue(seenVertices.isDisjoint(with: vSet), "Overlapping CBU units in \(file)")
          seenVertices.formUnion(vSet)
          setsForGroup.append(vSet)
        }
        unitVertexSets.append(setsForGroup)
      }

      let linkingSet: Set<Int> = Set(assignment.linkingVertices)
      XCTAssertTrue(seenVertices.isDisjoint(with: linkingSet), "Linking vertices overlap CBU vertices in \(file)")
      XCTAssertEqual(seenVertices.count + linkingSet.count, net.numberOfVertices, "Partition must cover all T-atoms in \(file)")
      XCTAssertEqual(assignment.unitOfLink.count, net.links.count)

      for (linkIndex, owner) in assignment.unitOfLink.enumerated()
      {
        if let owner: (group: Int, unit: Int) = owner
        {
          let vSet: Set<Int> = unitVertexSets[owner.group][owner.unit]
          let link: SKCompositeBuildingUnitAssigner.Link = net.links[linkIndex]
          XCTAssertTrue(vSet.contains(link.vertex1) && vSet.contains(link.vertex2), "Internal link endpoints must belong to owning CBU unit in \(file)")
        }
      }
    }
  }

  /// Verifies that `SKBuildingBlockAssigner.build` falls back to CBUs on non-single-SBU zeolites (MEI, MWW/ITQ-1)
  /// with clean symmetric/P1 trees, while preserving SBU priority on single-SBU zeolites (FAU, CHA).
  func testCompositeBuildingUnitFallbackInBuildingBlockAssigner() throws
  {
    // Single-SBU zeolites keep SBU priority
    for (file, expectedPrefix) in [("FAU-primitive.cif", "SBU 6-6"), ("CHA-primitive.cif", "SBU 6-6")]
    {
      let loaded = try loadZeolite(fileName: file)
      let nodes: [SKAtomTreeNode]? = SKBuildingBlockAssigner.build(from: loaded.atoms, bonds: loaded.bonds, materialType: .zeolite, coordinates: .fractional)
      let names: [String] = nodes?.map{$0.representedObject.displayName} ?? []
      XCTAssertTrue(names.contains(where: {$0.hasPrefix(expectedPrefix)}), "Expected \(expectedPrefix) for \(file), got \(names)")
    }

    // Combination-only zeolites fall back cleanly to CBUs in both symmetric and P1 forms
    for (file, expectedCBU) in [("MEI.cif", "CBU mei"), ("ITQ-1.cif", "CBU d6r")]
    {
      let loaded = try loadZeolite(fileName: file)
      let expectedCopies: Int = loaded.atoms.flatMap{$0.copies}.filter{$0.type == .copy}.count

      let nodesSym: [SKAtomTreeNode]? = SKBuildingBlockAssigner.build(from: loaded.atoms, bonds: loaded.bonds, materialType: .zeolite, coordinates: .fractional)
      XCTAssertNotNil(nodesSym, "Expected CBU fallback building blocks for \(file)")
      let namesSym: [String] = nodesSym?.map{$0.representedObject.displayName} ?? []
      XCTAssertTrue(namesSym.contains(where: {$0.hasPrefix(expectedCBU)}), "Expected \(expectedCBU) in symmetric \(file), got \(namesSym)")
      XCTAssertFalse(namesSym.contains(where: {$0.contains("Coordinated") && $0.contains("O")}), "Unexpected Coordinated O in \(file): \(namesSym)")
      let symCopies: Int = (nodesSym ?? []).flatMap{$0.flattenedLeafNodes()}.reduce(0) {$0 + $1.representedObject.copies.filter{$0.type == .copy}.count}
      XCTAssertEqual(symCopies, expectedCopies, "Atom copy count mismatch in symmetric \(file)")

      let p1Atoms: [SKAsymmetricAtom] = expandToP1(loaded.atoms)
      let p1Bonds: [SKBondNode] = SKBondSearch.bonds(cell: loaded.cell, atoms: p1Atoms.flatMap{$0.copies})
      let nodesP1: [SKAtomTreeNode]? = SKBuildingBlockAssigner.build(from: p1Atoms, bonds: p1Bonds, materialType: .zeolite, coordinates: .fractional)
      XCTAssertNotNil(nodesP1, "Expected CBU fallback building blocks for P1 \(file)")
      let namesP1: [String] = nodesP1?.map{$0.representedObject.displayName} ?? []
      XCTAssertTrue(namesP1.contains(where: {$0.hasPrefix(expectedCBU)}), "Expected \(expectedCBU) in P1 \(file), got \(namesP1)")
      let p1Copies: Int = (nodesP1 ?? []).flatMap{$0.flattenedLeafNodes()}.reduce(0) {$0 + $1.representedObject.copies.filter{$0.type == .copy}.count}
      XCTAssertEqual(p1Copies, expectedCopies, "Atom copy count mismatch in P1 \(file)")
    }
  }
}
