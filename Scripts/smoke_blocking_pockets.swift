// Read a '.block' file the way the inspector does, and take the blocking pockets through the
// archive that a project is saved into.
//
// The archive is the part worth checking: blocking pockets were added in version 12 of the
// structure archive, so a document written by an older iRASPA has to keep loading, and one written
// now has to come back with its pockets intact.
//
//   swiftc -O Scripts/smoke_blocking_pockets.swift -o /tmp/smoke_pockets \
//       -F ~/Library/Developer/Xcode/DerivedData/iRASPA-<hash>/Build/Products/Debug
//   /tmp/smoke_pockets Scripts/sample_pockets.block
//
import Foundation
import simd
import AppKit
import iRASPAKit
import BinaryCodable

let arguments: [String] = CommandLine.arguments
let path: String = arguments.count > 1 ? arguments[1] : "Scripts/sample_pockets.block"

guard let contents: String = try? String(contentsOf: URL(fileURLWithPath: path), encoding: String.Encoding.utf8) else
{
  fputs("ERROR: cannot read \(path)\n", stderr)
  exit(1)
}

let blockingPockets: [SIMD4<Double>] = Structure.parseBlockingPockets(contents: contents)
print("read \(blockingPockets.count) blocking pockets from \(URL(fileURLWithPath: path).lastPathComponent)")
for (index, pocket) in blockingPockets.enumerated()
{
  print("  \(index + 1): (\(pocket.x), \(pocket.y), \(pocket.z)) radius \(pocket.w)")
}

// The count on the first line and the comment must not be read as pockets.
if blockingPockets.count != 4
{
  fputs("ERROR: expected 4 blocking pockets\n", stderr)
  exit(1)
}

let crystal: MolecularCrystal = MolecularCrystal()
crystal.blockingPockets = blockingPockets
crystal.applyBlockingPocketProbeMolecule(.nitrogen)

// A material that differs from the defaults in every field, so a field left out of the archive shows up.
crystal.drawBlockingPockets = true
crystal.blockingPocketsFrontSideHDR = false
crystal.blockingPocketsFrontSideHDRExposure = 2.25
crystal.blockingPocketsFrontSideAmbientColor = NSColor(red: 0.1, green: 0.2, blue: 0.3, alpha: 1.0)
crystal.blockingPocketsFrontSideDiffuseColor = NSColor(red: 0.4, green: 0.5, blue: 0.6, alpha: 1.0)
crystal.blockingPocketsFrontSideSpecularColor = NSColor(red: 0.7, green: 0.8, blue: 0.9, alpha: 1.0)
crystal.blockingPocketsFrontSideAmbientIntensity = 0.35
crystal.blockingPocketsFrontSideDiffuseIntensity = 0.65
crystal.blockingPocketsFrontSideSpecularIntensity = 0.85
crystal.blockingPocketsFrontSideShininess = 48.0

let encoder: BinaryEncoder = BinaryEncoder()
crystal.binaryEncode(to: encoder)

do
{
  let decoder: BinaryDecoder = BinaryDecoder(data: encoder.data)
  let decoded: MolecularCrystal = try MolecularCrystal(fromBinary: decoder)

  if decoded.blockingPockets != blockingPockets
  {
    fputs("ERROR: the archive returned \(decoded.blockingPockets)\n", stderr)
    exit(1)
  }
  print("the archive returned all \(decoded.blockingPockets.count) blocking pockets unchanged")

  // The archive stores colour components, not colour spaces, so two colours are the same when they
  // look the same in the space the renderer works in.
  func sameColor(_ lhs: NSColor, _ rhs: NSColor) -> Bool
  {
    guard let a: NSColor = lhs.usingColorSpace(NSColorSpace.genericRGB), let b: NSColor = rhs.usingColorSpace(NSColorSpace.genericRGB) else {return false}
    return abs(a.redComponent - b.redComponent) < 1.0e-3 && abs(a.greenComponent - b.greenComponent) < 1.0e-3 &&
           abs(a.blueComponent - b.blueComponent) < 1.0e-3 && abs(a.alphaComponent - b.alphaComponent) < 1.0e-3
  }

  var differences: [String] = []
  if decoded.drawBlockingPockets != crystal.drawBlockingPockets { differences.append("drawBlockingPockets") }
  if decoded.blockingPocketProbeMolecule != crystal.blockingPocketProbeMolecule { differences.append("probe molecule") }
  if decoded.blockingPocketProbeEpsilon != crystal.blockingPocketProbeEpsilon { differences.append("probe epsilon") }
  if decoded.blockingPocketProbeSigma != crystal.blockingPocketProbeSigma { differences.append("probe sigma") }
  if decoded.blockingPocketsFrontSideHDR != crystal.blockingPocketsFrontSideHDR { differences.append("HDR") }
  if decoded.blockingPocketsFrontSideHDRExposure != crystal.blockingPocketsFrontSideHDRExposure { differences.append("HDR exposure") }
  if !sameColor(decoded.blockingPocketsFrontSideAmbientColor, crystal.blockingPocketsFrontSideAmbientColor) { differences.append("ambient colour") }
  if !sameColor(decoded.blockingPocketsFrontSideDiffuseColor, crystal.blockingPocketsFrontSideDiffuseColor) { differences.append("diffuse colour") }
  if !sameColor(decoded.blockingPocketsFrontSideSpecularColor, crystal.blockingPocketsFrontSideSpecularColor) { differences.append("specular colour") }
  if decoded.blockingPocketsFrontSideAmbientIntensity != crystal.blockingPocketsFrontSideAmbientIntensity { differences.append("ambient intensity") }
  if decoded.blockingPocketsFrontSideDiffuseIntensity != crystal.blockingPocketsFrontSideDiffuseIntensity { differences.append("diffuse intensity") }
  if decoded.blockingPocketsFrontSideSpecularIntensity != crystal.blockingPocketsFrontSideSpecularIntensity { differences.append("specular intensity") }
  if decoded.blockingPocketsFrontSideShininess != crystal.blockingPocketsFrontSideShininess { differences.append("shininess") }

  if !differences.isEmpty
  {
    fputs("ERROR: the archive lost \(differences.joined(separator: ", "))\n", stderr)
    exit(1)
  }
  print("the archive returned the pocket material unchanged")

  // A clone is what a duplicated frame gets, so it has to carry the material too.
  let cloned: MolecularCrystal = MolecularCrystal(clone: decoded)
  if cloned.blockingPocketsFrontSideShininess != crystal.blockingPocketsFrontSideShininess ||
     !sameColor(cloned.blockingPocketsFrontSideDiffuseColor, crystal.blockingPocketsFrontSideDiffuseColor)
  {
    fputs("ERROR: a clone did not keep the pocket material\n", stderr)
    exit(1)
  }
  print("a clone keeps the pocket material")
}
catch let error
{
  fputs("ERROR: \(error)\n", stderr)
  exit(1)
}

// A structure without pockets has to survive the same trip, since that is every structure read from
// a file that has no blocking pockets.
let empty: MolecularCrystal = MolecularCrystal()
let emptyEncoder: BinaryEncoder = BinaryEncoder()
empty.binaryEncode(to: emptyEncoder)
do
{
  let decoded: MolecularCrystal = try MolecularCrystal(fromBinary: BinaryDecoder(data: emptyEncoder.data))
  print("a structure without blocking pockets returns \(decoded.blockingPockets.count)")
}
catch let error
{
  fputs("ERROR: \(error)\n", stderr)
  exit(1)
}
