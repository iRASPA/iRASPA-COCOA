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
          let url: URL = URL(string: string),
          FileManager.default.fileExists(atPath: url.path) else
    {
      return nil
    }
    return url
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
  
  internal static func importFile(at url: URL, preview: Bool = false) -> ImportedFilePayload?
  {
    guard FileManager.default.fileExists(atPath: url.path),
          let data: Data = try? Data(contentsOf: url, options: []) else
    {
      return nil
    }
    
    let displayName: String = url.deletingPathExtension().lastPathComponent
    let upperName: String = url.lastPathComponent.uppercased()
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
    
    let parsedScene: [[SKStructure]]?
    if contentType?.conforms(to: .poscar) == true || ext == "poscar" || (ext.isEmpty && (upperName == "POSCAR" || upperName == "CONTCAR"))
    {
      parsedScene = parse(try? SKVASPPOSCARParser(displayName: displayName, data: data))
    }
    else if ext.isEmpty && upperName == "XDATCAR"
    {
      parsedScene = parse(try? SKVASPXDATCARParser(displayName: displayName, data: data))
    }
    else if contentType?.conforms(to: .cif) == true || ext == "cif"
    {
      parsedScene = parse(try? SKCIFParser(displayName: displayName, data: data))
    }
    else if contentType?.conforms(to: .pdb) == true || ext == "pdb" || ext == "ent"
    {
      parsedScene = parse(try? SKPDBParser(displayName: displayName, data: data, onlyAsymmetricUnitMolecule: true, asMolecule: false, asProtein: true, preview: preview))
    }
    else if contentType?.conforms(to: .xyz) == true || ext == "xyz"
    {
      parsedScene = parse(try? SKXYZParser(displayName: displayName, data: data))
    }
    else if contentType?.conforms(to: .cube) == true || ext == "cube" || ext == "cub"
    {
      parsedScene = parse(try? SKGaussianCubeParser(displayName: displayName, data: data))
    }
    else if contentType?.conforms(to: .vtk) == true || ext == "vtk"
    {
      parsedScene = parse(try? SKVTKParser(displayName: displayName, data: data))
    }
    else if upperName == "CHGCAR" || upperName == "LOCPOT" || upperName == "ELFCAR"
    {
      parsedScene = parse(try? SKVASPCHGCARParser(displayName: displayName, data: data))
    }
    else
    {
      return nil
    }
    
    guard let rawScene: [[SKStructure]] = parsedScene else { return nil }
    return .scene(Scene(parser: rawScene), displayName: displayName)
  }
  
  private static func parse(_ parser: SKParser?) -> [[SKStructure]]?
  {
    guard let parser: SKParser = parser else { return nil }
    try? parser.startParsing()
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
    let displayName: String = node.displayName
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
