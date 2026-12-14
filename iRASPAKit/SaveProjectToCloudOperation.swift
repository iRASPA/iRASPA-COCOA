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
import Compression
import LogViewKit
import OperationKit
import BinaryCodable

public class SaveProjectToCloudOperation: CloudKitGroupOperation, @unchecked Sendable
{
  private var recordsToSave: [CKRecord] = []
  private var temporaryFileURLs: [URL] = []

  public init(proxyProjects: [ProjectTreeNode], parentNode: ProjectTreeNode?)
  {
    super.init()

    if let parentRecordID = parentNode?.recordID
    {
      for proxyProject in proxyProjects
      {
        let recordID: CKRecord.ID = CKRecord.ID(recordName: proxyProject.representedObject.fileNameUUID)
        let record: CKRecord = CKRecord(recordType: "ProjectNode", recordID: recordID)
        record["displayName"] = proxyProject.displayName as CKRecordValue
        record["type"] = 3 as CKRecordValue
        record["parent"] = CKRecord.Reference(recordID: parentRecordID, action: .none)

        do
        {
          let representedObjectInfoData: Data = try NSKeyedArchiver.archivedData(withRootObject: proxyProject.representedObjectInfo, requiringSecureCoding: false)
          record["representedObjectInfo"] = representedObjectInfoData as CKRecordValue

          record["type"] = proxyProject.representedObject.projectType.rawValue as CKRecordValue

          let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(proxyProject.representedObject.fileNameUUID)
          let data: Data = proxyProject.representedObject.cloudProjectData()

          try data.write(to: url, options: .atomicWrite)
          temporaryFileURLs.append(url)
          record["representedObject"] = CKAsset(fileURL: url)
          recordsToSave.append(record)
        }
        catch let error
        {
          LogQueue.shared.error(destination: nil, message: "Could not prepare CloudKit record for \(proxyProject.displayName): \(error.localizedDescription)")
        }
      }

      if !recordsToSave.isEmpty
      {
        self.addOperation(makeSaveOperation())
      }
    }

    let urlsToClean: [URL] = temporaryFileURLs
    self.completionBlock = {
      for url in urlsToClean
      {
        try? FileManager.default.removeItem(at: url)
      }
    }
  }

  private func makeSaveOperation() -> CKModifyRecordsOperation
  {
    let saveOperation: CKModifyRecordsOperation = CKModifyRecordsOperation(recordsToSave: recordsToSave, recordIDsToDelete: nil)
    saveOperation.isAtomic = false
    saveOperation.database = CloudKitGroupOperation.publicDatabase

    saveOperation.modifyRecordsResultBlock = { [weak self] result in
      guard let self = self else { return }
      if case .failure(let error) = result, let ckError = error as? CKError
      {
        self.handleCloudKitError(ckError) { self.makeSaveOperation() }
      }
    }

    return saveOperation
  }
}
