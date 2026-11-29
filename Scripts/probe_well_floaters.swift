import Foundation
import Metal
import simd
import SimulationKit

// Diagnoses the detached floater triangles the sphere verification found just inside the trim rim of the
// triclinic cell: for every cube in the suspect radius band that would emit triangles, print the corner data
// (U, lambda, alignment, F, validity) so the sign that manufactures the phantom crossing shows itself.
//
//   swiftc -O Scripts/probe_well_floaters.swift -F <built products> -Xlinker -rpath -Xlinker <built products> -o /tmp/probe_well_floaters

let sigma: Double = 3.0
let epsilon: Double = 100.0
let cellLength: Double = 20.0
let n: Int = 128
let rMin: Double = pow(2.0, 1.0/6.0) * sigma
let isovalue: Float = Float(-0.5 * epsilon)
let coherenceFloor: Float = 0.1

let triclinic: double3x3 = double3x3([SIMD3<Double>(cellLength, 0, 0),
                                      SIMD3<Double>(0.35 * cellLength, 0.94 * cellLength, 0),
                                      SIMD3<Double>(0.20 * cellLength, 0.15 * cellLength, 0.90 * cellLength)])

guard let device: MTLDevice = MTLCreateSystemDefaultDevice(),
      let commandQueue: MTLCommandQueue = device.makeCommandQueue() else { exit(1) }

let centreFractional: SIMD3<Double> = SIMD3<Double>(0.5, 0.5, 0.5)
let centre: SIMD3<Double> = triclinic * centreFractional
let parameters: [SIMD2<Double>] = [SIMD2<Double>(epsilon, sigma)]
let framework: SKMetalFramework = SKMetalFramework(device: device, commandQueue: commandQueue, positions: [centreFractional], potentialParameters: parameters, unitCell: triclinic, numberOfReplicas: SIMD3<Int32>(1, 1, 1))
let field: [Float] = framework.ComputeWellFieldGrid(n, sizeY: n, sizeZ: n, probeParameter: SIMD2<Double>(epsilon, sigma))

func pointIndex(_ x: Int, _ y: Int, _ z: Int) -> Int
{
  return ((x % n + n) % n) + n * (((y % n + n) % n) + n * ((z % n + n) % n))
}
func energy(_ i: Int) -> Float { return field[8 * i] }
func gradient(_ i: Int) -> SIMD3<Float> { return SIMD3<Float>(field[8*i+1], field[8*i+2], field[8*i+3]) }
func axis(_ i: Int) -> SIMD3<Float> { return SIMD3<Float>(field[8*i+4], field[8*i+5], field[8*i+6]) }
func curvature(_ i: Int) -> Float { return field[8 * i + 7] }

let cornerOffset: [(Int, Int, Int)] = [
  (0, 0, 0), (1, 0, 0), (1, 0, 1), (0, 0, 1),
  (0, 1, 0), (1, 1, 0), (1, 1, 1), (0, 1, 1)
]
let edgeEnds: [(Int, Int)] = [
  (0, 1), (1, 2), (2, 3), (3, 0),
  (4, 5), (5, 6), (6, 7), (7, 4),
  (0, 4), (1, 5), (2, 6), (3, 7)
]

func radius(_ p: SIMD3<Double>) -> Double
{
  return simd_length(triclinic * (p / Double(n)) - centre)
}

var printed: Int = 0
outer: for z in 0..<n
{
  for y in 0..<n
  {
    for x in 0..<n
    {
      let rCentre: Double = radius(SIMD3<Double>(Double(x), Double(y), Double(z)))
      if rCentre < 2.9 || rCentre > 3.6 { continue }

      var reference: SIMD3<Float> = SIMD3<Float>(0, 0, 0)
      var referenceF: Float = 0
      var referenceCorner: Int = -1
      for c in 0..<8
      {
        let o = cornerOffset[c]
        let i = pointIndex(x + o.0, y + o.1, z + o.2)
        if curvature(i) > 0 { reference = axis(i); referenceF = dot(gradient(i), reference); referenceCorner = c; break }
      }
      if reference == SIMD3<Float>(0, 0, 0) { continue }

      let substitutedSide: Float = referenceF < 0 ? -1 : 1
      var F = [Float](repeating: 0, count: 8)
      var cubeindex = 0
      var lines: [String] = []
      for c in 0..<8
      {
        let o = cornerOffset[c]
        let i = pointIndex(x + o.0, y + o.1, z + o.2)
        let alignment: Float = dot(axis(i), reference)
        let side: Float = alignment < 0 ? -1 : 1
        let valid: Bool = curvature(i) > 0 && abs(alignment) >= coherenceFloor && energy(i) <= isovalue
        F[c] = valid ? dot(gradient(i), side * axis(i)) : substitutedSide * max(length(gradient(i)), 1.0)
        if F[c] > 0 { cubeindex |= (1 << c) }
        let rc: Double = radius(SIMD3<Double>(Double(x + o.0), Double(y + o.1), Double(z + o.2)))
        lines.append(String(format: "    corner %d r %.3f U %10.2f lambda %10.2f align %6.3f F %12.2f %@%@",
                            c, rc, energy(i), curvature(i), alignment, F[c],
                            valid ? "valid" : "SUBST", c == referenceCorner ? " (reference)" : ""))
      }
      if cubeindex == 0 || cubeindex == 255 { continue }

      // only cubes with an edge crossing landing in the floater band
      var floaterCrossing: Bool = false
      for (e0, e1) in edgeEnds
      {
        if (F[e0] > 0) == (F[e1] > 0) { continue }
        let denom = F[e0] - F[e1]
        let u: Double = denom == 0 ? 0.5 : Double(min(max(F[e0] / denom, 0), 1))
        let p0 = cornerOffset[e0]
        let p1 = cornerOffset[e1]
        let p: SIMD3<Double> = SIMD3<Double>(Double(x + p0.0), Double(y + p0.1), Double(z + p0.2))
                             + u * SIMD3<Double>(Double(p1.0 - p0.0), Double(p1.1 - p0.1), Double(p1.2 - p0.2))
        let rCross: Double = radius(p)
        if abs(rCross - rMin) > 0.1 && rCross < 3.3 { floaterCrossing = true }
      }
      if !floaterCrossing { continue }

      print(String(format: "cube (%d,%d,%d) r %.3f cubeindex %d referenceF %.2f", x, y, z, rCentre, cubeindex, referenceF))
      for line in lines { print(line) }
      printed += 1
      if printed >= 8 { break outer }
    }
  }
}
print("\(printed) emitting cubes printed")
