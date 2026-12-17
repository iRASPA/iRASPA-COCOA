import Cocoa
import simd
import MathKit
import iRASPAKit
import SymmetryKit
import RenderKit

final class BuilderTools: NSVisualEffectView, NSPopoverDelegate
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private weak var target: Structure?
  private var renderer: RenderTabViewController? { tabs?.renderer }
  private let name = NSTextField(labelWithString: "")
  private let bar = NSStackView()
  private let details = NSStackView()
  private var inlineLayout: [NSLayoutConstraint] = []
  private var wrappedLayout: [NSLayoutConstraint] = []
  private let caption = NSTextField(labelWithString: "")
  private let coordinates = (0..<3).map { _ in NSTextField(string: "") }
  private let branch = NSButton(checkboxWithTitle: "Move branch", target: nil, action: nil)
  private let elements = NSPopUpButton()
  private var buttons: [NSButton] = []
  private var popover: NSPopover?
  private(set) var order: [SKAtomTreeNode] = []
  private var drawing = false
  private var measuring = false

  init(tabs: MaterialsBuilderTabViewController)
  {
    super.init(frame: .zero)
    self.tabs = tabs
    for row in [bar, details]
    {
      row.translatesAutoresizingMaskIntoConstraints = false
      row.alignment = .centerY
      addSubview(row)
    }
    bar.spacing = 3
    let actions = [("cursorarrow","Select"), ("arrow.up.and.down.and.arrow.left.and.right","Move selection"),
                   ("rotate.3d","Rotate selection"), ("pencil","Draw atoms"), ("link","Edit bond between two atoms"),
                   ("ruler","Measure or edit geometry"), ("trash","Delete selected atoms or bonds"),
                   ("tag","Named selections"), ("clock.arrow.circlepath","Construction history"),
                   ("square.stack.3d.up","Combine structures, adsorb or pack molecules")]
    for (i, action) in actions.enumerated()
    {
      if i == 3 || i == 7
      {
        let divider = NSBox()
        divider.boxType = .separator
        divider.widthAnchor.constraint(equalToConstant: 1).isActive = true
        divider.heightAnchor.constraint(equalToConstant: 18).isActive = true
        bar.addArrangedSubview(divider)
      }
      let image = NSImage(systemSymbolName: action.0, accessibilityDescription: action.1)
      let button = NSButton(title: image == nil ? String(action.1.prefix(1)) : "", target: self, action: #selector(performTool))
      button.image = image
      button.bezelStyle = .accessoryBarAction
      button.setButtonType(.pushOnPushOff)
      button.toolTip = action.1
      button.tag = i
      button.setAccessibilityLabel(action.1)
      let width = button.widthAnchor.constraint(equalToConstant: 28)
      width.priority = .defaultHigh
      width.isActive = true
      button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      button.heightAnchor.constraint(equalToConstant: 26).isActive = true
      buttons.append(button)
      bar.addArrangedSubview(button)
    }
    name.font = .boldSystemFont(ofSize: 11)
    name.lineBreakMode = .byTruncatingMiddle
    name.setContentHuggingPriority(.init(100), for: .horizontal)
    name.setContentCompressionResistancePriority(.init(200), for: .horizontal)
    details.detachesHiddenViews = true
    details.spacing = 5
    details.addArrangedSubview(name)
    details.addArrangedSubview(caption)
    caption.font = .systemFont(ofSize: 11)
    caption.textColor = .secondaryLabelColor
    caption.lineBreakMode = .byTruncatingTail
    caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    for (i, field) in coordinates.enumerated()
    {
      field.tag = i
      field.target = self
      field.action = #selector(editGeometry)
      field.controlSize = .small
      field.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
      field.alignment = .right
      let width = field.widthAnchor.constraint(equalToConstant: 73)
      width.priority = .defaultHigh
      width.isActive = true
      details.addArrangedSubview(field)
    }
    elements.addItems(withTitles: PredefinedElements.sharedInstance.elementSet.dropFirst().map(\.chemicalSymbol))
    elements.selectItem(at: 5)
    elements.controlSize = .small
    details.addArrangedSubview(elements)
    branch.controlSize = .small
    branch.state = .on
    condition.widthAnchor.constraint(equalToConstant: 78).isActive = true
    selectionName.widthAnchor.constraint(equalToConstant: 128).isActive = true
    details.addArrangedSubview(branch)

    // Reserve room for all three coordinates so picking an atom never moves the tools.
    NSLayoutConstraint.activate([
      bar.topAnchor.constraint(equalTo: topAnchor, constant: 6),
      bar.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -16),
      details.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
    ])
    inlineLayout = [
      bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      details.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 14),
      details.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
      heightAnchor.constraint(equalToConstant: 38)
    ]
    wrappedLayout = [
      bar.centerXAnchor.constraint(equalTo: centerXAnchor),
      details.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
      details.centerYAnchor.constraint(equalTo: bottomAnchor, constant: -16),
      heightAnchor.constraint(equalToConstant: 62)
    ]
    NSLayoutConstraint.activate(wrappedLayout)
  }

  required init?(coder: NSCoder) { fatalError("Programmatic toolbar") }

  override func setFrameSize(_ newSize: NSSize)
  {
    super.setFrameSize(newSize)
    let wrap = newSize.width < 720
    guard !wrappedLayout.isEmpty, wrap != wrappedLayout[0].isActive else { return }
    NSLayoutConstraint.deactivate(wrap ? inlineLayout : wrappedLayout)
    NSLayoutConstraint.activate(wrap ? wrappedLayout : inlineLayout)
  }

  func attach(to host: RenderTabView)
  {
    installRenderStrip(in: host)
    NotificationCenter.default.addObserver(self, selector: #selector(refresh),
      name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: nil)
  }

  func closePanel() { popover?.close() }

  func detach()
  {
    NotificationCenter.default.removeObserver(self)
    popover?.close()
    renderer?.endBuilderTransform()
    order.removeAll()
    target = nil
    measuring = false
    drawing = false
    removeFromSuperview()
  }

  private var editor: BuilderGeometryEditor?
  {
    guard let target else { return nil }
    return BuilderGeometryEditor(structure: target, atoms: order.map(\.representedObject))
  }

  @objc func refresh()
  {
    let active = tabs?.activeStructure
    if target !== active
    {
      target = active
      popover?.close()
      renderer?.endBuilderTransform()
      order.removeAll()
      measuring = false
      drawing = false
    }
    isHidden = active == nil
    guard let active else { return }
    let previewing = tabs?.activeBuilder?.preview.productProject != nil
    for button in buttons { button.isEnabled = !previewing }
    if previewing
    {
      name.stringValue = "Preview"
      caption.stringValue = "Drag to rotate · Scroll to zoom"
      for field in coordinates { field.isHidden = true }
      elements.isHidden = true
      branch.isHidden = true
      return
    }
    let selected = Set(active.atomTreeController.selectedTreeNodes.flatMap { $0.flattenedLeafNodes() })
    order.removeAll { !selected.contains($0) }
    let extra = selected.subtracting(order)
    if !extra.isEmpty { order += active.atomTreeController.flattenedLeafNodes().filter(extra.contains) }
    let count = order.count
    name.stringValue = active.displayName + (count > 0 ? "  ·  \(count) selected" : "")
    name.toolTip = active.displayName
    let editable = RenderTabViewController.builderCanEdit(active)
    let simple = (active.spaceGroupHallNumber ?? 1) == 1
    buttons[1].isEnabled = count > 0
    buttons[2].isEnabled = count > 1
    buttons[3].isEnabled = editable
    buttons[4].isEnabled = editable && simple && count == 2
    buttons[6].isEnabled = editable && (count > 0 || !active.bondSetController.selectedObjects.isEmpty)
    let history = BuilderHistory(active)
    buttons[8].isEnabled = history.construction != nil || !history.steps.isEmpty
    buttons[9].isEnabled = editable
    for button in buttons { button.state = .off }
    let mode = renderer?.transformGizmoState.activeMode
    let selectedTool = drawing ? 3 : measuring ? 5 : mode == .translate ? 1 : mode == .rotate ? 2 : 0
    buttons[selectedTool].state = .on
    elements.isHidden = !drawing
    branch.isHidden = drawing || !simple || !(2...4).contains(count)
    let values = (try? editor?.values()) ?? []
    let labels = [measuring ? "Click 1–4 atoms in order" : "Command-click to select more atoms", "XYZ Å", "Length Å", "Angle °", "Torsion °"]
    caption.stringValue = drawing ? "Click to place" : count > 4 ? "Select up to four atoms" :
      (count > 0 && values.isEmpty ? "Undefined geometry" : labels[count])
    let sites = order.prefix(4).map { "\($0.representedObject.displayName) #\($0.representedObject.tag + 1)" }
    caption.toolTip = sites.isEmpty ? "The ruler collects up to four clicks in order." : sites.joined(separator: " → ")
    for (i, field) in coordinates.enumerated()
    {
      field.isHidden = drawing || !values.indices.contains(i)
      field.isEditable = simple
      if values.indices.contains(i)
      {
        field.stringValue = String(format: "%.8g", values[i])
        field.setAccessibilityLabel(count == 1 ? ["X","Y","Z"][i] : caption.stringValue)
        field.toolTip = simple ? "Press Return to edit. The last selected site moves." : "Read only for symmetry-constrained sites."
      }
    }
  }

  @discardableResult func stopPicking() -> Bool
  {
    guard drawing || measuring else { return false }
    drawing = false
    measuring = false
    refresh()
    return true
  }

  /// In ruler mode plain clicks accumulate sites in pick order on the active structure.
  func measure(_ pick: [Int32]) -> Bool
  {
    guard measuring else { return false }
    edit { renderer, structure, project, _ in
      let tree = structure.atomTreeController
      var nodes = Set(order)
      if pick.first == 0 { nodes.removeAll() }
      else
      {
        guard pick.count >= 4, pick[0] == 1, pick[3] >= 0,
              project.renderStructures.indices.contains(Int(pick[2])),
              project.renderStructures[Int(pick[2])] as? Structure === structure else { return }
        let leaves = tree.flattenedLeafNodes()
        let copies = leaves.flatMap { $0.representedObject.copies }.filter { $0.type == .copy }
        let index = Int(pick[3]) / max(1, structure.numberOfReplicas())
        guard copies.indices.contains(index), let node = leaves.first(where: { $0.representedObject === copies[index].asymmetricParentAtom }) else { return }
        if nodes.contains(node) { nodes.remove(node) }
        else
        {
          if nodes.count >= 4 { nodes.removeAll() }
          nodes.insert(node)
        }
      }
      renderer.setCurrentSelection(object: structure, atomSelection: nodes, previousAtomSelection: tree.selectedTreeNodes,
        bondSelection: [], previousBondSelection: structure.bondSetController.selectedObjects)
    }
    return true
  }

  private func edit(_ body: (RenderTabViewController, Structure, ProjectStructureNode, iRASPADocument) throws -> Void)
  {
    guard tabs?.activeBuilder?.preview.productProject == nil, let target, target === tabs?.activeStructure,
          let renderer, renderer.windowController?.isPlayingMovie != true,
          let project = renderer.proxyProject?.representedObject.loadedProjectStructureNode,
          let document = renderer.windowController?.currentDocument else { return }
    project.undoManager.beginUndoGrouping()
    defer { project.undoManager.endUndoGrouping() }
    do { try body(renderer, target, project, document); refresh() }
    catch
    {
      refresh()
      let label = NSTextField(wrappingLabelWithString: error.localizedDescription)
      label.preferredMaxLayoutWidth = 250
      show([label], at: caption)
    }
  }

  @objc private func editGeometry(_ field: NSTextField)
  {
    guard field.isEditable, !field.isHidden, let editor, let value = field.builderNumber else { refresh(); return }
    edit { renderer, structure, project, document in
      let positions = try editor.positions(value: value, component: field.tag, branch: branch.state == .on)
      renderer.editBuilderPositions(positions, in: structure, project: project, document: document)
    }
  }

  @objc private func performTool(_ button: NSButton)
  {
    guard let tabs, let renderer, target === tabs.activeStructure, let target else { return }
    defer { refresh() }
    if button.tag < 7
    {
      (tabs.activeBuilder as? BlockBuilderViewController)?.selectEditMode()
      drawing = button.tag == 3 && !drawing
      measuring = button.tag == 5 && !measuring
      if button.tag != 1 && button.tag != 2 { renderer.endBuilderTransform() }
      refresh()
    }
    switch button.tag
    {
    case 1: renderer.toggleTransformGizmoTranslate(button)
    case 2: renderer.toggleTransformGizmoRotate(button)
    case 4:
      let choices = ["Single","Double","Partial","Triple","Remove"].enumerated().map { index, title in
        let item = NSButton(title: title, target: self, action: #selector(bond))
        item.tag = index
        return item
      }
      show(choices, at: button)
    case 6:
      edit { renderer, structure, project, document in
        if !order.isEmpty
        {
          _ = renderer.applyBuilderEdit(to: structure, removing: Array(structure.atomTreeController.selectedTreeNodes),
                                        inserting: [], actionName: "Delete Atoms")
        }
        else
        {
          let bonds = structure.bondSetController
          let kept = bonds.arrangedObjects.enumerated().compactMap { bonds.selectedObjects.contains($0.offset) ? nil : $0.element }
          renderer.editBuilderBonds(kept, selection: [], in: structure, project: project, document: document)
        }
      }
    case 7: showSelections(target, at: button)
    case 8: showHistory(target, at: button)
    case 9: show([BuilderPackingPanel(tabs: tabs, host: target)], at: button)
    default: window?.makeFirstResponder(renderer.currentRenderViewController?.view)
    }
  }

  @objc private func bond(_ sender: NSButton)
  {
    popover?.close()
    edit { renderer, structure, project, document in
      guard order.count == 2 else { return }
      let a = order[0].representedObject, b = order[1].representedObject
      guard let first = a.copies.first, let second = b.copies.first else { return }
      var list = structure.bondSetController.arrangedObjects
      var edge = Structure.BuilderBond(a,b)
      if let i = list.firstIndex(of: edge) { edge = list.remove(at: i) }
      var selected = IndexSet()
      if let type = Structure.BuilderBond.SKBondType(rawValue: sender.tag)
      {
        edge.bondType = type
        let d = BuilderSite.cartesian(first.position - second.position, in: structure)
        let external = simd_length(d - BuilderSite.displacement(d, in: structure)) > 1e-6
        edge.copies = [SKBondNode(atom1: first, atom2: second, boundaryType: external ? .external : .internal)]
        selected.insert(list.count)
        list.append(edge)
      }
      renderer.editBuilderBonds(list, selection: selected, in: structure, project: project, document: document)
    }
  }

  func draw(at point: NSPoint) -> Bool
  {
    guard drawing, let host = tabs?.host, let metal = renderer?.currentRenderViewController?.view else { return false }
    edit { renderer, structure, project, _ in
      guard let camera = project.renderCamera else { return }
      let cursor = metal.convert(point, from: host)
      let center = structure.cell.boundingBox.center
      let depth = camera.myGluProject(center + structure.origin, inViewPort: metal.bounds).z
      let world = camera.myGluUnProject(SIMD3<Double>(cursor.x, cursor.y, depth), inViewPort: metal.bounds)
      let local = center + structure.orientation.inverse.act(world - structure.origin - center)
      var position = local - structure.cell.contentShift
      if structure.isFractional
      {
        let f = structure.cell.convertToFractional(local) - structure.cell.contentShift
        position = structure.cell.convertToCartesian(SIMD3<Double>.flip(v: f, flip: structure.cell.contentFlip, boundary: SIMD3(repeating: 1)))
      }
      let atom = BuilderAtom(element: elements.indexOfSelectedItem + 1, position: position)
      _ = renderer.applyBuilderEdit(to: structure, removing: [], inserting: [(BuilderBlock.symbol(atom.element), [atom])], actionName: "Draw Atom")
    }
    return true
  }

  func popoverDidClose(_ notification: Notification)
  {
    guard let panel = notification.object as? NSPopover else { return }
    let content = panel.contentViewController?.view as? NSStackView
    (content?.arrangedSubviews.first as? BuilderPackingPanel)?.dismiss()
    if panel === popover { popover = nil }
  }

  private func show(_ views: [NSView], at button: NSView)
  {
    popover?.close()
    let content = NSStackView(views: views)
    content.orientation = .vertical
    content.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
    content.frame.size = content.fittingSize
    let controller = NSViewController()
    controller.view = content
    let panel = NSPopover()
    panel.delegate = self
    panel.contentViewController = controller
    // A packing preview must stay open while the user rotates it.
    panel.behavior = views.first is BuilderPackingPanel ? .applicationDefined : .transient
    panel.show(relativeTo: button.bounds, of: button, preferredEdge: button.isFlipped ? .minY : .maxY)
    popover = panel
  }

  private let saved = NSPopUpButton()
  private let kind = NSPopUpButton()
  private let selectionName = NSTextField(string: "")
  private let condition = NSTextField(string: "")
  private let hint = NSTextField(labelWithString: "")

  private func showSelections(_ structure: Structure, at button: NSButton)
  {
    let rules = BuilderHistory(structure).queries
    saved.removeAllItems()
    saved.addItems(withTitles: Set(structure.builderSelections.keys).union(rules.keys).sorted())
    kind.removeAllItems()
    kind.addItems(withTitles: ["Current atoms","Element","Coordination","Z range (Å)"])
    kind.target = self
    kind.action = #selector(changeKind)
    selectionName.placeholderString = "Selection name"
    selectionName.stringValue = ""
    condition.stringValue = ""
    changeKind()
    let recall = NSButton(title: "Select", target: self, action: #selector(recallSelection))
    let remove = NSButton(title: "Remove", target: self, action: #selector(updateSelection))
    remove.tag = 1
    remove.isEnabled = saved.numberOfItems > 0
    recall.isEnabled = remove.isEnabled
    let row = NSStackView(views: [saved, recall, remove])
    let save = NSButton(title: "Save", target: self, action: #selector(updateSelection))
    show([row, NSStackView(views: [selectionName, kind, condition, save]), hint], at: button)
  }

  @objc private func changeKind()
  {
    condition.isEnabled = kind.indexOfSelectedItem != 0
    condition.placeholderString = ["","C","4","0  10"][kind.indexOfSelectedItem]
    hint.stringValue = kind.indexOfSelectedItem == 0 ? "Keep these atoms as they move." : "Recalculate matching atoms when selected."
  }

  @objc private func updateSelection(_ button: NSButton)
  {
    let remove = button.tag == 1
    let name = remove ? saved.titleOfSelectedItem ?? "" : selectionName.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { hint.stringValue = "Enter a selection name."; return }
    edit { renderer, structure, project, document in
      var history = BuilderHistory(structure), selections = structure.builderSelections
      if !remove && (history.queries[name] != nil || selections[name] != nil)
      { hint.stringValue = "Choose a unique name."; return }
      if remove { selections[name] = nil; history.queries[name] = nil }
      else
      {
        let text = condition.stringValue.trimmingCharacters(in: .whitespaces)
        switch kind.indexOfSelectedItem
        {
        case 0:
          guard !order.isEmpty else { hint.stringValue = "Select atoms first."; return }
          selections[name] = Set(order.map(\.representedObject))
        case 1:
          guard let i = PredefinedElements.sharedInstance.elementSet.firstIndex(where: { $0.chemicalSymbol.lowercased() == text.lowercased() }),
                i > 0 else { hint.stringValue = "Enter an element symbol."; return }
          history.queries[name] = .element(i)
        case 2:
          guard let n = Int(text), n >= 0 else { hint.stringValue = "Enter a nonnegative bond count."; return }
          history.queries[name] = .coordination(n)
        default:
          let range = text.split(whereSeparator: \.isWhitespace)
          guard range.count == 2, let low = Double(range[0]), let high = Double(range[1]),
                low.isFinite, high.isFinite, low <= high else { hint.stringValue = "Enter minimum and maximum Z in Å."; return }
          history.queries[name] = .zRange(low, high)
        }
      }
      renderer.editBuilderSelections(selections, history: history, in: structure, project: project, document: document)
      popover?.close()
    }
  }

  @objc private func recallSelection()
  {
    guard let name = saved.titleOfSelectedItem else { return }
    edit { renderer, structure, _, _ in
      let members = structure.builderSelections[name] ?? BuilderHistory(structure).queries[name]?.evaluate(in: structure) ?? []
      let tree = structure.atomTreeController
      let nodes = Set(tree.flattenedLeafNodes().filter { members.contains($0.representedObject) })
      renderer.setCurrentSelection(object: structure, atomSelection: nodes, previousAtomSelection: tree.selectedTreeNodes,
        bondSelection: [], previousBondSelection: structure.bondSetController.selectedObjects, actionName: "Select " + name)
      popover?.close()
    }
  }

  private let historyMenu = NSPopUpButton()

  private func showHistory(_ structure: Structure, at button: NSButton)
  {
    let history = BuilderHistory(structure)
    var views: [NSView] = []
    if let description = history.construction
    {
      let label = NSTextField(wrappingLabelWithString: description)
      label.preferredMaxLayoutWidth = 350
      label.isSelectable = true
      views.append(label)
    }
    guard !history.steps.isEmpty else { show(views, at: button); return }
    historyMenu.removeAllItems()
    for (i, step) in history.steps.enumerated().reversed() { historyMenu.addItem(withTitle: "\(i + 1)  \(step.title)") }
    let restore = NSButton(title: "Restore in Place", target: self, action: #selector(restoreStep))
    restore.isEnabled = history.steps.last?.signature == BuilderHistory.fingerprint(structure) && structure.builderSelections.isEmpty
    restore.toolTip = "Manual changes or static selections are preserved by rebuilding in a new scene."
    let copy = NSButton(title: "Build in New Scene", target: self, action: #selector(restoreStep))
    copy.tag = 1
    show(views + [historyMenu, NSStackView(views: [restore, copy])], at: button)
  }

  @objc private func restoreStep(_ sender: NSButton)
  {
    guard let tabs, let target, target === tabs.activeStructure, let document = renderer?.windowController?.currentDocument else { return }
    var history = BuilderHistory(target)
    let i = history.steps.count - historyMenu.indexOfSelectedItem - 1
    guard history.steps.indices.contains(i) else { return }
    do
    {
      let step = history.steps[i]
      let structure = try step.build(document: document)
      guard BuilderHistory.fingerprint(structure) == step.signature else { throw CrystalCutSource.Invalid("Recipe version mismatch.") }
      popover?.close()
      if sender.tag == 1
      {
        history.steps = Array(history.steps.prefix(i+1))
        history.write(to: structure)
        if !tabs.insertDerivedStructure(structure) { NSSound.beep() }
      }
      else
      {
        edit { renderer, current, project, document in
          guard let frame = project.sceneList.selectedScene?.selectedMovie?.selectedFrame, frame.object === current,
                current.builderSelections.isEmpty, history.steps.last?.signature == BuilderHistory.fingerprint(current) else { return }
          history.steps = Array((history.steps + [step]).suffix(32))
          history.write(to: structure)
          renderer.exchangeBuilderGeometry(current, with: structure, frame: frame, project: project, document: document)
        }
      }
    }
    catch { show([NSTextField(labelWithString: error.localizedDescription)], at: buttons[8]) }
  }
}
