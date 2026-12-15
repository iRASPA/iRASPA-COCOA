import Cocoa
import simd
import MathKit
import SymmetryKit
import RenderKit
import iRASPAKit

extension RenderTabViewController
{
  var canOpenBuilder: Bool
  {
    guard let proxyProject, proxyProject.isEnabled, proxyProject.isEditable else { return false }
    return proxyProject.representedObject.loadedProjectStructureNode != nil
  }

  @objc func toggleBuilder(_ sender: Any?)
  {
    if builder != nil { closeBuilder(); return }
    guard canOpenBuilder, let host = view as? RenderTabView,
          let item = windowController?.detailTabViewController?.rightSplitViewItem,
          let sidebar = item.viewController as? StructureSidebarTabViewController,
          let builder = sidebar.builder else { return }
    stopMoviePlayback()
    sidebar.show(.builder)
    builder.activate(renderer: self, host: host, item: item)
    self.builder = builder
  }

  func closeBuilder()
  {
    guard let builder else { return }
    self.builder = nil
    builder.deactivate()
  }
}

/// Shared UI and placement workflow for builders based on draggable blocks.
/// Other kinds of editors can implement StructureBuilder without using this layout.
class BlockBuilderViewController: NSViewController, StructureBuilder
{
  var builtIns: [BuilderBlock] { BuilderBlock.library }
  var initialBlockName: String { "Methyl" }
  var templates: [BuilderTopology] { [] }
  var supportsLinkerExchange: Bool { false }
  var allowsNewMolecule: Bool { true }
  func supports(_ structure: Structure) -> Bool { RenderTabViewController.builderCanEdit(structure) }
  func prefers(_ structure: Structure) -> Bool { false }

  private weak var builderTabs: MaterialsBuilderTabViewController?
  private var renderer: RenderTabViewController? { builderTabs?.renderer }
  private var host: RenderTabView? { builderTabs?.host }
  private var activeStructure: Structure? { builderTabs?.activeStructure }
  private let picker = NSPopUpButton(frame: .zero, pullsDown: false)
  private let palette = BuilderPalette(frame: .zero)
  let preview = BuilderPreview(frame: .zero)
  private let thumbnail = NSImageView()
  private lazy var mode = NSSegmentedControl(labels: supportsLinkerExchange ? ["Edit", "Build", "Net"] : ["Edit", "Build"],
                                             trackingMode: .selectOne, target: nil, action: nil)
  private let create = NSPopUpButton(frame: .zero, pullsDown: true)
  private let blockTitle = NSTextField(labelWithString: "")
  private let status = NSTextField(wrappingLabelWithString: "")
  private let port = NSPopUpButton(frame: .zero, pullsDown: false)
  private let length = NSTextField(string: "")
  private let unit = NSTextField(labelWithString: "Å")
  private let twist = NSSlider(value: 0, minValue: -180, maxValue: 180, target: nil, action: nil)
  private let angle = NSTextField(labelWithString: "0°")
  private let scope = NSButton(checkboxWithTitle: "All matching linkers", target: nil, action: nil)
  private let apply = NSButton(title: "Apply", target: nil, action: nil)
  private let cancel = NSButton(title: "Cancel", target: nil, action: nil)
  private let options = NSStackView()
  private let geometry = NSStackView()
  private let rotation = NSStackView()
  private static let libraryKey = "MaterialsBuilder.MyBlocks"
  private static var savedLibrary: Data? { UserDefaults.standard.data(forKey: libraryKey) }
  private var loadedLibrary: Data?
  private var selection = 0
  private var current: BuilderBlock { palette.blocks[selection] }
  private var project: ProjectStructureNode? { renderer?.proxyProject?.representedObject.loadedProjectStructureNode }
  private var site: BuilderSite?
  private var dragging = false
  private var lastDragPoint: NSPoint?
  var isPlacing: Bool { mode.selectedSegment != 0 }
  private var openPorts: [BuilderSite] = []

  override func viewDidLoad()
  {
    super.viewDidLoad()
    palette.onSelect = { [weak self] in self?.choose($0) }
    palette.onSaveSelection = { [weak self] in self?.saveSelection() }
    palette.onRemove = { [weak self] in self?.removeBlock($0) }
    installSidebar()
  }

  func activate(in tabs: MaterialsBuilderTabViewController)
  {
    builderTabs = tabs
    _ = view
    refreshLibraryIfNeeded()
  }

  func deactivate()
  {
    builderTabs = nil
    preview.updateNet(nil)
    openPorts.removeAll()
    invalidatePlacement()
  }

  @objc private func doneBuilding()
  {
    renderer?.closeBuilder()
  }

  private func focusViewport()
  {
    host?.window?.makeFirstResponder(renderer?.currentRenderViewController?.view)
  }

  private func installSidebar()
  {
    let panel = view
    picker.setAccessibilityLabel(NSLocalizedString("Builder", comment: "Materials editor selector"))
    picker.toolTip = "Choose a builder for the current structure"
    picker.widthAnchor.constraint(greaterThanOrEqualToConstant: 158).isActive = true
    let done = NSButton(title: NSLocalizedString("Done", comment: ""), target: self, action: #selector(doneBuilding))
    done.toolTip = "Close the builder and return to structure details"
    let header = NSStackView(views: [picker, NSView(), mode, create, done])
    let horizontal = NSBox()
    let vertical = NSBox()
    horizontal.boxType = .separator
    vertical.boxType = .separator
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    for child in [header, horizontal, palette, vertical, stack] as [NSView]
    {
      child.translatesAutoresizingMaskIntoConstraints = false
      panel.addSubview(child)
    }
    NSLayoutConstraint.activate([
      header.topAnchor.constraint(equalTo: panel.topAnchor, constant: 10),
      header.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
      header.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
      header.heightAnchor.constraint(equalToConstant: 24),
      horizontal.heightAnchor.constraint(equalToConstant: 1),
      horizontal.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
      horizontal.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
      horizontal.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
      palette.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
      palette.topAnchor.constraint(equalTo: horizontal.bottomAnchor),
      palette.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
      vertical.leadingAnchor.constraint(equalTo: palette.trailingAnchor),
      vertical.widthAnchor.constraint(equalToConstant: 1),
      vertical.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
      vertical.topAnchor.constraint(equalTo: palette.topAnchor),
      vertical.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
      stack.leadingAnchor.constraint(equalTo: vertical.trailingAnchor, constant: 12),
      stack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
      stack.topAnchor.constraint(equalTo: palette.topAnchor, constant: 10),
      stack.bottomAnchor.constraint(lessThanOrEqualTo: panel.bottomAnchor, constant: -10)
    ])
    mode.target = self
    mode.action = #selector(modeChanged)
    mode.controlSize = .small
    if supportsLinkerExchange { mode.setToolTip("Show the connected Cu₂–linker net", forSegment: 2) }
    create.addItem(withTitle: "New")
    if allowsNewMolecule
    {
      create.addItem(withTitle: "Empty molecule")
      create.lastItem?.tag = -1
    }
    create.addItem(withTitle: "Empty crystal")
    if !templates.isEmpty { create.menu?.addItem(.separator()) }
    for (index, template) in templates.enumerated()
    {
      create.addItem(withTitle: template.name)
      create.lastItem?.tag = index + 1
    }
    create.target = self
    create.action = #selector(createStructure)
    create.toolTip = "Add a new structure to this project"
    create.widthAnchor.constraint(equalToConstant: 70).isActive = true
    blockTitle.font = .systemFont(ofSize: 13, weight: .semibold)
    blockTitle.lineBreakMode = .byTruncatingTail
    status.font = .systemFont(ofSize: 11)
    status.maximumNumberOfLines = 4
    thumbnail.imageScaling = .scaleProportionallyDown
    thumbnail.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
    thumbnail.heightAnchor.constraint(lessThanOrEqualToConstant: 168).isActive = true
    port.target = self
    port.action = #selector(optionsChanged)
    port.widthAnchor.constraint(equalToConstant: 115).isActive = true
    length.placeholderString = "Auto"
    length.alignment = .right
    length.widthAnchor.constraint(equalToConstant: 67).isActive = true
    length.target = self
    length.action = #selector(optionsChanged)
    length.toolTip = "Bond length in Å. Clear for covalent radii."
    twist.target = self
    twist.action = #selector(optionsChanged)
    twist.isContinuous = true
    twist.widthAnchor.constraint(equalToConstant: 133).isActive = true
    angle.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    scope.target = self
    scope.action = #selector(optionsChanged)
    apply.target = self
    apply.action = #selector(commit)
    apply.bezelStyle = .rounded
    apply.bezelColor = .controlAccentColor
    cancel.target = self
    cancel.action = #selector(invalidatePlacement)
    [port, length, unit].forEach { geometry.addArrangedSubview($0) }
    [NSTextField(labelWithString: "Twist"), twist, angle].forEach { rotation.addArrangedSubview($0) }
    options.orientation = .vertical
    options.alignment = .leading
    options.spacing = 6
    options.addArrangedSubview(geometry)
    options.addArrangedSubview(rotation)
    if supportsLinkerExchange { options.addArrangedSubview(scope) }
    options.addArrangedSubview(NSStackView(views: [cancel, apply]))
    for item in [blockTitle, thumbnail, status, options] as [NSView]
    {
      stack.addArrangedSubview(item)
      item.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
  }

  func refresh()
  {
    builderTabs?.configure(picker)
    let structure = activeStructure
    if supportsLinkerExchange
    {
      preview.updateNet(structure)
      mode.setEnabled(preview.hasNet, forSegment: 2)
      if !preview.hasNet && mode.selectedSegment == 2 { mode.selectedSegment = 1 }
    }
    // The palette filters incoming blocks, not attachment sites already in the model.
    openPorts = structure.map {
      BuilderSite.openPorts(in: $0, library: BuilderBlock.library + palette.blocks.filter { $0.category == "My Blocks" })
    } ?? []
    invalidatePlacement()
  }

  @objc private func modeChanged()
  {
    invalidatePlacement()
    focusViewport()
  }

  private func choose(_ index: Int, reveal: Bool = true)
  {
    guard palette.blocks.indices.contains(index) else { return }
    selection = index
    if reveal && mode.selectedSegment != 2 { mode.selectedSegment = 1 }
    palette.selectBlock(index, reveal: reveal)
    thumbnail.image = BuilderPalette.thumbnail(for: current, magnification: 4)
    thumbnail.setAccessibilityLabel(current.name)
    port.removeAllItems()
    for (i,p) in current.ports.enumerated()
    {
      port.addItem(withTitle: "Port \(i+1) · \(BuilderBlock.symbol(current.atoms[p.atom].element))")
    }
    if current.ports.isEmpty { port.addItem(withTitle: "Free") }
    invalidatePlacement()
  }

  @objc func invalidatePlacement()
  {
    site = nil
    lastDragPoint = nil
    dragging = false
    scope.state = .off
    length.stringValue = ""
    twist.doubleValue = 0
    port.selectItem(at: 0)
    preview.placement = nil
    preview.showNet = mode.selectedSegment == 2
    thumbnail.isHidden = !isPlacing
    preview.sites = isPlacing && !current.ports.isEmpty ? openPorts : []
    options.isHidden = true
    blockTitle.stringValue = isPlacing ? current.name : "Edit selection"
    status.textColor = .secondaryLabelColor
    if !isPlacing { status.stringValue = "Select atoms, then press T to move or R to rotate. Shift-drag selects a region." }
    else if preview.showNet { status.stringValue = "Choose a BDC linker, then click or drop on a bridge to exchange it." }
    else if activeStructure == nil { status.stringValue = "Use New to start a structure, or select an editable structure." }
    else if supportsLinkerExchange && BuilderTopology.supports(current) { status.stringValue = "Drop on a BDC linker to exchange it, on an atom to attach, or in empty space to place." }
    else if current.ports.isEmpty { status.stringValue = "Drag or click in empty space to place this molecule." }
    else { status.stringValue = "Drop on an atom to attach, H to substitute, or empty space to place. Click also works." }
  }

  func handleKey(_ event: NSEvent) -> Bool
  {
    switch event.keyCode
    {
    case 53:
      if site != nil { invalidatePlacement() } else { doneBuilding() }
      return true
    case 36, 76:
      guard preview.placement != nil else { return false }
      commit()
      return true
    default: return false
    }
  }

  func drag(_ sender: NSDraggingInfo, drop: Bool) -> Bool
  {
    guard let host, let source = sender.draggingSource as? NSView, source.isDescendant(of: palette),
          let text = sender.draggingPasteboard.string(forType: BuilderPalette.pasteboardType),
          let index = Int(text), palette.blocks.indices.contains(index) else { return false }
    let point = host.convert(sender.draggingLocation, from: nil)
    guard host.bounds.contains(point) else
    {
      if dragging { invalidatePlacement() }
      return false
    }
    if !dragging || selection != index { choose(index) }
    if !drop && lastDragPoint == point { return preview.placement != nil }
    lastDragPoint = point
    dragging = !drop
    place(at: point)
    return preview.placement != nil
  }

  func place(at point: NSPoint)
  {
    guard let renderer, let host, renderer.canOpenBuilder, let project, let controller = renderer.currentRenderViewController else { return }
    var target = preview.snap(at: point)
    if preview.showNet && (!BuilderTopology.supports(current) || target == nil)
    {
      invalidatePlacement()
      return
    }
    let pick = target == nil ? renderer.pickPoint(point) : []
    if pick.count >= 4, pick[0] == 1, pick[3] >= 0
    {
      let structures = project.renderStructures
      let index = Int(pick[2])
      if structures.indices.contains(index), let structure = structures[index] as? Structure,
         structure.isVisible, supports(structure)
      {
        let count = max(1, structure.numberOfReplicas())
        let nodes = structure.atomTreeController.flattenedLeafNodes()
        let copies = nodes.flatMap { $0.representedObject.copies }.filter { $0.type == .copy }
        let atom = Int(pick[3]) / count
        if copies.indices.contains(atom), let node = nodes.first(where: { $0.representedObject === copies[atom].asymmetricParentAtom })
        {
          let position = BuilderSite.cartesian(copies[atom].position, in: structure)
          target = BuilderSite(structure: structure, position: position, node: node, copy: copies[atom])
        }
      }
    }
    else if pick.first == 0, let structure = activeStructure, let camera = project.renderCamera
    {
      // Intersect the cursor ray with the view plane through this object's centre.
      let metal = controller.view
      let cursor = metal.convert(point, from: host)
      let center = structure.cell.boundingBox.center
      let depth = camera.myGluProject(center + structure.origin, inViewPort: metal.bounds).z
      let world = camera.myGluUnProject(SIMD3<Double>(cursor.x, cursor.y, depth), inViewPort: metal.bounds)
      let local = center + structure.orientation.inverse.act(world - structure.origin - center)
      var position = local - structure.cell.contentShift
      if structure.isFractional
      {
        let f = structure.cell.convertToFractional(local) - structure.cell.contentShift
        position = structure.cell.convertToCartesian(SIMD3<Double>.flip(v: f, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(repeating: 1)))
      }
      if simd_length_squared(position).isFinite
      {
        target = BuilderSite(structure: structure, position: position, node: nil, copy: nil)
      }
    }
    guard let target else
    {
      invalidatePlacement()
      if pick.first != 0 { status.stringValue = "Drop on an editable atom or on empty space." }
      return
    }
    if site?.node !== target.node || site?.structure !== target.structure
    {
      scope.state = .off
      length.stringValue = ""
      twist.doubleValue = 0
      port.selectItem(at: 0)
    }
    site = target
    optionsChanged()
    if !dragging { focusViewport() }
  }

  @objc private func optionsChanged()
  {
    guard let site else { return }
    let value = length.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    let distance = Double(value.replacingOccurrences(of: ",", with: "."))
    if !value.isEmpty && !(0.8...5.0).contains(distance ?? 0)
    {
      status.stringValue = "Enter 0.8–5.0 Å or clear the field for Auto."
      preview.placement = nil
      apply.isEnabled = false
      return
    }
    let plan = site.placement(current, port: port.indexOfSelectedItem, twist: twist.doubleValue * .pi / 180,
                              length: distance, exchange: supportsLinkerExchange ? (scope.state == .on ? .all : .single) : .disabled)
    preview.placement = plan
    guard let plan, !preview.showNet || plan.exchange else
    {
      preview.placement = nil
      options.isHidden = true
      status.stringValue = "No compatible connection. Try empty space or another block."
      return
    }
    let clash = !dragging && plan.hasCloseContact()
    preview.warning = clash || plan.saturated
    apply.isEnabled = !dragging
    options.isHidden = dragging
    blockTitle.stringValue = plan.action
    scope.isHidden = !plan.exchange
    geometry.isHidden = !plan.exchange && plan.connection == nil
    length.isHidden = plan.exchange
    unit.isHidden = plan.exchange
    rotation.isHidden = plan.exchange || current.atoms.count == 1
    if plan.exchange && port.numberOfItems != 2
    {
      port.removeAllItems()
      port.addItems(withTitles: ["Original", "Flip ends"])
    }
    else if !plan.exchange && port.item(at: 0)?.title == "Original"
    {
      port.removeAllItems()
      for i in current.ports.indices { port.addItem(withTitle: "Port \(i+1)") }
    }
    angle.stringValue = "\(Int(twist.doubleValue.rounded()))°"
    var info = [site.structure.displayName]
    if plan.exchange { info.append(plan.groups.count == 1 ? "1 linker" : "\(plan.groups.count) linkers") }
    if let (a,b) = plan.connection
    {
      length.placeholderString = String(format: "%.2f", simd_distance(a,b))
      info.append(String(format: "%.2f Å", simd_distance(a,b)))
      if let cutoff = plan.bondCutoff, simd_distance(a,b) >= cutoff || simd_distance(a,b) < 0.8
      {
        status.stringValue = String(format: "Outside the bond range (0.8 to < %.2f Å).", cutoff)
        apply.isEnabled = false
        return
      }
    }
    if site.structure.periodicDomain != nil
    {
      info.append(site.structure.spaceGroupHallNumber == 1 ? "Periodic images" : "All symmetry images")
    }
    if clash { info.append("Close contact") }
    if plan.saturated { info.append("Check valence") }
    status.textColor = preview.warning ? .systemOrange : .secondaryLabelColor
    status.stringValue = info.joined(separator: " · ")
  }

  @objc private func commit()
  {
    guard !dragging, let renderer, renderer.canOpenBuilder, let project, let site, site.structure.isVisible, supports(site.structure),
          project.renderStructures.contains(where: { $0 as? Structure === site.structure }),
          renderer.windowController?.isPlayingMovie != true else { invalidatePlacement(); return }
    if let node = site.node, !site.structure.atomTreeController.flattenedLeafNodes().contains(node)
    {
      invalidatePlacement()
      return
    }
    optionsChanged()
    guard let plan = preview.placement, apply.isEnabled else { return }
    let first = site.structure.atomTreeController.rootNodes.isEmpty
    let inserts = plan.groups.map { (name: current.name, atoms: $0) }
    guard renderer.applyBuilderEdit(to: site.structure, removing: plan.removed, inserting: inserts, actionName: plan.action)
    else { status.stringValue = "Could not apply this edit."; return }
    if first { project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox); renderer.redraw() }
    invalidatePlacement()
    focusViewport()
  }

  @objc private func createStructure()
  {
    guard create.indexOfSelectedItem > 0, let tag = create.selectedItem?.tag else { return }
    let template = tag > 0 ? templates[tag - 1] : nil
    if builderTabs?.createStructure(molecule: tag == -1, template: template) != true
    {
      status.stringValue = "Open the structure list to create a structure."
    }
  }

  // Another document window can add or remove saved blocks while this tab is inactive.
  private func refreshLibraryIfNeeded()
  {
    let data = Self.savedLibrary
    let initial = palette.blocks.isEmpty
    guard initial || data != loadedLibrary else { return }
    let name = initial ? initialBlockName : current.name
    loadedLibrary = data
    palette.blocks = builtIns + Self.userBlocks(from: data)
    choose(palette.blocks.firstIndex { $0.name == name } ?? 0, reveal: initial)
  }

  private static func userBlocks(from data: Data?) -> [BuilderBlock]
  {
    guard let data, let blocks = try? JSONDecoder().decode([BuilderBlock].self, from: data) else { return [] }
    return blocks.filter { b in
      b.category == "My Blocks" && (1...512).contains(b.atoms.count) &&
        b.ports.allSatisfy { b.atoms.indices.contains($0.atom) && simd_length_squared($0.direction) > 0 }
    }
  }

  private func updateLibrary(_ user: [BuilderBlock], select index: Int)
  {
    guard let data = try? JSONEncoder().encode(user) else { return }
    UserDefaults.standard.set(data, forKey: Self.libraryKey)
    loadedLibrary = data
    palette.blocks = builtIns + user
    choose(index)
    refresh()
  }

  private func removeBlock(_ index: Int)
  {
    guard palette.blocks.indices.contains(index), palette.blocks[index].category == "My Blocks" else { return }
    var user = Self.userBlocks(from: Self.savedLibrary)
    let name = palette.blocks[index].name
    user.removeAll { $0.name == name }
    updateLibrary(user, select: 0)
  }

  private func saveSelection()
  {
    guard let structure = activeStructure, let window = host?.window else { return }
    let tree = structure.atomTreeController
    let selected = Set(tree.selectedTreeNodes.flatMap { $0.flattenedLeafNodes() })
    let nodes = tree.flattenedLeafNodes().filter { selected.contains($0) }
    guard (1...512).contains(nodes.count) else
    {
      status.stringValue = "Select 1–512 atoms in one structure using Edit mode."
      return
    }
    guard let (atoms,ports) = BuilderSite.fragment(nodes, in: structure) else
    {
      status.stringValue = "Select a finite fragment of a molecule or a P1 crystal."
      return
    }
    let alert = NSAlert()
    alert.messageText = "Save to My Blocks"
    alert.informativeText = "\(nodes.count) atoms · \(ports.count) attachment ports from bonds crossing the selection."
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
    field.placeholderString = "Unique block name"
    alert.accessoryView = field
    alert.addButton(withTitle: "Save")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    alert.beginSheetModal(for: window) { [weak self] result in
      guard result == .alertFirstButtonReturn, let self else { return }
      let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      var user = Self.userBlocks(from: Self.savedLibrary)
      guard !name.isEmpty, !(BuilderBlock.library + user).contains(where: { $0.name == name }) else
      {
        self.status.stringValue = "Use a unique, non-empty name."
        return
      }
      user.append(BuilderBlock(name: name, category: "My Blocks", atoms: atoms, ports: ports))
      self.updateLibrary(user, select: self.builtIns.count + user.count - 1)
    }
  }
}
