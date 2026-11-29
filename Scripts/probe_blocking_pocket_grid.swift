// Checks that applying the blocking pockets removes exactly the pocket spheres from the energy grid.
//
// The part worth checking is the coordinate conversion. The pockets are fractional positions of the unit
// cell, but the kernels work in fractional coordinates of the replica cell, which is a whole number of unit
// cells wide, so a pocket has to be scaled and wrapped over the unit cell rather than over the replica cell.
// The cell here is small enough that the cutoff asks for 2x2x2 replicas, which is what makes that conversion
// observable: get it wrong and the masked sphere lands at an eighth of its intended position, or eight times
// its intended size.
//
//   swiftc -O Scripts/probe_blocking_pocket_grid.swift -o /tmp/probe_pocket_grid \
//       -F ~/Library/Developer/Xcode/DerivedData/iRASPA-<hash>/Build/Products/Debug \
//       -Xlinker -rpath -Xlinker <same path>
//   /tmp/probe_pocket_grid
//
import Foundation
import simd
import Metal
import iRASPAKit
import SimulationKit
import SymmetryKit
import MathKit

var failures: [String] = []

func check(_ condition: Bool, _ message: String)
{
  print("\(condition ? "ok" : "FAIL"): \(message)")
  if !condition {failures.append(message)}
}

guard let device: MTLDevice = MTLCreateSystemDefaultDevice(), let commandQueue: MTLCommandQueue = device.makeCommandQueue() else
{
  fputs("no Metal device\n", stderr)
  exit(1)
}

// The ceiling the kernels clamp an accumulated energy to, and the rate at which a point inside a blocking
// pocket earns energy for the depth it lies at (the reciprocal of SKMetalWellSurface.energyScale).
let overlapEnergy: Float = 10000000.0
let blockedEnergyPerAngstrom: Double = 1.0 / Double(SKMetalWellSurface.energyScale)

// What a point that lies `depth` angstrom inside a pocket has to read.
func blockedEnergy(_ depth: Double) -> Double
{
  return min(depth * blockedEnergyPerAngstrom, Double(overlapEnergy))
}

let edge: Double = 20.0
let unitCell: double3x3 = double3x3([SIMD3<Double>(edge, 0.0, 0.0), SIMD3<Double>(0.0, edge, 0.0), SIMD3<Double>(0.0, 0.0, edge)])
let skCell: SKCell = SKCell(unitCell: unitCell)
let replicas: SIMD3<Int32> = skCell.numberOfReplicas(forCutoff: 12.0)
check(replicas.x > 1 && replicas.y > 1 && replicas.z > 1,
      "the cell is small enough to need more than one replica, got \(replicas.x)x\(replicas.y)x\(replicas.z)")

let size: Int = 64
let probe: SIMD2<Double> = SIMD2<Double>(10.9, 2.64)
let atoms: [SIMD3<Double>] = [SIMD3<Double>(0.1, 0.1, 0.1), SIMD3<Double>(0.6, 0.35, 0.8)]
let parameters: [SIMD2<Double>] = [SIMD2<Double>(85.5, 3.30), SIMD2<Double>(85.5, 3.30)]

func energyGrid(pockets: [SIMD4<Double>]) -> [Float]
{
  let framework: SKMetalFramework = SKMetalFramework(device: device, commandQueue: commandQueue, positions: atoms,
                                                     potentialParameters: parameters, unitCell: unitCell,
                                                     numberOfReplicas: replicas, blockingPockets: pockets)
  return framework.ComputeEnergyGrid(size, sizeY: size, sizeZ: size, probeParameter: probe)
}

// The fractional position of a grid point, in unit-cell coordinates: spacing 1/size, x varying fastest.
func fractionalPosition(_ index: Int) -> SIMD3<Double>
{
  let x: Int = index % size
  let y: Int = (index / size) % size
  let z: Int = index / (size * size)
  return SIMD3<Double>(Double(x) / Double(size), Double(y) / Double(size), Double(z) / Double(size))
}

// The distance in angstrom from a grid point to the surface of a pocket, over the nearest unit-cell image.
func distanceToPocket(_ index: Int, _ pocket: SIMD4<Double>) -> Double
{
  var difference: SIMD3<Double> = fractionalPosition(index) - SIMD3<Double>(pocket.x, pocket.y, pocket.z)
  difference -= difference.rounded(.toNearestOrEven)
  return simd_length(unitCell * difference) - pocket.w
}

let plain: [Float] = energyGrid(pockets: [])
check(plain.count == size * size * size, "the grid has one value per point, got \(plain.count)")
check(plain.contains(where: {$0 < 0.0}), "the framework leaves wells in the unmasked grid")

// ---------------------------------------------------------------------------
// one pocket in the middle of the cell
// ---------------------------------------------------------------------------

let centre: SIMD4<Double> = SIMD4<Double>(0.5, 0.5, 0.5, 3.0)
let masked: [Float] = energyGrid(pockets: [centre])
check(masked.count == plain.count, "masking does not change the size of the grid")

var insideCount: Int = 0
var wrongInside: Int = 0
var changedOutside: Int = 0
var shallowest: Double = 0.0
for index in 0..<plain.count
{
  let distance: Double = distanceToPocket(index, centre)
  if distance < 0.0
  {
    insideCount += 1
    if abs(Double(masked[index]) - blockedEnergy(-distance)) > 1.0e-2 {wrongInside += 1}
    shallowest = insideCount == 1 ? Double(masked[index]) : min(shallowest, Double(masked[index]))
  }
  else if masked[index] != plain[index]
  {
    changedOutside += 1
  }
}

check(wrongInside == 0, "every point inside the pocket reads the energy of its depth, \(wrongInside) of \(insideCount) did not")
check(changedOutside == 0, "no point outside the pocket is touched, \(changedOutside) changed")

// Every isovalue the inspector offers is at or below zero, so the sphere is the boundary of what is masked
// only if the energy is already positive at the shallowest point inside it.
check(shallowest > 0.0, "the shallowest point inside the pocket is still excluded, reads \(shallowest) K")
// And the ramp has to be gentle enough for marching cubes to interpolate the seam rather than pin it to the
// grid: a step across one grid spacing has to stay in the range the framework's own walls span.
check(blockedEnergy(edge / Double(size)) < 1000.0,
      String(format: "one grid spacing into the pocket is worth %.0f K, the order of a well depth", blockedEnergy(edge / Double(size))))

// The sphere has to come out the size it was asked for, which is what catches a conversion that scaled the
// radius or the position by the replica count.
let expectedCount: Double = (4.0 / 3.0) * Double.pi * pow(centre.w, 3.0) / (edge * edge * edge) * Double(size * size * size)
check(abs(Double(insideCount) - expectedCount) / expectedCount < 0.02,
      String(format: "the masked region is the volume of the sphere, %d points against %.0f expected", insideCount, expectedCount))

// The centre of the cell must actually be in it, and a point far away must not be.
let middleIndex: Int = (size / 2) + size * (size / 2) + size * size * (size / 2)
check(abs(Double(masked[middleIndex]) - blockedEnergy(centre.w)) < 1.0e-2,
      "the centre of the cell is masked at the full depth of the pocket, reads \(masked[middleIndex]) K")
check(masked[0] == plain[0], "the corner of the cell is not masked")

// ---------------------------------------------------------------------------
// a pocket on the cell boundary, which has to wrap
// ---------------------------------------------------------------------------

let corner: SIMD4<Double> = SIMD4<Double>(0.0, 0.0, 0.0, 3.0)
let wrapped: [Float] = energyGrid(pockets: [corner])
check(Double(wrapped[0]) > 0.0, "a pocket at the origin masks the origin")

// the point one grid step short of the far corner is 3 x (20/64) = 0.94 A from the origin through the boundary
let lastIndex: Int = (size - 1) + size * (size - 1) + size * size * (size - 1)
check(Double(wrapped[lastIndex]) > 0.0, "a pocket at the origin reaches round the cell boundary, reads \(wrapped[lastIndex])")

var wrappedInside: Int = 0
var wrappedWrong: Int = 0
for index in 0..<plain.count
{
  if distanceToPocket(index, corner) < 0.0
  {
    wrappedInside += 1
    if abs(Double(wrapped[index]) - blockedEnergy(-distanceToPocket(index, corner))) > 1.0e-2 {wrappedWrong += 1}
  }
}
check(wrappedWrong == 0, "the wrapped sphere is masked in full, \(wrappedWrong) of \(wrappedInside) points were not")
check(abs(Double(wrappedInside) - expectedCount) / expectedCount < 0.02,
      "a pocket on the boundary masks the same volume as one in the middle, \(wrappedInside) points")

// ---------------------------------------------------------------------------
// several pockets at once, and radii that differ
// ---------------------------------------------------------------------------

let several: [SIMD4<Double>] = [SIMD4<Double>(0.25, 0.25, 0.25, 1.5), SIMD4<Double>(0.75, 0.75, 0.25, 2.5)]
let multiple: [Float] = energyGrid(pockets: several)
var multipleWrong: Int = 0
var multipleChanged: Int = 0
for index in 0..<plain.count
{
  // where two pockets overlap the deeper penetration wins, which is the same minimum the kernel takes
  let deepest: Double = several.map{-distanceToPocket(index, $0)}.max()!
  if deepest > 0.0
  {
    if abs(Double(multiple[index]) - blockedEnergy(deepest)) > 1.0e-2 {multipleWrong += 1}
  }
  else if multiple[index] != plain[index]
  {
    multipleChanged += 1
  }
}
check(multipleWrong == 0 && multipleChanged == 0, "two pockets of different radii mask exactly their own spheres, \(multipleWrong) missed and \(multipleChanged) spilled")

// ---------------------------------------------------------------------------
// the well field, where a pocket is a sphere of wall rather than a hole in the energy
// ---------------------------------------------------------------------------

func wellField(pockets: [SIMD4<Double>]) -> [Float]
{
  let framework: SKMetalFramework = SKMetalFramework(device: device, commandQueue: commandQueue, positions: atoms,
                                                     potentialParameters: parameters, unitCell: unitCell,
                                                     numberOfReplicas: replicas, blockingPockets: pockets)
  return framework.ComputeWellFieldGrid(size, sizeY: size, sizeZ: size, probeParameter: probe)
}

let plainField: [Float] = wellField(pockets: [])
let maskedField: [Float] = wellField(pockets: [centre])
check(plainField.count == 3 * plain.count && maskedField.count == plainField.count, "the well field has three values per point")

var fieldWrong: Int = 0
var fieldChanged: Int = 0
var fieldDistanceWrong: Int = 0
for index in 0..<plain.count
{
  let distance: Double = distanceToPocket(index, centre)
  if distance < 0.0
  {
    if abs(Double(maskedField[3 * index]) - blockedEnergy(-distance)) > 1.0e-2 {fieldWrong += 1}
    // the pocket joins the minimum the contact surface is the zero set of, so inside it the distance is the
    // pocket's own, negative, value
    if abs(Double(maskedField[3 * index + 1]) - distance) > 1.0e-3 {fieldDistanceWrong += 1}
  }
  else if maskedField[3 * index] != plainField[3 * index]
  {
    fieldChanged += 1
  }
}
check(fieldWrong == 0, "the well field reads the energy of the depth inside the pocket, \(fieldWrong) points did not")
check(fieldDistanceWrong == 0, "the distance field takes the pocket's own signed distance inside it, \(fieldDistanceWrong) points did not")
check(fieldChanged == 0, "the well energy outside the pocket is untouched, \(fieldChanged) points changed")

// Just outside the sphere the distance field has to be the pocket's too wherever the pocket is nearer than
// any atom, otherwise the contact surface would not close around it.
var justOutside: Int = 0
var justOutsideWrong: Int = 0
for index in 0..<plain.count
{
  let distance: Double = distanceToPocket(index, centre)
  guard distance > 0.0, distance < 0.5, Double(plainField[3 * index + 1]) > distance else {continue}
  justOutside += 1
  if abs(Double(maskedField[3 * index + 1]) - distance) > 1.0e-3 {justOutsideWrong += 1}
}
check(justOutside > 0 && justOutsideWrong == 0,
      "the contact surface closes around the pocket, \(justOutsideWrong) of \(justOutside) points just outside it were wrong")

// ---------------------------------------------------------------------------
// the well surface a masked field is extracted from
// ---------------------------------------------------------------------------

// One atom in a wide cell has a well surface with a closed-form answer: a sphere of radius 2^(1/6) sigma_mix
// around it, which is what Scripts/verify_well_surface.swift checks. Put a pocket over part of that sphere and
// the surface has to become the two spheres glued together --- the atom's contact sphere where the pocket is
// not in the way, and the pocket's own sphere where it is. Every vertex therefore has to sit on one of them,
// which is the mesh-level statement that the pocket joined the distance field properly.
do
{
  let wide: Double = 30.0
  let wideCell: double3x3 = double3x3([SIMD3<Double>(wide, 0.0, 0.0), SIMD3<Double>(0.0, wide, 0.0), SIMD3<Double>(0.0, 0.0, wide)])
  let contactRadius: Double = pow(2.0, 1.0 / 6.0) * 0.5 * (3.30 + probe.y)
  let pocketRadius: Double = 2.0
  // offset along x by rather less than the two radii, so the pocket takes a good bite out of the sphere
  let offset: Double = 0.6 * (contactRadius + pocketRadius)
  let atom: SIMD3<Double> = SIMD3<Double>(0.5, 0.5, 0.5)
  let pocket: SIMD4<Double> = SIMD4<Double>(0.5 + offset / wide, 0.5, 0.5, pocketRadius)

  let n: Int = 128
  let framework: SKMetalFramework = SKMetalFramework(device: device, commandQueue: commandQueue, positions: [atom],
                                                     potentialParameters: [SIMD2<Double>(53.0, 3.30)], unitCell: wideCell,
                                                     numberOfReplicas: SIMD3<Int32>(1, 1, 1), blockingPockets: [pocket])
  let field: [Float] = framework.ComputeWellFieldGrid(n, sizeY: n, sizeZ: n, probeParameter: probe)
  let dimensions: SIMD3<Int32> = SIMD3<Int32>(Int32(n), Int32(n), Int32(n))

  guard let buffer: MTLBuffer = try? SKMetalWellSurface.constructWellSurfaceVertexBuffer(device: device, commandQueue: commandQueue, field: field, isovalue: 0.0, dimensions: dimensions), buffer.length > 0 else
  {
    check(false, "a masked well field still yields a surface")
    exit(1)
  }
  let trimIso: Float = SKMetalWellSurface.effectiveTrimIsovalue(field: field, isovalue: 0.0, dimensions: dimensions)
  framework.RefineWellSurfaceVertexBuffer(vertexBuffer: buffer, probeParameter: probe, isovalue: trimIso)

  let numberOfVertices: Int = buffer.length / (3 * MemoryLayout<SIMD4<Float>>.stride)
  let vertices = buffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: 3 * numberOfVertices)

  // Vertices on the atom are refined onto the analytic well floor, so they land on its sphere to well under a
  // grid spacing. Vertices on the pocket are deliberately not refined --- a pocket has no potential and so no
  // well floor to slide onto --- so they keep whatever marching cubes gave them, which the depth trim biases
  // outward by a fraction of a spacing. One spacing is the budget for both.
  let spacing: Double = wide / Double(n)

  var onAtom: Int = 0
  var onPocket: Int = 0
  var stray: Int = 0
  var worstAtom: Double = 0.0
  var worstPocket: Double = 0.0
  var worstStray: Double = 0.0
  for index in 0..<numberOfVertices
  {
    let fractional: SIMD3<Double> = SIMD3<Double>(Double(vertices[3 * index].x), Double(vertices[3 * index].y), Double(vertices[3 * index].z))
    let toAtom: Double = abs(simd_length(wideCell * (fractional - atom)) - contactRadius)
    let toPocket: Double = abs(simd_length(wideCell * (fractional - SIMD3<Double>(pocket.x, pocket.y, pocket.z))) - pocketRadius)
    if min(toAtom, toPocket) > spacing {stray += 1; worstStray = max(worstStray, min(toAtom, toPocket))}
    else if toAtom < toPocket {onAtom += 1; worstAtom = max(worstAtom, toAtom)}
    else {onPocket += 1; worstPocket = max(worstPocket, toPocket)}
  }

  check(onAtom > 0 && onPocket > 0, "the surface is made of both spheres, \(onAtom) vertices on the atom and \(onPocket) on the pocket")
  check(stray == 0, String(format: "every vertex is on one of the two spheres, %d were on neither, worst by %.3f A", stray, worstStray))
  check(worstAtom < 0.1 * spacing, String(format: "the refinement still puts the atom's vertices on its well floor, worst %.4f A", worstAtom))
  check(worstPocket < spacing, String(format: "the pocket's vertices are on its sphere within a grid spacing, worst %.3f A of %.3f A", worstPocket, spacing))
}

// ---------------------------------------------------------------------------
// the switch itself
// ---------------------------------------------------------------------------

// A structure only hands its pockets to the grid when it has been asked to apply them.
let crystal: Crystal = Crystal()
crystal.blockingPockets = [centre]
check(crystal.appliedBlockingPockets.isEmpty, "a structure keeps its pockets out of the grid until asked")
crystal.applyBlockingPockets = true
check(crystal.appliedBlockingPockets.count == 1, "switching the setting on hands the pockets to the grid")
crystal.blockingPockets = []
check(crystal.appliedBlockingPockets.isEmpty, "a structure with the setting on but no pockets masks nothing")

if failures.isEmpty
{
  print("\nall checks passed")
}
else
{
  fputs("\n\(failures.count) check(s) failed\n", stderr)
  exit(1)
}
