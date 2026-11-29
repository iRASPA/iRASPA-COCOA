import Foundation
import Metal
import simd
import SimulationKit

// The real MFI framework (van Koningsveld, Pnma expanded to P1): construct the well surface exactly as the
// app does, then answer one question: are the junk pieces inside the channels their own components (the
// fragment filter should have removed them) or connected to the wall sheet (it cannot)?

let cell: double3x3 = double3x3([SIMD3<Double>(20.022, 0, 0),
                                 SIMD3<Double>(0, 19.899, 0),
                                 SIMD3<Double>(0, 0, 13.383)])

let asymmetricSi: [SIMD3<Double>] = [
  SIMD3(0.42238, 0.0565, -0.33598), SIMD3(0.30716, 0.02772, -0.1893), SIMD3(0.27911, 0.06127, 0.0312),
  SIMD3(0.12215, 0.06298, 0.0267), SIMD3(0.07128, 0.02722, -0.18551), SIMD3(0.18641, 0.05896, -0.32818),
  SIMD3(0.42265, -0.1725, -0.32718), SIMD3(0.30778, -0.13016, -0.18548), SIMD3(0.27554, -0.17279, 0.03109),
  SIMD3(0.12058, -0.1731, 0.02979), SIMD3(0.07044, -0.13037, -0.182), SIMD3(0.18706, -0.17327, -0.31933)]
let asymmetricO: [SIMD3<Double>] = [
  SIMD3(0.3726, 0.0534, -0.2442), SIMD3(0.3084, 0.0587, -0.0789), SIMD3(0.2007, 0.0592, 0.0289),
  SIMD3(0.0969, 0.0611, -0.0856), SIMD3(0.1149, 0.0541, -0.2763), SIMD3(0.2435, 0.0553, -0.246),
  SIMD3(0.3742, -0.1561, -0.2372), SIMD3(0.3085, -0.1552, -0.0728), SIMD3(0.198, -0.1554, 0.0288),
  SIMD3(0.091, -0.1614, -0.0777), SIMD3(0.1169, -0.1578, -0.2694), SIMD3(0.2448, -0.1594, -0.2422),
  SIMD3(0.3047, -0.051, -0.1866), SIMD3(0.0768, -0.0519, -0.1769), SIMD3(0.4161, 0.1276, -0.3896),
  SIMD3(0.4086, -0.0017, -0.4136), SIMD3(0.402, -0.1314, -0.4239), SIMD3(0.1886, 0.1298, -0.3836),
  SIMD3(0.194, 0.0007, -0.4082), SIMD3(0.1951, -0.1291, -0.419), SIMD3(-0.0037, 0.0502, -0.208),
  SIMD3(-0.004, -0.1528, -0.2078), SIMD3(0.4192, -0.25, -0.354), SIMD3(0.1884, -0.25, -0.3538),
  SIMD3(0.2883, -0.25, 0.0579), SIMD3(0.1085, -0.25, 0.0611)]

// Pnma (-P 2ac 2n)
let operations: [(SIMD3<Double>) -> SIMD3<Double>] = [
  { p in p },
  { p in SIMD3(-p.x + 0.5, -p.y, p.z + 0.5) },
  { p in SIMD3(-p.x, p.y + 0.5, -p.z) },
  { p in SIMD3(p.x + 0.5, -p.y + 0.5, -p.z + 0.5) },
  { p in SIMD3(-p.x, -p.y, -p.z) },
  { p in SIMD3(p.x + 0.5, p.y, -p.z + 0.5) },
  { p in SIMD3(p.x, -p.y + 0.5, p.z) },
  { p in SIMD3(-p.x + 0.5, p.y + 0.5, p.z + 0.5) }]

func wrap(_ p: SIMD3<Double>) -> SIMD3<Double>
{
  return SIMD3(p.x - floor(p.x), p.y - floor(p.y), p.z - floor(p.z))
}

func expand(_ sites: [SIMD3<Double>]) -> [SIMD3<Double>]
{
  var all: [SIMD3<Double>] = []
  for site in sites
  {
    for op in operations
    {
      let q = wrap(op(site))
      if !all.contains(where: { simd_length(wrap($0 - q + SIMD3(0.5, 0.5, 0.5)) - SIMD3(0.5, 0.5, 0.5)) < 1e-3 })
      {
        all.append(q)
      }
    }
  }
  return all
}

let siliconAtoms = expand(asymmetricSi)
let oxygenAtoms = expand(asymmetricO)
print("MFI expanded: \(siliconAtoms.count) Si, \(oxygenAtoms.count) O")

// TraPPE-zeo-flavor parameters; helium probe as the app default
var positions: [SIMD3<Double>] = siliconAtoms + oxygenAtoms
var parameters: [SIMD2<Double>] = [SIMD2<Double>](repeating: SIMD2<Double>(22.0, 2.30), count: siliconAtoms.count)
                                 + [SIMD2<Double>](repeating: SIMD2<Double>(53.0, 3.30), count: oxygenAtoms.count)
let probeName: String = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "helium"
let probe: SIMD2<Double> = probeName == "nitrogen" ? SIMD2<Double>(36.0, 3.31)
                         : probeName == "methane" ? SIMD2<Double>(158.5, 3.72)
                         : SIMD2<Double>(10.9, 2.64)

guard let device: MTLDevice = MTLCreateSystemDefaultDevice(),
      let commandQueue: MTLCommandQueue = device.makeCommandQueue() else { exit(1) }

let n: Int = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1])! : 128
let isovalue: Double = CommandLine.arguments.count > 3 ? Double(CommandLine.arguments[3])! : 0.0
print("grid \(n), probe \(probeName), iso \(isovalue)")
let dimensions: SIMD3<Int32> = SIMD3<Int32>(Int32(n), Int32(n), Int32(n))
let framework: SKMetalFramework = SKMetalFramework(device: device, commandQueue: commandQueue, positions: positions, potentialParameters: parameters, unitCell: cell, numberOfReplicas: SIMD3<Int32>(2, 2, 2))
let field: [Float] = framework.ComputeWellFieldGrid(n, sizeY: n, sizeZ: n, probeParameter: probe)

guard let buffer: MTLBuffer = try? SKMetalWellSurface.constructWellSurfaceVertexBuffer(device: device, commandQueue: commandQueue, field: field, isovalue: isovalue, dimensions: dimensions, onGPU: true), buffer.length > 0 else
{
  print("no surface"); exit(1)
}

// keep the unrefined positions so the refinement displacement can be measured
let unrefinedCount: Int = buffer.length / MemoryLayout<SIMD4<Float>>.stride
let unrefined: [SIMD4<Float>] = Array(UnsafeBufferPointer(start: buffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: unrefinedCount), count: unrefinedCount))

let trimIso: Float = SKMetalWellSurface.effectiveTrimIsovalue(field: field, isovalue: isovalue, dimensions: dimensions)
framework.RefineWellSurfaceVertexBuffer(vertexBuffer: buffer, probeParameter: probe, isovalue: trimIso)

// displacement statistics: the well floor is never far from contact distance, so large moves are spikes
do
{
  let refined = buffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: unrefinedCount)
  var displacements: [Double] = []
  for v in stride(from: 0, to: unrefinedCount, by: 3)
  {
    let a = unrefined[v], b = refined[v]
    let d = cell * SIMD3<Double>(Double(b.x - a.x), Double(b.y - a.y), Double(b.z - a.z))
    displacements.append(simd_length(d))
  }
  displacements.sort()
  let count = displacements.count
  print(String(format: "refinement displacement: median %.3f, p90 %.3f, p99 %.3f, max %.3f A; > 0.35 A: %d of %d",
               displacements[count/2], displacements[9*count/10], displacements[99*count/100], displacements[count-1],
               displacements.filter { $0 > 0.35 }.count, count))
}

let triangles: Int = buffer.length / (9 * MemoryLayout<SIMD4<Float>>.stride)
let vertices = buffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: triangles * 9)
print("MFI well surface: \(triangles) triangles")

// distance from a fractional point to the nearest atom (minimum image)
func wallDistance(_ f: SIMD3<Double>) -> Double
{
  var best: Double = 1e30
  for a in positions
  {
    var d = f - a
    d.x -= (d.x).rounded(); d.y -= (d.y).rounded(); d.z -= (d.z).rounded()
    best = min(best, simd_length(cell * d))
  }
  return best
}

// components by welded vertices
struct Key: Hashable { let x: Int32; let y: Int32; let z: Int32 }
var parent: [Int] = Array(0..<triangles)
func findRoot(_ i: Int) -> Int
{
  var r = i; while parent[r] != r { r = parent[r] }
  var w = i; while parent[w] != r { let nx = parent[w]; parent[w] = r; w = nx }
  return r
}
// welded PERIODICALLY: a vertex on the face x = 1 is the same point as its twin on x = 0
var seen: [Key: Int] = [:]
for t in 0..<triangles
{
  for v in 0..<3
  {
    let p = vertices[9 * t + 3 * v]
    func q(_ x: Float) -> Int32 { let r = Int32((x * 1048576).rounded()); return r == 1048576 ? 0 : r }
    let k = Key(x: q(p.x), y: q(p.y), z: q(p.z))
    if let o = seen[k] { let a = findRoot(t), b = findRoot(o); if a != b { parent[max(a,b)] = min(a,b) } } else { seen[k] = t }
  }
}
var area: [Int: Double] = [:]
var farVertices: [Int: Int] = [:]     // vertices further than 4.2 A from every atom: mid-channel
var totalVertices: [Int: Int] = [:]
for t in 0..<triangles
{
  var c: [SIMD3<Double>] = []
  let root = findRoot(t)
  for v in 0..<3
  {
    let p = vertices[9 * t + 3 * v]
    let f = SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z))
    c.append(cell * f)
    totalVertices[root, default: 0] += 1
    if wallDistance(f) > 4.2 { farVertices[root, default: 0] += 1 }
  }
  area[root, default: 0] += 0.5 * simd_length(simd_cross(c[1] - c[0], c[2] - c[0]))
}

// energy at the nearest grid point, from the U channel of the well field (three floats per point: U, d, rel)
func gridEnergy(_ f: SIMD3<Double>) -> Float
{
  let i = min(max(Int((f.x * Double(n)).rounded()), 0), n - 1)
  let j = min(max(Int((f.y * Double(n)).rounded()), 0), n - 1)
  let k = min(max(Int((f.z * Double(n)).rounded()), 0), n - 1)
  return field[3 * (i + j * n + k * n * n)]
}

var minimumEnergy: [Int: Float] = [:]
var wallDistanceSum: [Int: Double] = [:]
var centroid: [Int: SIMD3<Double>] = [:]
var axialNormal: [Int: Double] = [:]    // |normal . y-hat|; 1 = diaphragm across a straight channel, 0 = tube wall
var covariance: [Int: double3x3] = [:]
for t in 0..<triangles
{
  let root = findRoot(t)
  for v in 0..<3
  {
    let p = vertices[9 * t + 3 * v]
    let normal = vertices[9 * t + 3 * v + 1]
    let f = SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z))
    minimumEnergy[root] = min(minimumEnergy[root, default: 0], gridEnergy(f))
    wallDistanceSum[root, default: 0] += wallDistance(f)
    centroid[root, default: SIMD3<Double>(0,0,0)] += f
    axialNormal[root, default: 0] += Double(abs(normal.y))
    let nv = SIMD3<Double>(Double(normal.x), Double(normal.y), Double(normal.z))
    covariance[root, default: double3x3(0.0)] += double3x3(columns: (nv.x * nv, nv.y * nv, nv.z * nv))
  }
}

func flatness(_ root: Int) -> Double
{
  guard let c = covariance[root], let n = totalVertices[root], n > 0 else { return 0 }
  var v = SIMD3<Double>(1, 1, 1) / sqrt(3.0)
  for _ in 0..<32 { let w = c * v; let l = simd_length(w); if l < 1e-12 { return 0 }; v = w / l }
  return simd_dot(v, c * v) / Double(n)
}

let ranked = area.sorted { $0.value > $1.value }
print("components: \(ranked.count)")
for (root, a) in ranked.prefix(12)
{
  let far = farVertices[root, default: 0]
  let tot = totalVertices[root, default: 1]
  let c = centroid[root, default: SIMD3<Double>(0,0,0)] / Double(tot)
  print(String(format: "  area %9.2f Å², vertices %8d, mid-channel %5.1f%%, deepest U %9.1f K, wall dist %.2f Å, |n.y| %.2f, flatness %.2f, centroid (%.2f, %.2f, %.2f)",
               a, tot, 100.0 * Double(far) / Double(tot), minimumEnergy[root, default: 0], wallDistanceSum[root, default: 0] / Double(tot), axialNormal[root, default: 0] / Double(tot), flatness(root), c.x, c.y, c.z))
}
let smallArea: Double = ranked.dropFirst(12).reduce(0.0) { $0 + $1.value }
print(String(format: "  remaining %d components, %.2f Å² together", max(ranked.count - 12, 0), smallArea))

// the merged-well filament tube, as the app appends it in well-surface mode
var filamentLength: Int = 0
if let filament: MTLBuffer = try? SKMetalWellSurface.constructWellFilamentVertexBuffer(device: device, commandQueue: commandQueue, field: field, isovalue: isovalue, dimensions: dimensions, unitCell: cell, onGPU: true), filament.length > 0
{
  filamentLength = filament.length
  let filamentTriangles: Int = filament.length / (9 * MemoryLayout<SIMD4<Float>>.stride)
  let fv = filament.contents().bindMemory(to: SIMD4<Float>.self, capacity: filamentTriangles * 9)
  var filamentArea: Double = 0.0
  var wallDistances: [Double] = []
  for t in 0..<filamentTriangles
  {
    var c: [SIMD3<Double>] = []
    for v in 0..<3
    {
      let p = fv[9 * t + 3 * v]
      let f = SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z))
      c.append(cell * f)
      wallDistances.append(wallDistance(f))
    }
    filamentArea += 0.5 * simd_length(simd_cross(c[1] - c[0], c[2] - c[0]))
  }
  wallDistances.sort()
  print(String(format: "filament tube: %d triangles, area %.2f Å², wall distance min %.2f / median %.2f / max %.2f Å",
               filamentTriangles, filamentArea, wallDistances.first ?? 0, wallDistances[wallDistances.count / 2], wallDistances.last ?? 0))

  let dumpPath = "/tmp/mfi_filament_\(probeName)_\(n).bin"
  try? Data(bytes: filament.contents(), count: filament.length).write(to: URL(fileURLWithPath: dumpPath))
  print("filament mesh written to \(dumpPath)")
}
else
{
  print("filament tube: empty")
}

// dump the mesh (9 float4 per triangle) for external visualization
let dumpPath = "/tmp/mfi_mesh_\(probeName)_\(n).bin"
let dumpData = Data(bytes: buffer.contents(), count: buffer.length)
try? dumpData.write(to: URL(fileURLWithPath: dumpPath))
print("mesh written to \(dumpPath)")
