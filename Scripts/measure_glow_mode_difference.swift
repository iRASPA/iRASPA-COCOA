// Measures the difference the user reports seeing in the selection glow between a rotating and a
// still camera. Rotation itself is irrelevant: what changes is the render quality, and with it
// whether the atom and bond imposters shade per MSAA sample (.high, still) or once per pixel
// (.medium, interacting). This renders the same glow-selected frame both ways and diffs them, so a
// fix can be judged by numbers instead of by eye.
//
//   swiftc -O Scripts/measure_glow_mode_difference.swift \
//     -F <products-dir> -Xlinker -rpath -Xlinker <products-dir> -o /tmp/measure_glow
//   /tmp/measure_glow Scripts/materials_sample.cif /tmp/glow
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
structures.forEach{$0.reComputeBonds()}

// every atom and bond selected, so every selection overlay draws
structures.forEach
{ structure in
  structure.atomTreeController.selectedTreeNodes = Set(structure.atomTreeController.flattenedLeafNodes())
  structure.bondSetController.selectedObjects = IndexSet(0..<structure.bondSetController.arrangedObjects.count)
}

// selects the first scene/movie/frame; without it renderStructuresForScene returns nothing at all
project.setInitialSelectionIfNeeded()

project.renderBackgroundType = .color
project.renderBackgroundColor = NSColor.black
project.renderBackgroundImage = project.drawGradientCGImage()

print("structures: \(structures.count)")
for structure in structures
{
  print("  \(structure.displayName): atoms \(structure.atomTreeController.flattenedLeafNodes().count), selected \(structure.atomTreeController.selectedTreeNodes.count), visible \(structure.isVisible)")
}
print("bounding box: \(project.renderBoundingBox.minimum) - \(project.renderBoundingBox.maximum)")

let size: CGSize = CGSize(width: 600, height: 600)
guard let device: MTLDevice = MTLCreateSystemDefaultDevice() else {fatalError("no Metal device")}

let camera: RKCamera = RKCamera()
camera.resetForNewBoundingBox(project.renderBoundingBox)
camera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
camera.resetCameraDistance()

var renderer: MetalRenderer = MetalRenderer(device: device, size: size, dataSource: project, camera: camera)

struct Image
{
  let rgb: [Double]  // 3 per pixel
  let width: Int
  let height: Int
}

func render(quality: RKRenderQuality, name: String) -> Image
{
  guard let pictureData: Data = renderer.renderPicture(device: device,
                                                       size: size,
                                                       imagePhysicalSizeInInches: project.renderImagePhysicalSizeInInches,
                                                       camera: camera,
                                                       imageQuality: RKImageQuality.rgb_8_bits,
                                                       renderQuality: quality),
        let bitmap: NSBitmapImageRep = NSBitmapImageRep(data: pictureData) else {fatalError("could not render \(name)")}

  if let png: Data = bitmap.representation(using: NSBitmapImageRep.FileType.png, properties: [:])
  {
    try? png.write(to: URL(fileURLWithPath: outputDirectory + "/" + name + ".png"))
  }

  let width: Int = bitmap.pixelsWide
  let height: Int = bitmap.pixelsHigh
  var rgb: [Double] = Array(repeating: 0.0, count: width * height * 3)
  for y in 0..<height
  {
    for x in 0..<width
    {
      guard let colour: NSColor = bitmap.colorAt(x: x, y: y) else {continue}
      let index: Int = (y * width + x) * 3
      rgb[index] = Double(colour.redComponent)
      rgb[index + 1] = Double(colour.greenComponent)
      rgb[index + 2] = Double(colour.blueComponent)
    }
  }
  return Image(rgb: rgb, width: width, height: height)
}

func compare(caseName: String)
{
  let still: Image = render(quality: RKRenderQuality.high, name: caseName + "_still_per_sample")
  let rotating: Image = render(quality: RKRenderQuality.medium, name: caseName + "_rotating_per_pixel")

  // diff, and an amplified diff image to look at
  let count: Int = still.width * still.height
  var maxDiff: Double = 0.0
  var sumDiff: Double = 0.0
  var differing: Int = 0
  var sumStill: Double = 0.0
  var sumRotating: Double = 0.0
  let diffRep: NSBitmapImageRep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: still.width, pixelsHigh: still.height,
                                                   bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
                                                   colorSpaceName: NSColorSpaceName.deviceRGB, bytesPerRow: still.width * 3, bitsPerPixel: 24)!
  for index in 0..<count
  {
    var pixelDiff: Double = 0.0
    for channel in 0..<3
    {
      let a: Double = still.rgb[index * 3 + channel]
      let b: Double = rotating.rgb[index * 3 + channel]
      pixelDiff = max(pixelDiff, abs(a - b))
      sumStill += a
      sumRotating += b
    }
    maxDiff = max(maxDiff, pixelDiff)
    sumDiff += pixelDiff
    if pixelDiff > 2.0 / 255.0 {differing += 1}

    let amplified: UInt8 = UInt8(min(255.0, pixelDiff * 4.0 * 255.0))
    let pixels: UnsafeMutablePointer<UInt8> = diffRep.bitmapData!
    // rotating brighter shown red, still brighter shown green
    var brighterRotating: Bool = false
    for channel in 0..<3
    {
      if rotating.rgb[index * 3 + channel] > still.rgb[index * 3 + channel] {brighterRotating = true}
    }
    pixels[index * 3] = brighterRotating ? amplified : 0
    pixels[index * 3 + 1] = brighterRotating ? 0 : amplified
    pixels[index * 3 + 2] = 0
  }
  if let png: Data = diffRep.representation(using: NSBitmapImageRep.FileType.png, properties: [:])
  {
    try? png.write(to: URL(fileURLWithPath: outputDirectory + "/" + caseName + "_diff_x4.png"))
  }

  print(caseName)
  print(String(format: "  mean value still (per-sample): %.4f, rotating (per-pixel): %.4f", sumStill / Double(count * 3), sumRotating / Double(count * 3)))
  print(String(format: "  max pixel difference: %.4f, mean: %.5f, pixels over 2/255: %d of %d (%.2f%%)", maxDiff, sumDiff / Double(count), differing, count, 100.0 * Double(differing) / Double(count)))
}

for (styleName, style) in [("glow", RKSelectionStyle.glow), ("worley", RKSelectionStyle.WorleyNoise3D), ("striped", RKSelectionStyle.striped)]
{
  structures.forEach
  { structure in
    structure.atomSelectionStyle = style
    structure.bondSelectionStyle = style
  }
  for perspective in [false, true]
  {
    if perspective {camera.setCameraToPerspective()} else {camera.setCameraToOrthographic()}
    // a fresh renderer per case, so a style change cannot leak stale instance buffers into the next one
    renderer = MetalRenderer(device: device, size: size, dataSource: project, camera: camera)
    compare(caseName: styleName + (perspective ? "_perspective" : "_orthographic"))
  }
}
