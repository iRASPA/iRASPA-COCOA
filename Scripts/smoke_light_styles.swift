import Foundation
import RenderKit

// Every preset must be recognised as itself once applied, otherwise the Style popup in the camera
// inspector would flip straight to Custom after a selection.
var failures: Int = 0

let white: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)

func detect(_ lights: [RKRenderLight],
            ambient: Double = 1.0,
            ambientColor: NSColor = white,
            occlusion: Double) -> RKLightStyle
{
  return RKRenderLight.style(matching: lights,
                             sceneAmbientIntensity: ambient,
                             sceneAmbientColor: ambientColor,
                             ambientOcclusionStrength: occlusion)
}

for style in RKLightStyle.presets
{
  guard let rig: [RKRenderLight] = RKRenderLight.rig(for: style) else
  {
    print("FAIL \(style.displayName): no rig")
    failures += 1
    continue
  }

  let detected: RKLightStyle = detect(rig,
                                      ambient: style.sceneAmbientIntensity,
                                      ambientColor: style.sceneAmbientColor,
                                      occlusion: style.ambientOcclusionStrength)
  let on: [String] = rig.enumerated().filter { $0.element.isEnabled }.map { RKRenderLight.Role(rawValue: $0.offset)!.displayName }
  let mark: String = (detected == style) ? "ok  " : "FAIL"
  if detected != style { failures += 1 }
  print("\(mark) \(style.displayName.padding(toLength: 20, withPad: " ", startingAt: 0)) -> \(detected.displayName.padding(toLength: 20, withPad: " ", startingAt: 0)) lights on: \(on.joined(separator: ", "))")
}

// Camera stands for the legacy setup, where occlusion darkened the direct light too; a lone headlight
// needs that or its occlusion barely shows
if RKLightStyle.camera.ambientOcclusionStrength != 1.0
{
  print("FAIL camera does not ask for full occlusion strength")
  failures += 1
}

for style in RKLightStyle.presets where style != .camera
{
  if style.ambientOcclusionStrength != 0.0
  {
    print("FAIL \(style.displayName) should leave occlusion physical")
    failures += 1
  }
}

// Ambient multiplies the material's own ambient, which the representation style owns, so every preset has
// to leave it neutral. Anything less would darken every representation style, and would take Fancy, which
// is lit by ambient alone, close to black.
for style in RKLightStyle.presets
{
  if style.sceneAmbientIntensity != 1.0
  {
    print("FAIL \(style.displayName) dims the scene ambient to \(style.sceneAmbientIntensity)")
    failures += 1
  }
}

// No light may carry ambient any more: that is what keeps the ambient level from depending on how many
// lights are switched on, and what stops a Fancy structure going black when one of them is switched off.
for style in RKLightStyle.presets
{
  if let rig: [RKRenderLight] = RKRenderLight.rig(for: style), rig.contains(where: { $0.ambientIntensity != 0.0 })
  {
    print("FAIL \(style.displayName) still carries ambient on a light")
    failures += 1
  }
}

// raw value zero must keep meaning the camera rig, so documents saved before Default was redesigned
// still decode to the lights they were written with
if RKLightStyle.camera.rawValue != 0
{
  print("FAIL camera no longer has raw value 0")
  failures += 1
}

if let cameraRig: [RKRenderLight] = RKRenderLight.rig(for: .camera),
   !zip(cameraRig, RKRenderLight.standardRig()).allSatisfy({ $0.0.matchesInEffect($0.1) })
{
  print("FAIL the camera style no longer equals the bare camera rig")
  failures += 1
}

// a new document must start on the designed rig, not on the bare camera light
if detect(RKRenderLight.defaultRig(), occlusion: RKLightStyle.default.ambientOcclusionStrength) != .default
{
  print("FAIL defaultRig is not recognised as Default")
  failures += 1
}

if let cameraRig: [RKRenderLight] = RKRenderLight.rig(for: .camera),
   zip(cameraRig, RKRenderLight.defaultRig()).allSatisfy({ $0.0.matchesInEffect($0.1) })
{
  print("FAIL Default and Camera are the same rig")
  failures += 1
}

// custom has no rig of its own, and an edited rig must not be mistaken for a preset
if RKRenderLight.rig(for: .custom) != nil
{
  print("FAIL custom: should have no rig")
  failures += 1
}

var edited: [RKRenderLight] = RKRenderLight.defaultRig()
edited[0].diffuseIntensity = 0.37
if detect(edited, occlusion: 0.0) != .custom
{
  print("FAIL edited rig reported as \(detect(edited, occlusion: 0.0).displayName)")
  failures += 1
}

// a document written before ambient moved out of the lights still names its style, since a value the
// shaders no longer read cannot change how the scene looks
var legacyAmbient: [RKRenderLight] = RKRenderLight.defaultRig()
legacyAmbient[0].ambientIntensity = 1.0
if detect(legacyAmbient, occlusion: 0.0) != .default
{
  print("FAIL a stale per-light ambient turned Default into \(detect(legacyAmbient, occlusion: 0.0).displayName)")
  failures += 1
}

// switching a light on, changing it and switching it off again must return to the named style
var toggled: [RKRenderLight] = RKRenderLight.standardRig()
toggled[5].isEnabled = true
toggled[5].diffuseIntensity = 0.9
toggled[5].isEnabled = false
if detect(toggled, occlusion: 1.0) != .camera
{
  print("FAIL a disabled light changed the camera style to \(detect(toggled, occlusion: 1.0).displayName)")
  failures += 1
}

// occlusion strength is part of a style, so the right rig at the wrong strength is no longer that style
if detect(RKRenderLight.defaultRig(), occlusion: 1.0) != .custom
{
  print("FAIL the default rig at legacy occlusion strength should be custom")
  failures += 1
}

if let cameraRig: [RKRenderLight] = RKRenderLight.rig(for: .camera),
   detect(cameraRig, occlusion: 0.0) != .custom
{
  print("FAIL the camera rig at physical occlusion strength should be custom")
  failures += 1
}

// the scene ambient is part of a style in the same way, both its level and its colour
if detect(RKRenderLight.defaultRig(), ambient: 0.5, occlusion: 0.0) != .custom
{
  print("FAIL a dimmed scene ambient should be custom")
  failures += 1
}

if detect(RKRenderLight.defaultRig(),
          ambientColor: NSColor(red: 0.8, green: 0.9, blue: 1.0, alpha: 1.0),
          occlusion: 0.0) != .custom
{
  print("FAIL a tinted scene ambient should be custom")
  failures += 1
}

print(failures == 0 ? "ALL CHECKS PASSED" : "\(failures) CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)
