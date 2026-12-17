import Cocoa
import simd
import iRASPAKit
import SymmetryKit

/// Ordered asymmetric sites. Distances are in Å and angles in degrees.
struct BuilderGeometryEditor
{
  typealias Point = SIMD3<Double>
  typealias Atom = SKAsymmetricAtom
  typealias Invalid = CrystalCutSource.Invalid
  let structure: Structure
  let atoms: [Atom]

  private func position(_ atom: Atom) -> Point { BuilderSite.cartesian(atom.position, in: structure) }
  private func delta(_ a: Atom, _ b: Atom) -> Point
  {
    BuilderSite.displacement(position(a) - position(b), in: structure)
  }

  private func unit(_ v: Point) throws -> Point
  {
    let length = simd_length(v)
    guard length.isFinite, length > 1e-9 else { throw Invalid("Undefined direction. Check coincident or collinear sites.") }
    return v / length
  }

  func values() throws -> [Double]
  {
    switch atoms.count
    {
    case 1:
      let p = position(atoms[0])
      return [p.x, p.y, p.z]
    case 2: return [simd_length(delta(atoms[1], atoms[0]))]
    case 3:
      let a = try unit(delta(atoms[0], atoms[1]))
      let b = try unit(delta(atoms[2], atoms[1]))
      return [atan2(simd_length(simd_cross(a,b)), simd_dot(a,b)) * 180 / .pi]
    case 4:
      let axis = try unit(delta(atoms[2], atoms[1]))
      let a = try unit(simd_cross(axis, delta(atoms[0], atoms[1])))
      let b = try unit(simd_cross(axis, delta(atoms[3], atoms[2])))
      return [atan2(simd_dot(axis, simd_cross(a,b)), simd_dot(a,b)) * 180 / .pi]
    default: throw Invalid("Select one to four atoms in order.")
    }
  }

  func positions(value: Double, component: Int = 0, branch: Bool) throws -> [Atom: Point]
  {
    let current = try values()
    guard value.isFinite, abs(value) < 1e6, current.indices.contains(component),
          (structure.spaceGroupHallNumber ?? 1) == 1 else { throw Invalid("Use finite coordinates in a molecule or P1 cell.") }
    let change = value - current[component]
    if abs(change) < 1e-10 { return [:] }
    let last = atoms.last!
    var shift = Point.zero
    var rotation = simd_quatd(angle: 0, axis: Point(0,0,1))
    switch atoms.count
    {
    case 1: shift[component] = change
    case 2:
      guard value > 0 else { throw Invalid("Distance must be positive.") }
      shift = try unit(delta(last, atoms[0])) * change
    case 3:
      guard (0...180).contains(value) else { throw Invalid("Choose an angle from 0 to 180°.") }
      let a = try unit(delta(atoms[0], atoms[1]))
      let b = try unit(delta(last, atoms[1]))
      var normal = simd_cross(a,b)
      if simd_length(normal) < 1e-9 { normal = simd_cross(a, abs(a.x) < 0.9 ? Point(1,0,0) : Point(0,1,0)) }
      rotation = simd_quatd(angle: change * .pi / 180, axis: try unit(normal))
    default:
      rotation = simd_quatd(angle: change * .pi / 180, axis: try unit(delta(atoms[2], atoms[1])))
    }

    // Unwrap the moving branch bond by bond. A second path to a fixed site closes a ring.
    let pivot = atoms[max(0, atoms.count - 2)]
    var offsets = [last: delta(last, pivot)]
    if branch && atoms.count > 1
    {
      var neighbours: [Atom: [Atom]] = [:]
      for edge in structure.bondSetController.arrangedObjects
      {
        neighbours[edge.atom1, default: []].append(edge.atom2)
        neighbours[edge.atom2, default: []].append(edge.atom1)
      }
      var queue = [last]
      while let site = queue.popLast()
      {
        for next in neighbours[site] ?? []
        {
          if site === last && next === pivot { continue }
          guard !atoms.dropLast().contains(next) else { throw Invalid("Ring or cross-link. Turn off Move branch to edit only the last site.") }
          if offsets[next] == nil
          {
            offsets[next] = offsets[site]! + delta(next, site)
            queue.append(next)
          }
        }
      }
    }
    var result: [Atom: Point] = [:]
    for (site, offset) in offsets
    {
      let moved = position(site) + (rotation.act(offset) - offset) + shift
      guard simd_length(moved).isFinite else { throw Invalid("Invalid geometry.") }
      result[site] = structure.isFractional ? structure.cell.convertToFractional(moved) : moved
    }
    return result
  }
}

extension RenderTabViewController
{
  func editBuilderPositions(_ positions: [SKAsymmetricAtom: SIMD3<Double>], in structure: Structure,
                            project: ProjectStructureNode, document: iRASPADocument)
  {
    guard !positions.isEmpty else { return }
    let old = Dictionary(uniqueKeysWithValues: positions.keys.map { ($0, $0.position) })
    project.undoManager.registerUndo(withTarget: self) { [weak project, weak document] renderer in
      guard let project, let document else { return }
      renderer.editBuilderPositions(old, in: structure, project: project, document: document)
    }
    project.undoManager.setActionName("Edit Geometry")
    for (atom, position) in positions
    {
      atom.position = position
      structure.expandSymmetry(asymmetricAtom: atom)
    }
    if structure.periodicDomain != nil
    {
      for edge in structure.bondSetController.arrangedObjects where positions[edge.atom1] != nil || positions[edge.atom2] != nil
      {
        for copy in edge.copies
        {
          let d = BuilderSite.cartesian(copy.atom1.position - copy.atom2.position, in: structure)
          copy.boundaryType = simd_length(d - BuilderSite.displacement(d, in: structure)) > 1e-6 ? .external : .internal
        }
      }
    }
    structure.rebuildBackbone()
    finishBuilderEdit(structure, project: project, document: document)
    builder?.modelChanged()
  }

  func editBuilderBonds(_ bonds: [Structure.BuilderBond], selection: IndexSet, in structure: Structure,
                        project: ProjectStructureNode, document: iRASPADocument)
  {
    let controller = structure.bondSetController
    let old = controller.arrangedObjects, selected = controller.selectedObjects
    project.undoManager.registerUndo(withTarget: self) { [weak project, weak document] renderer in
      guard let project, let document else { return }
      renderer.editBuilderBonds(old, selection: selected, in: structure, project: project, document: document)
    }
    project.undoManager.setActionName("Edit Bonds")
    controller.arrangedObjects = bonds
    controller.selectedObjects = selection
    controller.tag()
    finishBuilderEdit(structure, project: project, document: document)
    builder?.modelChanged()
  }

  func editBuilderSelections(_ selections: [String: Set<SKAsymmetricAtom>], history: BuilderHistory,
                             in structure: Structure, project: ProjectStructureNode, document: iRASPADocument)
  {
    let old = structure.builderSelections, previous = BuilderHistory(structure)
    project.undoManager.registerUndo(withTarget: self) { [weak project, weak document] renderer in
      guard let project, let document else { return }
      renderer.editBuilderSelections(old, history: previous, in: structure, project: project, document: document)
    }
    project.undoManager.setActionName("Edit Named Selections")
    structure.builderSelections = selections
    history.write(to: structure)
    project.isEdited = true
    document.recordProjectChange(undoManager: project.undoManager)
    builder?.modelChanged()
  }
}
