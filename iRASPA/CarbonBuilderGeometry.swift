import Cocoa
import simd
import iRASPAKit
import SymmetryKit

struct CarbonRecipe: Codable
{
  struct Invalid: LocalizedError
  {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
  }

  enum Kind: String, CaseIterable, Codable
  {
    case graphene = "Graphene", graphite = "Graphite", ribbon = "Nanoribbon"
    case tube = "Single-wall nanotube", multiWall = "Multi-wall nanotube", cage = "Fullerene"

    var tubular: Bool { self == .tube || self == .multiWall }
  }

  enum Edge: String, CaseIterable, Codable { case armchair = "Armchair", zigzag = "Zigzag" }
  enum Stacking: String, CaseIterable, Codable
  {
    case ab = "AB", abc = "ABC", aa = "AA"
    var period: Int { self == .aa ? 1 : rawValue.count }
  }
  enum Cage: Int, CaseIterable, Codable { case c60 = 60, c20 = 20, c80 = 80 }

  static let limit = 12000
  var kind: Kind = .graphene
  var periodic = true
  var hydrogen = true
  var length = 6
  var width = 6
  var edge: Edge = .armchair
  var stacking: Stacking = .ab
  var layers = 6
  var spacing = 3.35
  var n = 5
  var m = 5
  var walls = 2
  var cage: Cage = .c60
  var bond = 1.42
  var gap = 10.0

  var hasEdges: Bool { kind != .cage && (!periodic || kind == .ribbon) }
  var needsGap: Bool { periodic && kind != .graphite }

  func geometry() throws -> CarbonGeometry
  {
    guard (1.2...1.8).contains(bond) else { throw Invalid("Use a C–C distance between 1.2 and 1.8 Å.") }
    guard !needsGap || (3...100).contains(gap) else { throw Invalid("Use a vacuum gap between 3 and 100 Å.") }
    if kind != .cage && !(1...500).contains(length) { throw Invalid("Use 1–500 repeat units.") }
    var model = CarbonGeometry()
    switch kind
    {
    case .graphene, .graphite, .ribbon: try model.sheets(self)
    case .tube, .multiWall: try model.tubes(self)
    case .cage: model.fullerene(self)
    }
    try model.finish(self)
    return model
  }
}

struct CarbonGeometry
{
  typealias Point = SIMD3<Double>
  private typealias Key = SIMD2<Int>
  private typealias Invalid = CarbonRecipe.Invalid
  struct Atom
  {
    let element: Int
    var position: Point
    let group: Int
  }
  struct Edge
  {
    let a: Int
    let b: Int
    var external = false
  }
  private(set) var name = ""
  private(set) var details = ""
  private(set) var groups: [String] = []
  private(set) var atoms: [Atom] = []
  private(set) var bonds: [Edge] = []
  private(set) var cell: SKCell?
  private(set) var previewPositions: [Point] = []
  // A zero component denotes a free direction. Vacuum is added only there.
  private(set) var periods = Point.zero

  private static func mod(_ a: Int, _ b: Int) -> Int
  {
    guard b > 0 else { return a }
    let r = a % b
    return r < 0 ? r + b : r
  }

  /// Integer lattice coordinates keep seam connectivity exact even on a
  /// curved wall. Each A site has three fixed offsets to the B sublattice.
  private struct Patch
  {
    let wrap: Key
    let offsets: [Key]
    var points: [Point] = []
    var sites: [Key: Int] = [:]
    var first: [Key] = []

    func key(_ p: Key) -> Key { Key(mod(p.x, wrap.x), mod(p.y, wrap.y)) }

    mutating func add(_ p: Key, _ position: Point, first isFirst: Bool)
    {
      sites[p] = points.count
      if isFirst { first.append(p) }
      points.append(position)
    }

    func neighbors() -> [[Int]]
    {
      var graph = Array(repeating: [Int](), count: points.count)
      for p in first
      {
        let i = sites[p]!
        for d in offsets
        {
          guard let j = sites[key(p &+ d)] else { continue }
          graph[i].append(j)
          graph[j].append(i)
        }
      }
      // A straight cut can leave singly attached corner sites. Peel them
      // before terminating the remaining two-coordinate edge carbons.
      var queue = graph.indices.filter { graph[$0].count == 1 }
      while let i = queue.popLast()
      {
        guard let j = graph[i].first else { continue }
        graph[i].removeAll()
        graph[j].removeAll { $0 == i }
        if graph[j].count == 1 { queue.append(j) }
      }
      return graph
    }
  }

  private mutating func append(_ patch: Patch, name: String, recipe: CarbonRecipe) throws
  {
    let graph = patch.neighbors()
    let group = groups.count
    groups.append(name)
    var ids = Array(repeating: -1, count: graph.count)
    for i in graph.indices where !graph[i].isEmpty
    {
      ids[i] = atoms.count
      atoms.append(Atom(element: 6, position: patch.points[i], group: group))
    }
    guard atoms.last?.group == group else { throw Invalid("Increase the dimensions to include a complete carbon ring.") }
    for i in graph.indices where ids[i] >= 0
    {
      let neighbors = graph[i]
      for j in neighbors where j > i { bonds.append(Edge(a: ids[i], b: ids[j])) }
      guard neighbors.count == 2, recipe.hasEdges, recipe.hydrogen else { continue }
      let p = patch.points[i]
      var direction = Point.zero
      for j in neighbors
      {
        var delta = p - patch.points[j]
        for axis in 0..<3 where periods[axis] > 0
        { delta[axis] -= (delta[axis] / periods[axis]).rounded() * periods[axis] }
        direction += simd_normalize(delta)
      }
      if recipe.kind.tubular
      {
        let normal = simd_normalize(Point(0, p.y, p.z))
        direction -= simd_dot(direction, normal) * normal
      }
      bonds.append(Edge(a: ids[i], b: atoms.count))
      atoms.append(Atom(element: 1, position: p + 1.09 * simd_normalize(direction), group: group))
    }
  }

  private static func checkSize(_ count: Int) throws
  {
    guard count <= CarbonRecipe.limit else
    { throw Invalid("Reduce the dimensions to stay within \(CarbonRecipe.limit) atoms.") }
  }

  fileprivate mutating func sheets(_ r: CarbonRecipe) throws
  {
    let graphite = r.kind == .graphite
    let ribbon = r.kind == .ribbon
    let zigzag = ribbon && r.edge == .zigzag
    let layers = graphite ? r.layers : 1
    guard (2...500).contains(r.width) else { throw Invalid("Use a width between 2 and 500.") }
    let rows = ribbon ? r.width : 2 * r.width
    guard !graphite || ((2...100).contains(layers) && (2.8...10).contains(r.spacing)) else
    { throw Invalid("Use 2–100 layers and a spacing between 2.8 and 10 Å.") }
    if graphite && r.periodic && !layers.isMultiple(of: r.stacking.period)
    { throw Invalid("Periodic \(r.stacking.rawValue) graphite needs a multiple of \(r.stacking.period) layers.") }
    if zigzag && r.periodic && r.length < 2 { throw Invalid("Use at least two repeats for a periodic zigzag ribbon.") }
    try Self.checkSize(2 * rows * r.length * layers)
    let dx = r.bond / 2, dy = sqrt(3.0) * dx
    let nx = r.periodic && !zigzag ? 6 * r.length : 0
    let ny = r.periodic && (!ribbon || zigzag) ? (zigzag ? 2 * r.length : rows) : 0
    periods = Point(Double(nx) * dx, Double(ny) * dy, graphite && r.periodic ? Double(layers) * r.spacing : 0)
    name = graphite ? "\(r.stacking.rawValue) graphite" : (ribbon ? "\(r.edge.rawValue) nanoribbon" : "Graphene")
    for layer in 0..<layers
    {
      try Task.checkCancellation()
      let registry = graphite ? layer % r.stacking.period : 0
      let shift = Point(Double(registry) * r.bond, 0, Double(layer) * r.spacing)
      var patch = Patch(wrap: Key(nx, ny), offsets: [Key(2,0), Key(-1,1), Key(-1,-1)])
      for row in 0..<rows
      {
        for unit in 0..<r.length
        {
          let odd = row % 2
          let a = zigzag ? Key(3 * row + 3, 2 * unit + 1 - odd) : Key(6 * unit + 3 * odd, row)
          let b = zigzag ? Key(3 * row + 2, 2 * unit + odd) : a &+ Key(2,0)
          patch.add(a, Point(Double(a.x) * dx, Double(a.y) * dy, 0) + shift, first: true)
          patch.add(b, Point(Double(b.x) * dx, Double(b.y) * dy, 0) + shift, first: false)
        }
      }
      let label = graphite ? "Layer \(layer + 1) · \(["A","B","C"][registry])" : name
      try append(patch, name: label, recipe: r)
    }
    if ribbon { details = "\(r.width) " + (zigzag ? "zigzag chains" : "dimer lines") }
    if graphite { details = "\(layers) layers" }
  }

  private static func gcd(_ a: Int, _ b: Int) -> Int
  {
    b == 0 ? abs(a) : gcd(b, a % b)
  }

  fileprivate mutating func tubes(_ r: CarbonRecipe) throws
  {
    guard (1...200).contains(r.n), (0...r.n).contains(r.m) else
    { throw Invalid("Use chiral indices with 1 ≤ n ≤ 200 and 0 ≤ m ≤ n.") }
    let walls = r.kind == .tube ? 1 : r.walls
    guard (1...12).contains(walls), r.kind != .multiWall || walls >= 2 else
    { throw Invalid("Use 2–12 concentric walls.") }
    let factor = Self.gcd(r.n, r.m)
    let n0 = r.n / factor, m0 = r.m / factor
    let unitRadius = r.bond * sqrt(3 * Double(n0 * n0 + n0 * m0 + m0 * m0)) / (2 * .pi)
    let radius = unitRadius * Double(factor)
    guard radius >= 1.8 else { throw Invalid("Increase the chiral indices for a diameter of at least 3.6 Å.") }
    // Proportional chiral vectors share exactly the same axial translation.
    let step = max(1, Int((3.4 / unitRadius).rounded()), Int(ceil(2.8 / unitRadius)))
    let divisor = Self.gcd(2 * m0 + n0, 2 * n0 + m0)
    let t1 = (2 * m0 + n0) / divisor, t2 = -(2 * n0 + m0) / divisor
    let axial = r.bond * sqrt(3 * Double(t1 * t1 + t1 * t2 + t2 * t2))
    if r.periodic && r.length == 1 && n0 == m0
    { throw Invalid("Use at least two repeats for a periodic armchair tube.") }
    periods.x = r.periodic ? axial * Double(r.length) : 0
    name = walls == 1 ? "(\(r.n),\(r.m)) nanotube" : "\(walls)-wall nanotube"
    details = String(format: "Ø %.2f Å", radius * 2)
    if walls > 1 { details += String(format: " inner · %.2f Å wall gap", unitRadius * Double(step)) }

    for wall in 0..<walls
    {
      try Task.checkCancellation()
      let multiplier = factor + wall * step
      let n = n0 * multiplier, m = m0 * multiplier
      let d = m * t1 - n * t2
      try Self.checkSize(atoms.count + 2 * d * r.length)
      let circumference = 3 * d
      // Inverse of the [chiral, axial] lattice basis, scaled by 3d so
      // the honeycomb offset (a1 + a2)/3 is integral in both coordinates.
      let u = Key(-3 * t2, 3 * m), v = Key(3 * t1, -3 * n)
      let offset = Key(t1 - t2, m - n)
      var patch = Patch(wrap: Key(circumference, r.periodic ? circumference * r.length : 0),
                        offsets: [offset, offset &- u, offset &- v])
      let rows = Self.gcd(m, t2)
      let wallRadius = unitRadius * Double(multiplier)
      // One representative of every lattice site modulo the two cell vectors.
      for row in 0..<rows
      {
        for col in 0..<(d / rows)
        {
          let origin = u &* col &+ v &* row
          for site in [origin, origin &+ offset]
          {
            let x = Self.mod(site.x, circumference), y = Self.mod(site.y, circumference)
            let angle = Double(x) * 2 * .pi / Double(circumference)
            for unit in 0..<r.length
            {
              let index = y + unit * circumference
              let p = Point(Double(index) * axial / Double(circumference), wallRadius * cos(angle), wallRadius * sin(angle))
              patch.add(Key(x, index), p, first: site == origin)
            }
          }
        }
      }
      try append(patch, name: "Wall \(wall + 1) · (\(n),\(m))", recipe: r)
    }
  }

  /// Construct the icosahedral cages from the faces and edges of an
  /// icosahedron. All distances are scaled to the requested C–C length.
  fileprivate mutating func fullerene(_ r: CarbonRecipe)
  {
    name = "C\(r.cage.rawValue) fullerene"
    groups = [name]
    let phi = (1 + sqrt(5.0)) / 2
    var vertices: [Point] = []
    for a in [-1.0, 1.0]
    {
      for b in [-phi, phi] { vertices += [Point(0,a,b), Point(a,b,0), Point(b,0,a)] }
    }
    var points: [Point] = []
    for (i, a) in vertices.enumerated()
    {
      for j in vertices.indices where j > i && simd_distance(a, vertices[j]) < 2.01
      {
        let b = vertices[j]
        if r.cage == .c60
        {
          // Truncation puts two sites on every original edge.
          points += [(2 * a + b) / 3, (a + 2 * b) / 3]
          continue
        }
        for k in vertices.indices where k > j
        {
          let c = vertices[k]
          guard simd_distance(a,c) < 2.01, simd_distance(b,c) < 2.01 else { continue }
          let center = simd_normalize(a + b + c)
          points.append(center)
          if r.cage == .c80
          {
            // Dual of the four-way triangular subdivision. Choose the
            // corner latitude so pentagon and radial edges have equal length.
            let angle = acos(simd_dot(center, simd_normalize(a)))
            var lo = 0.0, hi = angle
            for _ in 0..<45
            {
              let t = (lo + hi) / 2
              if sin(t) * sin(.pi / 5) < sin((angle - t) / 2) { lo = t }
              else { hi = t }
            }
            for vertex in [a,b,c]
            {
              let axis = simd_normalize(vertex)
              let toward = simd_normalize(center - simd_dot(center, axis) * axis)
              points.append(cos(lo) * axis + sin(lo) * toward)
            }
          }
        }
      }
    }
    let distance = points.dropFirst().map { simd_distance(points[0], $0) }.min()!
    details = String(format: "Ø %.2f Å", 2 * simd_length(points[0]) * r.bond / distance)
    for (i,p) in points.enumerated()
    {
      atoms.append(Atom(element: 6, position: p * (r.bond / distance), group: 0))
      for j in 0..<i where simd_distance(p, points[j]) < distance * 1.001
      { bonds.append(Edge(a: j, b: i)) }
    }
  }

  fileprivate mutating func finish(_ r: CarbonRecipe) throws
  {
    try Self.checkSize(atoms.count)
    var lo = atoms[0].position, hi = lo
    var degrees = Array(repeating: 0, count: atoms.count)
    for edge in bonds { degrees[edge.a] += 1; degrees[edge.b] += 1 }
    for (i, atom) in atoms.enumerated()
    {
      let valid = atom.element == 1 ? degrees[i] == 1 :
        (degrees[i] == 3 || (degrees[i] == 2 && r.hasEdges && !r.hydrogen))
      guard valid, simd_length(atom.position).isFinite else
      { throw Invalid("Could not close the carbon lattice with these dimensions.") }
      lo = simd_min(lo, atom.position)
      hi = simd_max(hi, atom.position)
    }
    previewPositions = atoms.map(\.position)
    if details.isEmpty
    {
      let size = hi - lo
      details = String(format: "%.2f × %.2f Å", periods.x > 0 ? periods.x : size.x, periods.y > 0 ? periods.y : size.y)
    }
    guard r.periodic else
    {
      let center = (lo + hi) / 2
      for i in atoms.indices { atoms[i].position -= center }
      return
    }

    var size = periods
    var origin = Point.zero
    for axis in 0..<3
    {
      if size[axis] == 0
      {
        size[axis] = hi[axis] - lo[axis] + r.gap
        origin[axis] = lo[axis] - r.gap / 2
      }
      else { origin[axis] = -r.bond / 8 }
    }
    cell = SKCell(unitCell: double3x3(diagonal: size))
    for i in atoms.indices { atoms[i].position = fract((atoms[i].position - origin) / size) }
    for i in bonds.indices
    {
      let edge = bonds[i]
      bonds[i].external = abs(atoms[edge.a].position - atoms[edge.b].position).max() > 0.5
    }
  }

  func structure(document: iRASPADocument) -> Structure
  {
    let structure = cell == nil ? Structure.molecule(name: name) : Structure.crystal(name: name)
    if let cell { structure.cell = cell }
    structure.structureMaterialType = SKStructure.MaterialType.carbon.displayName
    let tree = structure.atomTreeController
    let roots = groups.map { label -> SKAtomTreeNode in
      let container = SKAsymmetricAtom(displayName: label, elementId: 6, uniqueForceFieldName: "C",
                                       position: .zero, charge: 0, color: .black, drawRadius: 0,
                                       bondDistanceCriteria: 0, occupancy: 1)
      container.symmetryType = .container
      return SKAtomTreeNode(representedObject: container, groupKind: .custom)
    }
    let elements = PredefinedElements.sharedInstance.elementSet
    let sites: [SKAsymmetricAtom] = atoms.enumerated().map { index, site in
      let element = elements[site.element]
      let symbol = element.chemicalSymbol
      let atom = SKAsymmetricAtom(displayName: "\(symbol)\(index + 1)", elementId: site.element,
                                  uniqueForceFieldName: symbol, position: site.position, charge: 0, color: .black,
                                  drawRadius: structure.drawRadius(elementId: site.element),
                                  bondDistanceCriteria: element.covalentRadius, occupancy: 1)
      atom.fractional = structure.isFractional
      SKAtomTreeNode(representedObject: atom).append(inParent: roots[site.group])
      return atom
    }
    tree.rootNodes = roots
    structure.installBuilderChain(sites: sites, bonds: bonds.map { edge in
      let carbon = atoms[edge.a].element == 6 && atoms[edge.b].element == 6
      return (edge.a, edge.b, carbon ? .partial_double : .single)
    }, document: document)
    structure.drawAtoms = true
    structure.drawBonds = true
    structure.reComputeBoundingBox()
    if cell != nil { structure.recomputeDensityProperties() }
    return structure
  }
}
