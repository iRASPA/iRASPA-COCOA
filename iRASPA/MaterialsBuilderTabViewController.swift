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
    host.registerForDraggedTypes([BuilderPalette.pasteboardType])
    modelChanged()
    host.window?.makeFirstResponder(renderer.currentRenderViewController?.view)
  }

  func deactivate()
  {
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
      return
    }
    if let activeBuilder, previousStructure === structure, activeBuilder.supports(structure)
    {
      activeBuilder.refresh()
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
      page.activate(in: self)
      page.preview.renderer = renderer
      page.preview.frame = host.bounds
      page.preview.autoresizingMask = [.width, .height]
      host.addSubview(page.preview)
      host.builder = page
    }
    page.refresh()
  }

  private func detachPage()
  {
    host?.builder = nil
    activeBuilder?.preview.removeFromSuperview()
    activeBuilder?.preview.renderer = nil
    activeBuilder?.deactivate()
    activeBuilder = nil
  }
}

/// Rotatable orthographic preview shared by structure builders.
final class ChainPreviewView: NSView
{
  struct Model
  {
    let positions: [SIMD3<Double>]
    let atoms: [(element: Int, backbone: Bool)]
    let bonds: [(a: Int, b: Int)]
    var strands: [[Int]] = []
    var highlighted: Set<Int> = []
    var clashes: Set<Int> = []
    var showHydrogen = false
    var depthCue = false
    var cell: double3x3?
    var colors: [NSColor] = []
    var faces: [[SIMD3<Double>]] = []
  }

  var chain: Model?
  {
    didSet
    {
      geometry = chain.flatMap(PreviewGeometry.init)
      needsDisplay = true
    }
  }

  private var geometry: PreviewGeometry?
  private var rotation = simd_quatd(angle: 0.3, axis: SIMD3<Double>(1, 0, 0))

  override func mouseDragged(with event: NSEvent)
  {
    let pitch = simd_quatd(angle: Double(event.deltaY) * 0.015, axis: SIMD3<Double>(1,0,0))
    let yaw = simd_quatd(angle: Double(event.deltaX) * 0.015, axis: SIMD3<Double>(0,1,0))
    rotation = simd_normalize(pitch * yaw * rotation)
    needsDisplay = true
  }

  // Fit a sphere once in model space. Fitting the projected outline on each drag
  // would change both the scale and the pivot as the chain turns end-on.
  struct PreviewGeometry
  {
    let centered: [SIMD3<Double>]
    let diameter: Double
    let firstFace: Int

    init?(_ chain: Model)
    {
      guard let first = chain.positions.first else { return nil }
      var points = chain.positions
      if let cell = chain.cell
      {
        for i in 0..<8
        {
          let corner = SIMD3<Double>(i & 1 == 0 ? -0.5 : 0.5, i & 2 == 0 ? -0.5 : 0.5, i & 4 == 0 ? -0.5 : 0.5)
          points.append(cell * corner)
        }
      }
      firstFace = points.count
      for face in chain.faces { points.append(contentsOf: face) }
      var lo = first, hi = first
      for p in points { lo = simd_min(lo, p); hi = simd_max(hi, p) }
      let center = (lo + hi) / 2
      var radiusSquared = 0.0
      for i in points.indices
      {
        points[i] -= center
        radiusSquared = max(radiusSquared, simd_length_squared(points[i]))
      }
      centered = points
      diameter = max(1, 2 * sqrt(radiusSquared))
    }

    func project(_ rotation: simd_quatd, in bounds: NSRect) -> (positions: [SIMD3<Double>], scale: Double)
    {
      let scale = (min(bounds.width, bounds.height) - 26) / diameter
      return (centered.map { rotation.act($0) * scale }, scale)
    }
  }

  override func draw(_ dirtyRect: NSRect)
  {
    guard let chain, let geometry, min(bounds.width, bounds.height) > 32 else { return }
    NSColor.controlBackgroundColor.setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    let (positions, scale) = geometry.project(rotation, in: bounds)
    let start = chain.positions.count
    func point(_ i: Int) -> NSPoint
    {
      NSPoint(x: bounds.midX + positions[i].x, y: bounds.midY + positions[i].y)
    }
    if chain.cell != nil
    {
      let box = NSBezierPath()
      for i in 0..<8
      {
        for axis in [1,2,4] where i & axis == 0
        {
          box.move(to: point(start + i))
          box.line(to: point(start + i + axis))
        }
      }
      NSColor.tertiaryLabelColor.setStroke()
      box.stroke()
    }
    if !chain.faces.isEmpty
    {
      let outline = NSBezierPath()
      var first = geometry.firstFace
      for face in chain.faces where !face.isEmpty
      {
        outline.move(to: point(first))
        for i in 1..<face.count { outline.line(to: point(first + i)) }
        outline.close()
        first += face.count
      }
      NSColor.secondaryLabelColor.setStroke()
      outline.stroke()
    }
    let radius = chain.colors.isEmpty ? min(5.5, max(1.0, scale * 0.18)) : min(10, max(1.5, scale * 0.62))
    for (index, strand) in chain.strands.enumerated() where strand.count > 1
    {
      let trace = NSBezierPath()
      trace.lineWidth = max(2, radius * 2.4)
      trace.lineJoinStyle = .round
      trace.lineCapStyle = .round
      trace.move(to: point(strand[0]))
      for i in strand.dropFirst() { trace.line(to: point(i)) }
      let color: NSColor = index == 0 ? .systemTeal : .systemPurple
      color.withAlphaComponent(0.45).setStroke()
      trace.stroke()
    }
    // Batch bonds at similar depths so a cage stays legible while rotating.
    var near = positions[0].z, far = near
    for p in positions { near = max(near, p.z); far = min(far, p.z) }
    let depth = max(near - far, scale)
    let paths = (0..<(chain.depthCue ? 12 : 1)).map { _ in NSBezierPath() }
    for bond in chain.bonds where chain.showHydrogen || (chain.atoms[bond.a].element != 1 && chain.atoms[bond.b].element != 1)
    {
      let z = (positions[bond.a].z + positions[bond.b].z) / 2
      let segments = paths[Int(((z - far) / depth * Double(paths.count - 1)).rounded())]
      segments.move(to: point(bond.a))
      segments.line(to: point(bond.b))
    }
    for (i, path) in paths.enumerated()
    {
      let fraction = Double(i) / Double(max(1, paths.count - 1))
      let color = chain.depthCue ? NSColor.labelColor.withAlphaComponent(0.16 + 0.62 * fraction) : .secondaryLabelColor
      color.setStroke()
      path.lineWidth = max(1, radius * (chain.depthCue ? 0.38 + 0.45 * fraction : 0.65))
      path.stroke()
    }
    for i in chain.atoms.indices.sorted(by: { positions[$0].z < positions[$1].z }) where chain.showHydrogen || chain.atoms[i].element != 1
    {
      let atom = chain.atoms[i]
      let color: NSColor
      switch atom.element
      {
      case 1: color = .secondaryLabelColor
      case 7: color = .systemBlue
      case 8: color = .systemRed
      case 9, 17: color = .systemGreen
      case 15: color = .systemOrange
      case 16: color = .systemYellow
      default: color = atom.backbone ? .controlAccentColor : .secondaryLabelColor
      }
      let fraction = (positions[i].z - far) / depth
      let fill = chain.colors.indices.contains(i) ? chain.colors[i] : color
      (chain.depthCue ? fill.withAlphaComponent(0.25 + 0.75 * fraction) : fill).setFill()
      let p = point(i)
      let circle = NSRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
      NSBezierPath(ovalIn: circle).fill()
      if !chain.colors.isEmpty
      {
        NSColor.tertiaryLabelColor.setStroke()
        NSBezierPath(ovalIn: circle).stroke()
      }
      if chain.clashes.contains(i) || chain.highlighted.contains(i)
      {
        (chain.clashes.contains(i) ? NSColor.systemOrange : NSColor.labelColor).setStroke()
        let outline = NSBezierPath(ovalIn: circle.insetBy(dx: -2, dy: -2))
        outline.lineWidth = 1.5
        outline.stroke()
      }
    }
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

/// Recipes belong to the geometry they produced. Keep them across selection
/// changes and undo, without retaining deleted atom trees or changing archives.
@MainActor
final class BuilderRecipeTarget<Recipe>
{
  private final class Record
  {
    let recipe: Recipe
    let signature: Int

    init(_ recipe: Recipe, signature: Int)
    {
      self.recipe = recipe
      self.signature = signature
    }
  }

  private let records = NSMapTable<SKAtomTreeController, Record>(
    keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)
  private weak var structure: Structure?
  private weak var tree: SKAtomTreeController?
  private var signature: Int?
  private(set) var recipe: Recipe?
  let editor = BuilderAtomEditor(frame: .zero)
  var controls: [NSView] = []

  // Positions and bonds can also be edited in place outside the builder.
  // Never regenerate from old parameters after such an edit.
  private func fingerprint(_ structure: Structure) -> Int
  {
    var hash = Hasher()
    hash.combine(structure.spaceGroupHallNumber)
    if structure.periodicDomain != nil
    {
      for axis in 0..<3 { hash.combine(structure.cell.unitCell[axis]) }
    }
    for node in structure.atomTreeController.flattenedLeafNodes()
    {
      let atom = node.representedObject
      hash.combine(ObjectIdentifier(atom))
      hash.combine(atom.position)
      hash.combine(atom.elementIdentifier)
      hash.combine(atom.charge)
      hash.combine(atom.occupancy)
    }
    for bond in structure.bondSetController.arrangedObjects
    {
      hash.combine(ObjectIdentifier(bond.atom1))
      hash.combine(ObjectIdentifier(bond.atom2))
      hash.combine(bond.bondType.rawValue)
    }
    return hash.finalize()
  }

  func clear()
  {
    structure = nil
    tree = nil
    recipe = nil
    signature = nil
    editor.clear()
  }

  func bind(_ tabs: MaterialsBuilderTabViewController, model: ChainPreviewView,
            summary: NSTextField, status: NSTextField) -> Bool
  {
    guard let selected = tabs.activeStructure else { return false }
    let atoms = selected.atomTreeController
    let current = fingerprint(selected)
    if structure === selected, tree === atoms, signature == current
    {
      if !editor.isHidden { editor.followSelection() }
      return false
    }
    structure = selected
    tree = atoms
    signature = current
    let record = records.object(forKey: atoms)
    recipe = record?.signature == current ? record?.recipe : nil
    let existing = recipe == nil && !atoms.rootNodes.isEmpty
    editor.isHidden = !existing
    for control in controls { control.isHidden = existing }
    model.chain = nil
    summary.stringValue = ""
    status.textColor = .secondaryLabelColor
    status.stringValue = ""
    if existing
    {
      editor.show(selected, in: tabs, model: model)
      summary.stringValue = "\(selected.displayName)  ·  \(model.chain?.atoms.count ?? 0) atoms"
      status.stringValue = "Select an atom or enter its number. Press Return to edit its coordinates in Å."
    }
    else { editor.clear() }
    return true
  }

  func install(_ geometry: Structure, recipe: Recipe?, in tabs: MaterialsBuilderTabViewController)
  {
    guard editor.isHidden, let structure, tabs.activeStructure === structure, tree === structure.atomTreeController,
          signature == fingerprint(structure), let renderer = tabs.renderer, renderer.windowController?.isPlayingMovie != true,
          let project = renderer.proxyProject?.representedObject.loadedProjectStructureNode,
          let frame = project.sceneList.selectedScene?.selectedMovie?.selectedFrame, frame.object === structure,
          let document = renderer.windowController?.currentDocument else { return }
    let current = fingerprint(geometry)
    tree = geometry.atomTreeController
    self.recipe = recipe
    signature = current
    if let recipe { records.setObject(Record(recipe, signature: current), forKey: geometry.atomTreeController) }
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
  private weak var model: ChainPreviewView?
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
    model = nil
  }

  func show(_ structure: Structure, in tabs: MaterialsBuilderTabViewController, model: ChainPreviewView)
  {
    let sameTree = tree === structure.atomTreeController
    self.structure = structure
    self.tabs = tabs
    self.model = model
    let tree = structure.atomTreeController
    self.tree = tree
    nodes = tree.flattenedLeafNodes()
    let atoms = nodes.map(\.representedObject)
    let indices = Dictionary(uniqueKeysWithValues: atoms.enumerated().map { (ObjectIdentifier($0.element), $0.offset) })
    let bonds: [(Int, Int)] = structure.bondSetController.arrangedObjects.compactMap { bond in
      guard let a = indices[ObjectIdentifier(bond.atom1)], let b = indices[ObjectIdentifier(bond.atom2)],
            bond.copies.isEmpty || bond.copies.contains(where: { $0.boundaryType == .internal }) else { return nil }
      return (a, b)
    }
    let positions = atoms.map { structure.isFractional ? structure.cell.convertToCartesian($0.position) : $0.position }
    model.chain = ChainPreviewView.Model(positions: positions, atoms: atoms.map { ($0.elementIdentifier, false) },
                                        bonds: bonds, showHydrogen: true, depthCue: true)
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
    guard let point = model?.chain?.positions[i] else { return }
    for axis in 0..<3 { coordinates[axis].stringValue = String(format: "%.10g", point[axis]) }
    model?.chain?.highlighted = [i]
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
          let axis = coordinates.firstIndex(of: sender), let position = model?.chain?.positions[index],
          let value = sender.builderNumber, abs(value) < 1e6 else { display(index); return }
    var shift = SIMD3<Double>.zero
    shift[axis] = value - position[axis]
    guard abs(shift[axis]) > 1e-10 else { return }
    project.undoManager.beginUndoGrouping()
    defer { project.undoManager.endUndoGrouping() }
    renderer.setTranslatedPositions(structure: structure, atoms: [nodes[index].representedObject], by: shift)
    tabs.modelChanged()
  }
}
