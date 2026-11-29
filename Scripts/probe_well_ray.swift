import Foundation
import Metal
import simd
import SimulationKit
import SymmetryKit

// Follows single rays out from the wall and looks at the energy along them, which is the thing the walk actually
// sees. The question it answers: when a ray has more than one minimum in reach, are the extra ones real wells or
// wiggles of the trilinear interpolation --- and how much of a rise separates a wiggle from the descent it
// interrupts. That rise is the threshold a noise-proof walk needs: a minimum is only accepted once the energy has
// climbed more than the threshold above it, so anything shallower is walked straight through.
//
//   /tmp/probe_well_ray <cif> <iso> [helium|nitrogen]

let lennardJones: [String: SIMD2<Double>] = [
  "Si": SIMD2<Double>(202.294, 3.826),
  "O": SIMD2<Double>(30.190, 3.118),
  "Al": SIMD2<Double>(254.087, 4.008),
]
let probes: [String: SIMD2<Double>] = [
  "helium": SIMD2<Double>(10.9, 2.64),
  "nitrogen": SIMD2<Double>(36.0, 3.31),
]

let arguments: [String] = CommandLine.arguments
guard arguments.count >= 3 else
{
  print("usage: probe_well_ray <cif> <iso> [helium|nitrogen]")
  exit(1)
}
let url: URL = URL(fileURLWithPath: arguments[1])
let isoValue: Double = Double(arguments[2]) ?? 0.0
let probeName: String = arguments.count > 3 ? arguments[3] : "helium"
let probe: SIMD2<Double> = probes[probeName]!

let parser: SKCIFParser = try SKCIFParser(displayName: url.deletingPathExtension().lastPathComponent,
                                          data: try Data(contentsOf: url),
                                          onlyAsymmetricUnit: false, asMolecule: false, asProtein: false)
try parser.startParsing()
let parsed = parser.scene[0][0]
guard let skCell = parsed.cell else { exit(1) }

var positions: [SIMD3<Double>] = []
var parameters: [SIMD2<Double>] = []
for atom in parsed.atoms
{
  let element: String = PredefinedElements.sharedInstance.elementSet[atom.elementIdentifier].chemicalSymbol
  guard let potential = lennardJones[element] else { continue }
  positions.append(atom.position)
  parameters.append(potential)
}

guard let device: MTLDevice = MTLCreateSystemDefaultDevice(),
      let commandQueue: MTLCommandQueue = device.makeCommandQueue() else { exit(1) }

let n: Int = 128
let dimensions: SIMD3<Int32> = SIMD3<Int32>(Int32(n), Int32(n), Int32(n))
let unitCell: double3x3 = skCell.unitCell
let inverseCell: double3x3 = unitCell.inverse

let framework: SKMetalFramework = SKMetalFramework(device: device, commandQueue: commandQueue,
                                                   positions: positions, potentialParameters: parameters,
                                                   unitCell: unitCell, numberOfReplicas: skCell.numberOfReplicas(forCutoff: 12.0))
let field: [Float] = framework.ComputeEnergyGrid(n, sizeY: n, sizeZ: n, probeParameter: probe)

// --- the same sampling the kernel does -----------------------------------------------------------------------

func nodeValue(_ i: Int, _ j: Int, _ k: Int) -> Double
{
  let a: Int = ((i % n) + n) % n
  let b: Int = ((j % n) + n) % n
  let c: Int = ((k % n) + n) % n
  return Double(field[(c * n + b) * n + a])
}

func nodeGradient(_ i: Int, _ j: Int, _ k: Int) -> SIMD3<Double>
{
  return SIMD3<Double>(0.5 * (nodeValue(i + 1, j, k) - nodeValue(i - 1, j, k)),
                       0.5 * (nodeValue(i, j + 1, k) - nodeValue(i, j - 1, k)),
                       0.5 * (nodeValue(i, j, k + 1) - nodeValue(i, j, k - 1)))
}

func trilinear<T>(_ fractional: SIMD3<Double>, _ at: (Int, Int, Int) -> T, _ scale: (Double, T) -> T, _ add: (T, T) -> T, _ zero: T) -> T
{
  let along: SIMD3<Double> = fractional * Double(n)
  let floored: SIMD3<Double> = along.rounded(.down)
  let base: SIMD3<Int> = SIMD3<Int>(Int(floored.x), Int(floored.y), Int(floored.z))
  let f: SIMD3<Double> = along - floored

  var result: T = zero
  for corner in 0..<8
  {
    let weight: Double = ((corner & 1) != 0 ? f.x : 1 - f.x) * ((corner & 2) != 0 ? f.y : 1 - f.y) * ((corner & 4) != 0 ? f.z : 1 - f.z)
    result = add(result, scale(weight, at(base.x + (corner & 1), base.y + ((corner >> 1) & 1), base.z + ((corner >> 2) & 1))))
  }
  return result
}

func fieldValue(_ fractional: SIMD3<Double>) -> Double
{
  return trilinear(fractional, { nodeValue($0, $1, $2) }, { $0 * $1 }, { $0 + $1 }, 0.0)
}

func fieldGradient(_ fractional: SIMD3<Double>) -> SIMD3<Double>
{
  return trilinear(fractional, { nodeGradient($0, $1, $2) }, { $0 * $1 }, { $0 + $1 }, SIMD3<Double>(0, 0, 0))
}

func cartesianGradient(_ fractional: SIMD3<Double>) -> SIMD3<Double>
{
  return inverseCell.transpose * (fieldGradient(fractional) * Double(n))
}

// --- rays ------------------------------------------------------------------------------------------------------

guard let well = try SKMetalWellSurface.constructWellSurfaceVertexBuffer(device: device, commandQueue: commandQueue, data: field, isovalue: isoValue, dimensions: dimensions, unitCell: unitCell) else { exit(1) }
let triangles: Int = well.length / (3 * 3 * MemoryLayout<SIMD4<Float>>.stride)
let vertices: UnsafeMutablePointer<SIMD4<Float>> = well.contents().assumingMemoryBound(to: SIMD4<Float>.self)

let census = SKMetalWellSurface.census(of: well)
print("\(url.lastPathComponent), iso \(isoValue) K, \(probeName): \(census.description)")

// The rays are taken where the trouble is: at the wall corners of the rejected triangles, whose first vertex
// still holds the wall position, plus a sample of drawn ones for contrast.
struct Minimum
{
  var t: Double
  var energy: Double
  var backrise: Double   // how far the energy climbs after this minimum before it next drops below it, if it does
  var isLast: Bool       // nothing deeper follows within reach, so this is the well the walk should end in
}

func minima(start: SIMD3<Double>, normal: SIMD3<Double>, reach: Double) -> [Minimum]
{
  let dt: Double = 0.005
  var result: [Minimum] = []
  var previous: Double = fieldValue(inverseCell * start)
  var slopeWasNegative: Bool = false

  var t: Double = dt
  while t <= reach
  {
    let energy: Double = fieldValue(inverseCell * (start + normal * t))
    if energy > previous && slopeWasNegative
    {
      result.append(Minimum(t: t - dt, energy: previous, backrise: 0, isLast: true))
    }
    slopeWasNegative = energy < previous
    previous = energy
    t += dt
  }

  // The rise after each minimum, up to the point the energy next falls below it. Left at the largest rise seen
  // within reach when it never comes back down, in which case the minimum is the last one.
  for index in 0..<result.count
  {
    var highest: Double = result[index].energy
    var t: Double = result[index].t + dt
    while t <= reach
    {
      let energy: Double = fieldValue(inverseCell * (start + normal * t))
      highest = max(highest, energy)
      if energy < result[index].energy
      {
        result[index].isLast = false
        break
      }
      t += dt
    }
    result[index].backrise = highest - result[index].energy
  }
  return result
}

var falseRises: [Double] = []
var trueRises: [Double] = []
var multiRootRays: Int = 0
var raysExamined: Int = 0
var printed: Int = 0

for triangle in 0..<triangles
{
  let reason: Int = Int(vertices[triangle * 9 + 2].x)
  guard reason == 2 || reason == 3 || triangle % 97 == 0 else { continue }

  let stored: SIMD4<Float> = vertices[triangle * 9]
  let fractional: SIMD3<Double> = SIMD3<Double>(Double(stored.x), Double(stored.y), Double(stored.z))

  // Only rejected triangles still hold the wall position in their first corner; a drawn one has moved on, but
  // its well position serves as a start for looking at the landscape just as well.
  let start: SIMD3<Double> = unitCell * fractional
  let gradient: SIMD3<Double> = cartesianGradient(fractional)
  let magnitude: Double = simd_length(gradient)
  guard magnitude > 0, magnitude.isFinite else { continue }
  let normal: SIMD3<Double> = -gradient / magnitude

  let found: [Minimum] = minima(start: start, normal: normal, reach: 2.5)
  raysExamined += 1
  if found.count > 1 { multiRootRays += 1 }

  for minimum in found
  {
    if minimum.isLast { trueRises.append(minimum.backrise) }
    else { falseRises.append(minimum.backrise) }
  }

  if found.count > 1 && printed < 6 && (reason == 2 || reason == 3)
  {
    let list: String = found.map { String(format: "t=%.2f E=%.1f rise=%.2f%@", $0.t, $0.energy, $0.backrise, $0.isLast ? " (last)" : "") }.joined(separator: ", ")
    print(String(format: "  ray from %@ triangle at (%.2f, %.2f, %.2f): %@", reason == 2 ? "folded" : "stretched",
                 fractional.x, fractional.y, fractional.z, list))
    printed += 1
  }

  if raysExamined >= 4000 { break }
}

func percentiles(_ values: [Double]) -> String
{
  guard !values.isEmpty else { return "none" }
  let sorted: [Double] = values.sorted()
  let pick: (Double) -> Double = { sorted[min(Int($0 * Double(sorted.count)), sorted.count - 1)] }
  return String(format: "p50 %.3f, p90 %.3f, p99 %.3f, max %.1f K (%d)", pick(0.5), pick(0.9), pick(0.99), sorted.last!, sorted.count)
}

print("  rays examined \(raysExamined), with more than one minimum in reach: \(multiRootRays)")
print("  rise after a minimum that is NOT the last (a wiggle the walk should pass through): \(percentiles(falseRises))")
print("  rise after the last minimum (the wall of the well it should settle in):            \(percentiles(trueRises))")
