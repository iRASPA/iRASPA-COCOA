import Foundation
import Metal
import simd
import SimulationKit

// Diagnoses the refinement pass on a periodic channel: how far does it move vertices, and do the large
// displacements concentrate at the unit-cell boundary faces (a periodicity bug), at the open rims (a
// divergence near the filters), or everywhere (an instability)?
//
//   swiftc -O Scripts/probe_well_refinement.swift -F <built products> -Xlinker -rpath -Xlinker <built products> -o /tmp/probe_well_refinement

let sigma: Double = 3.0
let epsilon: Double = 100.0
let cellLength: Double = 20.0
let n: Int = 128
let shellRadius: Double = 7.0
let atomsAround: Int = 14
let atomsAlong: Int = 6

let orthogonal: double3x3 = double3x3([SIMD3<Double>(cellLength, 0, 0),
                                       SIMD3<Double>(0, cellLength, 0),
                                       SIMD3<Double>(0, 0, cellLength)])

guard let device: MTLDevice = MTLCreateSystemDefaultDevice(),
      let commandQueue: MTLCommandQueue = device.makeCommandQueue() else { exit(1) }

var atoms: [SIMD3<Double>] = []
for a in 0..<atomsAlong
{
  let z: Double = (Double(a) + 0.5) / Double(atomsAlong)
  for t in 0..<atomsAround
  {
    let theta: Double = 2.0 * Double.pi * (Double(t) + 0.5 * Double(a % 2)) / Double(atomsAround)
    let cartesian: SIMD3<Double> = SIMD3<Double>(0.5 * cellLength + shellRadius * cos(theta), 0.5 * cellLength + shellRadius * sin(theta), z * cellLength)
    atoms.append(cartesian / cellLength)
  }
}

let parameters: [SIMD2<Double>] = [SIMD2<Double>](repeating: SIMD2<Double>(epsilon, sigma), count: atoms.count)
let framework: SKMetalFramework = SKMetalFramework(device: device, commandQueue: commandQueue, positions: atoms, potentialParameters: parameters, unitCell: orthogonal, numberOfReplicas: SIMD3<Int32>(1, 1, 1))
let field: [Float] = framework.ComputeWellFieldGrid(n, sizeY: n, sizeZ: n, probeParameter: SIMD2<Double>(epsilon, sigma))

let dimensions: SIMD3<Int32> = SIMD3<Int32>(Int32(n), Int32(n), Int32(n))
guard let buffer: MTLBuffer = try? SKMetalWellSurface.constructWellSurfaceVertexBuffer(device: device, commandQueue: commandQueue, field: field, isovalue: 0.0, dimensions: dimensions, onGPU: true), buffer.length > 0 else
{
  print("no surface"); exit(1)
}

let triangles: Int = buffer.length / (3 * 3 * MemoryLayout<SIMD4<Float>>.stride)
let vertexCount: Int = triangles * 3
let vertices = buffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: vertexCount * 3)

var before: [SIMD3<Double>] = []
before.reserveCapacity(vertexCount)
for v in 0..<vertexCount
{
  let p = vertices[3 * v]
  before.append(SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z)))
}

framework.RefineWellSurfaceVertexBuffer(vertexBuffer: buffer, dimensions: dimensions, probeParameter: SIMD2<Double>(epsilon, sigma))

// displacement in Angstrom, split by location
var interior: [Double] = []
var boundary: [Double] = []
var maximum: Double = 0
var maximumPosition: SIMD3<Double> = SIMD3<Double>(0, 0, 0)
for v in 0..<vertexCount
{
  let p = vertices[3 * v]
  let now = SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z))
  let d: Double = simd_length((now - before[v]) * cellLength)
  let f = before[v]
  let nearFace: Bool = f.min() < 0.02 || f.max() > 0.98
  if nearFace { boundary.append(d) } else { interior.append(d) }
  if d > maximum { maximum = d; maximumPosition = f }
}

func report(_ name: String, _ values: [Double])
{
  guard !values.isEmpty else { print("\(name): none"); return }
  let sorted = values.sorted()
  print(String(format: "%@: %d vertices, median %.4f, p99 %.4f, max %.4f Å; over quarter voxel: %d, over half voxel: %d",
               name, sorted.count, sorted[sorted.count/2], sorted[Int(Double(sorted.count) * 0.99)],
               sorted.last!, sorted.filter { $0 > 0.25 * cellLength / Double(n) }.count,
               sorted.filter { $0 > 0.5 * cellLength / Double(n) }.count))
}

print(String(format: "voxel %.4f Å, budget (diagonal) %.4f Å", cellLength / Double(n), 1.7320508 * cellLength / Double(n)))
report("interior", interior)
report("boundary faces", boundary)
print(String(format: "largest displacement %.4f Å at fractional (%.3f, %.3f, %.3f)", maximum, maximumPosition.x, maximumPosition.y, maximumPosition.z))

// triangle shape damage: the longest edge of each triangle before and after
var worstEdgeGrowth: Double = 0
var grownTriangles: Int = 0
for t in 0..<triangles
{
  func edgeLengths(_ points: [SIMD3<Double>]) -> Double
  {
    return max(simd_length((points[0] - points[1]) * cellLength),
               max(simd_length((points[1] - points[2]) * cellLength),
                   simd_length((points[2] - points[0]) * cellLength)))
  }
  let old = [before[3*t], before[3*t+1], before[3*t+2]]
  var new: [SIMD3<Double>] = []
  for v in 0..<3
  {
    let p = vertices[3 * (3*t + v)]
    new.append(SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z)))
  }
  let growth: Double = edgeLengths(new) - edgeLengths(old)
  if growth > worstEdgeGrowth { worstEdgeGrowth = growth }
  if growth > 0.5 * cellLength / Double(n) { grownTriangles += 1 }
}
print(String(format: "worst triangle edge growth %.4f Å; triangles grown by more than half a voxel: %d of %d", worstEdgeGrowth, grownTriangles, triangles))

// connected components: is the junk detached from the main sheets?
struct Key: Hashable { let x: Int32; let y: Int32; let z: Int32 }
var parent: [Int] = Array(0..<triangles)
func findRoot(_ i: Int) -> Int
{
  var r = i; while parent[r] != r { r = parent[r] }
  var w = i; while parent[w] != r { let n = parent[w]; parent[w] = r; w = n }
  return r
}
var seen: [Key: Int] = [:]
for t in 0..<triangles
{
  for v in 0..<3
  {
    let p = vertices[9 * t + 3 * v]
    let k = Key(x: Int32((p.x * 1048576).rounded()), y: Int32((p.y * 1048576).rounded()), z: Int32((p.z * 1048576).rounded()))
    if let o = seen[k] { let a = findRoot(t), b = findRoot(o); if a != b { parent[max(a,b)] = min(a,b) } } else { seen[k] = t }
  }
}
var areas: [Int: Double] = [:]
for t in 0..<triangles
{
  var c: [SIMD3<Double>] = []
  for v in 0..<3
  {
    let p = vertices[9 * t + 3 * v]
    c.append(SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z)) * cellLength)
  }
  areas[findRoot(t), default: 0] += 0.5 * simd_length(simd_cross(c[1] - c[0], c[2] - c[0]))
}
let sortedAreas = areas.values.sorted(by: >)
print("components: \(sortedAreas.count); areas (Å²):", sortedAreas.prefix(8).map { String(format: "%.1f", $0) }.joined(separator: ", "),
      sortedAreas.count > 8 ? String(format: "... smallest %.4f", sortedAreas.last!) : "")

let filtered: MTLBuffer = SKMetalWellSurface.removeDetachedFragments(device: device, buffer: buffer, unitCell: orthogonal)
print("fragment filter: \(triangles) -> \(filtered.length / (9 * MemoryLayout<SIMD4<Float>>.stride)) triangles")
