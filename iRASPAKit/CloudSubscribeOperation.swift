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

public class CloudSubscribeOperation: CloudKitGroupOperation, @unchecked Sendable
{
  private let subscription: CKSubscription

  public init(subscriptionID: String)
  {
    let predicate: NSPredicate = NSPredicate(format: "TRUEPREDICATE")
    let projectSubscription: CKQuerySubscription = CKQuerySubscription(
      recordType: "ProjectNode",
      predicate: predicate,
      subscriptionID: subscriptionID,
      options: [.firesOnRecordCreation, .firesOnRecordDeletion, .firesOnRecordUpdate]
    )

    // silent push notification
    let notificationInfo = CKSubscription.NotificationInfo()
    notificationInfo.shouldSendContentAvailable = true
    notificationInfo.desiredKeys = ["displayName", "parent"] // max 3 keys
    projectSubscription.notificationInfo = notificationInfo
    self.subscription = projectSubscription

    super.init()

    self.addOperation(makeSubscribeOperation())
  }

  private func makeSubscribeOperation() -> CKModifySubscriptionsOperation
  {
    let operation = CKModifySubscriptionsOperation(subscriptionsToSave: [subscription], subscriptionIDsToDelete: [])
    operation.database = CloudKitGroupOperation.publicDatabase
    operation.modifySubscriptionsResultBlock = { [weak self] result in
      guard let self = self else { return }
      if case .failure(let error) = result, let ckError = error as? CKError
      {
        if ckError.code == .notAuthenticated
        {
          return
        }
        self.handleCloudKitError(ckError) { self.makeSubscribeOperation() }
      }
    }
    return operation
  }
}
