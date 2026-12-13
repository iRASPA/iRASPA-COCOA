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
import CloudKit
import LogViewKit
import OperationKit
import SimulationKit
import SymmetryKit
import BinaryCodable
import MathKit

extension NSOutlineView
{
  public func makeItemVisible(item: ProjectTreeNode)
  {
    if let parent = item.parentNode
    {
      makeItemVisible(item: parent)
    }
    self.expandItem(item)
  }
}

// ImportProjectFromCloud
public class ImportProjectFromCloudOperation: CloudKitGroupOperation, @unchecked Sendable
{
  private var progressViewKVOContext = 0

  weak var projectTreeNode: ProjectTreeNode?
  var recordIDs: [CKRecord.ID] = []
  weak var outlineView: NSOutlineView?
  var representedObject: iRASPAProject?

  public init(projectTreeNode: ProjectTreeNode, outlineView: NSOutlineView?, forceFieldSets: SKForceFieldSets, reloadCompletionBlock: @escaping () -> ())
  {
    self.recordIDs = [CKRecord.ID(recordName: projectTreeNode.representedObject.fileNameUUID)]
    self.projectTreeNode = projectTreeNode
    self.outlineView = outlineView

    super.init(operations: [])

    // Create a new Progress-object (Progress-objects cannot be reused)
    progress = Progress.discreteProgress(totalUnitCount: 10)
    progress.completedUnitCount = 0

    self.addOperation(fetchOperation(recordIDs: recordIDs))

    assert(Thread.isMainThread)
    if let row = outlineView?.row(forItem: self.projectTreeNode), row >= 0
    {
      outlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
    }

    progress.addObserver(self, forKeyPath: #keyPath(Progress.fractionCompleted), options: [.new], context: &progressViewKVOContext)

    self.completionBlock = {
      DispatchQueue.main.async {
        self.progress.completedUnitCount = 10
        self.progress.removeObserver(self, forKeyPath: #keyPath(Progress.fractionCompleted))

        self.projectTreeNode?.recordID = nil

        if let representedObject = self.representedObject
        {
          let fileName = projectTreeNode.representedObject.fileNameUUID
          projectTreeNode.representedObject = representedObject
          projectTreeNode.representedObject.fileNameUUID = fileName

          representedObject.loadedProjectStructureNode?.allObjects.compactMap({ $0 as? Structure }).forEach { $0.setRepresentationForceField(forceField: $0.atomForceFieldIdentifier, forceFieldSets: forceFieldSets) }
          representedObject.loadedProjectStructureNode?.allObjects.compactMap({ $0 as? Structure }).forEach { $0.reComputeBoundingBox() }
        }

        self.outlineView?.makeItemVisible(item: projectTreeNode)
        self.outlineView?.reloadItem(self.projectTreeNode)
        self.projectTreeNode?.finishImportProgressUI(in: self.outlineView)

        reloadCompletionBlock()
      }
    }
  }

  func fetchOperation(recordIDs: [CKRecord.ID]) -> Operation
  {
    let operation = CKFetchRecordsOperation(recordIDs: recordIDs)
    operation.database = Cloud.shared.cloudKitContainer.publicCloudDatabase

    var fetchedRecords: [CKRecord.ID: CKRecord] = [:]

    operation.perRecordProgressBlock = { [weak self] (_: CKRecord.ID, progress: Double) -> Void in
      self?.progress.completedUnitCount = Int64(10 * progress)
    }

    operation.perRecordResultBlock = { (recordID: CKRecord.ID, result: Result<CKRecord, Error>) in
      if case .success(let record) = result
      {
        fetchedRecords[recordID] = record
      }
    }

    operation.fetchRecordsResultBlock = { [weak self] result in
      guard let self = self else { return }
      switch result
      {
      case .failure(let error):
        if let ckError = error as? CKError
        {
          let displayName: String = self.projectTreeNode?.displayName ?? "(Unknown)"
          self.handleCloudKitError(
            ckError,
            context: displayName,
            defaultRetryDelay: 5.0,
            finishPolicy: .never,
            partialRecordIDs: self.recordIDs
          ) { self.fetchOperation(recordIDs: self.recordIDs) }
        }
      case .success:
        if let projectTreeNode = self.projectTreeNode,
           let record: CKRecord = fetchedRecords[CKRecord.ID(recordName: projectTreeNode.representedObject.fileNameUUID)],
           let asset: CKAsset = record["representedObject"] as? CKAsset,
           let fileURL: URL = asset.fileURL
        {
          do
          {
            guard let data: Data = try Data(contentsOf: fileURL).decompress(withAlgorithm: .lzma) else { throw BinaryCodableError.invalidArchiveData }
            let decoder: BinaryDecoder = BinaryDecoder(data: [UInt8](data))
            let project: iRASPAProject = try decoder.decode(iRASPAProject.self, decodeRepresentedObject: true)
            project.volumetricSurfaceArea = projectTreeNode.representedObject.volumetricSurfaceArea
            project.gravimetricSurfaceArea = projectTreeNode.representedObject.gravimetricSurfaceArea
            project.heliumVoidFraction = projectTreeNode.representedObject.heliumVoidFraction
            project.largestOverallCavityDiameter = projectTreeNode.representedObject.largestOverallCavityDiameter
            project.restrictingPoreDiameter = projectTreeNode.representedObject.restrictingPoreDiameter
            project.largestDiameterAlongViablePath = projectTreeNode.representedObject.largestDiameterAlongViablePath
            project.density = projectTreeNode.representedObject.density
            project.mass = projectTreeNode.representedObject.mass
            project.specificVolume = projectTreeNode.representedObject.specificVolume
            project.accessiblePoreVolume = projectTreeNode.representedObject.accessiblePoreVolume
            project.numberOfChannelSystems = projectTreeNode.representedObject.numberOfChannelSystems
            project.numberOfInaccesiblePockets = projectTreeNode.representedObject.numberOfInaccesiblePockets
            project.dimensionalityPoreSystem = projectTreeNode.representedObject.dimensionalityPoreSystem
            project.materialType = projectTreeNode.representedObject.materialType

            self.representedObject = project
            self.representedObject?.lazyStatus = .loaded
            self.representedObject?.nodeType = .leaf
          }
          catch let error
          {
            LogQueue.shared.error(destination: nil, message: "(\(projectTreeNode.displayName)) " + error.localizedDescription)
          }
        }
      }
    }

    return operation
  }

  override public func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey : Any]?, context: UnsafeMutableRawPointer?)
  {
    if context == &progressViewKVOContext,
       keyPath == "fractionCompleted",
       let newProgress = object as? Progress,
       newProgress == progress
    {
      DispatchQueue.main.async(execute: {
        // Check that the node still exists (it does not when closing the app, while this background process is still running)
        if let row = self.outlineView?.row(forItem: self.projectTreeNode), row >= 0
        {
          if let view: ProgressIndicator = self.outlineView?.view(atColumn: 0, row: row, makeIfNecessary: false) as? ProgressIndicator,
             let projectTreeNode = self.projectTreeNode
          {
            view.syncImportProgress(with: projectTreeNode, fraction: newProgress.fractionCompleted)
          }
        }
      })
    }
    else
    {
      super.observeValue(forKeyPath: keyPath, of: object, change: change, context: context)
    }
  }
}
