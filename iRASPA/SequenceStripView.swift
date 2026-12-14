/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Sofia Calero, Thijs J.H. Vlugt.

 D.Dubbeldam@uva.nl            http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 scaldia@upo.es                http://www.upo.es/raspa/sofiacalero.php
 t.j.h.vlugt@tudelft.nl        http://homepage.tudelft.nl/v9k6y

 Permission is hereby granted, free of charge, to any person obtaining a copy
 of this software and associated documentation files (the "Software"), to deal
 in the Software without restriction, including without limitation the rights
 to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the Software is
 furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in
 all copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 THE SOFTWARE.
 *************************************************************************************************************/

import Cocoa
import iRASPAKit
import SymmetryKit
import RenderKit

protocol SequenceStripViewDelegate: AnyObject
{
  /// The user selected these cells (an empty set clears the selection)
  func sequenceStrip(_ strip: SequenceStripView, select nodes: Set<SKAtomTreeNode>)
  /// A lane was painted over these residues; called repeatedly during the drag
  func sequenceStrip(_ strip: SequenceStripView, paint lane: SequenceStripLane, nodes: [SKAtomTreeNode], on: Bool)
  /// Residues were backtracked out of the paint drag and should restore their pre-drag visibility
  func sequenceStrip(_ strip: SequenceStripView, restoreOriginal lane: SequenceStripLane, nodes: [SKAtomTreeNode])
  /// The drag over a lane ended
  func sequenceStripDidEndPainting(_ strip: SequenceStripView)
  /// A color lane (.ribbonColor or .atomColor) was clicked for these residues
  func sequenceStrip(_ strip: SequenceStripView, pickColor lane: SequenceStripLane, for nodes: [SKAtomTreeNode])
  /// The user-set color (.ribbonColor or .atomColor) of these residues is to be removed
  func sequenceStrip(_ strip: SequenceStripView, resetColor lane: SequenceStripLane, for nodes: [SKAtomTreeNode])
  /// Whether the atoms of the structure can be sorted into the building blocks of its material
  func sequenceStripCanAssignBuildingBlocks(_ strip: SequenceStripView) -> Bool
  /// The atoms are to be sorted (again) into the building blocks of the material
  func sequenceStripAssignBuildingBlocks(_ strip: SequenceStripView)
  /// The pointer is over this residue (nil: over none)
  func sequenceStrip(_ strip: SequenceStripView, hover residue: SequenceStripResidue?)
  /// The pointer is over a non-residue element (such as a chain header)
  func sequenceStrip(_ strip: SequenceStripView, hoverText text: String)
  /// Show only sidechain atoms (plus Cα) for the given polymer residue nodes
  func sequenceStrip(_ strip: SequenceStripView, showSidechainsFor nodes: [SKAtomTreeNode])
  /// Show or hide all atoms of the given polymer residue nodes
  func sequenceStrip(_ strip: SequenceStripView, setAtomsVisible visible: Bool, for nodes: [SKAtomTreeNode])
  /// Show or hide the ribbon of the given polymer residue nodes
  func sequenceStrip(_ strip: SequenceStripView, setRibbonVisible visible: Bool, for nodes: [SKAtomTreeNode])
  /// Isolate ribbon visibility to only the given polymer residue nodes
  func sequenceStrip(_ strip: SequenceStripView, isolateRibbon nodes: Set<SKAtomTreeNode>, actionTitle: String)
  /// Restore ribbon visibility for the entire polymer
  func sequenceStripShowAllRibbon(_ strip: SequenceStripView)
  /// Apply a ribbon color preset scheme to the given residue nodes (or entire polymer if empty)
  func sequenceStrip(_ strip: SequenceStripView, applyRibbonColorScheme scheme: SequenceStripRibbonColorScheme, to nodes: [SKAtomTreeNode])
  /// Reset ribbon colors for the entire polymer
  func sequenceStripResetAllRibbonColors(_ strip: SequenceStripView)
  /// Center and zoom the 3D camera onto the given nodes
  func sequenceStrip(_ strip: SequenceStripView, focusCameraOn nodes: [SKAtomTreeNode])
}

final class SequenceStripView: NSView
{
  static let residueCellWidth: CGFloat = 11.0
  // an element symbol has up to two letters
  static let atomCellWidth: CGFloat = 16.0
  static let chainHeaderWidth: CGFloat = 24.0
  static let numberRowY: CGFloat = 2.0
  static let numberRowHeight: CGFloat = 9.0
  static let structureRowHeight: CGFloat = 10.0
  static let letterRowHeight: CGFloat = 14.0
  // every lane is tall enough to carry its own label on the left
  static let laneHeight: CGFloat = 10.0
  static let colorLaneHeight: CGFloat = 8.0
  static let laneSpacing: CGFloat = 2.0
  static let groupSpacing: CGFloat = 4.0

  static func structureRowY(for content: SequenceStripContent) -> CGFloat
  {
    return content == .polymer ? (numberRowY + numberRowHeight + 1.0) : 3.0
  }

  static func letterRowY(for content: SequenceStripContent) -> CGFloat
  {
    return structureRowY(for: content) + structureRowHeight + 2.0
  }

  static func laneY(for content: SequenceStripContent) -> CGFloat
  {
    return letterRowY(for: content) + letterRowHeight + 3.0
  }

  static func contentHeight(_ content: SequenceStripContent) -> CGFloat
  {
    return laneRect(.atomColor, content: content).y + colorLaneHeight + 4.0
  }

  // a color lane sits directly under the lane it belongs to; without ribbon lanes the atom lanes take their place
  static func laneRect(_ lane: SequenceStripLane, content: SequenceStripContent) -> (y: CGFloat, height: CGFloat)
  {
    let baseY: CGFloat = laneY(for: content)
    let groupHeight: CGFloat = laneHeight + laneSpacing + colorLaneHeight + groupSpacing
    let atomsY: CGFloat = baseY + (content == .polymer ? groupHeight : 0.0)
    switch lane
    {
    case .ribbon: return (baseY, laneHeight)
    case .ribbonColor: return (baseY + laneHeight + laneSpacing, colorLaneHeight)
    case .atoms: return (atomsY, laneHeight)
    case .atomColor: return (atomsY + laneHeight + laneSpacing, colorLaneHeight)
    }
  }

  weak var delegate: SequenceStripViewDelegate?
  var isEnabled: Bool = true
  var drawsRibbonGlobally: Bool = true
  var drawsAtomsGlobally: Bool = true
  var dnaColorSet: DNARibbonColorSet = .ndbStandard

  private struct ChainHeaderLayout
  {
    let chainIndex: Int
    let chainLabel: String
    let chainNode: SKAtomTreeNode?
    let firstCellIndex: Int
    let lastCellIndex: Int
    let rect: NSRect
  }

  private(set) var residues: [SequenceStripResidue] = []
  private(set) var content: SequenceStripContent = .polymer
  private var cellWidth: CGFloat = SequenceStripView.residueCellWidth
  private var cellX: [CGFloat] = []
  private var chainHeaders: [ChainHeaderLayout] = []
  private var selectedNodes: Set<SKAtomTreeNode> = []
  private var searchMatchIndices: Set<Int> = []

  private enum DragMode
  {
    case none
    case select(anchor: Int, base: Set<SKAtomTreeNode>, toggling: Bool)
    case paint(lane: SequenceStripLane, anchor: Int, on: Bool, painted: Set<Int>)
  }
  private var dragMode: DragMode = .none
  private var liveSelection: Set<SKAtomTreeNode>? = nil
  private var selectionAnchor: Int? = nil
  private var hoverIndex: Int? = nil
  private var hoverChainHeaderIndex: Int? = nil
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
    chainHeaders = []
    var x: CGFloat = 4.0
    var chainIndex: Int = -1
    var pendingHeaderStart: (chainIndex: Int, chainLabel: String, chainNode: SKAtomTreeNode?, firstCellIndex: Int, headerX: CGFloat)? = nil
    let letterY: CGFloat = SequenceStripView.letterRowY(for: content)

    for (idx, residue) in residues.enumerated()
    {
      if content == .polymer && residue.chainIndex != chainIndex
      {
        if let pending = pendingHeaderStart
        {
          let rect: NSRect = NSRect(x: pending.headerX + 2.0, y: letterY - 1.0, width: SequenceStripView.chainHeaderWidth - 4.0, height: SequenceStripView.letterRowHeight + 2.0)
          chainHeaders.append(ChainHeaderLayout(chainIndex: pending.chainIndex, chainLabel: pending.chainLabel, chainNode: pending.chainNode, firstCellIndex: pending.firstCellIndex, lastCellIndex: idx - 1, rect: rect))
        }
        chainIndex = residue.chainIndex
        let headerX: CGFloat = x
        x += SequenceStripView.chainHeaderWidth
        pendingHeaderStart = (chainIndex, residue.chainLabel, residue.chainNode, idx, headerX)
      }
      cellX.append(x)
      x += cellWidth
    }
    if let pending = pendingHeaderStart
    {
      let rect: NSRect = NSRect(x: pending.headerX + 2.0, y: letterY - 1.0, width: SequenceStripView.chainHeaderWidth - 4.0, height: SequenceStripView.letterRowHeight + 2.0)
      chainHeaders.append(ChainHeaderLayout(chainIndex: pending.chainIndex, chainLabel: pending.chainLabel, chainNode: pending.chainNode, firstCellIndex: pending.firstCellIndex, lastCellIndex: residues.count - 1, rect: rect))
    }

    if let anchor: Int = selectionAnchor, anchor >= residues.count
    {
      selectionAnchor = nil
    }
    if let h: Int = hoverChainHeaderIndex, h >= chainHeaders.count
    {
      hoverChainHeaderIndex = nil
    }
    searchMatchIndices = searchMatchIndices.filter{$0 < residues.count}
    self.setFrameSize(NSSize(width: x + 6.0, height: SequenceStripView.contentHeight(content)))
    self.needsDisplay = true
  }

  func setSelectedNodes(_ newSelection: Set<SKAtomTreeNode>)
  {
    selectedNodes = newSelection
    self.needsDisplay = true
  }

  func setSearchMatchIndices(_ indices: Set<Int>)
  {
    searchMatchIndices = indices
    self.needsDisplay = true
  }

  func rectForCell(at index: Int) -> NSRect?
  {
    guard index >= 0 && index < cellX.count else {return nil}
    let startX: CGFloat = max(0.0, cellX[index] - SequenceStripView.chainHeaderWidth)
    return NSRect(x: startX, y: 0.0, width: SequenceStripView.chainHeaderWidth + 12.0 * cellWidth, height: SequenceStripView.contentHeight(content))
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

  private func areAtomsGatedOff(_ residue: SequenceStripResidue) -> Bool
  {
    return !residue.node.representedObject.isVisible || !residue.node.areAllAncestorsVisible
  }

  private func isOn(_ lane: SequenceStripLane, _ residue: SequenceStripResidue) -> Bool
  {
    switch lane
    {
    case .ribbon:
      return residue.node.representedObject.isRibbonVisible
    case .atoms:
      if residue.node.isLeaf
      {
        return residue.node.representedObject.isVisible && residue.node.representedObject.isVisibleEnabled
      }
      return !areAtomsGatedOff(residue) && ProteinRibbonSegmentSupport.groupAtomsVisibilityState(residue.node) == true
    case .ribbonColor, .atomColor:
      return residueColor(lane, residue) != nil
    }
  }

  private func residueColor(_ lane: SequenceStripLane, _ residue: SequenceStripResidue) -> NSColor?
  {
    if lane == .ribbonColor
    {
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
    let structureY: CGFloat = SequenceStripView.structureRowY(for: content)
    let letterY: CGFloat = SequenceStripView.letterRowY(for: content)

    // clickable chain header badges & residue number ruler
    if content == .polymer
    {
      for (headerIdx, header) in chainHeaders.enumerated() where header.rect.intersects(dirtyRect)
      {
        let label: String = header.chainLabel.isEmpty ? "•" : header.chainLabel
        let allSelected: Bool = !selection.isEmpty && (header.firstCellIndex...header.lastCellIndex).allSatisfy{selectionState(of: residues[$0], in: selection) == 2}
        let isHovered: Bool = (hoverChainHeaderIndex == headerIdx)
        let accent: NSColor = SequenceStripModel.chainAccentColor(at: header.chainIndex)
        let badgePath: NSBezierPath = NSBezierPath(roundedRect: header.rect, xRadius: 3.5, yRadius: 3.5)
        if allSelected
        {
          NSColor.selectedContentBackgroundColor.setFill()
          badgePath.fill()
        }
        else
        {
          accent.withAlphaComponent(isHovered ? 0.28 : 0.14).setFill()
          badgePath.fill()
          accent.withAlphaComponent(isHovered ? 0.75 : 0.35).setStroke()
          badgePath.lineWidth = 0.75
          badgePath.stroke()
        }
        let textColor: NSColor = allSelected ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 10.0), .foregroundColor: textColor, .paragraphStyle: paragraphStyle]
        NSString(string: label).draw(in: header.rect.offsetBy(dx: 0.0, dy: 1.0), withAttributes: attributes)
      }

      let rulerFont: NSFont = NSFont.monospacedDigitSystemFont(ofSize: 7.5, weight: .regular)
      let rulerStyle: NSMutableParagraphStyle = NSMutableParagraphStyle()
      rulerStyle.alignment = .left
      let rulerAttrs: [NSAttributedString.Key: Any] = [.font: rulerFont, .foregroundColor: NSColor.tertiaryLabelColor, .paragraphStyle: rulerStyle]
      let tickColor: NSColor = NSColor.tertiaryLabelColor.withAlphaComponent(0.6)

      let rulerFirst: Int = max(0, firstIndex - 4)
      let rulerLast: Int = min(residues.count - 1, lastIndex + 1)
      var lastLabelRightX: CGFloat = -1000.0
      for idx in rulerFirst...rulerLast
      {
        let r: SequenceStripResidue = residues[idx]
        guard let resNum: Int = r.residueSequenceNumber else {continue}
        let isChainStart: Bool = (idx == 0 || residues[idx - 1].chainIndex != r.chainIndex)
        let isTenTick: Bool = (resNum % 10 == 0)
        guard isChainStart || isTenTick else {continue}

        let x: CGFloat = cellX[idx]
        if isChainStart {lastLabelRightX = -1000.0}
        guard x >= lastLabelRightX + 4.0 else {continue}

        if isChainStart && !isTenTick
        {
          var nearbyTen: Bool = false
          for lookAhead in (idx + 1)..<min(residues.count, idx + 3)
          {
            if residues[lookAhead].chainIndex != r.chainIndex {break}
            if let nextNum: Int = residues[lookAhead].residueSequenceNumber, nextNum % 10 == 0
            {
              nearbyTen = true
              break
            }
          }
          if nearbyTen {continue}
        }

        let label: String = "\(resNum)"
        let size: NSSize = NSString(string: label).size(withAttributes: rulerAttrs)
        var chainEndX: CGFloat = x + size.width + 2.0
        if idx + 1 < residues.count
        {
          for k in idx..<min(residues.count, idx + 5)
          {
            if residues[k].chainIndex != r.chainIndex
            {
              chainEndX = cellX[k] - SequenceStripView.chainHeaderWidth
              break
            }
          }
        }
        if x + size.width <= chainEndX + 2.0
        {
          tickColor.setFill()
          NSRect(x: x + 0.5 * cellWidth - 0.5, y: SequenceStripView.numberRowY + SequenceStripView.numberRowHeight - 2.0, width: 1.0, height: 2.0).fill()
          NSString(string: label).draw(in: NSRect(x: x + 1.0, y: SequenceStripView.numberRowY - 0.5, width: ceil(size.width) + 2.0, height: SequenceStripView.numberRowHeight + 1.0), withAttributes: rulerAttrs)
          lastLabelRightX = x + ceil(size.width) + 2.0
        }
      }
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
        let nameRect: NSRect = NSRect(x: cellX[runStart] + 4.0, y: structureY - 1.0, width: cellX[runEnd] + cellWidth - cellX[runStart] - 8.0, height: SequenceStripView.structureRowHeight + 2.0)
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
      let atomsGatedOff: Bool = areAtomsGatedOff(residue)

      if content == .polymer && residue.hasSequenceBreakBefore
      {
        let breakPath: NSBezierPath = NSBezierPath()
        breakPath.move(to: NSPoint(x: x - 0.5, y: structureY))
        breakPath.line(to: NSPoint(x: x - 0.5, y: letterY + SequenceStripView.letterRowHeight))
        breakPath.lineWidth = 1.0
        let pattern: [CGFloat] = [2.0, 1.5]
        breakPath.setLineDash(pattern, count: 2, phase: 0.0)
        NSColor.systemOrange.withAlphaComponent(0.75).setStroke()
        breakPath.stroke()
      }

      let letterRect: NSRect = NSRect(x: x, y: letterY, width: cellWidth, height: SequenceStripView.letterRowHeight)
      let state: Int = selectionState(of: residue, in: selection)
      if state > 0
      {
        NSColor.selectedContentBackgroundColor.withAlphaComponent(state == 2 ? 1.0 : 0.35).setFill()
        letterRect.fill()
      }
      else if searchMatchIndices.contains(index)
      {
        NSColor.systemYellow.withAlphaComponent(0.32).setFill()
        letterRect.fill()
      }
      else if residue.secondaryStructure == .nucleotide
      {
        let baseTint: NSColor = SequenceStripModel.nucleotideBaseColor(for: residue.residueName, colorSet: dnaColorSet)
        baseTint.withAlphaComponent(index == hoverIndex ? 0.30 : 0.16).setFill()
        letterRect.fill()
      }
      else if residue.secondaryStructure == .monomer
      {
        let monomerTint: NSColor = SequenceStripModel.monomerTintColor(for: residue.residueName)
        monomerTint.withAlphaComponent(index == hoverIndex ? 0.28 : 0.14).setFill()
        letterRect.fill()
      }
      else if index == hoverIndex
      {
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        letterRect.fill()
      }
      if searchMatchIndices.contains(index)
      {
        NSColor.systemYellow.setFill()
        NSRect(x: x, y: letterRect.maxY - 1.5, width: cellWidth, height: 1.5).fill()
      }

      let letterColor: NSColor = state == 2 ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor
      NSString(string: residue.letter).draw(in: letterRect.offsetBy(dx: 0.0, dy: 0.5), withAttributes: [.font: letterFont, .foregroundColor: letterColor, .paragraphStyle: paragraphStyle])

      if residue.disulfidePartner != nil
      {
        let pipColor: NSColor = (state == 2) ? NSColor.systemYellow : NSColor.systemYellow.blended(withFraction: 0.3, of: NSColor.systemOrange) ?? NSColor.systemYellow
        pipColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: x + cellWidth - 3.0, y: letterY + 1.0, width: 2.5, height: 2.5)).fill()
      }
      else if residue.basePairPartner != nil
      {
        let pipColor: NSColor = (state == 2) ? NSColor.white.withAlphaComponent(0.9) : NSColor.systemTeal
        pipColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: x + cellWidth - 3.0, y: letterY + 1.0, width: 2.5, height: 2.5)).fill()
      }
      else if residue.secondaryStructure == .monomer && residue.stereocenter != .achiral
      {
        let pipColor: NSColor
        if state == 2
        {
          pipColor = NSColor.white.withAlphaComponent(0.92)
        }
        else if residue.stereocenter == .plus
        {
          pipColor = NSColor(calibratedRed: 0.14, green: 0.54, blue: 0.94, alpha: 1.0)
        }
        else
        {
          pipColor = NSColor(calibratedRed: 0.94, green: 0.34, blue: 0.16, alpha: 1.0)
        }
        pipColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: x + cellWidth - 3.5, y: letterY + 1.0, width: 3.0, height: 3.0)).fill()
      }

      for lane in content.lanes where !lane.isColorLane
      {
        let laneRect: (y: CGFloat, height: CGFloat) = SequenceStripView.laneRect(lane, content: content)
        let cellRect: NSRect = NSRect(x: x, y: laneRect.y, width: cellWidth, height: laneRect.height)
        NSColor.labelColor.withAlphaComponent(0.08).setFill()
        cellRect.insetBy(dx: 0.0, dy: 2.5).fill()

        let laneAlpha: CGFloat = (lane == .atoms && atomsGatedOff) ? 0.25 : 1.0
        var isFilled: Bool = isOn(lane, residue)
        var isPartial: Bool = false
        if lane == .atoms && !isFilled && !atomsGatedOff && ProteinRibbonSegmentSupport.groupAtomsVisibilityState(residue.node) == nil
        {
          isFilled = true
          isPartial = true
        }
        if isFilled
        {
          let globalScale: CGFloat = (lane == .ribbon ? (drawsRibbonGlobally ? 1.0 : 0.35) : (drawsAtomsGlobally ? 1.0 : 0.35))
          (lane == .ribbon ? NSColor.systemTeal : NSColor.systemOrange).withAlphaComponent(laneAlpha * globalScale).setFill()
          (isPartial ? cellRect.insetBy(dx: 0.0, dy: 2.0) : cellRect).fill()
        }
      }

      for lane in content.lanes where lane.isColorLane
      {
        let colorLane: (y: CGFloat, height: CGFloat) = SequenceStripView.laneRect(lane, content: content)
        let colorRect: NSRect = NSRect(x: x, y: colorLane.y, width: cellWidth, height: colorLane.height)
        let laneAlpha: CGFloat = (lane == .atomColor && atomsGatedOff) ? 0.25 : 1.0
        if let color: NSColor = residueColor(lane, residue)
        {
          color.withAlphaComponent(laneAlpha).setFill()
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
    let y: CGFloat = SequenceStripView.structureRowY(for: content)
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
      let head: CGFloat = min(6.0, 0.4 * (x1 - x0))
      let arrow: NSBezierPath = NSBezierPath()
      arrow.move(to: NSPoint(x: x0 + 1.0, y: middle - 1.5))
      arrow.line(to: NSPoint(x: x1 - head, y: middle - 1.5))
      arrow.line(to: NSPoint(x: x1 - head, y: y + 1.0))
      arrow.line(to: NSPoint(x: x1 - 1.0, y: middle))
      arrow.line(to: NSPoint(x: x1 - head, y: y + height - 1.0))
      arrow.line(to: NSPoint(x: x1 - head, y: middle + 1.5))
      arrow.line(to: NSPoint(x: x0 + 1.0, y: middle + 1.5))
      arrow.close()
      NSColor.systemPurple.withAlphaComponent(0.75).setFill()
      arrow.fill()
    case .monomer:
      NSColor.systemBlue.withAlphaComponent(0.68).setFill()
      NSBezierPath(roundedRect: NSRect(x: x0 + 1.0, y: middle - 2.0, width: max(2.0, x1 - x0 - 2.0), height: 4.0), xRadius: 2.0, yRadius: 2.0).fill()
    case .group:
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
    if y < SequenceStripView.letterRowY(for: content)
    {
      return .structure
    }
    if y < SequenceStripView.laneY(for: content) - 1.0
    {
      return .letters
    }
    var hitLane: SequenceStripLane = content.lanes[0]
    for lane in content.lanes where y >= SequenceStripView.laneRect(lane, content: content).y - 0.5
    {
      hitLane = lane
    }
    return .lane(hitLane)
  }

  private func chainHeaderIndex(at point: NSPoint) -> Int?
  {
    guard content == .polymer else {return nil}
    for (idx, header) in chainHeaders.enumerated() where header.rect.contains(point)
    {
      return idx
    }
    return nil
  }

  /// The cell at x; 'clamped' returns the nearest cell when x is between chains or outside the sequence
  private func index(atX x: CGFloat, clamped: Bool) -> Int
  {
    guard !cellX.isEmpty else {return -1}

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
    if clamped {return low}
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

  private func chainRange(containing index: Int) -> ClosedRange<Int>
  {
    var first: Int = index
    var last: Int = index
    while first > 0 && residues[first - 1].chainIndex == residues[index].chainIndex {first -= 1}
    while last + 1 < residues.count && residues[last + 1].chainIndex == residues[index].chainIndex {last += 1}
    return first...last
  }

  // MARK: Mouse
  // =====================================================================

  override func mouseDown(with event: NSEvent)
  {
    guard isEnabled, !residues.isEmpty else {return}

    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let toggling: Bool = event.modifierFlags.contains(.command)
    let extending: Bool = event.modifierFlags.contains(.shift)

    if let headerIdx: Int = chainHeaderIndex(at: point)
    {
      let header: ChainHeaderLayout = chainHeaders[headerIdx]
      let nodes: Set<SKAtomTreeNode> = Set(residues[header.firstCellIndex...header.lastCellIndex].map{$0.node})
      let base: Set<SKAtomTreeNode> = (toggling || extending) ? selectedNodes : []
      selectionAnchor = header.firstCellIndex
      delegate?.sequenceStrip(self, select: (toggling && nodes.isSubset(of: base)) ? base.subtracting(nodes) : base.union(nodes))
      return
    }

    let hitIndex: Int = index(atX: point.x, clamped: false)

    switch row(atY: point.y)
    {
    case .structure:
      guard hitIndex >= 0 else
      {
        beginSelection(anchor: nil, toggling: toggling)
        return
      }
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
      let on: Bool = !isOn(lane, residues[hitIndex])
      dragMode = .paint(lane: lane, anchor: hitIndex, on: on, painted: [])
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
  private var menuSegmentNodes: [SKAtomTreeNode] = []
  private var menuChainNodes: [SKAtomTreeNode] = []
  private var menuBasePairNodes: [SKAtomTreeNode] = []
  private var menuScopeTitle: String = ""

  override func menu(for event: NSEvent) -> NSMenu?
  {
    guard isEnabled else {return nil}
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)

    let headerIdx: Int? = chainHeaderIndex(at: point)
    let hitIndex: Int = (headerIdx == nil) ? index(atX: point.x, clamped: false) : -1

    menuSegmentNodes = []
    menuChainNodes = []
    menuBasePairNodes = []
    menuScopeTitle = ""

    if let hIdx: Int = headerIdx
    {
      let header: ChainHeaderLayout = chainHeaders[hIdx]
      menuTargets = residues[header.firstCellIndex...header.lastCellIndex].map{$0.node}
      menuChainNodes = menuTargets
      let isStrandHeader: Bool = residues[header.firstCellIndex].secondaryStructure == .nucleotide
      if isStrandHeader
      {
        menuScopeTitle = header.chainLabel.isEmpty ? NSLocalizedString("Strand", comment: "") : String(format: NSLocalizedString("Strand %@", comment: ""), header.chainLabel)
      }
      else
      {
        menuScopeTitle = header.chainLabel.isEmpty ? NSLocalizedString("Chain", comment: "") : String(format: NSLocalizedString("Chain %@", comment: ""), header.chainLabel)
      }
    }
    else if hitIndex >= 0
    {
      menuTargets = colorTargets(at: hitIndex)
      if content == .polymer
      {
        let segRange: ClosedRange<Int> = segmentRange(containing: hitIndex)
        menuSegmentNodes = residues[segRange].map{$0.node}
        let chRange: ClosedRange<Int> = chainRange(containing: hitIndex)
        menuChainNodes = residues[chRange].map{$0.node}
        if let partnerNode: SKAtomTreeNode = residues[hitIndex].basePairPartnerNode
        {
          menuBasePairNodes = [residues[hitIndex].node, partnerNode]
        }
        menuScopeTitle = menuTargets.count > 1
          ? String(format: NSLocalizedString("Selection (%d)", comment: ""), menuTargets.count)
          : residues[hitIndex].name
      }
    }
    else
    {
      menuTargets = []
    }

    let targetSet: Set<SKAtomTreeNode> = Set(menuTargets)
    let targetResidues: [SequenceStripResidue] = residues.filter{targetSet.contains($0.node)}
    let isNucleotide: Bool = (hitIndex >= 0 && residues[hitIndex].secondaryStructure == .nucleotide)
      || (!targetResidues.isEmpty && targetResidues.allSatisfy{$0.secondaryStructure == .nucleotide})
      || (!residues.isEmpty && residues.allSatisfy{$0.secondaryStructure == .nucleotide})
    let isMonomer: Bool = (hitIndex >= 0 && residues[hitIndex].secondaryStructure == .monomer)
      || (!targetResidues.isEmpty && targetResidues.allSatisfy{$0.secondaryStructure == .monomer})
      || (!residues.isEmpty && residues.allSatisfy{$0.secondaryStructure == .monomer})

    let menu: NSMenu = NSMenu()
    menu.autoenablesItems = false

    if content == .polymer
    {
      if hitIndex >= 0 && !menuBasePairNodes.isEmpty,
         let partnerLabel: String = residues[hitIndex].basePairPartner
      {
        let bondSuffix: String = residues[hitIndex].basePairBondLabel.map{" (\($0))"} ?? ""
        let bpItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Select Base Pair with %@%@", comment: ""), partnerLabel, bondSuffix), action: #selector(selectBasePairFromMenu(_:)), keyEquivalent: "")
        bpItem.target = self
        menu.addItem(bpItem)
      }
      if hitIndex >= 0 && !isNucleotide
      {
        let ssName: String
        switch residues[hitIndex].secondaryStructure
        {
        case .helix: ssName = NSLocalizedString("Alpha-helix", comment: "")
        case .sheet: ssName = NSLocalizedString("Beta-sheet", comment: "")
        case .coil: ssName = NSLocalizedString("Coil", comment: "")
        case .nucleotide: ssName = NSLocalizedString("Strand", comment: "")
        case .monomer: ssName = NSLocalizedString("Polymer Chain", comment: "")
        case .group, .none: ssName = NSLocalizedString("Segment", comment: "")
        }
        let selectSegItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Select %@ (%d)", comment: ""), ssName, menuSegmentNodes.count), action: #selector(selectSegmentFromMenu(_:)), keyEquivalent: "")
        selectSegItem.target = self
        menu.addItem(selectSegItem)
      }
      if !menuChainNodes.isEmpty
      {
        let label: String = (headerIdx.map{chainHeaders[$0].chainLabel} ?? (hitIndex >= 0 ? residues[hitIndex].chainLabel : ""))
        let chainTitle: String
        if isNucleotide
        {
          chainTitle = label.isEmpty ? String(format: NSLocalizedString("Select Strand (%d nt)", comment: ""), menuChainNodes.count) : String(format: NSLocalizedString("Select Strand %@ (%d nt)", comment: ""), label, menuChainNodes.count)
        }
        else
        {
          chainTitle = label.isEmpty ? NSLocalizedString("Select Chain", comment: "") : String(format: NSLocalizedString("Select Chain %@", comment: ""), label)
        }
        let selectChainItem: NSMenuItem = NSMenuItem(title: chainTitle, action: #selector(selectChainFromMenu(_:)), keyEquivalent: "")
        selectChainItem.target = self
        menu.addItem(selectChainItem)
      }

      if !menuTargets.isEmpty
      {
        if !menu.items.isEmpty {menu.addItem(NSMenuItem.separator())}

        let focusItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Focus Camera on %@", comment: ""), menuScopeTitle), action: #selector(focusCameraFromMenu(_:)), keyEquivalent: "")
        focusItem.target = self
        menu.addItem(focusItem)

        menu.addItem(NSMenuItem.separator())

        let sidechainTitle: String = isNucleotide
          ? NSLocalizedString("Show Nucleobase Atoms", comment: "")
          : NSLocalizedString("Show Sidechain Atoms", comment: "")
        let showSidechainsItem: NSMenuItem = NSMenuItem(title: sidechainTitle, action: #selector(showSidechainsFromMenu(_:)), keyEquivalent: "")
        showSidechainsItem.target = self
        menu.addItem(showSidechainsItem)

        let showAtomsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Atoms", comment: ""), action: #selector(showTargetAtomsFromMenu(_:)), keyEquivalent: "")
        showAtomsItem.target = self
        menu.addItem(showAtomsItem)

        let hideAtomsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Hide Atoms", comment: ""), action: #selector(hideTargetAtomsFromMenu(_:)), keyEquivalent: "")
        hideAtomsItem.target = self
        menu.addItem(hideAtomsItem)

        menu.addItem(NSMenuItem.separator())

        let isolateItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Show Only %@", comment: ""), menuScopeTitle), action: #selector(isolateRibbonFromMenu(_:)), keyEquivalent: "")
        isolateItem.target = self
        menu.addItem(isolateItem)

        let showAllTitle: String
        if isNucleotide
        {
          showAllTitle = NSLocalizedString("Show Entire Nucleic Acid", comment: "")
        }
        else if isMonomer
        {
          showAllTitle = NSLocalizedString("Show Entire Polymer", comment: "")
        }
        else
        {
          showAllTitle = NSLocalizedString("Show Entire Protein", comment: "")
        }
        let showAllItem: NSMenuItem = NSMenuItem(title: showAllTitle, action: #selector(showAllRibbonFromMenu(_:)), keyEquivalent: "")
        showAllItem.target = self
        menu.addItem(showAllItem)

        menu.addItem(NSMenuItem.separator())
      }
    }
    else if !menuTargets.isEmpty
    {
      let focusItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Focus Camera on Selection", comment: ""), action: #selector(focusCameraFromMenu(_:)), keyEquivalent: "")
      focusItem.target = self
      menu.addItem(focusItem)
      menu.addItem(NSMenuItem.separator())
    }

    let entries: [(title: String, lane: SequenceStripLane, isReset: Bool)] = [
      (NSLocalizedString("Set Ribbon Color…", comment: ""), .ribbonColor, false),
      (NSLocalizedString("Reset Ribbon Color", comment: ""), .ribbonColor, true),
      (NSLocalizedString("Set Atom Color…", comment: ""), .atomColor, false),
      (NSLocalizedString("Reset Atom Color", comment: ""), .atomColor, true)]
    for entry in entries where !menuTargets.isEmpty && content.lanes.contains(entry.lane)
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

    if content == .polymer
    {
      if !menu.items.isEmpty {menu.addItem(NSMenuItem.separator())}
      let colorSchemeMenu: NSMenu = NSMenu()
      let byChainTitle: String = isNucleotide ? NSLocalizedString("By Strand", comment: "") : NSLocalizedString("By Chain", comment: "")
      let byChainItem: NSMenuItem = NSMenuItem(title: byChainTitle, action: #selector(colorRibbonByChainFromMenu(_:)), keyEquivalent: "")
      byChainItem.target = self
      colorSchemeMenu.addItem(byChainItem)

      let rainbowTitle: String
      if isNucleotide
      {
        rainbowTitle = NSLocalizedString("Rainbow (5' → 3')", comment: "")
      }
      else if isMonomer
      {
        rainbowTitle = NSLocalizedString("Rainbow (End → End)", comment: "")
      }
      else
      {
        rainbowTitle = NSLocalizedString("Rainbow (N → C)", comment: "")
      }
      let rainbowItem: NSMenuItem = NSMenuItem(title: rainbowTitle, action: #selector(colorRibbonRainbowFromMenu(_:)), keyEquivalent: "")
      rainbowItem.target = self
      colorSchemeMenu.addItem(rainbowItem)

      if isNucleotide
      {
        let byBaseItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("By Base Type (A/T/G/C/U)", comment: ""), action: #selector(colorRibbonByBaseTypeFromMenu(_:)), keyEquivalent: "")
        byBaseItem.target = self
        colorSchemeMenu.addItem(byBaseItem)

        let byPurineItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("By Purine / Pyrimidine", comment: ""), action: #selector(colorRibbonByPurinePyrimidineFromMenu(_:)), keyEquivalent: "")
        byPurineItem.target = self
        colorSchemeMenu.addItem(byPurineItem)
      }
      else if !isMonomer
      {
        let hydroItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("By Hydrophobicity", comment: ""), action: #selector(colorRibbonHydrophobicityFromMenu(_:)), keyEquivalent: "")
        hydroItem.target = self
        colorSchemeMenu.addItem(hydroItem)
      }

      colorSchemeMenu.addItem(NSMenuItem.separator())
      let resetAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset All Ribbon Colors", comment: ""), action: #selector(resetAllRibbonColorsFromMenu(_:)), keyEquivalent: "")
      resetAllItem.target = self
      colorSchemeMenu.addItem(resetAllItem)

      let schemeParent: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color Ribbon", comment: ""), action: nil, keyEquivalent: "")
      schemeParent.submenu = colorSchemeMenu
      menu.addItem(schemeParent)
    }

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

  @objc private func focusCameraFromMenu(_ sender: NSMenuItem)
  {
    guard !menuTargets.isEmpty else {return}
    delegate?.sequenceStrip(self, focusCameraOn: menuTargets)
  }

  @objc private func selectBasePairFromMenu(_ sender: NSMenuItem)
  {
    guard !menuBasePairNodes.isEmpty else {return}
    delegate?.sequenceStrip(self, select: Set(menuBasePairNodes))
  }

  @objc private func selectSegmentFromMenu(_ sender: NSMenuItem)
  {
    guard !menuSegmentNodes.isEmpty else {return}
    delegate?.sequenceStrip(self, select: Set(menuSegmentNodes))
  }

  @objc private func selectChainFromMenu(_ sender: NSMenuItem)
  {
    guard !menuChainNodes.isEmpty else {return}
    delegate?.sequenceStrip(self, select: Set(menuChainNodes))
  }

  @objc private func showSidechainsFromMenu(_ sender: NSMenuItem)
  {
    guard !menuTargets.isEmpty else {return}
    delegate?.sequenceStrip(self, showSidechainsFor: menuTargets)
  }

  @objc private func showTargetAtomsFromMenu(_ sender: NSMenuItem)
  {
    guard !menuTargets.isEmpty else {return}
    delegate?.sequenceStrip(self, setAtomsVisible: true, for: menuTargets)
  }

  @objc private func hideTargetAtomsFromMenu(_ sender: NSMenuItem)
  {
    guard !menuTargets.isEmpty else {return}
    delegate?.sequenceStrip(self, setAtomsVisible: false, for: menuTargets)
  }

  @objc private func isolateRibbonFromMenu(_ sender: NSMenuItem)
  {
    guard !menuTargets.isEmpty else {return}
    delegate?.sequenceStrip(self, isolateRibbon: Set(menuTargets), actionTitle: String(format: NSLocalizedString("Show Only %@", comment: ""), menuScopeTitle))
  }

  @objc private func showAllRibbonFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripShowAllRibbon(self)
  }

  @objc private func colorRibbonByChainFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStrip(self, applyRibbonColorScheme: .byChain, to: menuTargets)
  }

  @objc private func colorRibbonRainbowFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStrip(self, applyRibbonColorScheme: .rainbow, to: menuTargets)
  }

  @objc private func colorRibbonHydrophobicityFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStrip(self, applyRibbonColorScheme: .hydrophobicity, to: menuTargets)
  }

  @objc private func colorRibbonByBaseTypeFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStrip(self, applyRibbonColorScheme: .byBaseType, to: menuTargets)
  }

  @objc private func colorRibbonByPurinePyrimidineFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStrip(self, applyRibbonColorScheme: .byPurinePyrimidine, to: menuTargets)
  }

  @objc private func resetAllRibbonColorsFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripResetAllRibbonColors(self)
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
    guard case .paint(let lane, let anchor, let on, var painted) = dragMode else {return}
    let range: ClosedRange<Int> = min(anchor, index)...max(anchor, index)

    var toPaint: [SKAtomTreeNode] = []
    var toRestore: [SKAtomTreeNode] = []
    for (residueIndex, residue) in residues.enumerated()
    {
      if range.contains(residueIndex)
      {
        if !painted.contains(residueIndex)
        {
          painted.insert(residueIndex)
          toPaint.append(residue.node)
        }
      }
      else if painted.contains(residueIndex)
      {
        painted.remove(residueIndex)
        toRestore.append(residue.node)
      }
    }
    dragMode = .paint(lane: lane, anchor: anchor, on: on, painted: painted)
    if !toPaint.isEmpty
    {
      delegate?.sequenceStrip(self, paint: lane, nodes: toPaint, on: on)
    }
    if !toRestore.isEmpty
    {
      delegate?.sequenceStrip(self, restoreOriginal: lane, nodes: toRestore)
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
    if let headerIdx: Int = chainHeaderIndex(at: point)
    {
      setHover(cellIndex: nil, chainHeaderIndex: headerIdx)
      return
    }
    let idx: Int = index(atX: point.x, clamped: false)
    setHover(cellIndex: idx >= 0 ? idx : nil, chainHeaderIndex: nil)
  }

  override func mouseExited(with event: NSEvent)
  {
    setHover(cellIndex: nil, chainHeaderIndex: nil)
  }

  private func setHover(cellIndex newCellIndex: Int?, chainHeaderIndex newHeaderIndex: Int?)
  {
    guard newCellIndex != hoverIndex || newHeaderIndex != hoverChainHeaderIndex else {return}
    hoverIndex = newCellIndex
    hoverChainHeaderIndex = newHeaderIndex
    if let hIdx: Int = newHeaderIndex, hIdx < chainHeaders.count
    {
      let header: ChainHeaderLayout = chainHeaders[hIdx]
      let count: Int = header.lastCellIndex - header.firstCellIndex + 1
      let isStrand: Bool = header.firstCellIndex < residues.count && residues[header.firstCellIndex].secondaryStructure == .nucleotide
      if isStrand
      {
        let title: String = header.chainLabel.isEmpty ? NSLocalizedString("Strand", comment: "") : String(format: NSLocalizedString("Strand %@", comment: ""), header.chainLabel)
        delegate?.sequenceStrip(self, hoverText: String(format: NSLocalizedString("%@ · %d nt (5'→3')", comment: ""), title, count))
      }
      else
      {
        let title: String = header.chainLabel.isEmpty ? NSLocalizedString("Chain", comment: "") : String(format: NSLocalizedString("Chain %@", comment: ""), header.chainLabel)
        delegate?.sequenceStrip(self, hoverText: String(format: NSLocalizedString("%@ · %d res", comment: ""), title, count))
      }
    }
    else
    {
      delegate?.sequenceStrip(self, hover: newCellIndex.map{residues[$0]})
    }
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
