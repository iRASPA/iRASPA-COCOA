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

import Foundation
import BinaryCodable
import RenderKit
import SimulationKit
import SymmetryKit
import LogViewKit
import MathKit
#if os(macOS)
import CoreServices
#else
import MobileCoreServices
#endif

public let NSPasteboardTypeFrame: NSPasteboard.PasteboardType = NSPasteboard.PasteboardType("nl.iRASPA.Frame")

fileprivate let crystalIcon: NSImage = NSImage(named: "CrystalIcon")!
fileprivate let molecularIcon: NSImage = NSImage(named: "MolecularIcon")!
fileprivate let molecularCrystalIcon: NSImage = NSImage(named: "MolecularCrystalIcon")!
fileprivate let proteinIcon: NSImage = NSImage(named: "ProteinIcon")!
fileprivate let proteinCrystalIcon: NSImage = NSImage(named: "ProteinCrystalIcon")!
fileprivate let ellipsoidIcon: NSImage = NSImage(named: "EllipsoidIcon")!
fileprivate let ellipsoidCrystalIcon: NSImage = NSImage(named: "EllipsoidCrystalIcon")!
fileprivate let cylinderIcon: NSImage = NSImage(named: "CylinderIcon")!
fileprivate let cylinderCrystalIcon: NSImage = NSImage(named: "CylinderCrystalIcon")!
fileprivate let prismIcon: NSImage = NSImage(named: "PrismIcon")!
fileprivate let prismCrystalIcon: NSImage = NSImage(named: "PrismCrystalIcon")!
fileprivate let unknownIcon: NSImage = NSImage(named: "UnknownIcon")!

public final class iRASPAObject: NSObject, ObjectViewer, BinaryDecodable, BinaryEncodable, NSPasteboardReading, NSPasteboardWriting, Copying
{
  public var type: SKStructure.Kind
  public var object: Object
  
  public var allObjects: [Object]
  {
    return [self.object]
  }
  
  public init(object: Object)
  {
    self.type = object.materialType.structureKind
    self.object = object
    super.init()
  }
  
  public convenience init(structure: Structure)
  {
    self.init(object: structure)
  }
  
  public convenience init(primitive: Primitive)
  {
    self.init(object: primitive)
  }
  
  public convenience init(volumetricData: VolumetricData)
  {
    self.init(object: volumetricData)
  }
  
  public init(frame: iRASPAObject)
  {
    self.type = frame.type
    self.object = frame.object
    super.init()
  }
  
  public init(copy: iRASPAObject)
  {
    self.type = copy.type
    switch copy.object
    {
    case let structure as Structure:
      self.object = Structure(copy: structure)
    case let primitive as Primitive:
      self.object = Primitive(copy: primitive)
    case let volumetric as VolumetricData:
      self.object = VolumetricData(copy: volumetric)
    default:
      self.object = Object()
    }
  }
  
  private convenience init?(treeNode data: Data)
  {
    let binaryDecoder: BinaryDecoder = BinaryDecoder(data: [UInt8](data))
    guard let node: ProjectTreeNode = try? binaryDecoder.decode(ProjectTreeNode.self, decodeRepresentedObject: true, decodeChildren: false) else {return nil}
    guard let project: ProjectStructureNode = node.representedObject.project as? ProjectStructureNode else {return nil}
    guard let firstFrame: iRASPAObject = project.sceneList.scenes.first?.movies.first?.frames.first else {return nil}
    self.init(frame: firstFrame)
  }
  
  private convenience init?(movie data: Data)
  {
    let binaryDecoder: BinaryDecoder = BinaryDecoder(data: [UInt8](data))
    guard let movie: Movie = try? binaryDecoder.decode(Movie.self) else {return nil}
    guard let firstFrame: iRASPAObject = movie.frames.first else {return nil}
    self.init(frame: firstFrame)
  }
  
  private convenience init?(frame data: Data)
  {
    let binaryDecoder: BinaryDecoder = BinaryDecoder(data: [UInt8](data))
    guard let frame: iRASPAObject = try? binaryDecoder.decode(iRASPAObject.self) else {return nil}
    self.init(frame: frame)
  }
  
  private convenience init?(iraspa data: Data)
  {
    guard let node: ProjectTreeNode = PasteboardImportHelper.decodeCompressedProjectNode(from: data),
          let project: ProjectStructureNode = node.representedObject.project as? ProjectStructureNode,
          let frame: iRASPAObject = project.sceneList.scenes.first?.movies.first?.frames.first else {return nil}
    self.init(frame: frame)
  }
  
  public var infoPanelIcon: NSImage
  {
    switch(object.materialType)
    {
    case .crystal:
      return crystalIcon
    case .molecularCrystal:
      return molecularCrystalIcon
    case .molecule:
      return molecularIcon
    case .protein:
      return proteinIcon
    case .proteinCrystal:
      return proteinCrystalIcon
    case .dna:
      return proteinIcon
    case .dnaCrystal:
      return proteinCrystalIcon
    case .crystalEllipsoidPrimitive:
      return ellipsoidCrystalIcon
    case .crystalCylinderPrimitive:
      return cylinderCrystalIcon
    case .crystalPolygonalPrismPrimitive:
      return prismCrystalIcon
    case .ellipsoidPrimitive:
      return ellipsoidIcon
    case .cylinderPrimitive:
      return cylinderIcon
    case .polygonalPrismPrimitive:
      return prismIcon
    default:
      return unknownIcon
    }
  }
  
  public var totalNumberOfAtoms: Int
  {
    return (self.object as? AtomViewer)?.atomTreeController.flattenedLeafNodes().reduce(0, { (Result: Int, atomTreeNode: SKAtomTreeNode) -> Int in
      return Result + atomTreeNode.representedObject.copies.filter{$0.type == .copy}.count
    }) ?? 0
  }
  
  public var infoPanelString: String
  {
    return object.displayName + " (\(self.totalNumberOfAtoms) atoms)"
  }
 
  public var frames: [iRASPAObject]
  {
    return [self]
  }
  
  public var allIRASPObjects: [iRASPAObject]
  {
    return [self]
  }
  
  public var selectedRenderFrames: [RKRenderObject]
  {
    return [self.object]
  }
  
  public var allRenderFrames: [RKRenderObject]
  {
    return [self.object]
  }
  
  
  public func swapRepresentedObjects(structure: iRASPAObject)
  {
    swap(&self.type, &structure.type)
    swap(&self.object, &structure.object)
  }
  
  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    let rawType: Int = try decoder.decode(Int.self)
    if rawType == ComposedStructureArchive.envelopeMarker
    {
      let decoded: (kind: SKStructure.Kind, object: Object) = try ComposedStructureArchive.decodePayload(from: decoder)
      self.type = decoded.kind
      self.object = decoded.object
    }
    else
    {
      // Single removable entry point for pre-"iRC2" legacy .irspdoc archives.
      let legacyKind: SKStructure.Kind = SKStructure.Kind(rawValue: rawType) ?? .structure
      self.type = legacyKind
      self.object = try LegacyStructureArchiveAdapter.decodeLegacyObject(kind: legacyKind, from: decoder)
    }
    super.init()
  }
  
  public func binaryEncode(to encoder: BinaryEncoder)
  {
    ComposedStructureArchive.encode(object: self.object, kind: self.type, to: encoder)
  }
  
  public var renderStructure: RKRenderObject
  {
    return object as RKRenderObject
  }
  
  public var hasSelectedObjects: Bool
  {
    if let structure = object as? Structure
    {
      return structure.hasSelectedObjects
    }
    return false
  }
  
  // MARK: -
  // MARK: NSPasteboardReading support
  
  public class func readingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.ReadingOptions
  {
    return NSPasteboard.ReadingOptions()
  }
  
  public class func readableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType]
  {
    return [NSPasteboardTypeFrame,
            NSPasteboardTypeMovie,
            NSPasteboardTypeProjectTreeNode,
            NSPasteboard.PasteboardType.fileURL] // NSPasteboard.PasteboardType.fileURL
  }
  
  public convenience init?(pasteboardPropertyList propertyList: Any, ofType type: NSPasteboard.PasteboardType)
  {
    guard let data: Data = propertyList as? Data else {return nil}
    
    switch(type)
    {
    case NSPasteboardTypeProjectTreeNode:
      self.init(treeNode: data)
    case NSPasteboardTypeMovie:
      self.init(movie: data)
    case NSPasteboardTypeFrame:
      self.init(frame: data)
    case NSPasteboard.PasteboardType.fileURL:
      guard let url: URL = PasteboardImportHelper.fileURL(from: data),
            let payload: PasteboardImportHelper.ImportedFilePayload = PasteboardImportHelper.importFile(at: url) else { return nil }
      switch payload
      {
      case .iraspa(let fileData):
        self.init(iraspa: fileData)
      case .scene(let scene, _):
        guard let frame: iRASPAObject = scene.movies.first?.frames.first else { return nil }
        self.init(frame: frame)
      case .irspdoc:
        return nil
      }
    default:
      return nil
    }
  }
  
  // MARK: -
  // MARK: NSPasteboardWriting support
  
  public func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions
  {
    return NSPasteboard.WritingOptions.promised
  }
  
  public func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType]
  {
    switch(pasteboard.name)
    {
    case NSPasteboard.Name.drag:
      return [NSPasteboardTypeFrame,
              NSPasteboardTypeMovie,
              NSPasteboardTypeProjectTreeNode,
              NSPasteboard.PasteboardType(rawValue: kPasteboardTypeFilePromiseContent),
              NSPasteboard.PasteboardType(rawValue: kPasteboardTypeFileURLPromise)]
    case NSPasteboard.Name.general:
      return [NSPasteboardTypeFrame,
              NSPasteboardTypeMovie,
              NSPasteboardTypeProjectTreeNode,
              NSPasteboard.PasteboardType.fileURL]
    default:
      return [NSPasteboardTypeFrame]
    }
  }
  
 
  
  public func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any?
  {
    switch(type)
    {
    case NSPasteboardTypeFrame:
      let binaryEncoder: BinaryEncoder = BinaryEncoder()
      binaryEncoder.encode(self)
      return Data(binaryEncoder.data)
    case NSPasteboardTypeMovie:
      let displayName: String = object.displayName
      let movie: Movie = Movie(name: displayName, structure: self)
      let binaryEncoder: BinaryEncoder = BinaryEncoder()
      binaryEncoder.encode(movie)
      return Data(binaryEncoder.data)
    case NSPasteboardTypeProjectTreeNode:
      return PasteboardImportHelper.encodeProjectTreeNode(PasteboardImportHelper.projectTreeNode(wrapping: self), encodeChildren: false)
    case NSPasteboard.PasteboardType.fileURL:
      // used for (1) writing to NSSharingService (email-attachment)
      //          (2) used to 'paste' into the Finder
      return PasteboardImportHelper.temporaryFilePasteboardPropertyList(for: PasteboardImportHelper.projectTreeNode(wrapping: self),
                                                                        encodeChildren: false,
                                                                        ofType: type)
    case NSPasteboard.PasteboardType(rawValue: kPasteboardTypeFilePromiseContent):
      // used for dragging to the Finder
      // write the ProjectTreeNodePasteboardType UTI that will be asked next by calling
      // outlineView(_:namesOfPromisedFilesDroppedAtDestination:forDraggedItems:)
      return NSPasteboardTypeProjectTreeNode.rawValue
    case NSPasteboard.PasteboardType(rawValue: kPasteboardTypeFileURLPromise):
      // used for dragging to the Finder if 'kPasteboardTypeFilePromiseContent' is not available
      return PasteboardImportHelper.promisedDragFileURLString(for: PasteboardImportHelper.projectTreeNode(wrapping: self),
                                                              encodeChildren: false)
    default:
      return nil
    }
  }
  
  public static func == (lhs: iRASPAObject, rhs: iRASPAObject) -> Bool
  {
    return lhs.object === rhs.object
  }
}
