// Compares the two occlusion estimates behind the ambient-occlusion strength slider: the baked
// map the rasterizer samples, and the escape fraction the path tracer measures. Both are meant to
// be the same quantity, so a disagreement here explains why the slider moves one renderer much
// further than the other.
//
// The debug views write their value straight into a bgra8Unorm target through a device RGB colour
// space, so a byte of 255 is a value of 1.0 with no gamma in between.
//
// Usage: measure_ribbon_ao <input.cif> <output-directory>

import Foundation
import AppKit
import Metal
import iRASPAKit
import SymmetryKit
import SimulationKit
import RenderKit

let inputPath: String = CommandLine.arguments[1]
let outputDirectory: String = CommandLine.arguments[2]

let url: URL = URL(fileURLWithPath: inputPath)
let displayName: String = (url.lastPathComponent as NSString).deletingPathExtension
guard let data: Data = try? Data(contentsOf: url) else {fatalError("cannot read \(inputPath)")}

let parser: SKParser
switch url.pathExtension
{
case "cif", "mmcif":
  parser = try! SKCIFParser(displayName: displayName, data: data, onlyAsymmetricUnit: false, asMolecule: false, asProtein: true)
case "pdb":
  parser = try! SKPDBParser(displayName: displayName, data: data, onlyAsymmetricUnitMolecule: false, asMolecule: false, asProtein: true)
default:
  fatalError("unsupported file type")
}
try! parser.startParsing()

let scene: Scene = Scene(parser: parser.scene)
let sceneList: SceneList = SceneList(name: displayName, scenes: [scene])
let project: ProjectStructureNode = ProjectStructureNode(name: displayName, sceneList: sceneList)

let colorSets: SKColorSets = SKColorSets()
let forceFieldSets: SKForceFieldSets = SKForceFieldSets()
let structures: [Structure] = project.sceneList.allObjects.compactMap({$0 as? Structure})
structures.forEach{$0.setRepresentationStyle(style: .default, colorSets: colorSets)}
structures.forEach{$0.setRepresentationForceField(forceField: "Default", forceFieldSets: forceFieldSets)}

// ribbons on their own, as in the reported view, which also keeps the atoms out of the bake since
// it only takes them as occluders while they are drawn
structures.forEach{$0.drawAtoms = false}

var editors: [ProteinRibbonStructureEditor] = []
for structure in structures
{
  if let editor: ProteinRibbonStructureEditor = structure as? ProteinRibbonStructureEditor
  {
    editor.drawRibbon = true
    editor.applyFancyRibbonAppearance()
    editors.append(editor)
  }
}
print("structures: \(structures.count), of which ribbon capable: \(editors.count)")

project.renderBackgroundType = .color
project.renderBackgroundColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
project.renderBackgroundImage = project.drawGradientCGImage()
project.setInitialSelectionIfNeeded()

let size: CGSize = CGSize(width: 900, height: 900)
guard let device: MTLDevice = MTLCreateSystemDefaultDevice() else {fatalError("no Metal device")}

let camera: RKCamera = RKCamera()
camera.resetForNewBoundingBox(project.renderBoundingBox)
camera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
camera.resetCameraDistance()

let renderer: MetalRenderer = MetalRenderer(device: device, size: size, dataSource: project, camera: camera)

func render(debug: RibbonAODebugMode = .off,
            rayTraced: Bool = false,
            occlusionStrength: Double = 1.0,
            name: String) -> NSBitmapImageRep?
{
  renderer.ribbonAODebugMode = debug
  project.renderAmbientOcclusionStrength = occlusionStrength
  // the rasterizer reads the strength out of the structure uniforms, which the application rebuilds
  // when the setting changes
  renderer.buildStructureUniforms(device: device)
  let settings: RKPathTracerSettings = RKPathTracerSettings(sampleCount: 1024,
                                                            maximumBounces: 2,
                                                            samplesPerDispatch: 16,
                                                            ambientOcclusionStrength: Float(occlusionStrength))
  guard let pictureData: Data = renderer.renderPicture(device: device,
                                                       size: size,
                                                       imagePhysicalSizeInInches: project.renderImagePhysicalSizeInInches,
                                                       camera: camera,
                                                       imageQuality: RKImageQuality.rgb_8_bits,
                                                       renderQuality: .picture,
                                                       renderMode: rayTraced ? .rayTracing : .rasterization,
                                                       pathTracerSettings: settings)
  else
  {
    print("FAILED to render \(name)")
    return nil
  }
  try! pictureData.write(to: URL(fileURLWithPath: outputDirectory + "/" + name + ".tiff"))
  return NSBitmapImageRep(data: pictureData)
}

func saturation(_ color: NSColor) -> Double
{
  return max(color.redComponent, max(color.greenComponent, color.blueComponent)) -
         min(color.redComponent, min(color.greenComponent, color.blueComponent))
}

// the base-colour view paints every ribbon pixel in its saturated coil, helix or sheet colour and
// leaves the background alone, so it says which pixels of the other views to read
guard let maskImage: NSBitmapImageRep = render(debug: .baseColor, name: "ribbon_base_color") else {exit(1)}
var ribbonPixels: [(x: Int, y: Int)] = []
for y in 0..<maskImage.pixelsHigh
{
  for x in 0..<maskImage.pixelsWide
  {
    guard let masked: NSColor = maskImage.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else {continue}
    // a generous threshold keeps the antialiased outline, where the ribbon colour is blended into
    // the background, out of the statistics
    guard saturation(masked) > 0.4 else {continue}
    ribbonPixels.append((x: x, y: y))
  }
}
guard ribbonPixels.count > 0 else {print("no ribbon pixels found: is the ribbon being drawn?"); exit(1)}
print("ribbon pixels: \(ribbonPixels.count)")

func report(_ label: String, _ values: [Double])
{
  guard values.count > 0 else {print("  \(label): no samples"); return}
  let sorted: [Double] = values.sorted()
  func percentile(_ fraction: Double) -> Double
  {
    return sorted[min(max(Int(fraction * Double(sorted.count - 1)), 0), sorted.count - 1)]
  }
  let mean: Double = sorted.reduce(0.0, +) / Double(sorted.count)
  print(String(format: "  %@  mean %.3f   p05 %.3f  p25 %.3f  median %.3f  p75 %.3f  p95 %.3f",
               label.padding(toLength: 34, withPad: " ", startingAt: 0),
               mean, percentile(0.05), percentile(0.25), percentile(0.50), percentile(0.75), percentile(0.95)))
}

func grey(_ image: NSBitmapImageRep, _ pixel: (x: Int, y: Int)) -> Double?
{
  guard let color: NSColor = image.colorAt(x: pixel.x, y: pixel.y)?.usingColorSpace(.deviceRGB) else {return nil}
  return (color.redComponent + color.greenComponent + color.blueComponent) / 3.0
}

// -- what the rasterizer's baked map says ---------------------------------------------------------
guard let mapImage: NSBitmapImageRep = render(debug: .sampledAO, name: "ribbon_ao_map") else {exit(1)}
print("")
print("occlusion the baked map reports")
report("baked map", ribbonPixels.compactMap({grey(mapImage, $0)}))

// -- how far the slider moves each renderer ------------------------------------------------------
guard let rasterOff: NSBitmapImageRep = render(occlusionStrength: 0.0, name: "raster_strength_0"),
      let rasterOn: NSBitmapImageRep = render(occlusionStrength: 1.0, name: "raster_strength_1"),
      let tracedOff: NSBitmapImageRep = render(rayTraced: true, occlusionStrength: 0.0, name: "traced_strength_0"),
      let tracedOn: NSBitmapImageRep = render(rayTraced: true, occlusionStrength: 1.0, name: "traced_strength_1")
else {exit(1)}

print("")
print("brightness of the ribbon, and what the slider does to it")
report("rasterized, strength 0", ribbonPixels.compactMap({grey(rasterOff, $0)}))
report("rasterized, strength 1", ribbonPixels.compactMap({grey(rasterOn, $0)}))
report("path traced, strength 0", ribbonPixels.compactMap({grey(tracedOff, $0)}))
report("path traced, strength 1", ribbonPixels.compactMap({grey(tracedOn, $0)}))

// -- the tracer's own occlusion, read out through the slider --------------------------------------
// With no material ambient the shaded colour is the direct term alone, so undoing the tone map and
// dividing the two renders recovers the factor the tracer applied, which is its escape fraction.
// This needs a direct term to divide, so it cannot be done for an ambient-only material.
guard let firstEditor: ProteinRibbonStructureEditor = editors.first,
      firstEditor.ribbonDiffuseIntensity > 0.0 else
{
  print("")
  print("the ribbon material is ambient only, so there is no direct term to recover the tracer's")
  print("occlusion from; occlusion reaches the colour through the ambient term in both renderers")
  print("wrote the renders to \(outputDirectory)")
  exit(0)
}
let exposure: Double = firstEditor.ribbonHDRExposure
editors.forEach{$0.ribbonAmbientIntensity = 0.0}

guard let barelyLit: NSBitmapImageRep = render(rayTraced: true, occlusionStrength: 0.0, name: "traced_noambient_strength_0"),
      let occluded: NSBitmapImageRep = render(rayTraced: true, occlusionStrength: 1.0, name: "traced_noambient_strength_1")
else {exit(1)}

func radiance(_ image: NSBitmapImageRep, _ pixel: (x: Int, y: Int)) -> Double?
{
  guard let value: Double = grey(image, pixel) else {return nil}
  // the tone map is 1 - exp2(-radiance * exposure); a saturated pixel carries no information
  guard value < 0.985 else {return nil}
  return -log2(1.0 - value) / exposure
}

var tracedVisibility: [Double] = []
var paired: [(baked: Double, traced: Double)] = []
for pixel in ribbonPixels
{
  guard let unoccluded: Double = radiance(barelyLit, pixel),
        let darkened: Double = radiance(occluded, pixel),
        unoccluded > 0.02 else {continue}
  let traced: Double = min(darkened / unoccluded, 1.0)
  tracedVisibility.append(traced)
  if let baked: Double = grey(mapImage, pixel)
  {
    paired.append((baked: baked, traced: traced))
  }
}

print("")
print("occlusion the path tracer measures, recovered from the same two renders")
report("traced escape fraction", tracedVisibility)

// A near-constant ratio would mean the two agree about which points are enclosed and disagree only
// about the scale; a scattered ratio would mean they disagree about the geometry itself.
report("baked / traced, per pixel", paired.map({$0.baked / max($0.traced, 1.0e-3)}))

let bakedMean: Double = paired.reduce(0.0, {$0 + $1.baked}) / Double(paired.count)
let tracedMean: Double = paired.reduce(0.0, {$0 + $1.traced}) / Double(paired.count)
var covariance: Double = 0.0
var bakedVariance: Double = 0.0
var tracedVariance: Double = 0.0
for sample in paired
{
  covariance += (sample.baked - bakedMean) * (sample.traced - tracedMean)
  bakedVariance += (sample.baked - bakedMean) * (sample.baked - bakedMean)
  tracedVariance += (sample.traced - tracedMean) * (sample.traced - tracedMean)
}
print(String(format: "  correlation between the two: %.3f", covariance / max(sqrt(bakedVariance * tracedVariance), 1.0e-9)))
print("")
print("both columns estimate the same thing: how much of the environment each point can see.")
print("wrote the renders to \(outputDirectory)")
