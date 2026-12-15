import simd

/// A complete P1 cell. Both atom positions and preview segments are Cartesian (Å).
struct BuilderTopology
{
  let name: String
  let cell: double3x3
  let blocks: [(name: String, atoms: [BuilderAtom])]
  private(set) var edges: [(SIMD3<Double>, SIMD3<Double>)] = []

  /// Periodic edges end at the neighbouring image, not back at its wrapped site.
  func wireframe() -> [(SIMD3<Double>, SIMD3<Double>)]
  {
    return edges
  }

  struct LinkerFrame
  {
    let origin: SIMD3<Double>
    let axes: double3x3
    let span: Double
    var center: SIMD3<Double> { origin + axes[0] * (span * 0.5) }
  }

  /// Identify two opposing carboxylates by their shared carbon, independent of
  /// the block's name, atom order, ports and orientation.
  static func linkerFrame(_ atoms: [BuilderAtom]) -> LinkerFrame?
  {
    let oxygens = atoms.filter { $0.element == 8 }.map { $0.position }
    guard oxygens.count >= 4, atoms.allSatisfy({ simd_length_squared($0.position).isFinite }) else { return nil }

    var ends: [(center: SIMD3<Double>, pair: SIMD3<Double>, outward: SIMD3<Double>)] = []
    for carbon in atoms where carbon.element == 6
    {
      let pair = oxygens.filter { (1.05...1.50).contains(simd_distance($0, carbon.position)) }
      guard pair.count == 2, (1.85...2.55).contains(simd_distance(pair[0], pair[1])) else { continue }
      let center = (pair[0] + pair[1]) * 0.5
      ends.append((center, simd_normalize(pair[1] - pair[0]), center - carbon.position))
    }
    guard ends.count == 2 else { return nil }

    let a = ends[0], b = ends[1]
    let span = simd_distance(a.center, b.center)
    guard span > 3.0, span.isFinite else { return nil }
    let x = (b.center - a.center) / span
    let alignment = simd_dot(a.pair, b.pair)
    guard simd_dot(a.outward, x) < -0.3, simd_dot(b.outward, x) > 0.3,
          abs(simd_dot(a.pair, x)) < 0.2, abs(simd_dot(b.pair, x)) < 0.2,
          abs(alignment) > 0.95 else { return nil }

    // Average the two O–O axes up to sign, then orthogonalize for a rigid placement.
    let z = alignment > 0 ? a.pair + b.pair : a.pair - b.pair
    let y = simd_normalize(simd_cross(z, x))
    return LinkerFrame(origin: a.center, axes: double3x3(columns: (x, y, simd_cross(x, y))), span: span)
  }

  static func supports(_ block: BuilderBlock) -> Bool
  {
    return linkerFrame(block.atoms) != nil
  }

  /// 2 × 2 square net of open Cu₂ paddlewheels. The four bridging COO groups
  /// at each node belong to the linkers; only the Cu pair is added here.
  static func squareLayer(linker: BuilderBlock) -> BuilderTopology
  {
    guard let frame = linkerFrame(linker.atoms) else
    {
      return BuilderTopology(name: "Unsupported linker: \(linker.name)", cell: matrix_identity_double3x3, blocks: [])
    }

    let radial = 1.94  // Cu axis to O–O midpoint; Cu–O ≈ 1.95 Å
    let pitch = frame.span + 2 * radial
    let height = 16.0
    let cell = double3x3(diagonal: SIMD3<Double>(2 * pitch, 2 * pitch, height))
    let up = SIMD3<Double>(0, 0, 1)
    let copper = 1.31 * up
    var nodes: [(String, [BuilderAtom])] = []
    var links: [(String, [BuilderAtom])] = []
    var edges: [(SIMD3<Double>, SIMD3<Double>)] = []

    // Cut the periodic cell between Cu and O so every linker stays whole.
    for i in 0..<2
    {
      for j in 0..<2
      {
        let center = SIMD3<Double>(Double(i) * pitch + radial / 2, Double(j) * pitch + radial / 2, height / 2)
        nodes.append(("Cu₂ paddlewheel", [BuilderAtom(element: 29, position: center + copper),
                                         BuilderAtom(element: 29, position: center - copper)]))
        // Count each edge once, with the O–O axes parallel to the Cu–Cu axis.
        for direction in [SIMD3<Double>(1, 0, 0), SIMD3<Double>(0, 1, 0)]
        {
          let rotation = double3x3(columns: (direction, simd_cross(up, direction), up)) * frame.axes.transpose
          let start = center + radial * direction
          links.append((linker.name, linker.atoms.map { atom in
            BuilderAtom(element: atom.element, position: start + rotation * (atom.position - frame.origin))
          }))
          edges.append((center, center + pitch * direction))
        }
      }
    }
    return BuilderTopology(name: "Cu₂–\(linker.name) square layer", cell: cell, blocks: nodes + links, edges: edges)
  }

  /// Conventional cubic cells with approximate ambient lattice constants.
  static var templates: [BuilderTopology]
  {
    typealias Point = SIMD3<Double>
    func cubic(_ name: String, _ element: Int, _ a: Double, _ sites: [Point]) -> BuilderTopology
    {
      let atoms = sites.map { BuilderAtom(element: element, position: a * $0) }
      return BuilderTopology(name: name, cell: double3x3(diagonal: Point(repeating: a)), blocks: [(name, atoms)])
    }

    let fcc: [Point] = [.zero, Point(0, 0.5, 0.5), Point(0.5, 0, 0.5), Point(0.5, 0.5, 0)]
    let diamond = fcc + fcc.map { $0 + Point(repeating: 0.25) }
    return [cubic("Copper (FCC)", 29, 3.615, fcc),
            cubic("Iron (BCC)", 26, 2.866, [.zero, Point(repeating: 0.5)]),
            cubic("Diamond (C)", 6, 3.567, diamond)]
  }
}
