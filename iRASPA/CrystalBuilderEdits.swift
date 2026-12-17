import Cocoa
import simd
import MathKit
import SymmetryKit
import iRASPAKit

// Whole-cell changes replace the controllers as a unit. Undo restores the original
// objects so earlier fragment edits can still refer to the same nodes and bonds.
typealias CrystalState = (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)

extension RenderTabViewController
{
  func applyCrystalState(_ state: CrystalState, to structure: Structure, name: String) -> Bool
  {
    guard canOpenBuilder, Self.builderCanEdit(structure), structure.periodicDomain != nil,
          let project = proxyProject?.representedObject.loadedProjectStructureNode,
          let document = windowController?.currentDocument else { return false }
    swapCrystalState(state, in: structure, name: name, project: project, document: document)
    return true
  }

  private func swapCrystalState(_ state: CrystalState, in structure: Structure, name: String,
                                project: ProjectStructureNode, document: iRASPADocument)
  {
    guard let domain = structure.periodicDomain else { return }
    let previous: CrystalState = (structure.cell, domain.spaceGroup, structure.atomTreeController, structure.bondSetController)
    project.undoManager.registerUndo(withTarget: self) { [weak project, weak document] renderer in
      guard let project, let document else { return }
      renderer.swapCrystalState(previous, in: structure, name: name, project: project, document: document)
    }
    if !project.undoManager.isUndoing { project.undoManager.setActionName(name) }
    structure.cell = state.cell
    structure.periodicDomain?.spaceGroup = state.spaceGroup
    structure.atomTreeController = state.atoms
    structure.bondSetController = state.bonds
    project.measurementTreeNodes = []
    finishBuilderEdit(structure, project: project, document: document)
  }
}

enum CrystalGeometry
{
  // SKBondSearch allocates a dense grid of 3 Å bins. Reject degenerate cells
  // and bound the grid before asking it to rebuild the bonds.
  static func canRebuildBonds(in cell: SKCell) -> Bool
  {
    let widths = cell.perpendicularWidths
    let bins = floor(widths / 3)
    return cell.volume.isFinite && cell.volume > 0 && widths.min() >= 0.1 &&
      (bins.min() < 3 || bins.x * bins.y * bins.z <= 16_000_000)
  }

  // Each fractional rotation must preserve the cell metric.
  static func compatible(_ cell: SKCell, with group: SKSpacegroup) -> Bool
  {
    let metric = cell.unitCell.transpose * cell.unitCell
    for operation in group.symmetryOperationsFractional()
    {
      let rotated = operation.rotation.transpose * metric * operation.rotation
      for i in 0..<3
      {
        for j in 0..<3 where abs(rotated[i][j] - metric[i][j]) > 1e-5 * sqrt(metric[i][i] * metric[j][j])
        {
          return false
        }
      }
    }
    return true
  }

  static func resizedCell(_ values: [Double], in structure: Structure) -> SKCell?
  {
    guard let group = structure.periodicDomain?.spaceGroup, values.count == 6,
          values.prefix(3).allSatisfy({ (0.1...10000).contains($0) }),
          values.suffix(3).allSatisfy({ $0 > 0 && $0 < 180 }) else { return nil }
    let angles = values.suffix(3).map { $0 * .pi / 180 }
    let old = structure.cell
    let canonical = SKCell(a: old.a, b: old.b, c: old.c, alpha: old.alpha, beta: old.beta, gamma: old.gamma)
    let target = SKCell(a: values[0], b: values[1], c: values[2], alpha: angles[0], beta: angles[1], gamma: angles[2])
    var cell = old
    cell.unitCell = old.unitCell * canonical.inverseUnitCell * target.unitCell
    guard canRebuildBonds(in: cell), compatible(cell, with: group) else { return nil }
    return cell
  }

  static func lattice(_ values: [Double], in structure: Structure) -> CrystalState?
  {
    guard let group = structure.periodicDomain?.spaceGroup, let cell = resizedCell(values, in: structure) else { return nil }
    let old = structure.cell
    let copy = Structure(clone: structure)
    guard copy.atomTreeController.flattenedLeafNodes().count == structure.atomTreeController.flattenedLeafNodes().count else { return nil }
    copy.cell = cell
    if !structure.isFractional
    {
      for node in copy.atomTreeController.flattenedLeafNodes()
      {
        let atom = node.representedObject
        atom.position = cell.unitCell * (old.inverseUnitCell * atom.position)
      }
    }
    copy.expandSymmetry()
    copy.bondSetController.selectedObjects = []
    copy.reComputeBonds()
    copy.atomTreeController.tag()
    copy.bondSetController.tag()
    return (cell, group, copy.atomTreeController, copy.bondSetController)
  }

  static func supercell(_ entries: [Int], in structure: Structure) -> CrystalState?
  {
    guard entries.count == 9, entries.allSatisfy({ (-100...100).contains($0) }), structure.periodicDomain != nil else { return nil }
    let rows = [0, 3, 6].map { SIMD3<Double>(Double(entries[$0]), Double(entries[$0+1]), Double(entries[$0+2])) }
    let matrix = double3x3(rows: rows)
    let count = Int(matrix.determinant.rounded())
    let newCell = SKCell(unitCell: structure.cell.unitCell * matrix)
    guard count > 0, canRebuildBonds(in: newCell) else { return nil }
    let images = structure.atomTreeController.flattenedLeafNodes().flatMap { $0.representedObject.copies }.filter { $0.type == .copy }
    guard count <= 100000 / max(images.count, 1) else { return nil }
    let copy = Structure(copy: structure)
    copy.cell.minimumReplica = .zero
    copy.cell.maximumReplica = .zero
    if entries[0] > 0, entries[4] > 0, entries[8] > 0, [1,2,3,5,6,7].allSatisfy({ entries[$0] == 0 })
    {
      copy.atomTreeController = structure.atomTreeController
      copy.cell.maximumReplica = SIMD3<Int32>(Int32(entries[0]-1), Int32(entries[4]-1), Int32(entries[8]-1))
      return copy.superCell
    }

    // Generate the det(M) translations of Z³ / M Z³ in the new basis.
    // Integer residues of adj(M) avoid rounding at periodic boundaries.
    let inverse = matrix.inverse
    let steps = (0..<3).map { SIMD3<Int>(round(inverse[$0] * Double(count))) }
    var offsets: [SIMD3<Int>] = [.zero]
    var seen: Set<SIMD3<Int>> = [.zero]
    var index = 0
    while index < offsets.count
    {
      for step in steps
      {
        let next = ((offsets[index] &+ step) % count &+ count) % count
        if seen.insert(next).inserted { offsets.append(next) }
      }
      index += 1
    }
    guard offsets.count == count else { return nil }
    copy.cell = newCell
    copy.periodicDomain?.spaceGroup = SKSpacegroup(HallNumber: 1)
    for offset in offsets
    {
      for image in images
      {
        let atom = SKAsymmetricAtom(atom: image.asymmetricParentAtom)
        let base = structure.isFractional ? image.position : structure.cell.inverseUnitCell * image.position
        let position = fract(inverse * base + SIMD3<Double>(offset) / Double(count))
        atom.position = structure.isFractional ? position : copy.cell.unitCell * position
        copy.atomTreeController.appendNode(SKAtomTreeNode(representedObject: atom), atArrangedObjectIndexPath: [])
      }
    }
    copy.expandSymmetry()
    copy.atomTreeController.tag()
    copy.reComputeBonds()
    copy.bondSetController.tag()
    return (copy.cell, SKSpacegroup(HallNumber: 1), copy.atomTreeController, copy.bondSetController)
  }
}
