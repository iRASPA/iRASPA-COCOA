import Cocoa
import simd
import iRASPAKit
import SymmetryKit

private extension SlabCut
{
  var plane: simd_double2x2 { simd_double2x2(columns: (UV(a.x,a.y), UV(b.x,b.y))) }
}

struct InterfaceMatch
{
  typealias UV = SIMD2<Double>
  typealias Matrix = simd_double2x2
  typealias Invalid = CrystalCutSource.Invalid
  let substrate: Matrix   // Integer supercell columns in each surface basis
  let film: Matrix
  let common: Matrix      // Cartesian columns after straining both surfaces
  let angle: Double       // Degrees from the two oriented slab frames
  let mismatch: Double
  let substrateStrain: Double
  let filmStrain: Double

  struct Search
  {
    enum Constraint: Int
    {
      case fixedSubstrate, shared, fixedFilm
      var substrateShare: Double
      {
        switch self
        {
        case .fixedSubstrate: return 0
        case .shared: return 0.5
        case .fixedFilm: return 1
        }
      }
    }
    var maxCells = 25
    var angle = 0.0
    var tolerance = 0.5
    var mismatch = 0.05
    var strain = 0.05
    var constraint = Constraint.fixedSubstrate

    private func rotation(_ radians: Double) -> Matrix
    {
      let x = cos(radians), y = sin(radians)
      return Matrix(columns: (UV(x,y), UV(-y,x)))
    }

    /// Gauss reduction with orientation-preserving column operations.
    private func reduce(_ transform: Matrix, in lattice: Matrix) -> Matrix
    {
      var u = transform[0], v = transform[1]
      for _ in 0..<64
      {
        if simd_length_squared(lattice * v) < simd_length_squared(lattice * u) { (u,v) = (v,-u) }
        let projection = simd_dot(lattice * u, lattice * v) / simd_length_squared(lattice * u)
        if abs(projection) <= 0.5 + 1e-12 { break }
        v -= projection.rounded() * u
      }
      return Matrix(columns: (u,v))
    }

    func best(substrate: SlabCut, film: SlabCut) throws -> InterfaceMatch
    {
      try matches(substrate: substrate, film: film, firstOnly: true)[0]
    }

    func matches(substrate: SlabCut, film: SlabCut, firstOnly: Bool = false) throws -> [InterfaceMatch]
    {
      var results: [InterfaceMatch] = []
      guard (1...64).contains(maxCells), (0...0.2).contains(mismatch), (0...0.2).contains(strain) else
      { throw Invalid("Use 1–64 cells per side and 0–20% mismatch and strain.") }
      guard (-360...360).contains(angle), (0...180).contains(tolerance) else
      { throw Invalid("Use a twist of ±360° and an angular tolerance of 0–180°.") }
      let a = substrate.plane, b = film.plane
      let target = angle * .pi / 180
      let window = tolerance * .pi / 180
      let inverse = b.inverse
      let rowNorms = UV(simd_length(inverse.transpose[0]), simd_length(inverse.transpose[1]))
      let share = constraint.substrateShare
      let epsilon = 1e-9
      var remaining = 4_000_000
      let expensive = Invalid("Search too broad. Reduce the angle tolerance, mismatch or cell limit.")

      // For F = A B⁻¹, the singular values lie in [1-m,1+m]. A matching
      // film vector is therefore in a disk about the inverse-rotated vector.
      // Bound the disk in film lattice coordinates, including angular freedom.
      func candidates(for vector: UV) throws -> [UV]
      {
        let length = simd_length(vector)
        let center = inverse * (rotation(-target) * vector)
        let radius = length * (mismatch / (1 - mismatch) + 2 * sin(window / 2))
        let span = rowNorms * radius + UV(repeating: epsilon)
        let lo = ceil(center - span), hi = floor(center + span)
        if lo.x > hi.x || lo.y > hi.y { return [] }
        let count = (hi.x - lo.x + 1) * (hi.y - lo.y + 1)
        guard count <= Double(remaining) else { throw expensive }
        remaining -= Int(count)
        var vectors: [UV] = []
        for i in Int(lo.x)...Int(hi.x)
        {
          try Task.checkCancellation()
          for j in Int(lo.y)...Int(hi.y)
          {
            let v = UV(Double(i),Double(j))
            let size = simd_length(b * v)
            if size > 0 && abs(length / size - 1) <= mismatch + epsilon { vectors.append(v) }
          }
        }
        return vectors
      }

      // Each index-n substrate sublattice occurs once in Hermite normal form.
      // Retain the best match per area, minimizing mismatch and
      // angular error within that area.
      for n in 1...maxCells
      {
        let ratio = a.determinant * Double(n) / b.determinant
        let minCount = max(1, ceil(ratio / pow(1 + mismatch, 2) - epsilon))
        let maxCount = min(Double(maxCells), floor(ratio / pow(1 - mismatch, 2) + epsilon))
        if minCount > maxCount { continue }
        var best: InterfaceMatch?
        var bestError = Double.infinity
        for d in 1...n where n % d == 0
        {
          for offset in 0..<d
          {
            try Task.checkCancellation()
            let h = Matrix(columns: (UV(Double(d),0), UV(Double(offset),Double(n / d))))
            let ma = reduce(h, in: a)
            let left = a * ma
            let first = try candidates(for: left[0])
            if first.isEmpty { continue }
            let second = try candidates(for: left[1])
            remaining -= first.count * second.count
            guard remaining >= 0 else { throw expensive }
            for u in first
            {
              try Task.checkCancellation()
              for v in second
              {
                let mb = Matrix(columns: (u,v))
                guard mb.determinant >= minCount, mb.determinant <= maxCount else { continue }
                let right = b * mb
                let f = left * right.inverse
                // In 2D the polar angle and both principal stretches follow
                // directly from the conformal and anticonformal parts of F.
                let x = f[0].x + f[1].y, y = f[0].y - f[1].x
                let theta = atan2(y,x)
                let error = abs((theta - target).remainder(dividingBy: 2 * .pi))
                guard error <= window + epsilon else { continue }
                let mean = hypot(x,y) / 2
                let delta = hypot(f[0].x - f[1].y, f[0].y + f[1].x) / 2
                let low = mean - delta, high = mean + delta
                let misfit = max(abs(low - 1), abs(high - 1))
                let strainA = share * max(abs(1 / low - 1), abs(1 / high - 1))
                let strainB = (1 - share) * misfit
                guard misfit <= mismatch + epsilon, max(strainA, strainB) <= strain + epsilon else { continue }
                if let best, misfit > best.mismatch + epsilon ||
                   (abs(misfit - best.mismatch) <= epsilon && error >= bestError - epsilon) { continue }
                let common = left * (1 - share) + (rotation(theta) * right) * share
                let reduced = reduce(matrix_identity_double2x2, in: common)
                let basis = common * reduced
                let align = rotation(-atan2(basis[0].y, basis[0].x))
                best = InterfaceMatch(substrate: ma * reduced, film: mb * reduced, common: align * basis,
                  angle: theta * 180 / .pi, mismatch: misfit, substrateStrain: strainA, filmStrain: strainB)
                bestError = error
              }
            }
          }
        }
        if let best
        {
          results.append(best)
          if firstOnly { break }
        }
      }
      if !results.isEmpty { return results }
      throw Invalid("No match. Increase the cell limit or tolerances, or change the twist or surfaces.")
    }
  }

  /// Representatives of Z² / M Z². The vertical period is the gcd of
  /// the bottom row, and the horizontal period is the index divided by it.
  static func translations(_ matrix: Matrix) -> [UV]
  {
    var a = abs(Int(matrix[0].y)), b = abs(Int(matrix[1].y))
    while b != 0 { (a,b) = (b, a % b) }
    var result: [UV] = []
    for i in 0..<(Int(matrix.determinant.rounded()) / a)
    {
      for j in 0..<a { result.append(UV(Double(i), Double(j))) }
    }
    return result
  }
}

struct InterfaceRecipe
{
  typealias UV = SIMD2<Double>
  typealias Point = SIMD3<Double>
  typealias Invalid = CrystalCutSource.Invalid
  var search = InterfaceMatch.Search()
  var substrateTop = 0
  var filmBottom = 0
  var substrateLayers = 4
  var filmLayers = 3
  var shift = UV.zero  // Fractional in the matched cell
  var gap = 2.5
  var repeats = 1
  var vacuum: Double? = 15  // nil joins the last film to the next substrate
  var cutoff = 1.0
  var removeOverlaps = false

  func candidates(substrate: SlabCut, film: SlabCut) throws -> [InterfaceCandidate]
  {
    guard (1...512).contains(substrateLayers), (1...512).contains(filmLayers), (1...64).contains(repeats),
          substrate.layers.indices.contains(substrateTop), film.layers.indices.contains(filmBottom) else
    { throw Invalid("Choose valid layer and repeat counts.") }
    var lower = 0, upper = 0
    for i in 0..<substrateLayers
    {
      let n = substrate.layers.count
      lower += substrate.layers[(substrateTop + n - i % n) % n].sites.count
    }
    for i in 0..<filmLayers { upper += film.layers[(filmBottom + i) % film.layers.count].sites.count }
    return try search.matches(substrate: substrate, film: film).compactMap { match in
      let a = lower * Int(match.substrate.determinant.rounded())
      let b = upper * Int(match.film.determinant.rounded())
      let total = (a + b) * repeats
      return total <= 12000 ? InterfaceCandidate(match: match, atoms: total) : nil
    }
  }

  func geometry(substrate: SlabCut, film: SlabCut, chosen: InterfaceMatch? = nil) throws -> InterfaceGeometry
  {
    guard (1...512).contains(substrateLayers), (1...512).contains(filmLayers),
          substrate.layers.indices.contains(substrateTop), film.layers.indices.contains(filmBottom) else
    { throw Invalid("Choose both contact planes and 1–512 atomic layers per material.") }
    guard (1...64).contains(repeats), (0...100).contains(gap), (0.1...5).contains(cutoff),
          abs(shift).max() <= 100, simd_length(shift).isFinite else
    { throw Invalid("Use 1–64 pairs, a 0–100 Å gap, shifts within ±100 and a 0.1–5 Å cutoff.") }
    if let vacuum, !(max(3,cutoff)...500).contains(vacuum)
    { throw Invalid("Vacuum must be 3–500 Å and at least the overlap cutoff.") }
    let match = try chosen ?? search.best(substrate: substrate, film: film)
    // SlabCut numbers planes from the bottom. Expose the chosen termination
    // on the top of A and the bottom of B without reflecting either crystal.
    let count = substrate.layers.count
    let start = (substrateTop + count - (substrateLayers - 1) % count) % count
    func slab(_ cut: SlabCut, _ first: Int, _ layers: Int) throws -> SlabGeometry
    {
      try cut.geometry(SlabRecipe(termination: first, size: .layers(layers), repeats: SIMD2(1,1), periodic: false))
    }
    let lower = try slab(substrate, start, substrateLayers)
    let upper = try slab(film, filmBottom, filmLayers)
    let na = lower.atoms.count * Int(match.substrate.determinant.rounded())
    let nb = upper.atoms.count * Int(match.film.determinant.rounded())
    guard (na + nb) * repeats <= 12000 else { throw Invalid("Reduce the stack to 12,000 atoms or fewer.") }
    let period = lower.thickness + upper.thickness + 2 * gap
    guard repeats == 1 || period >= 0.1 else { throw Invalid("Increase the gap to separate repeated pairs.") }
    let height = period * Double(repeats) - gap + (vacuum ?? gap)
    let u = match.common[0], v = match.common[1]
    let cell = SKCell(unitCell: double3x3(columns: (Point(u.x,u.y,0), Point(v.x,v.y,0), Point(0,0,height))))
    guard CrystalGeometry.canRebuildBonds(in: cell) else { throw Invalid("Cell too narrow or large. Adjust the gap or layer count.") }
    var atoms: [InterfaceGeometry.Atom] = []
    var labels: [String] = []
    func append(_ slab: SlabGeometry, transform: simd_double2x2, bottom: Double, isFilm: Bool) throws
    {
      let basis = isFilm ? film.plane : substrate.plane
      let offsets = InterfaceMatch.translations(transform)
      let inverse = transform.inverse, planeInverse = basis.inverse
      let firstGroup = labels.count
      let material = isFilm ? "Film" : "Substrate"
      let pair = repeats > 1 ? "Pair \(firstGroup / (substrateLayers + filmLayers) + 1) · " : ""
      for layer in 1...slab.layerCount { labels.append("\(pair)\(material) · Layer \(layer)") }
      for atom in slab.atoms
      {
        try Task.checkCancellation()
        let p = atom.position
        let primitive = planeInverse * UV(p.x,p.y) + UV(repeating: 0.5)
        for offset in offsets
        {
          let uv = fract(inverse * (primitive + offset) + (isFilm ? shift : .zero))
          let wrapped = UV(uv.x > 1 - 1e-9 ? 0 : uv.x, uv.y > 1 - 1e-9 ? 0 : uv.y)
          let xy = match.common * (wrapped - UV(repeating: 0.5))
          let z = bottom + p.z + slab.thickness / 2
          let position = Point(xy.x,xy.y,vacuum == nil && z >= height / 2 - 1e-10 ? -height / 2 : z)
          atoms.append(.init(source: atom.source, isFilm: isFilm, group: firstGroup + atom.layer,
                             position: position, uv: wrapped))
        }
      }
    }
    for i in 0..<repeats
    {
      let z = -height / 2 + (vacuum ?? gap) / 2 + Double(i) * period
      try append(lower, transform: match.substrate, bottom: z, isFilm: false)
      try append(upper, transform: match.film, bottom: z + lower.thickness + gap, isFilm: true)
    }
    let contacts = try clashes(in: atoms, cell: cell, plane: match.common)
    let removed = removeOverlaps ? contacts.count : 0
    if removed > 0
    {
      atoms = atoms.enumerated().compactMap { contacts.contains($0.offset) ? nil : $0.element }
      guard Set(atoms.map(\.group)).count == labels.count else
      { throw Invalid("Removal would erase an entire layer. Increase the gap or adjust the shift.") }
    }
    return InterfaceGeometry(substrate: substrate.source, film: film.source,
      name: "\(substrate.title) / \(film.title) interface", match: match, cell: cell, periodic: vacuum == nil,
      atoms: atoms, labels: labels, overlaps: removeOverlaps ? [] : contacts, removed: removed)
  }

  /// Bin by perpendicular widths. For a Gauss-reduced planar basis the
  /// closest image is among the nine cells around the rounded displacement.
  private func clashes(in atoms: [InterfaceGeometry.Atom], cell: SKCell,
                       plane: simd_double2x2) throws -> Set<Int>
  {
    if gap >= cutoff { return [] }
    let width = cell.perpendicularWidths
    let nx = max(1, Int(width.x / cutoff)), ny = max(1, Int(width.y / cutoff))
    let height = cell.unitCell[2].z
    let nz = max(1, Int(height / cutoff))
    typealias Key = SIMD3<Int>
    func bin(_ atom: InterfaceGeometry.Atom) -> Key
    {
      Key(min(nx - 1, Int(atom.uv.x * Double(nx))), min(ny - 1, Int(atom.uv.y * Double(ny))),
          min(nz - 1, max(0, Int((atom.position.z / height + 0.5) * Double(nz)))))
    }
    func nearby(_ key: Int, _ count: Int) -> [Int]
    {
      if count < 3 { return Array(0..<count) }
      return [(key + count - 1) % count, key, (key + 1) % count]
    }
    var bins: [Key: [Int]] = [:]
    for i in atoms.indices where !atoms[i].isFilm { bins[bin(atoms[i]), default: []].append(i) }
    var result = Set<Int>()
    nextFilm: for i in atoms.indices where atoms[i].isFilm
    {
      try Task.checkCancellation()
      let key = bin(atoms[i])
      for x in nearby(key.x, nx)
      {
        for y in nearby(key.y, ny)
        {
          for z in nearby(key.z, nz)
          {
            guard let candidates = bins[Key(x,y,z)] else { continue }
            for j in candidates
            {
              var dz = abs(atoms[i].position.z - atoms[j].position.z)
              if vacuum == nil { dz = min(dz, height - dz) }
              if dz >= cutoff { continue }
              let diff = atoms[i].uv - atoms[j].uv
              let delta = diff - round(diff)
              for a in -1...1
              {
                for b in -1...1
                {
                  let xy = plane * (delta + UV(Double(a),Double(b)))
                  if simd_length_squared(xy) + dz * dz < cutoff * cutoff - 1e-10
                  {
                    result.insert(i)
                    continue nextFilm
                  }
                }
              }
            }
          }
        }
      }
    }
    return result
  }
}

struct InterfaceGeometry
{
  struct Atom
  {
    let source: Int
    let isFilm: Bool
    let group: Int
    let position: SIMD3<Double>
    let uv: SIMD2<Double>
  }
  let substrate: CrystalCutSource
  let film: CrystalCutSource
  let name: String
  let match: InterfaceMatch
  let cell: SKCell
  let periodic: Bool
  let atoms: [Atom]
  let labels: [String]
  let overlaps: Set<Int>
  let removed: Int

  @MainActor func structure(substrate original: Structure, film other: Structure,
                            document: iRASPADocument) throws -> Structure
  {
    guard overlaps.isEmpty else { throw CrystalCutSource.Invalid("Resolve the overlapping film atoms first.") }
    let placements = atoms.map { atom in
      CrystalCutSource.Placement(source: atom.source + (atom.isFilm ? substrate.sites.count : 0),
        position: atom.position, group: atom.group, fixed: false)
    }
    return try substrate.structure(from: original, document: document, name: name, cell: cell,
      labels: labels, atoms: placements, boundary: periodic ? .periodic : .slab, second: (film, other))
  }
}
