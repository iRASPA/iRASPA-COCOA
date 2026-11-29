// Measures how closely the rasterizer's baked occlusion matches the path tracer's, for a structure whose
// occlusion is largely cast by its bonds.
//
// The bake writes a depth map of everything that can stand in the way, and until now bonds were absent from
// it: an atom lying in the crook of a bond was left as bright as one in the open. The path tracer has no such
// gap, so the distance between the two images is a measure of what the bake is missing. The script prints
// that distance rather than judging it, because what matters is whether it falls when bonds are added, which
// takes a build from either side of the change to see.
//
// The camera light style is used deliberately: it asks for an occlusion strength of one, which is the legacy
// look in which occlusion darkens the direct light as well as the ambient, so occlusion accounts for very
// nearly the whole difference between the two images. A light on the view axis also casts no shadows, which
// keeps the shadow pass out of the comparison.
//
//   swiftc -O Scripts/verify_bond_occlusion.swift -F ./build/Debug \
//     -Xlinker -rpath -Xlinker ./build/Debug -o /tmp/verify_bond_occlusion
//   /tmp/verify_bond_occlusion Scripts/materials_sample.cif /tmp/bondao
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
let label: String = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "run"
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

// Licorice, where atoms are shrunk to near the width of the bonds: the style in which a bond stands in the
// light of a neighbouring atom, which is what the bake used to miss. Under the space-filling styles the bonds
// are swallowed by the atoms and occlude nothing.
let styleName: String = ProcessInfo.processInfo.environment["STYLE"] ?? "licorice"
let style: Structure.RepresentationStyle = (styleName == "default") ? Structure.RepresentationStyle.default
                                         : (styleName == "fancy") ? Structure.RepresentationStyle.fancy
                                         : Structure.RepresentationStyle.licorice
structures.forEach{$0.setRepresentationStyle(style: style, colorSets: colorSets)}
structures.forEach{$0.setRepresentationForceField(forceField: "Default", forceFieldSets: forceFieldSets)}
structures.forEach{$0.reComputeBonds()}
// with the bonds hidden the same measurement reports how far the atoms alone sit from the traced image,
// which is what the bonds' own error has to be judged against
structures.forEach{$0.drawBonds = (ProcessInfo.processInfo.environment["DRAW_BONDS"] != "0")}
structures.forEach{$0.atomAmbientOcclusion = true}
// only the Fancy style asks for occlusion on the bonds, and it hides them, so it has to be asked for here
structures.forEach{$0.bondAmbientOcclusion = (ProcessInfo.processInfo.environment["BOND_AO"] != "0")}
print("bond occlusion: \(structures.first?.bondAmbientOcclusion ?? false)")

// the ratio of the two radii is what decides whether bond occlusion is visible at all, so it is worth being
// able to sweep it: where the bonds are much thinner than the atoms they occlude almost nothing, and where
// they are as thick they hide the surface they darken
if let atomScale: Double = ProcessInfo.processInfo.environment["ATOM_SCALE"].flatMap({Double($0)})
{
  structures.forEach{$0.atomScaleFactor = atomScale}
}
if let bondScale: Double = ProcessInfo.processInfo.environment["BOND_SCALE"].flatMap({Double($0)})
{
  structures.forEach{$0.bondScaleFactor = bondScale}
}

print("bonds: \(structures.reduce(0){$0 + $1.renderInternalBonds.count}) internal, \(structures.reduce(0){$0 + $1.renderExternalBonds.count}) external")
print(String(format: "atom radii: %.2f to %.2f A, bond radius %.2f A",
             structures.flatMap{$0.renderAtoms.map{Double($0.scale.x)}}.min() ?? 0.0,
             structures.flatMap{$0.renderAtoms.map{Double($0.scale.x)}}.max() ?? 0.0,
             structures.first?.bondScaleFactor ?? 0.0))

project.renderBackgroundType = .color
project.renderBackgroundColor = NSColor.white
project.renderBackgroundImage = project.drawGradientCGImage()
project.setInitialSelectionIfNeeded()
project.setLightStyle(RKLightStyle.camera)
// zero is the physically correct treatment, in which occlusion acts on the ambient light alone, and it is
// what the path tracer's own estimate of occlusion corresponds to
project.renderAmbientOcclusionStrength = ProcessInfo.processInfo.environment["STRENGTH"].flatMap({Double($0)}) ?? 0.0
print(String(format: "occlusion strength: %.1f", project.renderAmbientOcclusionStrength))

let size: CGSize = CGSize(width: 600, height: 600)
guard let device: MTLDevice = MTLCreateSystemDefaultDevice() else {fatalError("no Metal device")}
guard MetalPathTracerShader.isSupported(device: device) else {fatalError("\(device.name) cannot trace rays")}

let camera: RKCamera = RKCamera()
camera.resetForNewBoundingBox(project.renderBoundingBox)
camera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
camera.resetCameraDistance()

struct Image
{
  let luminance: [Double]
  let isStructure: [Bool]
  let count: Int
}

func render(rayTraced: Bool, name: String) -> Image
{
  let renderer: MetalRenderer = MetalRenderer(device: device, size: size, dataSource: project, camera: camera)
  renderer.buildStructureUniforms(device: device)

  let settings: RKPathTracerSettings = RKPathTracerSettings(sampleCount: 256,
                                                            maximumBounces: 2,
                                                            samplesPerDispatch: 16,
                                                            ambientOcclusionStrength: Float(project.renderAmbientOcclusionStrength))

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
    try? png.write(to: URL(fileURLWithPath: outputDirectory + "/" + label + "_" + name + ".png"))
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
      isStructure[index] = (r < 0.97 || g < 0.97 || b < 0.97)
    }
  }

  return Image(luminance: luminance, isStructure: isStructure, count: width * height)
}

let raster: Image = render(rayTraced: false, name: "raster")
let traced: Image = render(rayTraced: true, name: "traced")

let pixels: [Int] = (0..<raster.count).filter{raster.isStructure[$0] && traced.isStructure[$0]}
guard pixels.count > 0 else {fatalError("nothing was drawn")}

let rasterMean: Double = pixels.reduce(0.0){$0 + raster.luminance[$1]} / Double(pixels.count)
let tracedMean: Double = pixels.reduce(0.0){$0 + traced.luminance[$1]} / Double(pixels.count)
let gap: Double = pixels.reduce(0.0){$0 + abs(raster.luminance[$1] - traced.luminance[$1])} / Double(pixels.count)

print(String(format: "structure pixels: %d", pixels.count))
print(String(format: "mean brightness: %.1f/255 rasterized, %.1f/255 traced", 255.0 * rasterMean, 255.0 * tracedMean))
print(String(format: "distance to the traced image: %.2f/255", 255.0 * gap))
