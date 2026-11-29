import Foundation
import simd
import SimulationKit
import SymmetryKit

// Analytic check of the Apollonius pore diameters and channel analysis.
//
// Simple-cubic lattice of one atom per cell. With all radii equal the Apollonius diagram is the
// ordinary Voronoi diagram, so the cube answers apply:
//   Di = sqrt(3) a - 2r (the corner), Df = sqrt(2) a - 2r (the middle of a cube edge).
//
//   swiftc Scripts/verify_apollonius_pores.swift -o /tmp/verify_apollonius_pores \
//       -F <DerivedData>/Build/Products/Debug \
//       -Xlinker -rpath -Xlinker <same path>
//   /tmp/verify_apollonius_pores

var failures: [String] = []

func check(_ condition: Bool, _ message: String)
{
  print("\(condition ? "ok" : "FAIL"): \(message)")
  if !condition { failures.append(message) }
}

let a = 5.0
let radius = 1.0
let expectedDi = sqrt(3.0) * a - 2.0 * radius
let expectedDf = sqrt(2.0) * a - 2.0 * radius

let cell = SKCell(unitCell: double3x3([SIMD3<Double>(a, 0.0, 0.0),
                                       SIMD3<Double>(0.0, a, 0.0),
                                       SIMD3<Double>(0.0, 0.0, a)]))
let snapshot = SKFrameworkSnapshot(cell: cell,
                                   positions: [SIMD3<Double>(0.0, 0.0, 0.0)],
                                   potentialParameters: [SIMD2<Double>(0.0, 2.0 * radius)],
                                   probeParameters: SIMD2<Double>(0.0, 1.0),
                                   mass: 0.0)

let analysis = SKApolloniusPoreAnalysis.compute(snapshot: snapshot)

check(abs(analysis.diameters.includedSphereDiameter - expectedDi) < 1.0e-6,
      String(format: "Di = %.9f (expected %.9f)", analysis.diameters.includedSphereDiameter, expectedDi))
check(abs(analysis.diameters.freeSphereDiameter - expectedDf) < 1.0e-6,
      String(format: "Df = %.9f (expected %.9f)", analysis.diameters.freeSphereDiameter, expectedDf))
check(abs(analysis.diameters.includedAlongFreePathDiameter - expectedDi) < 1.0e-6,
      String(format: "Dif = %.9f (expected %.9f)", analysis.diameters.includedAlongFreePathDiameter, expectedDi))
check(analysis.channels.numberOfChannels == 1,
      "channels = \(analysis.channels.numberOfChannels) (expected 1)")
check(analysis.channels.numberOfPockets == 0,
      "pockets = \(analysis.channels.numberOfPockets) (expected 0)")
check(analysis.channels.dimensionality == 3,
      "dimensionality = \(analysis.channels.dimensionality) (expected 3)")
check(analysis.windows.sizes[0].x > 0.0,
      String(format: "window 1 smallest = %.9f (expected > 0)", analysis.windows.sizes[0].x))
check(abs(analysis.windows.sizes[0].x - expectedDf) < 0.05,
      String(format: "window 1 smallest = %.9f (expected Df %.9f)", analysis.windows.sizes[0].x, expectedDf))
check(analysis.windows.sizes[0].y + 1.0e-9 >= analysis.windows.sizes[0].x,
      String(format: "window 1 largest = %.9f (>= smallest)", analysis.windows.sizes[0].y))

if failures.isEmpty
{
  print("all checks passed")
  exit(0)
}
print("\(failures.count) check(s) failed")
exit(1)
