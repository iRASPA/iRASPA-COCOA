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

public class ProjectNode: NSObject, BinaryDecodable, BinaryEncodable
{
  private static var classVersionNumber: Int = 1
  public var displayName: String = "Default"
  
  private var _undoManager: UndoManager? = nil
  private var undoObservers: [NSObjectProtocol] = []

  // each project has its own undo-manager
  public var undoManager: UndoManager
  {
    get
    {
      if let existing: UndoManager = _undoManager
      {
        return existing
      }
      let manager: UndoManager = UndoManager()
      attachUndoManager(manager)
      return manager
    }
    set(newValue)
    {
      guard _undoManager !== newValue else { return }
      attachUndoManager(newValue)
    }
  }

  private func attachUndoManager(_ manager: UndoManager)
  {
    let center: NotificationCenter = NotificationCenter.default
    for observer in undoObservers
    {
      center.removeObserver(observer)
    }
    _undoManager = manager
    let names: [Notification.Name] = [
      .NSUndoManagerDidCloseUndoGroup,
      .NSUndoManagerDidUndoChange,
      .NSUndoManagerDidRedoChange
    ]
    undoObservers = names.map { name in
      center.addObserver(forName: name, object: manager, queue: nil) { [weak self] notification in
        if name == .NSUndoManagerDidCloseUndoGroup,
           let discardable: Bool = notification.userInfo?[NSUndoManagerGroupIsDiscardableKey] as? Bool,
           discardable
        {
          return
        }
        self?.isEdited = true
      }
    }
  }

  public var hasOpenUndoGroup: Bool
  {
    return (_undoManager?.groupingLevel ?? 0) > 0
  }

  public var fileName: String = UUID().uuidString

  /// Monotonic counter incremented whenever this project is marked edited.
  /// Used to ensure asynchronous saves only cache/clear dirty state if no newer edit occurred.
  public private(set) var editRevision: UInt64 = 0
  
  /// A Boolean value indicating whether the project has changes that have not been saved
  ///
  /// - returns: true if the project is edited, otherwise false
  public var isEdited: Bool = false
  {
    didSet
    {
      if isEdited
      {
        editRevision &+= 1
      }
    }
  }

  public func markClean(forRevision revision: UInt64)
  {
    if editRevision == revision
    {
      isEdited = false
    }
  }

  deinit
  {
    let center: NotificationCenter = NotificationCenter.default
    for observer in undoObservers
    {
      center.removeObserver(observer)
    }
  }

  public init(name: String)
  {
    self.displayName = name
  }
  
  public var infoPanelString: String
  {
    return self.displayName
  }
  
  // MARK: -
  // MARK: Binary Encodable support
  
  public func binaryEncode(to encoder: BinaryEncoder)
  {
    encoder.encode(ProjectNode.classVersionNumber)
    encoder.encode(self.displayName)
    encoder.encode(false)
  }
  
  // MARK: -
  // MARK: Binary Decodable support
  
  required public init(fromBinary decoder: BinaryDecoder) throws
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    if readVersionNumber > ProjectNode.classVersionNumber
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    self.displayName  = try decoder.decode(String.self)
    self.isEdited  = try decoder.decode(Bool.self)
    self.fileName = ""
  }
}

