import simd
import MathKit
import SymmetryKit
import iRASPAKit

// Placement and geometry are in unshifted, local Cartesian Å. Only the pick and
// preview use display coordinates; the edit converts to native coordinates once.
struct BuilderSite
{
  let structure: Structure
  let position: SIMD3<Double>
  let node: SKAtomTreeNode?
  let copy: SKAtomCopy?
  var direction: SIMD3<Double>?

  static func cartesian(_ position: SIMD3<Double>, in structure: Structure) -> SIMD3<Double>
  {
    structure.isFractional ? structure.cell.convertToCartesian(position) : position
  }

  static func displacement(_ delta: SIMD3<Double>, in structure: Structure) -> SIMD3<Double>
  {
    structure.periodicDomain == nil ? delta : structure.cell.applyUnitCellBoundaryCondition(delta)
  }

  private var neighbours: [(atom: SKAsymmetricAtom, delta: SIMD3<Double>)]
  {
    guard let copy else { return [] }
    return structure.bondSetController.bonds.compactMap { bond in
      guard bond.atom1 === copy || bond.atom2 === copy else { return nil }
      let other = bond.atom1 === copy ? bond.atom2 : bond.atom1
      let delta = Self.cartesian(other.position - copy.position, in: structure)
      let offset = Self.displacement(delta, in: structure)
      guard simd_length_squared(offset) > 1e-8 else { return nil }
      return (other.asymmetricParentAtom, offset)
    }
  }

  // Place opposite the existing bonds. For a linear or planar neighbourhood
  // where that vector vanishes, choose a direction perpendicular to the bonds.
  private func openDirection(_ vectors: [SIMD3<Double>]) -> SIMD3<Double>
  {
    let x = SIMD3<Double>(1,0,0)
    guard let first = vectors.first else { return x }
    let sum = vectors.reduce(SIMD3<Double>.zero) { $0 + simd_normalize($1) }
    if simd_length_squared(sum) > 1e-4 { return -simd_normalize(sum) }
    let axis = simd_normalize(first)
    for v in vectors.dropFirst() + [x, SIMD3<Double>(0,1,0)]
    {
      let normal = simd_cross(axis, v)
      if simd_length_squared(normal) > 1e-6 { return simd_normalize(normal) }
    }
    return x
  }

  enum LinkerExchange { case disabled, single, all }

  func placement(_ block: BuilderBlock, port: Int, twist: Double, length: Double?,
                 exchange: LinkerExchange = .disabled) -> BuilderPlacement?
  {
    guard !block.atoms.isEmpty else { return nil }
    guard let node else
    {
      let center = block.atoms.reduce(SIMD3<Double>.zero) { $0 + $1.position } / Double(block.atoms.count)
      let q = simd_quatd(angle: twist, axis: SIMD3<Double>(0,0,1))
      let atoms = block.atoms.map { BuilderAtom(element: $0.element, position: position + q.act($0.position - center)) }
      return BuilderPlacement(site: self, block: block, groups: [atoms], action: "Place \(block.name)")
    }

    if exchange != .disabled, let group = node.parentNode, group.parentNode != nil, group.groupKind == .custom, BuilderTopology.supports(block),
       let original = BuilderBlock.library.first(where: { $0.name == group.displayName && BuilderTopology.supports($0) })
    {
      // Restrict exchange to intact, known linker groups. Never delete an
      // arbitrary imported group merely because its name resembles a linker.
      let targets = exchange == .all ? structure.atomTreeController.rootNodes.filter { $0.displayName == group.displayName && $0.groupKind == .custom } : [group]
      let groups = targets.compactMap { replacement(for: $0, original: original, block: block, flip: port % 2 == 1) }
      guard groups.count == targets.count, !groups.isEmpty else { return nil }
      return BuilderPlacement(site: self, block: block, groups: groups, action: "Replace \(original.name) → \(block.name)",
                              removed: targets, exchange: true)
    }

    guard block.ports.indices.contains(port) else { return nil }
    let adjacent = neighbours
    var host = position
    var hostAtom = node.representedObject
    var removed: [SKAtomTreeNode] = []
    let outward: SIMD3<Double>
    if hostAtom.elementIdentifier == 1 && adjacent.count == 1
    {
      host += adjacent[0].delta
      hostAtom = adjacent[0].atom
      outward = -simd_normalize(adjacent[0].delta)
      if let parent = node.parentNode, parent.parentNode != nil, parent.groupKind == .custom, parent.childNodes.count == 1
      {
        removed = [parent]
      }
      else { removed = [node] }
    }
    else
    {
      outward = direction ?? openDirection(adjacent.map(\.delta))
    }
    let anchor = block.atoms[block.ports[port].atom]
    let element = hostAtom.elementIdentifier
    let distance = length ?? (BuilderBlock.radius(element) + BuilderBlock.radius(anchor.element))
    let start = host + outward * distance
    let atoms = block.placed(at: start, port: port, toward: -outward, twist: twist)
    let action = removed.isEmpty ? "Attach \(block.name) to \(BuilderBlock.symbol(element))" : "Replace H with \(block.name)"
    let limits = [1:1, 6:4, 7:4, 8:2, 9:1, 17:1, 35:1, 53:1]
    let saturated = removed.isEmpty && adjacent.count >= (limits[element] ?? Int.max)
    let cutoff = hostAtom.bondDistanceCriteria + BuilderBlock.radius(anchor.element) + 0.4
    return BuilderPlacement(site: self, block: block, groups: [atoms], action: action, removed: removed,
                            connection: (host, start), saturated: saturated, bondCutoff: cutoff)
  }

  // Use the two carboxylate ends to align the incoming linker. Keeping their
  // plane fixed preserves the metal coordination even after a rigid rotation.
  private func replacement(for group: SKAtomTreeNode, original: BuilderBlock, block: BuilderBlock, flip: Bool) -> [BuilderAtom]?
  {
    let leaves = group.flattenedLeafNodes()
    guard leaves.map({ $0.representedObject.elementIdentifier }) == original.atoms.map(\.element) else { return nil }
    let old = leaves.map { BuilderAtom(element: $0.representedObject.elementIdentifier,
                                       position: Self.cartesian($0.representedObject.position, in: structure)) }
    guard let from = BuilderTopology.linkerFrame(block.atoms), let to = BuilderTopology.linkerFrame(old),
          abs(from.span - to.span) < 0.2 else { return nil }
    let sign = flip ? -1.0 : 1.0
    let turn = double3x3(diagonal: SIMD3<Double>(sign,1,sign))
    let rotation = to.axes * turn * from.axes.transpose
    return block.atoms.map { BuilderAtom(element: $0.element, position: to.center + rotation * ($0.position - from.center)) }
  }
}

/// Recover open ports from named fragments, including after a rigid transform
/// or a document round trip. A modified fragment falls back to atom picking.
extension BuilderSite
{
  /// Follow bonds across the unit cell before saving a finite fragment. A
  /// closed walk with a lattice offset denotes a network, not a rigid block.
  static func fragment(_ nodes: [SKAtomTreeNode], in structure: Structure) -> (atoms: [BuilderAtom], ports: [BuilderPort])?
  {
    guard !nodes.isEmpty, (structure.spaceGroupHallNumber ?? 1) == 1 else { return nil }
    let indices = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($0.element.representedObject,$0.offset) })
    var neighbours = [[(Int,SIMD3<Double>)]](repeating: [], count: nodes.count)
    var ports: [BuilderPort] = []
    for bond in structure.bondSetController.arrangedObjects
    {
      for (a,b) in [(bond.atom1,bond.atom2),(bond.atom2,bond.atom1)]
      {
        guard let index = indices[a] else { continue }
        let delta = displacement(cartesian(b.position - a.position, in: structure), in: structure)
        if let other = indices[b] { neighbours[index].append((other,delta)) }
        else if simd_length_squared(delta) > 1e-6
        {
          ports.append(BuilderPort(atom: index, direction: simd_normalize(delta)))
        }
      }
    }
    var positions = nodes.map { cartesian($0.representedObject.position, in: structure) }
    var visited = IndexSet()
    for start in nodes.indices where !visited.contains(start)
    {
      var stack = [start]
      visited.insert(start)
      while let i = stack.popLast()
      {
        for (j,delta) in neighbours[i]
        {
          let next = positions[i] + delta
          if visited.contains(j)
          {
            guard simd_distance(positions[j], next) < 1e-4 else { return nil }
            continue
          }
          positions[j] = next
          visited.insert(j)
          stack.append(j)
        }
      }
    }
    if ports.isEmpty && nodes.count == 1 { ports = [BuilderPort(atom: 0, direction: SIMD3<Double>(-1,0,0))] }
    let atoms = nodes.indices.map { BuilderAtom(element: nodes[$0].representedObject.elementIdentifier, position: positions[$0]) }
    return (atoms,ports)
  }

  static func openPorts(in structure: Structure, library: [BuilderBlock]) -> [BuilderSite]
  {
    guard (structure.spaceGroupHallNumber ?? 1) == 1 else { return [] }
    let lookup = Dictionary(library.map { ($0.name,$0) }, uniquingKeysWith: { a,_ in a })
    let candidates = structure.atomTreeController.rootNodes.filter { $0.groupKind == .custom && lookup[$0.displayName]?.ports.isEmpty == false }
    guard !candidates.isEmpty else { return [] }
    var bonded: [SKAsymmetricAtom:[SKAsymmetricAtom]] = [:]
    for bond in structure.bondSetController.arrangedObjects
    {
      bonded[bond.atom1, default: []].append(bond.atom2)
      bonded[bond.atom2, default: []].append(bond.atom1)
    }
    var result: [BuilderSite] = []
    for group in candidates
    {
      let children = group.childNodes
      guard let block = lookup[group.displayName], block.atoms.count > 1,
            children.map({ $0.representedObject.elementIdentifier }) == block.atoms.map(\.element),
            let first = children.first?.representedObject else { continue }
      let original = block.atoms.map { $0.position - block.atoms[0].position }
      let live = children.map { displacement(cartesian($0.representedObject.position - first.position, in: structure), in: structure) }
      guard let i = original.indices.first(where: { simd_length(original[$0]) > 0.1 }), simd_length(live[i]) > 0.1 else { continue }
      let axis = simd_normalize(live[i])
      var q = simd_quatd(from: simd_normalize(original[i]), to: axis)
      if let j = original.indices.first(where: { simd_length(simd_cross(original[i],original[$0])) > 0.1 })
      {
        let a = simd_cross(axis,q.act(original[j])), b = simd_cross(axis,live[j])
        let angle = atan2(simd_dot(axis,simd_cross(a,b)),simd_dot(a,b))
        q = simd_quatd(angle: angle, axis: axis) * q
      }
      guard original.indices.allSatisfy({ simd_distance(q.act(original[$0]),live[$0]) < 0.15 }) else { continue }
      for port in block.ports
      {
        let node = children[port.atom], atom = node.representedObject
        guard atom.isVisible, node.areAllAncestorsVisible, let copy = atom.copies.first(where: { $0.type == .copy }) else { continue }
        let direction = q.act(port.direction)
        let taken = bonded[atom,default: []].contains { other in
          let delta = displacement(cartesian(other.position - atom.position, in: structure), in: structure)
          return simd_dot(delta,direction) > 0.8 * simd_length(delta)
        }
        if !taken
        {
          result.append(BuilderSite(structure: structure, position: cartesian(copy.position, in: structure),
                                    node: node, copy: copy, direction: direction))
        }
      }
    }
    return result
  }
}

struct BuilderPlacement
{
  let site: BuilderSite
  let block: BuilderBlock
  let groups: [[BuilderAtom]]
  let action: String
  var removed: [SKAtomTreeNode] = []
  var exchange = false
  var connection: (SIMD3<Double>, SIMD3<Double>)?
  var saturated = false
  var bondCutoff: Double?

  // A proximity warning, not a force-field calculation. Ignore atoms that
  // will disappear on Apply, including their symmetry copies.
  func hasCloseContact() -> Bool
  {
    let structure = site.structure
    let excluded = Set(removed.flatMap { $0.flattenedLeafNodes() })
    let atoms = groups.flatMap { $0 }
    for node in structure.atomTreeController.flattenedLeafNodes() where !excluded.contains(node)
    {
      let other = node.representedObject
      let radius = BuilderBlock.radius(other.elementIdentifier)
      for copy in other.copies where copy.type == .copy
      {
        let point = BuilderSite.cartesian(copy.position, in: structure)
        for atom in atoms
        {
          let limit = 0.73 * (radius + BuilderBlock.radius(atom.element))
          let delta = BuilderSite.displacement(point - atom.position, in: structure)
          if simd_length_squared(delta) < limit * limit { return true }
        }
      }
    }
    return false
  }
}
