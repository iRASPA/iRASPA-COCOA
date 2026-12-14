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

import Cocoa
import RenderKit
import LogViewKit
import SymmetryKit
import SimulationKit
import iRASPAKit
import simd
import OperationKit
import Compression
import BinaryCodable
import ZIPFoundation
import Compression
import UniformTypeIdentifiers


extension NSDocument
{
  /// Synchronizes `NSDocument`'s change count with a per-project `UndoManager`.
  ///
  /// Because `NSDocument` only tracks `self.undoManager` automatically, edits registered on
  /// a project's private `UndoManager` should call this helper so Save prompts and undo-to-clean
  /// state remain accurate.
  func recordProjectChange(undoManager: UndoManager?)
  {
    guard let undoManager = undoManager else
    {
      self.updateChangeCount(.changeDone)
      return
    }
    if undoManager.isUndoing
    {
      self.updateChangeCount(.changeUndone)
    }
    else if undoManager.isRedoing
    {
      self.updateChangeCount(.changeRedone)
    }
    else
    {
      self.updateChangeCount(.changeDone)
    }
  }
}

class iRASPADocument: NSDocument, ForceFieldViewer, NSSharingServicePickerDelegate
{
  var documentData: DocumentData = DocumentData()
  var colorSets: SKColorSets = SKColorSets()
  var forceFieldSets: SKForceFieldSets = SKForceFieldSets()

  /// Periodic background autosaves are skipped when dirty projects exceed this atom count
  /// so large multi-frame trajectories do not stall the UI; explicit Save / Close / Quit still save normally.
  private static let periodicAutosaveMaxDirtyAtoms: Int = 50_000
  private var lastDeferredAutosaveSignature: UInt64? = nil
  private var useLZMAForNextExplicitSave: Bool = false

  private struct PendingSaveMode
  {
    let id: UInt64
    let useLZMA: Bool
  }

  private struct PendingCacheCommit
  {
    let project: iRASPAProject
    let revision: UInt64
    let data: Data
  }

  private let saveStateLock: NSLock = NSLock()
  private var nextSaveTokenID: UInt64 = 0
  private var pendingSaveModes: [PendingSaveMode] = []
  private var pendingCacheCommits: [PendingCacheCommit] = []

  private func enqueueSaveMode(useLZMA: Bool) -> UInt64
  {
    saveStateLock.lock()
    defer { saveStateLock.unlock() }
    nextSaveTokenID &+= 1
    let id: UInt64 = nextSaveTokenID
    pendingSaveModes.append(PendingSaveMode(id: id, useLZMA: useLZMA))
    return id
  }

  private func dequeueSaveMode() -> Bool
  {
    saveStateLock.lock()
    defer { saveStateLock.unlock() }
    guard !pendingSaveModes.isEmpty else { return false }
    return pendingSaveModes.removeFirst().useLZMA
  }

  private func removePendingSaveMode(id: UInt64)
  {
    saveStateLock.lock()
    defer { saveStateLock.unlock() }
    pendingSaveModes.removeAll(where: { $0.id == id })
  }

  private func enqueueCacheCommits(_ commits: [PendingCacheCommit])
  {
    guard !commits.isEmpty else { return }
    saveStateLock.lock()
    pendingCacheCommits.append(contentsOf: commits)
    saveStateLock.unlock()
  }

  private func flushPendingCacheCommits(discard: Bool = false)
  {
    saveStateLock.lock()
    let commits: [PendingCacheCommit] = pendingCacheCommits
    pendingCacheCommits.removeAll(keepingCapacity: false)
    if !discard
    {
      for commit in commits
      {
        commit.project.cacheSavedData(commit.data, forRevision: commit.revision)
      }
    }
    saveStateLock.unlock()
  }

  override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool
  {
    if item.action == #selector(saveDocumentCompact(_:)) ||
       item.action == #selector(saveDocumentAsCompact(_:))
    {
      return true
    }
    return super.validateUserInterfaceItem(item)
  }

  override func save(_ sender: Any?)
  {
    self.useLZMAForNextExplicitSave = false
    super.save(sender)
  }

  override func saveAs(_ sender: Any?)
  {
    self.useLZMAForNextExplicitSave = false
    super.saveAs(sender)
  }

  @IBAction func saveDocumentCompact(_ sender: Any?)
  {
    self.useLZMAForNextExplicitSave = true
    super.save(sender)
  }

  @IBAction func saveDocumentAsCompact(_ sender: Any?)
  {
    self.useLZMAForNextExplicitSave = true
    super.saveAs(sender)
  }

  override func save(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType, completionHandler: @escaping (Error?) -> Void)
  {
    let isExplicitSave: Bool = (saveOperation == .saveOperation || saveOperation == .saveAsOperation || saveOperation == .saveToOperation)
    let useLZMA: Bool = isExplicitSave && (self.useLZMAForNextExplicitSave || NSEvent.modifierFlags.contains(.option))
    self.useLZMAForNextExplicitSave = false
    let tokenID: UInt64 = self.enqueueSaveMode(useLZMA: useLZMA)

    super.save(to: url, ofType: typeName, for: saveOperation) { [weak self] error in
      if let self = self
      {
        self.removePendingSaveMode(id: tokenID)
        self.flushPendingCacheCommits(discard: error != nil)
        if error == nil
        {
          self.lastDeferredAutosaveSignature = nil
        }
      }
      completionHandler(error)
    }
  }
  
  override class var autosavesInPlace: Bool
  {
    return Preferences.shared.autosaving
  }
  
  override func canAsynchronouslyWrite(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType) -> Bool
  {
    // Snapshot dirty project bytes while user interaction is blocked, then call `unblockUserInteraction()`
    // and perform LZFSE compression + ZIP writing on the background thread.
    return true
  }
  
  override class func canConcurrentlyReadDocuments(ofType typeName: String) -> Bool
  {
    return true
  }
  
  override func makeWindowControllers()
  {
    let storyboard = NSStoryboard(name: "Main", bundle: nil)
    if let windowController: iRASPAWindowController = storyboard.instantiateController(withIdentifier: "Document Window Controller") as? iRASPAWindowController
    {
      windowController.currentDocument = self
      DocumentContext.forceFieldViewer = self
      self.addWindowController(windowController)
    
      windowController.masterTabViewController?.initializeData()
    }
  }
  
  
  // MARK: Saving data
  // =====================================================================
  
  
  // var cancelAutosave: Bool = false
  // avoid periodic autosaving when there is work on the 'Window-controller-queue' (e.g. importing projects)
  override func autosave(withImplicitCancellability autosavingIsImplicitlyCancellable: Bool, completionHandler: @escaping (Error?) -> Void)
  {
    // check if autosaving is in progress but nothing bad would happen if it were cancelled
    if (autosavingIsImplicitlyCancellable)
    {
      if let projectSerialQueue: FKOperationQueue = (self.windowControllers.first as? iRASPAWindowController)?.projectSerialQueue,
         let projectConcurrentQueue: FKOperationQueue = (self.windowControllers.first as? iRASPAWindowController)?.projectConcurrentQueue,
        (projectSerialQueue.operations.count > 0 || projectConcurrentQueue.operations.count > 0)
          {
            LogQueue.shared.info(destination: self.windowControllers.first, message: "Postponing autosave due to pending importing/exporting operations")
            completionHandler(NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError, userInfo: nil))
            return
        }
      
      if iRASPAWindowController.dragAndDropConcurrentQueue.operations.count > 0 ||
         iRASPAWindowController.copyAndPasteConcurrentQueue.operations.count > 0
      {
        LogQueue.shared.info(destination: self.windowControllers.first, message: "Postponing autosave due to pending drag-and-drop or copy-and-paste operations")
        completionHandler(NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError, userInfo: nil))
        return
      }

      if self.windowControllers.contains(where: { ($0 as? iRASPAWindowController)?.isPlayingMovie == true })
      {
        completionHandler(NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError, userInfo: nil))
        return
      }

      self.flushPendingCacheCommits()

      var dirtyAtomCount: Int = 0
      var dirtySignature: UInt64 = 0
      let limit: Int = Self.periodicAutosaveMaxDirtyAtoms
      for node in self.documentData.projectLocalRootNode.descendantNodes()
      {
        let project: iRASPAProject = node.representedObject
        guard project.needsReserialization else { continue }
        dirtySignature = dirtySignature &* 1099511628211 ^ (project.editRevision &+ 1)
        dirtyAtomCount += project.atomCount(upTo: limit - dirtyAtomCount)
        if dirtyAtomCount > limit
        {
          if self.lastDeferredAutosaveSignature != dirtySignature
          {
            self.lastDeferredAutosaveSignature = dirtySignature
            LogQueue.shared.info(destination: self.windowControllers.first, message: "Postponing periodic autosave for large edited trajectory (use File ▸ Save to save manually)")
          }
          completionHandler(NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError, userInfo: nil))
          return
        }
      }
    }
    
    // autosaving is being done because the document is being closed (not cancelable)
    LogQueue.shared.info(destination: self.windowControllers.first, message: NSLocalizedString("Autosaving....", bundle: Bundle(for: iRASPADocument.self),  comment: ""))
    super.autosave(withImplicitCancellability: autosavingIsImplicitlyCancellable, completionHandler: completionHandler)
  }

  private enum ProjectWritePayload
  {
    case cachedCompressed(Data)
    case rawToCompress(Data)
    case recompressToLZMA(Data)
  }

  private struct ProjectWriteSnapshot
  {
    let project: iRASPAProject
    let fileNameUUID: String
    let snapshotRevision: UInt64
    let payload: ProjectWritePayload
  }
  
  override func write(to url: URL, ofType typeName: String) throws
  {
    var info: mach_timebase_info_data_t = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    let startTime: UInt64 = mach_absolute_time()

    // Phase 1: Snapshot live model graphs while NSDocument holds user-interaction block.
    // Flush any cache commits from a prior completed background write before inspecting `project.data`/`isEdited`.
    self.flushPendingCacheCommits()
    let useLZMA: Bool = self.dequeueSaveMode()

    let binaryEncoder: BinaryEncoder = BinaryEncoder()
    binaryEncoder.encode(documentData)
    let mainData: Data = Data(binaryEncoder.data)

    let colorBinaryEncoder: BinaryEncoder = BinaryEncoder()
    colorBinaryEncoder.encode(colorSets)
    let colorData: Data = Data(colorBinaryEncoder.data)

    let forceFieldBinaryEncoder: BinaryEncoder = BinaryEncoder()
    forceFieldBinaryEncoder.encode(forceFieldSets)
    let forceFieldData: Data = Data(forceFieldBinaryEncoder.data)

    let projectTreeNodeNodes: [ProjectTreeNode] = self.documentData.projectLocalRootNode.descendantNodes()
    var projectSnapshots: [ProjectWriteSnapshot] = []
    projectSnapshots.reserveCapacity(projectTreeNodeNodes.count)

    for projectTreeNode in projectTreeNodeNodes
    {
      let project: iRASPAProject = projectTreeNode.representedObject
      let revision: UInt64 = project.editRevision
      if project.lazyStatus != .loaded
      {
        let cached: Data = project.data ?? Data()
        if useLZMA && !cached.isEmpty && !cached.isLZMACompressed
        {
          projectSnapshots.append(ProjectWriteSnapshot(project: project, fileNameUUID: project.fileNameUUID, snapshotRevision: revision, payload: .recompressToLZMA(cached)))
        }
        else
        {
          projectSnapshots.append(ProjectWriteSnapshot(project: project, fileNameUUID: project.fileNameUUID, snapshotRevision: revision, payload: .cachedCompressed(cached)))
        }
      }
      else if !project.needsReserialization, let cachedData: Data = project.data
      {
        if useLZMA && !cachedData.isEmpty && !cachedData.isLZMACompressed
        {
          projectSnapshots.append(ProjectWriteSnapshot(project: project, fileNameUUID: project.fileNameUUID, snapshotRevision: revision, payload: .recompressToLZMA(cachedData)))
        }
        else
        {
          projectSnapshots.append(ProjectWriteSnapshot(project: project, fileNameUUID: project.fileNameUUID, snapshotRevision: revision, payload: .cachedCompressed(cachedData)))
        }
      }
      else
      {
        let rawPayload: Data = project.encodedProjectPayload()
        projectSnapshots.append(ProjectWriteSnapshot(project: project, fileNameUUID: project.fileNameUUID, snapshotRevision: revision, payload: .rawToCompress(rawPayload)))
      }
    }

    // Release UI interaction before slow compression and disk I/O.
    self.unblockUserInteraction()

    // Phase 2: Compress dirty payloads (LZFSE by default, or LZMA on Option+Save) and write the ZIP archive off the main thread.
    guard let archive: Archive = Archive(url: url, accessMode: Archive.AccessMode.create) else
    {
      DispatchQueue.main.async { [weak self] in
        LogQueue.shared.error(destination: self?.windowControllers.first, message: "Failed to create archive \(url.absoluteString) of type \(typeName)")
      }
      throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError, userInfo: [
        NSLocalizedDescriptionKey: NSLocalizedString("Failed to Create Document Archive", comment: ""),
        NSLocalizedFailureReasonErrorKey: url.lastPathComponent
      ])
    }

    // add the main-entry "nl.darkwing.iRASPA_projectData"
    try archive.addEntry(with: "nl.darkwing.iRASPA_projectData", type: Entry.EntryType.file, uncompressedSize: UInt32(mainData.count), compressionMethod: .none, provider: { (position, size) -> Data in
      return mainData.subdata(in: position ..< position+size)
    })

    // add the colorData-entry "nl.darkwing.iRASPA_colorData"
    try archive.addEntry(with: "nl.darkwing.iRASPA_colorData", type: Entry.EntryType.file, uncompressedSize: UInt32(colorData.count), compressionMethod: .none, provider: { (position, size) -> Data in
      return colorData.subdata(in: position ..< position+size)
    })

    // add the forceField-entry "nl.darkwing.iRASPA_forceFieldData"
    try archive.addEntry(with: "nl.darkwing.iRASPA_forceFieldData", type: Entry.EntryType.file, uncompressedSize: UInt32(forceFieldData.count), compressionMethod: .none, provider: { (position, size) -> Data in
      return forceFieldData.subdata(in: position ..< position+size)
    })

    var newlyCompressed: [PendingCacheCommit] = []
    for snapshot in projectSnapshots
    {
      let compressedData: Data
      switch snapshot.payload
      {
      case .cachedCompressed(let cached):
        compressedData = cached
      case .rawToCompress(let raw):
        let compressed: Data
        if useLZMA
        {
          compressed = raw.compress(withAlgorithm: .lzma) ?? raw
        }
        else
        {
          compressed = raw.compressProjectArchiveData() ?? raw
        }
        newlyCompressed.append(PendingCacheCommit(project: snapshot.project, revision: snapshot.snapshotRevision, data: compressed))
        compressedData = compressed
      case .recompressToLZMA(let existing):
        let raw: Data = existing.decompressProjectArchiveData() ?? existing
        let compressed: Data = raw.compress(withAlgorithm: .lzma) ?? existing
        newlyCompressed.append(PendingCacheCommit(project: snapshot.project, revision: snapshot.snapshotRevision, data: compressed))
        compressedData = compressed
      }

      try archive.addEntry(with: "nl.darkwing.iRASPA_Project_" + snapshot.fileNameUUID, type: Entry.EntryType.file, uncompressedSize: UInt32(compressedData.count), compressionMethod: .none, provider: { (position, size) -> Data in
        return compressedData.subdata(in: position ..< position+size)
      })
    }

    let endTime: UInt64 = mach_absolute_time()
    let time: Double = Double((endTime - startTime) * UInt64(info.numer)) / Double(info.denom) * 0.000000001
    let formatter = MeasurementFormatter()
    formatter.unitStyle = .short
    formatter.unitOptions = .providedUnit
    let string = formatter.string(from: Measurement(value: time, unit: UnitDuration.seconds))
    let formatLabel: String = useLZMA ? "LZMA, \(string)" : "LZFSE, \(string)"
    let message: String = String.localizedStringWithFormat(NSLocalizedString("Saving to Archive (%@)", comment: ""), formatLabel)

    // Phase 3: Stage compressed cache commits under lock; flushed either by `save(to:)` completionHandler
    // on the main thread or immediately at Phase 1 of a back-to-back queued write.
    self.enqueueCacheCommits(newlyCompressed)
    if Thread.isMainThread
    {
      self.flushPendingCacheCommits()
      self.lastDeferredAutosaveSignature = nil
      LogQueue.shared.verbose(destination: self.windowControllers.first, message: message)
    }
    else
    {
      DispatchQueue.main.async { [weak self] in
        LogQueue.shared.verbose(destination: self?.windowControllers.first, message: message)
      }
    }
  }
  
  
  // MARK: Reading data
  // =====================================================================
  
  func readDocumentFileFormat(url: URL) throws
  {
    var info: mach_timebase_info_data_t = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    
    let startTime: UInt64  = mach_absolute_time()
    
    let data = try Data(contentsOf: url)
    guard let archive = Archive(data: data, accessMode: .read, preferredEncoding: .utf8) else {
      LogQueue.shared.error(destination: self.windowControllers.first, message: "Unable to open archive, " + url.absoluteString)
      throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError, userInfo: [
        NSLocalizedDescriptionKey: NSLocalizedString("Unable to Open Document Archive", comment: ""),
        NSLocalizedFailureReasonErrorKey: url.lastPathComponent
      ])
    }
    
    // create dictionary to create an order of magntitude speed up in reading the entries.
    let dictionary = Dictionary(grouping: archive, by: { $0.path})
   
    if let forceFieldData = dictionary["nl.darkwing.iRASPA_forceFieldData"]
    {
      if forceFieldData.count > 1
      {
        LogQueue.shared.warning(destination: self.windowControllers.first, message: "Multiple Force field-sets found in archive, only reading the first")
      }
      if let entry = forceFieldData.first
      {
        do
        {
          var readData: Data = Data(capacity: entry.uncompressedSize)
          let _ = try archive.extract(entry, consumer: { (data: Data) in
            readData.append(data)
          })
          self.forceFieldSets = try BinaryDecoder(data: [UInt8](readData)).decode(SKForceFieldSets.self)
        }
        catch
        {
          LogQueue.shared.warning(destination: self.windowControllers.first, message: "Force field-set loading error, " + error.localizedDescription)
        }
      }
    }
    else
    {
      LogQueue.shared.warning(destination: self.windowControllers.first, message: "Force field-sets not found in archive")
    }
    
    if let colorData = dictionary["nl.darkwing.iRASPA_colorData"]
    {
      if colorData.count > 1
      {
        LogQueue.shared.warning(destination: self.windowControllers.first, message: "Multiple Color-sets found in archive, only reading the first")
      }
      if let entry = colorData.first
      {
        do
        {
          var readData: Data = Data(capacity: entry.uncompressedSize)
          let _ = try archive.extract(entry, consumer: { (data: Data) in
            readData.append(data)
          })
          self.colorSets = try BinaryDecoder(data: [UInt8](readData)).decode(SKColorSets.self)
        }
        catch
        {
          LogQueue.shared.warning(destination: self.windowControllers.first, message: "Color-set loading error, " + error.localizedDescription)
        }
      }
    }
    
    guard let projectEntry = dictionary["nl.darkwing.iRASPA_projectData"]?.first else {
      LogQueue.shared.error(destination: self.windowControllers.first, message: "Project data missing")
      throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError, userInfo: [
        NSLocalizedDescriptionKey: NSLocalizedString("Project Data Missing From Archive", comment: ""),
        NSLocalizedFailureReasonErrorKey: url.lastPathComponent
      ])
    }
    
    do
    {
      var readData: Data = Data(capacity: projectEntry.uncompressedSize)
      let _ = try archive.extract(projectEntry, consumer: { (data: Data) in
        readData.append(data)
      })
      self.documentData = try BinaryDecoder(data: [UInt8](readData)).decode(DocumentData.self)
    }
    catch let error
    {
      LogQueue.shared.error(destination: self.windowControllers.first, message: "Accessing entry \(projectEntry.path) from ZIP archive failed with error, " + error.localizedDescription)
      throw error
    }
    
    let projectTreeNodes: [ProjectTreeNode] = self.documentData.projectLocalRootNode.flattenedNodes()
    for projectTreeNode: ProjectTreeNode in projectTreeNodes
    {
      if let projectData = dictionary["nl.darkwing.iRASPA_Project_" + projectTreeNode.representedObject.fileNameUUID]
      {
        if projectData.count > 1
        {
          LogQueue.shared.warning(destination: self.windowControllers.first, message: "Multiple projects with the same id-found in archive, only reading the first")
        }
        if let entry = projectData.first
        {
          do
          {
            var readData: Data = Data(capacity: entry.uncompressedSize)
            let _ = try archive.extract(entry, consumer: { (data: Data) in
              readData.append(data)
            })
            // store the untouched/unwrapped data in the project
            projectTreeNode.representedObject.data = readData
          }
          catch let error
          {
            LogQueue.shared.error(destination: self.windowControllers.first, message: "Accesing entry \(entry.path) from ZIP archive failed with error, " + error.localizedDescription)
          }
        }
      }
    }
    let endTime: UInt64  = mach_absolute_time()
    let time: Double = Double((endTime - startTime) * UInt64(info.numer)) / Double(info.denom) * 0.000000001
    
    let formatter = MeasurementFormatter()
    formatter.unitStyle = .short
    formatter.unitOptions = .providedUnit
    let string = formatter.string(from: Measurement(value: time, unit: UnitDuration.seconds))
    let message: String = String.localizedStringWithFormat(NSLocalizedString("Document Read (%@)", comment: ""), string)
    
    // make sure to run this on the main thread
    DispatchQueue.main.async(execute: {
      self.windowControllers.forEach{($0 as? iRASPAWindowController)?.masterTabViewController?.reloadData()}
      
      LogQueue.shared.verbose(destination: self.windowControllers.first, message: message)
    })
  }
  
  private func finalizeImportedSingleProject(_ proxyProject: ProjectTreeNode, displayName: String)
  {
    self.documentData.projectData.insertNode(proxyProject, inItem: self.documentData.projectLocalRootNode, atIndex: 0)
    DispatchQueue.main.async {
      if #available(OSX 11.0, *)
      {
        self.fileType = UTType.irspdoc.identifier
      }
      else
      {
        self.fileType = typeirspdoc as String
      }
      self.fileURL = nil // disassociate document from file; makes document "untitled"
      self.displayName = displayName
      self.windowControllers.forEach { ($0 as? iRASPAWindowController)?.masterTabViewController?.reloadData() }
    }
  }

  private func readSingleStructureFileFormat(url: URL, formatName: String, makeParser: (String, Data) throws -> SKParser) throws
  {
    let data: Data = try Data(contentsOf: url)
    let displayName: String = url.deletingPathExtension().lastPathComponent
    do
    {
      let parser: SKParser = try makeParser(displayName, data)
      try parser.startParsing()
      let scene: Scene = Scene(parser: parser.scene)
      let sceneList: SceneList = SceneList(name: displayName, scenes: [scene])
      let project: ProjectStructureNode = ProjectStructureNode(name: displayName, sceneList: sceneList)
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      let proxyProject: ProjectTreeNode = ProjectTreeNode(displayName: displayName, representedObject: iRASPAProject(structureProject: project))
      self.finalizeImportedSingleProject(proxyProject, displayName: displayName)
    }
    catch
    {
      LogQueue.shared.error(destination: self.windowControllers.first, message: "Accessing \(formatName)-file failed with error, " + error.localizedDescription)
      throw error
    }
  }

  func readProjectFileFormat(url: URL) throws
  {
    // read single-project ".iraspa" format
    let data: Data = try Data(contentsOf: url)
    guard let compressedData: Data = data.decompressProjectArchiveData() else
    {
      throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError, userInfo: [
        NSLocalizedDescriptionKey: NSLocalizedString("Could Not Read Main Database File", comment: ""),
        NSLocalizedFailureReasonErrorKey: NSLocalizedString("Invalid File Format", comment: "")
      ])
    }
    let binaryDecoder: BinaryDecoder = BinaryDecoder(data: [UInt8](compressedData))
    do
    {
      let projectTreeNode: ProjectTreeNode = try binaryDecoder.decode(ProjectTreeNode.self, decodeRepresentedObject: true, decodeChildren: false)
      self.finalizeImportedSingleProject(projectTreeNode, displayName: projectTreeNode.displayName)
    }
    catch let error
    {
      LogQueue.shared.error(destination: self.windowControllers.first, message: "Accessing main entry from ZIP archive failed with error, " + error.localizedDescription)
      throw error
    }
  }
  
  func readCIFFileFormat(url: URL) throws
  {
    try readSingleStructureFileFormat(url: url, formatName: "CIF") { displayName, data in
      // Match PDB import defaults: asymmetric unit + protein classification when applicable.
      try SKCIFParser(displayName: displayName, data: data, onlyAsymmetricUnit: true, asMolecule: false, asProtein: true)
    }
  }
  
  func readPDBFileFormat(url: URL) throws
  {
    try readSingleStructureFileFormat(url: url, formatName: "PDB") { displayName, data in
      try SKPDBParser(displayName: displayName, data: data, onlyAsymmetricUnitMolecule: true, asMolecule: false, asProtein: true)
    }
  }
  
  func readXYZFileFormat(url: URL) throws
  {
    try readSingleStructureFileFormat(url: url, formatName: "XYZ") { displayName, data in
      try SKXYZParser(displayName: displayName, data: data)
    }
  }
  
  func readPOSCARFileFormat(url: URL) throws
  {
    try readSingleStructureFileFormat(url: url, formatName: "POSCAR") { displayName, data in
      try SKVASPPOSCARParser(displayName: displayName, data: data)
    }
  }
  
  func readCHGCARFileFormat(url: URL) throws
  {
    try readSingleStructureFileFormat(url: url, formatName: "CHGCAR") { displayName, data in
      try SKVASPCHGCARParser(displayName: displayName, data: data)
    }
  }
  
  func readLOCPOTFileFormat(url: URL) throws
  {
    try readSingleStructureFileFormat(url: url, formatName: "LOCPOT") { displayName, data in
      try SKVASPLOCPOTParser(displayName: displayName, data: data)
    }
  }
  
  func readELFCARFileFormat(url: URL) throws
  {
    try readSingleStructureFileFormat(url: url, formatName: "ELFCAR") { displayName, data in
      try SKVASPELFCARParser(displayName: displayName, data: data)
    }
  }
  
  func readXDATCARFileFormat(url: URL) throws
  {
    try readSingleStructureFileFormat(url: url, formatName: "XDATCAR") { displayName, data in
      try SKVASPXDATCARParser(displayName: displayName, data: data)
    }
  }
  
  func readCubeFileFormat(url: URL) throws
  {
    try readSingleStructureFileFormat(url: url, formatName: "Cube") { displayName, data in
      try SKGaussianCubeParser(displayName: displayName, data: data)
    }
  }
  
  override func read(from url: URL, ofType typeName: String) throws
  {
    if #available(OSX 11.0, *)
    {
      switch(typeName)
      {
      case UTType.irspdoc.identifier:
        try readDocumentFileFormat(url: url)
      case UTType.iraspa.identifier:
        try readProjectFileFormat(url: url)
      case UTType.cif.identifier:
        try readCIFFileFormat(url: url)
      case UTType.pdb.identifier:
        try readPDBFileFormat(url: url)
      case UTType.xyz.identifier:
        try readXYZFileFormat(url: url)
      case UTType.cube.identifier:
        try readCubeFileFormat(url: url)
      default:
        if (url.pathExtension.isEmpty)
        {
          if (url.lastPathComponent.uppercased() == "POSCAR" ||
              url.lastPathComponent.uppercased() == "CONTCAR")
          {
            try readPOSCARFileFormat(url: url)
          }
          else if (url.lastPathComponent.uppercased() == "CHGCAR")
          {
            try readCHGCARFileFormat(url: url)
          }
          else if (url.lastPathComponent.uppercased() == "LOCPOT")
          {
            try readLOCPOTFileFormat(url: url)
          }
          else if (url.lastPathComponent.uppercased() == "ELFCAR")
          {
            try readELFCARFileFormat(url: url)
          }
          else if (url.lastPathComponent.uppercased() == "XDATCAR")
          {
            try readXDATCARFileFormat(url: url)
          }
        }
      }
    }
    else
    {
      switch(typeName as CFString)
      {
      case typeirspdoc:
        try readDocumentFileFormat(url: url)
      case typeProject:
        try readProjectFileFormat(url: url)
      case typeCIF:
        try readCIFFileFormat(url: url)
      case typePDB:
        try readPDBFileFormat(url: url)
      case typeXYZ:
        try readXYZFileFormat(url: url)
      case typeGAUSSIANCUBE:
        try readCubeFileFormat(url: url)
      default:
        if (url.pathExtension.isEmpty)
        {
          if (url.lastPathComponent.uppercased() == "POSCAR" ||
              url.lastPathComponent.uppercased() == "CONTCAR")
          {
            try readPOSCARFileFormat(url: url)
          }
          else if (url.lastPathComponent.uppercased() == "CHGCAR")
          {
            try readCHGCARFileFormat(url: url)
          }
          else if (url.lastPathComponent.uppercased() == "LOCPOT")
          {
            try readLOCPOTFileFormat(url: url)
          }
          else if (url.lastPathComponent.uppercased() == "ELFCAR")
          {
            try readELFCARFileFormat(url: url)
          }
          else if (url.lastPathComponent.uppercased() == "XDATCAR")
          {
            try readXDATCARFileFormat(url: url)
          }
        }
      }
    }
  }
  
  override func read(from fileWrapper: FileWrapper, ofType typeName: String) throws
  {
  }
  
  // MARK: Printing data
  // =====================================================================
  
  
  override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey : Any]) throws -> NSPrintOperation
  {
    let renderViewController: RenderTabViewController? = (self.windowControllers.first as? iRASPAWindowController)?.detailTabViewController?.renderViewController
    
    let printInfo: NSPrintInfo = self.printInfo
    printInfo.horizontalPagination = .fit
    printInfo.verticalPagination = .fit
    printInfo.isHorizontallyCentered = true
    printInfo.isVerticallyCentered = true
    printInfo.topMargin = 0
    printInfo.bottomMargin = 0
    printInfo.leftMargin = 0
    printInfo.rightMargin = 0
    
    let printableView: NSView = PrintingView(renderViewController)
    
    let printerOperation: NSPrintOperation = NSPrintOperation(view: printableView, printInfo: printInfo)
    printerOperation.printPanel.options = [.showsOrientation, .showsPreview, .showsPaperSize]
    return printerOperation
  }
  
  override func prepare(_ sharingServicePicker: NSSharingServicePicker)
  {
    sharingServicePicker.delegate = self
  }
  
  func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, sharingServicesForItems items: [Any], proposedSharingServices proposedServices: [NSSharingService]) -> [NSSharingService]
  {
    let emailService: NSSharingService? = NSSharingService(named: NSSharingService.Name.composeEmail)
    let airDropService: NSSharingService? = NSSharingService(named: NSSharingService.Name.sendViaAirDrop)
    let messageService: NSSharingService? = NSSharingService(named: NSSharingService.Name.composeMessage)
    var cloudSharingService: NSSharingService? = nil
    
    cloudSharingService = NSSharingService(named: NSSharingService.Name.cloudSharing)
    
    // only selected the ones that are available (airdrop is only available when wifi is supported,
    // email when an email-client is installed)
    return [emailService, messageService, airDropService, cloudSharingService].compactMap{$0}
  }
  
}

