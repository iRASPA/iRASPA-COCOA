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
import LogViewKit
import CloudKit
import OperationKit

public class ChildrenOfParentQueryOperation: CloudKitGroupOperation, @unchecked Sendable
{
  private let query: CKQuery
  public var childNodes: [ProjectTreeNode] = []

  init(parentRecord: CKRecord)
  {
    let recordToMatch: CKRecord.Reference = CKRecord.Reference(record: parentRecord, action: .none)
    let predicate = NSPredicate(format: "parent == %@", recordToMatch)
    let sortDescriptor = NSSortDescriptor(key: "displayName", ascending: true)
    let query: CKQuery = CKQuery(recordType: "ProjectNode", predicate: predicate)
    query.sortDescriptors = [sortDescriptor]
    self.query = query

    super.init()

    self.addOperation(makeQueryOperation(cursor: nil))
  }

  private func makeQueryOperation(cursor: CKQueryOperation.Cursor?) -> CKQueryOperation
  {
    let queryOperation: CKQueryOperation = cursor.map { CKQueryOperation(cursor: $0) } ?? CKQueryOperation(query: self.query)
    queryOperation.database = CloudKitGroupOperation.publicDatabase
    queryOperation.qualityOfService = .userInitiated
    queryOperation.desiredKeys = ["displayName", "parent", "type", "representedObjectInfo"]

    var pageRecords: [CKRecord] = []

    queryOperation.recordMatchedBlock = { (_: CKRecord.ID, result: Result<CKRecord, Error>) in
      if case .success(let record) = result
      {
        pageRecords.append(record)
      }
    }

    queryOperation.queryResultBlock = { [weak self] result in
      guard let self = self, !self.isCancelled else { return }
      switch result
      {
      case .failure(let error):
        if let ckError = error as? CKError
        {
          self.handleCloudKitError(ckError, finishPolicy: .always) { self.makeQueryOperation(cursor: cursor) }
        }
      case .success(let nextCursor):
        for record in pageRecords
        {
          self.populateArray(record: record)
        }
        if let nextCursor = nextCursor, !self.isCancelled
        {
          self.addOperation(self.makeQueryOperation(cursor: nextCursor))
        }
      }
    }

    return queryOperation
  }

  private func populateArray(record: CKRecord)
  {
    let proxyProject = ProjectTreeNode(record: record)
    proxyProject.isEditable = false
    if let owner: String = record.creatorUserRecordID?.recordName
    {
      proxyProject.owner = owner
    }

    if let representedObjectInfoData: Data = record["representedObjectInfo"] as? Data
    {
      do
      {
        proxyProject.representedObjectInfo = try NSKeyedUnarchiver.unarchivedObject(ofClass: NSDictionary.self, from: representedObjectInfoData) as? [String: AnyObject] ?? [:]
      }
      catch
      {
      }
    }

    if let type: Int64 = record["type"] as? Int64,
       let displayName: String = record["displayName"] as? String,
       type == 2
    {
      let projectGroup: ProjectGroup = ProjectGroup(name: displayName)
      proxyProject.representedObject = iRASPAProject(group: projectGroup)
    }

    self.childNodes.append(proxyProject)
  }
}
