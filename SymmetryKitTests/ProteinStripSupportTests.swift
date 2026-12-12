import XCTest
import SymmetryKit
import MathKit
import iRASPAKit

final class ProteinStripSupportTests: XCTestCase
{
  private func makeAtom(name: String, elementId: Int, position: SIMD3<Double> = .zero, residueName: String = "ALA", resSeq: Int = 1, chain: Character = "A") -> SKAsymmetricAtom
  {
    let atom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: name, elementId: elementId, uniqueForceFieldName: name, position: position, charge: 0.0, color: .white, drawRadius: 1.0, bondDistanceCriteria: 1.0, occupancy: 1.0)
    atom.residueName = residueName
    atom.residueSequenceNumber = resSeq
    atom.chainIdentifier = chain
    return atom
  }

  private func makeResidueNode(name: String, atoms: [SKAsymmetricAtom]) -> SKAtomTreeNode
  {
    let groupAtom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: name, elementId: 0, uniqueForceFieldName: "", position: .zero, charge: 0.0, color: .white, drawRadius: 1.0, bondDistanceCriteria: 1.0, occupancy: 1.0)
    let group: SKAtomTreeNode = SKAtomTreeNode(name: name, representedObject: groupAtom, isGroup: true, groupKind: .residue)
    for a in atoms
    {
      SKAtomTreeNode(representedObject: a).append(inParent: group)
    }
    return group
  }

  func testBackboneVsSidechainFiltering()
  {
    // Standard residue: hide N, C, O, H, HA; keep CA and sidechain CB, CG
    XCTAssertTrue(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "N", elementId: 7), residueName: "LEU"))
    XCTAssertTrue(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "C", elementId: 6), residueName: "LEU"))
    XCTAssertTrue(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "O", elementId: 8), residueName: "LEU"))
    XCTAssertTrue(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "HA", elementId: 1), residueName: "LEU"))
    XCTAssertFalse(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "CA", elementId: 6), residueName: "LEU"))
    XCTAssertFalse(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "CB", elementId: 6), residueName: "LEU"))

    // Proline keeps N so pyrrolidine ring stays closed
    XCTAssertFalse(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "N", elementId: 7, residueName: "PRO"), residueName: "PRO"))
    XCTAssertFalse(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "CA", elementId: 6, residueName: "PRO"), residueName: "PRO"))
    XCTAssertTrue(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "O", elementId: 8, residueName: "PRO"), residueName: "PRO"))

    // Glycine keeps CA and hides N, C, O
    XCTAssertFalse(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "CA", elementId: 6, residueName: "GLY"), residueName: "GLY"))
    XCTAssertTrue(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "N", elementId: 7, residueName: "GLY"), residueName: "GLY"))

    // Nucleotide hides phosphate backbone P/OP1/O5' and keeps base atoms N9/C8
    XCTAssertTrue(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "P", elementId: 15, residueName: "DA"), residueName: "DA"))
    XCTAssertTrue(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "OP1", elementId: 8, residueName: "DA"), residueName: "DA"))
    XCTAssertFalse(ProteinStripSupport.isBackboneOnlyAtom(makeAtom(name: "N9", elementId: 7, residueName: "DA"), residueName: "DA"))
  }

  func testIonWaterAndLigandClassification()
  {
    let znLeaf: [SKAtomTreeNode] = [SKAtomTreeNode(representedObject: makeAtom(name: "ZN", elementId: 30, residueName: "ZN"))]
    XCTAssertTrue(ProteinStripSupport.isIonResidue("ZN", leafNodes: znLeaf))

    let hohLeaf: [SKAtomTreeNode] = [SKAtomTreeNode(representedObject: makeAtom(name: "O", elementId: 8, residueName: "HOH"))]
    XCTAssertFalse(ProteinStripSupport.isIonResidue("HOH", leafNodes: hohLeaf))
    XCTAssertFalse(ProteinStripSupport.isIonResidue("WAT", leafNodes: hohLeaf))

    let hemLeaves: [SKAtomTreeNode] = [
      SKAtomTreeNode(representedObject: makeAtom(name: "FE", elementId: 26, residueName: "HEM")),
      SKAtomTreeNode(representedObject: makeAtom(name: "NA", elementId: 7, residueName: "HEM")),
      SKAtomTreeNode(representedObject: makeAtom(name: "C1A", elementId: 6, residueName: "HEM"))]
    XCTAssertFalse(ProteinStripSupport.isIonResidue("HEM", leafNodes: hemLeaves))

    // Single heavy atom unknown residue is classified as ion
    let unknownMetal: [SKAtomTreeNode] = [SKAtomTreeNode(representedObject: makeAtom(name: "RU", elementId: 44, residueName: "RUX"))]
    XCTAssertTrue(ProteinStripSupport.isIonResidue("RUX", leafNodes: unknownMetal))
  }

  func testDisulfideBridgeDetection()
  {
    let cys14: SKAtomTreeNode = makeResidueNode(name: "CYS 14", atoms: [
      makeAtom(name: "CA", elementId: 6, position: SIMD3<Double>(0, 0, 0), residueName: "CYS", resSeq: 14, chain: "A"),
      makeAtom(name: "SG", elementId: 16, position: SIMD3<Double>(1.0, 0.0, 0.0), residueName: "CYS", resSeq: 14, chain: "A")])
    let cys38: SKAtomTreeNode = makeResidueNode(name: "CYS 38", atoms: [
      makeAtom(name: "CA", elementId: 6, position: SIMD3<Double>(4, 0, 0), residueName: "CYS", resSeq: 38, chain: "A"),
      makeAtom(name: "SG", elementId: 16, position: SIMD3<Double>(3.04, 0.0, 0.0), residueName: "CYS", resSeq: 38, chain: "A")])
    let freeCys: SKAtomTreeNode = makeResidueNode(name: "CYS 90", atoms: [
      makeAtom(name: "SG", elementId: 16, position: SIMD3<Double>(12.0, 0.0, 0.0), residueName: "CYS", resSeq: 90, chain: "A")])
    let interChainCys: SKAtomTreeNode = makeResidueNode(name: "CYS 5", atoms: [
      makeAtom(name: "SG", elementId: 16, position: SIMD3<Double>(12.0, 2.05, 0.0), residueName: "CYS", resSeq: 5, chain: "B")])

    let result = ProteinStripSupport.detectDisulfideBridges(in: [
      (node: cys14, residueName: "CYS", displayName: "CYS 14", chainLabel: "A"),
      (node: cys38, residueName: "CYS", displayName: "CYS 38", chainLabel: "A"),
      (node: freeCys, residueName: "CYS", displayName: "CYS 90", chainLabel: "A"),
      (node: interChainCys, residueName: "CYS", displayName: "CYS 5", chainLabel: "B")], structure: nil)

    XCTAssertEqual(result.pairs.count, 2)
    XCTAssertEqual(result.partnersByIndex[0], "CYS 38")
    XCTAssertEqual(result.partnersByIndex[1], "CYS 14")
    XCTAssertEqual(result.partnersByIndex[2], "B: CYS 5")
    XCTAssertEqual(result.partnersByIndex[3], "A: CYS 90")
  }

  func testBindingPocketRadiusQuery()
  {
    let ligand: SKAtomTreeNode = makeResidueNode(name: "HEM 153", atoms: [
      makeAtom(name: "FE", elementId: 26, position: SIMD3<Double>(10.0, 10.0, 10.0), residueName: "HEM", resSeq: 153)])
    let nearHis: SKAtomTreeNode = makeResidueNode(name: "HIS 64", atoms: [
      makeAtom(name: "NE2", elementId: 7, position: SIMD3<Double>(12.1, 10.0, 10.0), residueName: "HIS", resSeq: 64)])
    let nearPhe: SKAtomTreeNode = makeResidueNode(name: "PHE 43", atoms: [
      makeAtom(name: "CZ", elementId: 6, position: SIMD3<Double>(10.0, 14.2, 10.0), residueName: "PHE", resSeq: 43)])
    let farAla: SKAtomTreeNode = makeResidueNode(name: "ALA 12", atoms: [
      makeAtom(name: "CB", elementId: 6, position: SIMD3<Double>(25.0, 10.0, 10.0), residueName: "ALA", resSeq: 12)])

    let pocket45: [SKAtomTreeNode] = ProteinStripSupport.bindingPocketResidues(around: [ligand], residueNodes: [nearHis, nearPhe, farAla], structure: nil, cutoff: 4.5)
    XCTAssertEqual(pocket45.count, 2)
    XCTAssertTrue(pocket45.contains(where: {$0 === nearHis}))
    XCTAssertTrue(pocket45.contains(where: {$0 === nearPhe}))

    let coord35: [SKAtomTreeNode] = ProteinStripSupport.bindingPocketResidues(around: [ligand], residueNodes: [nearHis, nearPhe, farAla], structure: nil, cutoff: 3.5)
    XCTAssertEqual(coord35.count, 1)
    XCTAssertTrue(coord35[0] === nearHis)
  }

  func testSequenceSearchAndBreakDetection()
  {
    let entries: [ProteinStripSupport.ResidueDescriptor] = [
      .init(chainIndex: 0, chainLabel: "A", residueName: "ARG", letter: "R", displayName: "ARG 10", residueSequenceNumber: 10),
      .init(chainIndex: 0, chainLabel: "A", residueName: "GLY", letter: "G", displayName: "GLY 11", residueSequenceNumber: 11),
      .init(chainIndex: 0, chainLabel: "A", residueName: "ASP", letter: "D", displayName: "ASP 12", residueSequenceNumber: 12),
      .init(chainIndex: 0, chainLabel: "A", residueName: "HIS", letter: "H", displayName: "HIS 64", residueSequenceNumber: 64),
      .init(chainIndex: 1, chainLabel: "B", residueName: "HIS", letter: "H", displayName: "HIS 10", residueSequenceNumber: 10),
      .init(chainIndex: 1, chainLabel: "B", residueName: "ALA", letter: "A", displayName: "ALA 11", residueSequenceNumber: 11)]

    XCTAssertEqual(ProteinStripSupport.searchResidues(query: "10", in: entries), [0, 4])
    XCTAssertEqual(ProteinStripSupport.searchResidues(query: "A:10", in: entries), [0])
    XCTAssertEqual(ProteinStripSupport.searchResidues(query: "B 10", in: entries), [4])
    XCTAssertEqual(ProteinStripSupport.searchResidues(query: "A:10-12", in: entries), [0, 1, 2])
    XCTAssertEqual(ProteinStripSupport.searchResidues(query: "HIS", in: entries), [3, 4])
    XCTAssertEqual(ProteinStripSupport.searchResidues(query: "HIS 64", in: entries), [3])
    XCTAssertEqual(ProteinStripSupport.searchResidues(query: "his64", in: entries), [3])
    XCTAssertEqual(ProteinStripSupport.searchResidues(query: "RGD", in: entries), [0, 1, 2])
    XCTAssertEqual(ProteinStripSupport.searchResidues(query: "RXD", in: entries), [0, 1, 2])
    // Motif must not cross chain boundary (H in chain A followed by H in chain B)
    XCTAssertEqual(ProteinStripSupport.searchResidues(query: "HH", in: entries), [])

    // Sequence breaks
    XCTAssertFalse(ProteinStripSupport.hasSequenceBreak(previousChainIndex: 0, previousResSeq: 10, currentChainIndex: 0, currentResSeq: 11))
    XCTAssertTrue(ProteinStripSupport.hasSequenceBreak(previousChainIndex: 0, previousResSeq: 12, currentChainIndex: 0, currentResSeq: 64))
    XCTAssertFalse(ProteinStripSupport.hasSequenceBreak(previousChainIndex: 0, previousResSeq: 64, currentChainIndex: 1, currentResSeq: 10))
  }
}
