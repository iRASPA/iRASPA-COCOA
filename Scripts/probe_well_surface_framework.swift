import Foundation
import Metal
import simd
import SimulationKit
import SymmetryKit

// Runs the well surface over a real framework, off the same energy grid the app builds, and reports what the
// map did to it. Synthetic fields made of a handful of atoms do not have the necks and cages that make a well
// surface fold and tear, so this is the one that says whether a picture is going to come out clean.
//
//   swiftc -O Scripts/probe_well_surface_framework.swift -F <built products> -o /tmp/probe_well_surface
//   /tmp/probe_well_surface Scripts/materials_sample.cif [isovalue]

// UFF, which is what the inspector offers by default, against a helium probe.
let lennardJones: [String: SIMD2<Double>] = [
  "Si": SIMD2<Double>(202.294, 3.826),
  "O": SIMD2<Double>(30.190, 3.118),
  "Al": SIMD2<Double>(254.087, 4.008),
  "C": SIMD2<Double>(52.837, 3.431),
  "N": SIMD2<Double>(34.722, 3.261),
  "H": SIMD2<Double>(22.142, 2.571),
]
// Helium unless the PROBE environment variable says nitrogen: a bigger probe narrows every pore it is pushed
// through, which is the regime the artifacts live in.
let probe: SIMD2<Double> = (ProcessInfo.processInfo.environment["PROBE"] == "nitrogen") ? SIMD2<Double>(36.0, 3.31) : SIMD2<Double>(10.9, 2.64)

guard let device: MTLDevice = MTLCreateSystemDefaultDevice(),
      let commandQueue: MTLCommandQueue = device.makeCommandQueue() else
{
  print("FAIL: no Metal device")
  exit(1)
}

func probeFramework(_ name: String, positions: [SIMD3<Double>], parameters: [SIMD2<Double>], skCell: SKCell, isoValue: Double)
{
  let unitCell: double3x3 = skCell.unitCell
  print("\(name): \(positions.count) atoms, cell \(String(format: "%.2f x %.2f x %.2f", skCell.a, skCell.b, skCell.c)) Å, iso \(isoValue) K")

  for power in [7, 8]
  {
    let size: Int = Int(pow(2.0, Double(power)))
    let dimensions: SIMD3<Int32> = SIMD3<Int32>(Int32(size), Int32(size), Int32(size))

    let replicas: SIMD3<Int32> = skCell.numberOfReplicas(forCutoff: 12.0)
    let framework: SKMetalFramework = SKMetalFramework(device: device, commandQueue: commandQueue,
                                                       positions: positions, potentialParameters: parameters,
                                                       unitCell: unitCell, numberOfReplicas: replicas)
    let field: [Float] = framework.ComputeEnergyGrid(size, sizeY: size, sizeZ: size, probeParameter: probe)
    guard let low = field.min(), let high = field.max() else { continue }

    // Whether the level asked for is even on the landscape. Below the grid minimum there is nothing to extract
    // and marching cubes substitutes a level a quarter of the way up the range, which for a framework with no
    // void puts the surface deep inside the repulsive core where nothing about a well means anything.
    let crosses: Bool = Double(low) < isoValue && Double(high) > isoValue

    do
    {
      guard let well = try SKMetalWellSurface.constructWellSurfaceVertexBuffer(device: device, commandQueue: commandQueue, data: field, isovalue: isoValue, dimensions: dimensions, unitCell: unitCell) else
      {
        print("  \(size)³: well surface produced nothing")
        continue
      }

      let census = SKMetalWellSurface.census(of: well)

      // A marching-cubes triangle is confined to one voxel before the map. Afterwards a convex cap has expanded a
      // little; anything much larger is a blade left over from a jump the tests did not catch, and it is the thing
      // that shows up in a picture as a shard.
      let voxel: Double = min(simd_length(unitCell * SIMD3<Double>(1.0 / Double(size), 0, 0)),
                              simd_length(unitCell * SIMD3<Double>(0, 1.0 / Double(size), 0)),
                              simd_length(unitCell * SIMD3<Double>(0, 0, 1.0 / Double(size))))
      let vertices: UnsafeMutablePointer<SIMD4<Float>> = well.contents().assumingMemoryBound(to: SIMD4<Float>.self)
      var largest: Double = 0.0
      var oversized: Int = 0
      for triangle in 0..<census.total
      {
        let a: SIMD4<Float> = vertices[triangle * 9]
        let b: SIMD4<Float> = vertices[triangle * 9 + 3]
        let c: SIMD4<Float> = vertices[triangle * 9 + 6]
        if a == b && b == c { continue }
        func cartesian(_ v: SIMD4<Float>) -> SIMD3<Double> { return unitCell * SIMD3<Double>(Double(v.x), Double(v.y), Double(v.z)) }
        let area: Double = 0.5 * simd_length(simd_cross(cartesian(b) - cartesian(a), cartesian(c) - cartesian(a)))
        largest = max(largest, area)
        if area > 10.0 * voxel * voxel { oversized += 1 }
      }

      // Rejections split by where on the cell they happened. A seam in the sampled field shows up here and
      // nowhere else: it is confined to the shell of voxels wrapped round the cell boundary, so if the boundary
      // rate stands well above the interior rate the field is discontinuous where the cell wraps, and if the two
      // agree then whatever folding is left is the pore shape rather than the grid.
      var boundaryBad: Int = 0, boundaryAll: Int = 0
      var interiorBad: Int = 0, interiorAll: Int = 0
      for triangle in 0..<census.total
      {
        let corner: SIMD4<Float> = vertices[triangle * 9]
        let f: SIMD3<Float> = SIMD3<Float>(corner.x, corner.y, corner.z)
        let margin: Float = 2.0 / Float(size)
        let onBoundary: Bool = (0..<3).contains { f[$0] < margin || f[$0] > 1.0 - margin }
        let bad: Bool = Int(vertices[triangle * 9 + 2].x) != 0

        if onBoundary { boundaryAll += 1; if bad { boundaryBad += 1 } }
        else { interiorAll += 1; if bad { interiorBad += 1 } }
      }
      let boundaryRate: Double = boundaryAll > 0 ? 100.0 * Double(boundaryBad) / Double(boundaryAll) : 0
      let interiorRate: Double = interiorAll > 0 ? 100.0 * Double(interiorBad) / Double(interiorAll) : 0

      print(String(format: "  %d³ (grid %.1f to %.0f K%@, voxel %.3f Å): %@", size, low, high,
                   crosses ? "" : ", ISO DOES NOT CROSS", voxel, census.description))
      print(String(format: "        largest drawn triangle %.1f voxels², %d over 10 voxels²",
                   largest / (voxel * voxel), oversized))
      print(String(format: "        rejected %.1f%% within 2 voxels of the cell boundary vs %.1f%% inside (ratio %.1f)",
                   boundaryRate, interiorRate, interiorRate > 0 ? boundaryRate / interiorRate : Double.nan))

      // Dissects the blades. Marching cubes is a pure function of the field, so running it again gives the same
      // triangles in the same order, and lining the two buffers up recovers where each drawn triangle started
      // (the wall), where it ended (the well), and the normals its corners were fired along. Between them those
      // say what kind of thing a blade is: corners that walked very different distances is a tear the factor was
      // too loose for, similar walks along normals that fan wide apart is a crease in the wall spreading its
      // triangles across an arc, and a stretch with neither is something else again.
      if let wall = try SKMetalMarchingCubes.constructIsoSurfaceVertexBuffer(device: device, commandQueue: commandQueue, data: field, isovalue: isoValue, dimensions: dimensions)
      {
        let walls: UnsafeMutablePointer<SIMD4<Float>> = wall.contents().assumingMemoryBound(to: SIMD4<Float>.self)

        // How much the map stretched each drawn triangle, as the longest well edge against the longest wall
        // edge floored at a voxel, with the area carried at each stretch. Where the legitimate surface stops
        // and the crumple begins is a question about this distribution, not about taste.
        let edges: [Double] = [1.5, 2.0, 2.5, 3.0, 4.0, 6.0]
        var stretchCount: [Int] = [Int](repeating: 0, count: edges.count + 1)
        var stretchArea: [Double] = [Double](repeating: 0, count: edges.count + 1)
        for triangle in 0..<census.total
        {
          let a: SIMD4<Float> = vertices[triangle * 9]
          let b: SIMD4<Float> = vertices[triangle * 9 + 3]
          let c: SIMD4<Float> = vertices[triangle * 9 + 6]
          if a == b && b == c { continue }
          func cartesian(_ v: SIMD4<Float>) -> SIMD3<Double> { return unitCell * SIMD3<Double>(Double(v.x), Double(v.y), Double(v.z)) }
          func wallCartesian(_ corner: Int) -> SIMD3<Double>
          {
            let v: SIMD4<Float> = walls[triangle * 9 + corner * 3]
            return unitCell * SIMD3<Double>(Double(v.x), Double(v.y), Double(v.z))
          }
          let wellEdge: Double = max(simd_length(cartesian(b) - cartesian(a)), simd_length(cartesian(c) - cartesian(b)), simd_length(cartesian(a) - cartesian(c)))
          let wallEdge: Double = max(simd_length(wallCartesian(1) - wallCartesian(0)), simd_length(wallCartesian(2) - wallCartesian(1)), simd_length(wallCartesian(0) - wallCartesian(2)))
          let stretch: Double = wellEdge / max(wallEdge, voxel)
          let area: Double = 0.5 * simd_length(simd_cross(cartesian(b) - cartesian(a), cartesian(c) - cartesian(a)))
          let bucket: Int = edges.firstIndex(where: { stretch < $0 }) ?? edges.count
          stretchCount[bucket] += 1
          stretchArea[bucket] += area
        }
        let totalArea: Double = max(stretchArea.reduce(0, +), 1e-12)
        let labels: [String] = ["<1.5", "1.5-2", "2-2.5", "2.5-3", "3-4", "4-6", ">6"]
        let parts: [String] = (0..<stretchCount.count).map
        {
          String(format: "%@: %d (%.2f%% area)", labels[$0], stretchCount[$0], 100.0 * stretchArea[$0] / totalArea)
        }
        print("        stretch  " + parts.joined(separator: ", "))

        var shown: Int = 0
        for triangle in 0..<census.total where shown < 3
        {
          let a: SIMD4<Float> = vertices[triangle * 9]
          let b: SIMD4<Float> = vertices[triangle * 9 + 3]
          let c: SIMD4<Float> = vertices[triangle * 9 + 6]
          if a == b && b == c { continue }
          func cartesian(_ v: SIMD4<Float>) -> SIMD3<Double> { return unitCell * SIMD3<Double>(Double(v.x), Double(v.y), Double(v.z)) }
          let area: Double = 0.5 * simd_length(simd_cross(cartesian(b) - cartesian(a), cartesian(c) - cartesian(a)))
          guard area > 10.0 * voxel * voxel else { continue }

          var wallCorner: [SIMD3<Double>] = []
          var wellCorner: [SIMD3<Double>] = []
          var normal: [SIMD3<Double>] = []
          for corner in 0..<3
          {
            wallCorner.append(cartesian(walls[triangle * 9 + corner * 3]))
            wellCorner.append(cartesian(vertices[triangle * 9 + corner * 3]))
            let n: SIMD4<Float> = walls[triangle * 9 + corner * 3 + 1]
            normal.append(simd_normalize(SIMD3<Double>(Double(n.x), Double(n.y), Double(n.z))))
          }
          let walked: [Double] = (0..<3).map { simd_length(wellCorner[$0] - wallCorner[$0]) }
          let wallEdge: Double = max(simd_length(wallCorner[1] - wallCorner[0]), simd_length(wallCorner[2] - wallCorner[1]), simd_length(wallCorner[0] - wallCorner[2]))
          let wellEdge: Double = max(simd_length(wellCorner[1] - wellCorner[0]), simd_length(wellCorner[2] - wellCorner[1]), simd_length(wellCorner[0] - wellCorner[2]))
          let swing: Double = acos(max(-1.0, min(1.0, min(simd_dot(normal[0], normal[1]), min(simd_dot(normal[1], normal[2]), simd_dot(normal[0], normal[2])))))) * 180.0 / Double.pi

          print(String(format: "        blade %6d: %5.1f voxels², walks %.2f/%.2f/%.2f Å, wall edge %.2f Å -> well edge %.2f Å (stretch %.0fx), normals %3.0f° apart, at (%.2f, %.2f, %.2f)",
                       triangle, area / (voxel * voxel), walked[0], walked[1], walked[2], wallEdge, wellEdge,
                       wellEdge / max(wallEdge, 1e-6), swing, a.x, a.y, a.z))
          shown += 1
        }
      }
    }
    catch
    {
      print("  \(size)³: \(error)")
    }
  }
}

// ---------------------------------------------------------------------------------------------------------
// A framework from file.
// ---------------------------------------------------------------------------------------------------------

let arguments: [String] = CommandLine.arguments
if arguments.count > 1, arguments[1] != "lattice"
{
  let url: URL = URL(fileURLWithPath: arguments[1])
  let isoValues: [Double] = arguments.count > 2 ? arguments[2...].compactMap { Double($0) } : [0.0]

  let parser: SKCIFParser = try SKCIFParser(displayName: url.deletingPathExtension().lastPathComponent,
                                            data: try Data(contentsOf: url),
                                            onlyAsymmetricUnit: false,
                                            asMolecule: false,
                                            asProtein: false)
  try parser.startParsing()

  let parsed = parser.scene[0][0]
  guard let skCell = parsed.cell else
  {
    print("FAIL: \(url.lastPathComponent) has no cell")
    exit(1)
  }

  var positions: [SIMD3<Double>] = []
  var parameters: [SIMD2<Double>] = []
  var missing: Set<String> = []
  for atom in parsed.atoms
  {
    let element: String = PredefinedElements.sharedInstance.elementSet[atom.elementIdentifier].chemicalSymbol
    guard let potential = lennardJones[element] else { missing.insert(element); continue }
    positions.append(atom.position)
    parameters.append(potential)
  }
  if !missing.isEmpty
  {
    print("note: no Lennard-Jones parameters for \(missing.sorted().joined(separator: ", ")); those atoms were left out")
  }

  for isoValue in isoValues
  {
    probeFramework(url.lastPathComponent, positions: positions, parameters: parameters, skCell: skCell, isoValue: isoValue)
  }
}
else
{
  // -------------------------------------------------------------------------------------------------------
  // A porous framework, so that the same question can be asked of a landscape that actually has a void in it.
  // Silicon on a simple cubic lattice: wide cages at the cell centres, necks through the faces, and a helium
  // probe gets a landscape whose minimum is well below zero, which is what a real zeolite gives.
  // -------------------------------------------------------------------------------------------------------

  for spacing in [5.5, 6.0, 7.0, 9.0, 12.0]
  {
    let skCell: SKCell = SKCell(unitCell: double3x3([SIMD3<Double>(spacing, 0, 0),
                                                     SIMD3<Double>(0, spacing, 0),
                                                     SIMD3<Double>(0, 0, spacing)]))
    probeFramework(String(format: "cubic lattice, %.1f Å spacing", spacing),
                   positions: [SIMD3<Double>(0, 0, 0)],
                   parameters: [lennardJones["Si"]!],
                   skCell: skCell,
                   isoValue: 0.0)
  }
}
