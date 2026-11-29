// Checks that the edge cues reach the geometry that asked for them and nothing else.
//
// The cues are drawn in image space, over a finished picture, so what stops one structure's contours
// from running along the unit cell is a mask written while the scene is drawn. That mask is easy to
// get subtly wrong: the wrong load action on a render pass, or a shader inheriting a depth state, and
// the cues either vanish or spread over everything. Neither shows up as a build error.
//
// The scene is whatever the file holds: a protein is shown as ribbons, a crystal as Fancy atoms with
// its unit cell drawn. Either way the molecular geometry asks for contours and the guide geometry, the
// unit cell and the axes, has no way to ask. Comparing against the same scene with no cues says where
// the cues landed, and a render with the molecular geometry hidden says which pixels belong to the
// guides, so the two can be intersected.
//
// Usage: verify_edge_cueing_scope <input.cif> <output-directory>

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

let asProtein: Bool = (CommandLine.arguments.count > 3 && CommandLine.arguments[3] == "protein")

let parser: SKParser
switch url.pathExtension
{
case "cif", "mmcif":
  parser = try! SKCIFParser(displayName: displayName, data: data, onlyAsymmetricUnit: false, asMolecule: false, asProtein: asProtein)
case "pdb":
  parser = try! SKPDBParser(displayName: displayName, data: data, onlyAsymmetricUnitMolecule: false, asMolecule: false, asProtein: asProtein)
default:
  fatalError("unsupported file type")
}
try! parser.startParsing()

let scene: Scene = Scene(parser: parser.scene)
let sceneList: SceneList = SceneList(name: displayName, scenes: [scene])
let project: ProjectStructureNode = ProjectStructureNode(name: displayName, sceneList: sceneList)

let colorSets: SKColorSets = SKColorSets()
let structures: [Structure] = project.sceneList.allObjects.compactMap({$0 as? Structure})
structures.forEach{$0.drawUnitCell = true}

var editors: [ProteinRibbonStructureEditor] = []
for structure in structures
{
  if asProtein, let editor: ProteinRibbonStructureEditor = structure as? ProteinRibbonStructureEditor
  {
    editor.drawRibbon = true
    editor.applyFancyRibbonAppearance()
    editors.append(editor)
  }
}

/// Ribbons where the file holds a protein and atoms where it holds a crystal, so that both halves of
/// the setting are exercised and so that the unit cell, which only a crystal has, gets its turn.
let ribbons: Bool = !editors.isEmpty
if ribbons
{
  structures.forEach{$0.setRepresentationStyle(style: .default, colorSets: colorSets)}
  structures.forEach{$0.drawAtoms = false}
}
else
{
  structures.forEach{$0.setRepresentationStyle(style: .fancy, colorSets: colorSets)}
  structures.forEach{$0.drawAtoms = true}
}

func setCueing(_ cueing: RKEdgeCueing)
{
  if ribbons
  {
    editors.forEach{$0.ribbonEdgeCueing = cueing}
  }
  else
  {
    structures.forEach{$0.atomEdgeCueing = cueing}
  }
}

/// Hides the geometry that carries the cues, leaving the guides, so their pixels can be found.
func setMolecularGeometryDrawn(_ drawn: Bool)
{
  if ribbons
  {
    editors.forEach{$0.drawRibbon = drawn}
  }
  else
  {
    structures.forEach{$0.drawAtoms = drawn}
  }
}

project.renderBackgroundType = .color
project.renderBackgroundColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
project.renderBackgroundImage = project.drawGradientCGImage()
project.setInitialSelectionIfNeeded()
project.renderAmbientOcclusionStrength = 1.0

let size: CGSize = CGSize(width: 900, height: 900)
guard let device: MTLDevice = MTLCreateSystemDefaultDevice() else {fatalError("no Metal device")}

let camera: RKCamera = RKCamera()
camera.resetForNewBoundingBox(project.renderBoundingBox)
camera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
camera.resetCameraDistance()

let renderer: MetalRenderer = MetalRenderer(device: device, size: size, dataSource: project, camera: camera)

func render(rayTraced: Bool, name: String) -> NSBitmapImageRep
{
  renderer.buildStructureUniforms(device: device)
  let settings: RKPathTracerSettings = RKPathTracerSettings(sampleCount: 256,
                                                            maximumBounces: 2,
                                                            samplesPerDispatch: 16,
                                                            ambientOcclusionStrength: 1.0)
  guard let pictureData: Data = renderer.renderPicture(device: device,
                                                       size: size,
                                                       imagePhysicalSizeInInches: project.renderImagePhysicalSizeInInches,
                                                       camera: camera,
                                                       imageQuality: RKImageQuality.rgb_8_bits,
                                                       renderQuality: .picture,
                                                       renderMode: rayTraced ? .rayTracing : .rasterization,
                                                       pathTracerSettings: settings),
        let bitmap: NSBitmapImageRep = NSBitmapImageRep(data: pictureData)
  else
  {
    fatalError("failed to render \(name)")
  }
  if let png: Data = bitmap.representation(using: .png, properties: [:])
  {
    try! png.write(to: URL(fileURLWithPath: outputDirectory + "/" + name + ".png"))
  }
  return bitmap
}

/// Luminance at a pixel, 0 to 1, which is all the comparisons below need: a cue only ever darkens.
func luminance(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> Double
{
  guard let color: NSColor = bitmap.colorAt(x: x, y: y) else {return 0.0}
  return 0.299 * Double(color.redComponent) + 0.587 * Double(color.greenComponent) + 0.114 * Double(color.blueComponent)
}

let width: Int = Int(size.width)
let height: Int = Int(size.height)

// -- the three renders ------------------------------------------------------------------------------

let prefix: String = ribbons ? "ribbon" : "atom"

setCueing(RKEdgeCueing.off)
let plain: NSBitmapImageRep = render(rayTraced: false, name: "01_\(prefix)_no_cues")

// A control: the same scene rendered twice with nothing changed. Anything that differs between these
// two is the renderer being unrepeatable, most likely the occlusion bake sampling fresh directions,
// and has to be subtracted from the judgement about where the cues landed.
let plainAgain: NSBitmapImageRep = render(rayTraced: false, name: "01b_\(prefix)_no_cues_again")

setCueing(RKEdgeCueing.contoursAndHalos)
let cued: NSBitmapImageRep = render(rayTraced: false, name: "02_\(prefix)_contours")

setCueing(RKEdgeCueing.off)
setMolecularGeometryDrawn(false)
let guidesOnly: NSBitmapImageRep = render(rayTraced: false, name: "03_\(prefix)_guides_only")
setMolecularGeometryDrawn(true)

setCueing(RKEdgeCueing.contoursAndHalos)
let tracedPlainCued: NSBitmapImageRep = render(rayTraced: true, name: "04_\(prefix)_contours_traced")
setCueing(RKEdgeCueing.off)
let tracedPlain: NSBitmapImageRep = render(rayTraced: true, name: "05_\(prefix)_no_cues_traced")

// -- where the cues landed ---------------------------------------------------------------------------

/// A pixel showing guide geometry with nothing in front of it: not background in the guides-only
/// render, and the same colour in the full one, which is what says the molecular geometry did not
/// cover it.
func isVisibleGuide(_ x: Int, _ y: Int) -> Bool
{
  let guide: Double = luminance(guidesOnly, x, y)
  if guide > 0.98 {return false}
  return abs(guide - luminance(plain, x, y)) < 0.02
}

let threshold: Double = 0.02

var darkened: Int = 0
var darkenedOnGuides: Int = 0
var guidePixels: Int = 0
var tracedDarkened: Int = 0
var unrepeatable: Int = 0

for y in 0..<height
{
  for x in 0..<width
  {
    let onGuide: Bool = isVisibleGuide(x, y)
    if onGuide {guidePixels += 1}

    // Darker than both of the two identical renders, so that the occlusion bake resampling between
    // renders cannot be mistaken for a cue.
    if min(luminance(plain, x, y), luminance(plainAgain, x, y)) - luminance(cued, x, y) > threshold
    {
      darkened += 1
      if onGuide {darkenedOnGuides += 1}
    }

    if abs(luminance(plain, x, y) - luminance(plainAgain, x, y)) > threshold
    {
      unrepeatable += 1
    }

    if luminance(tracedPlain, x, y) - luminance(tracedPlainCued, x, y) > threshold
    {
      tracedDarkened += 1
    }
  }
}

let total: Double = Double(width * height)
print("scene: \(displayName), cueing the \(ribbons ? "ribbons" : "atoms")")
print("rasterized: the contours darkened \(darkened) pixels, \(String(format: "%.2f", 100.0 * Double(darkened) / total)) percent of the image")
print("ray traced: the contours darkened \(tracedDarkened) pixels, \(String(format: "%.2f", 100.0 * Double(tracedDarkened) / total)) percent of the image")
print("the same scene rendered twice differs in \(unrepeatable) pixels")
print("the guides cover \(guidePixels) visible pixels, of which \(darkenedOnGuides) were darkened")

var failures: [String] = []
if darkened < 500 {failures.append("the ribbon contours barely appeared, so the mask is probably empty")}
if tracedDarkened < 500 {failures.append("the traced render was not cued, so the tracer's mask is not reaching the composite")}
if guidePixels < 500 {failures.append("the guide geometry is hardly visible, so this scene cannot answer the question")}
if darkenedOnGuides > guidePixels / 100 {failures.append("the cues ran onto the unit cell or the axes, which asked for none")}

if failures.isEmpty
{
  print("all checks passed")
}
else
{
  print("\(failures.count) failure(s):")
  failures.forEach{print("  \($0)")}
  exit(1)
}
