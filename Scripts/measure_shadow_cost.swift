// What the traced shadow mask costs, measured on the GPU rather than by the clock on the wall.
//
// The mask is one primary ray plus one occlusion ray per enabled light at every pixel, so the
// interesting questions are how it scales with the pixel count and with how many lights are on.
// Timing a whole picture render cannot answer either, the frame having a large fixed cost of its
// own, so this encodes the shadow pass by itself and reads the command buffer's GPU timestamps.
//
//   swiftc -O Scripts/measure_shadow_cost.swift -F ./build/Debug \
//     -Xlinker -rpath -Xlinker ./build/Debug -o /tmp/measure_shadow_cost
//   /tmp/measure_shadow_cost Scripts/1D5H_sample.cif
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

let colorSets: SKColorSets = SKColorSets()
let forceFieldSets: SKForceFieldSets = SKForceFieldSets()
let structures: [Structure] = project.sceneList.allObjects.compactMap({$0 as? Structure})
structures.forEach{$0.setRepresentationStyle(style: Structure.RepresentationStyle.default, colorSets: colorSets)}
structures.forEach{$0.setRepresentationForceField(forceField: "Default", forceFieldSets: forceFieldSets)}

let atomCount: Int = structures.compactMap({$0 as? RKRenderAtomSource}).reduce(0){$0 + $1.numberOfAtoms}

project.renderBackgroundType = .color
project.renderBackgroundColor = NSColor.white
project.renderBackgroundImage = project.drawGradientCGImage()
project.setInitialSelectionIfNeeded()
project.renderShadows = true

guard let device: MTLDevice = MTLCreateSystemDefaultDevice() else {fatalError("no Metal device")}
guard MetalPathTracerShader.isSupported(device: device) else {fatalError("\(device.name) cannot trace rays")}
guard let commandQueue: MTLCommandQueue = device.makeCommandQueue() else {fatalError("no command queue")}

print("\(atomCount) atoms on \(device.name)")
print("")

/// Median GPU time of the shadow pass alone, in milliseconds.
func timeShadowPass(size: CGSize, samples: Int) -> Double
{
  let camera: RKCamera = RKCamera()
  camera.resetForNewBoundingBox(project.renderBoundingBox)
  camera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
  camera.resetCameraDistance()

  let renderer: MetalRenderer = MetalRenderer(device: device, size: size, dataSource: project, camera: camera)
  renderer.buildStructureUniforms(device: device)

  var uniforms: RKTransformationUniforms = renderer.transformUniforms(maximumExtendedDynamicRangeColorComponentValue: 1.0, camera: camera, pathTracing: false)
  guard let frameUniformBuffer: MTLBuffer = device.makeBuffer(bytes: &uniforms, length: MemoryLayout<RKTransformationUniforms>.stride, options: MTLResourceOptions.storageModeShared) else {fatalError("no uniform buffer")}

  var times: [Double] = []
  // the first pass builds the acceleration structures, which the interactive path pays for once
  for index in 0..<(samples + 1)
  {
    guard let commandBuffer: MTLCommandBuffer = commandQueue.makeCommandBuffer() else {fatalError("no command buffer")}
    renderer.encodeShadowMask(device: device,
                              commandQueue: commandQueue,
                              commandBuffer: commandBuffer,
                              frameUniformBuffer: frameUniformBuffer,
                              size: size,
                              renderQuality: RKRenderQuality.picture,
                              pathTracing: false)
    commandBuffer.commit()
    commandBuffer.waitUntilCompleted()
    if index > 0
    {
      times.append(1000.0 * (commandBuffer.gpuEndTime - commandBuffer.gpuStartTime))
    }
  }
  times.sort()
  return times[times.count / 2]
}

print("by pixel count, with the Default rig")
project.setLightStyle(RKLightStyle.default)
for scale in [0.25, 0.5, 0.7071, 1.0]
{
  let size: CGSize = CGSize(width: (1920.0 * scale).rounded(), height: (1200.0 * scale).rounded())
  let milliseconds: Double = timeShadowPass(size: size, samples: 9)
  let megapixels: Double = Double(size.width * size.height) / 1.0e6
  print(String(format: "  %4d x %4d  %5.2f Mpx   %5.2f ms   (%.1f ms per Mpx)",
               Int(size.width), Int(size.height), megapixels, milliseconds, milliseconds / megapixels))
}

print("")
print("by rig, at 1920 x 1200")
for style in [RKLightStyle.camera, RKLightStyle.studio, RKLightStyle.default, RKLightStyle.rembrandt]
{
  project.setLightStyle(style)
  let enabled: Int = project.renderLights.filter{$0.isEnabled}.count
  let milliseconds: Double = timeShadowPass(size: CGSize(width: 1920, height: 1200), samples: 9)
  print(String(format: "  %-20@ %d lights   %5.2f ms", style.displayName as NSString, enabled, milliseconds))
}

// A whole frame, alternating between shadows off and on so that any drift in the machine's clocks
// lands on both equally. Timing them in two blocks made shadows look fifteen times dearer than the
// pass above says they are, which was the order of the measurements rather than the shadows.
print("")
print("whole rasterized frame at 1920 x 1200, interleaved")
do
{
  let size: CGSize = CGSize(width: 1920, height: 1200)
  let camera: RKCamera = RKCamera()
  camera.resetForNewBoundingBox(project.renderBoundingBox)
  camera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
  camera.resetCameraDistance()

  project.setLightStyle(RKLightStyle.default)
  let renderer: MetalRenderer = MetalRenderer(device: device, size: size, dataSource: project, camera: camera)
  renderer.buildStructureUniforms(device: device)

  func frame() -> Double
  {
    let start: Date = Date()
    _ = renderer.renderPicture(device: device,
                               size: size,
                               imagePhysicalSizeInInches: project.renderImagePhysicalSizeInInches,
                               camera: camera,
                               imageQuality: RKImageQuality.rgb_8_bits,
                               renderQuality: RKRenderQuality.high,
                               renderMode: RKRenderMode.rasterization)
    return 1000.0 * Date().timeIntervalSince(start)
  }

  project.renderShadows = false; _ = frame()
  project.renderShadows = true;  _ = frame()

  var without: [Double] = []
  var with: [Double] = []
  for _ in 0..<9
  {
    project.renderShadows = false
    without.append(frame())
    project.renderShadows = true
    with.append(frame())
  }
  without.sort()
  with.sort()
  print(String(format: "  %6.1f ms without   %6.1f ms with   (+%.1f ms)",
               without[without.count / 2], with[with.count / 2], with[with.count / 2] - without[without.count / 2]))
}
