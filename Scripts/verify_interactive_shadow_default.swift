// Which renders trace shadows, and what the render view does by default on this machine.
//
// A picture obeys the scene, so that a document looks the same wherever it is opened, however slowly
// the machine traces. A frame of the render view obeys the machine setting instead, which starts off
// where the rays would be walked by a shader rather than by dedicated hardware.
//
//   swiftc -O Scripts/verify_interactive_shadow_default.swift -F ./build/Debug \
//     -Xlinker -rpath -Xlinker ./build/Debug -o /tmp/verify_interactive_shadow_default
//   /tmp/verify_interactive_shadow_default Scripts/1D5H_sample.cif
//
import Foundation
import AppKit
import Metal
import iRASPAKit
import SymmetryKit
import SimulationKit
import RenderKit

let inputPath: String = CommandLine.arguments[1]
let url: URL = URL(fileURLWithPath: inputPath)
let displayName: String = (url.lastPathComponent as NSString).deletingPathExtension
guard let data: Data = try? Data(contentsOf: url) else {fatalError("cannot read \(inputPath)")}

let parser: SKCIFParser = try! SKCIFParser(displayName: displayName, data: data, onlyAsymmetricUnit: false, asMolecule: false)
try! parser.startParsing()

let scene: Scene = Scene(parser: parser.scene)
let project: ProjectStructureNode = ProjectStructureNode(name: displayName, sceneList: SceneList(name: displayName, scenes: [scene]))
project.setInitialSelectionIfNeeded()

guard let device: MTLDevice = MTLCreateSystemDefaultDevice() else {fatalError("no Metal device")}

let camera: RKCamera = RKCamera()
camera.resetForNewBoundingBox(project.renderBoundingBox)
camera.updateCameraForWindowResize(width: 512.0, height: 512.0)
camera.resetCameraDistance()
let renderer: MetalRenderer = MetalRenderer(device: device, size: CGSize(width: 512, height: 512), dataSource: project, camera: camera)

print("\(device.name)")
print("  traces rays          \(MetalPathTracerShader.isSupported(device: device))")
print("  in hardware          \(MetalPathTracerShader.tracesRaysInHardware(device: device))")
print("  render view default  \(RKRenderSettings.tracesRaysInHardware ? "shadows on" : "shadows off")")
print("")

let remembered: Bool = RKRenderSettings.shared.interactiveShadows
var failures: Int = 0

func check(_ what: String, _ value: Bool, _ expected: Bool)
{
  print("  \(value == expected ? "ok  " : "FAIL") \(what): \(value)")
  if value != expected {failures += 1}
}

// the camera rig shines along the line of sight, where nothing can stand in a light's way, so the pass
// is skipped whatever either setting says; the rigs with an off-axis key light are the ones that pay
for style in [RKLightStyle.camera, RKLightStyle.default]
{
  let castsShadows: Bool = (style != RKLightStyle.camera) && MetalPathTracerShader.isSupported(device: device)
  project.setLightStyle(style)

  for scene in [true, false]
  {
    project.renderShadows = scene
    for interactive in [true, false]
    {
      RKRenderSettings.shared.interactiveShadows = interactive
      print("\(style.displayName) rig, scene \(scene ? "on " : "off"), render view setting \(interactive ? "on " : "off")")
      check("picture", renderer.tracesShadows(device: device, renderQuality: RKRenderQuality.picture), scene && castsShadows)
      check("frame  ", renderer.tracesShadows(device: device, renderQuality: RKRenderQuality.high), scene && interactive && castsShadows)
    }
  }
}

RKRenderSettings.shared.interactiveShadows = remembered

print("")
print(failures == 0 ? "all as intended" : "\(failures) unexpected")
exit(failures == 0 ? 0 : 1)
