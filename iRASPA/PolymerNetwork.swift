import simd
import SymmetryKit

/// Construct a seed topology from parallel primary chains. Each bridge is
/// a hydrogen-terminated, two-unit secondary vinyl strand.
struct PolymerNetwork: Codable
{
  enum Architecture: String, Codable, CaseIterable
  {
    case branched = "Branched", crossLinked = "Cross-linked"
  }
  var architecture = Architecture.crossLinked
  var chains = 3
  var conversion = 50.0
  var cutoff = 6.0
  var allowLoops = true

  struct Report
  {
    let chains: Int
    let sites: Int
    var links: [(a: Int, b: Int)] = []
    var loops = 0
    var conversion: Double { 200 * Double(links.count) / Double(sites) }
    var components: Int { chains - links.count + loops }
  }

  func validate(_ recipe: PolymerRecipe, monomers: [PolymerRecipe.Monomer]) throws
  {
    guard recipe.first.kind == .vinyl, monomers.contains(where: { $0.remainingSites > 0 }) else
    { throw PolymerRecipe.Invalid("Choose a multifunctional vinyl monomer for branching or cross-linking.") }
    guard recipe.shape == .extended else { throw PolymerRecipe.Invalid("Use extended primary chains.") }
    guard (1...16).contains(chains), chains * recipe.count <= 512,
          chains > 1 || (architecture == .crossLinked && allowLoops) else
    { throw PolymerRecipe.Invalid("Use 1–16 chains and up to 512 total repeats. A single chain requires loops.") }
    guard (0...100).contains(conversion), (1...10).contains(cutoff) else
    { throw PolymerRecipe.Invalid("Use 0–100% pendant conversion and a 1–10 Å cutoff.") }
  }

  private typealias Point = SIMD3<Double>
  private struct Site
  {
    let alpha: Int
    let beta: Int
    let bond: Int
    let chain: Int
    let unit: Int
  }

  // Slide two parallel chains into contact. For each lateral offset the
  // closest permissible separation follows from the hard-sphere contacts
  // in the two facing layers. The same translation tiles the other chains.
  private func spacing(_ primary: PolymerGeometry, sites: [Site], jitter: Double) throws -> Point
  {
    let positions = primary.previewPositions
    let period = primary.cell?.a
    let radii = primary.atoms.map { $0.element == 1 ? 0.62 : 0.96 }
    // Bin the lower layer along the chain axis. Only the same bin and
    // its two neighbors can be within a contact diameter.
    let bins = max(1, Int((period ?? 0) / 2))
    let binWidth = period.map { $0 / Double(bins) } ?? 2
    func bin(_ x: Double) -> Int
    {
      let i = Int(floor(x / binWidth))
      return period == nil ? i : (i % bins + bins) % bins
    }
    var best = Double.infinity
    var shift = Point.zero
    for i in 0..<18
    {
      try Task.checkCancellation()
      let theta = Double(i) * .pi / 9
      let normal = Point(0, cos(theta), sin(theta))
      let projected = positions.map { dot($0, normal) }
      let high = projected.max()!, low = projected.min()!
      let width = high - low
      let upper = sites.max { projected[$0.alpha] < projected[$1.alpha] }!.alpha
      let lower = sites.min { projected[$0.beta] < projected[$1.beta] }!.beta
      let span = projected[upper] - projected[lower]
      let minimumGap = max(width - 2.5, width / 2 + 1)
      if minimumGap - span >= best { continue }
      let top = positions.indices.filter { projected[$0] >= low + minimumGap - 2 }
      let bottom = positions.indices.filter { projected[$0] <= high - minimumGap + 2 }
      let layers = Dictionary(grouping: bottom) { bin(positions[$0].x) }
      let delta = minimumImage(positions[upper] - positions[lower], period)
      for dx in [0.0, -1.6, 1.6, -2.6, 2.6]
      {
        let lateral = delta - normal * span + Point(dx + jitter,0,0)
        var gap = minimumGap
        for a in top
        {
          try Task.checkCancellation()
          let x = positions[a].x - lateral.x
          for offset in -1...1
          {
            guard let nearby = layers[bin(x + Double(offset) * binWidth)] else { continue }
            for b in nearby
            {
              let r = radii[a] + radii[b]
              let height = projected[a] - projected[b]
              if height + r <= gap { continue }
              let v = minimumImage(positions[a] - positions[b] - lateral, period)
              let d2 = length_squared(v - normal * height)
              if d2 < r*r { gap = max(gap, height + sqrt(r*r - d2)) }
            }
          }
        }
        let score = hypot(gap - span, dx + jitter) + 0.03 * abs(lateral.x)
        if score < best
        {
          best = score
          shift = lateral + gap * normal
        }
      }
    }
    return shift
  }

  func build(_ primary: PolymerGeometry, recipe: PolymerRecipe) throws -> PolymerGeometry
  {
    let period = primary.cell?.a
    let units = Array(repeating: primary.monomers, count: chains).flatMap { $0 }
    var model = PolymerGeometry(monomers: units)
    model.extensionTwist = primary.extensionTwist
    var sites: [Site] = []
    var step = Point.zero
    var random = PolymerRecipe.Random(state: recipe.seed)
    var adjacency: [[Int]] = []
    for chain in 0..<chains
    {
      try Task.checkCancellation()
      let offset = model.atoms.count
      let shift = Double(chain) * step
      for (i, atom) in primary.atoms.enumerated()
      {
        model.atoms.append(.init(element: atom.element, position: primary.previewPositions[i] + shift,
                                 unit: chain * recipe.count + atom.unit, backbone: atom.backbone))
      }
      model.tails += primary.tails.map { $0 + offset }
      adjacency += Array(repeating: [], count: primary.atoms.count)
      let start = model.bonds.count
      for edge in primary.bonds
      {
        let a = offset + edge.a, b = offset + edge.b
        model.bonds.append((a, b, edge.type))
        adjacency[a].append(b)
        adjacency[b].append(a)
      }
      for index in start..<model.bonds.count
      {
        let edge = model.bonds[index]
        guard edge.type == .double, model.atoms[edge.a].element == 6, model.atoms[edge.b].element == 6,
              units[model.atoms[edge.a].unit].remainingSites > 0 else { continue }
        func terminal(_ i: Int) -> Bool { adjacency[i].filter { model.atoms[$0].element == 1 }.count == 2 }
        guard terminal(edge.a) != terminal(edge.b) else { continue }
        let (a,b) = terminal(edge.b) ? (edge.a,edge.b) : (edge.b,edge.a)
        sites.append(Site(alpha: a, beta: b, bond: index, chain: chain, unit: model.atoms[a].unit))
      }
      if chain == 0
      {
        guard sites.count == primary.remainingSites, !sites.isEmpty else
        { throw PolymerRecipe.Invalid("Could not identify all terminal vinyl groups.") }
        let jitter = Double(random.next() % 1001) / 1000 - 0.5
        if chains > 1 { step = try spacing(primary, sites: sites, jitter: jitter) }
      }
    }

    var report = Report(chains: chains, sites: sites.count)
    let target = Int((Double(sites.count) * conversion / 200).rounded(.down))
    var components = Array(0..<chains)
    var used = Set<Int>()
    var candidates: [(a: Site, b: Site, score: Double)] = []
    let cycles = architecture == .crossLinked && allowLoops
    if target > 0
    {
      for a in sites
      {
        try Task.checkCancellation()
        for b in sites where a.unit != b.unit && (cycles || a.chain != b.chain)
        {
          let delta = minimumImage(model.atoms[a.alpha].position - model.atoms[b.beta].position, period)
          let d = length(delta)
          if d <= cutoff
          {
            let priority = a.chain == b.chain ? 20.0 : 0
            candidates.append((a, b, priority + d + Double(random.next() % 1000) / 1000))
          }
        }
      }
      candidates.sort { $0.score < $1.score }
    }

    // Join components first. A branch forest cannot acquire cycles.
    for loopPass in [false, true] where !loopPass || cycles
    {
      for (a, b, _) in candidates
      {
        if report.links.count == target { break }
        try Task.checkCancellation()
        if used.contains(a.bond) || used.contains(b.bond) { continue }
        let ca = components[a.chain], cb = components[b.chain]
        guard (ca == cb) == loopPass else { continue }
        guard bridge(a, b, in: &model, adjacency: &adjacency, period: period) else { continue }
        components = components.map { $0 == cb ? ca : $0 }
        if loopPass { report.loops += 1 }
        used.insert(a.bond)
        used.insert(b.bond)
        report.links.append((a.alpha, b.beta))
      }
    }
    model.network = report
    model.previewPositions = model.atoms.map(\.position)
    if let period { model.makePeriodic(repeatLength: period, gap: recipe.clearance) }
    return model
  }

  private func minimumImage(_ delta: Point, _ period: Double?) -> Point
  {
    guard let period else { return delta }
    return delta - Point(period * (delta.x / period).rounded(), 0, 0)
  }

  private struct Constraint
  {
    let a: Int
    let b: Int
    let target: Double
  }

  /// Fit a head-to-tail junction locally. Keep the primary backbones fixed,
  /// preserve existing 1–2 and 1–3 distances and tetrahedralize the four
  /// vinyl carbons. Discard the whole trial if the fit fails.
  private func bridge(_ a: Site, _ b: Site, in model: inout PolymerGeometry,
                      adjacency: inout [[Int]], period: Double?) -> Bool
  {
    let delta = model.atoms[a.alpha].position - model.atoms[b.beta].position
    let image = minimumImage(delta, period)
    guard length(image) <= cutoff, length(image) > 0.1 else { return false }
    let shift = delta - image
    let reactive = [a.alpha, a.beta, b.alpha, b.beta]
    var moving = reactive
    var seen = Set(reactive)
    var frontier = reactive
    for _ in 0..<8
    {
      var next: [Int] = []
      for i in frontier
      {
        for j in adjacency[i] where !model.atoms[j].backbone && model.atoms[i].unit == model.atoms[j].unit
        {
          // Freeze existing junctions and their immediate neighbors.
          let unit = model.atoms[j].unit
          if adjacency[j].contains(where: { k in
            model.atoms[k].unit != unit || (!model.atoms[k].backbone && adjacency[k].contains { model.atoms[$0].unit != unit })
          }) { continue }
          if seen.insert(j).inserted { next.append(j) }
        }
      }
      moving += next
      frontier = next
    }
    var local = moving
    for _ in 0..<2
    {
      let boundary = local.flatMap { adjacency[$0] }
      for j in boundary where seen.insert(j).inserted { local.append(j) }
    }
    let index = Dictionary(uniqueKeysWithValues: local.enumerated().map { ($1,$0) })
    var points = local.map { i in
      model.atoms[i].position + (model.atoms[i].unit == b.unit ? shift : .zero)
    }
    var neighbors = local.map { i in adjacency[i].compactMap { index[$0] } }
    let size = points.count
    let original = points
    neighbors[0].append(3)
    neighbors[3].append(0)
    // Terminate the remaining end of each radical with one hydrogen.
    for i in [1,2]
    {
      let directions = neighbors[i].map { normalize(points[$0] - points[i]) }
      let normal = normalize(cross(directions[0], directions[1]))
      neighbors[i].append(points.count)
      neighbors.append([i])
      points.append(points[i] + 1.09 * normal)
    }
    let movable = points.indices.map { $0 < moving.count || $0 >= size }
    var bonds: [Constraint] = [], angles: [Constraint] = []
    func bondLength(_ i: Int, _ j: Int) -> Double
    {
      if i >= size || j >= size { return 1.09 }
      if i < 4 && j < 4 { return 1.54 }
      return distance(original[i], original[j])
    }
    for i in neighbors.indices
    {
      for (k, j) in neighbors[i].enumerated()
      {
        let r = bondLength(i,j)
        if i < j && (movable[i] || movable[j]) { bonds.append(.init(a: i, b: j, target: r)) }
        for h in neighbors[i].prefix(k) where movable[j] || movable[h]
        {
          let s = bondLength(i,h)
          let d = i < 4 ? sqrt(r*r + s*s + 2*r*s/3) : distance(original[j], original[h])
          angles.append(.init(a: j, b: h, target: d))
        }
      }
    }
    func project(_ constraints: [Constraint], weight: Double)
    {
      for c in constraints
      {
        let v = points[c.b] - points[c.a]
        let factor = movable[c.a] && movable[c.b] ? 0.5 : 1.0
        let correction = v * (weight * factor * (1 - c.target / max(length(v), 1e-8)))
        if movable[c.a] { points[c.a] += correction }
        if movable[c.b] { points[c.b] -= correction }
      }
    }
    // Alternate distance projection with short-contact corrections. Use
    // minimum images for steric checks as well as for the new bond.
    func radius(_ i: Int) -> Double { i >= size || model.atoms[local[i]].element == 1 ? 0.55 : 0.87 }
    let active = points.indices.filter { movable[$0] }
    func clearContacts() -> Bool
    {
      var clear = true
      for i in active
      {
        for j in active where j < i && !neighbors[i].contains(j)
        {
          let v = minimumImage(points[i] - points[j], period)
          let limit = radius(i) + radius(j)
          if length_squared(v) < limit * limit
          {
            clear = false
            let correction = v * (0.5 * ((limit + 0.15) / max(length(v), 1e-8) - 1))
            points[i] += correction
            points[j] -= correction
          }
        }
      }
      var low = points[0], high = points[0]
      for i in active { low = simd_min(low,points[i]); high = simd_max(high,points[i]) }
      let center = (low + high) / 2
      let extent = (high - low) / 2 + Point(repeating: 1.8)
      for (j, atom) in model.atoms.enumerated()
      {
        let v = abs(minimumImage(atom.position - center, period))
        if v.x > extent.x || v.y > extent.y || v.z > extent.z { continue }
        if let k = index[j], movable[k] { continue }
        for i in active
        {
          if let k = index[j], neighbors[i].contains(k) { continue }
          let limit = radius(i) + (atom.element == 1 ? 0.55 : 0.87)
          let d = minimumImage(points[i] - atom.position, period)
          if length_squared(d) < limit * limit
          {
            clear = false
            points[i] += d * ((limit + 0.15) / max(length(d), 1e-8) - 1)
          }
        }
      }
      return clear
    }

    for pass in 0..<6
    {
      if Task.isCancelled { return false }
      for _ in 0..<30
      {
        project(angles, weight: 0.55)
        project(bonds, weight: 1)
      }
      let clear = clearContacts()
      if clear && bonds.allSatisfy({ abs(distance(points[$0.a], points[$0.b]) - $0.target) < 0.025 })
         && angles.allSatisfy({ abs(distance(points[$0.a], points[$0.b]) - $0.target) < 0.12 }) { break }
      if pass == 5 && !clear { return false }
    }
    guard bonds.allSatisfy({ abs(distance(points[$0.a], points[$0.b]) - $0.target) < 0.055 }),
          angles.allSatisfy({ abs(distance(points[$0.a], points[$0.b]) - $0.target) < 0.24 }) else { return false }

    for (i, j) in moving.enumerated()
    {
      model.atoms[j].position = points[i] - (model.atoms[j].unit == b.unit ? shift : .zero)
    }
    model.bonds[a.bond].type = .single
    model.bonds[b.bond].type = .single
    model.bonds.append((a.alpha, b.beta, .single))
    adjacency[a.alpha].append(b.beta)
    adjacency[b.beta].append(a.alpha)
    for (k, parent) in [a.beta,b.alpha].enumerated()
    {
      let i = model.atoms.count
      let p = points[size + k] - (k == 1 ? shift : .zero)
      model.atoms.append(.init(element: 1, position: p, unit: model.atoms[parent].unit, backbone: false))
      model.bonds.append((parent, i, .single))
      adjacency[parent].append(i)
      adjacency.append([parent])
    }
    return true
  }
}
