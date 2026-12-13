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

class CloudAccountAvailableOperation: FKOperation, @unchecked Sendable
{
  override func execute()
  {
    guard !isCancelled else
    {
      finishWithError(nil)
      return
    }
    CKContainer(identifier: "iCloud.nl.darkwing.iRASPA").accountStatus { [weak self] (accountStatus, error) -> Void in
      defer { self?.finishWithError(nil) }
      if let error = error as? CKError
      {
        LogQueue.shared.warning(destination: nil, message: "iCloud account status error: \(error.localizedDescription)")
      }
      else
      {
        let bundle: Bundle = Bundle(for: CloudAccountAvailableOperation.self)
        switch(accountStatus)
        {
        case .couldNotDetermine:
          LogQueue.shared.warning(destination: nil, message: NSLocalizedString("Could Not Determine Status of iCloud Account", bundle: bundle, comment: ""))
        case .available:
          LogQueue.shared.info(destination: nil, message: NSLocalizedString("iCloud Account Available", bundle: bundle, comment: ""))
        case .noAccount:
          LogQueue.shared.warning(destination: nil, message: NSLocalizedString("iCloud Account Authentication Error: Enable iCloud and iCloud-Drive", bundle: bundle, comment: ""))
        case .restricted:
          LogQueue.shared.warning(destination: nil, message: NSLocalizedString("iCloud Account Restricted", bundle: bundle, comment: ""))
        case .temporarilyUnavailable:
          LogQueue.shared.warning(destination: nil, message: NSLocalizedString("Temporarily unavailable", bundle: bundle, comment: ""))
        @unknown default:
          LogQueue.shared.warning(destination: nil, message: "Unknown iCloud account status: \(accountStatus.rawValue)")
        }
      }
    }
  }
}
