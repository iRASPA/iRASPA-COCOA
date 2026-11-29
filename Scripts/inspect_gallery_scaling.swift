// Report the numbers that decide how large atoms and bonds are drawn, for one project in a document.
//
// The atom and bond radii come from several values that have to agree with each other, some stored
// per structure and some per atom, and a document written by an older version can carry a
// combination the current code would never produce. Printing them side by side, together with the
// radii the shaders would work out from them, says whether a structure is inconsistent and where.
//
//   swiftc -O Scripts/inspect_gallery_scaling.swift -F ./build/Debug \
//     -Xlinker -rpath -Xlinker ./build/Debug -o /tmp/inspect_scaling
//   /tmp/inspect_scaling iRASPA/StructureDatabases/Gallery.irspdoc "H2O-elf (CPMD)"
//
import Foundation
import BinaryCodable
import ZIPFoundation
import SymmetryKit
import RenderKit
import iRASPAKit

let arguments: [String] = CommandLine.arguments
if arguments.count < 2
{
  print("usage: inspect_gallery_scaling <document.irspdoc> [project name fragment]")
  exit(2)
}

let wanted: String? = arguments.count > 2 ? arguments[2] : nil

guard let archive: Archive = Archive(url: URL(fileURLWithPath: arguments[1]), accessMode: Archive.AccessMode.read) else
{
  print("cannot open \(arguments[1])")
  exit(1)
}

func bytes(of entryName: String) -> [UInt8]?
{
  guard let entry: Entry = archive[entryName] else {return nil}
  var data: Data = Data(capacity: entry.uncompressedSize)
  guard let _ = try? archive.extract(entry, consumer: {data.append($0)}) else {return nil}
  return [UInt8](data)
}

guard let projectData: [UInt8] = bytes(of: "nl.darkwing.iRASPA_projectData"),
      let documentData: DocumentData = try? BinaryDecoder(data: projectData).decode(DocumentData.self) else
{
  print("cannot read the project index")
  exit(1)
}

/// Everything the shaders need to know about how big to draw an atom or a bond.
///
/// The two are meant to agree under the licorice style, where an atom is drawn as a ball the same
/// width as the bond so that the whole molecule reads as one tube.
func report(_ structure: Structure, name: String)
{
  let atoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
  let radii: [Double] = atoms.map{$0.drawRadius}

  print("  \(name)  [\(type(of: structure))]")
  print("    style \(structure.atomRepresentationStyle), type \(structure.atomRepresentationType)")
  print("    atomScaleFactor \(structure.atomScaleFactor), bondScaleFactor \(structure.bondScaleFactor)")
  print("    stored drawRadius: \(radii.map{String(format: "%.4f", $0)}.joined(separator: ", "))")

  // What the shaders will draw, worked out from the instance buffers the structure hands them
  // rather than from the stored values, since it is the buffers that carry the mistake.
  guard let atomSource: RKRenderAtomSource = structure as? RKRenderAtomSource else {return}
  let instances: [RKInPerInstanceAttributesAtoms] = atomSource.renderAtoms
  let instanceRadius: Double = Double(instances.first?.scale.x ?? 1.0)
  let atomRadius: Double = (structure.isUnity ? structure.bondScaleFactor : 1.0) * structure.atomScaleFactor * instanceRadius
  print("    instance scale \(String(format: "%.4f", instanceRadius))")
  print("    drawn atom radius \(String(format: "%.4f", atomRadius)), drawn bond radius \(String(format: "%.4f", structure.bondScaleFactor))")

  if structure.atomRepresentationType == .unity && abs(atomRadius - structure.bondScaleFactor) > 1.0e-6
  {
    print("    MISMATCH: the atom is \(String(format: "%.2f", atomRadius / structure.bondScaleFactor)) times the bond")
  }
}

for node: ProjectTreeNode in documentData.projectLocalRootNode.flattenedNodes()
{
  if let wanted = wanted, !node.displayName.contains(wanted) {continue}
  guard let blob: [UInt8] = bytes(of: "nl.darkwing.iRASPA_Project_" + node.representedObject.fileNameUUID) else {continue}

  node.representedObject.data = Data(blob)
  node.unwrapLazyLocalPresentedObjectIfNeeded()

  guard let project: ProjectStructureNode = node.representedObject.loadedProjectStructureNode else {continue}

  print("project \"\(node.displayName)\"")
  for scene in project.sceneList.scenes
  {
    for movie in scene.movies
    {
      for frame in movie.frames
      {
        if let structure: Structure = frame.object as? Structure
        {
          report(structure, name: structure.displayName)
        }
      }
    }
  }
}
