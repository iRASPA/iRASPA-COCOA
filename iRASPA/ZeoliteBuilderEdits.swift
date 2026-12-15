import Cocoa
import simd
import iRASPAKit
import SimulationKit
import SymmetryKit

extension BuilderTopology
{
  // Idealized sodalite cages, joined through double four-rings in LTA and
  // double six-rings in FAU. Fractional sites were fitted to Si–O = 1.61 Å,
  // tetrahedral O–Si–O angles and Si–Si = 3.10 Å under cubic symmetry.
  // Expand to P1 so that every T site can be substituted independently.
  static let zeolites: [BuilderTopology] = {
    typealias Point = SIMD3<Double>
    func framework(_ code: String, _ hall: Int, _ a: Double, _ silicon: Point, _ oxygen: [Point]) -> BuilderTopology
    {
      let group = SKSpacegroup(HallNumber: hall)
      var atoms: [BuilderAtom] = []
      for (index, site) in ([silicon] + oxygen).enumerated()
      {
        var seen = Set<SIMD3<Int>>()
        for p in group.listOfSymmetricPositions(site)
        {
          let key = SIMD3<Int>(round(fract(p) * 10000000)) % 10000000
          if seen.insert(key).inserted
          {
            atoms.append(BuilderAtom(element: index == 0 ? 14 : 8, position: a * fract(p)))
          }
        }
      }
      return BuilderTopology(name: code, cell: double3x3(diagonal: Point(repeating: a)), blocks: [(code, atoms)])
    }
    return [
      framework("SOD", 513, 8.76812, Point(0, 0.25, 0.5),
                [Point(0.14398714, 0.14398714, 0.45822491)]),
      framework("LTA", 517, 11.94464, Point(0, 0.18260839, 0.36919655),
                [Point(0.88995759, 0.11004241, 0.34097651), Point(0, 0.21509345, 0.5),
                 Point(0, 0.29521487, 0.29521487)]),
      framework("FAU", 526, 24.39308, Point(-0.12544091, -0.03629088, 0.05363220),
                [Point(0.92297174, 0.92297174, 0.03477986), Point(0.85847060, 0.00347978, 0.00347978),
                 Point(0.89523981, 0, 0.10476019), Point(0.82180562, 0.92819438, 0.07136790)])
    ]
  }()
}

// Collapse the periodic T–O–T graph onto asymmetric sites only after checking
// each image. A loop means two images of one site share a bridging oxygen.
struct ZeoliteFramework
{
  static let cations: [(symbol: String, number: Int, valence: Int)] = [
    ("Na⁺", 11, 1), ("K⁺", 19, 1), ("Li⁺", 3, 1), ("Ca²⁺", 20, 2), ("Mg²⁺", 12, 2)
  ]
  let nodes: [SKAtomTreeNode]
  let neighbors: [Set<Int>]
  let aluminum: Set<Int>
  let total: Int
  let aluminumCount: Int
  let violations: Int
  let cationCharge: Double

  init?(_ structure: Structure)
  {
    let leaves = structure.atomTreeController.flattenedLeafNodes()
    let framework = leaves.filter { [8, 13, 14].contains($0.representedObject.elementIdentifier) }
    guard let net = SKNaturalTilingAssigner.extractNet(from: framework.map(\.representedObject), cell: structure.cell,
                   bonds: structure.bondSetController.bonds,
                   coordinates: structure.isFractional ? .fractional : .cartesian(structure.cell)),
          !net.fractionalPositions.isEmpty else { return nil }

    let sites = framework.filter { $0.representedObject.elementIdentifier != 8 }
    let indices = Dictionary(uniqueKeysWithValues: sites.enumerated().map { ($1, $0) })
    let mapping = net.asymmetricAtomIndexOfVertex.compactMap { framework.indices.contains($0) ? indices[framework[$0]] : nil }
    guard mapping.count == net.fractionalPositions.count, Set(mapping).count == sites.count,
          sites.allSatisfy({ $0.representedObject.occupancy == 1 }) else { return nil }
    var adjacency = Array(repeating: Set<Int>(), count: sites.count)
    var degree = Array(repeating: 0, count: mapping.count)
    let al = Set(sites.indices.filter { sites[$0].representedObject.elementIdentifier == 13 })
    var conflicts = 0
    for (i, link) in net.links.enumerated()
    {
      guard let oxygen = net.asymmetricAtomIndicesOfLink[i].first,
            framework[oxygen].representedObject.occupancy == 1 else { return nil }
      degree[link.vertex1] += 1
      degree[link.vertex2] += 1
      let a = mapping[link.vertex1], b = mapping[link.vertex2]
      adjacency[a].insert(b)
      adjacency[b].insert(a)
      if al.contains(a) && al.contains(b) { conflicts += 1 }
    }
    guard degree.allSatisfy({ $0 == 4 }) else { return nil }
    nodes = sites
    neighbors = adjacency
    aluminum = al
    total = mapping.count
    aluminumCount = mapping.filter(al.contains).count
    violations = conflicts
    cationCharge = leaves.reduce(0.0) { sum, node in
      let atom = node.representedObject
      guard let ion = Self.cations.first(where: { $0.number == atom.elementIdentifier }) else { return sum }
      return sum + Double(ion.valence * atom.copies.filter { $0.type == .copy }.count) * atom.occupancy
    }
  }

  func canAddAluminum(_ indices: Set<Int>) -> Bool
  {
    let proposed = aluminum.union(indices)
    return indices.allSatisfy { neighbors[$0].isDisjoint(with: proposed) }
  }

  // Traverse two bridges at a time to fill one sublattice in bipartite
  // frameworks. In odd rings the neighbor exclusion still takes precedence.
  func candidates(limit: Int, enforceRule: Bool) -> Set<Int>
  {
    if !enforceRule { return Set(nodes.indices.lazy.filter { !aluminum.contains($0) }.prefix(limit)) }
    var excluded = aluminum
    for i in aluminum { excluded.formUnion(neighbors[i]) }
    var pending = aluminum.sorted()
    var cursor = 0
    var result = Set<Int>()
    for seed in nodes.indices
    {
      pending.append(seed)
      while cursor < pending.count && result.count < limit
      {
        let next = pending[cursor]
        cursor += 1
        if !excluded.contains(next) && !neighbors[next].contains(next)
        {
          result.insert(next)
          excluded.insert(next)
          excluded.formUnion(neighbors[next])
        }
        else if !aluminum.contains(next) { continue }
        for i in neighbors[next].sorted() { pending.append(contentsOf: neighbors[i].subtracting(excluded).sorted()) }
      }
      if result.count == limit { break }
    }
    return result
  }

  static func independentSites(_ structure: Structure) -> Bool
  {
    structure.spaceGroupHallNumber == 1 && structure.periodicDomain?.spaceGroup.operationSet().count == 1
  }

  static func cation(_ index: Int, at position: SIMD3<Double>, in structure: Structure) -> SKAsymmetricAtom?
  {
    guard independentSites(structure), cations.indices.contains(index),
          position.x.isFinite, position.y.isFinite, position.z.isFinite, abs(position).max() < 1e9 else { return nil }
    let ion = cations[index]
    let cell = structure.cell
    let p = fract(position)
    // Reject overlaps, including through a boundary. This is a geometric
    // guard only, not a prediction of favorable adsorption sites.
    let widths = cell.perpendicularWidths
    guard widths.min() >= 1.5 else { return nil }
    for node in structure.atomTreeController.flattenedLeafNodes()
    {
      for copy in node.representedObject.copies where copy.type == .copy
      {
        let q = structure.isFractional ? copy.position : cell.inverseUnitCell * copy.position
        let d = p - fract(q)
        // Component-wise rounding alone can miss the nearest image in skew
        // cells. Only offsets within 1.5 Å of each lattice plane can overlap.
        for i in -1...1 where abs(d.x - Double(i)) * widths.x < 1.5
        {
          for j in -1...1 where abs(d.y - Double(j)) * widths.y < 1.5
          {
            for k in -1...1 where abs(d.z - Double(k)) * widths.z < 1.5
            {
              let offset = SIMD3<Double>(Double(i), Double(j), Double(k))
              if length(cell.unitCell * (d - offset)) < 1.5 { return nil }
            }
          }
        }
      }
    }
    let element = PredefinedElements.sharedInstance.elementSet[ion.number]
    let atom = SKAsymmetricAtom(displayName: ion.symbol, elementId: ion.number, uniqueForceFieldName: element.chemicalSymbol,
      position: structure.isFractional ? p : cell.unitCell * p, charge: Double(ion.valence), color: .black,
      drawRadius: structure.drawRadius(elementId: ion.number), bondDistanceCriteria: element.covalentRadius, occupancy: 1)
    atom.fractional = structure.isFractional
    return atom
  }
}

extension RenderTabViewController
{
  // A substitution preserves the exact framework graph, including manually
  // edited bonds, groups, selection and the original symmetry copies.
  func substituteZeoliteSites(_ sites: [SKAtomTreeNode], with element: Int, in structure: Structure) -> Bool
  {
    guard canOpenBuilder, !sites.isEmpty, [13, 14].contains(element), Self.builderCanEdit(structure),
          let project = proxyProject?.representedObject.loadedProjectStructureNode,
          let document = windowController?.currentDocument else { return false }
    let changed = sites.map(\.representedObject)
    var affected = sites
    if SKForceFieldSet.isAluminosilicateFamily(structure.atomForceFieldIdentifier)
    {
      let changedSet = Set(changed)
      var oxygens = Set<SKAsymmetricAtom>()
      for bond in structure.bondSetController.arrangedObjects
      {
        if changedSet.contains(bond.atom1), bond.atom2.elementIdentifier == 8 { oxygens.insert(bond.atom2) }
        if changedSet.contains(bond.atom2), bond.atom1.elementIdentifier == 8 { oxygens.insert(bond.atom1) }
      }
      affected += structure.atomTreeController.flattenedLeafNodes().filter { oxygens.contains($0.representedObject) }
    }
    let previous = affected.map { ($0, $0.displayName, SKAsymmetricAtom(atom: $0.representedObject)) }
    let symbol = BuilderBlock.symbol(element)
    for node in sites
    {
      let atom = node.representedObject
      let oldSymbol = BuilderBlock.symbol(atom.elementIdentifier)
      if atom.displayName.hasPrefix(oldSymbol) && atom.displayName.dropFirst(oldSymbol.count).allSatisfy(\.isNumber)
      {
        let name = symbol + atom.displayName.dropFirst(oldSymbol.count)
        if node.displayName == atom.displayName { node.displayName = name }
        atom.displayName = name
      }
      atom.elementIdentifier = element
      atom.uniqueForceFieldName = symbol
      atom.colorOverride = nil
    }
    structure.setRepresentationForceField(forceField: structure.atomForceFieldIdentifier,
                                          forceFieldSets: document.forceFieldSets, for: affected.map(\.representedObject))
    structure.setRepresentationColorScheme(colorSets: document.colorSets, for: changed)
    registerSiteUndo(previous, in: structure, name: "Substitute \(symbol)", project: project, document: document)
    return true
  }

  private func registerSiteUndo(_ state: [(SKAtomTreeNode, String, SKAsymmetricAtom)], in structure: Structure,
                                name: String, project: ProjectStructureNode, document: iRASPADocument)
  {
    project.undoManager.registerUndo(withTarget: self) { [weak project, weak document] renderer in
      guard let project, let document else { return }
      let inverse = state.map { ($0.0, $0.0.displayName, SKAsymmetricAtom(atom: $0.0.representedObject)) }
      for (node, name, saved) in state
      {
        let atom = node.representedObject
        node.displayName = name
        atom.elementIdentifier = saved.elementIdentifier
        atom.displayName = saved.displayName
        atom.uniqueForceFieldName = saved.uniqueForceFieldName
        atom.color = saved.color
        atom.colorOverride = saved.colorOverride
        atom.charge = saved.charge
        atom.drawRadius = saved.drawRadius
        atom.bondDistanceCriteria = saved.bondDistanceCriteria
        atom.potentialParameters = saved.potentialParameters
      }
      renderer.registerSiteUndo(inverse, in: structure, name: name, project: project, document: document)
    }
    if !project.undoManager.isUndoing { project.undoManager.setActionName(name) }
    structure.atomTreeController.updateFilteredNodes()
    finishBuilderEdit(structure, project: project, document: document)
  }
}
