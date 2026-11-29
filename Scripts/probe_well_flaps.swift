import Foundation
import simd

// For wall vertices versus 'flap' (seam) vertices of the MFI helium well surface, measure the distance s*
// along e1 to the U = 0 crossing, normalized by the local quadratic yardstick sqrt(-2 U / lambda1).
// A wall's repulsive rise is stiffer than quadratic (ratio < 1); a seam grazes a wall obliquely (ratio > 1).
// Reads the mesh dump written by probe_well_mfi (9 float4 per triangle, fractional positions).

let cell = double3x3([SIMD3<Double>(20.022, 0, 0), SIMD3<Double>(0, 19.899, 0), SIMD3<Double>(0, 0, 13.383)])

// ---- atoms: same expansion as probe_well_mfi ----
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

let operations: [(SIMD3<Double>) -> SIMD3<Double>] = [
  { p in p },
  { p in SIMD3(-p.x + 0.5, -p.y, p.z + 0.5) },
  { p in SIMD3(-p.x, p.y + 0.5, -p.z) },
  { p in SIMD3(p.x + 0.5, -p.y + 0.5, -p.z + 0.5) },
  { p in SIMD3(-p.x, -p.y, -p.z) },
  { p in SIMD3(p.x + 0.5, p.y, -p.z + 0.5) },
  { p in SIMD3(p.x, -p.y + 0.5, p.z) },
  { p in SIMD3(-p.x + 0.5, p.y + 0.5, p.z + 0.5) }]

func wrap(_ p: SIMD3<Double>) -> SIMD3<Double> { SIMD3(p.x - floor(p.x), p.y - floor(p.y), p.z - floor(p.z)) }
func expand(_ sites: [SIMD3<Double>]) -> [SIMD3<Double>]
{
  var all: [SIMD3<Double>] = []
  for site in sites
  {
    for op in operations
    {
      let q = wrap(op(site))
      if !all.contains(where: { simd_length(wrap($0 - q + SIMD3(0.5, 0.5, 0.5)) - SIMD3(0.5, 0.5, 0.5)) < 1e-3 }) { all.append(q) }
    }
  }
  return all
}

let siliconAtoms = expand(asymmetricSi)
let oxygenAtoms = expand(asymmetricO)
let positions: [SIMD3<Double>] = siliconAtoms + oxygenAtoms
let probeName: String = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "helium"
let probe: SIMD2<Double> = probeName == "nitrogen" ? SIMD2<Double>(36.0, 3.31) : SIMD2<Double>(10.9, 2.64)
var epsilons: [Double] = []
var sigmas: [Double] = []
for i in 0..<positions.count
{
  let raw: SIMD2<Double> = i < siliconAtoms.count ? SIMD2<Double>(22.0, 2.30) : SIMD2<Double>(53.0, 3.30)
  epsilons.append(4.0 * (raw.x * probe.x).squareRoot())
  sigmas.append(0.5 * (raw.y + probe.y))
}

// analytic U, gradient, Hessian at a fractional point (orthorhombic cell, minimum image over 2x2x2 replicas is
// equivalent to minimum image over the unit cell here since the cell exceeds twice the cutoff after replication)
func evaluate(_ f: SIMD3<Double>) -> (u: Double, g: SIMD3<Double>, h: double3x3)
{
  var u: Double = 0
  var g = SIMD3<Double>(0, 0, 0)
  var h = double3x3(0.0)
  for (index, a) in positions.enumerated()
  {
    var d = f - a
    d.x -= d.x.rounded(); d.y -= d.y.rounded(); d.z -= d.z.rounded()
    let dr = cell * d
    let rr = max(simd_length_squared(dr), 1e-8)
    if rr > 144.0 { continue }
    let s2 = sigmas[index] * sigmas[index] / rr
    let s6 = s2 * s2 * s2
    let a12 = s6 * s6
    u += epsilons[index] * (a12 - s6)
    let c1 = epsilons[index] * (6.0 * s6 - 12.0 * a12) / rr
    let c2 = epsilons[index] * (168.0 * a12 - 48.0 * s6) / (rr * rr)
    g += c1 * dr
    let outer = double3x3(columns: (dr.x * dr, dr.y * dr, dr.z * dr))
    h += c2 * outer + double3x3(c1)
  }
  return (u, g, h)
}

// all three eigenvalues (descending) and the leading eigenvector, by the trigonometric closed form,
// the same construction as wellLargestEigenvector in ComputeEnergyGrid.metal
func eigenDecomposition(_ h: double3x3) -> (SIMD3<Double>, SIMD3<Double>)
{
  let diagonal = SIMD3<Double>(h[0][0], h[1][1], h[2][2])
  let offDiagonal = SIMD3<Double>(h[1][0], h[2][0], h[2][1])   // xy, xz, yz
  let p1 = simd_dot(offDiagonal, offDiagonal)
  let q = (diagonal.x + diagonal.y + diagonal.z) / 3.0
  let centered = diagonal - q
  let p2 = simd_dot(centered, centered) + 2.0 * p1
  let p = (max(p2 / 6.0, 0.0)).squareRoot()
  if p < 1e-12 * max(1.0, abs(q)) { return (SIMD3<Double>(q, q, q), SIMD3<Double>(1, 0, 0)) }
  let b = centered / p
  let o = offDiagonal / p
  let determinant = b.x * (b.y * b.z - o.z * o.z) - o.x * (o.x * b.z - o.z * o.y) + o.y * (o.x * o.z - b.y * o.y)
  let phi = acos(min(max(0.5 * determinant, -1.0), 1.0)) / 3.0
  let lambda1 = q + 2.0 * p * cos(phi)
  let lambda3 = q + 2.0 * p * cos(phi + 2.0 * Double.pi / 3.0)
  let lambda2 = 3.0 * q - lambda1 - lambda3
  let column0 = SIMD3<Double>(diagonal.x - lambda1, offDiagonal.x, offDiagonal.y)
  let column1 = SIMD3<Double>(offDiagonal.x, diagonal.y - lambda1, offDiagonal.z)
  let column2 = SIMD3<Double>(offDiagonal.y, offDiagonal.z, diagonal.z - lambda1)
  let candidates = [simd_cross(column0, column1), simd_cross(column0, column2), simd_cross(column1, column2)]
  var axis = candidates[0]
  for c in candidates where simd_length_squared(c) > simd_length_squared(axis) { axis = c }
  let length = simd_length(axis)
  return (SIMD3<Double>(lambda1, lambda2, lambda3), length > 1e-24 ? axis / length : SIMD3<Double>(1, 0, 0))
}

func largestEigen(_ h: double3x3) -> (Double, SIMD3<Double>)
{
  let (values, axis) = eigenDecomposition(h)
  return (values.x, axis)
}

func smallestEigen(_ h: double3x3) -> Double
{
  return eigenDecomposition(h).0.z
}

// distance along +-e1 (Cartesian, angstrom) to the first U > 0, fine-sampled; -1 when none within 3 A
func crossingDistance(_ f: SIMD3<Double>, _ e1: SIMD3<Double>) -> Double
{
  let inverse = cell.inverse
  var best: Double = -1
  for direction in [-1.0, 1.0]
  {
    var s: Double = 0.05
    while s <= 3.0
    {
      let p = f + inverse * (direction * s * e1)
      if evaluate(p).u > 0 { if best < 0 || s < best { best = s }; break }
      s += 0.05
    }
  }
  return best
}

// how far U falls below the point's own energy along either direction of e1, before repulsion, within 2 A:
// zero for a wall floor (the line only climbs), positive when a deeper well shadows the point
func shadowDrop(_ f: SIMD3<Double>, _ e1: SIMD3<Double>, _ u0: Double) -> Double
{
  let inverse = cell.inverse
  var worst: Double = 0
  for direction in [-1.0, 1.0]
  {
    var s: Double = 0.1
    while s <= 2.0
    {
      let u = evaluate(f + inverse * (direction * s * e1)).u
      if u > 0 { break }
      worst = max(worst, u0 - u)
      s += 0.1
    }
  }
  return worst
}

// the monotone-climb wall test: along one of +-e1, U must rise into repulsion (U > 0) within `reach`
// without ever falling more than `budget` below its running peak. A genuine wall floor climbs cleanly;
// a fence membrane at a channel bend dips through the open pore of the next segment first.
func wallMonotone(_ f: SIMD3<Double>, _ e1: SIMD3<Double>, _ u0: Double, reach: Double = 3.0, budgetFraction: Double = 0.02) -> Bool
{
  let inverse = cell.inverse
  let budget = budgetFraction * abs(u0) + 1.0
  for direction in [-1.0, 1.0]
  {
    var peak = u0
    var qualified = false
    var s: Double = 0.1
    while s <= reach
    {
      let u = evaluate(f + inverse * (direction * s * e1)).u
      if u > 0 { qualified = true; break }
      if u < peak - budget { break }
      peak = max(peak, u)
      s += 0.1
    }
    if qualified { return true }
  }
  return false
}

// thickness of the repulsive wall behind the point: along the first of +-e1 that reaches U > 0 within 3 A,
// the length of the contiguous U > 0 run (capped at 6 A). A massive framework wall is thick; the nose of
// rock at a channel mouth, with the intersection pore on its far side, is thin. -1 when no wall is reached.
func wallThickness(_ f: SIMD3<Double>, _ e1: SIMD3<Double>) -> Double
{
  let inverse = cell.inverse
  for direction in [-1.0, 1.0]
  {
    var entered: Double = -1
    var s: Double = 0.05
    while s <= 9.0
    {
      let u = evaluate(f + inverse * (direction * s * e1)).u
      if entered < 0
      {
        if u > 0 { entered = s }
        else if s > 3.0 { break }
      }
      else
      {
        if u <= 0 { return s - entered }
        if s - entered >= 6.0 { return 6.0 }
      }
      s += 0.05
    }
    if entered >= 0 { return 6.0 }
  }
  return -1
}

let raw = try! Data(contentsOf: URL(fileURLWithPath: "/tmp/mfi_mesh_\(probeName)_128.bin"))
let floats = raw.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
let vertexCount = floats.count / 12

// flap locations seen in the y=0.25 zigzag section (Cartesian x, z in angstrom)
let spikeBoxes: [(Double, Double)] = probeName == "nitrogen"
  ? [(2.5, 11.6), (12.0, 10.6), (8.0, 4.6), (17.5, 2.0)]
  : [(4.0, 12.5), (6.5, 6.1), (13.6, 7.6), (16.1, 2.1)]

var wallRatios: [Double] = []
var spikeRatios: [Double] = []
var wallLambda3: [Double] = []
var spikeLambda3: [Double] = []
var wallDrops: [Double] = []
var spikeDrops: [Double] = []
var wallConfinement: [Double] = []
var spikeConfinement: [Double] = []
var wallMonotone_: [Double] = []
var spikeMonotone: [Double] = []
var sampled = 0
for v in Swift.stride(from: 0, to: vertexCount, by: 37)
{
  let f = SIMD3<Double>(Double(floats[12*v]), Double(floats[12*v+1]), Double(floats[12*v+2]))
  if abs(f.y - 0.25) > 0.02 { continue }
  let c = cell * f
  let isSpike = spikeBoxes.contains { hypot(c.x - $0.0, c.z - $0.1) < 0.45 }
  if !isSpike && sampled % 3 != 0 { sampled += 1; continue }   // subsample the abundant wall
  sampled += 1
  let (u, g, h) = evaluate(f)
  let (lambda, e1) = largestEigen(h)
  guard u < 0, lambda > 0 else { continue }
  let yardstick = (-2.0 * u / lambda).squareRoot()
  let s = crossingDistance(f, e1)
  guard s > 0 else { continue }
  let ratio = s / yardstick
  let lambda3ratio = smallestEigen(h) / lambda
  let drop = shadowDrop(f, e1, u) / abs(u)   // relative to the point's own depth
  let confinement = lambda / max(simd_length(g), 1e-6)   // 1/angstrom
  let monotone = wallMonotone(f, e1, u) ? 1.0 : 0.0
  if isSpike { spikeRatios.append(ratio); spikeLambda3.append(lambda3ratio); spikeDrops.append(drop); spikeConfinement.append(confinement); spikeMonotone.append(monotone) }
  else { wallRatios.append(ratio); wallLambda3.append(lambda3ratio); wallDrops.append(drop); wallConfinement.append(confinement); wallMonotone_.append(monotone) }
}

func report(_ name: String, _ values: [Double])
{
  guard !values.isEmpty else { print("\(name): none"); return }
  let s = values.sorted()
  print(String(format: "%@: %d vertices, ratio min %.2f, p25 %.2f, median %.2f, p75 %.2f, max %.2f",
               name, s.count, s.first!, s[s.count/4], s[s.count/2], s[(3*s.count)/4], s.last!))
}
print("s* / sqrt(-2U/lambda1) along e1, \(probeName):")
report("wall ", wallRatios)
report("spike", spikeRatios)
print("lambda3 / lambda1:")
report("wall ", wallLambda3)
report("spike", spikeLambda3)
print("shadow drop / |U0| along e1 within 2 A:")
report("wall ", wallDrops)
report("spike", spikeDrops)
print("confinement lambda1 / |g| (1/A):")
report("wall ", wallConfinement)
report("spike", spikeConfinement)
print(String(format: "monotone-climb wall test passes: wall %d/%d, flap %d/%d",
             wallMonotone_.filter { $0 > 0.5 }.count, wallMonotone_.count,
             spikeMonotone.filter { $0 > 0.5 }.count, spikeMonotone.count))

// the middle eigenvalue relative to the largest: how close each point sits to the gap cut
var wallGap: [Double] = []
var spikeGap: [Double] = []
sampled = 0
for v in Swift.stride(from: 0, to: vertexCount, by: 37)
{
  let f = SIMD3<Double>(Double(floats[12*v]), Double(floats[12*v+1]), Double(floats[12*v+2]))
  if abs(f.y - 0.25) > 0.02 { continue }
  let c = cell * f
  let isSpike = spikeBoxes.contains { hypot(c.x - $0.0, c.z - $0.1) < 0.45 }
  if !isSpike && sampled % 3 != 0 { sampled += 1; continue }
  sampled += 1
  let (u, _, h) = evaluate(f)
  let (lambda, _) = largestEigen(h)
  guard u < 0, lambda > 0 else { continue }
  let lambda3 = smallestEigen(h)
  let trace = h[0][0] + h[1][1] + h[2][2]
  let lambda2 = trace - lambda - lambda3
  if isSpike { spikeGap.append(lambda2 / lambda) } else { wallGap.append(lambda2 / lambda) }
}
print("lambda2 / lambda1 (gap filter cuts above 0.8):")
report("wall ", wallGap)
report("spike", spikeGap)

// and print the individual spike vertices to be sure the boxes really captured the spikes
print("\nspike vertices in box (4.0, 12.5):")
for v in 0..<vertexCount
{
  let f = SIMD3<Double>(Double(floats[12*v]), Double(floats[12*v+1]), Double(floats[12*v+2]))
  if abs(f.y - 0.25) > 0.015 { continue }
  let c = cell * f
  guard hypot(c.x - 4.0, c.z - 12.5) < 0.45 else { continue }
  let (u, g, h) = evaluate(f)
  let (lambda, e1) = largestEigen(h)
  let lambda3 = smallestEigen(h)
  let lambda2 = h[0][0] + h[1][1] + h[2][2] - lambda - lambda3
  print(String(format: "  xz (%.2f, %.2f) U %8.1f |g| %7.1f l1 %8.1f l2/l1 %5.2f l3/l1 %5.2f e1 (%.2f, %.2f, %.2f)",
               c.x, c.z, u, simd_length(g), lambda, lambda2 / lambda, lambda3 / lambda, e1.x, e1.y, e1.z))
}
