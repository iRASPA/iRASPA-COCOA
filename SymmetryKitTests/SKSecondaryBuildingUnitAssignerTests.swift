//
//  SKSecondaryBuildingUnitAssignerTests.swift
//  SymmetryKitTests
//

import XCTest
import AppKit
import simd
@testable import SymmetryKit

final class SKSecondaryBuildingUnitAssignerTests: XCTestCase
{
  private let tetrahedralAtomicNumbers: Set<Int> = [4, 5, 12, 13, 14, 15, 22, 25, 26, 27, 30, 31, 32, 33]

  /// Loads a CIF from `SpglibTestData/zeolites/` and assigns its SBU via `SKSecondaryBuildingUnitAssigner`.
  private func assignSBU(forZeoliteCIF fileName: String, collapseSymmetryToSingleClass: Bool = false) throws -> SKSecondaryBuildingUnitAssigner.Assignment?
  {
    let bundle: Bundle = Bundle(for: type(of: self))
    guard let url: URL = bundle.url(forResource: "SpglibTestData/zeolites/\(fileName)", withExtension: nil) else
    {
      // Fallback for running from source checkout when bundle path differs
      let fallbackPath: String = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("SpglibTestData/zeolites/\(fileName)").path
      guard FileManager.default.fileExists(atPath: fallbackPath) else
      {
        XCTFail("Missing test CIF \(fileName)")
        return nil
      }
      return try assignSBU(at: URL(fileURLWithPath: fallbackPath), collapseSymmetryToSingleClass: collapseSymmetryToSingleClass)
    }
    return try assignSBU(at: url, collapseSymmetryToSingleClass: collapseSymmetryToSingleClass)
  }

  private func assignSBU(at url: URL, collapseSymmetryToSingleClass: Bool) throws -> SKSecondaryBuildingUnitAssigner.Assignment?
  {
    let data: Data = try Data(contentsOf: url)
    let parser: SKCIFParser = try SKCIFParser(displayName: url.lastPathComponent, data: data, onlyAsymmetricUnit: true, asMolecule: false, asProtein: false)
    try parser.startParsing()
    guard let structure: SKStructure = parser.scene.first?.first,
          let cell: SKCell = structure.cell else {return nil}

    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    let spaceGroup: SKSpacegroup = SKSpacegroup(HallNumber: structure.spaceGroupHallNumber ?? 1)
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atoms
    for atom in asymmetricAtoms
    {
      if atom.elementIdentifier >= 0 && atom.elementIdentifier < elements.count
      {
        atom.bondDistanceCriteria = elements[atom.elementIdentifier].covalentRadius
      }
      atom.copies = spaceGroup.listOfSymmetricPositions(atom.position).map{image in
        let wrapped: SIMD3<Double> = SIMD3<Double>(image.x - floor(image.x), image.y - floor(image.y), image.z - floor(image.z))
        let copy: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: atom, position: wrapped)
        copy.type = .copy
        return copy
      }
    }

    let allCopies: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}
    let bonds: [SKBondNode] = SKBondSearch.bonds(cell: cell, atoms: allCopies)
    let activeCopies: [SKAtomCopy] = allCopies.filter{$0.type == .copy}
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

    var links: [SKSecondaryBuildingUnitAssigner.Link] = []
    for oxygen in activeCopies.indices where activeCopies[oxygen].asymmetricParentAtom.elementIdentifier == 8
    {
      let bridged: [(index: Int, shift: SIMD3<Int32>)] = neighbors[oxygen].filter{vertexOfAtom[$0.index] >= 0}
      guard bridged.count == 2 else {continue}
      let symmetryClass: Int = collapseSymmetryToSingleClass ? 0 : links.count
      links.append(SKSecondaryBuildingUnitAssigner.Link(vertex1: vertexOfAtom[bridged[0].index],
                                                        vertex2: vertexOfAtom[bridged[1].index],
                                                        shift: bridged[1].shift &- bridged[0].shift,
                                                        symmetryClass: symmetryClass))
    }

    return SKSecondaryBuildingUnitAssigner.assign(numberOfVertices: numberOfVertices, links: links)
  }

  /// Verifies SBU assignments against the official IZA database across the bundled zeolite CIFs.
  func testBundledZeoliteSBUsMatchIZA() throws
  {
    let expected: [(file: String, allowedSymbols: Set<String>)] = [
      ("RHO.cif", ["8-8"]),
      ("FAU.cif", ["6-6"]),
      ("FAU-primitive.cif", ["6-6"]),
      ("CHA.cif", ["6-6"]),
      ("CHA-primitive.cif", ["6-6"]),
      ("AFX.cif", ["6-6"]),
      ("EMT.cif", ["6-6"]),
      ("KFI.cif", ["6-6"]),
      ("KFI-primitive.cif", ["6-6"]),
      ("LTA.cif", ["4-4"]),
      ("LTA-primitive.cif", ["4-4"]),
      ("ITQ-29.cif", ["4-4"]),
      ("MFI.cif", ["5-1"]),
      ("MFI-mono.cif", ["5-1"]),
      ("MEL.cif", ["5-1"]),
      ("MEL-primitive.cif", ["5-1"]),
      ("MOR.cif", ["5-1"]),
      ("MOR-primitive.cif", ["5-1"]),
      ("FER.cif", ["5-1"]),
      ("TON.cif", ["5-1"]),
      ("TON-primitive.cif", ["5-1"]),
      ("CON.cif", ["1-5-1"]),
      ("CON-primitive.cif", ["1-5-1"]),
      ("DON.cif", ["5-3"]),
      ("SFF.cif", ["5-3"]),
      ("STF.cif", ["5-3"]),
      ("ISV.cif", ["6-2"]),
      ("ITQ-7.cif", ["6-2"]),
      ("SOD.cif", ["6"]),
      ("ERI.cif", ["6"]),
      ("LEV.cif", ["6"]),
      ("LEV-primitive.cif", ["6"]),
      ("AFI.cif", ["6", "12", "4"]),
      ("ATS.cif", ["6", "12", "4"]),
      ("BOG.cif", ["6", "5-1", "4"]),
      ("LAU.cif", ["6", "1-4-1"]),
      ("LTL.cif", ["6", "4-2"]),
      ("VFI.cif", ["6", "4-2"]),
      ("MAZ.cif", ["4-2", "5-1"]),
    ]

    for entry in expected
    {
      let assignment: SKSecondaryBuildingUnitAssigner.Assignment? = try assignSBU(forZeoliteCIF: entry.file)
      XCTAssertNotNil(assignment, "Expected SBU for \(entry.file)")
      if let assignment: SKSecondaryBuildingUnitAssigner.Assignment = assignment
      {
        XCTAssertTrue(entry.allowedSymbols.contains(assignment.symbol),
                      "\(entry.file): got \(assignment.symbol), expected one of \(entry.allowedSymbols)")
      }
    }
  }

  /// Verifies that the assigned SBU does not depend on whether symmetry classes are collapsed (like a high-symmetry CIF)
  /// or unique per link (like P1).
  func testInvarianceUnderCollapsedSymmetryClasses() throws
  {
    for file in ["RHO.cif", "CHA.cif", "LTA.cif", "MFI.cif", "FER.cif", "CON.cif", "SOD.cif"]
    {
      let p1: SKSecondaryBuildingUnitAssigner.Assignment? = try assignSBU(forZeoliteCIF: file, collapseSymmetryToSingleClass: false)
      let collapsed: SKSecondaryBuildingUnitAssigner.Assignment? = try assignSBU(forZeoliteCIF: file, collapseSymmetryToSingleClass: true)
      XCTAssertNotNil(p1, "Expected SBU for \(file) in P1")
      XCTAssertEqual(p1?.symbol, collapsed?.symbol, "SBU for \(file) should be invariant to given link symmetry classes")
    }
  }

  /// Verifies newly added official IZA SBU topologies on minimal periodic nets (including single-class symmetry).
  func testNewIZASBUTopologies()
  {
    func makePeriodicUnit(size: Int, internalEdges: [(Int, Int)], externalBridges: [(Int, Int, SIMD3<Int32>)]) -> [SKSecondaryBuildingUnitAssigner.Link]
    {
      var links: [SKSecondaryBuildingUnitAssigner.Link] = []
      for (u, v) in internalEdges
      {
        links.append(SKSecondaryBuildingUnitAssigner.Link(vertex1: u, vertex2: v, shift: SIMD3<Int32>(0, 0, 0), symmetryClass: 0))
      }
      for (u, v, shift) in externalBridges
      {
        links.append(SKSecondaryBuildingUnitAssigner.Link(vertex1: u, vertex2: v, shift: shift, symmetryClass: 0))
      }
      return links
    }

    // 4-4=1 (HEU/RRO/STI unit: 9 vertices, 12 internal edges, bridged across periodic boundaries)
    let links44e1: [SKSecondaryBuildingUnitAssigner.Link] = makePeriodicUnit(
      size: 9,
      internalEdges: [(0, 1), (1, 2), (2, 3), (3, 0), (0, 4), (4, 5), (1, 6), (5, 6), (6, 7), (3, 8), (5, 8), (7, 8)],
      externalBridges: [(2, 7, SIMD3<Int32>(1, 0, 0)), (4, 4, SIMD3<Int32>(0, 1, 0)), (2, 2, SIMD3<Int32>(0, 0, 1)), (7, 7, SIMD3<Int32>(0, 0, 1))]
    )
    XCTAssertEqual(SKSecondaryBuildingUnitAssigner.assign(numberOfVertices: 9, links: links44e1)?.symbol, "4-4=1")

    // 4-4- (AFR/OWE/SFO/ZON unit: 8 vertices, 11 internal edges — cube missing one rung)
    let links44m: [SKSecondaryBuildingUnitAssigner.Link] = makePeriodicUnit(
      size: 8,
      internalEdges: [(0, 1), (1, 2), (2, 3), (3, 0), (0, 4), (1, 5), (4, 5), (5, 6), (3, 7), (4, 7), (6, 7)],
      externalBridges: [(2, 6, SIMD3<Int32>(1, 0, 0)), (0, 7, SIMD3<Int32>(0, 1, 0)), (1, 5, SIMD3<Int32>(0, 0, 1))]
    )
    XCTAssertEqual(SKSecondaryBuildingUnitAssigner.assign(numberOfVertices: 8, links: links44m)?.symbol, "4-4-")

    // 6*1 (AFS/BPH unit: 7 vertices, 9 internal edges — cube missing one corner)
    let links6s1: [SKSecondaryBuildingUnitAssigner.Link] = makePeriodicUnit(
      size: 7,
      internalEdges: [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 0), (0, 6), (2, 6), (4, 6)],
      externalBridges: [(1, 3, SIMD3<Int32>(1, 0, 0)), (3, 5, SIMD3<Int32>(0, 1, 0)), (5, 1, SIMD3<Int32>(0, 0, 1)), (6, 6, SIMD3<Int32>(0, 0, 1))]
    )
    XCTAssertEqual(SKSecondaryBuildingUnitAssigner.assign(numberOfVertices: 7, links: links6s1)?.symbol, "6*1")

    // 4=1 (EDI/NAT/THO unit: 5 vertices, 6 internal edges — single symmetry class like EDI in P-42_1m)
    let links4e1: [SKSecondaryBuildingUnitAssigner.Link] = makePeriodicUnit(
      size: 5,
      internalEdges: [(0, 1), (1, 2), (2, 3), (3, 0), (0, 4), (2, 4)],
      externalBridges: [(1, 3, SIMD3<Int32>(1, 0, 0)), (4, 1, SIMD3<Int32>(0, 0, 1)), (4, 3, SIMD3<Int32>(0, 0, 1))]
    )
    XCTAssertEqual(SKSecondaryBuildingUnitAssigner.assign(numberOfVertices: 5, links: links4e1)?.symbol, "4=1")
  }

  /// Verifies that in a symmetric crystal whose SBU splits an oxygen symmetry class (such as EDI in P-42_1m),
  /// `SKBuildingBlockAssigner.build` keeps shared asymmetric oxygens in the SBU without merging Bridging O or
  /// leaking oxygens into Coordinated/Guest blocks.
  func testSymmetricCrystalSharedOxygenClassBuildingBlocks()
  {
    // Minimal 5-T EDI-like periodic cell with 1 asymmetric Si and 2 asymmetric O:
    // O_shared has both internal and bridging copies; O_bridge is purely bridging.
    let siAsym: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "Si1", elementId: 14, uniqueForceFieldName: "Si", position: SIMD3<Double>(0, 0, 0), charge: 0, color: NSColor.yellow, drawRadius: 1, bondDistanceCriteria: 1.1, occupancy: 1)
    let oSharedAsym: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "O1", elementId: 8, uniqueForceFieldName: "O", position: SIMD3<Double>(0, 0, 0), charge: 0, color: NSColor.red, drawRadius: 1, bondDistanceCriteria: 0.7, occupancy: 1)
    let oBridgeAsym: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "O2", elementId: 8, uniqueForceFieldName: "O", position: SIMD3<Double>(0, 0, 0), charge: 0, color: NSColor.red, drawRadius: 1, bondDistanceCriteria: 0.7, occupancy: 1)

    let siPositions: [SIMD3<Double>] = [
      SIMD3<Double>(0.2, 0.2, 0.2), SIMD3<Double>(0.4, 0.2, 0.2),
      SIMD3<Double>(0.4, 0.4, 0.2), SIMD3<Double>(0.2, 0.4, 0.2),
      SIMD3<Double>(0.3, 0.3, 0.4)
    ]
    let siCopies: [SKAtomCopy] = siPositions.map{pos in
      let c: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: siAsym, position: pos)
      c.type = .copy
      return c
    }
    siAsym.copies = siCopies

    var oSharedCopies: [SKAtomCopy] = []
    var oBridgeCopies: [SKAtomCopy] = []
    var bonds: [SKBondNode] = []

    func addBridge(_ u: Int, _ v: Int, shift: SIMD3<Int32>, shared: Bool)
    {
      let p1: SIMD3<Double> = siPositions[u]
      let p2: SIMD3<Double> = siPositions[v] + SIMD3<Double>(Double(shift.x), Double(shift.y), Double(shift.z))
      let mid: SIMD3<Double> = 0.5 * (p1 + p2)
      let wrapped: SIMD3<Double> = SIMD3<Double>(mid.x - floor(mid.x), mid.y - floor(mid.y), mid.z - floor(mid.z))
      let parent: SKAsymmetricAtom = shared ? oSharedAsym : oBridgeAsym
      let oCopy: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: parent, position: wrapped)
      oCopy.type = .copy
      if shared {oSharedCopies.append(oCopy)} else {oBridgeCopies.append(oCopy)}
      bonds.append(SKBondNode(atom1: siCopies[u], atom2: oCopy, boundaryType: .internal))
      bonds.append(SKBondNode(atom1: siCopies[v], atom2: oCopy, boundaryType: .internal))
    }

    // Internal 4=1 edges (6) using O_shared
    for (u, v) in [(0, 1), (1, 2), (2, 3), (3, 0), (0, 4), (2, 4)]
    {
      addBridge(u, v, shift: SIMD3<Int32>(0, 0, 0), shared: true)
    }
    // Bridging edges: two using O_shared (same symmetry class!), two using O_bridge (purely bridging)
    addBridge(4, 1, shift: SIMD3<Int32>(0, 0, 1), shared: true)
    addBridge(4, 3, shift: SIMD3<Int32>(0, 0, 1), shared: true)
    addBridge(1, 3, shift: SIMD3<Int32>(1, 0, 0), shared: false)
    addBridge(0, 2, shift: SIMD3<Int32>(0, 1, 0), shared: false)

    oSharedAsym.copies = oSharedCopies
    oBridgeAsym.copies = oBridgeCopies

    // Put oBridgeAsym FIRST in asymmetricAtoms to verify it cannot overwrite the SBU group's label
    let rootNodes: [SKAtomTreeNode]? = SKBuildingBlockAssigner.build(from: [oBridgeAsym, siAsym, oSharedAsym], bonds: bonds, materialType: .zeolite, coordinates: .fractional)
    XCTAssertNotNil(rootNodes)
    let names: [String] = rootNodes?.map{$0.displayName} ?? []
    XCTAssertEqual(names, ["SBU 4=1 (4-ring bridged by a T-atom)", "Bridging O"])
    XCTAssertEqual(rootNodes?[0].childNodes.count, 2) // Si1 and O1
    XCTAssertEqual(rootNodes?[1].childNodes.count, 1) // O2
  }
}
