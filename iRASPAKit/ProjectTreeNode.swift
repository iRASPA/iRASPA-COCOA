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
import LogViewKit

public let NSPasteboardTypeProjectTreeNode: NSPasteboard.PasteboardType = NSPasteboard.PasteboardType(rawValue: "nl.darkwing.iraspa.iraspa")

public final class ProjectTreeNode: NSObject, NSPasteboardReading, NSPasteboardWriting, BinaryDecodable, BinaryEncodable, BinaryEncodableRecursive, BinaryDecodableRecursive
{
  internal static var classVersionNumber: Int = 2

  @objc dynamic public var displayName: String = "Empty"

  public var owner: String = "" // used at runtime

  public weak var importOperation: Foundation.Operation? = nil

  public var showsImportProgress: Bool
  {
    if representedObject.lazyStatus == .loading || representedObject.lazyStatus == .error
    {
      return true
    }
    if let importOperation, !importOperation.isFinished
    {
      return true
    }
    return false
  }

  public weak var projectFileWrapper: FileWrapper? = nil

  /// The parent of a ProjectTreeNode.
  ///
  /// The parent of a node always exists except for the hidden root node and freshly detached nodes.
  public weak var parentNode: ProjectTreeNode? = nil

  /// The children of a ProjectTreeNode. A leaf node has an empty children array.
  public var childNodes: [ProjectTreeNode] = [ProjectTreeNode]()

  public var filteredAndSortedNodes: [ProjectTreeNode] = [ProjectTreeNode]()

  // Must be true to allow insert/deletions in the table with animations.
  public var matchesFilter: Bool = true

  public var isImplicitelySelected: Bool = false // used at run-time for implicit selection

  public var isDropEnabled: Bool = false
  public var isEditable: Bool = true
  public var isVisuallyCustomizable: Bool = true
  public var lockedChildren: Bool = false

  public var isTemporarilyLocked: Bool = false

  public var isEnabled: Bool
  {
    return isEditable && (!isTemporarilyLocked)
  }

  public var isExpanded: Bool = false
  public var disallowDrag: Bool = false

  /// The object the tree node represents.
  public var representedObject: iRASPAProject

  public var recordID: CKRecord.ID? = nil

  public var thumbnail: Data? = nil

  public var representedObjectInfo: [String: AnyObject] = [
    "vsa": NSNumber(value: 0.0),
    "gsa": NSNumber(value: 0.0),
    "voidfraction": NSNumber(value: 0.0),
    "di": NSNumber(value: 0.0),
    "df": NSNumber(value: 0.0),
    "dif": NSNumber(value: 0.0),
    "density": NSNumber(value: 0.0),
    "mass": NSNumber(value: 0.0),
    "specific_v": NSNumber(value: 0.0),
    "accesible_v": NSNumber(value: 0.0),
    "n_channels": NSNumber(value: 0.0),
    "n_pockets": NSNumber(value: 0.0),
    "dim": NSNumber(value: 0.0),
    "type": NSString(string: "Unspecified")
  ]

  public convenience init(representedObject modelObject: iRASPAProject)
  {
    self.init(displayName: "new project", representedObject: modelObject)
  }

  public init(displayName: String, representedObject: iRASPAProject)
  {
    self.displayName = displayName
    self.representedObject = representedObject
    super.init()
  }

  public init(record: CKRecord)
  {
    if let name = record["displayName"] as? String
    {
      self.displayName = name
    }
    if let data = record["representedObjectInfo"] as? Data
    {
      do
      {
        self.representedObjectInfo = try NSKeyedUnarchiver.unarchivedObject(ofClass: NSDictionary.self, from: data) as? [String: AnyObject] ?? [:]
      }
      catch let error
      {
        LogQueue.shared.warning(destination: nil, message: "Could not decode CloudKit representedObjectInfo: \(error.localizedDescription)")
      }
    }
    self.recordID = record.recordID
    self.representedObject = iRASPAProject(projectType: .material, fileName: record.recordID.recordName, nodeType: .leaf, storageType: .publicCloud, lazyStatus: .lazy)
    super.init()
  }

  public init(displayName: String, recordID: CKRecord.ID)
  {
    self.displayName = displayName
    self.recordID = recordID
    self.representedObject = iRASPAProject(projectType: .material, fileName: recordID.recordName, nodeType: .leaf, storageType: .publicCloud, lazyStatus: .lazy)
    super.init()
  }

  public init(groupName: String, recordID: CKRecord.ID)
  {
    self.displayName = groupName
    self.recordID = recordID
    self.representedObject = iRASPAProject(group: ProjectGroup(displayName: groupName, recordID: recordID))
    super.init()
  }

  public init(displayName: String, recordID: CKRecord.ID, representedObject: iRASPAProject)
  {
    self.displayName = displayName
    self.representedObject = representedObject
    self.recordID = recordID
    super.init()
  }

  public required convenience init(treeNode: ProjectTreeNode)
  {
    self.init(displayName: treeNode.displayName, representedObject: treeNode.representedObject)

    self.owner = treeNode.owner
    self.isDropEnabled = treeNode.isDropEnabled
    self.isEditable = treeNode.isEditable
    self.isVisuallyCustomizable = treeNode.isVisuallyCustomizable
    self.lockedChildren = treeNode.lockedChildren
    self.isExpanded = treeNode.isExpanded
    self.disallowDrag = treeNode.disallowDrag
    self.recordID = treeNode.recordID
    self.thumbnail = treeNode.thumbnail
    self.representedObjectInfo = treeNode.representedObjectInfo
    self.childNodes = treeNode.childNodes

    // Let the children point to `self` as the parent.
    for child in childNodes
    {
      child.parentNode = self
    }
  }

  public convenience required init?(pasteboardPropertyList propertyList: Any, ofType type: NSPasteboard.PasteboardType)
  {
    guard let data = propertyList as? Data else { return nil }

    switch type
    {
    case NSPasteboardTypeProjectTreeNode:
      self.init(treeNode: data)
    case NSPasteboardTypeMovie:
      self.init(movie: data)
    case NSPasteboardTypeFrame:
      self.init(frame: data)
    case NSPasteboard.PasteboardType.fileURL:
      guard let url: URL = PasteboardImportHelper.fileURL(from: data) else { return nil }
      self.init(url: url, preview: false)
    default:
      return nil
    }
  }

  public var infoPanelIcon: NSImage
  {
    return representedObject.infoPanelIcon
  }

  public var infoPanelString: String
  {
    return self.representedObject.infoPanelString
  }

  public var path: String
  {
    if let parentPath = self.parentNode?.path
    {
      return parentPath
    }
    return "Projects"
  }

  // MARK: - Tree Structure & Traversal

  /// Whether the node is a root node.
  public func isRootNode() -> Bool
  {
    assert(self.parentNode != nil, "isRootNode: Should not ask information about the hidden root-node")
    return self.parentNode?.parentNode == nil
  }

  /// Returns the position of the receiver relative to its root parent.
  ///
  /// The index path is empty for isolated tree nodes.
  public var indexPath: IndexPath
  {
    guard let parentNode = parentNode,
          let index: Int = parentNode.childNodes.firstIndex(of: self) else
    {
      return []
    }
    let path: IndexPath = parentNode.indexPath
    return path.isEmpty ? [index] : path.appending(index)
  }

  public var isLeaf: Bool
  {
    return !self.representedObject.isProjectGroup
  }

  /// Inserts the node into another (parent) node at a specified index.
  public func insert(inParent parent: ProjectTreeNode, atIndex index: Int)
  {
    assert(index <= parent.childNodes.count, "ProjectTreeNode insert: \(index) not in range children \(parent.childNodes.count)")
    self.parentNode = parent
    parent.childNodes.insert(self, at: min(max(0, index), parent.childNodes.count))
  }

  /// Appends the node into another (parent) node.
  public func append(inParent parent: ProjectTreeNode)
  {
    self.parentNode = parent
    parent.childNodes.append(self)
  }

  /// Removes the node from its parent.
  public func removeFromParent()
  {
    guard let parentNode = parentNode,
          let index: Int = parentNode.childNodes.firstIndex(of: self) else
    {
      LogQueue.shared.warning(destination: nil, message: "ProjectTreeNode removeFromParent: node '\(self.displayName)' not present in parent's children")
      self.parentNode = nil
      return
    }
    parentNode.childNodes.remove(at: index)
    self.parentNode = nil
  }

  /// Returns the receiver's descendant at the specified index path, or `nil` if invalid.
  public func descendantNodeAtIndexPath(_ indexPath: IndexPath) -> ProjectTreeNode?
  {
    var node: ProjectTreeNode = self
    for i in 0..<indexPath.count
    {
      let index: Int = indexPath[i]
      guard index >= 0 && index < node.childNodes.count else { return nil }
      node = node.childNodes[index]
    }
    return node
  }

  public func adjacentIndexPath() -> IndexPath
  {
    let currentPath: IndexPath = self.indexPath
    guard let lastIndex: Int = currentPath.last else { return [0] }
    return currentPath.dropLast() + [lastIndex + 1]
  }

  public func flattenedNodes() -> [ProjectTreeNode]
  {
    return [self] + self.descendantNodes()
  }

  public func flattenedLeafNodes() -> [ProjectTreeNode]
  {
    return self.isLeaf ? [self] : self.descendantLeafNodes()
  }

  public func flattenedGroupNodes() -> [ProjectTreeNode]
  {
    return self.isLeaf ? [] : [self] + self.descendantGroupNodes()
  }

  // Includes hiddenRootNode.
  public func ancestors() -> [ProjectTreeNode]
  {
    var parents = [ProjectTreeNode]()
    if let parentNode = parentNode
    {
      parents.append(parentNode)
      parents += parentNode.ancestors()
    }
    return parents
  }

  /// Returns an array of leaf ProjectTreeNodes descending from self.
  public func descendants() -> [ProjectTreeNode]
  {
    var descendants = [ProjectTreeNode]()
    for child in self.childNodes
    {
      if child.isLeaf
      {
        descendants.append(child)
      }
      else
      {
        descendants += child.descendants()
      }
    }
    return descendants
  }

  public func descendantNodes() -> [ProjectTreeNode]
  {
    var descendants = [ProjectTreeNode]()
    for child in self.childNodes
    {
      descendants.append(child)
      if !child.isLeaf
      {
        descendants += child.descendantNodes()
      }
    }
    return descendants
  }

  public func descendantLeafNodes() -> [ProjectTreeNode]
  {
    var descendants = [ProjectTreeNode]()
    for child in self.childNodes
    {
      if child.isLeaf
      {
        descendants.append(child)
      }
      else
      {
        descendants += child.descendantLeafNodes()
      }
    }
    return descendants
  }

  public func descendantGroupNodes() -> [ProjectTreeNode]
  {
    var descendants: [ProjectTreeNode] = []
    for child in self.childNodes
    {
      if !child.isLeaf
      {
        descendants.append(child)
        descendants += child.descendantGroupNodes()
      }
    }
    return descendants
  }

  public func flattenedObjects() -> [iRASPAProject]
  {
    return [representedObject] + self.descendantObjects()
  }

  public func descendantObjects() -> [iRASPAProject]
  {
    var descendants: [iRASPAProject] = []
    for child in self.childNodes
    {
      descendants.append(child.representedObject)
      if !child.isLeaf
      {
        descendants += child.descendantObjects()
      }
    }
    return descendants
  }

  public func isDescendantOfNode(_ parentNode: ProjectTreeNode) -> Bool
  {
    var treeNode: ProjectTreeNode? = self
    while let current = treeNode
    {
      if current == parentNode
      {
        return true
      }
      treeNode = current.parentNode
    }
    return false
  }

  public func findLocalRootsOfSelectedSubTrees(selection: Set<ProjectTreeNode>) -> [ProjectTreeNode]
  {
    var localRoots: [ProjectTreeNode] = []
    for child in self.childNodes
    {
      if !selection.contains(self) && selection.contains(child)
      {
        localRoots.append(child)
      }
      else
      {
        localRoots += child.findLocalRootsOfSelectedSubTrees(selection: selection)
      }
    }
    return localRoots
  }

  private func copySingleNode() -> ProjectTreeNode
  {
    if let cloned: ProjectTreeNode = self.shallowCopy
    {
      cloned.owner = self.owner
      cloned.isDropEnabled = self.isDropEnabled
      cloned.isVisuallyCustomizable = self.isVisuallyCustomizable
      cloned.isExpanded = self.isExpanded
      cloned.disallowDrag = self.disallowDrag
      cloned.recordID = self.recordID
      cloned.thumbnail = self.thumbnail
      cloned.representedObjectInfo = self.representedObjectInfo
      return cloned
    }
    let fallback: ProjectTreeNode = ProjectTreeNode(displayName: self.displayName, representedObject: self.representedObject)
    fallback.owner = self.owner
    fallback.isDropEnabled = self.isDropEnabled
    fallback.isEditable = self.isEditable
    fallback.isVisuallyCustomizable = self.isVisuallyCustomizable
    fallback.lockedChildren = self.lockedChildren
    fallback.isExpanded = self.isExpanded
    fallback.disallowDrag = self.disallowDrag
    fallback.recordID = self.recordID
    fallback.thumbnail = self.thumbnail
    fallback.representedObjectInfo = self.representedObjectInfo
    return fallback
  }

  public func copyOfSelectionOfSubTree(selection: Set<ProjectTreeNode>, recursive: Bool) -> ProjectTreeNode
  {
    let copy: ProjectTreeNode = self.copySingleNode()

    if selection.contains(self)
    {
      for child in childNodes
      {
        if recursive
        {
          let childCopy: ProjectTreeNode = child.copyOfSubTree()
          childCopy.parentNode = copy
          copy.childNodes.append(childCopy)
        }
        else if selection.contains(child)
        {
          let childCopy: ProjectTreeNode = child.copyOfSelectionOfSubTree(selection: selection, recursive: recursive)
          childCopy.parentNode = copy
          copy.childNodes.append(childCopy)
        }
      }
    }
    return copy
  }

  public func copyOfSubTree() -> ProjectTreeNode
  {
    let copy: ProjectTreeNode = self.copySingleNode()
    for child in childNodes
    {
      let childCopy: ProjectTreeNode = child.copyOfSubTree()
      childCopy.parentNode = copy
      copy.childNodes.append(childCopy)
    }
    return copy
  }

  // MARK: - Filtering Support

  public func updateFilteredAndSortedNodes()
  {
    self.filteredAndSortedNodes = self.childNodes.filter { $0.matchesFilter }
    if !self.filteredAndSortedNodes.isEmpty
    {
      self.matchesFilter = true
    }
  }

  public func updateFilteredChildren(_ predicate: (ProjectTreeNode) -> Bool)
  {
    for node in self.childNodes
    {
      node.matchesFilter = predicate(node)
    }

    self.filteredAndSortedNodes = self.childNodes.filter { $0.matchesFilter }
    if !self.filteredAndSortedNodes.isEmpty
    {
      self.matchesFilter = true
    }
  }

  public func updateFilteredChildrenRecursively(_ predicate: (ProjectTreeNode) -> Bool)
  {
    self.matchesFilter = predicate(self)

    for node in childNodes
    {
      node.updateFilteredChildrenRecursively(predicate)
    }

    if self.matchesFilter, let parentNode = parentNode
    {
      parentNode.matchesFilter = true
    }

    filteredAndSortedNodes = childNodes.filter { $0.matchesFilter }
  }

  public func setFilteredNodesAsMatching()
  {
    self.matchesFilter = true
    filteredAndSortedNodes = childNodes
    for node in childNodes
    {
      node.setFilteredNodesAsMatching()
    }
  }

  enum ProjectTreeError: Error
  {
    case corruptedData
  }
}
