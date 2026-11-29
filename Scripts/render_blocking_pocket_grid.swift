// Renders the adsorption isosurface of a framework with the blocking pockets left out and then applied, so
// that the shape the mask cuts out of the surface can be looked at.
//
// The numbers in Scripts/probe_blocking_pocket_grid.swift already say that the right grid points are masked.
// What a picture adds is how the cut looks: the mask is a step from a pore energy to the overlap energy
// between two neighbouring grid points, so marching cubes has nothing to interpolate and puts the seam on
// the grid rather than on the sphere. This renders both so the faceting can be judged, and reports the drop
// in the number of triangles.
//
// Usage: render_blocking_pocket_grid <input.cif> <output-directory> [pocket-radius]

import Foundation
import AppKit
import Metal
import iRASPAKit
import SymmetryKit
import SimulationKit
import RenderKit

let inputPath: String = CommandLine.arguments[1]
let outputDirectory: String = CommandLine.arguments[2]
let pocketRadius: Double = CommandLine.arguments.count > 3 ? Double(CommandLine.arguments[3])! : 2.0

let url: URL = URL(fileURLWithPath: inputPath)
let displayName: String = (url.lastPathComponent as NSString).deletingPathExtension
guard let data: Data = try? Data(contentsOf: url) else {fatalError("cannot read \(inputPath)")}

let size: CGSize = CGSize(width: 700, height: 700)
guard let device: MTLDevice = MTLCreateSystemDefaultDevice() else {fatalError("no Metal device")}

let colorSets: SKColorSets = SKColorSets()
let forceFieldSets: SKForceFieldSets = SKForceFieldSets()

// Each render gets its own project and renderer: the isosurface is cached per structure, and applying the
// pockets has to be seen from a clean start rather than through an entry the previous render left behind.
func render(name: String, applyBlockingPockets: Bool, method: RKEnergySurfaceType = .isoSurface) -> (NSBitmapImageRep, Int)
{
  let parser: SKCIFParser = try! SKCIFParser(displayName: displayName, data: data, onlyAsymmetricUnit: false, asMolecule: false, asProtein: false)
  try! parser.startParsing()

  let project: ProjectStructureNode = ProjectStructureNode(name: displayName, sceneList: SceneList(name: displayName, scenes: [Scene(parser: parser.scene)]))
  let structures: [Structure] = project.sceneList.allObjects.compactMap({$0 as? Structure})
  guard !structures.isEmpty else {fatalError("no structures in \(inputPath)")}
  structures.forEach{$0.setRepresentationStyle(style: .default, colorSets: colorSets)}
  structures.forEach{$0.setRepresentationForceField(forceField: "Default", forceFieldSets: forceFieldSets)}

  for structure in structures
  {
    structure.drawBlockingPockets = false
    structure.drawAdsorptionSurface = true
    structure.adsorptionSurfaceRenderingMethod = method
    structure.adsorptionSurfaceOpacity = 1.0

    // The pocket goes where the deepest well is, so that it lands in pore rather than in a wall whatever
    // framework is passed in, and the trim goes at a quarter of that depth, where the surface is a shell
    // round the pore rather than a sliver at the bottom of the well.
    let grid: [Float] = (structure as? RKRenderVolumetricDataSource)?.gridData ?? []
    guard let deepest: Int = grid.indices.min(by: {grid[$0] < grid[$1]}) else {continue}
    let side: Int = Int(pow(2.0, Double(structure.encompassingPowerOfTwoCubicGridSize)))
    let position: SIMD3<Double> = SIMD3<Double>(Double(deepest % side) / Double(side),
                                               Double((deepest / side) % side) / Double(side),
                                               Double(deepest / (side * side)) / Double(side))
    structure.blockingPockets = [SIMD4<Double>(position.x, position.y, position.z, pocketRadius)]
    structure.applyBlockingPockets = applyBlockingPockets
    structure.adsorptionSurfaceIsoValue = 0.25 * Double(grid[deepest])
  }

  project.renderBackgroundType = .color
  project.renderBackgroundColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  project.renderBackgroundImage = project.drawGradientCGImage()
  project.setInitialSelectionIfNeeded()

  let camera: RKCamera = RKCamera()
  camera.resetForNewBoundingBox(project.renderBoundingBox)
  camera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
  camera.resetCameraDistance()

  let renderer: MetalRenderer = MetalRenderer(device: device, size: size, dataSource: project, camera: camera)
  renderer.reloadRenderData(device: device)

  guard let pictureData: Data = renderer.renderPicture(device: device,
                                                       size: size,
                                                       imagePhysicalSizeInInches: project.renderImagePhysicalSizeInInches,
                                                       camera: camera,
                                                       imageQuality: RKImageQuality.rgb_8_bits,
                                                       renderQuality: .picture,
                                                       renderMode: .rasterization,
                                                       pathTracerSettings: RKPathTracerSettings(sampleCount: 1, maximumBounces: 1, samplesPerDispatch: 1, ambientOcclusionStrength: 1.0)),
        let bitmap: NSBitmapImageRep = NSBitmapImageRep(data: pictureData),
        let png: Data = bitmap.representation(using: .png, properties: [:])
  else
  {
    fatalError("FAILED to render \(name)")
  }
  try! png.write(to: URL(fileURLWithPath: outputDirectory + "/" + name + ".png"))

  let triangles: Int = structures.reduce(0, {$0 + $1.adsorptionSurfaceNumberOfTriangles})
  print("wrote \(name).png, \(triangles) triangles, iso \(structures[0].adsorptionSurfaceIsoValue) K")
  return (bitmap, triangles)
}

let (without, trianglesWithout): (NSBitmapImageRep, Int) = render(name: "pocket_grid_off", applyBlockingPockets: false)
let (with, trianglesWith): (NSBitmapImageRep, Int) = render(name: "pocket_grid_on", applyBlockingPockets: true)

// The volume rendering samples the same grid through a transfer function rather than extracting a level set,
// so it is the other half of what the mask has to show up in.
let (volumeWithout, _): (NSBitmapImageRep, Int) = render(name: "pocket_volume_off", applyBlockingPockets: false, method: .volumeRendering)
let (volumeWith, _): (NSBitmapImageRep, Int) = render(name: "pocket_volume_on", applyBlockingPockets: true, method: .volumeRendering)

var failures: [String] = []
func check(_ condition: Bool, _ message: String)
{
  print("\(condition ? "ok" : "FAIL"): \(message)")
  if !condition {failures.append(message)}
}

check(trianglesWithout > 0, "the framework has an isosurface to cut into, \(trianglesWithout) triangles")
check(trianglesWith != trianglesWithout, "applying the pockets changes the surface, \(trianglesWithout) triangles against \(trianglesWith)")

func luminance(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> Double
{
  guard let color: NSColor = bitmap.colorAt(x: x, y: y) else {return 0.0}
  return 0.2126 * Double(color.redComponent) + 0.7152 * Double(color.greenComponent) + 0.0722 * Double(color.blueComponent)
}

func fractionChanged(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double
{
  var changed: Int = 0
  for y in 0..<Int(size.height)
  {
    for x in 0..<Int(size.width)
    {
      if abs(luminance(a, x, y) - luminance(b, x, y)) > 0.02 {changed += 1}
    }
  }
  return Double(changed) / (size.width * size.height)
}

let isosurfaceFraction: Double = fractionChanged(with, without)
print(String(format: "the mask changed %.1f%% of the isosurface frame", 100.0 * isosurfaceFraction))
check(isosurfaceFraction > 0.005, "the cut is visible in the isosurface")

let volumeFraction: Double = fractionChanged(volumeWith, volumeWithout)
print(String(format: "the mask changed %.1f%% of the volume-rendered frame", 100.0 * volumeFraction))
check(volumeFraction > 0.005, "the cut is visible in the volume rendering")

if failures.isEmpty
{
  print("\nall checks passed")
}
else
{
  fputs("\n\(failures.count) check(s) failed\n", stderr)
  exit(1)
}
