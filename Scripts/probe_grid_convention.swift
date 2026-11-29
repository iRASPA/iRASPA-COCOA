import Foundation
import Metal
import simd
import SimulationKit

// Which grid points the energy grid actually holds. Two conventions are possible and they differ by one voxel at
// the far face of the cell:
//
//   spacing 1/n      node i at fractional i/n,     node n-1 at 1-1/n, and node n would be the wrap of node 0;
//   spacing 1/(n-1)  node i at fractional i/(n-1), node n-1 at 1.0 exactly, a duplicate of node 0.
//
// Sampling one while the data is the other misregisters the field against the geometry by up to a whole voxel,
// worst at the cell boundary. The test is a periodic field: under the second convention the last plane is a copy
// of the first, and under the first it is a copy of the plane one voxel in from the end.

guard let device: MTLDevice = MTLCreateSystemDefaultDevice(),
      let commandQueue: MTLCommandQueue = device.makeCommandQueue() else { exit(1) }

let n: Int = 32
let spacing: Double = 10.0
let unitCell: double3x3 = double3x3([SIMD3<Double>(spacing, 0, 0), SIMD3<Double>(0, spacing, 0), SIMD3<Double>(0, 0, spacing)])

// One atom at the cell centre, so the field is periodic with the cell and the boundary --- the place the two
// conventions disagree about --- is far from the repulsive core and reads a sane number rather than the cap.
let framework: SKMetalFramework = SKMetalFramework(device: device, commandQueue: commandQueue,
                                                   positions: [SIMD3<Double>(0.5, 0.5, 0.5)],
                                                   potentialParameters: [SIMD2<Double>(202.294, 3.826)],
                                                   unitCell: unitCell,
                                                   numberOfReplicas: SIMD3<Int32>(3, 3, 3))
let field: [Float] = framework.ComputeEnergyGrid(n, sizeY: n, sizeZ: n, probeParameter: SIMD2<Double>(10.9, 2.64))

func at(_ i: Int, _ j: Int, _ k: Int) -> Float { return field[(k * n + j) * n + i] }

print("grid \(n)³, one atom at the centre of a \(spacing) Å cubic cell\n")
print(String(format: "  node 0     %14.4f K", at(0, 0, 0)))
print(String(format: "  node 1     %14.4f K", at(1, 0, 0)))
print(String(format: "  node n-2   %14.4f K", at(n - 2, 0, 0)))
print(String(format: "  node n-1   %14.4f K", at(n - 1, 0, 0)))

// Under spacing 1/(n-1) the field is symmetric about the cell centre with node n-1 == node 0 and node n-2 == node 1.
// Under spacing 1/n it is symmetric with node n-1 == node 1.
let endpointsIncluded: Double = abs(Double(at(n - 1, 0, 0) - at(0, 0, 0)))
let periodic: Double = abs(Double(at(n - 1, 0, 0) - at(1, 0, 0)))

print("")
print(String(format: "  |node n-1 - node 0|  = %.6f  (zero if the grid includes both endpoints, spacing 1/(n-1))", endpointsIncluded))
print(String(format: "  |node n-1 - node 1|  = %.6f  (zero if the grid is periodic, spacing 1/n)", periodic))
print("")
print(endpointsIncluded < periodic ? "=> both endpoints included: spacing is 1/(n-1) and node n-1 duplicates node 0"
                                   : "=> periodic sampling: spacing is 1/n")
