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

// MARK: - Zeolite / ZIF / Perovskite Tiles Bar
// =====================================================================

protocol SequenceStripTilesViewDelegate: AnyObject
{
  func sequenceStripTiles(_ view: SequenceStripTilesView, select nodes: Set<SKAtomTreeNode>)
  func sequenceStripTiles(_ view: SequenceStripTilesView, isolate nodes: Set<SKAtomTreeNode>, actionTitle: String)
  func sequenceStripTilesShowAllAtoms(_ view: SequenceStripTilesView)
  func sequenceStripTiles(_ view: SequenceStripTilesView, pickColorFor nodes: [SKAtomTreeNode])
  func sequenceStripTiles(_ view: SequenceStripTilesView, resetColorFor nodes: [SKAtomTreeNode])
  func sequenceStripTiles(_ view: SequenceStripTilesView, hover text: String)
  func sequenceStripTiles(_ view: SequenceStripTilesView, focusCameraOn nodes: [SKAtomTreeNode])
  func sequenceStripTilesToggleAllPolyhedra(_ view: SequenceStripTilesView)
  func sequenceStripTiles(_ view: SequenceStripTilesView, togglePolyhedronForType typeIndex: Int)
  func sequenceStripTiles(_ view: SequenceStripTilesView, isolatePolyhedronForType typeIndex: Int)
  func sequenceStripTiles(_ view: SequenceStripTilesView, pickPolyhedronColorForType typeIndex: Int)
  func sequenceStripTiles(_ view: SequenceStripTilesView, resetPolyhedronColorForType typeIndex: Int)
  func sequenceStripTiles(_ view: SequenceStripTilesView, setPolyhedraOpacity opacity: Double)
  func sequenceStripTilesTogglePolyhedraClipToUnitCell(_ view: SequenceStripTilesView)
  func sequenceStripTilesPolyhedraState(_ view: SequenceStripTilesView) -> (isDrawing: Bool, opacity: Double, clipToUnitCell: Bool)
}

/// Horizontal row of clickable cage/tile pills for zeolite/ZIF natural tilings and perovskite octahedra.
final class SequenceStripTilesView: NSView
{
  static let rowHeight: CGFloat = 20.0
  private static let pillHeight: CGFloat = 16.0
  private static let pillY: CGFloat = 2.0
  private static let pillSpacing: CGFloat = 4.0
  private static let pillLeadingPadding: CGFloat = 5.0
  private static let pillTrailingPadding: CGFloat = 6.0
  private static let swatchDiameter: CGFloat = 7.0
  private static let swatchTextGap: CGFloat = 4.0
  private static let swatchHitWidth: CGFloat = pillLeadingPadding + swatchDiameter + swatchTextGap

  weak var delegate: SequenceStripTilesViewDelegate?
  var isEnabled: Bool = true

  private var items: [SequenceStripTileItem] = []
  private var pillRects: [NSRect] = []
  private var selectedNodes: Set<SKAtomTreeNode> = []
  private var tilingSignature: String = ""
  private var polyhedraMode: SequenceStripPolyhedraMode = .zeoliteTiles
  private var hoverIndex: Int? = nil
  private var hoverOnSwatch: Bool = false
  private var trackingArea: NSTrackingArea? = nil

  override var isFlipped: Bool {return true}
  override var acceptsFirstResponder: Bool {return false}
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {return true}

  func setItems(_ newItems: [SequenceStripTileItem], signature: String, mode: SequenceStripPolyhedraMode = .zeoliteTiles, selectedNodes newSelection: Set<SKAtomTreeNode>)
  {
    items = newItems
    tilingSignature = signature
    polyhedraMode = mode
    selectedNodes = newSelection
    pillRects = []
    pillRects.reserveCapacity(items.count)

    let font: NSFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
    let attributes: [NSAttributedString.Key: Any] = [.font: font]
    var x: CGFloat = 4.0
    for item in items
    {
      let textSize: NSSize = NSString(string: item.title).size(withAttributes: attributes)
      let width: CGFloat = SequenceStripTilesView.swatchHitWidth + ceil(textSize.width) + SequenceStripTilesView.pillTrailingPadding
      pillRects.append(NSRect(x: x, y: SequenceStripTilesView.pillY, width: width, height: SequenceStripTilesView.pillHeight))
      x += width + SequenceStripTilesView.pillSpacing
    }
    if let h: Int = hoverIndex, h >= items.count
    {
      hoverIndex = nil
      hoverOnSwatch = false
    }
    self.setFrameSize(NSSize(width: max(x + 4.0, 20.0), height: SequenceStripTilesView.rowHeight))
    self.needsDisplay = true
  }

  func setSelectedNodes(_ newSelection: Set<SKAtomTreeNode>)
  {
    selectedNodes = newSelection
    self.needsDisplay = true
  }

  private func hitTest(at point: NSPoint) -> (index: Int, inSwatch: Bool)?
  {
    for (index, rect) in pillRects.enumerated() where rect.contains(point)
    {
      let inSwatch: Bool = point.x <= rect.minX + SequenceStripTilesView.swatchHitWidth
      return (index, inSwatch)
    }
    return nil
  }

  private func hitIndex(at point: NSPoint) -> Int?
  {
    return hitTest(at: point)?.index
  }

  /// 2: all atoms of this tile type are selected, 1: some are selected, 0: none are selected
  private func selectionState(of item: SequenceStripTileItem) -> Int
  {
    guard !selectedNodes.isEmpty, !item.nodes.isEmpty else {return 0}
    var selectedCount: Int = 0
    for node in item.nodes
    {
      var current: SKAtomTreeNode? = node
      var isSel: Bool = false
      while let c: SKAtomTreeNode = current, c.parentNode != nil
      {
        if selectedNodes.contains(c) {isSel = true; break}
        current = c.parentNode
      }
      if isSel {selectedCount += 1}
    }
    if selectedCount == 0 {return 0}
    return selectedCount == item.nodes.count ? 2 : 1
  }

  override func draw(_ dirtyRect: NSRect)
  {
    guard !items.isEmpty else {return}
    let font: NSFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
    let paragraphStyle: NSMutableParagraphStyle = NSMutableParagraphStyle()
    paragraphStyle.alignment = .left

    for (index, item) in items.enumerated()
    {
      let rect: NSRect = pillRects[index]
      guard rect.intersects(dirtyRect) else {continue}

      let state: Int = selectionState(of: item)
      let isHovered: Bool = (hoverIndex == index)
      let path: NSBezierPath = NSBezierPath(roundedRect: rect, xRadius: 4.0, yRadius: 4.0)

      if state == 2
      {
        NSColor.selectedContentBackgroundColor.setFill()
        path.fill()
      }
      else
      {
        let fillAlpha: CGFloat = state == 1 ? 0.30 : (item.isPolyhedronVisible ? 0.24 : (isHovered ? 0.22 : 0.12))
        item.accentColor.withAlphaComponent(fillAlpha).setFill()
        path.fill()

        let strokeAlpha: CGFloat = state == 1 ? 0.85 : (item.isPolyhedronVisible ? 0.80 : (isHovered ? 0.65 : 0.40))
        item.accentColor.withAlphaComponent(strokeAlpha).setStroke()
        path.lineWidth = (state == 1 || item.isPolyhedronVisible) ? 1.15 : 0.75
        path.stroke()
      }

      let d: CGFloat = SequenceStripTilesView.swatchDiameter
      let swatchRect: NSRect = NSRect(x: rect.minX + SequenceStripTilesView.pillLeadingPadding, y: rect.midY - 0.5 * d, width: d, height: d)
      let swatchPath: NSBezierPath = NSBezierPath(ovalIn: swatchRect)
      if item.isPolyhedronVisible
      {
        item.accentColor.setFill()
        swatchPath.fill()
        let ringColor: NSColor = (state == 2) ? NSColor.white.withAlphaComponent(0.9) : NSColor.labelColor.withAlphaComponent(0.35)
        ringColor.setStroke()
        swatchPath.lineWidth = 0.85
        swatchPath.stroke()
      }
      else
      {
        if isHovered && hoverOnSwatch
        {
          item.accentColor.withAlphaComponent(0.35).setFill()
          swatchPath.fill()
        }
        let ringColor: NSColor = (state == 2) ? NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.85) : item.accentColor.withAlphaComponent(0.85)
        ringColor.setStroke()
        swatchPath.lineWidth = 1.1
        swatchPath.stroke()
      }

      let textColor: NSColor = state == 2 ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor
      let textX: CGFloat = rect.minX + SequenceStripTilesView.swatchHitWidth
      let textRect: NSRect = NSRect(x: textX, y: rect.minY + 1.5, width: rect.maxX - textX - SequenceStripTilesView.pillTrailingPadding + 1.0, height: rect.height - 2.0)
      NSString(string: item.title).draw(in: textRect, withAttributes: [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraphStyle])
    }
  }

  override func mouseDown(with event: NSEvent)
  {
    guard isEnabled, !items.isEmpty else {return}
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let toggling: Bool = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.shift)

    guard let hit: (index: Int, inSwatch: Bool) = hitTest(at: point) else
    {
      if !toggling {delegate?.sequenceStripTiles(self, select: [])}
      return
    }
    let item: SequenceStripTileItem = items[hit.index]
    if hit.inSwatch
    {
      delegate?.sequenceStripTiles(self, togglePolyhedronForType: item.tileTypeIndex)
      return
    }
    if toggling
    {
      let next: Set<SKAtomTreeNode> = item.nodes.isSubset(of: selectedNodes) ? selectedNodes.subtracting(item.nodes) : selectedNodes.union(item.nodes)
      delegate?.sequenceStripTiles(self, select: next)
    }
    else
    {
      delegate?.sequenceStripTiles(self, select: item.nodes)
    }
  }

  private var menuItemTarget: SequenceStripTileItem? = nil

  override func menu(for event: NSEvent) -> NSMenu?
  {
    guard isEnabled, !items.isEmpty else {return nil}
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let hit: Int? = hitIndex(at: point)
    menuItemTarget = hit.map{items[$0]}

    let menu: NSMenu = NSMenu()
    menu.autoenablesItems = false

    let polyState: (isDrawing: Bool, opacity: Double, clipToUnitCell: Bool) = delegate?.sequenceStripTilesPolyhedraState(self) ?? (false, 0.35, false)

    let toggleAllTitle: String = polyState.isDrawing
      ? String(format: NSLocalizedString("Hide %@", comment: ""), polyhedraMode.plural3DTitle)
      : String(format: NSLocalizedString("Show %@", comment: ""), polyhedraMode.plural3DTitle)
    let toggleAllItem: NSMenuItem = NSMenuItem(title: toggleAllTitle, action: #selector(toggleAllPolyhedraFromMenu(_:)), keyEquivalent: "")
    toggleAllItem.target = self
    menu.addItem(toggleAllItem)

    if let item: SequenceStripTileItem = menuItemTarget
    {
      let toggleOneTitle: String = item.isPolyhedronVisible
        ? String(format: NSLocalizedString("Hide 3D %@", comment: ""), item.title)
        : String(format: NSLocalizedString("Show 3D %@", comment: ""), item.title)
      let toggleOneItem: NSMenuItem = NSMenuItem(title: toggleOneTitle, action: #selector(toggleSinglePolyhedronFromMenu(_:)), keyEquivalent: "")
      toggleOneItem.target = self
      menu.addItem(toggleOneItem)

      if items.count > 1
      {
        let isolatePolyItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Show Only 3D %@", comment: ""), item.title), action: #selector(isolateSinglePolyhedronFromMenu(_:)), keyEquivalent: "")
        isolatePolyItem.target = self
        menu.addItem(isolatePolyItem)
      }

      let polyColorItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Set %@…", comment: ""), polyhedraMode.colorItemLabel), action: #selector(setPolyhedronColorFromMenu(_:)), keyEquivalent: "")
      polyColorItem.target = self
      menu.addItem(polyColorItem)

      let resetPolyColorItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Reset %@", comment: ""), polyhedraMode.colorItemLabel), action: #selector(resetPolyhedronColorFromMenu(_:)), keyEquivalent: "")
      resetPolyColorItem.target = self
      menu.addItem(resetPolyColorItem)
    }

    let opacityMenu: NSMenu = NSMenu()
    let opacityPresets: [(String, Double)] = [("15%", 0.15), ("25%", 0.25), ("35%", 0.35), ("50%", 0.50), ("70%", 0.70)]
    for (label, value) in opacityPresets
    {
      let entry: NSMenuItem = NSMenuItem(title: label, action: #selector(setPolyhedraOpacityFromMenu(_:)), keyEquivalent: "")
      entry.target = self
      entry.representedObject = value
      entry.state = abs(polyState.opacity - value) < 0.03 ? .on : .off
      opacityMenu.addItem(entry)
    }
    let opacityParent: NSMenuItem = NSMenuItem(title: NSLocalizedString("Polyhedra Opacity", comment: ""), action: nil, keyEquivalent: "")
    opacityParent.submenu = opacityMenu
    menu.addItem(opacityParent)

    let clipItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Clip Polyhedra to Unit Cell", comment: ""), action: #selector(togglePolyhedraClipFromMenu(_:)), keyEquivalent: "")
    clipItem.target = self
    clipItem.state = polyState.clipToUnitCell ? .on : .off
    menu.addItem(clipItem)

    if let item: SequenceStripTileItem = menuItemTarget
    {
      menu.addItem(NSMenuItem.separator())

      let selectAllItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Select %@", comment: ""), item.title), action: #selector(selectTileTypeFromMenu(_:)), keyEquivalent: "")
      selectAllItem.target = self
      menu.addItem(selectAllItem)

      let focusItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Focus Camera on %@", comment: ""), item.title), action: #selector(focusTileFromMenu(_:)), keyEquivalent: "")
      focusItem.target = self
      menu.addItem(focusItem)

      if item.hasDistinctInstances && item.instanceNodes.count > 1
      {
        let selectOneMenu: NSMenu = NSMenu()
        let isolateOneMenu: NSMenu = NSMenu()
        for (idx, _) in item.instanceNodes.enumerated()
        {
          let label: String = String(format: "%@ %d", polyhedraMode.singularName, idx + 1)
          let selEntry: NSMenuItem = NSMenuItem(title: label, action: #selector(selectSingleInstanceFromMenu(_:)), keyEquivalent: "")
          selEntry.target = self
          selEntry.tag = idx
          selectOneMenu.addItem(selEntry)

          let isoEntry: NSMenuItem = NSMenuItem(title: label, action: #selector(isolateSingleInstanceFromMenu(_:)), keyEquivalent: "")
          isoEntry.target = self
          isoEntry.tag = idx
          isolateOneMenu.addItem(isoEntry)
        }
        let selectOneParent: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Select Individual %@", comment: ""), polyhedraMode.singularName), action: nil, keyEquivalent: "")
        selectOneParent.submenu = selectOneMenu
        menu.addItem(selectOneParent)

        let isolateOneParent: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Show Only Individual %@", comment: ""), polyhedraMode.singularName), action: nil, keyEquivalent: "")
        isolateOneParent.submenu = isolateOneMenu
        menu.addItem(isolateOneParent)
      }

      menu.addItem(NSMenuItem.separator())

      let isolateTypeItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Show Only %@", comment: ""), item.title), action: #selector(isolateTileTypeFromMenu(_:)), keyEquivalent: "")
      isolateTypeItem.target = self
      menu.addItem(isolateTypeItem)

      let showAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Atoms", comment: ""), action: #selector(showAllAtomsFromMenu(_:)), keyEquivalent: "")
      showAllItem.target = self
      menu.addItem(showAllItem)

      menu.addItem(NSMenuItem.separator())

      let colorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Atom Color…", comment: ""), action: #selector(setTileColorFromMenu(_:)), keyEquivalent: "")
      colorItem.target = self
      menu.addItem(colorItem)

      let resetColorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset Atom Color", comment: ""), action: #selector(resetTileColorFromMenu(_:)), keyEquivalent: "")
      resetColorItem.target = self
      resetColorItem.isEnabled = item.nodes.contains(where: {$0.representedObject.colorOverride != nil})
      menu.addItem(resetColorItem)
    }

    if !tilingSignature.isEmpty
    {
      if !menu.items.isEmpty {menu.addItem(NSMenuItem.separator())}
      let copyItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Copy Tiling (%@)", comment: ""), tilingSignature), action: #selector(copyTilingSignatureFromMenu(_:)), keyEquivalent: "")
      copyItem.target = self
      menu.addItem(copyItem)
    }

    return menu.items.isEmpty ? nil : menu
  }

  @objc private func toggleAllPolyhedraFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripTilesToggleAllPolyhedra(self)
  }

  @objc private func toggleSinglePolyhedronFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, togglePolyhedronForType: item.tileTypeIndex)
  }

  @objc private func isolateSinglePolyhedronFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, isolatePolyhedronForType: item.tileTypeIndex)
  }

  @objc private func setPolyhedronColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, pickPolyhedronColorForType: item.tileTypeIndex)
  }

  @objc private func resetPolyhedronColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, resetPolyhedronColorForType: item.tileTypeIndex)
  }

  @objc private func setPolyhedraOpacityFromMenu(_ sender: NSMenuItem)
  {
    guard let opacity: Double = sender.representedObject as? Double else {return}
    delegate?.sequenceStripTiles(self, setPolyhedraOpacity: opacity)
  }

  @objc private func togglePolyhedraClipFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripTilesTogglePolyhedraClipToUnitCell(self)
  }

  @objc private func selectTileTypeFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, select: item.nodes)
  }

  @objc private func focusTileFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, focusCameraOn: Array(item.nodes))
  }

  @objc private func selectSingleInstanceFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget, sender.tag >= 0, sender.tag < item.instanceNodes.count else {return}
    delegate?.sequenceStripTiles(self, select: item.instanceNodes[sender.tag])
  }

  @objc private func isolateTileTypeFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, isolate: item.nodes, actionTitle: String(format: NSLocalizedString("Show Only %@", comment: ""), item.title))
  }

  @objc private func isolateSingleInstanceFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget, sender.tag >= 0, sender.tag < item.instanceNodes.count else {return}
    delegate?.sequenceStripTiles(self, isolate: item.instanceNodes[sender.tag], actionTitle: String(format: NSLocalizedString("Show Only %@", comment: ""), polyhedraMode.singularName))
  }

  @objc private func showAllAtomsFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripTilesShowAllAtoms(self)
  }

  @objc private func setTileColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, pickColorFor: Array(item.nodes))
  }

  @objc private func resetTileColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, resetColorFor: Array(item.nodes))
  }

  @objc private func copyTilingSignatureFromMenu(_ sender: NSMenuItem)
  {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(tilingSignature, forType: .string)
  }

  // MARK: Hover
  // =====================================================================

  override func updateTrackingAreas()
  {
    super.updateTrackingAreas()
    if let existing: NSTrackingArea = trackingArea {self.removeTrackingArea(existing)}
    let area: NSTrackingArea = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
    self.addTrackingArea(area)
    trackingArea = area
  }

  override func mouseMoved(with event: NSEvent)
  {
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let hit: (index: Int, inSwatch: Bool)? = hitTest(at: point)
    setHover(hit?.index, onSwatch: hit?.inSwatch ?? false)
  }

  override func mouseExited(with event: NSEvent)
  {
    setHover(nil, onSwatch: false)
  }

  private func setHover(_ newIndex: Int?, onSwatch: Bool)
  {
    guard newIndex != hoverIndex || onSwatch != hoverOnSwatch else {return}
    hoverIndex = newIndex
    hoverOnSwatch = onSwatch
    self.needsDisplay = true
    let text: String
    if let idx: Int = newIndex
    {
      let item: SequenceStripTileItem = items[idx]
      if onSwatch
      {
        text = item.isPolyhedronVisible
          ? String(format: NSLocalizedString("Hide 3D %@ polyhedra", comment: ""), item.title)
          : String(format: NSLocalizedString("Show 3D %@ polyhedra", comment: ""), item.title)
      }
      else
      {
        text = item.detail
      }
    }
    else
    {
      text = ""
    }
    delegate?.sequenceStripTiles(self, hover: text)
  }
}

// MARK: - Protein & Building-Block Entity Pills Bar
// =====================================================================

protocol SequenceStripEntityBarViewDelegate: AnyObject
{
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, select pill: SequenceStripEntityPill, toggling: Bool)
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, toggleVisibility pill: SequenceStripEntityPill)
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, isolate pill: SequenceStripEntityPill)
  func sequenceStripEntityBarShowAll(_ view: SequenceStripEntityBarView, forKind kind: SequenceStripEntityPillKind)
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, showSidechainsFor pill: SequenceStripEntityPill)
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, setAtomsVisible visible: Bool, for pill: SequenceStripEntityPill)
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, selectPocketFor pill: SequenceStripEntityPill, cutoff: Double)
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, showPocketSidechainsFor pill: SequenceStripEntityPill, cutoff: Double)
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, isolateWithPocket pill: SequenceStripEntityPill, cutoff: Double)
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, pickColor lane: SequenceStripLane, for pill: SequenceStripEntityPill)
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, resetColor lane: SequenceStripLane, for pill: SequenceStripEntityPill)
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, applyRibbonColorScheme scheme: SequenceStripRibbonColorScheme, to pill: SequenceStripEntityPill)
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, focusCameraOn pill: SequenceStripEntityPill)
  func sequenceStripEntityBarAssignBuildingBlocks(_ view: SequenceStripEntityBarView)
  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, hover text: String)
}

/// Horizontal row of clickable pills for protein entities (chains, S–S disulfides, ligands, ions, waters)
/// or MOF/COF building-block groups (metal nodes, linkers, guests).
final class SequenceStripEntityBarView: NSView
{
  static let rowHeight: CGFloat = 20.0
  private static let pillHeight: CGFloat = 16.0
  private static let pillY: CGFloat = 2.0
  private static let pillSpacing: CGFloat = 4.0
  private static let separatorSpacing: CGFloat = 9.0
  private static let pillLeadingPadding: CGFloat = 5.0
  private static let pillTrailingPadding: CGFloat = 6.0
  private static let swatchDiameter: CGFloat = 7.0
  private static let swatchTextGap: CGFloat = 4.0
  private static let swatchHitWidth: CGFloat = pillLeadingPadding + swatchDiameter + swatchTextGap

  weak var delegate: SequenceStripEntityBarViewDelegate?
  var isEnabled: Bool = true

  private var items: [SequenceStripEntityPill] = []
  private var pillRects: [NSRect] = []
  private var separatorXs: [CGFloat] = []
  private var selectedNodes: Set<SKAtomTreeNode> = []
  private var hoverIndex: Int? = nil
  private var hoverOnSwatch: Bool = false
  private var trackingArea: NSTrackingArea? = nil

  override var isFlipped: Bool {return true}
  override var acceptsFirstResponder: Bool {return false}
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {return true}

  func setItems(_ newItems: [SequenceStripEntityPill], selectedNodes newSelection: Set<SKAtomTreeNode>)
  {
    items = newItems
    selectedNodes = newSelection
    pillRects = []
    pillRects.reserveCapacity(items.count)
    separatorXs = []

    let font: NSFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
    let attributes: [NSAttributedString.Key: Any] = [.font: font]
    var x: CGFloat = 4.0
    for (idx, item) in items.enumerated()
    {
      if idx > 0 && item.hasLeadingSeparator
      {
        separatorXs.append(x + 2.5)
        x += SequenceStripEntityBarView.separatorSpacing
      }
      let textSize: NSSize = NSString(string: item.title).size(withAttributes: attributes)
      let width: CGFloat = SequenceStripEntityBarView.swatchHitWidth + ceil(textSize.width) + SequenceStripEntityBarView.pillTrailingPadding
      pillRects.append(NSRect(x: x, y: SequenceStripEntityBarView.pillY, width: width, height: SequenceStripEntityBarView.pillHeight))
      x += width + SequenceStripEntityBarView.pillSpacing
    }
    if let h: Int = hoverIndex, h >= items.count
    {
      hoverIndex = nil
      hoverOnSwatch = false
    }
    self.setFrameSize(NSSize(width: max(x + 4.0, 20.0), height: SequenceStripEntityBarView.rowHeight))
    self.needsDisplay = true
  }

  func setSelectedNodes(_ newSelection: Set<SKAtomTreeNode>)
  {
    selectedNodes = newSelection
    self.needsDisplay = true
  }

  private func hitTest(at point: NSPoint) -> (index: Int, inSwatch: Bool)?
  {
    for (index, rect) in pillRects.enumerated() where rect.contains(point)
    {
      let inSwatch: Bool = point.x <= rect.minX + SequenceStripEntityBarView.swatchHitWidth
      return (index, inSwatch)
    }
    return nil
  }

  private func selectionState(of item: SequenceStripEntityPill) -> Int
  {
    guard !selectedNodes.isEmpty, !item.nodes.isEmpty else {return 0}
    var selectedCount: Int = 0
    for node in item.nodes
    {
      var current: SKAtomTreeNode? = node
      var isSel: Bool = false
      while let c: SKAtomTreeNode = current, c.parentNode != nil
      {
        if selectedNodes.contains(c) {isSel = true; break}
        current = c.parentNode
      }
      if !isSel && !node.childNodes.isEmpty && node.childNodes.contains(where: {selectedNodes.contains($0)})
      {
        return 1
      }
      if isSel {selectedCount += 1}
    }
    if selectedCount == 0 {return 0}
    return selectedCount == item.nodes.count ? 2 : 1
  }

  override func draw(_ dirtyRect: NSRect)
  {
    guard !items.isEmpty else {return}

    NSColor.separatorColor.withAlphaComponent(0.55).setFill()
    for sepX in separatorXs
    {
      NSRect(x: sepX, y: 4.0, width: 1.0, height: SequenceStripEntityBarView.rowHeight - 8.0).fill()
    }

    let font: NSFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
    let paragraphStyle: NSMutableParagraphStyle = NSMutableParagraphStyle()
    paragraphStyle.alignment = .left

    for (index, item) in items.enumerated()
    {
      let rect: NSRect = pillRects[index]
      guard rect.intersects(dirtyRect) else {continue}

      let state: Int = selectionState(of: item)
      let isHovered: Bool = (hoverIndex == index)
      let path: NSBezierPath = NSBezierPath(roundedRect: rect, xRadius: 4.0, yRadius: 4.0)

      if state == 2
      {
        NSColor.selectedContentBackgroundColor.setFill()
        path.fill()
      }
      else
      {
        let fillAlpha: CGFloat = state == 1 ? 0.30 : (item.isVisible ? 0.20 : (isHovered ? 0.18 : 0.08))
        item.accentColor.withAlphaComponent(fillAlpha).setFill()
        path.fill()

        let strokeAlpha: CGFloat = state == 1 ? 0.85 : (item.isVisible ? 0.72 : (isHovered ? 0.60 : 0.32))
        item.accentColor.withAlphaComponent(strokeAlpha).setStroke()
        path.lineWidth = (state == 1 || item.isVisible) ? 1.1 : 0.75
        path.stroke()
      }

      let d: CGFloat = SequenceStripEntityBarView.swatchDiameter
      let swatchRect: NSRect = NSRect(x: rect.minX + SequenceStripEntityBarView.pillLeadingPadding, y: rect.midY - 0.5 * d, width: d, height: d)
      let swatchPath: NSBezierPath = NSBezierPath(ovalIn: swatchRect)
      if item.isVisible
      {
        item.accentColor.setFill()
        swatchPath.fill()
        let ringColor: NSColor = (state == 2) ? NSColor.white.withAlphaComponent(0.9) : NSColor.labelColor.withAlphaComponent(0.35)
        ringColor.setStroke()
        swatchPath.lineWidth = 0.85
        swatchPath.stroke()
      }
      else
      {
        if isHovered && hoverOnSwatch
        {
          item.accentColor.withAlphaComponent(0.35).setFill()
          swatchPath.fill()
        }
        let ringColor: NSColor = (state == 2) ? NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.85) : item.accentColor.withAlphaComponent(0.85)
        ringColor.setStroke()
        swatchPath.lineWidth = 1.1
        swatchPath.stroke()
      }

      let textColor: NSColor = state == 2 ? NSColor.alternateSelectedControlTextColor : (item.isVisible ? NSColor.labelColor : NSColor.secondaryLabelColor)
      let textX: CGFloat = rect.minX + SequenceStripEntityBarView.swatchHitWidth
      let textRect: NSRect = NSRect(x: textX, y: rect.minY + 1.5, width: rect.maxX - textX - SequenceStripEntityBarView.pillTrailingPadding + 1.0, height: rect.height - 2.0)
      NSString(string: item.title).draw(in: textRect, withAttributes: [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraphStyle])
    }
  }

  override func mouseDown(with event: NSEvent)
  {
    guard isEnabled, !items.isEmpty else {return}
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let toggling: Bool = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.shift)

    guard let hit: (index: Int, inSwatch: Bool) = hitTest(at: point) else {return}
    let item: SequenceStripEntityPill = items[hit.index]
    if hit.inSwatch
    {
      delegate?.sequenceStripEntityBar(self, toggleVisibility: item)
      return
    }
    delegate?.sequenceStripEntityBar(self, select: item, toggling: toggling)
  }

  private var menuItemTarget: SequenceStripEntityPill? = nil

  override func menu(for event: NSEvent) -> NSMenu?
  {
    guard isEnabled, !items.isEmpty else {return nil}
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    guard let hit: (index: Int, inSwatch: Bool) = hitTest(at: point) else {return nil}
    let item: SequenceStripEntityPill = items[hit.index]
    menuItemTarget = item

    let menu: NSMenu = NSMenu()
    menu.autoenablesItems = false

    let selectItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Select %@", comment: ""), item.title), action: #selector(selectPillFromMenu(_:)), keyEquivalent: "")
    selectItem.target = self
    menu.addItem(selectItem)

    let focusItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Focus Camera on %@", comment: ""), item.title), action: #selector(focusCameraFromMenu(_:)), keyEquivalent: "")
    focusItem.target = self
    menu.addItem(focusItem)

    menu.addItem(NSMenuItem.separator())

    switch item.kind
    {
    case .chain, .secondaryStructure:
      let isNucleic: Bool = item.nodes.contains(where: { $0.parentNode.map { ProteinRibbonSegmentSupport.isDNAHelixGroupNode($0) } ?? false })
      let toggleTitle: String = item.isVisible
        ? String(format: NSLocalizedString("Hide %@ Ribbon", comment: ""), item.title)
        : String(format: NSLocalizedString("Show %@ Ribbon", comment: ""), item.title)
      let toggleItem: NSMenuItem = NSMenuItem(title: toggleTitle, action: #selector(toggleVisibilityFromMenu(_:)), keyEquivalent: "")
      toggleItem.target = self
      menu.addItem(toggleItem)

      let isolateItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Show Only %@", comment: ""), item.title), action: #selector(isolateFromMenu(_:)), keyEquivalent: "")
      isolateItem.target = self
      menu.addItem(isolateItem)

      let showAllTitle: String = isNucleic ? NSLocalizedString("Show Entire Nucleic Acid", comment: "") : NSLocalizedString("Show Entire Protein", comment: "")
      let showAllItem: NSMenuItem = NSMenuItem(title: showAllTitle, action: #selector(showAllFromMenu(_:)), keyEquivalent: "")
      showAllItem.target = self
      menu.addItem(showAllItem)

      menu.addItem(NSMenuItem.separator())

      let sidechainsTitle: String = isNucleic ? NSLocalizedString("Show Nucleobase Atoms", comment: "") : NSLocalizedString("Show Sidechain Atoms", comment: "")
      let sidechainsItem: NSMenuItem = NSMenuItem(title: sidechainsTitle, action: #selector(showSidechainsFromMenu(_:)), keyEquivalent: "")
      sidechainsItem.target = self
      menu.addItem(sidechainsItem)

      let showAtomsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Atoms", comment: ""), action: #selector(showAtomsFromMenu(_:)), keyEquivalent: "")
      showAtomsItem.target = self
      menu.addItem(showAtomsItem)

      let hideAtomsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Hide Atoms", comment: ""), action: #selector(hideAtomsFromMenu(_:)), keyEquivalent: "")
      hideAtomsItem.target = self
      menu.addItem(hideAtomsItem)

      menu.addItem(NSMenuItem.separator())

      let ribbonColorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Ribbon Color…", comment: ""), action: #selector(setRibbonColorFromMenu(_:)), keyEquivalent: "")
      ribbonColorItem.target = self
      menu.addItem(ribbonColorItem)

      let rainbowTitle: String = isNucleic ? NSLocalizedString("Color Ribbon Rainbow (5' → 3')", comment: "") : NSLocalizedString("Color Ribbon Rainbow (N → C)", comment: "")
      let rainbowItem: NSMenuItem = NSMenuItem(title: rainbowTitle, action: #selector(colorRainbowFromMenu(_:)), keyEquivalent: "")
      rainbowItem.target = self
      menu.addItem(rainbowItem)

      if isNucleic
      {
        let byBaseItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color Ribbon by Base Type", comment: ""), action: #selector(colorByBaseTypeFromMenu(_:)), keyEquivalent: "")
        byBaseItem.target = self
        menu.addItem(byBaseItem)

        let byPurineItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color Ribbon by Purine / Pyrimidine", comment: ""), action: #selector(colorByPurinePyrimidineFromMenu(_:)), keyEquivalent: "")
        byPurineItem.target = self
        menu.addItem(byPurineItem)
      }
      else
      {
        let hydroItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color Ribbon by Hydrophobicity", comment: ""), action: #selector(colorHydrophobicityFromMenu(_:)), keyEquivalent: "")
        hydroItem.target = self
        menu.addItem(hydroItem)
      }

      let resetRibbonItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset Ribbon Color", comment: ""), action: #selector(resetRibbonColorFromMenu(_:)), keyEquivalent: "")
      resetRibbonItem.target = self
      resetRibbonItem.isEnabled = item.nodes.contains(where: {$0.representedObject.colorOverride != nil})
      menu.addItem(resetRibbonItem)

    case .disulfides:
      let toggleTitle: String = item.isVisible
        ? NSLocalizedString("Hide Disulfide Sidechains", comment: "")
        : NSLocalizedString("Show Disulfide Sidechains", comment: "")
      let toggleItem: NSMenuItem = NSMenuItem(title: toggleTitle, action: #selector(toggleVisibilityFromMenu(_:)), keyEquivalent: "")
      toggleItem.target = self
      menu.addItem(toggleItem)

      let showAllAtomsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Cysteine Atoms", comment: ""), action: #selector(showAtomsFromMenu(_:)), keyEquivalent: "")
      showAllAtomsItem.target = self
      menu.addItem(showAllAtomsItem)

      menu.addItem(NSMenuItem.separator())

      let colorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Atom Color…", comment: ""), action: #selector(setAtomColorFromMenu(_:)), keyEquivalent: "")
      colorItem.target = self
      menu.addItem(colorItem)

      let resetColorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset Atom Color", comment: ""), action: #selector(resetAtomColorFromMenu(_:)), keyEquivalent: "")
      resetColorItem.target = self
      resetColorItem.isEnabled = item.nodes.contains(where: {$0.descendantLeafNodes().contains(where: {$0.representedObject.colorOverride != nil})})
      menu.addItem(resetColorItem)

    case .basePairs:
      let toggleTitle: String = item.isVisible
        ? NSLocalizedString("Hide Paired Nucleobases", comment: "")
        : NSLocalizedString("Show Paired Nucleobases", comment: "")
      let toggleItem: NSMenuItem = NSMenuItem(title: toggleTitle, action: #selector(toggleVisibilityFromMenu(_:)), keyEquivalent: "")
      toggleItem.target = self
      menu.addItem(toggleItem)

      let showAllAtomsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Paired Atoms", comment: ""), action: #selector(showAtomsFromMenu(_:)), keyEquivalent: "")
      showAllAtomsItem.target = self
      menu.addItem(showAllAtomsItem)

      menu.addItem(NSMenuItem.separator())

      let colorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Atom Color…", comment: ""), action: #selector(setAtomColorFromMenu(_:)), keyEquivalent: "")
      colorItem.target = self
      menu.addItem(colorItem)

      let resetColorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset Atom Color", comment: ""), action: #selector(resetAtomColorFromMenu(_:)), keyEquivalent: "")
      resetColorItem.target = self
      resetColorItem.isEnabled = item.nodes.contains(where: {$0.descendantLeafNodes().contains(where: {$0.representedObject.colorOverride != nil})})
      menu.addItem(resetColorItem)

    case .ligand, .ion:
      let cutoff: Double = (item.kind == .ion) ? 3.5 : 4.5
      let pocketNoun: String = (item.kind == .ion) ? NSLocalizedString("Coordination Shell (3.5 Å)", comment: "") : NSLocalizedString("Binding Pocket (4.5 Å)", comment: "")
      let pocketSideNoun: String = (item.kind == .ion) ? NSLocalizedString("Show Coordination Sidechains (3.5 Å)", comment: "") : NSLocalizedString("Show Pocket Sidechains (4.5 Å)", comment: "")

      let selectPocketItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Select %@", comment: ""), pocketNoun), action: #selector(selectPocketFromMenu(_:)), keyEquivalent: "")
      selectPocketItem.target = self
      selectPocketItem.representedObject = cutoff
      menu.addItem(selectPocketItem)

      let showPocketSideItem: NSMenuItem = NSMenuItem(title: pocketSideNoun, action: #selector(showPocketSidechainsFromMenu(_:)), keyEquivalent: "")
      showPocketSideItem.target = self
      showPocketSideItem.representedObject = cutoff
      menu.addItem(showPocketSideItem)

      let isolatePocketItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Focus on %@ & Pocket", comment: ""), item.title), action: #selector(isolateWithPocketFromMenu(_:)), keyEquivalent: "")
      isolatePocketItem.target = self
      isolatePocketItem.representedObject = cutoff
      menu.addItem(isolatePocketItem)

      menu.addItem(NSMenuItem.separator())

      let toggleTitle: String = item.isVisible
        ? String(format: NSLocalizedString("Hide %@ Atoms", comment: ""), item.title)
        : String(format: NSLocalizedString("Show %@ Atoms", comment: ""), item.title)
      let toggleItem: NSMenuItem = NSMenuItem(title: toggleTitle, action: #selector(toggleVisibilityFromMenu(_:)), keyEquivalent: "")
      toggleItem.target = self
      menu.addItem(toggleItem)

      let showAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show Entire Protein", comment: ""), action: #selector(showAllFromMenu(_:)), keyEquivalent: "")
      showAllItem.target = self
      menu.addItem(showAllItem)

      menu.addItem(NSMenuItem.separator())

      let colorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Atom Color…", comment: ""), action: #selector(setAtomColorFromMenu(_:)), keyEquivalent: "")
      colorItem.target = self
      menu.addItem(colorItem)

      let resetColorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset Atom Color", comment: ""), action: #selector(resetAtomColorFromMenu(_:)), keyEquivalent: "")
      resetColorItem.target = self
      resetColorItem.isEnabled = item.nodes.contains(where: {$0.descendantLeafNodes().contains(where: {$0.representedObject.colorOverride != nil})})
      menu.addItem(resetColorItem)

    case .water:
      let toggleTitle: String = item.isVisible ? NSLocalizedString("Hide Waters", comment: "") : NSLocalizedString("Show Waters", comment: "")
      let toggleItem: NSMenuItem = NSMenuItem(title: toggleTitle, action: #selector(toggleVisibilityFromMenu(_:)), keyEquivalent: "")
      toggleItem.target = self
      menu.addItem(toggleItem)

      menu.addItem(NSMenuItem.separator())

      let colorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Water Color…", comment: ""), action: #selector(setAtomColorFromMenu(_:)), keyEquivalent: "")
      colorItem.target = self
      menu.addItem(colorItem)

      let resetColorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset Water Color", comment: ""), action: #selector(resetAtomColorFromMenu(_:)), keyEquivalent: "")
      resetColorItem.target = self
      resetColorItem.isEnabled = item.nodes.contains(where: {$0.descendantLeafNodes().contains(where: {$0.representedObject.colorOverride != nil})})
      menu.addItem(resetColorItem)

    case .buildingBlock:
      let toggleTitle: String = item.isVisible
        ? String(format: NSLocalizedString("Hide %@", comment: ""), item.title)
        : String(format: NSLocalizedString("Show %@", comment: ""), item.title)
      let toggleItem: NSMenuItem = NSMenuItem(title: toggleTitle, action: #selector(toggleVisibilityFromMenu(_:)), keyEquivalent: "")
      toggleItem.target = self
      menu.addItem(toggleItem)

      let isolateItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Show Only %@", comment: ""), item.title), action: #selector(isolateFromMenu(_:)), keyEquivalent: "")
      isolateItem.target = self
      menu.addItem(isolateItem)

      let showAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Atoms", comment: ""), action: #selector(showAllFromMenu(_:)), keyEquivalent: "")
      showAllItem.target = self
      menu.addItem(showAllItem)

      menu.addItem(NSMenuItem.separator())

      let colorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Atom Color…", comment: ""), action: #selector(setAtomColorFromMenu(_:)), keyEquivalent: "")
      colorItem.target = self
      menu.addItem(colorItem)

      let resetColorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset Atom Color", comment: ""), action: #selector(resetAtomColorFromMenu(_:)), keyEquivalent: "")
      resetColorItem.target = self
      resetColorItem.isEnabled = item.nodes.contains(where: {$0.representedObject.colorOverride != nil})
      menu.addItem(resetColorItem)

      menu.addItem(NSMenuItem.separator())

      let assignItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Re-assign Building Blocks", comment: ""), action: #selector(assignBlocksFromMenu(_:)), keyEquivalent: "")
      assignItem.target = self
      menu.addItem(assignItem)
    }

    return menu
  }

  @objc private func selectPillFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, select: item, toggling: false)
  }

  @objc private func focusCameraFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, focusCameraOn: item)
  }

  @objc private func toggleVisibilityFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, toggleVisibility: item)
  }

  @objc private func isolateFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, isolate: item)
  }

  @objc private func showAllFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBarShowAll(self, forKind: item.kind)
  }

  @objc private func showSidechainsFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, showSidechainsFor: item)
  }

  @objc private func showAtomsFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, setAtomsVisible: true, for: item)
  }

  @objc private func hideAtomsFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, setAtomsVisible: false, for: item)
  }

  @objc private func selectPocketFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget, let cutoff: Double = sender.representedObject as? Double else {return}
    delegate?.sequenceStripEntityBar(self, selectPocketFor: item, cutoff: cutoff)
  }

  @objc private func showPocketSidechainsFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget, let cutoff: Double = sender.representedObject as? Double else {return}
    delegate?.sequenceStripEntityBar(self, showPocketSidechainsFor: item, cutoff: cutoff)
  }

  @objc private func isolateWithPocketFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget, let cutoff: Double = sender.representedObject as? Double else {return}
    delegate?.sequenceStripEntityBar(self, isolateWithPocket: item, cutoff: cutoff)
  }

  @objc private func setRibbonColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, pickColor: .ribbonColor, for: item)
  }

  @objc private func resetRibbonColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, resetColor: .ribbonColor, for: item)
  }

  @objc private func colorRainbowFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, applyRibbonColorScheme: .rainbow, to: item)
  }

  @objc private func colorHydrophobicityFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, applyRibbonColorScheme: .hydrophobicity, to: item)
  }

  @objc private func colorByBaseTypeFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, applyRibbonColorScheme: .byBaseType, to: item)
  }

  @objc private func colorByPurinePyrimidineFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, applyRibbonColorScheme: .byPurinePyrimidine, to: item)
  }

  @objc private func setAtomColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, pickColor: .atomColor, for: item)
  }

  @objc private func resetAtomColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripEntityPill = menuItemTarget else {return}
    delegate?.sequenceStripEntityBar(self, resetColor: .atomColor, for: item)
  }

  @objc private func assignBlocksFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripEntityBarAssignBuildingBlocks(self)
  }

  // MARK: Hover
  // =====================================================================

  override func updateTrackingAreas()
  {
    super.updateTrackingAreas()
    if let existing: NSTrackingArea = trackingArea {self.removeTrackingArea(existing)}
    let area: NSTrackingArea = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
    self.addTrackingArea(area)
    trackingArea = area
  }

  override func mouseMoved(with event: NSEvent)
  {
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let hit: (index: Int, inSwatch: Bool)? = hitTest(at: point)
    setHover(hit?.index, onSwatch: hit?.inSwatch ?? false)
  }

  override func mouseExited(with event: NSEvent)
  {
    setHover(nil, onSwatch: false)
  }

  private func setHover(_ newIndex: Int?, onSwatch: Bool)
  {
    guard newIndex != hoverIndex || onSwatch != hoverOnSwatch else {return}
    hoverIndex = newIndex
    hoverOnSwatch = onSwatch
    self.needsDisplay = true
    let text: String
    if let idx: Int = newIndex
    {
      let item: SequenceStripEntityPill = items[idx]
      if onSwatch
      {
        switch item.kind
        {
        case .chain, .secondaryStructure:
          text = item.isVisible
            ? String(format: NSLocalizedString("Hide %@ ribbon", comment: ""), item.title)
            : String(format: NSLocalizedString("Show %@ ribbon", comment: ""), item.title)
        case .disulfides:
          text = item.isVisible
            ? NSLocalizedString("Hide disulfide sidechains", comment: "")
            : NSLocalizedString("Show disulfide sidechains", comment: "")
        case .basePairs:
          text = item.isVisible
            ? NSLocalizedString("Hide paired nucleobases", comment: "")
            : NSLocalizedString("Show paired nucleobases", comment: "")
        case .ligand, .ion, .water, .buildingBlock:
          text = item.isVisible
            ? String(format: NSLocalizedString("Hide %@ atoms", comment: ""), item.title)
            : String(format: NSLocalizedString("Show %@ atoms", comment: ""), item.title)
        }
      }
      else
      {
        text = item.detail
      }
    }
    else
    {
      text = ""
    }
    delegate?.sequenceStripEntityBar(self, hover: text)
  }
}

// MARK: - Interactive Lane Labels & Strip Panel
// =====================================================================

protocol SequenceStripLaneLabelDelegate: AnyObject
{
  func sequenceStripPanelDidClickLaneLabel(_ lane: SequenceStripLane)
  func sequenceStripPanelMenuForLaneLabel(_ lane: SequenceStripLane) -> NSMenu?
}

protocol SequenceStripSearchDelegate: AnyObject
{
  func sequenceStripPanel(_ panel: SequenceStripPanel, searchQueryDidChange query: String)
  func sequenceStripPanel(_ panel: SequenceStripPanel, stepSearchMatch forward: Bool)
}

/// Interactive lane label on the left of the sequence strip (left-click toggles all, right-click opens bulk actions).
final class SequenceStripLaneLabel: NSTextField
{
  let lane: SequenceStripLane
  weak var laneDelegate: SequenceStripLaneLabelDelegate?
  private var trackingArea: NSTrackingArea? = nil

  init(lane: SequenceStripLane, title: String)
  {
    self.lane = lane
    super.init(frame: .zero)
    self.stringValue = title
    self.isBezeled = false
    self.drawsBackground = false
    self.isEditable = false
    self.isSelectable = false
    self.font = NSFont.systemFont(ofSize: 9.0)
    self.textColor = NSColor.secondaryLabelColor
  }

  required init?(coder: NSCoder)
  {
    fatalError("init(coder:) has not been implemented")
  }

  override func updateTrackingAreas()
  {
    super.updateTrackingAreas()
    if let existing: NSTrackingArea = trackingArea {self.removeTrackingArea(existing)}
    if !lane.isColorLane
    {
      let area: NSTrackingArea = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
      self.addTrackingArea(area)
      trackingArea = area
    }
  }

  override func mouseEntered(with event: NSEvent)
  {
    if !lane.isColorLane {self.textColor = NSColor.labelColor}
  }

  override func mouseExited(with event: NSEvent)
  {
    if !lane.isColorLane {self.textColor = NSColor.secondaryLabelColor}
  }

  override func mouseDown(with event: NSEvent)
  {
    guard !lane.isColorLane else {super.mouseDown(with: event); return}
    laneDelegate?.sequenceStripPanelDidClickLaneLabel(lane)
  }

  override func menu(for event: NSEvent) -> NSMenu?
  {
    return laneDelegate?.sequenceStripPanelMenuForLaneLabel(lane)
  }
}

/// The viewing and construction strips share the same space in the render view.
extension NSVisualEffectView
{
  func installRenderStrip(in host: NSView)
  {
    material = .hudWindow
    blendingMode = .withinWindow
    state = .active
    wantsLayer = true
    layer?.cornerRadius = 8
    layer?.masksToBounds = true
    translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(self)
    NSLayoutConstraint.activate([
      leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 8),
      trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -8),
      bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -8)
    ])
  }
}

/// The strip with its lane labels, optional top pill row, and inline protein search, on a translucent background along the bottom of the 3D view.
final class SequenceStripPanel: NSVisualEffectView, NSTextFieldDelegate
{
  private static let topRowHeight: CGFloat = SequenceStripTilesView.rowHeight + 4.0

  static func panelHeight(_ content: SequenceStripContent, hasTopRow: Bool = false) -> CGFloat
  {
    let topOffset: CGFloat = hasTopRow ? topRowHeight : 0.0
    return topOffset + SequenceStripView.contentHeight(content) + 6.0 + NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
  }
  private static let labelWidth: CGFloat = 108.0
  private static let searchFieldExpandedWidth: CGFloat = 128.0

  let stripView: SequenceStripView = SequenceStripView(frame: NSRect(x: 0, y: 0, width: 100, height: SequenceStripView.contentHeight(.polymer)))
  let tilesView: SequenceStripTilesView = SequenceStripTilesView(frame: NSRect(x: 0, y: 0, width: 100, height: SequenceStripTilesView.rowHeight))
  let entityBarView: SequenceStripEntityBarView = SequenceStripEntityBarView(frame: NSRect(x: 0, y: 0, width: 100, height: SequenceStripEntityBarView.rowHeight))
  weak var laneLabelDelegate: SequenceStripLaneLabelDelegate?
  {
    didSet
    {
      for entry in laneLabels {entry.label.laneDelegate = laneLabelDelegate}
    }
  }
  weak var searchDelegate: SequenceStripSearchDelegate?
  var searchMatches: [Int] = []
  var searchCursor: Int = 0

  private var currentContent: SequenceStripContent = .polymer
  private var hasTiles: Bool = false
  private var hasEntityBar: Bool = false
  private var isSearchExpanded: Bool = false
  private var heightConstraint: NSLayoutConstraint? = nil
  private var scrollViewTopConstraint: NSLayoutConstraint? = nil
  private var captionTopConstraint: NSLayoutConstraint? = nil
  private var hoverTopConstraint: NSLayoutConstraint? = nil
  private var entityBarTrailingConstraint: NSLayoutConstraint? = nil
  private var searchFieldWidthConstraint: NSLayoutConstraint? = nil
  private var laneLabels: [(lane: SequenceStripLane, label: SequenceStripLaneLabel, centerY: NSLayoutConstraint)] = []
  private let scrollView: NSScrollView = SequenceStripScrollView()
  private let tilesScrollView: NSScrollView = SequenceStripScrollView()
  private let entityBarScrollView: NSScrollView = SequenceStripScrollView()
  private let tilesLabel: NSTextField = NSTextField(labelWithString: NSLocalizedString("Tiles", comment: ""))
  private let tiles3DButton: NSButton = NSButton(title: NSLocalizedString("3D", comment: ""), target: nil, action: nil)
  private let searchButton: NSButton = NSButton(title: "", target: nil, action: nil)
  private let searchField: NSTextField = NSTextField(string: "")
  private let tilesDivider: NSView = NSView()
  private let hoverLabel: NSTextField = NSTextField(labelWithString: "")
  private let captionLabel: NSTextField = NSTextField(labelWithString: "")

  override var isFlipped: Bool {return true}

  override init(frame frameRect: NSRect)
  {
    super.init(frame: frameRect)

    tilesScrollView.translatesAutoresizingMaskIntoConstraints = false
    tilesScrollView.drawsBackground = false
    tilesScrollView.hasHorizontalScroller = false
    tilesScrollView.hasVerticalScroller = false
    tilesScrollView.horizontalScrollElasticity = .allowed
    tilesScrollView.verticalScrollElasticity = .none
    tilesScrollView.documentView = tilesView
    tilesScrollView.isHidden = true
    self.addSubview(tilesScrollView)

    entityBarScrollView.translatesAutoresizingMaskIntoConstraints = false
    entityBarScrollView.drawsBackground = false
    entityBarScrollView.hasHorizontalScroller = false
    entityBarScrollView.hasVerticalScroller = false
    entityBarScrollView.horizontalScrollElasticity = .allowed
    entityBarScrollView.verticalScrollElasticity = .none
    entityBarScrollView.documentView = entityBarView
    entityBarScrollView.isHidden = true
    self.addSubview(entityBarScrollView)

    tilesLabel.translatesAutoresizingMaskIntoConstraints = false
    tilesLabel.font = NSFont.systemFont(ofSize: 9.0, weight: .medium)
    tilesLabel.textColor = NSColor.secondaryLabelColor
    tilesLabel.isHidden = true
    self.addSubview(tilesLabel)

    tiles3DButton.translatesAutoresizingMaskIntoConstraints = false
    tiles3DButton.isBordered = false
    tiles3DButton.wantsLayer = true
    tiles3DButton.layer?.cornerRadius = 3.5
    tiles3DButton.layer?.borderWidth = 0.75
    tiles3DButton.font = NSFont.systemFont(ofSize: 8.5, weight: .semibold)
    tiles3DButton.toolTip = NSLocalizedString("Toggle 3D translucent tile polyhedra", comment: "")
    tiles3DButton.target = self
    tiles3DButton.action = #selector(toggleAllTilePolyhedra(_:))
    tiles3DButton.isHidden = true
    self.addSubview(tiles3DButton)

    searchButton.translatesAutoresizingMaskIntoConstraints = false
    searchButton.isBordered = false
    if let img: NSImage = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: NSLocalizedString("Find Residue or Motif", comment: ""))
    {
      searchButton.image = img
      searchButton.imageScaling = .scaleProportionallyDown
      searchButton.contentTintColor = NSColor.secondaryLabelColor
    }
    else
    {
      searchButton.title = "⌕"
      searchButton.font = NSFont.systemFont(ofSize: 11.0)
    }
    searchButton.toolTip = NSLocalizedString("Find residue (e.g. A:142, HIS 64, 40-55, RGD)", comment: "")
    searchButton.target = self
    searchButton.action = #selector(toggleSearchField(_:))
    searchButton.isHidden = true
    self.addSubview(searchButton)

    searchField.translatesAutoresizingMaskIntoConstraints = false
    searchField.font = NSFont.systemFont(ofSize: 9.5)
    searchField.placeholderString = NSLocalizedString("A:142, HIS, RGD…", comment: "")
    searchField.isBezeled = true
    searchField.bezelStyle = .roundedBezel
    searchField.controlSize = .mini
    searchField.focusRingType = .none
    searchField.delegate = self
    searchField.isHidden = true
    self.addSubview(searchField)

    tilesDivider.translatesAutoresizingMaskIntoConstraints = false
    tilesDivider.wantsLayer = true
    tilesDivider.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor
    tilesDivider.isHidden = true
    self.addSubview(tilesDivider)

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

    captionLabel.translatesAutoresizingMaskIntoConstraints = false
    captionLabel.font = NSFont.boldSystemFont(ofSize: 9.0)
    captionLabel.textColor = NSColor.labelColor
    captionLabel.lineBreakMode = .byTruncatingMiddle
    self.addSubview(captionLabel)

    let scrollTop: NSLayoutConstraint = scrollView.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0)
    let hoverTop: NSLayoutConstraint = hoverLabel.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0 + SequenceStripView.letterRowY(for: .polymer) + 1.0)
    let captionTop: NSLayoutConstraint = captionLabel.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0 + SequenceStripView.structureRowY(for: .polymer) - 1.0)
    let entityBarTrailing: NSLayoutConstraint = entityBarScrollView.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -24.0)
    let searchWidth: NSLayoutConstraint = searchField.widthAnchor.constraint(equalToConstant: 0.0)
    self.scrollViewTopConstraint = scrollTop
    self.hoverTopConstraint = hoverTop
    self.captionTopConstraint = captionTop
    self.entityBarTrailingConstraint = entityBarTrailing
    self.searchFieldWidthConstraint = searchWidth

    var constraints: [NSLayoutConstraint] = [
      tilesScrollView.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: SequenceStripPanel.labelWidth),
      tilesScrollView.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -4.0),
      tilesScrollView.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0),
      tilesScrollView.heightAnchor.constraint(equalToConstant: SequenceStripTilesView.rowHeight),
      entityBarScrollView.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: SequenceStripPanel.labelWidth),
      entityBarTrailing,
      entityBarScrollView.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0),
      entityBarScrollView.heightAnchor.constraint(equalToConstant: SequenceStripEntityBarView.rowHeight),
      searchButton.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -6.0),
      searchButton.centerYAnchor.constraint(equalTo: entityBarScrollView.centerYAnchor),
      searchButton.widthAnchor.constraint(equalToConstant: 16.0),
      searchButton.heightAnchor.constraint(equalToConstant: 16.0),
      searchField.trailingAnchor.constraint(equalTo: searchButton.leadingAnchor, constant: -3.0),
      searchField.centerYAnchor.constraint(equalTo: entityBarScrollView.centerYAnchor),
      searchWidth,
      tilesLabel.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 6.0),
      tilesLabel.centerYAnchor.constraint(equalTo: tilesScrollView.centerYAnchor),
      tiles3DButton.trailingAnchor.constraint(equalTo: self.leadingAnchor, constant: SequenceStripPanel.labelWidth - 4.0),
      tiles3DButton.centerYAnchor.constraint(equalTo: tilesScrollView.centerYAnchor),
      tiles3DButton.widthAnchor.constraint(equalToConstant: 24.0),
      tiles3DButton.heightAnchor.constraint(equalToConstant: 14.0),
      tilesDivider.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 6.0),
      tilesDivider.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -6.0),
      tilesDivider.topAnchor.constraint(equalTo: self.topAnchor, constant: SequenceStripPanel.topRowHeight - 1.0),
      tilesDivider.heightAnchor.constraint(equalToConstant: 0.5),
      scrollView.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: SequenceStripPanel.labelWidth),
      scrollView.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -4.0),
      scrollTop,
      scrollView.bottomAnchor.constraint(equalTo: self.bottomAnchor, constant: -2.0),
      hoverLabel.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 6.0),
      hoverLabel.widthAnchor.constraint(equalToConstant: SequenceStripPanel.labelWidth - 8.0),
      hoverTop,
      captionLabel.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 6.0),
      captionLabel.widthAnchor.constraint(equalToConstant: SequenceStripPanel.labelWidth - 8.0),
      captionTop]

    let laneTitles: [(SequenceStripLane, String)] = [(.ribbon, NSLocalizedString("Ribbon", comment: "")), (.ribbonColor, NSLocalizedString("Color", comment: "")),
                                                     (.atoms, NSLocalizedString("Atoms", comment: "")), (.atomColor, NSLocalizedString("Color", comment: ""))]
    for (lane, title) in laneTitles
    {
      let label: SequenceStripLaneLabel = SequenceStripLaneLabel(lane: lane, title: title)
      label.translatesAutoresizingMaskIntoConstraints = false
      self.addSubview(label)
      let laneRect: (y: CGFloat, height: CGFloat) = SequenceStripView.laneRect(lane, content: .polymer)
      label.toolTip = lane.isColorLane
        ? NSLocalizedString("Click to set a color, right-click to reset it", comment: "")
        : NSLocalizedString("Click label to toggle all, right-click for options; drag cells to paint", comment: "")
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

  required init?(coder: NSCoder)
  {
    fatalError("init(coder:) has not been implemented")
  }

  func setContent(_ content: SequenceStripContent)
  {
    if currentContent != content
    {
      clearSearch(collapse: true)
    }
    currentContent = content
    updateLayout()
  }

  func setTiles(_ items: [SequenceStripTileItem], signature: String, transitivity: SIMD4<Int>?, selectedNodes: Set<SKAtomTreeNode>, mode: SequenceStripPolyhedraMode = .zeoliteTiles, shows3DPolyhedra: Bool = false)
  {
    hasTiles = !items.isEmpty
    if hasTiles
    {
      hasEntityBar = false
      entityBarScrollView.isHidden = true
      entityBarView.setItems([], selectedNodes: [])
    }
    tilesScrollView.isHidden = !hasTiles
    if !hasEntityBar
    {
      tilesLabel.isHidden = !hasTiles
      tilesDivider.isHidden = !hasTiles
    }
    tiles3DButton.isHidden = !hasTiles
    if hasTiles
    {
      tilesLabel.stringValue = mode.rowTitle
      tiles3DButton.toolTip = String(format: NSLocalizedString("Toggle %@", comment: ""), mode.plural3DTitle)
      updateTiles3DButtonAppearance(active: shows3DPolyhedra)
      if let t: SIMD4<Int> = transitivity, !signature.isEmpty
      {
        tilesLabel.toolTip = "\(signature)  [\(t.x) \(t.y) \(t.z) \(t.w)]"
      }
      else
      {
        tilesLabel.toolTip = signature.isEmpty ? nil : signature
      }
    }
    tilesView.setItems(items, signature: signature, mode: mode, selectedNodes: selectedNodes)
    updateLayout()
  }

  func setEntityPills(_ items: [SequenceStripEntityPill], rowTitle: String, toolTip: String?, selectedNodes: Set<SKAtomTreeNode>)
  {
    hasEntityBar = !items.isEmpty
    if hasEntityBar
    {
      hasTiles = false
      tilesScrollView.isHidden = true
      tiles3DButton.isHidden = true
      tilesView.setItems([], signature: "", selectedNodes: [])
    }
    entityBarScrollView.isHidden = !hasEntityBar
    if !hasTiles
    {
      tilesLabel.isHidden = !hasEntityBar
      tilesDivider.isHidden = !hasEntityBar
    }
    if hasEntityBar
    {
      tilesLabel.stringValue = rowTitle
      tilesLabel.toolTip = toolTip
    }
    entityBarView.setItems(items, selectedNodes: selectedNodes)
    updateLayout()
  }

  private func updateTiles3DButtonAppearance(active: Bool)
  {
    let accent: NSColor = NSColor.controlAccentColor
    let font: NSFont = NSFont.systemFont(ofSize: 8.5, weight: .semibold)
    let paragraphStyle: NSMutableParagraphStyle = NSMutableParagraphStyle()
    paragraphStyle.alignment = .center
    let textColor: NSColor
    if active
    {
      tiles3DButton.layer?.backgroundColor = accent.withAlphaComponent(0.85).cgColor
      tiles3DButton.layer?.borderColor = accent.cgColor
      textColor = NSColor.white
    }
    else
    {
      tiles3DButton.layer?.backgroundColor = NSColor.clear.cgColor
      tiles3DButton.layer?.borderColor = NSColor.secondaryLabelColor.withAlphaComponent(0.45).cgColor
      textColor = NSColor.secondaryLabelColor
    }
    tiles3DButton.attributedTitle = NSAttributedString(
      string: NSLocalizedString("3D", comment: ""),
      attributes: [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraphStyle])
  }

  @objc private func toggleAllTilePolyhedra(_ sender: Any?)
  {
    guard tilesView.isEnabled else {return}
    tilesView.delegate?.sequenceStripTilesToggleAllPolyhedra(tilesView)
  }

  @objc private func toggleSearchField(_ sender: Any?)
  {
    if isSearchExpanded
    {
      clearSearch(collapse: true)
    }
    else
    {
      isSearchExpanded = true
      updateLayout()
      self.window?.makeFirstResponder(searchField)
    }
  }

  var currentSearchQuery: String
  {
    return searchField.stringValue
  }

  func clearSearch(collapse: Bool)
  {
    let hadText: Bool = !searchField.stringValue.isEmpty
    searchField.stringValue = ""
    if collapse
    {
      isSearchExpanded = false
    }
    if hadText
    {
      searchDelegate?.sequenceStripPanel(self, searchQueryDidChange: "")
    }
    updateLayout()
  }

  func controlTextDidChange(_ obj: Notification)
  {
    searchDelegate?.sequenceStripPanel(self, searchQueryDidChange: searchField.stringValue)
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool
  {
    if commandSelector == #selector(NSResponder.insertNewline(_:))
    {
      let backward: Bool = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
      searchDelegate?.sequenceStripPanel(self, stepSearchMatch: !backward)
      return true
    }
    if commandSelector == #selector(NSResponder.cancelOperation(_:))
    {
      clearSearch(collapse: true)
      self.window?.makeFirstResponder(nil)
      return true
    }
    return false
  }

  private func updateLayout()
  {
    let hasTopRow: Bool = hasTiles || hasEntityBar
    let topOffset: CGFloat = hasTopRow ? SequenceStripPanel.topRowHeight : 0.0
    let showSearchControls: Bool = hasEntityBar && currentContent == .polymer
    searchButton.isHidden = !showSearchControls
    searchField.isHidden = !(showSearchControls && isSearchExpanded)
    searchFieldWidthConstraint?.constant = (showSearchControls && isSearchExpanded) ? SequenceStripPanel.searchFieldExpandedWidth : 0.0
    if showSearchControls
    {
      entityBarTrailingConstraint?.constant = isSearchExpanded ? -(28.0 + SequenceStripPanel.searchFieldExpandedWidth) : -24.0
    }
    else
    {
      entityBarTrailingConstraint?.constant = -4.0
    }

    heightConstraint?.constant = SequenceStripPanel.panelHeight(currentContent, hasTopRow: hasTopRow)
    scrollViewTopConstraint?.constant = 2.0 + topOffset
    captionTopConstraint?.constant = 2.0 + topOffset + (currentContent == .polymer ? SequenceStripView.numberRowY - 1.0 : SequenceStripView.structureRowY(for: currentContent) - 1.0)
    hoverTopConstraint?.constant = 2.0 + topOffset + SequenceStripView.letterRowY(for: currentContent) + 1.0
    for laneLabel in laneLabels
    {
      let laneRect: (y: CGFloat, height: CGFloat) = SequenceStripView.laneRect(laneLabel.lane, content: currentContent)
      laneLabel.label.isHidden = !currentContent.lanes.contains(laneLabel.lane)
      laneLabel.centerY.constant = 2.0 + topOffset + laneRect.y + 0.5 * laneRect.height
    }
  }

  func setCaption(_ text: String)
  {
    captionLabel.stringValue = text
    captionLabel.toolTip = text
  }

  func setHoverText(_ text: String)
  {
    hoverLabel.stringValue = text
    hoverLabel.toolTip = text.isEmpty ? nil : text
  }

  func reveal(_ rect: NSRect)
  {
    stripView.scrollToVisible(rect)
  }
}
