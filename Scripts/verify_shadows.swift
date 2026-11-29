// Checks that the shadows the rasterizer now traces are the ones the path tracer has always drawn.
//
// Three things are worth being sure of, and none of them can be settled by looking at the code:
//
//   1. With an off-axis rig the shadowed raster image differs from the unshadowed one. If it does
//      not, the mask is not reaching the shaders.
//   2. Turning shadows on moves the raster image towards the traced one rather than away from it.
//      The two will never meet, the tracer also carrying indirect light, but the gap should close.
//   3. With the light on the camera nothing changes, because a light at the eye cannot be blocked
//      from anything the eye can see. This is the one prediction the physics makes outright, so a
//      failure here means the mask is wrong rather than merely different.
//
//   swiftc -O Scripts/verify_shadows.swift -F ./build/Debug \
//     -Xlinker -rpath -Xlinker ./build/Debug -o /tmp/verify_shadows
//   /tmp/verify_shadows Scripts/materials_sample.cif /tmp/shadows
//
import Foundation
import AppKit
import Metal
import iRASPAKit
import SymmetryKit
import SimulationKit
import RenderKit

let inputPath: String = CommandLine.arguments[1]
let outputDirectory: String = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : NSTemporaryDirectory()
try? FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)

let url: URL = URL(fileURLWithPath: inputPath)
let displayName: String = (url.lastPathComponent as NSString).deletingPathExtension
guard let data: Data = try? Data(contentsOf: url) else {fatalError("cannot read \(inputPath)")}

let parser: SKCIFParser = try! SKCIFParser(displayName: displayName, data: data, onlyAsymmetricUnit: false, asMolecule: false)
try! parser.startParsing()

let scene: Scene = Scene(parser: parser.scene)
let project: ProjectStructureNode = ProjectStructureNode(name: displayName, sceneList: SceneList(name: displayName, scenes: [scene]))

let colorSets: SKColorSets = SKColorSets()
let forceFieldSets: SKForceFieldSets = SKForceFieldSets()
let structures: [Structure] = project.sceneList.allObjects.compactMap({$0 as? Structure})

structures.forEach{$0.setRepresentationStyle(style: Structure.RepresentationStyle.default, colorSets: colorSets)}
structures.forEach{$0.setRepresentationForceField(forceField: "Default", forceFieldSets: forceFieldSets)}
// space filling: full-size spheres that stand in each other's light, which is the case shadows are for
structures.forEach{$0.atomScaleFactor = 1.0}
structures.forEach{$0.drawBonds = false}

project.renderBackgroundType = .color
project.renderBackgroundColor = NSColor.white
project.renderBackgroundImage = project.drawGradientCGImage()
project.setInitialSelectionIfNeeded()

let size: CGSize = CGSize(width: 600, height: 600)
guard let device: MTLDevice = MTLCreateSystemDefaultDevice() else {fatalError("no Metal device")}
guard MetalPathTracerShader.isSupported(device: device) else {fatalError("\(device.name) cannot trace rays")}

let camera: RKCamera = RKCamera()
camera.resetForNewBoundingBox(project.renderBoundingBox)
camera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
camera.resetCameraDistance()

/// A rendered image as luminance per pixel, plus which pixels are the structure rather than the
/// white background.
struct Image
{
  let luminance: [Double]
  let isStructure: [Bool]
  let count: Int
}

func render(shadows: Bool, rayTraced: Bool, name: String) -> Image
{
  project.renderShadows = shadows

  let renderer: MetalRenderer = MetalRenderer(device: device, size: size, dataSource: project, camera: camera)
  renderer.buildStructureUniforms(device: device)

  let settings: RKPathTracerSettings = RKPathTracerSettings(sampleCount: 256,
                                                            maximumBounces: 2,
                                                            samplesPerDispatch: 16,
                                                            ambientOcclusionStrength: 0.0)

  guard let pictureData: Data = renderer.renderPicture(device: device,
                                                       size: size,
                                                       imagePhysicalSizeInInches: project.renderImagePhysicalSizeInInches,
                                                       camera: camera,
                                                       imageQuality: RKImageQuality.rgb_8_bits,
                                                       renderQuality: RKRenderQuality.picture,
                                                       renderMode: rayTraced ? RKRenderMode.rayTracing : RKRenderMode.rasterization,
                                                       pathTracerSettings: settings),
        let bitmap: NSBitmapImageRep = NSBitmapImageRep(data: pictureData) else {fatalError("could not render \(name)")}

  if let png: Data = bitmap.representation(using: NSBitmapImageRep.FileType.png, properties: [:])
  {
    try? png.write(to: URL(fileURLWithPath: outputDirectory + "/" + name + ".png"))
  }

  let width: Int = bitmap.pixelsWide
  let height: Int = bitmap.pixelsHigh
  var luminance: [Double] = Array(repeating: 0.0, count: width * height)
  var isStructure: [Bool] = Array(repeating: false, count: width * height)

  for y in 0..<height
  {
    for x in 0..<width
    {
      guard let colour: NSColor = bitmap.colorAt(x: x, y: y) else {continue}
      let r: Double = Double(colour.redComponent)
      let g: Double = Double(colour.greenComponent)
      let b: Double = Double(colour.blueComponent)
      let index: Int = y * width + x
      luminance[index] = 0.2126 * r + 0.7152 * g + 0.0722 * b
      // the background is pure white, so anything appreciably off white is the structure
      isStructure[index] = (r < 0.97 || g < 0.97 || b < 0.97)
    }
  }

  return Image(luminance: luminance, isStructure: isStructure, count: width * height)
}

/// Pixels that both images agree are structure, which is where a comparison means anything.
func sharedPixels(_ a: Image, _ b: Image) -> [Int]
{
  return (0..<a.count).filter{a.isStructure[$0] && b.isStructure[$0]}
}

func meanAbsoluteDifference(_ a: Image, _ b: Image, over pixels: [Int]) -> Double
{
  guard pixels.count > 0 else {return 0.0}
  return pixels.reduce(0.0){$0 + abs(a.luminance[$1] - b.luminance[$1])} / Double(pixels.count)
}

/// How much of the structure a change actually touched, and by how much where it did.
func report(_ before: Image, _ after: Image, threshold: Double) -> (fraction: Double, meanDarkening: Double)
{
  let pixels: [Int] = sharedPixels(before, after)
  guard pixels.count > 0 else {return (0.0, 0.0)}
  let changed: [Int] = pixels.filter{before.luminance[$0] - after.luminance[$0] > threshold}
  let darkening: Double = changed.reduce(0.0){$0 + (before.luminance[$1] - after.luminance[$1])}
  return (Double(changed.count) / Double(pixels.count),
          changed.count > 0 ? darkening / Double(changed.count) : 0.0)
}

var failures: [String] = []

// -- an off-axis rig, where shadows are possible ----------------------------------------------
project.setLightStyle(RKLightStyle.default)
print("light style: \(project.renderLightStyle.displayName)")

let plain: Image = render(shadows: false, rayTraced: false, name: "01_raster_no_shadows")
let shadowed: Image = render(shadows: true, rayTraced: false, name: "02_raster_shadows")
let traced: Image = render(shadows: false, rayTraced: true, name: "03_traced")

let changed: (fraction: Double, meanDarkening: Double) = report(plain, shadowed, threshold: 2.0 / 255.0)
print(String(format: "shadows darkened %.1f%% of the structure by %.0f/255 on average",
             100.0 * changed.fraction, 255.0 * changed.meanDarkening))
if changed.fraction < 0.01
{
  failures.append("shadows changed almost nothing: the mask is probably not reaching the shaders")
}

let pixels: [Int] = sharedPixels(plain, traced).filter{shadowed.isStructure[$0]}
let gapWithout: Double = meanAbsoluteDifference(plain, traced, over: pixels)
let gapWith: Double = meanAbsoluteDifference(shadowed, traced, over: pixels)
print(String(format: "distance to the traced image: %.1f/255 without shadows, %.1f/255 with",
             255.0 * gapWithout, 255.0 * gapWith))
if gapWith >= gapWithout
{
  failures.append("shadows moved the raster image away from the traced one rather than towards it")
}

// -- the camera light, where a shadow is impossible ---------------------------------------------
project.setLightStyle(RKLightStyle.camera)
print("light style: \(project.renderLightStyle.displayName)")

let cameraPlain: Image = render(shadows: false, rayTraced: false, name: "04_camera_no_shadows")
let cameraShadowed: Image = render(shadows: true, rayTraced: false, name: "05_camera_shadows")

let cameraChanged: (fraction: Double, meanDarkening: Double) = report(cameraPlain, cameraShadowed, threshold: 2.0 / 255.0)
print(String(format: "with the camera light, shadows darkened %.2f%% of the structure",
             100.0 * cameraChanged.fraction))
if cameraChanged.fraction > 0.01
{
  failures.append("the camera light cast shadows, which it cannot do: the mask is wrong")
}

print("")
if failures.isEmpty
{
  print("PASSED")
}
else
{
  failures.forEach{print("FAILED: \($0)")}
  exit(1)
}
