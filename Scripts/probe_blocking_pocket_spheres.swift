// Checks the sphere instances and the material that the renderer draws the blocking pockets with.
//
// Three things are worth checking here. The instances are reached through RKRenderBlockingPocketsSource,
// which only a Structure conforms to, so the cast has to land on the stored properties of the structure.
// The pockets are stored as fractional positions, so the centres have to come out in Cartesian
// coordinates and be repeated over the cell replicas. And the material now travels in a uniform rather
// than per instance, so it has to reach RKBlockingPocketUniforms from the structure and stay translucent.
//
//   swiftc -O Scripts/probe_blocking_pocket_spheres.swift -o /tmp/probe_pocket_spheres \
//       -F ~/Library/Developer/Xcode/DerivedData/iRASPA-<hash>/Build/Products/Debug
//   /tmp/probe_pocket_spheres
//
import Foundation
import simd
import AppKit
import iRASPAKit
import RenderKit
import SymmetryKit

var failures: [String] = []

func check(_ condition: Bool, _ message: String)
{
  if condition
  {
    print("ok: \(message)")
  }
  else
  {
    failures.append(message)
    print("FAIL: \(message)")
  }
}

// A 20x30x40 orthorhombic cell keeps the fractional-to-Cartesian conversion easy to read back.
let crystal: Crystal = Crystal()
crystal.cell = SKCell(a: 20.0, b: 30.0, c: 40.0, alpha: 0.5 * Double.pi, beta: 0.5 * Double.pi, gamma: 0.5 * Double.pi)
crystal.blockingPockets = [SIMD4<Double>(0.5, 0.5, 0.5, 2.5), SIMD4<Double>(0.25, 0.0, 0.75, 1.25)]

let source: RKRenderBlockingPocketsSource = crystal

check(source.drawBlockingPockets == false, "a structure does not draw its pockets until asked")
crystal.drawBlockingPockets = true
check(source.drawBlockingPockets == true, "the draw flag reaches the renderer through the protocol")

let instances: [RKInPerInstanceAttributesAtoms] = source.renderBlockingPockets
check(instances.count == 3, "the interior pocket is one sphere and the face pocket wraps once, got \(instances.count)")

// (0.5,0.5,0.5) of a 20x30x40 cell is its centre, and the radius is used unchanged.
if let first: RKInPerInstanceAttributesAtoms = instances.first(where: {abs($0.position.x - 10.0) < 1.0e-4 && abs($0.position.y - 15.0) < 1.0e-4 && abs($0.position.z - 20.0) < 1.0e-4})
{
  check(abs(first.scale.x - 2.5) < 1.0e-4, "the sphere has the radius the pocket was read with, got \(first.scale.x)")
}
else
{
  check(false, "the first pocket sits at the centre of the cell")
}

check(instances.contains(where: {abs($0.position.x - 5.0) < 1.0e-4 && abs($0.position.y) < 1.0e-4 && abs($0.position.z - 30.0) < 1.0e-4}),
      "the second pocket sits at (5,0,30)")
check(instances.contains(where: {abs($0.position.x - 5.0) < 1.0e-4 && abs($0.position.y - 30.0) < 1.0e-4 && abs($0.position.z - 30.0) < 1.0e-4}),
      "the second pocket wraps to the opposite b-face at (5,30,30)")

// A pocket at a corner sticks out of three faces, so it is drawn at all eight corners of the cell.
crystal.blockingPockets = [SIMD4<Double>(0.0, 0.0, 0.0, 3.0)]
let corner: [RKInPerInstanceAttributesAtoms] = source.renderBlockingPockets
check(corner.count == 8, "a corner pocket wraps to all eight corners, got \(corner.count)")
check(corner.contains(where: {abs($0.position.x) < 1.0e-4 && abs($0.position.y) < 1.0e-4 && abs($0.position.z) < 1.0e-4}),
      "the corner pocket is drawn at the origin")
check(corner.contains(where: {abs($0.position.x - 20.0) < 1.0e-4 && abs($0.position.y - 30.0) < 1.0e-4 && abs($0.position.z - 40.0) < 1.0e-4}),
      "the corner pocket wraps to the opposite corner at (20,30,40)")

// A sphere larger than a cell edge wraps more than once along that edge.
crystal.blockingPockets = [SIMD4<Double>(0.5, 0.5, 0.5, 25.0)]
let oversized: [RKInPerInstanceAttributesAtoms] = source.renderBlockingPockets
let oversizedX: [Float] = oversized.map{$0.position.x}.sorted()
check(oversizedX.contains(where: {abs($0 - (-10.0)) < 1.0e-3}) && oversizedX.contains(where: {abs($0 - 10.0) < 1.0e-3}) && oversizedX.contains(where: {abs($0 - 30.0) < 1.0e-3}),
      "a 25 Å pocket in a 20 Å cell wraps to x = -10, 10 and 30, got \(oversizedX)")

crystal.blockingPockets = [SIMD4<Double>(0.5, 0.5, 0.5, 2.5), SIMD4<Double>(0.25, 0.0, 0.75, 1.25)]

// The pockets are periodic features of the framework, so they follow the replicas the atoms do.
crystal.cell.maximumReplica = SIMD3<Int32>(1, 0, 1)
let replicated: [RKInPerInstanceAttributesAtoms] = source.renderBlockingPockets
check(replicated.contains(where: {abs($0.position.x - 30.0) < 1.0e-4 && abs($0.position.z - 60.0) < 1.0e-4}),
      "the first pocket is repeated into the far replica at (30,15,60)")
check(replicated.contains(where: {abs($0.position.x - 5.0) < 1.0e-4 && abs($0.position.y - 30.0) < 1.0e-4 && abs($0.position.z - 30.0) < 1.0e-4}),
      "the face pocket still wraps to the far b-face of the replica box")

// A structure without pockets must not hand the renderer anything to draw.
let bare: Crystal = Crystal()
bare.drawBlockingPockets = true
check((bare as RKRenderBlockingPocketsSource).renderBlockingPockets.isEmpty, "a structure without pockets draws no spheres")

// The material reaches the shader through a uniform buffer that is indexed per structure, so its stride
// has to stay a multiple of 256 for Metal to accept the offset on iOS.
check(MemoryLayout<RKBlockingPocketUniforms>.stride % 256 == 0,
      "the uniform stride is 256-byte aligned, got \(MemoryLayout<RKBlockingPocketUniforms>.stride)")

let chosen: NSColor = NSColor(red: 0.25, green: 0.5, blue: 0.75, alpha: 1.0)
crystal.blockingPocketsFrontSideDiffuseColor = chosen
crystal.blockingPocketsFrontSideDiffuseIntensity = 1.0
crystal.blockingPocketsFrontSideShininess = 32.0
crystal.blockingPocketsFrontSideHDR = false

// The renderer works in generic RGB, so the components shift with the colour space just as they do for
// every other material; what matters is that the colour the well was given is the one that arrives.
let expected: NSColor = chosen.usingColorSpace(NSColorSpace.genericRGB)!
let uniforms: RKBlockingPocketUniforms = RKBlockingPocketUniforms(structure: crystal)
check(abs(Double(uniforms.diffuse.x) - expected.redComponent) < 1.0e-3 &&
      abs(Double(uniforms.diffuse.y) - expected.greenComponent) < 1.0e-3 &&
      abs(Double(uniforms.diffuse.z) - expected.blueComponent) < 1.0e-3,
      "the diffuse colour of the material reaches the uniforms, got \(uniforms.diffuse.x), \(uniforms.diffuse.y), \(uniforms.diffuse.z)")
check(uniforms.diffuse.w > 0.0 && uniforms.diffuse.w < 1.0, "the material is translucent, got an opacity of \(uniforms.diffuse.w)")
check(abs(uniforms.shininess - 32.0) < 1.0e-4, "the shininess reaches the uniforms, got \(uniforms.shininess)")
check(uniforms.hdr == 0, "high dynamic range can be switched off, got \(uniforms.hdr)")

// Imported volumetric data has no framework, so it must not be asked for pockets at all.
check(!(VTKVolumetricData.self is RKRenderBlockingPocketsSource.Type), "imported volumetric data is not a blocking pockets source")

if failures.isEmpty
{
  print("\nall checks passed")
}
else
{
  fputs("\n\(failures.count) check(s) failed\n", stderr)
  exit(1)
}
