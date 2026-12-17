import Cocoa
import simd
import iRASPAKit
import SymmetryKit

/// Head-to-tail vinyl addition. A repeat contributes two backbone carbons.
/// The connection from the substituted carbon to the next head is a single bond.
struct PolymerRecipe: Codable
{
  enum Monomer: String, CaseIterable, Codable
  {
    case ethylene = "Ethylene"
    case propylene = "Propylene"
    case styrene = "Styrene"
    case vinylChloride = "Vinyl chloride"
    case tetrafluoroethylene = "Tetrafluoroethylene"
    case methylMethacrylate = "Methyl methacrylate"
    case acrylonitrile = "Acrylonitrile"

    var code: String
    {
      switch self
      {
      case .ethylene: return "PE"
      case .propylene: return "PP"
      case .styrene: return "PS"
      case .vinylChloride: return "PVC"
      case .tetrafluoroethylene: return "PTFE"
      case .methylMethacrylate: return "PMMA"
      case .acrylonitrile: return "PAN"
      }
    }
    var title: String { "\(rawValue) (\(code))" }
    var substituted: Bool { self != .ethylene && self != .tetrafluoroethylene }
  }

  enum SequenceType: String, CaseIterable, Codable
  {
    case single = "Homopolymer", alternating = "Alternating", random = "Random", block = "Block"
  }

  enum Tacticity: String, CaseIterable, Codable
  {
    case isotactic = "Isotactic", syndiotactic = "Syndiotactic", atactic = "Atactic"
  }

  enum Shape: String, CaseIterable, Codable
  {
    case extended = "Extended", helix = "Helical", coil = "Random coil"
  }

  struct Invalid: LocalizedError
  {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
  }

  var first: Monomer = .propylene
  var second: Monomer = .ethylene
  var sequence: SequenceType = .single
  var count = 12
  var secondCount = 6
  var tacticity: Tacticity = .isotactic
  var shape: Shape = .extended
  var seed: UInt64 = 42
  var length = 1.54
  var angle = 112.0
  var periodic = false
  var clearance = 8.0

  var name: String
  {
    let polymer = sequence == .single ? first.code : "\(first.code)–\(second.code) \(sequence.rawValue.lowercased())"
    return "\(polymer) · \(count) units"
  }

  // SplitMix64. Use separate streams so changing the conformation does not
  // change the sequence or the stereochemistry of a seeded chain.
  private struct Random
  {
    var state: UInt64
    mutating func next() -> UInt64
    {
      state &+= 0x9E3779B97F4A7C15
      var x = state
      x = (x ^ (x >> 30)) &* 0xBF58476D1CE4E5B9
      x = (x ^ (x >> 27)) &* 0x94D049BB133111EB
      return x ^ (x >> 31)
    }
  }

  func units() throws -> [Monomer]
  {
    guard (2...256).contains(count) else { throw Invalid("Use 2 to 256 repeat units.") }
    guard sequence == .single || first != second else { throw Invalid("Choose two different monomers for a copolymer.") }
    guard (1.45...1.65).contains(length), (105...120).contains(angle) else
    { throw Invalid("Use a backbone length of 1.45–1.65 Å and a C–C–C angle of 105–120°.") }
    if periodic
    {
      guard (3...100).contains(clearance) else { throw Invalid("Use a transverse gap of 3–100 Å.") }
      guard shape != .coil else { throw Invalid("Choose an extended or helical chain for a periodic cell.") }
      guard shape != .helix || count % 3 == 0 else { throw Invalid("Each turn spans three units. Use a multiple of three for a periodic helix.") }
      guard sequence != .alternating || count.isMultiple(of: 2) else
      { throw Invalid("A periodic alternating sequence needs an even repeat count.") }
    }
    var result = Array(repeating: first, count: count)
    switch sequence
    {
    case .single: break
    case .alternating:
      for i in stride(from: 1, to: count, by: 2) { result[i] = second }
    case .random, .block:
      guard (1..<count).contains(secondCount) else { throw Invalid("The number of B units must be between 1 and \(count - 1).") }
      for i in (count - secondCount)..<count { result[i] = second }
      if sequence == .random
      {
        var random = Random(state: seed)
        for i in stride(from: count - 1, through: 1, by: -1)
        {
          result.swapAt(i, Int(random.next() % UInt64(i + 1)))
        }
      }
    }
    if periodic && tacticity == .syndiotactic && !result.filter(\.substituted).count.isMultiple(of: 2)
    { throw Invalid("A syndiotactic cell needs an even number of substituted units to alternate across the boundary.") }
    return result
  }

  typealias Point = SIMD3<Double>

  // Include one virtual neighbor on either end. Their directions define
  // the terminal hydrogens, or the two sides of the periodic seam.
  private func backbone(attempt: Int) throws -> [Point]
  {
    let turn = .pi - angle * .pi / 180
    let x = Point(1, 0, 0)
    if shape != .coil
    {
      let tilt = shape == .helix ? turn : turn / 2
      let v = shape == .helix ? x : Point(cos(tilt), -sin(tilt), 0)
      var path = [-length * v, Point.zero]
      for i in 0..<count
      {
        let phase = shape == .helix ? Double(i % 3) * 2 * Double.pi / 3 : 0
        let u = Point(cos(tilt), sin(tilt) * cos(phase), sin(tilt) * sin(phase))
        let tail = path.last! + length * u
        path.append(tail)
        path.append(tail + length * v)
      }
      return path
    }

    // Begin with trans and ±gauche torsions. On retry allow smaller bends
    // to clear bulky side groups. Backtrack around earlier parts of the chain.
    var random = Random(state: (seed ^ 0xCE11) &+ UInt64(attempt))
    var path = [-length * x, Point.zero, length * Point(cos(turn), sin(turn), 0)]
    var attempts = 0
    var lastTurn = -4
    while path.count < 2 * count + 2
    {
      attempts += 1
      guard attempts < 50 * count else { throw Invalid("The coil could not grow without overlap. Try another seed.") }
      let n = path.count
      let previous = path[n - 2] - path[n - 3]
      let axis = normalize(path[n - 1] - path[n - 2])
      let sign: Double = random.next().isMultiple(of: 2) ? -1 : 1
      let bend = attempt == 0 ? 120.0 : Double(100 - 6 * attempt) + Double(random.next() % 16)
      let offset = sign * bend * .pi / 180
      let straight = n - lastTurn < 4 + attempt / 2 || random.next().isMultiple(of: 2)
      let rotations = straight ? [0, offset, -offset] : [offset, 0, -offset]
      for rotation in rotations
      {
        let candidate = path[n - 1] + simd_quatd(angle: rotation, axis: axis).act(previous)
        if path.indices.dropLast(2).allSatisfy({ i in
          let clearance = n - i < 5 ? 2.8 : (n - i < 8 ? 4.0 : 6.0)
          return length_squared(path[i] - candidate) > clearance * clearance
        })
        {
          if rotation != 0 { lastTurn = n }
          path.append(candidate)
          break
        }
      }
      if path.count == n
      {
        path.removeLast(min(6, n - 3))
        lastTurn = path.count - 4
      }
    }
    return path
  }

  func geometry() throws -> PolymerGeometry
  {
    let monomers = try units()
    for attempt in 0..<(shape == .coil ? 8 : 1)
    {
      try Task.checkCancellation()
      let path = try backbone(attempt: attempt)
      var chain = assemble(monomers, path: path)
      let period = periodic ? path.last!.x : nil
      guard try chain.resolveContacts(period: period) else { continue }
      chain.previewPositions = chain.atoms.map(\.position)
      if let period
      {
        chain.connect(chain.tails.last!, 0)
        chain.makePeriodic(repeatLength: period, gap: clearance)
      }
      return chain
    }
    throw Invalid("Atoms overlap in this model. Try another conformation, backbone angle or seed.")
  }

  private func assemble(_ monomers: [Monomer], path: [Point]) -> PolymerGeometry
  {
    var random = Random(state: seed ^ 0x57E2)
    var sign = 1.0
    var chain = PolymerGeometry()
    for (i, monomer) in monomers.enumerated()
    {
      if monomer.substituted && tacticity == .atactic { sign = random.next().isMultiple(of: 2) ? 1 : -1 }
      let head = 2 * i + 1
      let headIndex = chain.atoms.count
      chain.add(6, path[head], unit: i, backbone: true)
      chain.add(6, path[head + 1], unit: i, backbone: true)
      chain.connect(headIndex, headIndex + 1)
      if i > 0 { chain.connect(chain.tails.last!, headIndex) }
      chain.tails.append(headIndex + 1)
      for j in 0...1
      {
        let k = head + j
        let center = headIndex + j
        let before = normalize(path[k - 1] - path[k])
        let after = normalize(path[k + 1] - path[k])
        let bisector = -normalize(before + after) / sqrt(3.0)
        let normal = normalize(cross(before, after)) * sqrt(2.0 / 3.0) * sign
        let a = bisector + normal
        let b = bisector - normal
        if monomer == .tetrafluoroethylene
        {
          chain.attach(9, to: center, along: a, length: 1.35)
          chain.attach(9, to: center, along: b, length: 1.35)
        }
        else if j == 0 || monomer == .ethylene
        {
          chain.hydrogen(center, a)
          chain.hydrogen(center, b)
        }
        else
        {
          chain.substituents(monomer, center: center, a: a, b: b, along: normalize(after - before))
        }
        if !periodic && k == 1 { chain.hydrogen(center, before) }
        if !periodic && k == count * 2 { chain.hydrogen(center, after) }
      }
      if monomer.substituted && tacticity == .syndiotactic { sign = -sign }
    }
    return chain
  }
}

struct PolymerGeometry
{
  typealias Point = SIMD3<Double>
  typealias Bond = SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>
  struct Atom
  {
    let element: Int
    var position: Point
    let unit: Int
    let backbone: Bool
  }
  private(set) var atoms: [Atom] = []
  private(set) var bonds: [(a: Int, b: Int, type: Bond.SKBondType)] = []
  private(set) var cell: SKCell?
  fileprivate(set) var previewPositions: [Point] = []
  fileprivate var tails: [Int] = []
  private struct Rotor
  {
    let parent: Int
    let pivot: Int
    let moving: Range<Int>
    let degrees: Int
  }
  private var rotors: [Rotor] = []

  fileprivate mutating func add(_ element: Int, _ position: Point, unit: Int, backbone: Bool = false)
  {
    atoms.append(Atom(element: element, position: position, unit: unit, backbone: backbone))
  }

  fileprivate mutating func connect(_ a: Int, _ b: Int, _ type: Bond.SKBondType = .single)
  {
    bonds.append((a, b, type))
  }

  @discardableResult
  fileprivate mutating func attach(_ element: Int, to parent: Int, along axis: Point, length: Double,
                                   order: Bond.SKBondType = .single) -> Int
  {
    let index = atoms.count
    let origin = atoms[parent]
    add(element, origin.position + axis * length, unit: origin.unit)
    connect(parent, index, order)
    return index
  }

  fileprivate mutating func hydrogen(_ parent: Int, _ direction: Point)
  {
    attach(1, to: parent, along: direction, length: 1.09)
  }

  private mutating func methyl(_ parent: Int, _ axis: Point, reference: Point, length: Double = 1.53)
  {
    let carbon = attach(6, to: parent, along: axis, length: length)
    let radial = normalize(reference - dot(reference, axis) * axis) * (sqrt(8.0) / 3.0)
    for i in 0..<3
    {
      let rotation = simd_quatd(angle: Double(i) * 2 * .pi / 3, axis: axis)
      hydrogen(carbon, axis / 3 + rotation.act(radial))
    }
    rotors.append(Rotor(parent: parent, pivot: carbon, moving: (carbon + 1)..<atoms.count, degrees: 120))
  }

  fileprivate mutating func substituents(_ monomer: PolymerRecipe.Monomer, center: Int, a: Point, b: Point, along tangent: Point)
  {
    if monomer == .methylMethacrylate { methyl(center, b, reference: tangent) }
    else { hydrogen(center, b) }
    switch monomer
    {
    case .propylene: methyl(center, a, reference: tangent)
    case .vinylChloride: attach(17, to: center, along: a, length: 1.78)
    case .acrylonitrile:
      let carbon = attach(6, to: center, along: a, length: 1.47)
      attach(7, to: carbon, along: a, length: 1.16, order: .triple)
    case .styrene:
      let axis = normalize(cross(a, tangent))
      let origin = atoms[center].position + a * (1.51 + 1.395)
      let first = atoms.count
      for i in 0..<6
      {
        let angle = Double(i) * .pi / 3
        let radial = -cos(angle) * a + sin(angle) * axis
        add(6, origin + 1.395 * radial, unit: atoms[center].unit)
        if i != 0 { connect(first + i - 1, first + i, .partial_double) }
      }
      connect(center, first)
      connect(first + 5, first, .partial_double)
      for i in 1..<6 { hydrogen(first + i, normalize(atoms[first + i].position - origin)) }
      rotors.append(Rotor(parent: center, pivot: first, moving: (first + 1)..<atoms.count, degrees: 180))
    case .methylMethacrylate:
      let carbon = attach(6, to: center, along: a, length: 1.52)
      let normal = normalize(cross(a, tangent))
      let ether = 0.5 * a + sqrt(0.75) * normal
      attach(8, to: carbon, along: a - ether, length: 1.21, order: .double)
      let oxygen = attach(8, to: carbon, along: ether, length: 1.35)
      methyl(oxygen, a, reference: tangent, length: 1.43)
      rotors.append(Rotor(parent: center, pivot: carbon, moving: (carbon + 1)..<atoms.count, degrees: 360))
    default: break
    }
  }

  // Sample rotations around single bonds while leaving the backbone, bond
  // lengths, angles and stereocenters fixed. These contact targets are a
  // geometric screen in Å, not a force-field minimization.
  fileprivate mutating func resolveContacts(period: Double?) throws -> Bool
  {
    func delta(_ p: Point, _ q: Point) -> Point
    {
      var d = p - q
      if let period { d.x -= period * (d.x / period).rounded() }
      return d
    }
    let radii = atoms.map { atom -> Double in
      switch atom.element
      {
      case 1: return 1.0
      case 6: return 1.45
      case 17: return 1.6
      default: return 1.3
      }
    }
    // Bound each group by the maximum reach of its side chain, including
    // potential rotations, and restrict scoring to nearby repeat units.
    let ranges = tails.indices.map { i in (tails[i] - 1)..<(i + 1 == tails.count ? atoms.count : tails[i + 1] - 1) }
    let near = tails.map { center in
      tails.indices.filter { length_squared(delta(atoms[center].position, atoms[tails[$0]].position)) < 14 * 14 }
    }
    for _ in 0..<2
    {
      for rotor in rotors.reversed()
      {
        try Task.checkCancellation()
        let origin = atoms[rotor.pivot].position
        let axis = normalize(origin - atoms[rotor.parent].position)
        let offsets = rotor.moving.map { atoms[$0].position - origin }
        let reach = (offsets.map { length($0) }.max() ?? 0) + 3.2
        var fixed: [(Point, Double)] = []
        for unit in near[atoms[rotor.pivot].unit]
        {
          for j in ranges[unit] where j != rotor.pivot && j != rotor.parent && !rotor.moving.contains(j)
          {
            let d = delta(atoms[j].position, origin)
            if length_squared(d) < reach * reach { fixed.append((d, radii[j])) }
          }
        }
        var best = Double.infinity
        var rotation = simd_quatd(angle: 0, axis: axis)
        for angle in stride(from: 0, to: rotor.degrees, by: 15)
        {
          let trial = simd_quatd(angle: Double(angle) * .pi / 180, axis: axis)
          var score = 0.0
          for (i, offset) in zip(rotor.moving, offsets)
          {
            let p = trial.act(offset)
            for (q, radius) in fixed
            {
              let target = radii[i] + radius
              let d = length_squared(delta(p, q))
              if d < target * target
              {
                let penalty = target * target / max(d, 1e-10) - 1
                score += penalty * penalty
              }
            }
            if score >= best { break }
          }
          if score < best
          {
            best = score
            rotation = trial
          }
          if best == 0 { break }
        }
        for (i, offset) in zip(rotor.moving, offsets) { atoms[i].position = origin + rotation.act(offset) }
      }
    }
    var bonded = Array(repeating: Set<Int>(), count: atoms.count)
    for edge in bonds { bonded[max(edge.a, edge.b)].insert(min(edge.a, edge.b)) }
    if period != nil { bonded[tails.last!].insert(0) }
    for u in tails.indices
    {
      for v in near[u] where v <= u
      {
        for i in ranges[u]
        {
          for j in ranges[v] where j < i
          {
            let threshold = (radii[i] + radii[j]) * 0.57
            if length_squared(delta(atoms[i].position, atoms[j].position)) < threshold * threshold
                && !bonded[i].contains(j) { return false }
          }
        }
      }
    }
    return true
  }

  fileprivate mutating func makePeriodic(repeatLength: Double, gap: Double)
  {
    var lo = atoms[0].position, hi = lo
    for atom in atoms { lo = simd_min(lo, atom.position); hi = simd_max(hi, atom.position) }
    let size = Point(repeatLength, hi.y - lo.y + gap, hi.z - lo.z + gap)
    let shift = Point(repeatLength / (4 * Double(tails.count)), gap / 2 - lo.y, gap / 2 - lo.z)
    cell = SKCell(unitCell: double3x3(diagonal: size))
    for i in atoms.indices { atoms[i].position = fract((atoms[i].position + shift) / size) }
  }
}

extension PolymerGeometry
{
  func structure(name: String, document: iRASPADocument) throws -> Structure
  {
    let structure = cell == nil ? Structure.molecule(name: name) : Structure.crystal(name: name)
    if let cell { structure.cell = cell }
    structure.structureMaterialType = SKStructure.MaterialType.polymer.displayName
    let elements = PredefinedElements.sharedInstance.elementSet
    let sites: [SKAsymmetricAtom] = atoms.enumerated().map { index, site in
      let element = elements[site.element]
      let symbol = element.chemicalSymbol
      let atom = SKAsymmetricAtom(displayName: "\(symbol)\(index + 1)", elementId: site.element,
                                  uniqueForceFieldName: symbol, position: site.position, charge: 0, color: .black,
                                  drawRadius: structure.drawRadius(elementId: site.element),
                                  bondDistanceCriteria: element.covalentRadius, occupancy: 1)
      atom.fractional = structure.isFractional
      atom.segmentIdentifier = PolymerBackbone.vinylSegment
      atom.backBoneAtom = site.backbone
      atom.residueSequenceNumber = site.unit + 1
      atom.residueName = "MON"
      atom.serialNumber = index + 1
      atom.chainIdentifier = "A"
      return atom
    }
    let tree = structure.atomTreeController
    tree.rootNodes = sites.map { SKAtomTreeNode(representedObject: $0) }
    structure.expandSymmetry()
    tree.tag()
    let controller = structure.bondSetController
    controller.arrangedObjects = bonds.map { edge in
      let a = sites[edge.a], b = sites[edge.b]
      var bond = Bond(a, b)
      let external = cell != nil && abs(a.position - b.position).max() > 0.5
      bond.bondType = edge.type
      bond.copies = [SKBondNode(atom1: a.copies[0], atom2: b.copies[0], boundaryType: external ? .external : .internal)]
      return bond
    }
    controller.tag()
    structure.setRepresentationStyle(style: .licorice, colorSets: document.colorSets)
    structure.setRepresentationForceField(forceField: structure.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets)
    let ribbon = PolymerRibbonComponent()
    structure.polymerRibbon = ribbon
    ribbon.drawRibbon = true
    ribbon.rebuildBackboneStructure()
    let backbone = ribbon.backbone
    guard backbone.chains.count == 1, backbone.nodeCount == tails.count * 2,
          backbone.chains[0].monomers.count == tails.count, backbone.chainAtomIDs.count == sites.count else
    { throw PolymerRecipe.Invalid("Could not resolve the repeat units of this chain.") }
    tree.rootNodes = PolymerAtomTreeBuilder.build(from: sites, backbone: backbone)
    tree.tag()
    tree.updateFilteredNodes()
    ribbon.polymerColorScheme = backbone.tacticity.stereocenterCount > 1 ? .byTacticity : .byResidue
    ribbon.deferRibbonMeshBuild()
    structure.drawAtoms = true
    structure.drawBonds = true
    structure.reComputeBoundingBox()
    if cell != nil { structure.recomputeDensityProperties() }
    return structure
  }
}
