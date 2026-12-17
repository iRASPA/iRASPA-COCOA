//
//  BuilderPalette.swift
//  iRASPA
//

import Cocoa
import SymmetryKit

/// The builder owns the library and placement state. Rows are always mapped back to library indices.
final class BuilderPalette: NSView, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSMenuDelegate
{
  static let pasteboardType = NSPasteboard.PasteboardType("org.iraspa.builder.block")
  private static let userCategory = "My Blocks"

  var blocks: [BuilderBlock] = [] { didSet { reloadLibrary() } }
  var onSelect: ((Int) -> Void)?
  var onSaveSelection: (() -> Void)?
  var onRemove: ((Int) -> Void)?

  private let search = NSSearchField()
  private let category = NSPopUpButton(frame: .zero, pullsDown: false)
  private let table = NSTableView()
  private let emptyLabel = NSTextField(labelWithString: "")
  private var visibleIndices: [Int] = []
  private var selectedIndex: Int?
  private var labels: [(name: String, formula: String, subscripted: String)] = []
  private var thumbnails: [Int: NSImage] = [:]

  override init(frame frameRect: NSRect)
  {
    super.init(frame: frameRect)
    setupView()
  }

  required init?(coder: NSCoder)
  {
    super.init(coder: coder)
    setupView()
  }

  private func setupView()
  {
    let header = NSTextField(labelWithString: NSLocalizedString("Building Blocks", comment: "Builder palette title"))
    header.font = .systemFont(ofSize: 13, weight: .semibold)

    search.placeholderString = NSLocalizedString("Search name or formula", comment: "")
    search.delegate = self
    category.controlSize = .small
    category.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    category.target = self
    category.action = #selector(filterBlocks)
    category.setAccessibilityLabel(NSLocalizedString("Block category", comment: ""))

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("block"))
    column.resizingMask = .autoresizingMask
    table.addTableColumn(column)
    table.headerView = nil
    table.style = .inset
    table.rowHeight = 50
    table.backgroundColor = .clear
    table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    table.autoresizingMask = [.width]
    table.allowsMultipleSelection = false
    table.allowsTypeSelect = false
    table.dataSource = self
    table.delegate = self
    table.target = self
    table.action = #selector(chooseBlock)
    table.setDraggingSourceOperationMask(.copy, forLocal: true)
    table.setDraggingSourceOperationMask([], forLocal: false)
    table.setAccessibilityLabel(header.stringValue)
    let menu = NSMenu()
    menu.delegate = self
    table.menu = menu

    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.documentView = table
    emptyLabel.font = .systemFont(ofSize: 12)
    emptyLabel.textColor = .secondaryLabelColor

    let save = NSButton(title: NSLocalizedString("Save Selection", comment: ""), target: self, action: #selector(saveSelection))
    save.bezelStyle = .rounded
    save.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
    save.imagePosition = .imageLeading
    save.toolTip = NSLocalizedString("Save the selected atoms to My Blocks", comment: "")

    for view in [header, search, category, scroll, emptyLabel, save] as [NSView]
    {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }
    for view in [header, search, category, save] as [NSView]
    {
      view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12).isActive = true
      view.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12).isActive = true
    }
    NSLayoutConstraint.activate([
      header.topAnchor.constraint(equalTo: topAnchor, constant: 10),
      search.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 9),
      category.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 7),
      scroll.topAnchor.constraint(equalTo: category.bottomAnchor, constant: 7),
      scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
      scroll.bottomAnchor.constraint(equalTo: save.topAnchor, constant: -9),
      emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
      emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
      save.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -11)
    ])
    reloadLibrary()
  }

  // MARK: - Library and selection

  private func reloadLibrary()
  {
    selectedIndex = nil
    thumbnails.removeAll()
    let elements = PredefinedElements.sharedInstance.elementSet
    labels = blocks.map { block in
      if block.category == "Elements", let number = block.atoms.first?.element, elements.indices.contains(number)
      {
        return (elements[number].name, block.name, block.name)
      }
      let counts = block.atoms.reduce(into: [Int: Int]()) { $0[$1.element, default: 0] += 1 }
      let formula = SKAtomGroupSummary.hillFormula(for: counts)
      return (block.name, formula.plain, formula.subscripted)
    }

    let previous = category.titleOfSelectedItem
    var categories = Set(blocks.map(\.category))
    category.removeAllItems()
    category.addItem(withTitle: NSLocalizedString("All Categories", comment: ""))
    if categories.remove(Self.userCategory) != nil { category.addItem(withTitle: Self.userCategory) }
    category.addItems(withTitles: categories.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    if let previous = previous, category.indexOfItem(withTitle: previous) >= 0
    {
      category.selectItem(withTitle: previous)
    }
    filterBlocks()
  }

  func controlTextDidChange(_ notification: Notification)
  {
    filterBlocks()
  }

  @objc private func filterBlocks()
  {
    let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    let group = category.indexOfSelectedItem > 0 ? category.titleOfSelectedItem : nil
    visibleIndices = blocks.indices.filter { index in
      let label = labels[index]
      return (group == nil || blocks[index].category == group) &&
        (query.isEmpty || label.name.localizedStandardContains(query) ||
          label.formula.localizedStandardContains(query) || label.subscripted.localizedStandardContains(query))
    }
    if group == nil && query.isEmpty
    {
      // Keep the entire periodic table from pushing all the molecular fragments below the fold.
      visibleIndices = visibleIndices.filter { blocks[$0].category != "Elements" } +
                       visibleIndices.filter { blocks[$0].category == "Elements" }
    }
    emptyLabel.stringValue = blocks.isEmpty ? NSLocalizedString("No building blocks", comment: "") : NSLocalizedString("No matching blocks", comment: "")
    emptyLabel.isHidden = !visibleIndices.isEmpty
    table.reloadData()
    if let index = selectedIndex, let row = visibleIndices.firstIndex(of: index)
    {
      table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }
    else
    {
      table.deselectAll(nil)
    }
    if !visibleIndices.isEmpty { table.scrollRowToVisible(0) }
  }

  func clearSelection(resetFilters: Bool)
  {
    selectedIndex = nil
    table.deselectAll(nil)
    if resetFilters
    {
      search.stringValue = ""
      category.selectItem(at: 0)
      filterBlocks()
    }
  }

  /// Reveal even a newly saved block excluded by the current filters, without initiating placement.
  func selectBlock(_ index: Int, reveal: Bool = true)
  {
    guard blocks.indices.contains(index) else { return }
    selectedIndex = index
    if reveal && !visibleIndices.contains(index)
    {
      search.stringValue = ""
      category.selectItem(at: 0)
      filterBlocks()
    }
    guard let row = visibleIndices.firstIndex(of: index) else { return }
    table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    table.scrollRowToVisible(row)
  }

  @objc private func chooseBlock()
  {
    let row = table.selectedRow
    guard visibleIndices.indices.contains(row) else { return }
    let index = visibleIndices[row]
    selectedIndex = index
    onSelect?(index)
  }

  @objc private func saveSelection() { onSaveSelection?() }

  func menuNeedsUpdate(_ menu: NSMenu)
  {
    menu.removeAllItems()
    let row = table.clickedRow
    guard onRemove != nil, visibleIndices.indices.contains(row) else { return }
    let index = visibleIndices[row]
    guard blocks[index].category == Self.userCategory else { return }
    let item = menu.addItem(withTitle: NSLocalizedString("Remove from My Blocks", comment: ""), action: #selector(removeBlock(_:)), keyEquivalent: "")
    item.target = self
    item.tag = index
  }

  @objc private func removeBlock(_ sender: NSMenuItem)
  {
    guard blocks.indices.contains(sender.tag), blocks[sender.tag].category == Self.userCategory else { return }
    onRemove?(sender.tag)
  }

  // MARK: - Table and drag source

  func numberOfRows(in tableView: NSTableView) -> Int { visibleIndices.count }

  func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting?
  {
    guard visibleIndices.indices.contains(row) else { return nil }
    let item = NSPasteboardItem()
    item.setString(String(visibleIndices[row]), forType: Self.pasteboardType)
    return item
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
  {
    guard let id = tableColumn?.identifier, visibleIndices.indices.contains(row) else { return nil }
    let cell = tableView.makeView(withIdentifier: id, owner: self) as? BlockCell ?? BlockCell(frame: .zero)
    cell.identifier = id
    let index = visibleIndices[row]
    let block = blocks[index]
    if thumbnails[index] == nil { thumbnails[index] = Self.thumbnail(for: block) }
    cell.imageView?.image = thumbnails[index]
    let label = labels[index]
    cell.textField?.stringValue = label.name
    let count = block.ports.count
    let ports = count == 1 ? NSLocalizedString("1 port", comment: "") : String(format: NSLocalizedString("%ld ports", comment: ""), count)
    cell.detail.stringValue = [label.subscripted, ports].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    cell.toolTip = "\(label.name) — \(block.category)\n\(cell.detail.stringValue)"
    return cell
  }

  private final class BlockCell: NSTableCellView
  {
    let detail = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect)
    {
      super.init(frame: frameRect)
      let icon = NSImageView()
      let name = NSTextField(labelWithString: "")
      name.font = .systemFont(ofSize: 12, weight: .semibold)
      detail.font = .systemFont(ofSize: 11)
      detail.textColor = .secondaryLabelColor
      name.lineBreakMode = .byTruncatingTail
      detail.lineBreakMode = .byTruncatingTail
      addSubview(icon)
      addSubview(name)
      addSubview(detail)
      imageView = icon
      textField = name
    }

    required init?(coder: NSCoder) { return nil }

    override func layout()
    {
      super.layout()
      imageView?.frame = NSRect(x: 4, y: bounds.midY - 21, width: 46, height: 42)
      let width = max(0, bounds.width - 64)
      textField?.frame = NSRect(x: 57, y: bounds.midY + (isFlipped ? -17 : 0), width: width, height: 17)
      detail.frame = NSRect(x: 57, y: bounds.midY + (isFlipped ? 1 : -16), width: width, height: 15)
    }
  }

  // MARK: - Ball-and-stick thumbnails

  private static let colors = SKColorSet(colorScheme: .jmol)

  static func thumbnail(for block: BuilderBlock, magnification: CGFloat = 1) -> NSImage
  {
    let size = NSSize(width: 46 * magnification, height: 42 * magnification)
    guard !block.atoms.isEmpty else { return NSImage(size: size) }

    // An oblique orthographic view keeps planar rings legible and separates atoms along z.
    let projected = block.atoms.map { atom -> SIMD3<Double> in
      let p = atom.position
      let z = 0.4 * p.x + 0.9165 * p.z
      return SIMD3(0.9165 * p.x - 0.4 * p.z, 0.94 * p.y + 0.342 * z, 0.94 * z - 0.342 * p.y)
    }
    let xs = projected.map(\.x)
    let ys = projected.map(\.y)
    let minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
    let scale = min(21.0, 32 / max(0.01, maxX - minX), 28 / max(0.01, maxY - minY))
    let centerX = (minX + maxX) / 2, centerY = (minY + maxY) / 2
    let points = projected.map { p in
      NSPoint(x: 23 + (p.x - centerX) * scale, y: 21 + (p.y - centerY) * scale)
    }
    let order = projected.indices.sorted { projected[$0].z < projected[$1].z }
    let bonds = block.bonds
    let atoms = block.atoms.map { atom -> (radius: CGFloat, color: NSColor) in
      let color = colors[BuilderBlock.symbol(atom.element)] ?? NSColor.gray
      let radius = (0.15 + 0.28 * BuilderBlock.radius(atom.element)) * scale
      return (CGFloat(min(points.count == 1 ? 11 : 6.5, max(1.25, radius))), color)
    }

    return NSImage(size: size, flipped: false) { _ in
      NSGraphicsContext.current?.cgContext.scaleBy(x: magnification, y: magnification)
      let sticks = NSBezierPath()
      for (a, b) in bonds where points.indices.contains(a) && points.indices.contains(b)
      {
        sticks.move(to: points[a])
        sticks.line(to: points[b])
      }
      sticks.lineWidth = CGFloat(min(3.5, max(1, 0.21 * scale)))
      NSColor(calibratedWhite: 0.36, alpha: 1).setStroke()
      sticks.stroke()
      sticks.lineWidth *= 0.5
      NSColor(calibratedWhite: 0.76, alpha: 1).setStroke()
      sticks.stroke()

      for i in order
      {
        let (r, color) = atoms[i]
        let sphere = NSBezierPath(ovalIn: NSRect(x: points[i].x - r, y: points[i].y - r, width: 2 * r, height: 2 * r))
        let light = color.blended(withFraction: 0.72, of: .white) ?? color
        let shade = color.blended(withFraction: 0.58, of: .black) ?? color
        NSGradient(colors: [light, color, shade])?.draw(in: sphere, relativeCenterPosition: NSPoint(x: -0.32, y: 0.38))
        sphere.lineWidth = 0.5
        shade.setStroke()
        sphere.stroke()
      }
      return true
    }
  }
}
