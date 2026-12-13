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
import SymmetryKit
import RenderKit
import MathKit
import LogViewKit
import simd
#if os(macOS)
import CoreServices
#else
import MobileCoreServices
#endif


fileprivate let movieSingleFrameIcon: NSImage = NSImage(named: "MovieSingleFrameIcon")!
fileprivate let movieMultipleFramesIcon: NSImage = NSImage(named: "MovieMultipleFramesIcon")!
fileprivate let unknownIcon: NSImage = NSImage(named: "UnknownIcon")!

// A Movie is a list of structure-data, each element is a snapshot/frame

public let NSPasteboardTypeMovie: NSPasteboard.PasteboardType = NSPasteboard.PasteboardType("nl.iRASPA.Movie")

public final class Movie: NSObject, ObjectViewer, NSPasteboardWriting, NSPasteboardReading, BinaryDecodable, BinaryEncodable
{
  private static var classVersionNumber: Int = 1
  
  public var displayName : String = ""
  
  public var isLoading: Bool = false
  public weak var importOperation: Foundation.Operation? = nil
  
  /// Returns all the frames in the movie
  public var frames: [iRASPAObject]
  
  public var filteredAndSortedObjects: [iRASPAObject] = [iRASPAObject]()
  
  public var selectedFrame: iRASPAObject? = nil
  public var selectedFrames: Set< iRASPAObject > = Set()
  
  public var filterPredicate: (iRASPAObject) -> Bool = {_ in return true}
  var sortDescriptors: [NSSortDescriptor] = []
  
 
  // MARK: Protocol ObjectViewer
  //===================================================================
  
  public var allIRASPObjects: [iRASPAObject]
  {
    return self.frames.compactMap{$0}
  }
  
  public var selectedRenderFrames: [RKRenderObject]
  {
    return self.selectedFrames.map{$0.renderStructure}
  }
  
  public var allRenderFrames: [RKRenderObject]
  {
    return self.frames.map{$0.renderStructure}
  }
  
  public convenience init(displayName: String)
  {
    self.init()
    self.displayName = displayName
  }
  
  public convenience init(name: String, structure: iRASPAObject)
  {
    self.init()
    self.displayName = name
    self.frames.append(structure)
    self.selectedFrame = nil
  }
  
  public convenience init(frame: iRASPAObject)
  {
    self.init()
    self.displayName = frame.object.displayName
    self.frames.append(frame)
    self.selectedFrame = self.frames.first
  }
  
  public convenience init(frames: [iRASPAObject])
  {
    self.init()
    self.displayName = frames.first?.object.displayName ?? "unknown"
    self.frames = frames
    self.selectedFrame = self.frames.first
  }
  
  public convenience init(displayName: String, frames: [iRASPAObject])
  {
    self.init()
    self.displayName = displayName
    self.selectedFrame = frames.first
    for frame in frames
    {
      self.frames.append(frame)
    }
  }
  
  public init(movie: Movie)
  {
    self.displayName = movie.displayName
    self.frames = movie.frames
  }
  
  private convenience init?(treeNode data: Data)
  {
    let binaryDecoder: BinaryDecoder = BinaryDecoder(data: [UInt8](data))
    guard let projectTreeNode: ProjectTreeNode = try? binaryDecoder.decode(ProjectTreeNode.self, decodeRepresentedObject: true, decodeChildren: false) else {return nil}
    guard let project: ProjectStructureNode = projectTreeNode.representedObject.project as? ProjectStructureNode else {return nil}
    guard let movie: Movie = project.sceneList.scenes.first?.movies.first else {return nil}
    self.init(movie: movie)
  }
  
  private convenience init?(movie data: Data)
  {
    let binaryDecoder: BinaryDecoder = BinaryDecoder(data: [UInt8](data))
    guard let movie: Movie = try? binaryDecoder.decode(Movie.self) else {return nil}
    self.init(movie: movie)
  }
  
  private convenience init?(frame data: Data)
  {
    let binaryDecoder: BinaryDecoder = BinaryDecoder(data: [UInt8](data))
    guard let frame: iRASPAObject = try? binaryDecoder.decode(iRASPAObject.self) else {return nil}
    let movie: Movie = Movie.init(name: frame.object.displayName, structure: frame)
    self.init(movie: movie)
  }
  
  private convenience init?(iraspa data: Data)
  {
    guard let node: ProjectTreeNode = PasteboardImportHelper.decodeCompressedProjectNode(from: data),
          let project: ProjectStructureNode = node.representedObject.project as? ProjectStructureNode,
          let movie: Movie = project.sceneList.scenes.first?.movies.first else {return nil}
    self.init(movie: movie)
  }
  
  public override var description: String
  {
    return "Movie (\(super.description)), arranged structure-objects: \(self.frames)"
  }
  
  public var allObjects: [Object]
  {
    return self.frames.compactMap{$0.object}
  }
  
  public var infoPanelIcon: NSImage
  {
    switch(frames.count)
    {
    case 0:
      return unknownIcon
    case 1:
      return movieSingleFrameIcon
    default:
      return movieMultipleFramesIcon
    }
  }
  
  public var totalNumberOfAtoms: Int
  {
    return self.frames.map{$0.totalNumberOfAtoms}.reduce(0,+)
  }
  
  public var infoPanelString: String
  {
    let numberOfAtoms: [Int] = self.frames.map{$0.totalNumberOfAtoms}
    let minimumNumberOfAtoms: Int = numberOfAtoms.min() ?? 0
    let maximumNumberOfAtoms: Int = numberOfAtoms.max() ?? 0
    let atomInfoString: String = (minimumNumberOfAtoms == maximumNumberOfAtoms) ? " (\(minimumNumberOfAtoms) atoms)" : " (min \(minimumNumberOfAtoms) atoms, max \(maximumNumberOfAtoms) atoms)"
    return self.displayName + atomInfoString
  }
  
  public var isVisible: Bool
  {
    get
    {
      // Create a key for elements and their frequency
      var times: [Bool: Int] = [true:0, false:0]
      let boolArray: [Bool] = self.frames.map{ return $0.object.isVisible }
      for bool in boolArray
      {
        // Every time there is a repeat value add one to that key
        times[bool] = (times[bool] ?? 0) + 1
      }
      
      // This is for sorting the values
      return times[true]! >= times[false]! ? true : false
    }
    set(newValue)
    {
      self.frames.forEach{$0.object.isVisible = newValue}
    }
  }
  
  
  public override init()
  {
    frames = []
  }
  
  
  // MARK: -
  // MARK: NSPasteboardWriting support
  
  // 1) an object added to the pasteboard will first be sent an 'writableTypesForPasteboard' message
  // 2) the object will then receive an 'pasteboardPropertyListForType' for each of these types
  
  
  public func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType]
  {
    switch(pasteboard.name)
    {
    case NSPasteboard.Name.drag:
      return [NSPasteboardTypeMovie,
              NSPasteboardTypeProjectTreeNode,
              NSPasteboardTypeFrame,
              NSPasteboard.PasteboardType(rawValue: kPasteboardTypeFilePromiseContent),
              NSPasteboard.PasteboardType(rawValue: kPasteboardTypeFileURLPromise)]
    case NSPasteboard.Name.general:
      return [NSPasteboardTypeMovie,
              NSPasteboardTypeProjectTreeNode,
              NSPasteboardTypeFrame,
              NSPasteboard.PasteboardType.fileURL]
    default:
      return [NSPasteboardTypeMovie]
    }
  }
  
  public func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions
  {
    return NSPasteboard.WritingOptions.promised
  }
  
  public func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any?
  {
    switch(type)
    {
    case NSPasteboardTypeFrame:
      guard let frame: iRASPAObject = frames.first else {return nil}
      let binaryEncoder: BinaryEncoder = BinaryEncoder()
      binaryEncoder.encode(frame)
      return Data(binaryEncoder.data)
    case NSPasteboardTypeMovie:
      let binaryEncoder: BinaryEncoder = BinaryEncoder()
      binaryEncoder.encode(self)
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
  
  
  // MARK: -
  // MARK: NSPasteboardReading support
  
  // 1) the pasteboard will try to find a class that can read pasteboard data, sending it an 'readableTypesForPasteboard' message
  // 2) once such a class had been found, it will sent the class an 'init' message
  
  public class func readingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.ReadingOptions
  {
    return NSPasteboard.ReadingOptions()
  }
  
  public class func readableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType]
  {
    return [NSPasteboardTypeMovie,
            NSPasteboardTypeProjectTreeNode,
            NSPasteboardTypeFrame,
            NSPasteboard.PasteboardType.fileURL]
  }
  
  public convenience required init?(pasteboardPropertyList propertyList: Any, ofType type: NSPasteboard.PasteboardType)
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
        guard let movie: Movie = scene.movies.first else { return nil }
        self.init(movie: movie)
      case .irspdoc:
        return nil
      }
    default:
      return nil
    }
  }
  
  public static func ==(lhs: Movie, rhs: Movie) -> Bool
  {
    return lhs === rhs
  }
  
  // MARK: -
  // MARK: Binary Encodable support
  
  public func binaryEncode(to encoder: BinaryEncoder)
  {
    encoder.encode(Movie.classVersionNumber)
    encoder.encode(self.displayName)
    encoder.encode(self.frames)
  }

  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    if readVersionNumber > Movie.classVersionNumber
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    self.displayName = try decoder.decode(String.self)
    self.frames = try decoder.decode([iRASPAObject].self)
  }
}

