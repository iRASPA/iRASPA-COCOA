// Checks the two framework properties of the cell inspector: the helium void fraction and the surface area,
// which is now the area of the well surface, both with the blocking pockets taken into account.
//
// Three things are worth checking and each has an answer that does not come from the code under test:
//
//   - The area of a well surface around a single atom is 4 pi r^2 at the well floor r = 2^(1/6) sigma, so the
//     whole pipeline (well field, marching cubes, refinement, triangle sum) can be held against a number from
//     a textbook rather than against itself.
//   - A blocking pocket is a sphere of wall, so it adds its own 4 pi R^2 to that area, and it takes its own
//     (4/3) pi R^3 out of the void fraction. Both are analytic.
//   - MFI, where the two properties have to land near the values the literature reports for silicalite.
//
//   swiftc -O Scripts/probe_framework_properties.swift -o /tmp/probe_framework_properties \
//       -F ~/Library/Developer/Xcode/DerivedData/iRASPA-<hash>/Build/Products/Debug \
//       -Xlinker -rpath -Xlinker <same path>
//   /tmp/probe_framework_properties
//
import Foundation
import simd
import Metal
import SimulationKit
import SymmetryKit

var failures: [String] = []

func check(_ condition: Bool, _ message: String)
{
  print("\(condition ? "ok" : "FAIL"): \(message)")
  if !condition {failures.append(message)}
}

let nitrogen: SIMD2<Double> = SIMD2<Double>(36.0, 3.31)
let helium: SIMD2<Double> = SKVoidFraction.heliumProbeParameters

func cubicCell(_ edge: Double) -> SKCell
{
  return SKCell(unitCell: double3x3([SIMD3<Double>(edge, 0.0, 0.0), SIMD3<Double>(0.0, edge, 0.0), SIMD3<Double>(0.0, 0.0, edge)]))
}

// ---------------------------------------------------------------------------
// one atom in a roomy cell: the well surface is the sphere at the well floor
// ---------------------------------------------------------------------------
let edge: Double = 30.0
let loneCell: SKCell = cubicCell(edge)
let oxygen: SIMD2<Double> = SIMD2<Double>(53.0, 3.30)

let wellFloorRadius: Double = pow(2.0, 1.0/6.0) * 0.5 * (oxygen.y + nitrogen.y)
let sphereArea: Double = 4.0 * Double.pi * wellFloorRadius * wellFloorRadius

let lone: SKFrameworkSnapshot = SKFrameworkSnapshot(cell: loneCell, positions: [SIMD3<Double>(0.5, 0.5, 0.5)],
                                                    potentialParameters: [oxygen], probeParameters: nitrogen)

guard let loneArea: Double = (try? SKNitrogenSurfaceArea.compute(structures: [lone]))?.first?.area else
{
  fputs("no surface area for a single atom\n", stderr)
  exit(1)
}
print(String(format: "one atom: well surface %.2f A^2, sphere at the well floor (r = %.3f A) %.2f A^2",
             loneArea, wellFloorRadius, sphereArea))
check(abs(loneArea - sphereArea) / sphereArea < 0.02,
      "the well surface of a single atom is the sphere at its well floor, within 2%")

// ---------------------------------------------------------------------------
// a blocking pocket is a sphere of wall, so it brings its own area
//
// It has to be measured somewhere the probe still feels the framework. Beyond the 12 A cutoff the energy is
// exactly zero, which is exactly the trim level: such a region is not a well and so not part of the well
// surface at all, and marching cubes has a plateau rather than a crossing to work with. Two atoms half a
// diagonal apart in a 16 A cell leave nowhere further than 11.3 A from one, so the whole void is a well.
// ---------------------------------------------------------------------------
let pairEdge: Double = 16.0
let pairCell: SKCell = cubicCell(pairEdge)
let pairPositions: [SIMD3<Double>] = [SIMD3<Double>(0.0, 0.0, 0.0), SIMD3<Double>(0.5, 0.5, 0.5)]
let pairParameters: [SIMD2<Double>] = [oxygen, oxygen]

let pocketRadius: Double = 3.0
let pocket: SIMD4<Double> = SIMD4<Double>(0.25, 0.25, 0.25, pocketRadius)
let pocketArea: Double = 4.0 * Double.pi * pocketRadius * pocketRadius
let pocketVolume: Double = (4.0/3.0) * Double.pi * pocketRadius * pocketRadius * pocketRadius

let pair: SKFrameworkSnapshot = SKFrameworkSnapshot(cell: pairCell, positions: pairPositions,
                                                    potentialParameters: pairParameters, probeParameters: nitrogen)
let pairPlusPocket: SKFrameworkSnapshot = SKFrameworkSnapshot(cell: pairCell, positions: pairPositions,
                                                              potentialParameters: pairParameters,
                                                              probeParameters: nitrogen, blockingPockets: [pocket])

guard let areas: [SKSurfaceAreaResult] = try? SKNitrogenSurfaceArea.compute(structures: [pair, pairPlusPocket]) else
{
  fputs("no surface area for the atom pair\n", stderr)
  exit(1)
}
print(String(format: "two atoms: %.2f A^2, two spheres at the well floor %.2f A^2", areas[0].area, 2.0 * sphereArea))
check(abs(areas[0].area - 2.0 * sphereArea) / (2.0 * sphereArea) < 0.02,
      "two separated atoms give two spheres at their well floors, within 2%")

print(String(format: "with a %.1f A pocket: %.2f A^2, expected %.2f + %.2f = %.2f A^2",
             pocketRadius, areas[1].area, areas[0].area, pocketArea, areas[0].area + pocketArea))
check(abs(areas[1].area - (areas[0].area + pocketArea)) / (areas[0].area + pocketArea) < 0.03,
      "an applied pocket adds its own sphere to the surface area, within 3%")

// ---------------------------------------------------------------------------
// the void fraction of the same cell: with the helium probe almost all of it is
// void, and the pocket takes out exactly its own volume
// ---------------------------------------------------------------------------
let loneHelium: SKFrameworkSnapshot = SKFrameworkSnapshot(cell: loneCell, positions: lone.positions,
                                                          potentialParameters: lone.potentialParameters,
                                                          probeParameters: helium)
let loneHeliumPocket: SKFrameworkSnapshot = SKFrameworkSnapshot(cell: loneCell, positions: lone.positions,
                                                                potentialParameters: lone.potentialParameters,
                                                                probeParameters: helium, blockingPockets: [pocket])

let voidFractions: [(minimumEnergyValue: Double, voidFraction: Double)] = SKVoidFraction.compute(structures: [loneHelium, loneHeliumPocket])
let openVoid: Double = voidFractions[0].voidFraction
let maskedVoid: Double = voidFractions[1].voidFraction
let expectedDrop: Double = pocketVolume / loneCell.volume

print(String(format: "void fraction: %.5f open, %.5f with the pocket, drop %.5f, pocket volume fraction %.5f",
             openVoid, maskedVoid, openVoid - maskedVoid, expectedDrop))
check(openVoid > 0.9, "one atom in a 30 A cell leaves almost all of it void")
check(abs((openVoid - maskedVoid) - expectedDrop) / expectedDrop < 0.02,
      "a blocking pocket takes its own volume out of the void fraction, within 2%")

// A snapshot that lists no pockets is unchanged. The inspector always passes the structure's
// pockets into this computation, whether or not Appearance has "Apply blocking pockets" on.
check(SKVoidFraction.compute(structures: [loneHelium])[0].voidFraction == openVoid,
      "without pockets the void fraction is unchanged")

// ---------------------------------------------------------------------------
// the Swift mask has to agree with the one the kernel applies to the grid
// ---------------------------------------------------------------------------
guard let device: MTLDevice = MTLCreateSystemDefaultDevice(), let commandQueue: MTLCommandQueue = device.makeCommandQueue() else
{
  fputs("no Metal device\n", stderr)
  exit(1)
}

do
{
  // the size the void fraction is measured on, so the count can be held against the sphere's volume closely
  let size: Int = 128
  let framework: SKMetalFramework = SKMetalFramework(device: device, commandQueue: commandQueue, positions: lone.positions,
                                                     potentialParameters: lone.potentialParameters, unitCell: loneCell.unitCell,
                                                     numberOfReplicas: loneCell.numberOfReplicas(forCutoff: 12.0),
                                                     blockingPockets: [pocket])
  let blocked: [Bool] = framework.blockedGridPoints(size, sizeY: size, sizeZ: size)
  var disagreements: Int = 0
  var blockedCount: Int = 0
  for index in 0..<(size * size * size)
  {
    let x: Int = index % size, y: Int = (index / size) % size, z: Int = index / (size * size)
    var difference: SIMD3<Double> = SIMD3<Double>(Double(x)/Double(size), Double(y)/Double(size), Double(z)/Double(size))
                                  - SIMD3<Double>(pocket.x, pocket.y, pocket.z)
    difference -= difference.rounded(.toNearestOrEven)
    let inside: Bool = simd_length(loneCell.unitCell * difference) < pocket.w
    if inside != blocked[index] {disagreements += 1}
    if blocked[index] {blockedCount += 1}
  }
  let expectedCount: Double = Double(size * size * size) * pocketVolume / loneCell.volume
  print(String(format: "mask: %d blocked of %d, expected about %.0f, %d disagreements", blockedCount, size*size*size, expectedCount, disagreements))
  check(disagreements == 0, "the grid mask marks exactly the points inside the pocket")
  check(abs(Double(blockedCount) - expectedCount) / expectedCount < 0.02, "the mask covers the volume of the sphere, within 2%")
}

// ---------------------------------------------------------------------------
// MFI: both properties against the values reported for silicalite
// ---------------------------------------------------------------------------
let mfiCell: SKCell = SKCell(unitCell: double3x3([SIMD3<Double>(20.022, 0, 0), SIMD3<Double>(0, 19.899, 0), SIMD3<Double>(0, 0, 13.383)]))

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
      if !all.contains(where: {simd_length(wrap($0 - q + SIMD3(0.5, 0.5, 0.5)) - SIMD3(0.5, 0.5, 0.5)) < 1e-3})
      {
        all.append(q)
      }
    }
  }
  return all
}

let silicon: [SIMD3<Double>] = expand(asymmetricSi)
let oxygens: [SIMD3<Double>] = expand(asymmetricO)
let mfiPositions: [SIMD3<Double>] = silicon + oxygens
let mfiParameters: [SIMD2<Double>] = [SIMD2<Double>](repeating: SIMD2<Double>(22.0, 2.30), count: silicon.count)
                                   + [SIMD2<Double>](repeating: SIMD2<Double>(53.0, 3.30), count: oxygens.count)

// Si96 O192 per unit cell of silicalite
let mfiMass: Double = Double(silicon.count) * 28.0855 + Double(oxygens.count) * 15.9994
print("MFI: \(silicon.count) Si, \(oxygens.count) O, mass \(String(format: "%.1f", mfiMass)) g/mol, volume \(String(format: "%.1f", mfiCell.volume)) A^3")

let mfiHelium: SKFrameworkSnapshot = SKFrameworkSnapshot(cell: mfiCell, positions: mfiPositions, potentialParameters: mfiParameters,
                                                         probeParameters: helium, mass: mfiMass)
let mfiNitrogen: SKFrameworkSnapshot = SKFrameworkSnapshot(cell: mfiCell, positions: mfiPositions, potentialParameters: mfiParameters,
                                                            probeParameters: nitrogen, mass: mfiMass)

let mfiVoid: Double = SKVoidFraction.compute(structures: [mfiHelium])[0].voidFraction
print(String(format: "MFI helium void fraction: %.4f (silicalite is reported around 0.29 to 0.31)", mfiVoid))
check(mfiVoid > 0.25 && mfiVoid < 0.35, "the MFI void fraction is near the reported value")

guard let mfiSurface: SKSurfaceAreaResult = (try? SKNitrogenSurfaceArea.compute(structures: [mfiNitrogen]))?.first else
{
  fputs("no MFI surface area\n", stderr)
  exit(1)
}
print(String(format: "MFI well-surface area: %.1f A^2 per cell, %.1f m^2/g, %.1f m^2/cm^3 (silicalite is reported around 400 to 500 m^2/g)",
             mfiSurface.area, mfiSurface.gravimetric, mfiSurface.volumetric))
check(mfiSurface.gravimetric > 300.0 && mfiSurface.gravimetric < 700.0, "the MFI surface area is near the reported value")

// A pocket dropped on the straight channel takes its volume out of the void fraction; part of the sphere lies
// in the wall, so it can only take out at most its whole volume.
let channelPocket: SIMD4<Double> = SIMD4<Double>(0.0, 0.05, 0.25, 3.0)
let mfiHeliumPocket: SKFrameworkSnapshot = SKFrameworkSnapshot(cell: mfiCell, positions: mfiPositions, potentialParameters: mfiParameters,
                                                                probeParameters: helium, blockingPockets: [channelPocket], mass: mfiMass)
let mfiVoidMasked: Double = SKVoidFraction.compute(structures: [mfiHeliumPocket])[0].voidFraction
let channelPocketFraction: Double = (4.0/3.0) * Double.pi * pow(channelPocket.w, 3.0) / mfiCell.volume
print(String(format: "MFI void fraction with a %.1f A pocket on the straight channel: %.4f, drop %.4f, pocket volume fraction %.4f",
             channelPocket.w, mfiVoidMasked, mfiVoid - mfiVoidMasked, channelPocketFraction))
check(mfiVoidMasked < mfiVoid, "applying a pocket lowers the MFI void fraction")
check(mfiVoid - mfiVoidMasked <= channelPocketFraction * 1.02,
      "the drop is at most the volume of the pocket, since part of it already lay in the wall")

guard let mfiSurfaceMasked: SKSurfaceAreaResult = (try? SKNitrogenSurfaceArea.compute(structures: [SKFrameworkSnapshot(cell: mfiCell, positions: mfiPositions, potentialParameters: mfiParameters, probeParameters: nitrogen, blockingPockets: [channelPocket], mass: mfiMass)]))?.first else
{
  fputs("no MFI surface area with a pocket\n", stderr)
  exit(1)
}
print(String(format: "MFI well-surface area with the pocket: %.1f m^2/g", mfiSurfaceMasked.gravimetric))
check(abs(mfiSurfaceMasked.gravimetric - mfiSurface.gravimetric) > 1.0,
      "applying a pocket changes the MFI surface area")

print(failures.isEmpty ? "\nall checks passed" : "\n\(failures.count) failed: " + failures.joined(separator: "; "))
exit(failures.isEmpty ? 0 : 1)
