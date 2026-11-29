// Offscreen render harness to verify bond imposter rendering.
// Usage: render_bond_imposter_test <input.cif> <output-ortho.tiff> <output-perspective.tiff>

import Foundation
import Metal
import iRASPAKit
import SymmetryKit
import SimulationKit
import RenderKit

let inputPath = CommandLine.arguments[1]
let outputOrthoPath = CommandLine.arguments[2]
let outputPerspectivePath = CommandLine.arguments[3]

let url = URL(fileURLWithPath: inputPath)
let displayName = (url.lastPathComponent as NSString).deletingPathExtension
guard let data = try? Data(contentsOf: url) else { fatalError("cannot read \(inputPath)") }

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

let scene = Scene(parser: parser.scene)
let sceneList = SceneList(name: displayName, scenes: [scene])
let projectStructureNode = ProjectStructureNode(name: displayName, sceneList: sceneList)

let colorSets = SKColorSets()
let forceFieldSets = SKForceFieldSets()
projectStructureNode.sceneList.allObjects.compactMap({$0 as? Structure}).forEach{$0.setRepresentationStyle(style: .default, colorSets: colorSets)}
projectStructureNode.sceneList.allObjects.compactMap({$0 as? Structure}).forEach{$0.setRepresentationForceField(forceField: "Default", forceFieldSets: forceFieldSets)}
projectStructureNode.sceneList.allObjects.compactMap({$0 as? Structure}).forEach{$0.reComputeBonds()}

projectStructureNode.setInitialSelectionIfNeeded()
projectStructureNode.renderBackgroundImage = projectStructureNode.drawGradientCGImage()

let size = CGSize(width: 800, height: 800)
guard let device = MTLCreateSystemDefaultDevice() else { fatalError("no Metal device") }

func render(perspective: Bool, outputPath: String)
{
  let camera = RKCamera()
  camera.resetForNewBoundingBox(projectStructureNode.renderBoundingBox)
  camera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
  camera.resetCameraDistance()
  if perspective
  {
    camera.setCameraToPerspective()
  }

  let renderer = MetalRenderer(device: device, size: size, dataSource: projectStructureNode, camera: camera)
  if let pictureData: Data = renderer.renderPicture(device: device, size: size, imagePhysicalSizeInInches: projectStructureNode.renderImagePhysicalSizeInInches, camera: camera, imageQuality: RKImageQuality.rgb_8_bits, renderQuality: .picture)
  {
    try! pictureData.write(to: URL(fileURLWithPath: outputPath))
    print("wrote \(outputPath)")
  }
  else
  {
    print("FAILED to render \(outputPath)")
  }
}

render(perspective: false, outputPath: outputOrthoPath)
render(perspective: true, outputPath: outputPerspectivePath)
