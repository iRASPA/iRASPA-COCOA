/*************************************************************************************************************
 The MIT License
 
 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.
 
 D.Dubbeldam@uva.nl      http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 J.Vreede@uva.nl      https://www.uva.nl/en/profile/v/r/j.vreede/j.vreede.html
 S.Calero@tue.nl         https://www.tue.nl/en/research/researchers/sofia-calero/
 t.j.h.vlugt@tudelft.nl  http://homepage.tudelft.nl/v9k6y
 
 Permission is hereby granted, free of charge, to any person
 obtaining a copy of this software and associated documentation
 files (the "Software"), to deal in the Software without
 restriction, including without limitation the rights to use,
 copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the
 Software is furnished to do so, subject to the following
 conditions:
 
 The above copyright notice and this permission notice shall be
 included in all copies or substantial portions of the Software.
 
 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
 OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
 NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
 HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
 OTHER DEALINGS IN THE SOFTWARE.
 *************************************************************************************************************/

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Foundation
import UniformTypeIdentifiers
import BinaryCodable
import SymmetryKit
import LogViewKit

/// Shared file-format parsing and pasteboard file-promise utilities used by `ProjectTreeNode`,
/// `Movie`, and `iRASPAObject`.
internal enum PasteboardImportHelper
{
  internal enum ImportedFilePayload
  {
    case irspdoc(Data)
    case iraspa(Data)
    case scene(Scene, displayName: String)
  }
  
  internal static func fileURL(from pasteboardData: Data) -> URL?
  {
    guard let string: String = String(data: pasteboardData, encoding: .utf8),
          let url: URL = URL(string: string) else
    {
      return nil
    }
    let resolvedURL: URL = (url as NSURL).filePathURL ?? url
    guard resolvedURL.isFileURL,
          FileManager.default.fileExists(atPath: resolvedURL.path) else
    {
      return nil
    }
    return resolvedURL
  }
  
  internal static func decodeCompressedProjectNode(from data: Data) -> ProjectTreeNode?
  {
    guard let decompressed: Data = data.decompress(withAlgorithm: .lzma) else { return nil }
    let binaryDecoder: BinaryDecoder = BinaryDecoder(data: [UInt8](decompressed))
    guard let node: ProjectTreeNode = try? binaryDecoder.decode(ProjectTreeNode.self,
                                                                  decodeRepresentedObject: true,
                                                                  decodeChildren: false) else
    {
      return nil
    }
    node.unwrapLazyLocalPresentedObjectIfNeeded()
    return node
  }
  
  /// Creates the appropriate `SKParser` for a structure/volumetric file URL.
  ///
  /// When `onlyAsymmetricUnit` is `nil`, format defaults apply (`false` for CIF/mmCIF, `true` for PDB).
  internal static func makeParser(
    for url: URL,
    data: Data,
    onlyAsymmetricUnit: Bool? = nil,
    asMolecule: Bool = false,
    separatePolymerChains: Bool = false,
    preview: Bool = false
  ) throws -> SKParser
  {
    let displayName: String = url.deletingPathExtension().lastPathComponent
    let upperName: String = url.lastPathComponent.uppercased()
    let ext: String = url.pathExtension.lowercased()
    let contentType: UTType? = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
    
    if contentType?.conforms(to: .poscar) == true || ext == "poscar" || ext == "contcar" || (ext.isEmpty && (upperName == "POSCAR" || upperName == "CONTCAR"))
    {
      return try SKVASPPOSCARParser(displayName: displayName, data: data)
    }
    if ext.isEmpty && upperName == "XDATCAR"
    {
      return try SKVASPXDATCARParser(displayName: displayName, data: data)
    }
    if ext.isEmpty && upperName == "CHGCAR"
    {
      return try SKVASPCHGCARParser(displayName: displayName, data: data)
    }
    if ext.isEmpty && upperName == "LOCPOT"
    {
      return try SKVASPLOCPOTParser(displayName: displayName, data: data)
    }
    if ext.isEmpty && upperName == "ELFCAR"
    {
      return try SKVASPELFCARParser(displayName: displayName, data: data)
    }
    if contentType?.conforms(to: .cif) == true || ext == "cif" || ext == "mmcif"
    {
      return try SKCIFParser(
        displayName: displayName,
        data: data,
        onlyAsymmetricUnit: onlyAsymmetricUnit ?? false,
        asMolecule: asMolecule,
        asProtein: !asMolecule,
        separatePolymerChains: separatePolymerChains
      )
    }
    if contentType?.conforms(to: .pdb) == true || ext == "pdb" || ext == "ent"
    {
      return try SKPDBParser(
        displayName: displayName,
        data: data,
        onlyAsymmetricUnitMolecule: onlyAsymmetricUnit ?? true,
        asMolecule: asMolecule,
        asProtein: !asMolecule,
        preview: preview,
        separatePolymerChains: separatePolymerChains
      )
    }
    if contentType?.conforms(to: .xyz) == true || ext == "xyz"
    {
      return try SKXYZParser(displayName: displayName, data: data)
    }
    if contentType?.conforms(to: .cube) == true || ext == "cube" || ext == "cub"
    {
      return try SKGaussianCubeParser(displayName: displayName, data: data)
    }
    if contentType?.conforms(to: .vtk) == true || ext == "vtk"
    {
      return try SKVTKParser(displayName: displayName, data: data)
    }
    throw BinaryCodableError.unsupportedFileType
  }
  
  internal static func importFile(at url: URL, preview: Bool = false) -> ImportedFilePayload?
  {
    guard FileManager.default.fileExists(atPath: url.path),
          let data: Data = try? Data(contentsOf: url, options: []) else
    {
      return nil
    }
    
    let displayName: String = url.deletingPathExtension().lastPathComponent
    let ext: String = url.pathExtension.lowercased()
    let contentType: UTType? = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
    
    if contentType?.conforms(to: .irspdoc) == true || ext == "irspdoc"
    {
      return .irspdoc(data)
    }
    if contentType?.conforms(to: .iraspa) == true || ext == "iraspa"
    {
      return .iraspa(data)
    }
    
    guard let parser: SKParser = try? makeParser(for: url, data: data, preview: preview),
          let rawScene: [[SKStructure]] = parse(parser) else
    {
      return nil
    }
    return .scene(Scene(parser: rawScene), displayName: displayName)
  }
  
  private static func parse(_ parser: SKParser?) -> [[SKStructure]]?
  {
    guard let parser: SKParser = parser else { return nil }
    do
    {
      try parser.startParsing()
    }
    catch
    {
      return nil
    }
    guard !parser.scene.isEmpty else { return nil }
    return parser.scene
  }
  
  internal static func projectTreeNode(wrapping frame: iRASPAObject) -> ProjectTreeNode
  {
    let displayName: String = frame.object.displayName
    let movie: Movie = Movie(name: displayName, structure: frame)
    return projectTreeNode(wrapping: movie)
  }
  
  internal static func projectTreeNode(wrapping movie: Movie) -> ProjectTreeNode
  {
    let displayName: String = movie.displayName
    let scene: Scene = Scene(name: displayName, movies: [movie])
    let sceneList: SceneList = SceneList(name: displayName, scenes: [scene])
    let project: ProjectStructureNode = ProjectStructureNode(name: displayName, sceneList: sceneList)
    return ProjectTreeNode(displayName: displayName, representedObject: iRASPAProject(structureProject: project))
  }
  
  internal static func encodeProjectTreeNode(_ node: ProjectTreeNode, encodeChildren: Bool) -> Data
  {
    let binaryEncoder: BinaryEncoder = BinaryEncoder()
    binaryEncoder.encode(node, encodeRepresentedObject: true, encodeChildren: encodeChildren)
    return Data(binaryEncoder.data)
  }
  
  internal static func writeCompressedArchive(for node: ProjectTreeNode,
                                              encodeChildren: Bool,
                                              to directoryURL: URL) -> URL?
  {
    let rawDisplayName: String = node.displayName
      .replacingOccurrences(of: "/", with: "-")
      .replacingOccurrences(of: ":", with: "-")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let displayName: String = rawDisplayName.isEmpty ? "Untitled" : rawDisplayName
    let pathExtension: String = URL(fileURLWithPath: NSPasteboardTypeProjectTreeNode.rawValue).pathExtension
    let url: URL = directoryURL.appendingPathComponent(displayName).appendingPathExtension(pathExtension)
    
    let rawData: Data = encodeProjectTreeNode(node, encodeChildren: encodeChildren)
    guard let compressed: Data = rawData.compress(withAlgorithm: .lzma) else
    {
      LogQueue.shared.error(destination: nil, message: "Could not compress data during encoding of \(displayName)")
      return nil
    }
    do
    {
      try compressed.write(to: url, options: .atomicWrite)
      return url
    }
    catch
    {
      LogQueue.shared.error(destination: nil, message: "Could not write temporary file during encoding of \(displayName)")
      return nil
    }
  }
  
  internal static func temporaryFilePasteboardPropertyList(for node: ProjectTreeNode,
                                                           encodeChildren: Bool,
                                                           ofType type: NSPasteboard.PasteboardType) -> Any?
  {
    let tempDirectory: URL = URL(fileURLWithPath: NSTemporaryDirectory())
    guard let url: URL = writeCompressedArchive(for: node, encodeChildren: encodeChildren, to: tempDirectory) else
    {
      return nil
    }
    return (url as NSPasteboardWriting).pasteboardPropertyList(forType: type)
  }
  
  internal static func promisedDragFileURLString(for node: ProjectTreeNode, encodeChildren: Bool) -> String?
  {
    let pasteboard: NSPasteboard = NSPasteboard(name: NSPasteboard.Name.drag)
    guard let locationString: String = pasteboard.string(forType: NSPasteboard.PasteboardType(rawValue: "com.apple.pastelocation")),
          let directoryURL: URL = URL(string: locationString),
          let finalURL: URL = writeCompressedArchive(for: node, encodeChildren: encodeChildren, to: directoryURL) else
    {
      return nil
    }
    return finalURL.absoluteString
  }
}
