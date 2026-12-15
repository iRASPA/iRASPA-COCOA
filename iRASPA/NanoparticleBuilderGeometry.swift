import Cocoa
import simd
import iRASPAKit
import SymmetryKit

struct NanoparticleRecipe
{
  typealias Point = SIMD3<Double>
  typealias Invalid = CrystalCutSource.Invalid
  enum Shape: String, CaseIterable
  {
    case sphere = "Sphere", ellipsoid = "Ellipsoid", cube = "Cube", cylinder = "Cylinder"
    case faceted = "Faceted", wulff = "Wulff"
    var hasFacets: Bool { self == .faceted || self == .wulff }
  }

  var shape: Shape = .sphere
  var center = Point(repeating: 0.5)  // Fractional coordinates in the source cell
  var dimensions = Point(repeating: 20)  // Full Cartesian dimensions, except the Wulff inradius
  var facets = ""
  var useSymmetry = true
  var oppositeFaces = true
  var cutoff = 3.2
  var minimumCoordination = 0
  var periodic = false
  var gap = 10.0

  struct Plane
  {
    let normal: Point
    let distance: Double
  }

  /// Parse one signed (h k l) and one distance or relative surface energy
  /// per line. A fractional rotation acts on indices by its inverse transpose.
  func planes(in source: CrystalCutSource) throws -> [Plane]
  {
    let rows = facets.split(whereSeparator: \.isNewline)
    guard (1...64).contains(rows.count) else { throw Invalid("Enter 1–64 facet rows.") }
    let reciprocal = source.cell.inverse.transpose
    let operations = useSymmetry ? source.rotations.map { $0.inverse.transpose } : [matrix_identity_double3x3]
    var planes: [Plane] = []
    for (i,row) in rows.enumerated()
    {
      let fields = row.split(whereSeparator: \.isWhitespace)
      guard fields.count == 4, let h = Int(fields[0]), let k = Int(fields[1]), let l = Int(fields[2]),
            [h,k,l].allSatisfy({ (-99...99).contains($0) }), h != 0 || k != 0 || l != 0,
            let value = Double(fields[3].replacingOccurrences(of: ",", with: ".")), value.isFinite, value > 0 else
      { throw Invalid("Row \(i + 1) needs three integer indices (not all zero) and a positive value.") }
      for operation in operations
      {
        let n = simd_normalize(reciprocal * (operation * Point(Double(h),Double(k),Double(l))))
        for normal in oppositeFaces ? [n,-n] : [n]
        {
          if let previous = planes.first(where: { simd_distance_squared($0.normal, normal) < 1e-16 })
          {
            guard abs(previous.distance - value) <= 1e-9 * value else
            { throw Invalid("Equivalent facets have different values. Check row \(i + 1) or disable symmetry.") }
          }
          else { planes.append(Plane(normal: normal, distance: value)) }
        }
      }
      guard planes.count <= 256 else { throw Invalid("Use up to 256 faces after symmetry expansion.") }
    }
    guard let lowest = planes.map(\.distance).min() else { throw Invalid("Enter at least one plane.") }
    if shape == .wulff
    {
      // Wulff distances are proportional to γ. Scaling all energies equally
      // leaves the shape unchanged at the requested inscribed radius.
      planes = planes.map { Plane(normal: $0.normal, distance: dimensions.x * ($0.distance / lowest)) }
    }
    guard planes.allSatisfy({ $0.distance.isFinite && $0.distance > 0 }) else
    { throw Invalid("The facet distances are out of range.") }
    return planes
  }

  func geometry(in source: CrystalCutSource) throws -> NanoparticleGeometry
  {
    guard center.min() >= 0, center.max() <= 1, simd_length(center).isFinite else
    { throw Invalid("Use fractional center coordinates from 0 to 1.") }
    guard (0.1...20).contains(cutoff), (0...128).contains(minimumCoordination) else
    { throw Invalid("Use a neighbor cutoff of 0.1–20 Å and a minimum coordination of 0–128.") }
    guard !periodic || (3...500).contains(gap) else { throw Invalid("Use a vacuum gap of 3–500 Å.") }
    let region = try Region(recipe: self, source: source)
    return try NanoparticleGeometry(recipe: self, source: source, region: region)
  }

  struct Region
  {
    let shape: Shape
    let halfSize: Point
    let planes: [Plane]
    let faces: [[Point]]

    init(recipe: NanoparticleRecipe, source: CrystalCutSource) throws
    {
      shape = recipe.shape
      let d = recipe.dimensions
      if shape.hasFacets
      {
        if shape == .wulff && !(0.1...250).contains(d.x)
        { throw Invalid("Use an inscribed radius of 0.1–250 Å.") }
        planes = try recipe.planes(in: source)
        faces = try Self.polygons(planes)
        halfSize = faces.joined().reduce(Point.zero) { simd_max($0, abs($1)) }
      }
      else
      {
        planes = []
        faces = []
        switch shape
        {
        case .ellipsoid: halfSize = d / 2
        case .cylinder: halfSize = Point(d.x, d.x, d.z) / 2
        default: halfSize = Point(repeating: d.x / 2)
        }
        guard simd_length(halfSize).isFinite, halfSize.min() >= 0.05, halfSize.max() <= 250 else
        { throw Invalid("Use positive dimensions between 0.1 and 500 Å.") }
      }
    }

    func contains(_ point: Point) -> Bool
    {
      if (abs(point) - halfSize).max() > 1e-8 { return false }
      switch shape
      {
      case .cube: return true
      case .cylinder: return point.x * point.x + point.y * point.y <= halfSize.x * halfSize.x + 1e-8
      case .sphere, .ellipsoid: return simd_length_squared(point / halfSize) <= 1 + 1e-9
      case .faceted, .wulff: return planes.allSatisfy { simd_dot(point, $0.normal) <= $0.distance + 1e-8 }
      }
    }

    /// Intersect each face with the other half-spaces. If a surviving
    /// polygon reaches the auxiliary square, the cut is open or too large.
    private static func polygons(_ planes: [Plane]) throws -> [[Point]]
    {
      var result: [[Point]] = []
      let invalid = Invalid("Facets must enclose the center within ±250 Å along all three axes.")
      guard planes.count >= 4 else { throw invalid }
      for (i, face) in planes.enumerated()
      {
        try Task.checkCancellation()
        let n = face.normal, p = n * face.distance
        let reference = abs(n.z) < 0.9 ? Point(0,0,1) : Point(1,0,0)
        let u = simd_normalize(simd_cross(n, reference)) * 500
        let v = simd_cross(n, u)
        var polygon = [p + u + v, p - u + v, p - u - v, p + u - v]
        for (j, other) in planes.enumerated() where j != i
        {
          guard var a = polygon.last else { break }
          var clipped: [Point] = []
          var da = simd_dot(a, other.normal) - other.distance
          for b in polygon
          {
            let db = simd_dot(b, other.normal) - other.distance
            if (da <= 0) != (db <= 0) { clipped.append(a + (da / (da - db)) * (b - a)) }
            if db <= 0 { clipped.append(b) }
            a = b
            da = db
          }
          polygon = clipped
        }
        guard polygon.allSatisfy({ abs($0).max() <= 250.000001 && simd_length($0).isFinite }) else
        { throw invalid }
        if polygon.count < 3 { continue }
        var area = Point.zero
        for j in polygon.indices { area += simd_cross(polygon[j], polygon[(j + 1) % polygon.count]) }
        if simd_length(area) > 1e-8 { result.append(polygon) }
      }
      guard result.count >= 4 else { throw invalid }
      return result
    }
  }
}

struct NanoparticleGeometry
{
  typealias Point = SIMD3<Double>
  typealias Invalid = CrystalCutSource.Invalid
  enum Environment: String, CaseIterable
  {
    case surface = "Surface", interior = "Interior", unclassified = "Unclassified"
  }
  struct Atom
  {
    let source: Int
    let position: Point
    let coordination: Int
    let bulkCoordination: Int
    var environment: Environment
    {
      guard bulkCoordination > 0 else { return .unclassified }
      return coordination < bulkCoordination ? .surface : .interior
    }
  }
  private struct Candidate
  {
    let source: Int
    let position: Point
    let inside: Bool
  }

  let source: CrystalCutSource
  let name: String
  let atoms: [Atom]
  let cell: SKCell?
  let removed: Int
  let faces: [[Point]]
  let surfaceCount: Int
  let histogram: [Int: Int]

  /// Include one neighbor shell outside the requested shape. This gives
  /// each retained site its own bulk reference even in a mixed crystal.
  fileprivate init(recipe: NanoparticleRecipe, source: CrystalCutSource, region: NanoparticleRecipe.Region) throws
  {
    self.source = source
    name = "\(recipe.shape.rawValue) particle"
    // Apply the same tolerance to the shell, spatial bins and pair test.
    // Otherwise rounding at the cutoff can put neighbors two bins apart.
    let cutoff = recipe.cutoff + 1e-8
    let extent = region.halfSize + Point(repeating: cutoff)
    let inverse = source.cell.inverse
    let reach = abs(inverse[0]) * extent.x + abs(inverse[1]) * extent.y + abs(inverse[2]) * extent.z
    // Round the bounds outwards in fractional space for skewed lattices.
    let estimate = ceil(reach * 2 + Point(repeating: 1))
    guard estimate.x * estimate.y * estimate.z * Double(source.sites.count) <= 2_000_000 else
    { throw Invalid("Reduce the dimensions or neighbor cutoff for this lattice.") }

    var cloud: [Candidate] = []
    var interior: [Int] = []
    var bins: [SIMD3<Int>: [Int]] = [:]
    func bin(_ point: Point) -> SIMD3<Int> { SIMD3<Int>(floor(point / cutoff)) }
    for (i,site) in source.sites.enumerated()
    {
      try Task.checkCancellation()
      let offset = site.fractional - recipe.center
      let lo = SIMD3<Int>(ceil(-reach - offset - Point(repeating: 1e-9)))
      let hi = SIMD3<Int>(floor(reach - offset + Point(repeating: 1e-9)))
      guard lo.x <= hi.x, lo.y <= hi.y, lo.z <= hi.z else { continue }
      for a in lo.x...hi.x
      {
        try Task.checkCancellation()
        for b in lo.y...hi.y
        {
          for c in lo.z...hi.z
          {
            let p = source.cell * (offset + Point(Double(a), Double(b), Double(c)))
            if (abs(p) - extent).max() > 1e-8 { continue }
            let inside = region.contains(p)
            if inside { interior.append(cloud.count) }
            guard interior.count <= 12000 && cloud.count < 300000 else
            { throw Invalid("Reduce the particle to 12,000 atoms or fewer and a smaller neighbor shell.") }
            bins[bin(p), default: []].append(cloud.count)
            cloud.append(Candidate(source: i, position: p, inside: inside))
          }
        }
      }
    }
    guard !interior.isEmpty else { throw Invalid("No atoms inside the cut. Increase the size or move the center.") }

    var neighbors = Array(repeating: [Int](), count: cloud.count)
    var bulk = Array(repeating: 0, count: cloud.count)
    var pairs = 0
    for i in interior
    {
      try Task.checkCancellation()
      let key = bin(cloud[i].position)
      for x in -1...1
      {
        for y in -1...1
        {
          for z in -1...1
          {
            guard let nearby = bins[key &+ SIMD3(x,y,z)] else { continue }
            for j in nearby where !cloud[j].inside || j > i
            {
              let d = simd_distance_squared(cloud[i].position, cloud[j].position)
              guard d > 1e-10 && d <= cutoff * cutoff else { continue }
              bulk[i] += 1
              if cloud[j].inside
              {
                bulk[j] += 1
                neighbors[i].append(j)
                neighbors[j].append(i)
              }
              pairs += 1
              if pairs > 2_000_000 { throw Invalid("Reduce the neighbor cutoff for this structure.") }
            }
          }
        }
      }
    }

    // Peel the graph until every remaining atom meets the minimum degree.
    let minimum = recipe.minimumCoordination
    var degree = neighbors.map(\.count)
    var queue = interior.filter { degree[$0] < minimum }
    while let i = queue.popLast()
    {
      degree[i] = -1
      for j in neighbors[i] where degree[j] >= minimum
      {
        degree[j] -= 1
        if degree[j] < minimum { queue.append(j) }
      }
    }
    let retained = interior.filter { degree[$0] >= 0 }
    guard !retained.isEmpty else { throw Invalid("No atoms survive. Reduce minimum coordination or increase the cutoff.") }
    removed = interior.count - retained.count
    var shift = Point.zero
    if recipe.periodic
    {
      let lo = retained.reduce(cloud[retained[0]].position) { simd_min($0, cloud[$1].position) }
      let hi = retained.reduce(lo) { simd_max($0, cloud[$1].position) }
      shift = (lo + hi) / 2
      cell = SKCell(unitCell: double3x3(diagonal: hi - lo + Point(repeating: recipe.gap)))
    }
    else { cell = nil }
    faces = region.faces.map { face in face.map { $0 - shift } }
    atoms = retained.map { i in
      Atom(source: cloud[i].source, position: cloud[i].position - shift,
           coordination: degree[i], bulkCoordination: bulk[i])
    }
    surfaceCount = atoms.filter { $0.environment == .surface }.count
    histogram = atoms.reduce(into: [:]) { $0[$1.coordination, default: 0] += 1 }
  }

  @MainActor func structure(from original: Structure, document: iRASPADocument) throws -> Structure
  {
    // Separate surface and interior by coordination so each class can be
    // selected independently in the Atom Tree after saving and reopening.
    var labels: [String] = []
    var placements: [CrystalCutSource.Placement] = []
    for environment in Environment.allCases
    {
      let groups = Dictionary(grouping: atoms.filter { $0.environment == environment }, by: \.coordination)
      for coordination in groups.keys.sorted()
      {
        labels.append("\(environment.rawValue) · CN \(coordination)")
        for atom in groups[coordination]!
        {
          placements.append(.init(source: atom.source, position: atom.position, group: labels.count - 1, fixed: false))
        }
      }
    }
    return try source.structure(from: original, document: document, name: name, cell: cell,
                                labels: labels, atoms: placements, periodicInPlane: false)
  }
}
