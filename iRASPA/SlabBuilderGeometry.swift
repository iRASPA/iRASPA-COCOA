import Cocoa
import simd
import iRASPAKit
import SymmetryKit

struct SlabRecipe
{
  typealias Invalid = CrystalCutSource.Invalid

  enum Size
  {
    case layers(Int)
    case thickness(Double)
  }
  var termination = 0
  var size: Size = .layers(5)
  var repeats = SIMD2<Int>(2, 2)
  var vacuum = 15.0
  var periodic = true
  var symmetric = false
  var frozen = 0
}

/// The first two vectors span the complete integer kernel of (h k l).
/// The third advances by one plane, including its lateral registry shift.
struct SlabCut
{
  typealias Point = SIMD3<Double>
  typealias UV = SIMD2<Double>
  typealias Invalid = SlabRecipe.Invalid

  struct Site
  {
    let source: Int
    let uv: UV
  }
  struct Layer
  {
    let height: Double
    var sites: [Site]
  }
  let source: CrystalCutSource
  let indices: SIMD3<Int>
  let basis: double3x3
  let normal: Point
  let spacing: Double
  let a: Point
  let b: Point
  let registry: UV
  let layers: [Layer]

  private static func bezout(_ a: Int, _ b: Int) -> (g: Int, x: Int, y: Int)
  {
    if b == 0 { return (abs(a), a < 0 ? -1 : 1, 0) }
    let (g,x,y) = bezout(b, a % b)
    return (g, y, x - a / b * y)
  }

  private static func wrap(_ p: UV) -> UV
  {
    let q = fract(p)
    return UV(q.x > 1 - 1e-9 ? 0 : q.x, q.y > 1 - 1e-9 ? 0 : q.y)
  }

  init(source: CrystalCutSource, indices input: SIMD3<Int>) throws
  {
    guard input != .zero, input.min() >= -99, input.max() <= 99 else
    { throw Invalid("Use integers from −99 to 99. At least one Miller index must be nonzero.") }
    self.source = source
    let divisor = Self.bezout(Self.bezout(input.x, input.y).g, input.z).g
    indices = input / divisor
    let h = indices.x, k = indices.y, l = indices.z
    let (g,p,q) = Self.bezout(h,k)
    var u: Point, v: Point, w: Point
    if g == 0
    {
      u = Point(1,0,0)
      v = Point(0,Double(l),0)
      w = Point(0,0,Double(l))
    }
    else
    {
      let (_,r,s) = Self.bezout(g,l)
      u = Point(Double(k / g), Double(-h / g), 0)
      v = Point(Double(p * l), Double(q * l), Double(-g))
      w = Point(Double(p * r), Double(q * r), Double(s))
    }

    // Gauss reduction in the actual Cartesian metric. Swap and negate
    // together to preserve the direction of the outward normal.
    let cell = source.cell
    for _ in 0..<64
    {
      if simd_length_squared(cell * v) < simd_length_squared(cell * u) { (u,v) = (v,-u) }
      let projection = simd_dot(cell * u, cell * v) / simd_length_squared(cell * u)
      if abs(projection) <= 0.5 + 1e-12 { break }
      v -= projection.rounded() * u
    }
    let reciprocal = cell.inverse.transpose * Point(indices)
    normal = simd_normalize(reciprocal)
    spacing = 1 / simd_length(reciprocal)
    let x = simd_normalize(cell * u)
    let y = simd_cross(normal, x)
    a = Point(simd_length(cell * u),0,0)
    b = Point(simd_dot(cell * v, x), simd_dot(cell * v, y), 0)
    let plane = double3x3(columns: (a, b, Point(0,0,1)))
    let lateral = plane.inverse * Point(simd_dot(cell * w, x), simd_dot(cell * w, y), 0)
    w -= lateral.x.rounded() * u + lateral.y.rounded() * v
    basis = double3x3(columns: (u,v,w))
    registry = UV(lateral.x - lateral.x.rounded(), lateral.y - lateral.y.rounded())
    guard spacing.isFinite, spacing > 1e-5, b.y > 0, abs(basis.determinant - 1) < 1e-6 else
    { throw Invalid("Could not resolve this surface cell.") }

    let inverse = basis.inverse
    var ordered: [(height: Double, site: Site)] = []
    for (i, atom) in source.sites.enumerated()
    {
      let point = inverse * atom.fractional
      let phase = point.z - floor(point.z)
      let z = (1 - phase) * spacing < 1e-5 ? phase - 1 : phase
      let uv = Self.wrap(UV(point.x, point.y) + z * registry)
      ordered.append((z * spacing, Site(source: i, uv: uv)))
    }
    ordered.sort { $0.height < $1.height }
    var planes: [Layer] = []
    for entry in ordered
    {
      if let last = planes.last, entry.height - last.height < 1e-5
      { planes[planes.count - 1].sites.append(entry.site) }
      else { planes.append(Layer(height: entry.height, sites: [entry.site])) }
    }
    layers = planes
  }

  var title: String { "(\(indices.x) \(indices.y) \(indices.z))" }

  func terminationLabel(_ i: Int) -> String
  {
    let elements = PredefinedElements.sharedInstance.elementSet
    let species = Set(layers[i].sites.map { source.sites[$0.source].element }).sorted()
    let label = species.map { elements[$0].chemicalSymbol }.joined(separator: "·")
    return String(format: "%d   %@   %.3f Å", i + 1, label, layers[i].height)
  }

  private func height(_ i: Int) -> Double
  {
    layers[i % layers.count].height + Double(i / layers.count) * spacing
  }

  private func layer(_ i: Int) -> Layer
  {
    let shift = Double(i / layers.count) * registry
    return Layer(height: height(i), sites: layers[i % layers.count].sites.map {
      Site(source: $0.source, uv: Self.wrap($0.uv + shift))
    })
  }

  private struct Match: Hashable
  {
    let element: Int
    let occupancy: Double
    let charge: Double
    let uv: SIMD2<Int>
  }

  /// A mirror perpendicular to the normal or a center of inversion must
  /// map every site to the same chemical species on the opposite layer.
  /// For a finite cut choose a center that avoids splitting boundary pairs.
  private func symmetricOrigin(_ stack: [Layer], periodic: Bool) throws -> UV?
  {
    let bottom = stack[0], top = stack[stack.count - 1]
    let middle = bottom.height + top.height
    for (a,b) in zip(stack, stack.reversed())
    {
      guard a.sites.count == b.sites.count, abs(a.height + b.height - middle) < 1e-5 else { return nil }
    }
    func key(_ site: Site, at position: UV) -> Match
    {
      let atom = source.sites[site.source]
      let uv = SIMD2<Int>(round(Self.wrap(position) * 1e7)) % 10_000_000
      return Match(element: atom.element, occupancy: atom.occupancy, charge: atom.charge, uv: uv)
    }
    let references = stack.map { layer in
      layer.sites.reduce(into: [Match: Int]()) { counts, site in
        counts[key(site, at: site.uv), default: 0] += 1
      }
    }
    func matches(_ transform: (UV) -> UV) -> Bool
    {
      for (i, layer) in stack.prefix((stack.count + 1) / 2).enumerated()
      {
        var counts = references[stack.count - 1 - i]
        for site in layer.sites
        {
          let target = key(site, at: transform(site.uv))
          guard let n = counts[target], n > 0 else { return false }
          counts[target] = n - 1
        }
      }
      return true
    }
    if matches({ $0 }) { return .zero }
    let anchor = bottom.sites[0]
    for opposite in top.sites where source.sites[opposite.source].element == source.sites[anchor.source].element
    {
      try Task.checkCancellation()
      let sum = anchor.uv + opposite.uv
      guard matches({ sum - $0 }) else { continue }
      if periodic { return .zero }
      for dx in [0.0, 0.5]
      {
        for dy in [0.0, 0.5]
        {
          let origin = 0.5 * sum + UV(dx,dy)
          if stack.allSatisfy({ layer in layer.sites.allSatisfy {
            let p = Self.wrap($0.uv - origin)
            return p.min() > 1e-8 && p.max() < 1 - 1e-8
          } }) { return origin }
        }
      }
    }
    return nil
  }

  func geometry(_ recipe: SlabRecipe) throws -> SlabGeometry
  {
    let first = recipe.termination
    guard layers.indices.contains(first) else { throw Invalid("Select a bottom termination.") }
    guard recipe.repeats.min() > 0, recipe.repeats.max() <= 100 else
    { throw Invalid("Use 1–100 repeats in each surface direction.") }
    guard !recipe.periodic || (3...500).contains(recipe.vacuum) else
    { throw Invalid("Enter 3–500 Å of vacuum.") }
    let limit = 512
    var required = 1
    switch recipe.size
    {
    case .layers(let count): required = count
    case .thickness(let minimum):
      guard minimum.isFinite, minimum > 0 else { throw Invalid("Enter a positive minimum thickness.") }
      while required <= limit && height(first + required - 1) - height(first) + 1e-8 < minimum
      { required += 1 }
    }
    guard (1...limit).contains(required) else { throw Invalid("Use 1–\(limit) atomic layers.") }
    let copies = recipe.repeats.x * recipe.repeats.y
    var stack: [Layer] = []
    var origin = UV.zero
    var count = 0
    // At most one extra bulk period is needed to try every top termination.
    let maximum = recipe.symmetric ? min(limit, required + layers.count - 1) : required
    for n in 1...maximum
    {
      try Task.checkCancellation()
      let i = first + n - 1
      count += layers[i % layers.count].sites.count * copies
      guard count <= 12000 else { throw Invalid("Reduce the slab size to stay within 12,000 atoms.") }
      stack.append(layer(i))
      guard n >= required else { continue }
      if recipe.symmetric
      {
        if let center = try symmetricOrigin(stack, periodic: recipe.periodic) { origin = center; break }
        if n == maximum { throw Invalid("No matching symmetric faces. Change the termination or use a bulk cut.") }
      }
    }
    guard (0...stack.count).contains(recipe.frozen) else
    { throw Invalid("Freeze between 0 and \(stack.count) bottom layers.") }
    let thickness = stack.last!.height - height(first)
    let size = thickness + (recipe.periodic ? recipe.vacuum : 0)
    let u = a * Double(recipe.repeats.x), v = b * Double(recipe.repeats.y)
    let cell = recipe.periodic ? SKCell(unitCell: double3x3(columns: (u,v,Point(0,0,size)))) : nil
    if let cell, !CrystalGeometry.canRebuildBonds(in: cell)
    { throw Invalid("The surface cell is too large or too narrow for bond detection.") }
    var sites: [SlabGeometry.Atom] = []
    for (index, plane) in stack.enumerated()
    {
      try Task.checkCancellation()
      let z = plane.height - height(first) - thickness / 2
      for i in 0..<recipe.repeats.x
      {
        for j in 0..<recipe.repeats.y
        {
          for site in plane.sites
          {
            let xy = Self.wrap(site.uv - origin) + UV(Double(i),Double(j))
            let point = a * xy.x + b * xy.y - (u + v) / 2 + Point(0,0,z)
            sites.append(.init(source: site.source, position: point, layer: index))
          }
        }
      }
    }
    if cell == nil
    {
      // The nonperiodic bond search uses an axis-aligned grid, which may
      // be much larger than the corresponding oblique surface cell.
      var lo = sites[0].position, hi = lo
      for site in sites { lo = simd_min(lo, site.position); hi = simd_max(hi, site.position) }
      let box = SKCell(unitCell: double3x3(diagonal: hi - lo + Point(repeating: 0.25)))
      guard CrystalGeometry.canRebuildBonds(in: box) else
      { throw Invalid("Reduce the finite slab dimensions for bond detection.") }
    }
    return SlabGeometry(source: source, name: "\(title) slab", cell: cell, atoms: sites,
                        thickness: thickness, layerCount: stack.count, frozen: recipe.frozen)
  }
}

struct SlabGeometry
{
  struct Atom
  {
    let source: Int
    let position: SIMD3<Double>    // Cartesian, relative to the center of the slab
    let layer: Int
  }
  let source: CrystalCutSource
  let name: String
  let cell: SKCell?
  let atoms: [Atom]
  let thickness: Double
  let layerCount: Int
  let frozen: Int

  var netCharge: Double
  {
    atoms.reduce(0.0) { total, atom in
      let site = source.sites[atom.source]
      return total + site.charge * site.occupancy
    }
  }

  @MainActor func structure(from original: Structure, document: iRASPADocument) throws -> Structure
  {
    let labels = (0..<layerCount).map { "Layer \($0 + 1)" + ($0 < frozen ? " · fixed" : "") }
    let sites = atoms.map { CrystalCutSource.Placement(source: $0.source, position: $0.position,
                                                       group: $0.layer, fixed: $0.layer < frozen) }
    return try source.structure(from: original, document: document, name: name, cell: cell,
                                labels: labels, atoms: sites, periodicInPlane: true)
  }
}
