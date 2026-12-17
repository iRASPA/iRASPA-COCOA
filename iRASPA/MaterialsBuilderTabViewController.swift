import Cocoa
import simd
import iRASPAKit
import SymmetryKit

extension NSTextField
{
  var builderNumber: Double?
  {
    let parts = stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: ",", with: ".").components(separatedBy: "/")
    guard parts.count <= 2, let value = Double(parts[0]) else { return nil }
    let result = parts.count == 1 ? value : value / (Double(parts[1]) ?? 0)
    return result.isFinite ? result : nil
  }
}

/// A page owns its controls and library. Only the active page receives viewport events.
protocol StructureBuilder: NSViewController
{
  func supports(_ structure: Structure) -> Bool
  func prefers(_ structure: Structure) -> Bool
  func activate(in tabs: MaterialsBuilderTabViewController)
  func deactivate()
  func refresh()
  var preview: BuilderPreview { get }
  var isPlacing: Bool { get }
  func handleKey(_ event: NSEvent) -> Bool
  func drag(_ sender: NSDraggingInfo, drop: Bool) -> Bool
  func place(at point: NSPoint)
  func invalidatePlacement()
}

/// The title describes the active editor. Only operations that can work on
/// the selected structure are offered alongside it.
final class BuilderHeader: NSStackView
{
  let boundary = BuilderBoundary()
  let title = NSTextField(labelWithString: "")
  let tools = NSPopUpButton(frame: .zero, pullsDown: true)

  override init(frame: NSRect)
  {
    super.init(frame: frame)
    title.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
    title.lineBreakMode = .byTruncatingTail
    title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    tools.setAccessibilityLabel("Construction tools")
    tools.controlSize = .small
    addArrangedSubview(title)
    addArrangedSubview(tools)
  }

  required init?(coder: NSCoder) { fatalError("Programmatic header") }
}

final class MaterialsBuilderTabViewController: BorderlessSidebarTabViewController
{
  private(set) weak var renderer: RenderTabViewController?
  private(set) weak var host: RenderTabView?
  private(set) weak var activeBuilder: StructureBuilder?
  private weak var sidebarItem: NSSplitViewItem?
  private var wasCollapsed = false

  lazy var commonTools = BuilderTools(tabs: self)

  var inputs: [Structure]
  {
    guard let project = renderer?.proxyProject?.representedObject.loadedProjectStructureNode else { return [] }
    let selected = project.sceneList.scenes.flatMap { $0.selectedMovies }.flatMap { $0.selectedFrames }
    let ids = Set(selected.map { ObjectIdentifier($0.object) })
    let structures = project.renderStructures.compactMap { $0 as? Structure }.filter { $0.isVisible }
    return structures.filter { ids.contains(ObjectIdentifier($0)) } + structures.filter { !ids.contains(ObjectIdentifier($0)) }
  }

  private weak var previousStructure: Structure?
  private var emptyPage: NSTabViewItem?

  var activeStructure: Structure?
  {
    guard let renderer, renderer.canOpenBuilder,
          let project = renderer.proxyProject?.representedObject.loadedProjectStructureNode,
          let movie = project.sceneList.selectedScene?.selectedMovie,
          let frame = movie.selectedFrame, movie.selectedFrames.contains(where: { $0 === frame }),
          let selected = frame.object as? Structure, selected.isVisible,
          tabViewItems.indices.contains(where: { supports(selected, at: $0) }) else { return nil }
    return selected
  }

  private func primaryIndex(for structure: Structure) -> Int?
  {
    // Specialized material types take precedence over their storage type.
    var fallback: Int?
    for (index, item) in tabViewItems.enumerated()
    {
      guard let page = item.viewController as? StructureBuilder, page.supports(structure) else { continue }
      if page.prefers(structure) { return index }
      if fallback == nil { fallback = index }
    }
    return fallback
  }

  /// Only operations with a separate product (slab, particle, interface)
  /// add a scene from the tools panel. Their source stays intact.
  func insertDerivedStructure(_ structure: Structure) -> Bool
  {
    guard let renderer, renderer.canOpenBuilder,
          let master = renderer.windowController?.masterTabViewController?.masterViewController as? NSViewController,
          let tabs = master.children.first as? NSTabViewController,
          let list = tabs.tabViewItems.compactMap({ $0.viewController as? MovieListViewController }).first,
          list.proxyProject === renderer.proxyProject, list.insertDerivedStructure(structure) else { return false }
    renderer.view.window?.makeFirstResponder(renderer.currentRenderViewController?.view)
    return true
  }

  private func supports(_ structure: Structure, at index: Int) -> Bool
  {
    guard tabViewItems.indices.contains(index), let page = tabViewItems[index].viewController as? StructureBuilder else { return false }
    return page.supports(structure)
  }

  func configure(_ header: BuilderHeader)
  {
    let index = selectedTabViewItemIndex
    guard tabViewItems.indices.contains(index), let structure = activeStructure,
          let primary = primaryIndex(for: structure) else { return }
    header.title.stringValue = tabViewItems[index].label
    if header.boundary.superview != nil || header.boundary.isHidden { header.boundary.bind(structure, in: self) }
    let tools = header.tools
    tools.removeAllItems()
    tools.addItem(withTitle: "Tools")
    for (i, tab) in tabViewItems.enumerated() where i != index && supports(structure, at: i)
    {
      let title: String
      if i == primary { title = "Return to " + tab.label }
      else
      {
        switch tab.viewController
        {
        case is MolecularBuilderViewController: title = "Place Molecular Fragments"
        case is MOFBuilderViewController: title = "Edit Framework and Linkers"
        case is CrystalBuilderViewController: title = "Edit Lattice and Sites"
        case is ZeoliteBuilderViewController: title = "Edit Zeolite Sites and Cations"
        case is SlabBuilderViewController: title = "Cut Surface or Slab"
        case is NanoparticleBuilderViewController: title = "Cut Nanoparticle"
        case is InterfaceBuilderViewController: title = "Construct Interface"
        default: continue
        }
      }
      tools.addItem(withTitle: title)
      tools.lastItem?.tag = i
    }
    tools.isHidden = tools.numberOfItems == 1
    tools.target = self
    tools.action = #selector(selectTool(_:))
  }

  func showLattice(symmetry: Bool)
  {
    guard let structure = activeStructure,
          let index = tabViewItems.firstIndex(where: { $0.viewController is CrystalBuilderViewController }),
          supports(structure, at: index) else { return }
    showBuilder(at: index)
    (activeBuilder as? CrystalBuilderViewController)?.showLattice(symmetry: symmetry)
  }

  @objc private func selectTool(_ sender: NSPopUpButton)
  {
    guard sender.indexOfSelectedItem > 0, let index = sender.selectedItem?.tag,
          let structure = activeStructure, previousStructure === structure,
          supports(structure, at: index) else { return }
    showBuilder(at: index)
    host?.window?.makeFirstResponder(renderer?.currentRenderViewController?.view)
  }

  func activate(renderer: RenderTabViewController, host: RenderTabView, item: NSSplitViewItem)
  {
    self.renderer = renderer
    self.host = host
    sidebarItem = item
    wasCollapsed = item.isCollapsed
    item.isCollapsed = false
    commonTools.attach(to: host)
    host.registerForDraggedTypes([BuilderPalette.pasteboardType])
    modelChanged()
    host.window?.makeFirstResponder(renderer.currentRenderViewController?.view)
  }

  func deactivate()
  {
    commonTools.detach()
    host?.unregisterDraggedTypes()
    host?.window?.makeFirstResponder(renderer?.currentRenderViewController?.view)
    detachPage()
    previousStructure = nil
    host = nil
    renderer = nil
    (sidebarItem?.viewController as? StructureSidebarTabViewController)?.show(.details)
    sidebarItem?.isCollapsed = wasCollapsed
    sidebarItem = nil
  }

  func modelChanged()
  {
    guard host != nil else { return }
    guard let structure = activeStructure, let primary = primaryIndex(for: structure) else
    {
      detachPage()
      previousStructure = nil
      showEmptySelection()
      commonTools.refresh()
      return
    }
    if let activeBuilder, previousStructure === structure, activeBuilder.supports(structure)
    {
      activeBuilder.refresh()
      activeBuilder.preview.updateStatistics(structure)
      commonTools.refresh()
      return
    }
    detachPage()
    previousStructure = structure
    showBuilder(at: primary)
  }

  private func showEmptySelection()
  {
    if emptyPage == nil
    {
      let page = NSViewController()
      page.view = NSView()
      let label = NSTextField(wrappingLabelWithString: "Select a visible, editable structure in Scenes or Frames, or use + to add one.")
      label.alignment = .center
      label.textColor = .secondaryLabelColor
      let done = NSButton(title: "Done", target: self, action: #selector(done))
      let stack = NSStackView(views: [label, done])
      stack.orientation = .vertical
      stack.translatesAutoresizingMaskIntoConstraints = false
      page.view.addSubview(stack)
      NSLayoutConstraint.activate([
        stack.centerXAnchor.constraint(equalTo: page.view.centerXAnchor),
        stack.centerYAnchor.constraint(equalTo: page.view.centerYAnchor),
        label.widthAnchor.constraint(equalToConstant: 280)
      ])
      let item = NSTabViewItem(viewController: page)
      item.label = "Select a Structure"
      addTabViewItem(item)
      emptyPage = item
    }
    if let emptyPage, let index = tabViewItems.firstIndex(of: emptyPage) { selectPage(at: index) }
  }

  @objc private func done() { renderer?.closeBuilder() }

  private func showBuilder(at index: Int)
  {
    guard let host, let page = tabViewItems[index].viewController as? StructureBuilder else { return }
    if page !== activeBuilder
    {
      detachPage()
      selectPage(at: index)
      activeBuilder = page
      page.preview.renderer = renderer
      page.preview.frame = host.bounds
      page.preview.autoresizingMask = [.width, .height]
      host.addSubview(page.preview, positioned: .below, relativeTo: commonTools)
      host.builder = page
      page.activate(in: self)
    }
    page.refresh()
    if let structure = activeStructure { page.preview.updateStatistics(structure) }
    commonTools.refresh()
  }

  private func detachPage()
  {
    commonTools.closePanel()
    host?.builder = nil
    activeBuilder?.preview.reset()
    activeBuilder?.preview.removeFromSuperview()
    activeBuilder?.preview.renderer = nil
    activeBuilder?.deactivate()
    activeBuilder = nil
  }
}

/// Composition refers to the current structure, including symmetry copies
/// within one cell and the occupancies of partially occupied sites.
final class BuilderStatistics: NSStackView
{
  private let composition = NSTextField(labelWithString: "")
  private let details = NSTextField(labelWithString: "")

  override init(frame: NSRect)
  {
    super.init(frame: frame)
    orientation = .vertical
    alignment = .leading
    spacing = 3
    let separator = NSBox()
    separator.boxType = .separator
    addArrangedSubview(separator)
    separator.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    for field in [composition, details]
    {
      field.lineBreakMode = .byTruncatingTail
      field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      field.isSelectable = true
      addArrangedSubview(field)
      field.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }
    composition.font = .systemFont(ofSize: 12, weight: .semibold)
    details.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    details.textColor = .secondaryLabelColor
    setAccessibilityLabel("Structure statistics")
  }

  required init?(coder: NSCoder) { fatalError("Programmatic statistics") }

  func attach(to stack: NSStackView)
  {
    stack.addArrangedSubview(self)
    widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
  }

  // Count connected components in the explicit molecular bond graph.
  // A periodic unit cell may be connected through neighboring images.
  private func fragments(_ atoms: [SKAsymmetricAtom], in structure: Structure) -> Int
  {
    var parent = Array(atoms.indices)
    let indices = Dictionary(uniqueKeysWithValues: atoms.enumerated().map { (ObjectIdentifier($1), $0) })
    func root(_ start: Int) -> Int
    {
      var i = start
      while parent[i] != i
      {
        parent[i] = parent[parent[i]]
        i = parent[i]
      }
      return i
    }
    var count = atoms.count
    for edge in structure.bondSetController.arrangedObjects
    {
      guard let a = indices[ObjectIdentifier(edge.atom1)], let b = indices[ObjectIdentifier(edge.atom2)] else { continue }
      let i = root(a), j = root(b)
      if i != j { parent[i] = j; count -= 1 }
    }
    return count
  }

  func update(_ structure: Structure, volume: Double? = nil, product: Bool = false, unitCount: Int? = nil)
  {
    let elements = PredefinedElements.sharedInstance.elementSet
    let atoms = structure.atomTreeController.flattenedLeafNodes().map(\.representedObject)
    var counts: [String: Double] = [:]
    var mass = 0.0
    var sites = 0
    for atom in atoms.prefix(unitCount ?? atoms.count) where elements.indices.contains(atom.elementIdentifier)
    {
      let element = elements[atom.elementIdentifier]
      let copies = atom.copies.isEmpty ? 1 : atom.copies.filter { $0.type == .copy }.count
      let n = Double(copies) * atom.occupancy
      guard n > 0 else { continue }
      sites += copies
      counts[element.chemicalSymbol, default: 0] += n
      mass += n * element.mass
    }
    isHidden = sites == 0
    guard sites > 0 else { return }
    var order = counts.keys.sorted()
    if counts["C"] != nil
    {
      order = ["C", "H"].filter { counts[$0] != nil } + order.filter { $0 != "C" && $0 != "H" }
    }
    let formula = order.map { symbol -> String in
      let n = counts[symbol]!
      return symbol + (n == 1 ? "" : String(format: n == n.rounded() ? "%.0f" : "%.5g", n))
    }.joined()
    let cellVolume = volume ?? (structure.periodicDomain == nil ? nil : structure.cell.volume)
    let label = product ? "Preview" : cellVolume == nil ? "Composition" : "Unit cell"
    composition.stringValue = "\(label)   \(formula)"
    var values = [sites == 1 ? "1 atom" : "\(sites) atoms"]
    if !product
    {
      let bonds = structure.bondSetController.bonds.count
      values.append(bonds == 1 ? "1 bond" : "\(bonds) bonds")
      if cellVolume == nil
      {
        let count = fragments(atoms, in: structure)
        if count > 1 { composition.stringValue += "  ·  \(count) fragments" }
      }
    }
    values.append(String(format: "%.2f Da", mass))
    if let cellVolume, cellVolume > 0
    { values.append(String(format: "%.3f g/cm³", 1.66053906660 * mass / cellVolume)) }
    details.stringValue = values.joined(separator: "  ·  ")
    composition.toolTip = composition.stringValue
    details.toolTip = details.stringValue
  }
}

extension Structure
{
  /// The builder supplies explicit connectivity and an atom hierarchy.
  /// Distance-based bond detection could join separate strands or side chains.
  typealias BuilderBond = SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>

  func installBuilderChain(sites: [SKAsymmetricAtom],
                           bonds: [(a: Int, b: Int, type: BuilderBond.SKBondType)],
                           document: iRASPADocument)
  {
    let tree = atomTreeController
    self.expandSymmetry()
    tree.tag()
    tree.updateFilteredNodes()
    let controller = self.bondSetController
    controller.arrangedObjects = bonds.map { edge in
      let a = sites[edge.a], b = sites[edge.b]
      var bond = BuilderBond(a, b)
      bond.bondType = edge.type
      let external = self.isFractional && abs(a.position - b.position).max() > 0.5
      bond.copies = [SKBondNode(atom1: a.copies[0], atom2: b.copies[0], boundaryType: external ? .external : .internal)]
      return bond
    }
    controller.tag()
    self.setRepresentationStyle(style: .licorice, colorSets: document.colorSets)
    self.setRepresentationForceField(forceField: self.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets)
  }
}

/// Only resume a recipe while the current coordinates and topology still match.
@MainActor
final class BuilderRecipeTarget<Recipe: Codable>
{
  private weak var structure: Structure?
  private weak var tree: SKAtomTreeController?
  private var signature: UInt64?
  private var protectedSelection = false
  private(set) var recipe: Recipe?
  let editor = BuilderAtomEditor(frame: .zero)
  var controls: [NSView] = []

  func clear()
  {
    structure = nil
    tree = nil
    recipe = nil
    signature = nil
    editor.clear()
  }

  func bind(_ tabs: MaterialsBuilderTabViewController,
            summary: NSTextField, status: NSTextField) -> Bool
  {
    guard let selected = tabs.activeStructure else { return false }
    let atoms = selected.atomTreeController
    let current = BuilderHistory.fingerprint(selected)
    let protect = !selected.builderSelections.isEmpty
    if structure === selected, tree === atoms, signature == current, protectedSelection == protect
    {
      if !editor.isHidden { editor.followSelection() }
      return false
    }
    structure = selected
    tree = atoms
    signature = current
    protectedSelection = protect
    recipe = protect ? nil : BuilderHistory(selected).recipe(Recipe.self, matching: current)
    let existing = recipe == nil && !atoms.rootNodes.isEmpty
    editor.isHidden = !existing
    for control in controls { control.isHidden = existing }
    tabs.activeBuilder?.preview.clearMarkers()
    summary.stringValue = ""
    status.textColor = .secondaryLabelColor
    status.stringValue = ""
    if existing
    {
      editor.show(selected, in: tabs)
      summary.stringValue = "\(selected.displayName)  ·  \(selected.numberOfAtoms) atoms"
      status.stringValue = protect ? "Static selections are tied to these atoms. Use History to rebuild in a new scene." : "Select an atom or enter its number. Press Return to edit its coordinates in Å."
    }
    else { editor.clear() }
    return true
  }

  func install(_ geometry: Structure, recipe: Recipe?, in tabs: MaterialsBuilderTabViewController, boxed: Bool? = nil)
  {
    guard editor.isHidden, let structure, structure.builderSelections.isEmpty, tabs.activeStructure === structure, tree === structure.atomTreeController,
          signature == BuilderHistory.fingerprint(structure), let renderer = tabs.renderer, renderer.windowController?.isPlayingMovie != true,
          let project = renderer.proxyProject?.representedObject.loadedProjectStructureNode,
          let frame = project.sceneList.selectedScene?.selectedMovie?.selectedFrame, frame.object === structure,
          let document = renderer.windowController?.currentDocument else { return }
    // Finite recipes can be rebuilt in a Cartesian box. Generators with a
    // periodic seam supply their own fractional cell and take precedence.
    let reuseBox = structure.periodicDomain != nil && !structure.isFractional
    if geometry.periodicDomain == nil && (boxed ?? reuseBox)
    {
      BuilderBox.install(reuseBox ? structure.cell : BuilderBox.fitted(to: geometry), on: geometry)
    }
    let current = BuilderHistory.fingerprint(geometry)
    tree = geometry.atomTreeController
    self.recipe = recipe
    signature = current
    var history = BuilderHistory(structure)
    if let recipe { history.append(recipe, signature: current, box: BuilderBox.matrix(of: geometry)) }
    history.write(to: geometry)
    project.undoManager.beginUndoGrouping()
    defer { project.undoManager.endUndoGrouping() }
    renderer.exchangeBuilderGeometry(structure, with: geometry, frame: frame, project: project, document: document)
  }
}

/// Imported and manually modified structures have coordinates, but no
/// reliable generating parameters. Edit the existing atoms in the same frame.
final class BuilderAtomEditor: NSStackView
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private weak var structure: Structure?
  private weak var selection: SKAtomTreeNode?
  private weak var tree: SKAtomTreeController?
  private var nodes: [SKAtomTreeNode] = []
  private let number = NSTextField(string: "")
  private let step = NSStepper()
  private let name = NSTextField(labelWithString: "")
  private let coordinates = (0..<3).map { _ in NSTextField(string: "") }
  private let sequence = NSTextField(labelWithString: "")

  override init(frame: NSRect)
  {
    super.init(frame: frame)
    orientation = .vertical
    alignment = .leading
    number.placeholderString = "Atom"
    number.setAccessibilityLabel("Atom number")
    number.widthAnchor.constraint(equalToConstant: 70).isActive = true
    step.minValue = 1
    step.valueWraps = false
    for control in [number, step] as [NSControl]
    {
      control.target = self
      control.action = #selector(selectAtom(_:))
    }
    name.lineBreakMode = .byTruncatingTail
    name.widthAnchor.constraint(lessThanOrEqualToConstant: 210).isActive = true
    sequence.lineBreakMode = .byTruncatingMiddle
    sequence.widthAnchor.constraint(lessThanOrEqualToConstant: 360).isActive = true
    sequence.isSelectable = true
    addArrangedSubview(sequence)
    addArrangedSubview(NSStackView(views: [NSTextField(labelWithString: "Atom"), number, step, name]))
    let row = NSStackView()
    for (field, axis) in zip(coordinates, ["X", "Y", "Z"])
    {
      field.placeholderString = axis
      field.setAccessibilityLabel(axis + " in Å")
      field.target = self
      field.action = #selector(moveAtom(_:))
      field.widthAnchor.constraint(equalToConstant: 86).isActive = true
      row.addArrangedSubview(NSTextField(labelWithString: axis))
      row.addArrangedSubview(field)
    }
    addArrangedSubview(row)
    NotificationCenter.default.addObserver(self, selector: #selector(followSelection),
      name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: nil)
  }

  required init?(coder: NSCoder) { fatalError("Programmatic editor") }

  func clear()
  {
    nodes.removeAll()
    tree = nil
    selection = nil
    tabs = nil
    structure = nil
  }

  func show(_ structure: Structure, in tabs: MaterialsBuilderTabViewController)
  {
    let sameTree = tree === structure.atomTreeController
    self.structure = structure
    self.tabs = tabs
    let tree = structure.atomTreeController
    self.tree = tree
    nodes = tree.flattenedLeafNodes()
    sequence.isHidden = structure.dnaRibbon == nil && structure.polymerRibbon == nil
    if !sequence.isHidden
    {
      let residues = SequenceStripModel.residues(of: tree, structure: structure)
      sequence.stringValue = Dictionary(grouping: residues, by: \.chainIndex).sorted { $0.key < $1.key }
        .map { $0.value.map(\.letter).joined() }.joined(separator: "  /  ")
    }
    step.maxValue = Double(max(1, nodes.count))
    let current = selectedAtom
    let selected = sameTree && current === selection ? nil : current.flatMap { nodes.firstIndex(of: $0) }
    selection = current
    display(selected ?? (sameTree ? step.integerValue - 1 : 0))
  }

  private var selectedAtom: SKAtomTreeNode?
  {
    guard let tree, tree.selectedTreeNodes.count == 1, let node = tree.selectedTreeNodes.first else { return nil }
    return node.isGroup ? node.flattenedLeafNodes().first : node
  }

  @objc func followSelection()
  {
    guard let tree, tree === structure?.atomTreeController else { return }
    let current = selectedAtom
    guard current !== selection else { return }
    selection = current
    if let current, let index = nodes.firstIndex(of: current) { display(index) }
  }

  private func display(_ index: Int)
  {
    for control in ([number, step] as [NSControl]) + coordinates { control.isEnabled = !nodes.isEmpty }
    guard !nodes.isEmpty else
    {
      for field in [number, name] + coordinates { field.stringValue = "" }
      return
    }
    let i = min(max(0, index), nodes.count - 1)
    number.integerValue = i + 1
    step.integerValue = i + 1
    name.stringValue = nodes[i].representedObject.displayName
    guard let structure else { return }
    let atom = nodes[i].representedObject
    let point = BuilderSite.cartesian(atom.position, in: structure)
    for axis in 0..<3 { coordinates[axis].stringValue = String(format: "%.10g", point[axis]) }
    tabs?.activeBuilder?.preview.mark(in: structure, selected: [atom.position])
  }

  @objc private func selectAtom(_ sender: NSControl)
  {
    display(max(1, sender.integerValue) - 1)
  }

  @objc private func moveAtom(_ sender: NSTextField)
  {
    let index = step.integerValue - 1
    guard let structure, let tabs, tabs.activeStructure === structure, tree === structure.atomTreeController,
          nodes.indices.contains(index), tree?.flattenedLeafNodes().contains(nodes[index]) == true,
          let renderer = tabs.renderer, renderer.windowController?.isPlayingMovie != true,
          let project = renderer.proxyProject?.representedObject.loadedProjectStructureNode,
          let axis = coordinates.firstIndex(of: sender),
          let value = sender.builderNumber, abs(value) < 1e6 else { display(index); return }
    let position = BuilderSite.cartesian(nodes[index].representedObject.position, in: structure)
    var shift = SIMD3<Double>.zero
    shift[axis] = value - position[axis]
    guard abs(shift[axis]) > 1e-10 else { return }
    project.undoManager.beginUndoGrouping()
    defer { project.undoManager.endUndoGrouping() }
    renderer.setTranslatedPositions(structure: structure, atoms: [nodes[index].representedObject], by: shift)
    tabs.modelChanged()
  }
}
