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
import OperationKit

public class FetchCurrentUserRecordOperation: CloudKitGroupOperation, @unchecked Sendable
{
  var results: [CKRecord] = []

  public override init()
  {
    super.init()

    self.addOperation(makeFetchUserOperation())
  }

  private func makeFetchUserOperation() -> CKFetchRecordsOperation
  {
    let userRecordIDOperation: CKFetchRecordsOperation = CKFetchRecordsOperation.fetchCurrentUserRecordOperation()
    userRecordIDOperation.database = CloudKitGroupOperation.publicDatabase

    var fetchedRecords: [CKRecord.ID: CKRecord] = [:]

    userRecordIDOperation.perRecordResultBlock = { (recordID: CKRecord.ID, result: Result<CKRecord, Error>) in
      if case .success(let record) = result
      {
        fetchedRecords[recordID] = record
      }
    }

    userRecordIDOperation.fetchRecordsResultBlock = { [weak self] result in
      guard let self = self else { return }
      switch result
      {
      case .failure(let error):
        if let ckError = error as? CKError
        {
          self.handleCloudKitError(ckError) { self.makeFetchUserOperation() }
        }
      case .success:
        let recordsSnapshot: [CKRecord.ID: CKRecord] = fetchedRecords
        self.results = Array(recordsSnapshot.values)
        let applyToCloud: () -> Void = {
          let sharedCloud: Cloud = Cloud.shared
          for (userRecordID, userRecord) in recordsSnapshot
          {
            sharedCloud.userRecordID = userRecordID
            sharedCloud.userRecord = userRecord

            if let administratorRole: Int64 = userRecord["administrator"] as? Int64
            {
              sharedCloud.administratorRole = (administratorRole != 0)
            }
          }
        }
        if Thread.isMainThread
        {
          applyToCloud()
        }
        else
        {
          DispatchQueue.main.sync(execute: applyToCloud)
        }
      }
    }

    return userRecordIDOperation
  }
}
