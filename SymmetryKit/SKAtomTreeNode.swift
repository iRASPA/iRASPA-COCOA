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
import MathKit
import simd

public let NSPasteboardTypeAtomTreeNode: NSPasteboard.PasteboardType = NSPasteboard.PasteboardType(rawValue: "nl.darkwing.iraspa.atom")

/// What a group node stands for. A group is a folder over atoms; chain / segment / residue
/// groups have a ribbon to speak for, the rest have only their atoms.
public enum SKAtomTreeGroupKind: Int
{
  case none = 0                      // a leaf: an atom, not a folder
  case custom = 1                    // a folder of no particular kind, symmetry copies among them
  case chain = 2
  case secondaryStructureSegment = 3 // alpha-helix, beta-sheet or coil
  case residue = 4                   // one residue, of the polymer or of the HETATM listed beside it
  case hetatm = 5                    // the HETATM of a chain: waters, ions, ligands
  case other = 6                     // atoms without a residue identity
  case dnaHelix = 7                  // the nucleotides of one strand
  case otherNucleotides = 8          // nucleotides the backbone trace left out
  case buildingBlockKind = 9         // the building blocks of a framework that have the same role and formula, when there are several
  case buildingBlock = 10            // one building block of a framework: a metal node, a linker, a coordinated group or a guest
  case polymerChain = 11             // the monomer repeat units of one synthetic polymer chain
}

/// Per-node (group or leaf) visual representation override. Inherited down the atom tree:
/// `.inherit` defers to the nearest ancestor override, or to the structure's default style if none.
public enum SKAtomGroupStyleOverride: Int, CaseIterable, Equatable
{
  case inherit = 0
  case ballAndStick = 1
  case licorice = 2
  case spaceFilling = 3
  case wireframe = 4
  case ballsOnly = 5
  case forceField = 6

  public var displayName: String
  {
    switch self
    {
    case .inherit:
      return NSLocalizedString("Inherit (Default)", comment: "")
    case .ballAndStick:
      return NSLocalizedString("Ball & Stick", comment: "")
    case .licorice:
      return NSLocalizedString("Licorice", comment: "")
    case .spaceFilling:
      return NSLocalizedString("Space-Filling (VDW)", comment: "")
    case .wireframe:
      return NSLocalizedString("Wireframe", comment: "")
    case .ballsOnly:
      return NSLocalizedString("Balls Only", comment: "")
    case .forceField:
      return NSLocalizedString("Force-Field", comment: "")
    }
  }

  public var shortBadge: String
  {
    switch self
    {
    case .inherit:
      return ""
    case .ballAndStick:
      return "B&S"
    case .licorice:
      return "Licorice"
    case .spaceFilling:
      return "VDW"
    case .wireframe:
      return "Wire"
    case .ballsOnly:
      return "Balls"
    case .forceField:
      return "FF"
    }
  }

  public var drawsBonds: Bool
  {
    switch self
    {
    case .ballAndStick, .licorice, .wireframe:
      return true
    case .inherit, .spaceFilling, .ballsOnly, .forceField:
      return false
    }
  }

  public var isUnityStyle: Bool
  {
    switch self
    {
    case .licorice, .wireframe:
      return true
    case .inherit, .ballAndStick, .spaceFilling, .ballsOnly, .forceField:
      return false
    }
  }
}

/// Live scientific summary for a group node in the Atom Tree (formula, atom/copy counts, mass, charge).
public struct SKAtomGroupSummary
{
  public let asymmetricAtomCount: Int
  public let totalCopyCount: Int
  public let distinctElementCount: Int
  public let hillFormulaPlain: String
  public let hillFormulaSubscript: String
  public let molecularWeight: Double
  public let netCharge: Double
  
  public var compactBadgeText: String
  {
    guard asymmetricAtomCount > 0 else
    {
      return NSLocalizedString("Empty", comment: "")
    }
    let countDisplay: Int = totalCopyCount > asymmetricAtomCount ? totalCopyCount : asymmetricAtomCount
    if distinctElementCount > 0 && distinctElementCount <= 4 && hillFormulaPlain.count <= 14
    {
      return "\(hillFormulaSubscript) · \(countDisplay)"
    }
    if countDisplay == 1
    {
      return NSLocalizedString("1 atom", comment: "")
    }
    return String(format: NSLocalizedString("%d atoms", comment: ""), countDisplay)
  }
  
  public func detailedToolTip(styleOverride: SKAtomGroupStyleOverride = .inherit,
                              styleScaleFactor: Double = 1.0,
                              excludeFromSurface: Bool = false) -> String
  {
    guard asymmetricAtomCount > 0 else
    {
      return NSLocalizedString("Empty group", comment: "")
    }
    var lines: [String] = []
    if !hillFormulaSubscript.isEmpty
    {
      lines.append(String(format: NSLocalizedString("Formula: %@", comment: ""), hillFormulaSubscript))
    }
    if totalCopyCount > asymmetricAtomCount
    {
      lines.append(String(format: NSLocalizedString("Atoms: %d (%d asymmetric)", comment: ""), totalCopyCount, asymmetricAtomCount))
    }
    else
    {
      lines.append(String(format: NSLocalizedString("Atoms: %d", comment: ""), asymmetricAtomCount))
    }
    if molecularWeight > 0.0
    {
      lines.append(String(format: NSLocalizedString("Mass: %.2f g/mol", comment: ""), molecularWeight))
    }
    if abs(netCharge) > 1.0e-4
    {
      lines.append(String(format: NSLocalizedString("Net charge: %+.3f e", comment: ""), netCharge))
    }
    if styleOverride != .inherit
    {
      lines.append(String(format: NSLocalizedString("Style: %@", comment: ""), styleOverride.displayName))
    }
    if abs(styleScaleFactor - 1.0) > 1.0e-6
    {
      lines.append(String(format: NSLocalizedString("Scale: %.3g×", comment: ""), styleScaleFactor))
    }
    if excludeFromSurface
    {
      lines.append(NSLocalizedString("Excluded from adsorption/VDW surface", comment: ""))
    }
    return lines.joined(separator: "\n")
  }
  
  private static func unicodeSubscript(_ value: Int) -> String
  {
    let digits: [Character] = ["₀", "₁", "₂", "₃", "₄", "₅", "₆", "₇", "₈", "₉"]
    return String(String(value).compactMap { ch -> Character? in
      guard let d = ch.wholeNumberValue, d >= 0 && d <= 9 else { return nil }
      return digits[d]
    })
  }
  
  /// Builds Hill-order plain and subscripted chemical formulas from `[elementIdentifier: count]`.
  public static func hillFormula(for elementCounts: [Int: Int]) -> (plain: String, subscripted: String)
  {
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    let entries: [(symbol: String, count: Int)] = elementCounts.compactMap { (id, count) in
      guard count > 0, id > 0, id < elements.count else { return nil }
      let sym: String = elements[id].chemicalSymbol
      guard !sym.isEmpty else { return nil }
      return (sym, count)
    }
    guard !entries.isEmpty else { return ("", "") }
    
    let hasCarbon: Bool = entries.contains { $0.symbol == "C" }
    let sorted: [(symbol: String, count: Int)] = entries.sorted { lhs, rhs in
      if hasCarbon
      {
        if lhs.symbol == "C" { return true }
        if rhs.symbol == "C" { return false }
        if lhs.symbol == "H" { return true }
        if rhs.symbol == "H" { return false }
      }
      return lhs.symbol < rhs.symbol
    }
    
    var plain: String = ""
    var sub: String = ""
    for entry in sorted
    {
      plain += entry.symbol
      sub += entry.symbol
      if entry.count > 1
      {
        plain += "\(entry.count)"
        sub += unicodeSubscript(entry.count)
      }
    }
    return (plain, sub)
  }
}

public final class SKAtomTreeNode:  NSObject, NSPasteboardReading, NSPasteboardWriting, BinaryDecodable, BinaryEncodable, Copying
{
  private static var classVersionNumber: Int = 4

  public var displayName: String = "Empty"
  
  /// The parent of a AtomTreeNode
  ///
  /// The parent of a node should always exists except for the single root-node which should be hidden and inaccesible from a tree-controller.
  /// The (hidden) root-node and just created nodes are the only nodes with a non-existing parent
  public weak var parentNode: SKAtomTreeNode? = nil
  
  /// The children of a AtomTreeNode
  ///
  /// An array of tree-nodes. A "leaf"-node has no children (an empty childrens-array).
  public var childNodes: [SKAtomTreeNode] = [SKAtomTreeNode]()
  
  
  public var filteredAndSortedNodes: [SKAtomTreeNode] = [SKAtomTreeNode]()
  
  // must be true to allow insert/deletions in the table with animations
  public var matchesFilter: Bool = true
  
  public var isImplicitelySelected: Bool = false // used at run-time for AtomTableRowView-implicit selection
  
  public var isGroup: Bool = false
  
  public var isEditable: Bool = true
  
  /// A leaf is of kind none and a group is of any other kind; setting the kind keeps `isGroup` in sync.
  public var groupKind: SKAtomTreeGroupKind = .none
  {
    didSet
    {
      isGroup = groupKind != .none
    }
  }
  
  /// Optional visual representation override applied to this node and inherited by its descendants.
  public var styleOverride: SKAtomGroupStyleOverride = .inherit
  
  /// Optional scale multiplier applied alongside `styleOverride` or standalone on inherited style (default 1.0).
  public var styleScaleFactor: Double = 1.0
  
  /// When true, this node and all its descendants are excluded from adsorption energy / VDW geometric surfaces.
  public var excludeFromSurface: Bool = false
  
  /// Whether this node directly defines a style or non-unit scale override.
  public var hasStyleOrScaleOverride: Bool
  {
    return self.styleOverride != .inherit || abs(self.styleScaleFactor - 1.0) > 1.0e-6
  }
  
  /// Resolves the effective style and scale overrides independently by walking up the tree.
  public var effectiveStyleOverride: (style: SKAtomGroupStyleOverride, scale: Double)
  {
    var resolvedStyle: SKAtomGroupStyleOverride = .inherit
    var resolvedScale: Double = 1.0
    var hasScale: Bool = false
    var cursor: SKAtomTreeNode? = self
    while let node: SKAtomTreeNode = cursor
    {
      if resolvedStyle == .inherit && node.styleOverride != .inherit
      {
        resolvedStyle = node.styleOverride
      }
      if !hasScale && abs(node.styleScaleFactor - 1.0) > 1.0e-6
      {
        resolvedScale = node.styleScaleFactor
        hasScale = true
      }
      if resolvedStyle != .inherit && hasScale
      {
        break
      }
      cursor = node.parentNode
    }
    return (resolvedStyle, resolvedScale)
  }
  
  /// Whether this node or any ancestor is excluded from adsorption/VDW surface generation.
  public var isExcludedFromSurface: Bool
  {
    var cursor: SKAtomTreeNode? = self
    while let node: SKAtomTreeNode = cursor
    {
      if node.excludeFromSurface
      {
        return true
      }
      cursor = node.parentNode
    }
    return false
  }
  
  /// The object the tree node represents.
  ///
  public var representedObject: SKAsymmetricAtom
  
  public convenience init(representedObject modelObject: SKAsymmetricAtom, isGroup: Bool = false, groupKind: SKAtomTreeGroupKind? = nil)
  {
    self.init(name: modelObject.displayName, representedObject: modelObject, isGroup: isGroup, groupKind: groupKind)
  }
  
  public init(name: String, representedObject: SKAsymmetricAtom, isGroup: Bool = false, groupKind: SKAtomTreeGroupKind? = nil)
  {
    self.displayName = name
    self.representedObject = representedObject
    let resolvedKind: SKAtomTreeGroupKind = groupKind ?? (isGroup ? .custom : .none)
    self.groupKind = resolvedKind
    self.isGroup = resolvedKind != .none
    super.init()
  }
  
  public required init(treeNode: SKAtomTreeNode)
  {
    self.displayName = treeNode.displayName
    self.representedObject = treeNode.representedObject
    self.groupKind = treeNode.groupKind
    self.isGroup = treeNode.groupKind != .none
    self.styleOverride = treeNode.styleOverride
    self.styleScaleFactor = treeNode.styleScaleFactor
    self.excludeFromSurface = treeNode.excludeFromSurface
    self.childNodes = treeNode.childNodes
    
    super.init()
    
    // let the children now point to 'self' as the parent
    for child in childNodes
    {
      child.parentNode = self
    }
  }
  
  required public init(copy: SKAtomTreeNode)
  {
    self.displayName = copy.displayName
    self.representedObject = copy.representedObject.copy()
    self.groupKind = copy.groupKind
    self.isGroup = copy.groupKind != .none
    self.isEditable = copy.isEditable
    self.styleOverride = copy.styleOverride
    self.styleScaleFactor = copy.styleScaleFactor
    self.excludeFromSurface = copy.excludeFromSurface
    self.childNodes = []
  }
  
  // MARK: -
  // MARK: NSPasteboardWriting support
  
  // 1) an object added to the pasteboard will first be sent an 'writableTypesForPasteboard' message
  // 2) the object will then receive an 'pasteboardPropertyListForType' for each of these types
  
  // kPasteboardTypeFilePromiseContent
  // filePromise
  
  
  
  public func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType]
  {
    switch(pasteboard.name)
    {
    case NSPasteboard.Name.drag:
      return [NSPasteboard.PasteboardType(rawValue: kPasteboardTypeFilePromiseContent), NSPasteboardTypeAtomTreeNode]
    case NSPasteboard.Name.general:
      return [NSPasteboardTypeAtomTreeNode, NSPasteboard.PasteboardType.fileURL]
    default:
      return [NSPasteboardTypeAtomTreeNode]
    }
  }
  
  
  public func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions
  {
    return NSPasteboard.WritingOptions.promised
  }
  
  
  
  public func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any?
  {
    switch(type)
    {
    case NSPasteboardTypeAtomTreeNode:
      let binaryEncoder: BinaryEncoder = BinaryEncoder()
      binaryEncoder.encode(self)
      return Data(binaryEncoder.data)
    case NSPasteboard.PasteboardType(rawValue: kPasteboardTypeFilePromiseContent):
      return NSPasteboardTypeAtomTreeNode.rawValue
    case NSPasteboard.PasteboardType.fileURL: // for writing to NSSharingService (email-attachment)
      let pathExtension: String = URL(fileURLWithPath: NSPasteboardTypeAtomTreeNode.rawValue).pathExtension
      let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(self.displayName).appendingPathExtension(pathExtension)
      
      let binaryEncoder: BinaryEncoder = BinaryEncoder()
      binaryEncoder.encode(self)
      let data: Data = Data(binaryEncoder.data)
      
      try! data.write(to: url, options: .atomicWrite)
      return (url as NSPasteboardWriting).pasteboardPropertyList(forType: type)
    default:
      return nil
    }
  }
  
  
  // MARK: -
  // MARK: NSPasteboardReading support
  
  // 1) the pasteboard will try to find a class that can read pasteboard data, sending it an 'readableTypesForPasteboard' message
  // 2) once such a class had been found, it will sent the class an 'init' message
  
  
  public class func readingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.ReadingOptions
  {
    switch(type)
    {
    case NSPasteboard.PasteboardType.fileURL:
      return NSURL.readingOptions(forType: type, pasteboard: pasteboard)
    default:
      return [.asData]
    }
  }
  
  
  public class func readableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType]
  {
    return [NSPasteboardTypeAtomTreeNode]
  }
  
  
  public convenience required init?(pasteboardPropertyList propertyList: Any, ofType type: NSPasteboard.PasteboardType)
  {
    switch(type)
    {
    case NSPasteboardTypeAtomTreeNode:
      guard let data: Data = propertyList as? Data,
            let atom: SKAtomTreeNode = try? BinaryDecoder(data: [UInt8](data)).decode(SKAtomTreeNode.self) else {return nil}
      self.init(name: atom.displayName, representedObject: atom.representedObject, isGroup: atom.isGroup)
      self.isEditable = atom.isEditable
      self.groupKind = atom.groupKind
      self.styleOverride = atom.styleOverride
      self.styleScaleFactor = atom.styleScaleFactor
      self.excludeFromSurface = atom.excludeFromSurface
      self.childNodes = atom.childNodes
      self.filteredAndSortedNodes = atom.filteredAndSortedNodes
      self.matchesFilter = atom.matchesFilter
      for child in self.childNodes
      {
        child.parentNode = self
      }
    case NSPasteboard.PasteboardType.fileURL:
      guard let url: URL = propertyList as? URL,
           let data: Data = try? Data(contentsOf: url),
           let atom: SKAtomTreeNode = try? BinaryDecoder(data: [UInt8](data)).decode(SKAtomTreeNode.self) else {return nil}
      self.init(name: atom.displayName, representedObject: atom.representedObject, isGroup: atom.isGroup)
      self.isEditable = atom.isEditable
      self.groupKind = atom.groupKind
      self.styleOverride = atom.styleOverride
      self.styleScaleFactor = atom.styleScaleFactor
      self.excludeFromSurface = atom.excludeFromSurface
      self.childNodes = atom.childNodes
      self.filteredAndSortedNodes = atom.filteredAndSortedNodes
      self.matchesFilter = atom.matchesFilter
      for child in self.childNodes
      {
        child.parentNode = self
      }
    default:
      return nil
    }
  }
  
  public var areAllAncestorsVisible: Bool
  {
    weak var treeNode: SKAtomTreeNode? = self.parentNode
    while(treeNode?.parentNode != nil)
    {
      if !(treeNode?.representedObject.isVisible ?? true)
      {
        return false
      }
      treeNode = treeNode?.parentNode
    }
    return true
  }
  
  
  
  
  public var path: String
  {
    if (parentNode == nil)
    {
      return "Projects"
    }
    else
    {
      if let parentPath = self.parentNode?.path
      {
        let representedString = self.representedObject.description
        return parentPath + "/" + representedString
      }
      return ""
    }
  }
  
  
  /// Whether the node is a root-node or not
  ///
  /// - returns: true if the node is a root-node, otherwise false
  public func isRootNode() -> Bool
  {
    assert(self.parentNode != nil, "isRootNode: Should not ask information about the hidden root-node")
    
    if (self.parentNode?.parentNode == nil)
    {
      return true
    }
    else
    {
      return false
    }
  }
  
  /// Returns the position of the receiver relative to its root parent.
  ///
  /// Note: the Index path is empty for isolated tree nodes
  ///
  /// - returns: An index path that represents the receiver’s position relative to the tree’s root node.
  public var indexPath: IndexPath
  {
    get
    {
      if let parentNode = parentNode
      {
        let path: IndexPath = parentNode.indexPath
        let index: Int = parentNode.childNodes.firstIndex(of: self)!
        
        if (path.count > 0)
        {
          return path.appending(index)
        }
        else
        {
          return [index]
        }
      }
      else
      {
        return []
      }
    }
  }
  
  public var isLeaf: Bool
  {
    return !self.isGroup
  }
  
  /// Inserts the node into another (parent) node at a specified index
  ///
  /// - parameter inParent: The parent where the node will be inserted into.
  /// - parameter atIndex: The index of insertion
  public func insert(inParent parent: SKAtomTreeNode, atIndex index: Int)
  {
    assert(index<=parent.childNodes.count, "AtomTreeNode insert: \(index) not in range children \(parent.childNodes.count)")
    
    self.parentNode=parent
    parent.childNodes.insert(self, at: index)
    
  }
  
  /// Appends the node into another (parent) node
  ///
  /// - parameter inParent: The parent where the node will be inserted into.
  public func append(inParent parent: SKAtomTreeNode)
  {
    self.parentNode = parent
    parent.childNodes.insert(self, at: parent.childNodes.count)
    
  }
  
  /// Removes the node from its parent
  // Note: this takes 5 seconds for MIL-101 for removing a large set
  public func removeFromParent()
  {
    if let parentNode = parentNode,
      let index: Int = parentNode.childNodes.firstIndex(of: self)
    {
      parentNode.childNodes.remove(at: index)
      self.parentNode = nil
    }
    else
    {
      fatalError("AtomTreeNode removeFromParent: node not present in the children of the parent")
    }
  }
  
  
  
  /// Returns the receiver’s descendent at the specified index path.
  ///
  /// Note: an error occurs if the indexPath is not valid
  ///
  /// - parameter indexPath: An index path specifying a descendent of the receiver.
  /// - returns: The tree node at the specified index path.
  public func descendantNodeAtIndexPath(_ indexPath: IndexPath) -> SKAtomTreeNode?
  {
    let length: Int = indexPath.count
    var node: SKAtomTreeNode = self
    
    for i in 0..<length
    {
      let index: Int = indexPath[i]
      if(index>=node.childNodes.count)
      {
        return nil
      }
      
      node=node.childNodes[index]
    }
    
    return node
  }
  
  public func adjacentIndexPath() -> IndexPath
  {
    if (self.indexPath.isEmpty)
    {
      return [0]
    }
    else
    {
      return self.indexPath.dropLast() + [self.indexPath.last! + 1]
    }
  }
  
  
  public func sortWithSortDescriptors(_ sortDescriptors: [AnyObject], recursively: Bool)
  {
    
  }
  
  public func flattenedNodes() -> [SKAtomTreeNode]
  {
    return [self] + self.descendantNodes()
  }
  
  public func flattenedLeafNodes() -> [SKAtomTreeNode]
  {
    if self.isLeaf
    {
      return [self]
    }
    else
    {
      return self.descendantLeafNodes()
    }
  }
  
  public func flattenedGroupNodes() -> [SKAtomTreeNode]
  {
    if self.isLeaf
    {
      return []
    }
    else
    {
      return [self] + self.descendantGroupNodes()
    }
  }
  
  // includes hiddenRootNode
  public func ancestors() -> [SKAtomTreeNode]
  {
    var parents = [SKAtomTreeNode]()
    
    if let parentNode = parentNode
    {
      parents.append(parentNode)
      parents += parentNode.ancestors()
    }
    
    return parents
  }
  
  
  /// Returns an array of AtomTreeNodes descending from self using recursion.
  public func descendants() -> [SKAtomTreeNode]
  {
    var descendants=[SKAtomTreeNode]()
    
    for  child in self.childNodes
    {
      if (child.isLeaf)
      {
        descendants.append(child)
      }
      else
      {
        descendants+=child.descendants()
      }
    }
    
    return descendants
  }
  
  public func descendantNodes() -> [SKAtomTreeNode]
  {
    var descendants=[SKAtomTreeNode]()
    
    for  child in self.childNodes
    {
      descendants.append(child)
      if (!child.isLeaf)
      {
        descendants += child.descendantNodes()
      }
    }
    
    return descendants
  }
  
  public func descendantLeafNodes() -> [SKAtomTreeNode]
  {
    var descendants=[SKAtomTreeNode]()
    
    for  child in self.childNodes
    {
      if child.isLeaf
      {
        descendants.append(child)
      }
      if (!child.isLeaf)
      {
        descendants += child.descendantLeafNodes()
      }
    }
    
    return descendants
  }
  
  public func descendantGroupNodes() -> [SKAtomTreeNode]
  {
    var descendants=[SKAtomTreeNode]()
    
    for  child in self.childNodes
    {
      if (!child.isLeaf)
      {
        descendants.append(child)
        descendants += child.descendantGroupNodes()
      }
    }
    
    return descendants
  }
  
  public func flattenedObjects() -> [SKAsymmetricAtom]
  {
    return [representedObject] + self.descendantObjects()
  }
  
  
  public func descendantObjects() -> [SKAsymmetricAtom]
  {
    var descendants = [SKAsymmetricAtom]()
    
    for  child in self.childNodes
    {
      descendants.append(child.representedObject)
      if (!child.isLeaf)
      {
        descendants += child.descendantObjects()
      }
    }
    
    return descendants
  }
  
  
  public func isDescendantOfNode(_ parentNode: SKAtomTreeNode) -> Bool
  {
    var treeNode: SKAtomTreeNode? = self
    while(treeNode != nil)
    {
      if (treeNode! == parentNode)
      {
        return true
      }
      else
      {
        treeNode=treeNode?.parentNode
      }
    }
    return false
  }
  
  // MARK: -
  // MARK: Filtering support
  
  public func updateFilteredChildren(_ predicate: (SKAtomTreeNode) -> Bool)
  {
    for node in self.childNodes
    {
      node.matchesFilter = true
      node.matchesFilter = predicate(node)
    }
    
    self.filteredAndSortedNodes = self.childNodes.filter{$0.matchesFilter}
    
    // if we have filtered nodes, then all parents of this node needs to be included
    if (self.filteredAndSortedNodes.count > 0)
    {
      self.matchesFilter = true
    }
  }
  
  public func updateFilteredChildrenRecursively(_ predicate: (SKAtomTreeNode) -> Bool, ancestorMatched: Bool = false)
  {
    let selfMatches: Bool = ancestorMatched || predicate(self)
    self.matchesFilter = selfMatches
    
    for node in childNodes
    {
      node.updateFilteredChildrenRecursively(predicate, ancestorMatched: selfMatches)
    }
    
    // if we have filtered nodes, then all parents of this node needs to be included
    if (self.matchesFilter)
    {
      if let parentNode = parentNode
      {
        parentNode.matchesFilter = true
      }
    }
    
    filteredAndSortedNodes = childNodes.filter{$0.matchesFilter}
    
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
  
  /// Computes live atom/copy counts, Hill formula, molecular weight, and net charge for all leaf atoms under this node.
  public func computeGroupSummary() -> SKAtomGroupSummary
  {
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    var asymmetricCount: Int = 0
    var copyCount: Int = 0
    var elementCounts: [Int: Int] = [:]
    var totalMass: Double = 0.0
    var totalCharge: Double = 0.0
    
    func accumulate(_ node: SKAtomTreeNode)
    {
      if node.isGroup
      {
        for child in node.childNodes
        {
          accumulate(child)
        }
      }
      else
      {
        let atom: SKAsymmetricAtom = node.representedObject
        asymmetricCount += 1
        let copies: Int = max(1, atom.copies.reduce(0) { $0 + ($1.type == .copy ? 1 : 0) })
        copyCount += copies
        let elementId: Int = atom.elementIdentifier
        if elementId > 0 && elementId < elements.count
        {
          elementCounts[elementId, default: 0] += copies
          totalMass += elements[elementId].mass * Double(copies)
        }
        totalCharge += atom.charge * Double(copies)
      }
    }
    
    accumulate(self)
    let formulas = SKAtomGroupSummary.hillFormula(for: elementCounts)
    return SKAtomGroupSummary(asymmetricAtomCount: asymmetricCount,
                              totalCopyCount: copyCount,
                              distinctElementCount: elementCounts.count,
                              hillFormulaPlain: formulas.plain,
                              hillFormulaSubscript: formulas.subscripted,
                              molecularWeight: totalMass,
                              netCharge: totalCharge)
  }
  
  // MARK: -
  // MARK: Binary Encodable support
  
  public func binaryEncode(to encoder: BinaryEncoder)
  {
    encoder.encode(SKAtomTreeNode.classVersionNumber)
    
    encoder.encode(self.displayName)
    encoder.encode(self.isGroup)
    encoder.encode(self.isEditable)
    encoder.encode(self.groupKind.rawValue)
    encoder.encode(self.styleOverride.rawValue)
    encoder.encode(self.styleScaleFactor)
    encoder.encode(self.excludeFromSurface)
    
    encoder.encode(self.representedObject)
    encoder.encode(self.childNodes)
  }
  
  // MARK: -
  // MARK: Binary Decodable support
  
  /// Archives written before the kind was stored name their groups by convention.
  private static func groupKindFromLegacyName(_ displayName: String) -> SKAtomTreeGroupKind
  {
    if displayName.hasPrefix("Chain") {return .chain}
    if displayName.hasPrefix("Alpha-helix") ||
       displayName.hasPrefix("Beta-sheet") ||
       displayName.hasPrefix("Coil") {return .secondaryStructureSegment}
    if displayName.hasPrefix("DNA helix") {return .dnaHelix}
    if displayName.hasPrefix("Polymer chain") {return .polymerChain}
    if displayName == "HETATM" {return .hetatm}
    if displayName == "Other nucleotides" {return .otherNucleotides}
    if displayName == "Other" {return .other}
    return .custom
  }
  
  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    if readVersionNumber > SKAtomTreeNode.classVersionNumber
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    self.displayName = try decoder.decode(String.self)
    self.isGroup = try decoder.decode(Bool.self)
    self.isEditable = try decoder.decode(Bool.self)
    
    if readVersionNumber >= 2
    {
      let rawKind: Int = try decoder.decode(Int.self)
      let decodedKind: SKAtomTreeGroupKind = SKAtomTreeGroupKind(rawValue: rawKind) ?? (self.isGroup ? .custom : .none)
      self.groupKind = decodedKind
      self.isGroup = decodedKind != .none
    }
    else
    {
      let decodedKind: SKAtomTreeGroupKind = self.isGroup ? Self.groupKindFromLegacyName(self.displayName) : .none
      self.groupKind = decodedKind
      self.isGroup = decodedKind != .none
    }
    
    if readVersionNumber >= 3
    {
      let rawStyle: Int = try decoder.decode(Int.self)
      self.styleOverride = SKAtomGroupStyleOverride(rawValue: rawStyle) ?? .inherit
      self.styleScaleFactor = try decoder.decode(Double.self)
    }
    
    if readVersionNumber >= 4
    {
      self.excludeFromSurface = try decoder.decode(Bool.self)
    }
    
    self.representedObject = try decoder.decode(SKAsymmetricAtom.self)
    self.childNodes = try decoder.decode([SKAtomTreeNode].self)
    
    super.init()
    
    // let the children now point to 'self' as the parent
    for child in childNodes
    {
      child.parentNode = self
    }
    
    // A residue was named after itself rather than after what it is, so it is known only from
    // what holds it. The children are read before their parent, which is where that becomes answerable.
    if readVersionNumber < 2 &&
       (groupKind == .secondaryStructureSegment ||
        groupKind == .hetatm ||
        groupKind == .dnaHelix ||
        groupKind == .polymerChain ||
        groupKind == .otherNucleotides)
    {
      for child in childNodes where child.groupKind == .custom
      {
        child.groupKind = .residue
      }
    }
  }
  
}
