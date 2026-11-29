import Foundation
import Metal
import simd
import SimulationKit

// Numerical verification of the distance-restricted well surface.
//
// The surface is extracted from the zero set of the additively weighted (Apollonius) distance, trimmed by
// the energy, and refined by sliding each vertex along the ray to its nearest atom onto the 1D minimum of
// the analytic energy. For a single atom every one of those steps has a closed-form answer: the refined
// surface must be a sphere of radius exactly r = 2^(1/6) sigma_mix (the Lennard-Jones minimum), whatever
// the cell shape. The checks:
//   - field: U and d at grid points match a CPU evaluation
//   - sphere, cubic cell: refined mean radius within 0.005 A of the LJ minimum, spread under 0.005 A,
//     worst vertex within 0.05 A, normals radial
//   - sphere, triclinic cell: the same tolerances
//
// Two atoms at merging distance: the surface must still be one closed sheet (a peanut), watertight, with
// every refined vertex on a genuine 1D minimum along its nearest-atom ray.

let epsilonAtom: Double = 53.0     // K (an oxygen-like site)
let sigmaAtom: Double = 3.30       // A
let probe: SIMD2<Double> = SIMD2<Double>(10.9, 2.64)   // helium
let sigmaMix: Double = 0.5 * (sigmaAtom + probe.y)
let wellRadius: Double = pow(2.0, 1.0/6.0) * sigmaMix
let epsilonMix: Double = 4.0 * (epsilonAtom * probe.x).squareRoot()

guard let device: MTLDevice = MTLCreateSystemDefaultDevice(),
      let commandQueue: MTLCommandQueue = device.makeCommandQueue() else {
  print("no Metal device"); exit(1)
}

var failures: Int = 0
func check(_ name: String, _ condition: Bool, _ detail: String)
{
  print("\(condition ? "PASS" : "FAIL")  \(name): \(detail)")
  if !condition { failures += 1 }
}

func energyCPU(_ r: Double) -> Double
{
  let s6 = pow(sigmaMix * sigmaMix / (r * r), 3.0)
  return min(epsilonMix * (s6 * s6 - s6), 1.0e7)   // the kernel clamps the core at 1e7 K
}

// ---------------------------------------------------------------------------
// 1. the field grid, cubic cell
// ---------------------------------------------------------------------------
do
{
  let a: Double = 30.0
  let cell = double3x3([SIMD3<Double>(a, 0, 0), SIMD3<Double>(0, a, 0), SIMD3<Double>(0, 0, a)])
  let n: Int = 64
  let framework = SKMetalFramework(device: device, commandQueue: commandQueue, positions: [SIMD3<Double>(0.5, 0.5, 0.5)], potentialParameters: [SIMD2<Double>(epsilonAtom, sigmaAtom)], unitCell: cell, numberOfReplicas: SIMD3<Int32>(1, 1, 1))
  let field: [Float] = framework.ComputeWellFieldGrid(n, sizeY: n, sizeZ: n, probeParameter: probe)
  check("field size", field.count == 3 * n * n * n, "\(field.count) floats for \(n)^3 grid")

  var worstU: Double = 0
  var worstD: Double = 0
  var worstRel: Double = 0
  for _ in 0..<2000
  {
    let i = Int.random(in: 0..<n), j = Int.random(in: 0..<n), k = Int.random(in: 0..<n)
    var f = SIMD3<Double>(Double(i)/Double(n) - 0.5, Double(j)/Double(n) - 0.5, Double(k)/Double(n) - 0.5)
    f.x -= f.x.rounded(); f.y -= f.y.rounded(); f.z -= f.z.rounded()
    let r = simd_length(cell * f)
    guard r > 1.0, r < 12.0 else { continue }
    let index = i + j * n + k * n * n
    worstU = max(worstU, abs(Double(field[3*index]) - energyCPU(r)) / max(abs(energyCPU(r)), 1.0))
    worstD = max(worstD, abs(Double(field[3*index+1]) - (r - wellRadius)))
    // a single atom: the softmin direction is exactly the unit vector toward it, so rel = 1
    worstRel = max(worstRel, abs(Double(field[3*index+2]) - 1.0))
  }
  check("field values", worstU < 1e-3 && worstD < 1e-3 && worstRel < 1e-3, String(format: "relative U error %.2e, d error %.2e A, rel error %.2e", worstU, worstD, worstRel))
}

// ---------------------------------------------------------------------------
// 2 and 3. the sphere, cubic and triclinic
// ---------------------------------------------------------------------------
func sphereCheck(name: String, cell: double3x3)
{
  let n: Int = 128
  let framework = SKMetalFramework(device: device, commandQueue: commandQueue, positions: [SIMD3<Double>(0.5, 0.5, 0.5)], potentialParameters: [SIMD2<Double>(epsilonAtom, sigmaAtom)], unitCell: cell, numberOfReplicas: SIMD3<Int32>(1, 1, 1))
  let field: [Float] = framework.ComputeWellFieldGrid(n, sizeY: n, sizeZ: n, probeParameter: probe)
  let dimensions = SIMD3<Int32>(Int32(n), Int32(n), Int32(n))
  guard let buffer = try? SKMetalWellSurface.constructWellSurfaceVertexBuffer(device: device, commandQueue: commandQueue, field: field, isovalue: 0.0, dimensions: dimensions), buffer.length > 0 else {
    check("\(name) construction", false, "no buffer"); return
  }
  let trimIso: Float = SKMetalWellSurface.effectiveTrimIsovalue(field: field, isovalue: 0.0, dimensions: dimensions)
  framework.RefineWellSurfaceVertexBuffer(vertexBuffer: buffer, probeParameter: probe, isovalue: trimIso)

  let triangles = buffer.length / (9 * MemoryLayout<SIMD4<Float>>.stride)
  let vertices = buffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: triangles * 9)
  // buffer normals are fractional-space gradients; the render shader maps them to Cartesian with the
  // unit-cell normal matrix (inverse transpose), so the test must do the same
  let normalMatrix = cell.inverse.transpose
  var radii: [Double] = []
  var worstAlignment: Double = 1.0
  for v in 0..<(3 * triangles)
  {
    let p = vertices[3*v]
    let nrm = vertices[3*v+1]
    let f = SIMD3<Double>(Double(p.x) - 0.5, Double(p.y) - 0.5, Double(p.z) - 0.5)
    let c = cell * f
    radii.append(simd_length(c))
    let normal = normalMatrix * SIMD3<Double>(Double(nrm.x), Double(nrm.y), Double(nrm.z))
    if simd_length(normal) > 1e-6 && simd_length(c) > 1e-6
    {
      worstAlignment = min(worstAlignment, abs(simd_dot(simd_normalize(normal), simd_normalize(c))))
    }
  }
  let mean = radii.reduce(0, +) / Double(radii.count)
  let spread = (radii.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(radii.count)).squareRoot()
  let worst = radii.map { abs($0 - wellRadius) }.max() ?? 0
  check("\(name) triangles", triangles > 1000, "\(triangles)")
  check("\(name) mean radius", abs(mean - wellRadius) < 0.005, String(format: "%.4f A (LJ minimum %.4f A)", mean, wellRadius))
  check("\(name) spread", spread < 0.005, String(format: "%.4f A", spread))
  check("\(name) worst vertex", worst < 0.05, String(format: "%.4f A from the LJ minimum", worst))
  // marching-cubes gradient normals; interpolation costs a few degrees at worst, more in a skewed cell,
  // the same quality as the regular isosurface
  check("\(name) normals radial", worstAlignment > 0.94, String(format: "worst |n.r| %.4f", worstAlignment))
}

sphereCheck(name: "sphere cubic", cell: double3x3([SIMD3<Double>(30, 0, 0), SIMD3<Double>(0, 30, 0), SIMD3<Double>(0, 0, 30)]))
sphereCheck(name: "sphere triclinic", cell: double3x3([SIMD3<Double>(28, 0, 0), SIMD3<Double>(9, 26, 0), SIMD3<Double>(6, 5, 24)]))

// ---------------------------------------------------------------------------
// 4. two atoms at merging distance: one watertight peanut
// ---------------------------------------------------------------------------
do
{
  let a: Double = 30.0
  let cell = double3x3([SIMD3<Double>(a, 0, 0), SIMD3<Double>(0, a, 0), SIMD3<Double>(0, 0, a)])
  let n: Int = 128
  let separation: Double = 4.0 / a
  let positions = [SIMD3<Double>(0.5 - 0.5 * separation, 0.5, 0.5), SIMD3<Double>(0.5 + 0.5 * separation, 0.5, 0.5)]
  let framework = SKMetalFramework(device: device, commandQueue: commandQueue, positions: positions, potentialParameters: [SIMD2<Double>(epsilonAtom, sigmaAtom), SIMD2<Double>(epsilonAtom, sigmaAtom)], unitCell: cell, numberOfReplicas: SIMD3<Int32>(1, 1, 1))
  let field: [Float] = framework.ComputeWellFieldGrid(n, sizeY: n, sizeZ: n, probeParameter: probe)
  let dimensions = SIMD3<Int32>(Int32(n), Int32(n), Int32(n))
  guard let buffer = try? SKMetalWellSurface.constructWellSurfaceVertexBuffer(device: device, commandQueue: commandQueue, field: field, isovalue: 0.0, dimensions: dimensions), buffer.length > 0 else {
    check("peanut construction", false, "no buffer"); exit(1)
  }

  struct Key: Hashable { let x: Int32; let y: Int32; let z: Int32 }
  func quantize(_ x: Float) -> Int32 { let r = Int32((x * 1048576).rounded()); return r == 1048576 ? 0 : r }

  func meshDiagnostics(_ buffer: MTLBuffer, label: String) -> (components: Int, badEdges: Int, degenerate: Int)
  {
    let triangles = buffer.length / (9 * MemoryLayout<SIMD4<Float>>.stride)
    let vertices = buffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: triangles * 9)
    var parent: [Int] = Array(0..<triangles)
    func findRoot(_ i: Int) -> Int
    {
      var r = i; while parent[r] != r { r = parent[r] }
      var w = i; while parent[w] != r { let nx = parent[w]; parent[w] = r; w = nx }
      return r
    }
    var seen: [Key: Int] = [:]
    var edgeUse: [Key: Int] = [:]   // endpoint-pair midpoints; 2 uses each on a watertight mesh
    var degenerate: Int = 0
    for t in 0..<triangles
    {
      var keys: [Key] = []
      for v in 0..<3
      {
        let p = vertices[9*t + 3*v]
        keys.append(Key(x: quantize(p.x), y: quantize(p.y), z: quantize(p.z)))
      }
      if keys[0] == keys[1] || keys[1] == keys[2] || keys[0] == keys[2] { degenerate += 1; continue }
      for v in 0..<3
      {
        let k = keys[v]
        if let o = seen[k] { let a = findRoot(t), b = findRoot(o); if a != b { parent[max(a, b)] = min(a, b) } } else { seen[k] = t }
        let p = vertices[9*t + 3*v]
        let q = vertices[9*t + 3*((v + 1) % 3)]
        let mid = Key(x: quantize(0.5 * (p.x + q.x)), y: quantize(0.5 * (p.y + q.y)), z: quantize(0.5 * (p.z + q.z)))
        edgeUse[mid, default: 0] += 1
      }
    }
    var roots: Set<Int> = []
    for t in 0..<triangles
    {
      let p = vertices[9*t]
      let k = Key(x: quantize(p.x), y: quantize(p.y), z: quantize(p.z))
      let q = vertices[9*t + 3]
      let k2 = Key(x: quantize(q.x), y: quantize(q.y), z: quantize(q.z))
      let r = vertices[9*t + 6]
      let k3 = Key(x: quantize(r.x), y: quantize(r.y), z: quantize(r.z))
      if k == k2 || k2 == k3 || k == k3 { continue }
      roots.insert(findRoot(t))
    }
    let badEdges = edgeUse.values.filter { $0 != 2 }.count
    print("      [\(label)] \(triangles) triangles, \(degenerate) degenerate, \(roots.count) components, \(badEdges) bad edges of \(edgeUse.count)")
    return (roots.count, badEdges, degenerate)
  }

  let before = meshDiagnostics(buffer, label: "before refinement")

  // remember which vertices are shared before refinement: shared means bitwise equal (distinct vertices a
  // few 1e-5 A apart near creases are legitimately different points and refine along different normals)
  let triangles = buffer.length / (9 * MemoryLayout<SIMD4<Float>>.stride)
  let vertices = buffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: triangles * 9)
  struct BitKey: Hashable { let x: UInt32; let y: UInt32; let z: UInt32 }
  var groupOf: [Int] = Array(repeating: -1, count: 3 * triangles)
  var groupIndexFor: [BitKey: Int] = [:]
  for v in 0..<(3 * triangles)
  {
    let p = vertices[3*v]
    let k = BitKey(x: p.x.bitPattern, y: p.y.bitPattern, z: p.z.bitPattern)
    if let g = groupIndexFor[k] { groupOf[v] = g } else { groupIndexFor[k] = v; groupOf[v] = v }
  }

  let trimIso: Float = SKMetalWellSurface.effectiveTrimIsovalue(field: field, isovalue: 0.0, dimensions: dimensions)
  framework.RefineWellSurfaceVertexBuffer(vertexBuffer: buffer, probeParameter: probe, isovalue: trimIso)
  _ = meshDiagnostics(buffer, label: "after refinement")

  // watertightness of the refinement itself: every vertex that was shared must refine to one point
  var groupPosition: [Int: SIMD3<Float>] = [:]
  var worstSplit: Double = 0
  var worstGroup: Int = -1
  var splitGroups: Set<Int> = []
  for v in 0..<(3 * triangles)
  {
    let p = vertices[3*v]
    let here = SIMD3<Float>(p.x, p.y, p.z)
    if let other = groupPosition[groupOf[v]]
    {
      let d = cell * SIMD3<Double>(Double(here.x - other.x), Double(here.y - other.y), Double(here.z - other.z))
      if simd_length(d) > worstSplit { worstSplit = simd_length(d); worstGroup = groupOf[v] }
      if simd_length(d) > 1e-5 { splitGroups.insert(groupOf[v]) }
    }
    else { groupPosition[groupOf[v]] = here }
  }
  print("      split groups (>1e-5 A): \(splitGroups.count) of \(groupIndexFor.count)")
  if worstGroup >= 0
  {
    var normalSet: Set<BitKey> = []
    for v in 0..<(3 * triangles) where groupOf[v] == worstGroup
    {
      let nrm = vertices[3*v + 1]
      normalSet.insert(BitKey(x: nrm.x.bitPattern, y: nrm.y.bitPattern, z: nrm.z.bitPattern))
    }
    print("      worst group: \(normalSet.count) distinct normals among its copies")
  }

  check("peanut components", before.components == 1, "\(before.components)")
  // The only splits allowed are the marching-cubes corner degeneracy: when the surface passes exactly
  // through a grid corner, several edges emit a vertex at that same position with genuinely different
  // interpolated normals, and the copies refine along different lines. Both lines land on the same smooth
  // sheet, so the split is bounded far below a voxel (and any pixel); a handful of such point-vertices
  // is normal.
  check("peanut watertight", before.badEdges == 0 && worstSplit < 1e-3, String(format: "bad edges before %d, worst shared-vertex split after refinement %.2e A (%d corner-degenerate vertices)", before.badEdges, worstSplit, splitGroups.count))

  // every refined vertex on a genuine 1D minimum along its search line (the stored normal): the derivative
  // of U along it vanishes (finite differences on the analytic energy)
  func energyTwo(_ f: SIMD3<Double>) -> Double
  {
    var u: Double = 0
    for atom in positions
    {
      var d = f - atom
      d.x -= d.x.rounded(); d.y -= d.y.rounded(); d.z -= d.z.rounded()
      let r = max(simd_length(cell * d), 1e-8)
      u += energyCPU(r)
    }
    return u
  }
  // the same softmin direction and reliability gate as the refinement kernel
  func searchDirection(_ f: SIMD3<Double>) -> (direction: SIMD3<Double>, reliability: Double)
  {
    let tau: Double = 0.4
    var nearest: Double = 1e30
    for atom in positions
    {
      var d = f - atom
      d.x -= d.x.rounded(); d.y -= d.y.rounded(); d.z -= d.z.rounded()
      nearest = min(nearest, simd_length(cell * d) - wellRadius)
    }
    var sum = SIMD3<Double>(0, 0, 0)
    var weight: Double = 0
    for atom in positions
    {
      var d = f - atom
      d.x -= d.x.rounded(); d.y -= d.y.rounded(); d.z -= d.z.rounded()
      let c = cell * d
      let r = simd_length(c)
      guard r > 1e-6 else { continue }
      let w = exp(-((r - wellRadius) - nearest) / tau)
      sum += w * (-c / r)
      weight += w
    }
    guard weight > 0, simd_length(sum) > 1e-12 else { return (SIMD3<Double>(0, 0, 1), 0) }
    return (simd_normalize(sum), simd_length(sum) / weight)
  }

  var worstSlope: Double = 0
  var count: Int = 0
  for t in stride(from: 0, to: triangles, by: 7)
  {
    let p = vertices[9*t]
    let f = SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z))
    let (ray, reliability) = searchDirection(f)
    // low-reliability vertices (near the medial ridge) are deliberately left near the contact surface
    guard reliability > 0.6 else { continue }
    let inverse = cell.inverse
    let h: Double = 0.005
    let up = energyTwo(f + inverse * (h * ray))
    let down = energyTwo(f - inverse * (h * ray))
    let here = energyTwo(f)
    // near the trim cap the vertex is legitimately off the floor; skip those
    if here > Double(trimIso) - 0.02 * abs(Double(trimIso)) { continue }
    worstSlope = max(worstSlope, abs(up - down) / (2.0 * h))
    count += 1
  }
  check("peanut on the floor", worstSlope < 2.0, String(format: "worst |dU/ds| %.3f K/A over %d sampled vertices", worstSlope, count))
}

print(failures == 0 ? "\nALL CHECKS PASSED" : "\n\(failures) CHECKS FAILED")
exit(failures == 0 ? 0 : 1)
