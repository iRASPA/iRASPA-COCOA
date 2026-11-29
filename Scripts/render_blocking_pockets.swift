// Renders a framework with its blocking pockets switched off and on, and checks on the pixels that
// the pockets show up and that the framework is still visible through them.
//
// Whether a sphere is "somewhat transparent" is a judgement to make on a picture, so both renders are
// written out, but the two checks are numerical: inside the screen area a pocket covers the pixels
// have to change, and they have to stay correlated with what was behind them, which is what
// distinguishes a translucent sphere from an opaque one.
//
// Usage: render_blocking_pockets <input.cif> <output-directory>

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

let parser: SKCIFParser = try! SKCIFParser(displayName: displayName, data: data, onlyAsymmetricUnit: false, asMolecule: false, asProtein: false)
try! parser.startParsing()

let scene: Scene = Scene(parser: parser.scene)
let sceneList: SceneList = SceneList(name: displayName, scenes: [scene])
let project: ProjectStructureNode = ProjectStructureNode(name: displayName, sceneList: sceneList)

let colorSets: SKColorSets = SKColorSets()
let forceFieldSets: SKForceFieldSets = SKForceFieldSets()
let structures: [Structure] = project.sceneList.allObjects.compactMap({$0 as? Structure})
guard !structures.isEmpty else {fatalError("no structures in \(inputPath)")}
structures.forEach{$0.setRepresentationStyle(style: .default, colorSets: colorSets)}
structures.forEach{$0.setRepresentationForceField(forceField: "Default", forceFieldSets: forceFieldSets)}

// Pockets large enough to cover a good part of the frame, and off the origin so that they sit over
// the atoms rather than only over the background.
structures.forEach{$0.blockingPockets = [SIMD4<Double>(0.5, 0.5, 0.5, 2.0), SIMD4<Double>(0.0, 0.5, 0.0, 1.4)]}

project.renderBackgroundType = .color
project.renderBackgroundColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
project.renderBackgroundImage = project.drawGradientCGImage()
project.setInitialSelectionIfNeeded()

let size: CGSize = CGSize(width: 600, height: 600)
guard let device: MTLDevice = MTLCreateSystemDefaultDevice() else {fatalError("no Metal device")}

let camera: RKCamera = RKCamera()
camera.resetForNewBoundingBox(project.renderBoundingBox)
camera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
camera.resetCameraDistance()

let renderer: MetalRenderer = MetalRenderer(device: device, size: size, dataSource: project, camera: camera)

func render(name: String) -> NSBitmapImageRep
{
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
  print("wrote \(name).png")
  return bitmap
}

structures.forEach{$0.drawBlockingPockets = false}
let without: NSBitmapImageRep = render(name: "blocking_pockets_off")

structures.forEach{$0.drawBlockingPockets = true}
let with: NSBitmapImageRep = render(name: "blocking_pockets_on")

// The material is no longer baked into the instances, it travels in a uniform buffer that the inspector
// rebuilds, so changing a colour there has to change the picture.
structures.forEach{$0.blockingPocketsFrontSideDiffuseColor = NSColor(red: 0.95, green: 0.35, blue: 0.10, alpha: 1.0)}
renderer.buildBlockingPocketUniforms(device: device)
let recoloured: NSBitmapImageRep = render(name: "blocking_pockets_recoloured")

// ---------------------------------------------------------------------------
// the pixels
// ---------------------------------------------------------------------------

func luminance(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> Double
{
  guard let color: NSColor = bitmap.colorAt(x: x, y: y) else {return 0.0}
  return 0.2126 * Double(color.redComponent) + 0.7152 * Double(color.greenComponent) + 0.0722 * Double(color.blueComponent)
}

var covered: [(Double, Double)] = []
for y in 0..<Int(size.height)
{
  for x in 0..<Int(size.width)
  {
    let before: Double = luminance(without, x, y)
    let after: Double = luminance(with, x, y)
    if abs(after - before) > 0.02
    {
      covered.append((before, after))
    }
  }
}

let fractionCovered: Double = Double(covered.count) / (size.width * size.height)
print(String(format: "the pockets changed %.1f%% of the frame", 100.0 * fractionCovered))

var failures: [String] = []
func check(_ condition: Bool, _ message: String)
{
  print("\(condition ? "ok" : "FAIL"): \(message)")
  if !condition {failures.append(message)}
}

check(fractionCovered > 0.02, "the pockets cover a visible part of the frame")

// The recoloured pockets have to be more red than blue where the blue ones were, which is what tells the
// uniform apart from a material the shader still holds itself.
var warmer: Int = 0
var cooler: Int = 0
for y in 0..<Int(size.height)
{
  for x in 0..<Int(size.width)
  {
    guard abs(luminance(with, x, y) - luminance(without, x, y)) > 0.02 else {continue}
    guard let before: NSColor = with.colorAt(x: x, y: y), let after: NSColor = recoloured.colorAt(x: x, y: y) else {continue}
    let shift: Double = Double(after.redComponent - after.blueComponent) - Double(before.redComponent - before.blueComponent)
    if shift > 0.05 {warmer += 1} else if shift < -0.05 {cooler += 1}
  }
}
check(warmer > 10 * (cooler + 1), "the pockets take the colour the uniform is rebuilt with, \(warmer) pixels warmer against \(cooler) cooler")

// A translucent sphere blends what is behind it, so the pixels it covers keep tracking the render
// without it. An opaque sphere would flatten them to its own shading and the correlation would go.
if covered.count > 100
{
  let n: Double = Double(covered.count)
  let meanBefore: Double = covered.reduce(0.0, {$0 + $1.0}) / n
  let meanAfter: Double = covered.reduce(0.0, {$0 + $1.1}) / n
  var covariance: Double = 0.0
  var varianceBefore: Double = 0.0
  var varianceAfter: Double = 0.0
  for (before, after) in covered
  {
    covariance += (before - meanBefore) * (after - meanAfter)
    varianceBefore += (before - meanBefore) * (before - meanBefore)
    varianceAfter += (after - meanAfter) * (after - meanAfter)
  }
  let correlation: Double = covariance / (varianceBefore.squareRoot() * varianceAfter.squareRoot())
  print(String(format: "over the covered pixels the correlation with the render without pockets is %.3f", correlation))
  check(correlation > 0.5, "the framework remains visible through the pockets")
}

if failures.isEmpty
{
  print("\nall checks passed")
}
else
{
  fputs("\n\(failures.count) check(s) failed\n", stderr)
  exit(1)
}
