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
import CloudKit
import OperationKit
import SimulationKit
import Compression
import RenderKit
import SymmetryKit
import LogViewKit
import ZIPFoundation
import MathKit
#if os(macOS)
import CoreServices
#else
import MobileCoreServices
#endif

// MARK: - Pasteboard, File Import, Copying & Lazy Project Unwrapping

extension ProjectTreeNode
{
  internal convenience init?(treeNode data: Data)
  {
    let binaryDecoder: BinaryDecoder = BinaryDecoder(data: [UInt8](data))
    guard let node: ProjectTreeNode = try? binaryDecoder.decode(ProjectTreeNode.self, decodeRepresentedObject: true, decodeChildren: true) else { return nil }
    self.init(treeNode: node)
    self.isEditable = true
  }

  internal convenience init?(movie data: Data)
  {
    let binaryDecoder: BinaryDecoder = BinaryDecoder(data: [UInt8](data))
    guard let movie: Movie = try? binaryDecoder.decode(Movie.self) else { return nil }
    let scene: Scene = Scene(name: movie.displayName, movies: [movie])
    let sceneList: SceneList = SceneList(name: movie.displayName, scenes: [scene])
    let project: ProjectStructureNode = ProjectStructureNode(name: movie.displayName, sceneList: sceneList)
    let node: ProjectTreeNode = ProjectTreeNode(displayName: movie.displayName, representedObject: iRASPAProject(structureProject: project))
    self.init(treeNode: node)
    self.isEditable = true
  }

  internal convenience init?(frame data: Data)
  {
    let binaryDecoder: BinaryDecoder = BinaryDecoder(data: [UInt8](data))
    guard let iraspaStructure: iRASPAObject = try? binaryDecoder.decode(iRASPAObject.self) else { return nil }
    let displayName: String = iraspaStructure.object.displayName
    let movie: Movie = Movie(name: displayName, structure: iraspaStructure)
    let scene: Scene = Scene(name: displayName, movies: [movie])
    let sceneList: SceneList = SceneList(name: displayName, scenes: [scene])
    let project: ProjectStructureNode = ProjectStructureNode(name: displayName, sceneList: sceneList)
    let node: ProjectTreeNode = ProjectTreeNode(displayName: displayName, representedObject: iRASPAProject(structureProject: project))
    self.init(treeNode: node)
    self.isEditable = true
  }

  internal convenience init?(iraspa data: Data)
  {
    guard let data = data.decompressProjectArchiveData() else { return nil }
    let binaryDecoder: BinaryDecoder = BinaryDecoder(data: [UInt8](data))
    guard let node: ProjectTreeNode = try? binaryDecoder.decode(ProjectTreeNode.self, decodeRepresentedObject: true, decodeChildren: true) else { return nil }
    self.init(treeNode: node)
    self.isEditable = true
  }

  internal convenience init?(irspdoc data: Data)
  {
    var documentData: DocumentData = DocumentData()
    guard let archive = Archive(data: data, accessMode: .read, preferredEncoding: .utf8) else { return nil }

    let dictionary = Dictionary(grouping: archive, by: { $0.path })

    if let projectEntry = archive["nl.darkwing.iRASPA_projectData"]
    {
      var readData: Data = Data(capacity: projectEntry.uncompressedSize)
      let _ = try? archive.extract(projectEntry, consumer: { (chunk: Data) in
        readData.append(chunk)
      })
      do
      {
        documentData = try BinaryDecoder(data: [UInt8](readData)).decode(DocumentData.self)
      }
      catch
      {
        return nil
      }
    }

    let roots: [ProjectTreeNode] = Array(documentData.projectLocalRootNode.childNodes)
    guard !roots.isEmpty else { return nil }

    for projectTreeNode in documentData.projectLocalRootNode.flattenedNodes()
    {
      if let entry: Entry = dictionary["nl.darkwing.iRASPA_Project_" + projectTreeNode.representedObject.fileNameUUID]?.first
      {
        do
        {
          var readData: Data = Data(capacity: entry.uncompressedSize)
          let _ = try archive.extract(entry, consumer: { (chunk: Data) in
            readData.append(chunk)
          })
          projectTreeNode.representedObject.data = readData
        }
        catch
        {
          return nil
        }
      }
    }

    if roots.count == 1, let only = roots.first
    {
      only.unwrapLazyLocalPresentedObjectIfNeeded()
      self.init(treeNode: only)
      return
    }

    let wrapper = ProjectTreeNode(displayName: "Imported", representedObject: iRASPAProject(group: ProjectGroup(name: "Imported")))
    wrapper.isDropEnabled = true
    wrapper.isExpanded = true
    for child in roots
    {
      child.parentNode = nil
      wrapper.childNodes.append(child)
      child.parentNode = wrapper
    }
    self.init(treeNode: wrapper)
  }

  public convenience init?(url: URL, preview: Bool)
  {
    guard let payload: PasteboardImportHelper.ImportedFilePayload = PasteboardImportHelper.importFile(at: url, preview: preview) else
    {
      return nil
    }
    switch payload
    {
    case .irspdoc(let data):
      self.init(irspdoc: data)
    case .iraspa(let data):
      self.init(iraspa: data)
    case .scene(let scene, let displayName):
      let sceneList: SceneList = SceneList(name: displayName, scenes: [scene])
      let project: ProjectStructureNode = ProjectStructureNode(name: displayName, sceneList: sceneList)
      self.init(treeNode: ProjectTreeNode(displayName: displayName, representedObject: iRASPAProject(structureProject: project)))
      self.isEditable = true
    }
  }

  // MARK: - NSPasteboardWriting Support

  public func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType]
  {
    switch pasteboard.name
    {
    case NSPasteboard.Name.drag:
      return [NSPasteboardTypeProjectTreeNode,
              NSPasteboardTypeFrame,
              NSPasteboardTypeMovie,
              NSPasteboard.PasteboardType(rawValue: kPasteboardTypeFilePromiseContent),
              NSPasteboard.PasteboardType(rawValue: kPasteboardTypeFileURLPromise)]
    case NSPasteboard.Name.general:
      return [NSPasteboardTypeProjectTreeNode, NSPasteboard.PasteboardType.fileURL]
    default:
      return [NSPasteboardTypeProjectTreeNode]
    }
  }

  public func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions
  {
    switch pasteboard.name
    {
    case NSPasteboard.Name.drag:
      return NSPasteboard.WritingOptions.promised
    case NSPasteboard.Name.general:
      return NSPasteboard.WritingOptions()
    default:
      return NSPasteboard.WritingOptions.promised
    }
  }

  public func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any?
  {
    switch type
    {
    case NSPasteboardTypeProjectTreeNode:
      let binaryEncoder: BinaryEncoder = BinaryEncoder()
      binaryEncoder.encode(self, encodeRepresentedObject: true, encodeChildren: true)
      return Data(binaryEncoder.data)
    case NSPasteboardTypeFrame:
      unwrapLazyLocalPresentedObjectIfNeeded()
      guard let project: ProjectStructureNode = representedObject.project as? ProjectStructureNode,
            let movie: Movie = project.sceneList.scenes.first?.movies.first,
            let frame: iRASPAObject = movie.frames.first else { return nil }
      let binaryEncoder: BinaryEncoder = BinaryEncoder()
      binaryEncoder.encode(frame)
      return Data(binaryEncoder.data)
    case NSPasteboardTypeMovie:
      unwrapLazyLocalPresentedObjectIfNeeded()
      guard let project: ProjectStructureNode = representedObject.project as? ProjectStructureNode,
            let movie: Movie = project.sceneList.scenes.first?.movies.first else { return nil }
      let binaryEncoder: BinaryEncoder = BinaryEncoder()
      binaryEncoder.encode(movie)
      return Data(binaryEncoder.data)
    case NSPasteboard.PasteboardType.fileURL:
      return PasteboardImportHelper.temporaryFilePasteboardPropertyList(for: self, encodeChildren: true, ofType: type)
    case NSPasteboard.PasteboardType(rawValue: kPasteboardTypeFilePromiseContent):
      return NSPasteboardTypeProjectTreeNode.rawValue
    case NSPasteboard.PasteboardType(rawValue: kPasteboardTypeFileURLPromise):
      return PasteboardImportHelper.promisedDragFileURLString(for: self, encodeChildren: true)
    default:
      return nil
    }
  }

  // MARK: - NSPasteboardReading Support

  public class func readingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.ReadingOptions
  {
    return [.asData]
  }

  public class func readableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType]
  {
    return [NSPasteboardTypeProjectTreeNode,
            NSPasteboardTypeMovie,
            NSPasteboardTypeFrame,
            NSPasteboard.PasteboardType.fileURL]
  }

  // MARK: - Copy Support

  public var shallowCopy: ProjectTreeNode?
  {
    return binaryCopy(includeChildren: false)
  }

  public var deepCopy: ProjectTreeNode?
  {
    return binaryCopy(includeChildren: true)
  }

  private func binaryCopy(includeChildren: Bool) -> ProjectTreeNode?
  {
    do
    {
      let binaryEncoder: BinaryEncoder = BinaryEncoder()
      binaryEncoder.encode(self, encodeRepresentedObject: true, encodeChildren: includeChildren)
      let copy: ProjectTreeNode = try BinaryDecoder(data: binaryEncoder.data).decode(
        ProjectTreeNode.self,
        decodeRepresentedObject: true,
        decodeChildren: includeChildren
      )
      copy.isEditable = self.isEditable
      copy.lockedChildren = self.lockedChildren
      return copy
    }
    catch
    {
      LogQueue.shared.warning(destination: nil, message: "ProjectTreeNode copy error: \(error.localizedDescription)")
      return nil
    }
  }

  // MARK: - Lazy Project Unwrapping

  private func decodeLazyLocalProject(from rawData: Data, forceFieldSets: SKForceFieldSets? = nil) throws -> iRASPAProject
  {
    let data: Data = rawData.decompressProjectArchiveData() ?? rawData
    let projectType: iRASPAProject.ProjectType = self.representedObject.projectType
    let fileNameUUID: String = self.representedObject.fileNameUUID
    let decodedProject: iRASPAProject

    switch projectType
    {
    case .material:
      let projectStructureNode: ProjectStructureNode = try BinaryDecoder(data: [UInt8](data)).decode(ProjectStructureNode.self)
      projectStructureNode.fileName = fileNameUUID
      decodedProject = iRASPAProject(structureProject: projectStructureNode)
      decodedProject.nodeType = .leaf
      decodedProject.lazyStatus = .loaded
      if let forceFieldSets = forceFieldSets
      {
        let structures: [Structure] = decodedProject.loadedProjectStructureNode?.allObjects.compactMap({ $0 as? Structure }) ?? []
        if structures.count >= 4
        {
          DispatchQueue.concurrentPerform(iterations: structures.count) { index in
            let structure: Structure = structures[index]
            structure.setRepresentationForceField(forceField: structure.atomForceFieldIdentifier, forceFieldSets: forceFieldSets)
          }
        }
        else
        {
          structures.forEach {
            $0.setRepresentationForceField(forceField: $0.atomForceFieldIdentifier, forceFieldSets: forceFieldSets)
          }
        }
      }
    case .group:
      let projectGroupNode: ProjectGroup = try BinaryDecoder(data: [UInt8](data)).decode(ProjectGroup.self)
      projectGroupNode.fileName = fileNameUUID
      decodedProject = iRASPAProject(group: projectGroupNode)
      decodedProject.nodeType = .group
      decodedProject.lazyStatus = .loaded
    case .none, .generic, .VASP, .RASPA, .GROMACS, .CP2K, .OPENMM:
      let projectNode: ProjectNode = try BinaryDecoder(data: [UInt8](data)).decode(ProjectNode.self)
      projectNode.fileName = fileNameUUID
      decodedProject = iRASPAProject(project: projectNode, projectType: projectType)
      decodedProject.nodeType = .leaf
      decodedProject.lazyStatus = .loaded
    }

    decodedProject.fileNameUUID = fileNameUUID
    decodedProject.data = rawData
    decodedProject.isEdited = false
    return decodedProject
  }

  public func unwrapProject(outlineView: NSOutlineView?, queue projectQueue: OperationQueue?, colorSets: SKColorSets, forceFieldSets: SKForceFieldSets, reloadCompletionBlock: @escaping () -> ()) throws
  {
    switch self.representedObject.lazyStatus
    {
    case .lazy:
      if self.representedObject.storageType == .local
      {
        guard let rawData = self.representedObject.data, !rawData.isEmpty else
        {
          throw ProjectTreeError.corruptedData
        }
        do
        {
          self.representedObject = try decodeLazyLocalProject(from: rawData, forceFieldSets: forceFieldSets)
        }
        catch let error
        {
          LogQueue.shared.error(destination: nil, message: error.localizedDescription)
          throw error
        }
      }
      else if self.representedObject.storageType == .publicCloud
      {
        guard let projectQueue: OperationQueue = projectQueue else { return }
        let loadingStatus: iRASPAProject = iRASPAProject(projectType: self.representedObject.projectType, fileName: self.representedObject.fileNameUUID, nodeType: self.representedObject.nodeType, storageType: self.representedObject.storageType, lazyStatus: .loading)
        loadingStatus.volumetricSurfaceArea = self.representedObject.volumetricSurfaceArea
        loadingStatus.gravimetricSurfaceArea = self.representedObject.gravimetricSurfaceArea
        loadingStatus.heliumVoidFraction = self.representedObject.heliumVoidFraction
        loadingStatus.largestOverallCavityDiameter = self.representedObject.largestOverallCavityDiameter
        loadingStatus.restrictingPoreDiameter = self.representedObject.restrictingPoreDiameter
        loadingStatus.largestDiameterAlongViablePath = self.representedObject.largestDiameterAlongViablePath
        loadingStatus.density = self.representedObject.density
        loadingStatus.mass = self.representedObject.mass
        loadingStatus.specificVolume = self.representedObject.specificVolume
        loadingStatus.accessiblePoreVolume = self.representedObject.accessiblePoreVolume
        loadingStatus.numberOfChannelSystems = self.representedObject.numberOfChannelSystems
        loadingStatus.numberOfInaccesiblePockets = self.representedObject.numberOfInaccesiblePockets
        loadingStatus.dimensionalityPoreSystem = self.representedObject.dimensionalityPoreSystem
        loadingStatus.materialType = self.representedObject.materialType

        self.representedObject = loadingStatus
        let operation: ImportProjectFromCloudOperation = ImportProjectFromCloudOperation(projectTreeNode: self, outlineView: outlineView, forceFieldSets: forceFieldSets, reloadCompletionBlock: reloadCompletionBlock)
        self.importOperation = operation
        projectQueue.addOperation(operation)
      }
    default:
      break
    }

    self.representedObject.loadedProjectStructureNode?.allObjects.compactMap({ $0 as? Structure }).forEach {
      $0.setRepresentationForceField(forceField: $0.atomForceFieldIdentifier, forceFieldSets: forceFieldSets)
    }
  }

  /// Unwraps a lazily-stored local project synchronously (used e.g. for undo/pasteboard export).
  public func unwrapLazyLocalPresentedObjectIfNeeded()
  {
    guard self.representedObject.storageType == .local,
          self.representedObject.lazyStatus == .lazy,
          let rawData = self.representedObject.data,
          !rawData.isEmpty else
    {
      return
    }
    do
    {
      self.representedObject = try decodeLazyLocalProject(from: rawData)
    }
    catch
    {
      LogQueue.shared.error(destination: nil, message: "Unable to unwrap \(self.representedObject.project.displayName)")
    }
  }
}
