import Cocoa
import simd
import iRASPAKit
import SymmetryKit

struct PolymerRecipe: Codable
{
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
  enum Construction: Codable
  {
    case thiolMichael
    case network(PolymerNetwork)
  }
  var construction: Construction?

  var name: String
  {
    let polymer = sequence == .single ? first.code : "\(first.code)–\(second.code) \(sequence.rawValue.lowercased())"
    switch construction
    {
    case .thiolMichael: return "\(first.code) + HDT · \(count) diacrylates"
    case .network(let n): return "\(polymer) · \(n.architecture.rawValue) · \(n.chains) × \(count)"
    case nil: return "\(polymer) · \(count) units"
    }
  }

  // SplitMix64. Use separate streams so changing the conformation does not
  // change the sequence or the stereochemistry of a seeded chain.
  struct Random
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
    guard sequence == .single || first.kind == second.kind else
    { throw Invalid("Choose repeats with compatible backbone connections for A and B.") }
    guard first.kind == .vinyl || (!periodic && shape == .extended) else
    { throw Invalid("This repeat uses its own backbone geometry and supports finite extended chains.") }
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

  // Bulky side groups can require a twist about the extension axis.
  // Choose the polar angle so adjacent vectors still have dot product cos(turn).
  private func extendedPath(twist: Double) -> [Point]
  {
    let turn = .pi - angle * .pi / 180
    let increment = twist * .pi / 360
    let radial = sqrt((1 - cos(turn)) / (1 + cos(increment)))
    let axial = sqrt(1 - radial * radial)
    func step(_ i: Int) -> Point
    {
      let phase = Double(i) * (.pi + increment)
      return length * Point(axial, radial * cos(phase), radial * sin(phase))
    }
    var path = [-step(-1), Point.zero]
    for i in 0..<(2 * count) { path.append(path.last! + step(i)) }
    return path
  }

  func geometry() throws -> PolymerGeometry
  {
    let monomers = try units()
    switch construction
    {
    case .thiolMichael:
      guard sequence == .single, !periodic, shape == .extended, let parts = first.template?.michael,
            parts.count == 2, parts.allSatisfy({ $0.kind == .thiol && $0.valid }) else
      { throw Invalid("Choose a single diacrylate and a finite extended chain for thiol–Michael addition.") }
      let pair = parts.map { Monomer($0.name, $0.code, $0.family, $0) }
      return try PolymerGeometry.linearChain((0...(2 * count)).map { pair[$0 % 2] })
    case .network(let network):
      try network.validate(self, monomers: monomers)
      var primary = self
      primary.construction = nil
      return try network.build(primary.geometry(), recipe: primary)
    case nil: break
    }
    if first.kind != .vinyl { return try PolymerGeometry.linearChain(monomers) }
    let hasTemplate = monomers.contains { $0.template != nil }
    var trials: [(attempt: Int, tilt: Double, twist: Double)] = []
    for attempt in 0..<(shape == .coil ? 8 : 1)
    {
      trials.append((attempt,0,0))
      if hasTemplate
      {
        // Stagger the pair together, keeping the angle between substituents fixed.
        trials.append((attempt,12,0))
        trials.append((attempt,-12,0))
      }
    }
    if shape == .extended && hasTemplate
    {
      for twist in [30, -30, 60, -60, 90, -90] where !periodic || (twist * count).isMultiple(of: 360)
      {
        trials.append((0,0,Double(twist)))
      }
    }
    for trial in trials
    {
      try Task.checkCancellation()
      let path = trial.twist == 0 ? try backbone(attempt: trial.attempt) : extendedPath(twist: trial.twist)
      var chain = assemble(monomers, path: path, tilt: trial.tilt * .pi / 180)
      let period = periodic ? path.last!.x : nil
      guard try chain.resolveContacts(period: period) else { continue }
      chain.extensionTwist = trial.twist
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

  private func assemble(_ monomers: [Monomer], path: [Point], tilt: Double) -> PolymerGeometry
  {
    var random = Random(state: seed ^ 0x57E2)
    var sign = 1.0
    var chain = PolymerGeometry(monomers: monomers)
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
          let tangent = normalize(after - before)
          let offset = simd_quatd(angle: i.isMultiple(of: 2) ? tilt : -tilt, axis: tangent)
          chain.substituents(monomer, center: center, a: offset.act(a), b: offset.act(b), along: tangent)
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
  let monomers: [PolymerRecipe.Monomer]
  var network: PolymerNetwork.Report?
  var remainingSites: Int { monomers.reduce(0) { $0 + $1.remainingSites } - 2 * (network?.links.count ?? 0) }
  init(monomers: [PolymerRecipe.Monomer]) { self.monomers = monomers }

  var atoms: [Atom] = []
  var bonds: [(a: Int, b: Int, type: Bond.SKBondType)] = []
  private(set) var cell: SKCell?
  var extensionTwist = 0.0
  var previewPositions: [Point] = []
  var tails: [Int] = []
  private struct Rotor
  {
    let parent: Int
    let pivot: Int
    let moving: [Int]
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
    rotors.append(Rotor(parent: parent, pivot: carbon, moving: Array((carbon + 1)..<atoms.count), degrees: 120))
  }

  fileprivate mutating func substituents(_ monomer: PolymerRecipe.Monomer, center: Int, a: Point, b: Point, along tangent: Point)
  {
    if let template = monomer.template
    {
      switch template.extra
      {
      case .C: methyl(center, b, reference: tangent)
      case .CN:
        let c = attach(6, to: center, along: b, length: 1.47)
        attach(7, to: c, along: b, length: 1.16, order: .triple)
      case .Cl: attach(17, to: center, along: b, length: 1.78)
      case .F: attach(9, to: center, along: b, length: 1.35)
      default: hydrogen(center, b)
      }
      let y = normalize(cross(a, tangent))
      let basis = double3x3(columns: (a, y, cross(a, y)))
      let first = atoms.count
      let origin = atoms[center]
      append(template, at: origin.position, basis: basis, unit: origin.unit)
      connect(center, first)
      if atoms.count > first + 1
      {
        rotors.append(Rotor(parent: center, pivot: first, moving: Array((first+1)..<atoms.count), degrees: 360))
      }
      return
    }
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
      rotors.append(Rotor(parent: center, pivot: first, moving: Array((first + 1)..<atoms.count), degrees: 180))
    case .methylMethacrylate:
      let carbon = attach(6, to: center, along: a, length: 1.52)
      let normal = normalize(cross(a, tangent))
      let ether = 0.5 * a + sqrt(0.75) * normal
      attach(8, to: carbon, along: a - ether, length: 1.21, order: .double)
      let oxygen = attach(8, to: carbon, along: ether, length: 1.35)
      methyl(oxygen, a, reference: tangent, length: 1.43)
      rotors.append(Rotor(parent: center, pivot: carbon, moving: Array((carbon + 1)..<atoms.count), degrees: 360))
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
    let extendedLibrary = monomers.contains { $0.template != nil }
    let extents = tails.indices.map { i in
      let origin = atoms[tails[i]].position
      return max(5.4, ranges[i].map { length(atoms[$0].position - origin) }.max() ?? 0)
    }
    let near = tails.indices.map { i in
      tails.indices.filter { j in
        let reach = extents[i] + extents[j] + 3.2
        return length_squared(delta(atoms[tails[i]].position, atoms[tails[j]].position)) <= reach * reach
      }
    }
    for pass in 0..<(extendedLibrary ? 5 : 2)
    {
      if pass == 2 { addSideRotors() }
      for rotor in rotors.reversed()
      {
        try Task.checkCancellation()
        let origin = atoms[rotor.pivot].position
        let axis = normalize(origin - atoms[rotor.parent].position)
        let offsets = rotor.moving.map { atoms[$0].position - origin }
        let reach = (offsets.map { length($0) }.max() ?? 0) + 3.2
        var fixed: [(Point, Double)] = []
        let moving = Set(rotor.moving)
        for unit in near[atoms[rotor.pivot].unit]
        {
          for j in ranges[unit] where j != rotor.pivot && j != rotor.parent && !moving.contains(j)
          {
            let d = delta(atoms[j].position, origin)
            if length_squared(d) < reach * reach { fixed.append((d, radii[j])) }
          }
        }
        var best = Double.infinity
        var rotation = simd_quatd(angle: 0, axis: axis)
        for angle in stride(from: 0, to: rotor.degrees, by: pass < 2 ? 15 : 10)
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
                if extendedLibrary && d < target * target * 0.34 { score += 100 * penalty }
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
      if pass >= 1, try noOverlaps() { return true }
    }
    return false

    func noOverlaps() throws -> Bool
    {
      var bonded = Array(repeating: Set<Int>(), count: atoms.count)
      for edge in bonds { bonded[max(edge.a, edge.b)].insert(min(edge.a, edge.b)) }
      if period != nil { bonded[tails.last!].insert(0) }
      // Internal rotamers can increase the side-chain reach. Recheck the
      // *actual* bounds before rejecting or accepting a candidate.
      let reach = tails.indices.map { i in
        let origin = atoms[tails[i]].position
        return ranges[i].map { length(atoms[$0].position - origin) }.max() ?? 0
      }
      for u in tails.indices
      {
        try Task.checkCancellation()
        for v in 0...u
        {
          let limit = reach[u] + reach[v] + 3.2
          if length_squared(delta(atoms[tails[u]].position, atoms[tails[v]].position)) > limit * limit { continue }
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
  }

  // Additional rotamers are needed only for a crowded pendant group.
  // Leave rings, double bonds, and conjugated amide/ester bonds intact.
  private mutating func addSideRotors()
  {
    var neighbors = Array(repeating: [Int](), count: atoms.count)
    var carbonyl = Set<Int>()
    for bond in bonds
    {
      neighbors[bond.a].append(bond.b)
      neighbors[bond.b].append(bond.a)
      if bond.type == .double
      {
        if atoms[bond.b].element == 8 { carbonyl.insert(bond.a) }
        if atoms[bond.a].element == 8 { carbonyl.insert(bond.b) }
      }
    }
    for edge in bonds where edge.type == .single
    {
      let a = edge.a, b = edge.b
      guard !atoms[a].backbone, !atoms[b].backbone, atoms[a].element != 1, atoms[b].element != 1,
            neighbors[b].count > 1, !carbonyl.contains(a) || atoms[b].element == 6,
            !carbonyl.contains(b) || atoms[a].element == 6 else { continue }
      var seen: Set<Int> = [b]
      var queue = [b]
      while let site = queue.popLast()
      {
        for next in neighbors[site] where !(site == b && next == a)
        {
          if seen.insert(next).inserted && !atoms[next].backbone { queue.append(next) }
        }
      }
      guard !seen.contains(a), !seen.contains(where: { atoms[$0].backbone }) else { continue }
      seen.remove(b)
      let methyl = seen.count == 3 && seen.allSatisfy { atoms[$0].element == 1 }
      rotors.append(Rotor(parent: a, pivot: b, moving: seen.sorted(), degrees: methyl ? 120 : 360))
    }
  }

  mutating func makePeriodic(repeatLength: Double, gap: Double)
  {
    var lo = atoms[0].position, hi = lo
    for atom in atoms { lo = simd_min(lo, atom.position); hi = simd_max(hi, atom.position) }
    let size = Point(repeatLength, hi.y - lo.y + gap, hi.z - lo.z + gap)
    let shift = Point(repeatLength / (4 * Double(tails.count / (network?.chains ?? 1))), gap / 2 - lo.y, gap / 2 - lo.z)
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
    let unitsPerChain = monomers.count / (network?.chains ?? 1)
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
      atom.residueSequenceNumber = site.unit % unitsPerChain + 1
      atom.residueName = monomers[site.unit].rawValue
      atom.serialNumber = index + 1
      atom.chainIdentifier = Character(UnicodeScalar(65 + site.unit / unitsPerChain)!)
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
    guard backbone.chains.count == (network?.chains ?? 1), backbone.nodeCount == atoms.filter(\.backbone).count,
          backbone.chains.allSatisfy({ $0.monomers.count == unitsPerChain }),
          backbone.chainAtomIDs.count == sites.count else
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

fileprivate extension PolymerGeometry
{
  mutating func append(_ template: PolymerTemplate, at origin: Point, basis: double3x3, unit: Int)
  {
    let first = atoms.count
    for (i, element) in template.elements.enumerated()
    {
      add(element, origin + basis * template.positions[i], unit: unit, backbone: i < (template.pathCount ?? 0))
    }
    for edge in template.bonds
    {
      let type: Bond.SKBondType
      switch edge[2]
      {
      case 3: type = .partial_double
      case 4: type = .double
      case 6: type = .triple
      default: type = .single
      }
      connect(first + edge[0], first + edge[1], type)
    }
  }

  /// Rotate a rigid repeat around the incoming bond. Search from a trans
  /// arrangement, preserving the internal bond orders and chiral centers.
  static func linearChain(_ monomers: [PolymerRecipe.Monomer]) throws -> PolymerGeometry
  {
    var chain = PolymerGeometry(monomers: monomers)
    let kind = monomers[0].kind
    let bondLength: Double
    switch kind
    {
    case .thiol: bondLength = 1.82
    case .amide: bondLength = 1.335
    case .ester: bondLength = 1.35
    case .siloxane: bondLength = 1.64
    case .sugar: bondLength = 1.43
    case .diene: bondLength = 1.54
    case .vinyl: throw PolymerRecipe.Invalid("Use vinyl addition for these monomers.")
    }
    var axis = Point(1,0,0), origin = Point.zero
    var forward = axis
    var spans: [(range: Range<Int>, center: Point, radius: Double)] = []
    for (i, monomer) in monomers.enumerated()
    {
      try Task.checkCancellation()
      guard let template = monomer.template, let pathCount = template.pathCount,
            let exit = template.exit else { throw PolymerRecipe.Invalid("Missing repeat geometry.") }
      let radius = template.positions.map { length($0) }.max() ?? 0
      let close = spans.filter { length($0.center - origin) < radius + $0.radius + 3 }
      let first = chain.atoms.count
      let end = pathCount - 1
      var best: double3x3?
      var score = Double.infinity
      let reference = abs(axis.z) < 0.9 ? Point(0,0,1) : Point(0,1,0)
      let y = normalize(cross(reference, axis))
      let z = cross(axis, y)
      var phase = 0.0
      let planar = kind == .amide || kind == .ester
      if planar, let tail = chain.tails.last
      {
        let back = chain.atoms[tail].position - chain.atoms[tail - 1].position
        let next = template.positions[1]
        phase = atan2(dot(back,z), dot(back,y)) - atan2(next.z,next.y)
      }
      for step in 0..<(i == 0 ? 1 : 24)
      {
        let angle = phase + Double(step) * .pi / 12
        let lateral = cos(angle) * y + sin(angle) * z
        let basis = double3x3(columns: (axis, lateral, cross(axis, lateral)))
        let advance = basis * (template.positions[end] + exit * bondLength)
        var cost = 1 - dot(normalize(advance), forward)
        if planar
        {
          // A modest alternating twist can separate successive turns of a
          // bent repeat, even if its seed coordinates are exactly coplanar.
          let twist = kind == .ester ? Double.pi / 12 : 0
          cost += 10 * (1 - cos(angle - phase - twist))
        }
        if cost >= score { continue }
        var overlap = false
        for j in template.elements.indices
        {
          let point = origin + basis * template.positions[j]
          let h = template.elements[j] == 1
          for span in close
          {
            for k in span.range
            {
              if j == 0 && k == chain.tails.last { continue }
              let other = chain.atoms[k]
              let d = length_squared(other.position - point)
              let target = (h ? 1.0 : 1.4) + (other.element == 1 ? 1.0 : 1.4)
              if d < 0.33 * target * target { overlap = true; break }
              if d < target * target { cost += pow(target * target / d - 1, 2) }
            }
            if overlap || cost >= score { break }
          }
          if overlap || cost >= score { break }
        }
        if !overlap && cost < score { score = cost; best = basis }
      }
      guard let basis = best else { throw PolymerRecipe.Invalid("No clash-free connection at repeat \(i + 1).") }
      chain.append(template, at: origin, basis: basis, unit: i)
      if let previous = chain.tails.last { chain.connect(previous, first) }
      else
      {
        let cap = kind == .thiol ? 1.34 : kind == .amide ? 1.01 : kind == .diene ? 1.09 : 0.97
        chain.attach(1, to: first, along: -axis, length: cap)
        forward = normalize(basis * (template.positions[end] + exit * bondLength))
      }
      chain.tails.append(first + end)
      spans.append((first..<chain.atoms.count, origin, radius + 1.1))
      axis = normalize(basis * exit)
      origin = chain.atoms[first + end].position + axis * bondLength
    }
    let tail = chain.tails.last!
    if kind == .thiol { chain.attach(1, to: tail, along: axis, length: 1.34) }
    else if kind == .diene { chain.hydrogen(tail, axis) }
    else
    {
      let distance = kind == .siloxane ? 1.64 : kind == .sugar ? 1.43 : 1.34
      let oxygen = chain.attach(8, to: tail, along: axis, length: distance)
      let back = chain.atoms[tail - 1].position - chain.atoms[tail].position
      let radial = normalize(back - dot(back,axis) * axis)
      let theta = (kind == .siloxane ? 65.0 : 71.0) * Double.pi / 180
      let direction = cos(theta) * axis - sin(theta) * radial
      chain.attach(1, to: oxygen, along: direction, length: 0.97)
    }
    chain.previewPositions = chain.atoms.map(\.position)
    return chain
  }
}
