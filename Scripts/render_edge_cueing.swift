// Renders the ambient-only Fancy ribbon with each of the edge cues, so that the question the cues
// are meant to answer can be judged on a picture rather than argued about: whether contour lines and
// halos carry enough of the depth ordering to make up for having no diffuse shading.
//
// A diffuse-lit render is included as the reference, that being what the style looked like before it
// became ambient only.
//
// Usage: render_edge_cueing <input.cif> <output-directory>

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
structures.forEach{$0.drawAtoms = false}

var editors: [ProteinRibbonStructureEditor] = []
for structure in structures
{
  if let editor: ProteinRibbonStructureEditor = structure as? ProteinRibbonStructureEditor
  {
    editor.drawRibbon = true
    editors.append(editor)
  }
}
guard editors.count > 0 else {fatalError("no ribbon capable structures in \(inputPath)")}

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

func render(cueing: RKEdgeCueing, rayTraced: Bool = false, name: String)
{
  project.renderEdgeCueing = cueing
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
        let bitmap: NSBitmapImageRep = NSBitmapImageRep(data: pictureData),
        let png: Data = bitmap.representation(using: .png, properties: [:])
  else
  {
    print("FAILED to render \(name)")
    return
  }
  try! png.write(to: URL(fileURLWithPath: outputDirectory + "/" + name + ".png"))
  print("wrote \(name).png  (\(cueing.description))")
}

editors.forEach{$0.applyDefaultRibbonAppearance()}
render(cueing: .off, name: "01_default")

// the Fancy style: occlusion and contours, which is the pair the paper's look rests on. The two
// intermediate renders are there to show what each half contributes.
editors.forEach{$0.applyFancyRibbonAppearance()}
render(cueing: .off, name: "02_fancy_without_cueing")
render(cueing: .contours, name: "03_fancy")
render(cueing: .halos, name: "04_fancy_halos_instead")
render(cueing: .contoursAndHalos, name: "05_fancy_both_cues")

// the same style path traced, which reads the tracer's own depth: the raster depth buffer holds no
// molecular geometry when the tracer draws it
render(cueing: .contours, rayTraced: true, name: "06_fancy_traced")

print("wrote the renders to \(outputDirectory)")
