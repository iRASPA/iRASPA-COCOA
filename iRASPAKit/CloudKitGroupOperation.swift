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

public enum CloudKitErrorFinishPolicy
{
  case never
  case developerErrorsOnly
  case always
}

/// Shared base class for CloudKit `FKGroupOperation` subclasses providing
/// unified container access, transient error retry with proper `CKError.retryAfterSeconds`
/// backoff, and structured error logging.
open class CloudKitGroupOperation: FKGroupOperation, @unchecked Sendable
{
  public static let containerIdentifier: String = "iCloud.nl.darkwing.iRASPA"

  public static var publicDatabase: CKDatabase
  {
    CKContainer(identifier: containerIdentifier).publicCloudDatabase
  }

  public let maximumRetryAttempts: Int = 5
  public var retryAttempts: Int = 0

  /// Handles a `CKError` with automatic backoff-and-retry for transient errors.
  ///
  /// - Parameters:
  ///   - error: The CloudKit error returned by the child operation.
  ///   - context: Optional label (such as a node display name) prefixed to log messages.
  ///   - defaultRetryDelay: Fallback delay in seconds when `error.retryAfterSeconds` is absent.
  ///   - finishPolicy: Controls whether non-retryable errors call `finishWithError(_:)`.
  ///   - partialRecordIDs: Optional record IDs to inspect when `error.code == .partialFailure`.
  ///   - retryOperationFactory: Closure constructing a fresh retry `Operation` (since `Operation`
  ///     instances cannot be re-enqueued after finishing).
  public func handleCloudKitError(
    _ error: CKError,
    context: String? = nil,
    defaultRetryDelay: TimeInterval = 3.0,
    finishPolicy: CloudKitErrorFinishPolicy = .developerErrorsOnly,
    partialRecordIDs: [CKRecord.ID] = [],
    retryOperationFactory: (() -> Operation)? = nil
  )
  {
    let prefix: String = context.map { "(\($0)) " } ?? ""

    switch error.code
    {
    case .zoneBusy, .requestRateLimited, .serviceUnavailable, .networkFailure, .networkUnavailable, .resultsTruncated:
      if context != nil
      {
        LogQueue.shared.error(destination: nil, message: prefix + "iCloud busy, retrying....")
      }
      if !self.isCancelled,
         self.retryAttempts < self.maximumRetryAttempts,
         let retryOperation: Operation = retryOperationFactory?()
      {
        let retrySeconds: TimeInterval = error.retryAfterSeconds ?? defaultRetryDelay
        self.retryAttempts += 1
        let delayOperation = DelayOperation(interval: retrySeconds)
        retryOperation.addDependency(delayOperation)
        self.addOperations([delayOperation, retryOperation])
      }
      else if finishPolicy == .always
      {
        self.finishWithError(error as NSError)
      }

    case .badDatabase, .internalError, .badContainer, .missingEntitlement,
         .constraintViolation, .incompatibleVersion, .assetFileNotFound,
         .assetFileModified, .invalidArguments,
         .permissionFailure, .serverRejectedRequest:
      LogQueue.shared.error(destination: nil, message: prefix + "iCloud error: \(error.localizedDescription)")
      if finishPolicy == .developerErrorsOnly || finishPolicy == .always
      {
        self.finishWithError(error as NSError)
      }

    case .unknownItem:
      LogQueue.shared.warning(destination: nil, message: prefix + "iCloud unknown item: \(error.localizedDescription)")
      if finishPolicy == .always
      {
        self.finishWithError(error as NSError)
      }

    case .quotaExceeded:
      LogQueue.shared.warning(destination: nil, message: prefix + "iCloud quota exceeded: \(error.localizedDescription)")
      if finishPolicy == .always
      {
        self.finishWithError(error as NSError)
      }

    case .operationCancelled:
      if context != nil
      {
        LogQueue.shared.error(destination: nil, message: prefix + "iCloud operation cancelled: \(error.localizedDescription)")
      }
      if finishPolicy == .always
      {
        self.finishWithError(error as NSError)
      }

    case .limitExceeded, .serverRecordChanged, .batchRequestFailed:
      LogQueue.shared.warning(destination: nil, message: prefix + "iCloud request failed: \(error.localizedDescription)")
      if finishPolicy == .always
      {
        self.finishWithError(error as NSError)
      }

    case .partialFailure:
      LogQueue.shared.error(destination: nil, message: prefix + "iCloud partial errors")
      if let partialErrors: [AnyHashable: Error] = error.partialErrorsByItemID
      {
        if !partialRecordIDs.isEmpty
        {
          for recordID in partialRecordIDs
          {
            if let itemError = partialErrors[recordID]
            {
              LogQueue.shared.error(destination: nil, message: prefix + itemError.localizedDescription)
            }
          }
        }
        else
        {
          for (_, itemError) in partialErrors
          {
            LogQueue.shared.error(destination: nil, message: prefix + itemError.localizedDescription)
          }
        }
      }
      if finishPolicy == .always
      {
        self.finishWithError(error as NSError)
      }

    case .notAuthenticated:
      LogQueue.shared.warning(destination: nil, message: prefix + "iCloud not authenticated: \(error.localizedDescription)")
      if finishPolicy == .always
      {
        self.finishWithError(error as NSError)
      }

    case .zoneNotFound, .userDeletedZone:
      if context != nil
      {
        LogQueue.shared.error(destination: nil, message: prefix + "iCloud zone not found: \(error.localizedDescription)")
      }
      if finishPolicy == .always
      {
        self.finishWithError(error as NSError)
      }

    case .changeTokenExpired:
      if context != nil
      {
        LogQueue.shared.error(destination: nil, message: prefix + "iCloud change token expired: \(error.localizedDescription)")
      }
      if finishPolicy == .always
      {
        self.finishWithError(error as NSError)
      }

    default:
      if context != nil
      {
        LogQueue.shared.error(destination: nil, message: prefix + "iCloud error: \(error.localizedDescription)")
      }
      if finishPolicy == .always
      {
        self.finishWithError(error as NSError)
      }
    }
  }
}
