// Checks the two halves of the Fancy styles: that the material is the diffuse-lit one, and that the
// edge cueing that goes with it survives a trip through the document format.
//
// The cueing lives on each structure rather than on the scene, so it is the structures that have to
// round trip, and each of the four kinds that can carry ribbons writes its own version-numbered list.
//
// The round trip is worth testing on its own. Encoding and decoding a project are two hand-written
// lists that have to stay in the same order, and a field read back in the wrong place does not fail
// loudly, it quietly returns a neighbouring field's bytes.
//
// Usage: smoke_edge_cueing

import Foundation
import AppKit
import iRASPAKit
import SymmetryKit
import RenderKit
import BinaryCodable

var failures: [String] = []

func check(_ condition: Bool, _ description: String)
{
  if !condition
  {
    failures.append(description)
  }
}

// -- the document format ---------------------------------------------------------------------------

func roundTrip<T: BinaryDecodable & BinaryEncodable>(_ object: T) -> T?
{
  let encoder: BinaryEncoder = BinaryEncoder()
  encoder.encode(object)
  return try? T(fromBinary: BinaryDecoder(data: encoder.data))
}

for cueing: RKEdgeCueing in RKEdgeCueing.presets
{
  let structure: Protein = Protein()
  structure.atomEdgeCueing = cueing
  structure.ribbonEdgeCueing = cueing

  // fields written on either side of them, to catch a decode that has slipped by one
  structure.atomRepresentationStyle = Structure.RepresentationStyle.licorice
  structure.ribbonShininess = 5.5

  guard let restored: Protein = roundTrip(structure) else
  {
    failures.append("a protein with \(cueing.description) could not be read back")
    continue
  }

  check(restored.atomEdgeCueing == cueing, "atom \(cueing.description) came back as \(restored.atomEdgeCueing.description)")
  check(restored.ribbonEdgeCueing == cueing, "ribbon \(cueing.description) came back as \(restored.ribbonEdgeCueing.description)")
  check(restored.atomRepresentationStyle == Structure.RepresentationStyle.licorice, "the representation style did not survive alongside \(cueing.description)")
  check(abs(restored.ribbonShininess - 5.5) < 1.0e-9, "the ribbon shininess did not survive alongside \(cueing.description)")
}

for (name, structure) in [("a protein crystal", ProteinCrystal() as Structure), ("DNA", DNA() as Structure), ("a DNA crystal", DNACrystal() as Structure)]
{
  structure.atomEdgeCueing = RKEdgeCueing.halos
  (structure as? DNARibbonStructureEditor)?.ribbonEdgeCueing = RKEdgeCueing.contours
  (structure as? ProteinRibbonStructureEditor)?.ribbonEdgeCueing = RKEdgeCueing.contours

  let encoder: BinaryEncoder = BinaryEncoder()
  encoder.encode(structure)
  let decoder: BinaryDecoder = BinaryDecoder(data: encoder.data)

  guard let restored: Structure = try? type(of: structure).init(fromBinary: decoder) else
  {
    failures.append("\(name) could not be read back")
    continue
  }

  check(restored.atomEdgeCueing == RKEdgeCueing.halos, "\(name) lost its atom cueing")
  let ribbon: RKEdgeCueing? = (restored as? ProteinRibbonStructureEditor)?.ribbonEdgeCueing ?? (restored as? DNARibbonStructureEditor)?.ribbonEdgeCueing
  check(ribbon == RKEdgeCueing.contours, "\(name) lost its ribbon cueing")
}

// A structure written before the cueing existed has none recorded, and has to come back with none
// rather than with whatever the field would have read from the bytes that follow it.
let plain: Protein = Protein()
check(plain.atomEdgeCueing == RKEdgeCueing.off, "a new structure should start with no atom cueing")
check(plain.ribbonEdgeCueing == RKEdgeCueing.off, "a new structure should start with no ribbon cueing")

// -- the material ---------------------------------------------------------------------------------

let structure: Protein = Protein()
if let editor: ProteinRibbonStructureEditor = structure as ProteinRibbonStructureEditor?
{
  editor.applyIllustrativeRibbonAppearance()

  check(editor.matchesIllustrativeRibbonAppearance(), "a freshly applied Illustrative ribbon does not match itself")
  check(editor.ribbonDiffuseIntensity > 0.0, "the Illustrative ribbon has lost its diffuse term, which is what carries the shape of a sheet")
  check(editor.ribbonAmbientOcclusion, "the Illustrative ribbon should have occlusion on")
  check(editor.ribbonRepresentationStyle == ProteinRibbonRepresentationStyle.illustrative, "applying Illustrative did not name the style")
  check(editor.ribbonEdgeCueing == RKEdgeCueing.contoursAndHalos, "applying Illustrative did not switch its cues on")

  // The cueing is what separates the two occluded styles, so switching it off by hand leaves the
  // ribbon on Fancy rather than on Custom.
  editor.ribbonEdgeCueing = RKEdgeCueing.off
  check(!editor.matchesIllustrativeRibbonAppearance(), "turning the cues off left the ribbon reading as Illustrative")
  editor.recheckRibbonRepresentationStyle()
  check(editor.ribbonRepresentationStyle == ProteinRibbonRepresentationStyle.fancy, "turning the ribbon cues off did not leave it on Fancy")

  editor.applyFancyRibbonAppearance()
  check(editor.matchesFancyRibbonAppearance(), "a freshly applied Fancy ribbon does not match itself")
  check(editor.ribbonRepresentationStyle == ProteinRibbonRepresentationStyle.fancy, "applying Fancy did not name the style")
  check(editor.ribbonEdgeCueing == RKEdgeCueing.off, "applying Fancy did not clear its cues")

  // one cue on its own is nobody's style
  editor.ribbonEdgeCueing = RKEdgeCueing.halos
  editor.recheckRibbonRepresentationStyle()
  check(editor.ribbonRepresentationStyle == ProteinRibbonRepresentationStyle.custom, "halos alone did not make the ribbon Custom")

  editor.applyDefaultRibbonAppearance()
  check(!editor.matchesFancyRibbonAppearance(), "the Default ribbon is being read as Fancy")
  check(editor.matchesDefaultRibbonAppearance(), "a freshly applied Default ribbon does not match itself")
  check(editor.ribbonEdgeCueing == RKEdgeCueing.off, "applying Default did not clear the cues")

  editor.ribbonEdgeCueing = RKEdgeCueing.contours
  check(!editor.matchesDefaultRibbonAppearance(), "adding cues left the ribbon reading as Default")

  // and the same for the atoms, whose QuteMol style is the one the paper describes
  let atoms: Protein = Protein()
  atoms.setRepresentationStyle(style: Structure.RepresentationStyle.quteMol)
  check(atoms.atomEdgeCueing == RKEdgeCueing.contoursAndHalos, "applying QuteMol atoms did not switch their cues on")
  atoms.recheckRepresentationStyle()
  check(atoms.atomRepresentationStyle == Structure.RepresentationStyle.quteMol, "a freshly applied QuteMol atom style does not read back as QuteMol")

  atoms.atomEdgeCueing = RKEdgeCueing.off
  atoms.recheckRepresentationStyle()
  check(atoms.atomRepresentationStyle == Structure.RepresentationStyle.fancy, "turning the atom cues off did not leave the style on Fancy")

  atoms.setRepresentationStyle(style: Structure.RepresentationStyle.fancy)
  check(atoms.atomEdgeCueing == RKEdgeCueing.off, "applying Fancy atoms did not clear their cues")
  atoms.recheckRepresentationStyle()
  check(atoms.atomRepresentationStyle == Structure.RepresentationStyle.fancy, "a freshly applied Fancy atom style does not read back as Fancy")

  atoms.setRepresentationStyle(style: Structure.RepresentationStyle.default)
  check(atoms.atomEdgeCueing == RKEdgeCueing.off, "applying Default atoms did not clear their cues")
  atoms.recheckRepresentationStyle()
  check(atoms.atomRepresentationStyle == Structure.RepresentationStyle.default, "a freshly applied Default atom style does not read back as Default")

  atoms.atomEdgeCueing = RKEdgeCueing.contours
  atoms.recheckRepresentationStyle()
  check(atoms.atomRepresentationStyle == Structure.RepresentationStyle.custom, "adding atom cues did not make the style Custom")
}
else
{
  failures.append("a Protein is no longer a ribbon editor")
}

// DNA keeps its ribbon styles apart from the protein ones, so it has to be asked separately.
let dna: DNA = DNA()
if let editor: DNARibbonStructureEditor = dna as DNARibbonStructureEditor?
{
  editor.applyIllustrativeRibbonAppearance()
  check(editor.ribbonEdgeCueing == RKEdgeCueing.contoursAndHalos, "applying Illustrative to a DNA ribbon did not switch its cues on")

  editor.applyFancyRibbonAppearance()
  check(editor.ribbonEdgeCueing == RKEdgeCueing.off, "applying Fancy to a DNA ribbon did not clear its cues")

  editor.applyDefaultDnaRibbonAppearance()
  check(editor.ribbonEdgeCueing == RKEdgeCueing.off, "applying Default to a DNA ribbon did not clear its cues")
}
else
{
  failures.append("a DNA is no longer a ribbon editor")
}

// -- report ---------------------------------------------------------------------------------------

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
