/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Sofia Calero, Thijs J.H. Vlugt.

 D.Dubbeldam@uva.nl            http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 scaldia@upo.es                http://www.upo.es/raspa/sofiacalero.php
 t.j.h.vlugt@tudelft.nl        http://homepage.tudelft.nl/v9k6y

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

import Cocoa
import iRASPAKit
import SymmetryKit
import RenderKit

// The strip lays a structure out as a row of cells, with lanes under the cells:
//   Ribbon: is the piece of ribbon of the cell shown, with under it the user-set color of that piece of ribbon
//   Atoms:  are the atoms of the cell shown, with under it the user-set color of those atoms
// A protein (or DNA) has one cell per residue, its one-letter sequence. Any other structure has one cell per atom, labeled
// with its element and in the order of the atom list, and has no ribbon lanes; the band above the cells shows the groups
// of the atom list.
// The cells select (two-way linked with the 3D view and the atom list), the lanes are painted by dragging.
// The lanes read and write the same flags as the rows of the atom list; a group that is switched off there still gates
// everything under it, which the strip shows by dimming the lanes.

enum SequenceStripLane: Int
{
  case ribbon = 0
  case ribbonColor = 1
  case atoms = 2
  case atomColor = 3

  var isColorLane: Bool {return self == .ribbonColor || self == .atomColor}
  static let all: [SequenceStripLane] = [.ribbon, .ribbonColor, .atoms, .atomColor]
}

/// What the cells of the strip are
enum SequenceStripContent
{
  case polymer   // the residues of a protein or DNA
  case atoms     // the atoms of any other structure

  var lanes: [SequenceStripLane]
  {
    return self == .polymer ? SequenceStripLane.all : [.atoms, .atomColor]
  }
}

enum SequenceStripSecondaryStructure
{
  case helix
  case sheet
  case coil
  case nucleotide
  case group     // atoms: the group of the atom list that the atoms are in
  case none      // atoms: not in a group
}

struct SequenceStripResidue
{
  let node: SKAtomTreeNode
  let letter: String
  let name: String
  let chainLabel: String
  let chainIndex: Int
  let segmentIndex: Int
  let secondaryStructure: SequenceStripSecondaryStructure
}

/// The cells of a structure: the residues of its polymer chains in sequence order, or else its atoms in the order of the atom list.
enum SequenceStripModel
{
  /// A structure with more atoms than this gets no strip of atoms: it is worked on in the atom list
  static let maximumNumberOfAtomCells: Int = 20000

  static func cells(of controller: SKAtomTreeController) -> (content: SequenceStripContent, cells: [SequenceStripResidue])
  {
    let residues: [SequenceStripResidue] = residues(of: controller)
    if !residues.isEmpty
    {
      return (.polymer, residues)
    }
    return (.atoms, atoms(of: controller))
  }

  /// One cell per atom; consecutive atoms of the same group of the atom list share a band above the cells
  static func atoms(of controller: SKAtomTreeController) -> [SequenceStripResidue]
  {
    let leafNodes: [SKAtomTreeNode] = controller.flattenedLeafNodes()
    guard leafNodes.count <= maximumNumberOfAtomCells else {return []}

    var cells: [SequenceStripResidue] = []
    cells.reserveCapacity(leafNodes.count)
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    var segmentIndex: Int = -1
    var currentGroup: SKAtomTreeNode? = nil
    for leafNode in leafNodes
    {
      let group: SKAtomTreeNode? = leafNode.isRootNode() ? nil : leafNode.parentNode
      if segmentIndex < 0 || group !== currentGroup
      {
        currentGroup = group
        segmentIndex += 1
      }
      let atom: SKAsymmetricAtom = leafNode.representedObject
      let symbol: String = (atom.elementIdentifier >= 0 && atom.elementIdentifier < elements.count) ? elements[atom.elementIdentifier].chemicalSymbol : "?"
      let name: String = group.map{"\($0.displayName) › \(atom.displayName)"} ?? atom.displayName
      cells.append(SequenceStripResidue(node: leafNode, letter: symbol, name: name, chainLabel: "", chainIndex: 0,
                                        segmentIndex: segmentIndex, secondaryStructure: group == nil ? .none : .group))
    }
    return cells
  }

  private static let aminoAcidLetters: [String: String] = [
    "ALA": "A", "ARG": "R", "ASN": "N", "ASP": "D", "CYS": "C", "GLN": "Q", "GLU": "E", "GLY": "G", "HIS": "H", "ILE": "I",
    "LEU": "L", "LYS": "K", "MET": "M", "PHE": "F", "PRO": "P", "SER": "S", "THR": "T", "TRP": "W", "TYR": "Y", "VAL": "V",
    "SEC": "U", "PYL": "O", "MSE": "M", "HID": "H", "HIE": "H", "HIP": "H", "CYX": "C", "ASX": "B", "GLX": "Z"]
  private static let nucleotideLetters: [String: String] = [
    "DA": "A", "DT": "T", "DG": "G", "DC": "C", "DU": "U", "A": "A", "T": "T", "G": "G", "C": "C", "U": "U",
    "ADE": "A", "THY": "T", "GUA": "G", "CYT": "C", "URA": "U"]

  static func residues(of controller: SKAtomTreeController) -> [SequenceStripResidue]
  {
    var residues: [SequenceStripResidue] = []
    var chainIndex: Int = 0
    var segmentIndex: Int = 0

    func appendSegment(_ segmentNode: SKAtomTreeNode, chainLabel: String)
    {
      let isNucleotideStrand: Bool = ProteinRibbonSegmentSupport.isDNAHelixGroupNode(segmentNode)
      let secondaryStructure: SequenceStripSecondaryStructure
      if isNucleotideStrand
      {
        secondaryStructure = .nucleotide
      }
      else if segmentNode.displayName.hasPrefix("Alpha-helix")
      {
        secondaryStructure = .helix
      }
      else if segmentNode.displayName.hasPrefix("Beta-sheet")
      {
        secondaryStructure = .sheet
      }
      else
      {
        secondaryStructure = .coil
      }

      for residueNode in segmentNode.childNodes where ProteinRibbonSegmentSupport.isResidueGroupNode(residueNode)
      {
        let residueName: String = (residueNode.descendantLeafNodes().first?.representedObject.residueName ?? "").trimmingCharacters(in: .whitespaces).uppercased()
        let letter: String = (isNucleotideStrand ? nucleotideLetters[residueName] : aminoAcidLetters[residueName]) ?? nucleotideLetters[residueName] ?? "X"
        residues.append(SequenceStripResidue(node: residueNode, letter: letter, name: residueNode.displayName, chainLabel: chainLabel,
                                             chainIndex: chainIndex, segmentIndex: segmentIndex, secondaryStructure: secondaryStructure))
      }
      segmentIndex += 1
    }

    func isSegment(_ node: SKAtomTreeNode) -> Bool
    {
      return ProteinRibbonSegmentSupport.isSecondaryStructureSegmentNode(node) || ProteinRibbonSegmentSupport.isDNAHelixGroupNode(node)
    }

    var looseSegmentsOpen: Bool = false
    for rootNode in controller.rootNodes where rootNode.isGroup
    {
      if ProteinRibbonSegmentSupport.isChainGroupNode(rootNode)
      {
        if looseSegmentsOpen
        {
          chainIndex += 1
          looseSegmentsOpen = false
        }
        let count: Int = residues.count
        let label: String = rootNode.displayName.hasPrefix("Chain ") ? String(rootNode.displayName.dropFirst(6)) : ""
        for childNode in rootNode.childNodes where isSegment(childNode)
        {
          appendSegment(childNode, chainLabel: label)
        }
        if residues.count > count
        {
          chainIndex += 1
        }
      }
      else if isSegment(rootNode)
      {
        // a structure with a single chain has no chain level
        appendSegment(rootNode, chainLabel: "")
        looseSegmentsOpen = true
      }
    }
    return residues
  }
}

protocol SequenceStripViewDelegate: AnyObject
{
  /// The user selected these cells (an empty set clears the selection)
  func sequenceStrip(_ strip: SequenceStripView, select nodes: Set<SKAtomTreeNode>)
  /// A lane was painted over these residues; called repeatedly during the drag
  func sequenceStrip(_ strip: SequenceStripView, paint lane: SequenceStripLane, nodes: [SKAtomTreeNode], on: Bool)
  /// The drag over a lane ended
  func sequenceStripDidEndPainting(_ strip: SequenceStripView)
  /// A color lane (.ribbonColor or .atomColor) was clicked for these residues
  func sequenceStrip(_ strip: SequenceStripView, pickColor lane: SequenceStripLane, for nodes: [SKAtomTreeNode])
  /// The user-set color (.ribbonColor or .atomColor) of these residues is to be removed
  func sequenceStrip(_ strip: SequenceStripView, resetColor lane: SequenceStripLane, for nodes: [SKAtomTreeNode])
  /// Whether the atoms of the structure can be sorted into the building blocks of a framework
  func sequenceStripCanAssignBuildingBlocks(_ strip: SequenceStripView) -> Bool
  /// The atoms are to be sorted (again) into metal nodes, linkers, coordinated groups and guests
  func sequenceStripAssignBuildingBlocks(_ strip: SequenceStripView)
  /// The pointer is over this residue (nil: over none)
  func sequenceStrip(_ strip: SequenceStripView, hover residue: SequenceStripResidue?)
}

final class SequenceStripView: NSView
{
  static let residueCellWidth: CGFloat = 11.0
  // an element symbol has up to two letters
  static let atomCellWidth: CGFloat = 16.0
  static let chainHeaderWidth: CGFloat = 22.0
  static let structureRowY: CGFloat = 3.0
  static let structureRowHeight: CGFloat = 10.0
  static let letterRowY: CGFloat = 15.0
  static let letterRowHeight: CGFloat = 14.0
  static let laneY: CGFloat = 32.0
  // every lane is tall enough to carry its own label on the left
  static let laneHeight: CGFloat = 10.0
  static let colorLaneHeight: CGFloat = 8.0
  static let laneSpacing: CGFloat = 2.0
  static let groupSpacing: CGFloat = 4.0

  static func contentHeight(_ content: SequenceStripContent) -> CGFloat
  {
    return laneRect(.atomColor, content: content).y + colorLaneHeight + 4.0
  }

  // a color lane sits directly under the lane it belongs to; without ribbon lanes the atom lanes take their place
  static func laneRect(_ lane: SequenceStripLane, content: SequenceStripContent) -> (y: CGFloat, height: CGFloat)
  {
    let groupHeight: CGFloat = laneHeight + laneSpacing + colorLaneHeight + groupSpacing
    let atomsY: CGFloat = laneY + (content == .polymer ? groupHeight : 0.0)
    switch lane
    {
    case .ribbon: return (laneY, laneHeight)
    case .ribbonColor: return (laneY + laneHeight + laneSpacing, colorLaneHeight)
    case .atoms: return (atomsY, laneHeight)
    case .atomColor: return (atomsY + laneHeight + laneSpacing, colorLaneHeight)
    }
  }

  weak var delegate: SequenceStripViewDelegate?
  var isEnabled: Bool = true

  private(set) var residues: [SequenceStripResidue] = []
  private(set) var content: SequenceStripContent = .polymer
  private var cellWidth: CGFloat = SequenceStripView.residueCellWidth
  private var cellX: [CGFloat] = []
  private var selectedNodes: Set<SKAtomTreeNode> = []

  private enum DragMode
  {
    case none
    case select(anchor: Int, base: Set<SKAtomTreeNode>, toggling: Bool)
    case paint(lane: SequenceStripLane, anchor: Int, on: Bool, original: [Bool])
  }
  private var dragMode: DragMode = .none
  private var liveSelection: Set<SKAtomTreeNode>? = nil
  private var selectionAnchor: Int? = nil
  private var hoverIndex: Int? = nil
  private var hoverTrackingArea: NSTrackingArea? = nil

  var isDragging: Bool
  {
    if case .none = dragMode {return false}
    return true
  }

  override var isFlipped: Bool {return true}
  override var acceptsFirstResponder: Bool {return false}
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {return true}

  // MARK: Data
  // =====================================================================

  func setResidues(_ newResidues: [SequenceStripResidue], content newContent: SequenceStripContent, selectedNodes newSelection: Set<SKAtomTreeNode>)
  {
    residues = newResidues
    content = newContent
    cellWidth = content == .polymer ? SequenceStripView.residueCellWidth : SequenceStripView.atomCellWidth
    selectedNodes = newSelection

    cellX = []
    cellX.reserveCapacity(residues.count)
    var x: CGFloat = 4.0
    var chainIndex: Int = -1
    for residue in residues
    {
      if content == .polymer && residue.chainIndex != chainIndex
      {
        chainIndex = residue.chainIndex
        x += SequenceStripView.chainHeaderWidth
      }
      cellX.append(x)
      x += cellWidth
    }

    if let anchor: Int = selectionAnchor, anchor >= residues.count
    {
      selectionAnchor = nil
    }
    self.setFrameSize(NSSize(width: x + 6.0, height: SequenceStripView.contentHeight(content)))
    self.needsDisplay = true
  }

  func setSelectedNodes(_ newSelection: Set<SKAtomTreeNode>)
  {
    selectedNodes = newSelection
    self.needsDisplay = true
  }

  /// 2: the cell (or a group it is in) is selected, 1: some of its atoms are, 0: nothing of it is
  private func selectionState(of residue: SequenceStripResidue, in selection: Set<SKAtomTreeNode>) -> Int
  {
    if selection.isEmpty {return 0}
    var node: SKAtomTreeNode? = residue.node
    while let current: SKAtomTreeNode = node, current.parentNode != nil
    {
      if selection.contains(current) {return 2}
      node = current.parentNode
    }
    for leaf in residue.node.childNodes where selection.contains(leaf)
    {
      return 1
    }
    return 0
  }

  func firstSelectedResidueRect() -> NSRect?
  {
    for (index, residue) in residues.enumerated() where selectionState(of: residue, in: selectedNodes) > 0
    {
      return NSRect(x: cellX[index] - 3.0 * cellWidth, y: 0.0, width: 7.0 * cellWidth, height: SequenceStripView.contentHeight(content))
    }
    return nil
  }

  // MARK: Residue state
  // =====================================================================

  private func isGatedOff(_ residue: SequenceStripResidue) -> Bool
  {
    return !residue.node.areAllAncestorsVisible
  }

  private func isOn(_ lane: SequenceStripLane, _ residue: SequenceStripResidue) -> Bool
  {
    switch lane
    {
    case .ribbon:
      return residue.node.representedObject.isVisible
    case .atoms:
      if residue.node.isLeaf
      {
        return residue.node.representedObject.isVisible
      }
      return ProteinRibbonSegmentSupport.groupAtomsVisibilityState(residue.node) == true
    case .ribbonColor, .atomColor:
      return residueColor(lane, residue) != nil
    }
  }

  private func residueColor(_ lane: SequenceStripLane, _ residue: SequenceStripResidue) -> NSColor?
  {
    if lane == .ribbonColor
    {
      // the ribbon color of a residue is kept on its group node
      return residue.node.representedObject.colorOverride
    }
    if residue.node.isLeaf
    {
      return residue.node.representedObject.colorOverride
    }
    for leaf in residue.node.childNodes
    {
      if let color: NSColor = leaf.representedObject.colorOverride
      {
        return color
      }
    }
    return nil
  }

  // MARK: Drawing
  // =====================================================================

  override func draw(_ dirtyRect: NSRect)
  {
    guard !residues.isEmpty else {return}

    let firstIndex: Int = max(0, index(atX: dirtyRect.minX, clamped: true) - 1)
    let lastIndex: Int = min(residues.count - 1, index(atX: dirtyRect.maxX, clamped: true) + 1)
    guard firstIndex <= lastIndex else {return}

    let selection: Set<SKAtomTreeNode> = liveSelection ?? selectedNodes
    let letterFont: NSFont = NSFont.monospacedSystemFont(ofSize: 10.0, weight: .regular)
    let paragraphStyle: NSMutableParagraphStyle = NSMutableParagraphStyle()
    paragraphStyle.alignment = .center

    // chain labels
    var chainIndex: Int = firstIndex > 0 ? residues[firstIndex - 1].chainIndex : -1
    for index in firstIndex...lastIndex where content == .polymer && residues[index].chainIndex != chainIndex
    {
      chainIndex = residues[index].chainIndex
      let label: String = residues[index].chainLabel.isEmpty ? "•" : residues[index].chainLabel
      let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 11.0), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraphStyle]
      NSString(string: label).draw(in: NSRect(x: cellX[index] - SequenceStripView.chainHeaderWidth, y: SequenceStripView.letterRowY - 1.0, width: SequenceStripView.chainHeaderWidth, height: SequenceStripView.letterRowHeight + 2.0), withAttributes: attributes)
    }

    // secondary structure (or the group of the atom list): one shape per run of cells of the same segment
    var runStart: Int = firstIndex
    while runStart > 0 && residues[runStart - 1].segmentIndex == residues[firstIndex].segmentIndex
    {
      runStart -= 1
    }
    while runStart <= lastIndex
    {
      var runEnd: Int = runStart
      while runEnd + 1 < residues.count && residues[runEnd + 1].segmentIndex == residues[runStart].segmentIndex
      {
        runEnd += 1
      }
      drawSecondaryStructure(residues[runStart].secondaryStructure, from: cellX[runStart], to: cellX[runEnd] + cellWidth)
      if residues[runStart].secondaryStructure == .group, let groupName: String = residues[runStart].node.parentNode?.displayName
      {
        // the name of the group, as far as it fits over its cells
        let nameRect: NSRect = NSRect(x: cellX[runStart] + 4.0, y: SequenceStripView.structureRowY - 1.0, width: cellX[runEnd] + cellWidth - cellX[runStart] - 8.0, height: SequenceStripView.structureRowHeight + 2.0)
        let nameStyle: NSMutableParagraphStyle = NSMutableParagraphStyle()
        nameStyle.lineBreakMode = .byTruncatingTail
        NSString(string: groupName).draw(in: nameRect, withAttributes: [.font: NSFont.systemFont(ofSize: 8.0), .foregroundColor: NSColor.labelColor, .paragraphStyle: nameStyle])
      }
      runStart = runEnd + 1
    }

    for index in firstIndex...lastIndex
    {
      let residue: SequenceStripResidue = residues[index]
      let x: CGFloat = cellX[index]
      let gatedOff: Bool = isGatedOff(residue)

      // letter, with the selection behind it
      let letterRect: NSRect = NSRect(x: x, y: SequenceStripView.letterRowY, width: cellWidth, height: SequenceStripView.letterRowHeight)
      let state: Int = selectionState(of: residue, in: selection)
      if state > 0
      {
        NSColor.selectedContentBackgroundColor.withAlphaComponent(state == 2 ? 1.0 : 0.35).setFill()
        letterRect.fill()
      }
      else if index == hoverIndex
      {
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        letterRect.fill()
      }
      let letterColor: NSColor = state == 2 ? NSColor.alternateSelectedControlTextColor : (gatedOff ? NSColor.tertiaryLabelColor : NSColor.labelColor)
      NSString(string: residue.letter).draw(in: letterRect.offsetBy(dx: 0.0, dy: 0.5), withAttributes: [.font: letterFont, .foregroundColor: letterColor, .paragraphStyle: paragraphStyle])

      // lanes
      let alpha: CGFloat = gatedOff ? 0.25 : 1.0
      for lane in content.lanes where !lane.isColorLane
      {
        let laneRect: (y: CGFloat, height: CGFloat) = SequenceStripView.laneRect(lane, content: content)
        let cellRect: NSRect = NSRect(x: x, y: laneRect.y, width: cellWidth, height: laneRect.height)
        NSColor.labelColor.withAlphaComponent(0.08).setFill()
        cellRect.insetBy(dx: 0.0, dy: 2.5).fill()

        var isFilled: Bool = isOn(lane, residue)
        var isPartial: Bool = false
        if lane == .atoms && !isFilled && ProteinRibbonSegmentSupport.groupAtomsVisibilityState(residue.node) == nil
        {
          isFilled = true
          isPartial = true
        }
        if isFilled
        {
          (lane == .ribbon ? NSColor.systemTeal : NSColor.systemOrange).withAlphaComponent(alpha).setFill()
          (isPartial ? cellRect.insetBy(dx: 0.0, dy: 2.0) : cellRect).fill()
        }
      }

      for lane in content.lanes where lane.isColorLane
      {
        let colorLane: (y: CGFloat, height: CGFloat) = SequenceStripView.laneRect(lane, content: content)
        let colorRect: NSRect = NSRect(x: x, y: colorLane.y, width: cellWidth, height: colorLane.height)
        if let color: NSColor = residueColor(lane, residue)
        {
          color.withAlphaComponent(alpha).setFill()
          colorRect.fill()
        }
        else
        {
          NSColor.labelColor.withAlphaComponent(0.08).setFill()
          colorRect.insetBy(dx: 0.0, dy: 2.0).fill()
        }
      }
    }
  }

  private func drawSecondaryStructure(_ secondaryStructure: SequenceStripSecondaryStructure, from x0: CGFloat, to x1: CGFloat)
  {
    let y: CGFloat = SequenceStripView.structureRowY
    let height: CGFloat = SequenceStripView.structureRowHeight
    let middle: CGFloat = y + 0.5 * height

    switch secondaryStructure
    {
    case .helix:
      NSColor.systemRed.withAlphaComponent(0.8).setFill()
      NSBezierPath(roundedRect: NSRect(x: x0 + 1.0, y: y + 1.0, width: max(2.0, x1 - x0 - 2.0), height: height - 2.0), xRadius: 4.0, yRadius: 4.0).fill()
    case .sheet:
      let head: CGFloat = min(8.0, 0.5 * (x1 - x0))
      let arrow: NSBezierPath = NSBezierPath()
      arrow.move(to: NSPoint(x: x0 + 1.0, y: y + 3.0))
      arrow.line(to: NSPoint(x: x1 - head, y: y + 3.0))
      arrow.line(to: NSPoint(x: x1 - head, y: y))
      arrow.line(to: NSPoint(x: x1 - 1.0, y: middle))
      arrow.line(to: NSPoint(x: x1 - head, y: y + height))
      arrow.line(to: NSPoint(x: x1 - head, y: y + height - 3.0))
      arrow.line(to: NSPoint(x: x0 + 1.0, y: y + height - 3.0))
      arrow.close()
      NSColor.systemBlue.withAlphaComponent(0.8).setFill()
      arrow.fill()
    case .coil:
      NSColor.secondaryLabelColor.setFill()
      NSRect(x: x0, y: middle - 0.5, width: x1 - x0, height: 1.0).fill()
    case .nucleotide:
      NSColor.systemPurple.withAlphaComponent(0.7).setFill()
      NSRect(x: x0 + 1.0, y: middle - 1.5, width: max(2.0, x1 - x0 - 2.0), height: 3.0).fill()
    case .group:
      // a plate that carries the name of the group
      NSColor.labelColor.withAlphaComponent(0.12).setFill()
      NSBezierPath(roundedRect: NSRect(x: x0 + 1.0, y: y, width: max(2.0, x1 - x0 - 2.0), height: height), xRadius: 3.0, yRadius: 3.0).fill()
    case .none:
      break
    }
  }

  // MARK: Hit testing
  // =====================================================================

  private enum Row
  {
    case structure
    case letters
    case lane(SequenceStripLane)
  }

  private func row(atY y: CGFloat) -> Row
  {
    if y < SequenceStripView.letterRowY
    {
      return .structure
    }
    if y < SequenceStripView.laneY - 1.0
    {
      return .letters
    }
    // the lane whose band (up to the start of the next lane) contains y
    var hitLane: SequenceStripLane = content.lanes[0]
    for lane in content.lanes where y >= SequenceStripView.laneRect(lane, content: content).y - 0.5
    {
      hitLane = lane
    }
    return .lane(hitLane)
  }

  /// The cell at x; 'clamped' returns the nearest cell when x is between chains or outside the sequence
  private func index(atX x: CGFloat, clamped: Bool) -> Int
  {
    guard !cellX.isEmpty else {return -1}

    // last cell starting at or before x
    var low: Int = 0
    var high: Int = cellX.count - 1
    while low < high
    {
      let middle: Int = (low + high + 1) / 2
      if cellX[middle] <= x
      {
        low = middle
      }
      else
      {
        high = middle - 1
      }
    }
    if clamped
    {
      return low
    }
    return (x >= cellX[low] && x < cellX[low] + cellWidth) ? low : -1
  }

  private func segmentRange(containing index: Int) -> ClosedRange<Int>
  {
    var first: Int = index
    var last: Int = index
    while first > 0 && residues[first - 1].segmentIndex == residues[index].segmentIndex {first -= 1}
    while last + 1 < residues.count && residues[last + 1].segmentIndex == residues[index].segmentIndex {last += 1}
    return first...last
  }

  // MARK: Mouse
  // =====================================================================

  override func mouseDown(with event: NSEvent)
  {
    guard isEnabled, !residues.isEmpty else {return}

    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let hitIndex: Int = index(atX: point.x, clamped: false)
    let toggling: Bool = event.modifierFlags.contains(.command)
    let extending: Bool = event.modifierFlags.contains(.shift)

    switch row(atY: point.y)
    {
    case .structure:
      guard hitIndex >= 0 else
      {
        beginSelection(anchor: nil, toggling: toggling)
        return
      }
      // atoms that are not in a group have no band to click on
      guard residues[hitIndex].secondaryStructure != .none else {return}
      let range: ClosedRange<Int> = segmentRange(containing: hitIndex)
      let nodes: Set<SKAtomTreeNode> = Set(residues[range].map{$0.node})
      let base: Set<SKAtomTreeNode> = (toggling || extending) ? selectedNodes : []
      selectionAnchor = range.lowerBound
      delegate?.sequenceStrip(self, select: (toggling && nodes.isSubset(of: base)) ? base.subtracting(nodes) : base.union(nodes))

    case .letters:
      guard hitIndex >= 0 else
      {
        beginSelection(anchor: nil, toggling: toggling)
        return
      }
      if extending, let anchor: Int = selectionAnchor
      {
        dragMode = .select(anchor: anchor, base: [], toggling: false)
      }
      else
      {
        selectionAnchor = hitIndex
        dragMode = .select(anchor: hitIndex, base: toggling ? selectedNodes : [], toggling: toggling)
      }
      updateSelectionDrag(to: hitIndex)

    case .lane(let lane):
      guard hitIndex >= 0 else {return}
      if lane.isColorLane
      {
        delegate?.sequenceStrip(self, pickColor: lane, for: colorTargets(at: hitIndex))
        return
      }
      // the first cell decides whether the drag switches on or off
      let on: Bool = !isOn(lane, residues[hitIndex])
      dragMode = .paint(lane: lane, anchor: hitIndex, on: on, original: residues.map{isOn(lane, $0)})
      updatePaintDrag(to: hitIndex)
    }
  }

  /// A click on a selected cell addresses the selected cells, otherwise only the clicked one
  private func colorTargets(at index: Int) -> [SKAtomTreeNode]
  {
    let nodes: [SKAtomTreeNode] = residues.filter{selectionState(of: $0, in: selectedNodes) == 2}.map{$0.node}
    return nodes.contains(residues[index].node) ? nodes : [residues[index].node]
  }

  private var menuTargets: [SKAtomTreeNode] = []

  // right-click: set or remove the color of the cell under the pointer (or of the selection it is part of)
  override func menu(for event: NSEvent) -> NSMenu?
  {
    guard isEnabled else {return nil}
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let hitIndex: Int = index(atX: point.x, clamped: false)

    menuTargets = hitIndex >= 0 ? colorTargets(at: hitIndex) : []
    let targetResidues: [SequenceStripResidue] = residues.filter{menuTargets.contains($0.node)}

    let menu: NSMenu = NSMenu()
    menu.autoenablesItems = false
    let entries: [(title: String, lane: SequenceStripLane, isReset: Bool)] = [
      (NSLocalizedString("Set Ribbon Color…", comment: ""), .ribbonColor, false),
      (NSLocalizedString("Reset Ribbon Color", comment: ""), .ribbonColor, true),
      (NSLocalizedString("Set Atom Color…", comment: ""), .atomColor, false),
      (NSLocalizedString("Reset Atom Color", comment: ""), .atomColor, true)]
    for entry in entries where hitIndex >= 0 && content.lanes.contains(entry.lane)
    {
      if entry.lane == .atomColor && !entry.isReset && !menu.items.isEmpty
      {
        menu.addItem(NSMenuItem.separator())
      }
      let item: NSMenuItem = NSMenuItem(title: entry.title, action: entry.isReset ? #selector(resetColorFromMenu(_:)) : #selector(setColorFromMenu(_:)), keyEquivalent: "")
      item.target = self
      item.tag = entry.lane.rawValue
      item.isEnabled = !entry.isReset || targetResidues.contains(where: {residueColor(entry.lane, $0) != nil})
      menu.addItem(item)
    }

    // a framework: sort the atoms (again) into its metal nodes and linkers, after edits or for an older document
    if content == .atoms && delegate?.sequenceStripCanAssignBuildingBlocks(self) == true
    {
      if !menu.items.isEmpty
      {
        menu.addItem(NSMenuItem.separator())
      }
      let item: NSMenuItem = NSMenuItem(title: NSLocalizedString("Assign Building Blocks", comment: ""), action: #selector(assignBuildingBlocksFromMenu(_:)), keyEquivalent: "")
      item.target = self
      menu.addItem(item)
    }
    return menu.items.isEmpty ? nil : menu
  }

  @objc private func assignBuildingBlocksFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripAssignBuildingBlocks(self)
  }

  @objc private func setColorFromMenu(_ sender: NSMenuItem)
  {
    guard let lane: SequenceStripLane = SequenceStripLane(rawValue: sender.tag) else {return}
    delegate?.sequenceStrip(self, pickColor: lane, for: menuTargets)
  }

  @objc private func resetColorFromMenu(_ sender: NSMenuItem)
  {
    guard let lane: SequenceStripLane = SequenceStripLane(rawValue: sender.tag) else {return}
    delegate?.sequenceStrip(self, resetColor: lane, for: menuTargets)
  }

  private func beginSelection(anchor: Int?, toggling: Bool)
  {
    // a click beside the sequence clears the selection
    if !toggling && !selectedNodes.isEmpty
    {
      selectionAnchor = nil
      delegate?.sequenceStrip(self, select: [])
    }
  }

  override func mouseDragged(with event: NSEvent)
  {
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let hitIndex: Int = index(atX: point.x, clamped: true)
    guard hitIndex >= 0 else {return}

    switch dragMode
    {
    case .none:
      return
    case .select:
      updateSelectionDrag(to: hitIndex)
    case .paint:
      updatePaintDrag(to: hitIndex)
    }
    self.autoscroll(with: event)
  }

  override func mouseUp(with event: NSEvent)
  {
    switch dragMode
    {
    case .none:
      break
    case .select:
      let selection: Set<SKAtomTreeNode> = liveSelection ?? selectedNodes
      dragMode = .none
      liveSelection = nil
      if selection != selectedNodes
      {
        delegate?.sequenceStrip(self, select: selection)
      }
      self.needsDisplay = true
    case .paint:
      dragMode = .none
      delegate?.sequenceStripDidEndPainting(self)
    }
  }

  private func updateSelectionDrag(to index: Int)
  {
    guard case .select(let anchor, let base, let toggling) = dragMode else {return}
    let nodes: Set<SKAtomTreeNode> = Set(residues[min(anchor, index)...max(anchor, index)].map{$0.node})
    if toggling && anchor == index && base.contains(residues[index].node)
    {
      liveSelection = base.subtracting(nodes)
    }
    else
    {
      liveSelection = base.union(nodes)
    }
    self.needsDisplay = true
  }

  private func updatePaintDrag(to index: Int)
  {
    guard case .paint(let lane, let anchor, let on, let original) = dragMode else {return}
    let range: ClosedRange<Int> = min(anchor, index)...max(anchor, index)

    // cells the drag moved away from again get their state back
    var switchOn: [SKAtomTreeNode] = []
    var switchOff: [SKAtomTreeNode] = []
    for (residueIndex, residue) in residues.enumerated()
    {
      let wanted: Bool = range.contains(residueIndex) ? on : original[residueIndex]
      if isOn(lane, residue) != wanted
      {
        if wanted
        {
          switchOn.append(residue.node)
        }
        else
        {
          switchOff.append(residue.node)
        }
      }
    }
    if !switchOn.isEmpty
    {
      delegate?.sequenceStrip(self, paint: lane, nodes: switchOn, on: true)
    }
    if !switchOff.isEmpty
    {
      delegate?.sequenceStrip(self, paint: lane, nodes: switchOff, on: false)
    }
    self.needsDisplay = true
  }

  // MARK: Hover
  // =====================================================================

  override func updateTrackingAreas()
  {
    super.updateTrackingAreas()
    if let hoverTrackingArea: NSTrackingArea = hoverTrackingArea
    {
      self.removeTrackingArea(hoverTrackingArea)
    }
    let trackingArea: NSTrackingArea = NSTrackingArea(rect: NSRect.zero, options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self, userInfo: nil)
    self.addTrackingArea(trackingArea)
    hoverTrackingArea = trackingArea
  }

  override func mouseMoved(with event: NSEvent)
  {
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    setHoverIndex(index(atX: point.x, clamped: false))
  }

  override func mouseExited(with event: NSEvent)
  {
    setHoverIndex(-1)
  }

  private func setHoverIndex(_ index: Int)
  {
    let newIndex: Int? = index >= 0 ? index : nil
    guard newIndex != hoverIndex else {return}
    hoverIndex = newIndex
    delegate?.sequenceStrip(self, hover: newIndex.map{residues[$0]})
    self.needsDisplay = true
  }
}

/// The scroll bar stays visible whenever the sequence is wider than the strip (it is hidden only when everything fits),
/// also when the system preference is to show scroll bars only while scrolling.
final class SequenceStripScrollView: NSScrollView
{
  override var scrollerStyle: NSScroller.Style
  {
    get {return .legacy}
    set {super.scrollerStyle = .legacy}
  }
}

/// The strip with its lane labels, on a translucent background along the bottom of the 3D view.
final class SequenceStripPanel: NSVisualEffectView
{
  // room for the strip and for the horizontal scroll bar under it
  static func panelHeight(_ content: SequenceStripContent) -> CGFloat
  {
    return SequenceStripView.contentHeight(content) + 6.0 + NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
  }
  private static let labelWidth: CGFloat = 96.0

  let stripView: SequenceStripView = SequenceStripView(frame: NSRect(x: 0, y: 0, width: 100, height: SequenceStripView.contentHeight(.polymer)))
  private var heightConstraint: NSLayoutConstraint? = nil
  private var laneLabels: [(lane: SequenceStripLane, label: NSTextField, centerY: NSLayoutConstraint)] = []
  private let scrollView: NSScrollView = SequenceStripScrollView()
  private let hoverLabel: NSTextField = NSTextField(labelWithString: "")
  private let captionLabel: NSTextField = NSTextField(labelWithString: "")

  override var isFlipped: Bool {return true}

  override init(frame frameRect: NSRect)
  {
    super.init(frame: frameRect)

    self.material = .hudWindow
    self.blendingMode = .withinWindow
    self.state = .active
    self.wantsLayer = true
    self.layer?.cornerRadius = 8.0
    self.layer?.masksToBounds = true

    scrollView.translatesAutoresizingMaskIntoConstraints = false
    scrollView.drawsBackground = false
    scrollView.hasHorizontalScroller = true
    scrollView.hasVerticalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.scrollerStyle = .legacy
    scrollView.horizontalScrollElasticity = .allowed
    scrollView.verticalScrollElasticity = .none
    scrollView.documentView = stripView
    self.addSubview(scrollView)

    hoverLabel.translatesAutoresizingMaskIntoConstraints = false
    hoverLabel.font = NSFont.systemFont(ofSize: 9.0)
    hoverLabel.textColor = NSColor.secondaryLabelColor
    hoverLabel.lineBreakMode = .byTruncatingTail
    self.addSubview(hoverLabel)

    // which structure the strip belongs to: the movie (and frame) that is selected
    captionLabel.translatesAutoresizingMaskIntoConstraints = false
    captionLabel.font = NSFont.boldSystemFont(ofSize: 9.0)
    captionLabel.textColor = NSColor.labelColor
    captionLabel.lineBreakMode = .byTruncatingMiddle
    self.addSubview(captionLabel)

    var constraints: [NSLayoutConstraint] = [
      scrollView.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: SequenceStripPanel.labelWidth),
      scrollView.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -4.0),
      scrollView.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0),
      scrollView.bottomAnchor.constraint(equalTo: self.bottomAnchor, constant: -2.0),
      hoverLabel.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 6.0),
      hoverLabel.widthAnchor.constraint(equalToConstant: SequenceStripPanel.labelWidth - 8.0),
      hoverLabel.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0 + SequenceStripView.letterRowY + 1.0),
      captionLabel.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 6.0),
      captionLabel.widthAnchor.constraint(equalToConstant: SequenceStripPanel.labelWidth - 8.0),
      captionLabel.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0 + SequenceStripView.structureRowY - 1.0)]

    let laneTitles: [(SequenceStripLane, String)] = [(.ribbon, NSLocalizedString("Ribbon", comment: "")), (.ribbonColor, NSLocalizedString("Color", comment: "")),
                                                     (.atoms, NSLocalizedString("Atoms", comment: "")), (.atomColor, NSLocalizedString("Color", comment: ""))]
    for (lane, title) in laneTitles
    {
      let label: NSTextField = NSTextField(labelWithString: title)
      label.translatesAutoresizingMaskIntoConstraints = false
      label.font = NSFont.systemFont(ofSize: 9.0)
      label.textColor = NSColor.secondaryLabelColor
      self.addSubview(label)
      let laneRect: (y: CGFloat, height: CGFloat) = SequenceStripView.laneRect(lane, content: .polymer)
      // one label per lane; the color lanes are indented under the lane they belong to
      label.toolTip = lane.isColorLane ? NSLocalizedString("Click to set a color, right-click to reset it", comment: "") : NSLocalizedString("Click or drag to show or hide", comment: "")
      constraints.append(label.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: lane.isColorLane ? 14.0 : 6.0))
      let centerY: NSLayoutConstraint = label.centerYAnchor.constraint(equalTo: self.topAnchor, constant: 2.0 + laneRect.y + 0.5 * laneRect.height)
      constraints.append(centerY)
      laneLabels.append((lane, label, centerY))
    }
    let heightConstraint: NSLayoutConstraint = self.heightAnchor.constraint(equalToConstant: SequenceStripPanel.panelHeight(.polymer))
    constraints.append(heightConstraint)
    self.heightConstraint = heightConstraint
    NSLayoutConstraint.activate(constraints)
  }

  /// The panel is as high as the lanes of its content need, and labels those lanes
  func setContent(_ content: SequenceStripContent)
  {
    heightConstraint?.constant = SequenceStripPanel.panelHeight(content)
    for laneLabel in laneLabels
    {
      let laneRect: (y: CGFloat, height: CGFloat) = SequenceStripView.laneRect(laneLabel.lane, content: content)
      laneLabel.label.isHidden = !content.lanes.contains(laneLabel.lane)
      laneLabel.centerY.constant = 2.0 + laneRect.y + 0.5 * laneRect.height
    }
  }

  required init?(coder: NSCoder)
  {
    fatalError("init(coder:) has not been implemented")
  }

  func setCaption(_ text: String)
  {
    captionLabel.stringValue = text
    captionLabel.toolTip = text
  }

  func setHoverText(_ text: String)
  {
    hoverLabel.stringValue = text
  }

  func reveal(_ rect: NSRect)
  {
    stripView.scrollToVisible(rect)
  }
}

// MARK: -
// MARK: The sequence strip in the 3D view

extension RenderTabViewController: SequenceStripViewDelegate
{
  static let showSequenceStripDefaultsKey: String = "showSequenceStrip"
  static let showAtomStripDefaultsKey: String = "showAtomStrip"

  /// The strip of a protein or DNA and the strip of atoms of any other structure each have their own setting.
  /// Until it is set, the strip of a polymer is shown, and the strip of atoms is shown for a structure whose atom list is
  /// laid out in groups (the metal nodes and linkers of a framework) and hidden for a plain list of atoms.
  private func showsStrip(for content: SequenceStripContent) -> Bool
  {
    switch content
    {
    case .polymer:
      return UserDefaults.standard.object(forKey: RenderTabViewController.showSequenceStripDefaultsKey) as? Bool ?? true
    case .atoms:
      return UserDefaults.standard.object(forKey: RenderTabViewController.showAtomStripDefaultsKey) as? Bool
        ?? (currentStripStructure?.atomTreeController.rootNodes.contains(where: {$0.isGroup}) ?? false)
    }
  }

  /// The strip is a detail view of the selected frame of the selected movie, like the panels on the right
  private var currentStripStructure: Structure?
  {
    return self.proxyProject?.representedObject.loadedProjectStructureNode?.sceneList.selectedScene?.selectedMovie?.selectedFrame?.object as? Structure
  }

  /// The kind of strip of the current structure
  private var currentStripContent: SequenceStripContent
  {
    guard let structure: Structure = currentStripStructure else {return .polymer}
    return SequenceStripModel.residues(of: structure.atomTreeController).isEmpty ? .atoms : .polymer
  }

  var showsSequenceStrip: Bool
  {
    return showsStrip(for: currentStripContent)
  }

  var sequenceStripMenuTitle: String
  {
    return currentStripContent == .polymer ? NSLocalizedString("Show Sequence Strip", comment: "") : NSLocalizedString("Show Atom Strip", comment: "")
  }

  @objc func toggleSequenceStrip(_ sender: NSMenuItem)
  {
    let content: SequenceStripContent = currentStripContent
    UserDefaults.standard.set(!showsStrip(for: content), forKey: content == .polymer ? RenderTabViewController.showSequenceStripDefaultsKey : RenderTabViewController.showAtomStripDefaultsKey)
    reloadSequenceStripNow()
  }

  func installSequenceStripIfNeeded()
  {
    guard sequenceStripPanel == nil else {return}

    let panel: SequenceStripPanel = SequenceStripPanel(frame: NSRect(x: 0, y: 0, width: 400, height: SequenceStripPanel.panelHeight(.polymer)))
    panel.translatesAutoresizingMaskIntoConstraints = false
    panel.isHidden = true
    panel.stripView.delegate = self
    self.view.addSubview(panel)
    NSLayoutConstraint.activate([
      panel.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 8.0),
      panel.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -8.0),
      panel.bottomAnchor.constraint(equalTo: self.view.bottomAnchor, constant: -8.0)])
    sequenceStripPanel = panel

    NotificationCenter.default.addObserver(self, selector: #selector(reloadSequenceStrip), name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(reloadSequenceStrip), name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: nil)

    reloadSequenceStripNow()
  }

  /// Coalesces the reloads asked for by one user action into one
  @objc func reloadSequenceStrip()
  {
    guard sequenceStripPanel != nil else {return}
    NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(reloadSequenceStripNow), object: nil)
    self.perform(#selector(reloadSequenceStripNow), with: nil, afterDelay: 0.0)
  }

  /// What the strip is to show: the residues of the current structure when it is a polymer, and its atoms otherwise;
  /// nil when that kind of strip is switched off (the cells are then not laid out at all) or there is nothing to show.
  private func sequenceStripCandidate() -> (structure: Structure, content: SequenceStripContent, residues: [SequenceStripResidue])?
  {
    guard let structure: Structure = currentStripStructure else {return nil}

    let residues: [SequenceStripResidue] = SequenceStripModel.residues(of: structure.atomTreeController)
    if !residues.isEmpty
    {
      return showsStrip(for: .polymer) ? (structure, .polymer, residues) : nil
    }
    guard showsStrip(for: .atoms) else {return nil}
    let atoms: [SequenceStripResidue] = SequenceStripModel.atoms(of: structure.atomTreeController)
    return atoms.isEmpty ? nil : (structure, .atoms, atoms)
  }

  /// "scene › movie › frame", leaving out the levels that have only one item
  func currentStructureCaption() -> String
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
          let scene: Scene = project.sceneList.selectedScene,
          let movie: Movie = scene.selectedMovie else {return ""}

    var components: [String] = []
    if project.sceneList.scenes.count > 1
    {
      components.append(scene.displayName)
    }
    components.append(movie.displayName)
    if movie.frames.count > 1, let frame: iRASPAObject = movie.selectedFrame, let index: Int = movie.frames.firstIndex(of: frame)
    {
      let numberOfSelectedFrames: Int = movie.selectedFrames.count
      components.append(numberOfSelectedFrames > 1 ? String(format: NSLocalizedString("%d frames", comment: ""), numberOfSelectedFrames)
                                                   : String(format: NSLocalizedString("frame %d of %d", comment: ""), index + 1, movie.frames.count))
    }
    return components.joined(separator: " › ")
  }

  /// The structure of the strip first, then the structures of the other selected frames of the movie that have the
  /// same sequence: painting and coloring apply to all of them, so that a trajectory behaves as one structure.
  private func sequenceStripTargets() -> [(structure: Structure, residues: [SequenceStripResidue])]
  {
    guard let structure: Structure = sequenceStripStructure, let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return []}
    let residues: [SequenceStripResidue] = stripView.residues

    var targets: [(structure: Structure, residues: [SequenceStripResidue])] = [(structure, residues)]
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let movie: Movie = project.sceneList.selectedScene?.selectedMovie
    {
      let letters: [String] = residues.map{$0.letter}
      for frame in movie.selectedFrames
      {
        if let otherStructure: Structure = frame.object as? Structure, otherStructure !== structure
        {
          let other: (content: SequenceStripContent, cells: [SequenceStripResidue]) = SequenceStripModel.cells(of: otherStructure.atomTreeController)
          if other.content == stripView.content && other.cells.map({$0.letter}) == letters
          {
            targets.append((otherStructure, other.cells))
          }
        }
      }
    }
    return targets
  }

  /// The given cells of the strip, and the same cells in the other selected frames
  private func sequenceStripTargetNodes(for nodes: [SKAtomTreeNode]) -> [(structure: Structure, nodes: [SKAtomTreeNode])]
  {
    let targets: [(structure: Structure, residues: [SequenceStripResidue])] = sequenceStripTargets()
    guard let primary: [SequenceStripResidue] = targets.first?.residues else {return []}

    let wanted: Set<SKAtomTreeNode> = Set(nodes)
    let indices: [Int] = primary.indices.filter{wanted.contains(primary[$0].node)}
    return targets.map{target in (target.structure, indices.map{target.residues[$0].node})}
  }

  @objc func reloadSequenceStripNow()
  {
    guard let panel: SequenceStripPanel = sequenceStripPanel, !panel.stripView.isDragging else {return}

    guard let candidate: (structure: Structure, content: SequenceStripContent, residues: [SequenceStripResidue]) = sequenceStripCandidate() else
    {
      sequenceStripStructure = nil
      sequenceStripSelection = []
      panel.stripView.setResidues([], content: .polymer, selectedNodes: [])
      panel.isHidden = true
      self.view.window?.subtitle = currentStructureCaption()
      return
    }

    let selection: Set<SKAtomTreeNode> = candidate.structure.atomTreeController.selectedTreeNodes
    let selectionChanged: Bool = sequenceStripStructure !== candidate.structure || selection != sequenceStripSelection
    sequenceStripStructure = candidate.structure
    sequenceStripSelection = selection

    panel.stripView.isEnabled = self.proxyProject?.isEnabled ?? false
    panel.setContent(candidate.content)
    panel.stripView.setResidues(candidate.residues, content: candidate.content, selectedNodes: selection)
    panel.isHidden = false

    // say where you are: on the strip and in the title bar of the window
    let caption: String = currentStructureCaption()
    panel.setCaption(caption)
    self.view.window?.subtitle = caption

    // bring a selection made elsewhere (3D view, atom list) into view
    if selectionChanged, let rect: NSRect = panel.stripView.firstSelectedResidueRect()
    {
      panel.reveal(rect)
    }
  }

  // MARK: The current structure
  // =====================================================================

  /// Clicking a structure in the 3D view makes it the current one: its movie becomes the selected movie, so that the
  /// panels on the right, the lists on the left and the strip all show what was clicked.
  func makeStructureCurrent(_ object: Object)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    for scene in project.sceneList.scenes
    {
      for movie in scene.movies where movie.frames.contains(where: {$0.object === object})
      {
        if project.sceneList.selectedScene === scene && scene.selectedMovie === movie
        {
          return
        }

        for otherScene in project.sceneList.scenes
        {
          otherScene.selectedMovies = []
        }
        project.sceneList.selectedScene = scene
        scene.selectedMovie = movie
        scene.selectedMovies = [movie]

        // the list on the left that is showing, and through it the panels on the right
        if let masterViewController: NSViewController = self.windowController?.masterTabViewController?.masterViewController as? NSViewController,
           let tabViewController: NSTabViewController = masterViewController.children.first as? NSTabViewController
        {
          let viewController: NSViewController? = tabViewController.tabViewItems[tabViewController.selectedTabViewItemIndex].viewController
          switch viewController
          {
          case let movieListViewController as MovieListViewController:
            movieListViewController.reloadData()
          case let frameListViewController as FrameListViewController:
            frameListViewController.reloadData()
          case let projectViewController as ProjectViewController:
            projectViewController.setDetailViewController()
          default:
            break
          }
        }
        reloadSequenceStrip()
        return
      }
    }
  }

  // MARK: SequenceStripViewDelegate
  // =====================================================================

  func sequenceStrip(_ strip: SequenceStripView, select nodes: Set<SKAtomTreeNode>)
  {
    guard let structure: Structure = sequenceStripStructure else {return}

    let previousAtomSelection: Set<SKAtomTreeNode> = structure.atomTreeController.selectedTreeNodes
    guard nodes != previousAtomSelection else {return}
    let previousBondSelection: IndexSet = structure.bondSetController.selectedObjects

    // the selection is already where the user is looking: do not scroll the strip to it
    sequenceStripSelection = nodes
    self.setCurrentSelection(object: structure, atomSelection: nodes, previousAtomSelection: previousAtomSelection, bondSelection: [], previousBondSelection: previousBondSelection)
    (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    self.redraw()
  }

  func sequenceStrip(_ strip: SequenceStripView, paint lane: SequenceStripLane, nodes: [SKAtomTreeNode], on: Bool)
  {
    for node in sequenceStripTargetNodes(for: nodes).flatMap({$0.nodes})
    {
      switch lane
      {
      case .ribbon:
        ProteinRibbonSegmentSupport.setGroupRibbonVisibility(node, isVisible: on)
      case .atoms:
        // a cell is a residue with its atoms, or an atom
        for leafNode in node.flattenedLeafNodes()
        {
          leafNode.representedObject.isVisible = on
        }
      case .ribbonColor, .atomColor:
        break
      }
    }
  }

  func sequenceStripDidEndPainting(_ strip: SequenceStripView)
  {
    guard let structure: Structure = sequenceStripStructure else {return}

    for target in sequenceStripTargets()
    {
      target.structure.atomTreeController.tag()
    }
    self.reloadData()
    self.reloadVisibility()
    self.redraw()

    // the atom list shows the same flags
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)

    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.updateChangeCount(.changeDone)
  }

  private func leafAtoms(of nodes: [SKAtomTreeNode]) -> [SKAsymmetricAtom]
  {
    var seen: Set<ObjectIdentifier> = []
    return nodes.flatMap{$0.flattenedLeafNodes()}.map{$0.representedObject}.filter{seen.insert(ObjectIdentifier($0)).inserted}
  }

  func sequenceStrip(_ strip: SequenceStripView, pickColor lane: SequenceStripLane, for nodes: [SKAtomTreeNode])
  {
    guard let structure: Structure = sequenceStripStructure, let firstNode: SKAtomTreeNode = nodes.first else {return}
    let targets: [(structure: Structure, nodes: [SKAtomTreeNode])] = sequenceStripTargetNodes(for: nodes)

    let isStillValid: () -> Bool = { [weak self, weak structure] in
      return structure != nil && self?.sequenceStripStructure === structure
    }

    if lane == .ribbonColor
    {
      var initialColor: NSColor = firstNode.representedObject.colorOverride ?? NSColor.white
      if firstNode.representedObject.colorOverride == nil, let ribbonSource: RKRenderRibbonSource = structure as? RKRenderRibbonSource
      {
        // start from the color the piece of ribbon has now
        let name: String = ProteinRibbonSegmentSupport.enclosingSecondaryStructureSegmentNode(for: firstNode)?.displayName ?? ""
        let color: SIMD3<Float> = name.hasPrefix("Alpha-helix") ? ribbonSource.ribbonHelixColor : (name.hasPrefix("Beta-sheet") ? ribbonSource.ribbonSheetColor : ribbonSource.ribbonCoilColor)
        initialColor = NSColor(deviceRed: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: 1.0)
      }
      AtomColorPicker.run(in: self.view, initialColor: initialColor, isStillValid: isStillValid,
        apply: { [weak self] color, isFirstChange in
          for target in targets
          {
            self?.setRibbonColorOverrides(Array(repeating: color, count: target.nodes.count), of: target.nodes, in: target.structure, registerUndo: isFirstChange)
          }
        })
      return
    }

    let atomTargets: [(structure: Structure, atoms: [SKAsymmetricAtom])] = targets.map{($0.structure, leafAtoms(of: $0.nodes))}
    guard let firstAtom: SKAsymmetricAtom = atomTargets.first?.atoms.first else {return}
    AtomColorPicker.run(in: self.view, initialColor: firstAtom.colorOverride ?? firstAtom.color, isStillValid: isStillValid,
      apply: { [weak self] color, isFirstChange in
        for target in atomTargets
        {
          self?.setColorOverrides(Array(repeating: color, count: target.atoms.count), of: target.atoms, in: target.structure, registerUndo: isFirstChange)
        }
      })
  }

  func sequenceStrip(_ strip: SequenceStripView, resetColor lane: SequenceStripLane, for nodes: [SKAtomTreeNode])
  {
    for target in sequenceStripTargetNodes(for: nodes)
    {
      if lane == .ribbonColor
      {
        self.setRibbonColorOverrides(Array(repeating: nil, count: target.nodes.count), of: target.nodes, in: target.structure)
      }
      else
      {
        let asymmetricAtoms: [SKAsymmetricAtom] = leafAtoms(of: target.nodes)
        if !asymmetricAtoms.isEmpty
        {
          self.setColorOverrides(Array(repeating: nil, count: asymmetricAtoms.count), of: asymmetricAtoms, in: target.structure)
        }
      }
    }
  }

  /// The user-set ribbon color of a residue lives on its group node; the ribbon mesh picks it up when it is rebuilt
  func setRibbonColorOverrides(_ colorOverrides: [NSColor?], of residueNodes: [SKAtomTreeNode], in structure: Structure, registerUndo: Bool = true)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    if registerUndo
    {
      let oldColorOverrides: [NSColor?] = residueNodes.map{$0.representedObject.colorOverride}
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setRibbonColorOverrides(oldColorOverrides, of: residueNodes, in: structure)})
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Ribbon Color", comment: ""))
      }
    }

    for (residueNode, colorOverride) in zip(residueNodes, colorOverrides)
    {
      residueNode.representedObject.colorOverride = colorOverride
    }

    self.reloadData()
    self.redraw()

    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.updateChangeCount(.changeDone)
  }

  func sequenceStrip(_ strip: SequenceStripView, hover residue: SequenceStripResidue?)
  {
    sequenceStripPanel?.setHoverText(residue?.name ?? "")
  }

  // MARK: Building blocks of a framework
  // =====================================================================

  func sequenceStripCanAssignBuildingBlocks(_ strip: SequenceStripView) -> Bool
  {
    return sequenceStripStructure is Crystal
  }

  func sequenceStripAssignBuildingBlocks(_ strip: SequenceStripView)
  {
    guard let crystal: Crystal = sequenceStripStructure as? Crystal else {return}

    // the bonds as they are now, including the ones the user changed
    let bonds: [SKBondNode] = crystal.bondSetController.bonds.isEmpty ? crystal.computeBonds() : crystal.bondSetController.bonds
    let asymmetricAtoms: [SKAsymmetricAtom] = crystal.atomTreeController.flattenedLeafNodes().map{$0.representedObject}
    guard let rootNodes: [SKAtomTreeNode] = FrameworkAtomTreeBuilder.build(from: asymmetricAtoms, bonds: bonds) else
    {
      // no metal node with a linker to be found
      NSSound.beep()
      return
    }
    self.setAtomTreeRootNodes(rootNodes, selectedNodes: [], of: crystal)
  }

  /// Replaces the layout of the atom list. The atoms stay the same atoms; undo puts the very nodes back that were
  /// replaced, so that the actions before this one still find the tree they were recorded for.
  func setAtomTreeRootNodes(_ rootNodes: [SKAtomTreeNode], selectedNodes: Set<SKAtomTreeNode>, of structure: Structure)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    let oldRootNodes: [SKAtomTreeNode] = structure.atomTreeController.rootNodes
    let oldSelectedNodes: Set<SKAtomTreeNode> = structure.atomTreeController.selectedTreeNodes
    project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomTreeRootNodes(oldRootNodes, selectedNodes: oldSelectedNodes, of: structure)})
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(NSLocalizedString("Assign Building Blocks", comment: ""))
    }

    structure.atomTreeController.rootNodes = rootNodes
    structure.atomTreeController.selectedTreeNodes = selectedNodes
    structure.atomTreeController.updateFilteredNodes()
    structure.atomTreeController.tag()
    // the bonds are ordered by the tags of the atoms, which have changed
    FrameworkAtomTreeBuilder.reorderBonds(of: structure.bondSetController)

    // the atoms are in another order now: the ambient occlusion that was computed per atom no longer fits them
    self.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
    self.reloadData()
    self.redraw()

    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)

    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.updateChangeCount(.changeDone)
  }
}
