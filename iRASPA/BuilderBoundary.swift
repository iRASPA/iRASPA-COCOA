import Cocoa
import simd
import iRASPAKit
import SymmetryKit

/// Cartesian P1 boxes repeat a finite object. A chain or sheet bonded
/// across the boundary needs its generator to build the seam instead.
enum BuilderBox
{
  static func canChange(_ structure: Structure) -> Bool
  {
    guard ![.mof, .zeolite].contains(structure.chemicalMaterialType),
          !structure.isFractional, structure.volumetricGrid == nil else { return false }
    guard let domain = structure.periodicDomain else { return true }
    return domain.spaceGroup.spaceGroupSetting.number == 1 &&
      domain.spaceGroup.cifSymmetryOperations == nil && structure.bondSetController.externalBonds.isEmpty
  }

  static func fitted(to structure: Structure) -> SKCell
  {
    let bounds = structure.boundingBox
    let size = max(bounds.maximum - bounds.minimum + SIMD3<Double>(repeating: 10), SIMD3<Double>(repeating: 20))
    return SKCell(a: size.x, b: size.y, c: size.z, alpha: .pi / 2, beta: .pi / 2, gamma: .pi / 2)
  }

  static func matrix(of structure: Structure) -> [SIMD3<Double>]?
  {
    guard structure.periodicDomain != nil, !structure.isFractional else { return nil }
    return (0..<3).map { structure.cell.unitCell[$0] }
  }

  static func install(_ cell: SKCell?, on structure: Structure)
  {
    if let cell
    {
      structure.periodicDomain = PeriodicDomain(coordinateRepresentation: .cartesian,
        periodicFollowsDrawUnitCell: true, hasExternalPeriodicBonds: false)
      structure.cell = cell
    }
    else
    {
      structure.periodicDomain = nil
      structure.cell.minimumReplica = .zero
      structure.cell.maximumReplica = .zero
    }
    structure.drawUnitCell = cell != nil
    structure.isMolecule = cell == nil && structure.proteinRibbon == nil && structure.dnaRibbon == nil
  }
}

extension RenderTabViewController
{
  // Preserve the actual nodes, bond orders, ribbon components and selections.
  // Replacing the tree would also detach the live protein sequence editor.
  private struct BoundaryState
  {
    let domain: PeriodicDomain?
    let cell: SKCell
    let molecule: Bool
    let visible: Bool
    let data: String

    init(_ structure: Structure)
    {
      domain = structure.periodicDomain
      cell = structure.cell
      molecule = structure.isMolecule
      visible = structure.drawUnitCell
      data = structure.builderData
    }
  }

  @discardableResult
  func changeBuilderBox(_ cell: SKCell?, in structure: Structure) -> Bool
  {
    guard canOpenBuilder, windowController?.isPlayingMovie != true,
          let project = proxyProject?.representedObject.loadedProjectStructureNode,
          let frame = project.sceneList.selectedScene?.selectedMovie?.selectedFrame, frame.object === structure,
          let document = windowController?.currentDocument, BuilderBox.canChange(structure),
          cell.map(CrystalGeometry.canRebuildBonds) ?? true else { return false }
    let previous = BoundaryState(structure)
    var history = BuilderHistory(structure)
    let step = history.steps.last
    let matches = step.map { $0.signature == BuilderHistory.fingerprint(structure) } ?? false
    if let cell, structure.periodicDomain != nil { structure.cell = cell }
    else { BuilderBox.install(cell, on: structure) }
    if matches, let step
    {
      history.steps.append(.init(title: step.title, kind: step.kind, parameters: step.parameters,
                                 signature: BuilderHistory.fingerprint(structure), box: BuilderBox.matrix(of: structure)))
      history.steps = Array(history.steps.suffix(32))
      history.write(to: structure)
    }
    project.undoManager.beginUndoGrouping()
    defer { project.undoManager.endUndoGrouping() }
    finishBoundary(previous, structure: structure, frame: frame, project: project, document: document)
    return true
  }

  private func finishBoundary(_ previous: BoundaryState, structure: Structure, frame: iRASPAObject,
                              project: ProjectStructureNode, document: iRASPADocument)
  {
    project.undoManager.registerUndo(withTarget: self) { [weak project, weak document] renderer in
      guard let project, let document else { return }
      let next = BoundaryState(structure)
      structure.periodicDomain = previous.domain
      structure.cell = previous.cell
      structure.isMolecule = previous.molecule
      structure.drawUnitCell = previous.visible
      structure.builderData = previous.data
      renderer.finishBoundary(next, structure: structure, frame: frame, project: project, document: document)
    }
    project.undoManager.setActionName("Change Boundary Conditions")
    frame.type = iRASPAObject(structure: structure).type
    finishBuilderEdit(structure, project: project, document: document, reframeScene: true)
    reloadSequenceStrip()
    builder?.modelChanged()
  }
}

final class BuilderBoundary: NSStackView
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private weak var structure: Structure?
  private let mode = NSPopUpButton()
  private let group = NSButton(title: "", target: nil, action: nil)
  private let cell = NSButton(title: "Unit cell…", target: nil, action: nil)
  private var panel: NSPopover?
  private var generate: (() -> Void)?
  private static let finite = "Non-periodic"
  private static let box = "Periodic box"
  private static let chain = "Periodic chain · X"

  var continuous: Bool { mode.indexOfSelectedItem == 2 }
  var boxed: Bool { mode.indexOfSelectedItem == 1 }
  var periodic: Bool { mode.indexOfSelectedItem > 0 }

  override init(frame: NSRect)
  {
    super.init(frame: frame)
    let label = NSTextField(labelWithString: "Boundary")
    label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    mode.setAccessibilityLabel("Boundary conditions")
    mode.target = self
    mode.action = #selector(changed)
    group.setAccessibilityLabel("Space group")
    group.target = self
    group.action = #selector(editGroup)
    cell.target = self
    cell.action = #selector(editCell)
    for control in [label, mode, group, cell] as [NSControl]
    {
      control.controlSize = .small
      addArrangedSubview(control)
    }
  }

  required init?(coder: NSCoder) { fatalError("Programmatic boundary controls") }

  func bind(_ selected: Structure, in tabs: MaterialsBuilderTabViewController)
  {
    if structure !== selected || self.tabs !== tabs
    {
      panel?.close()
      generate = nil
    }
    self.tabs = tabs
    structure = selected
    if generate == nil { useStructure() }
    updateCellControls()
  }

  private func updateCellControls()
  {
    guard let selected = structure else { return }
    let domain = selected.periodicDomain
    group.isHidden = domain == nil
    cell.isHidden = domain == nil
    guard let domain else { return }
    let lattice = RenderTabViewController.builderCanEdit(selected) && generate == nil
    group.title = domain.spaceGroup.spaceGroupSetting.HM
    group.isEnabled = lattice
    group.toolTip = lattice ? "Edit the space group in the crystal builder." : "Space group of this cell."
    let c = selected.cell
    cell.toolTip = String(format: "%.3f × %.3f × %.3f Å", c.a, c.b, c.c)
  }

  func useStructure()
  {
    generate = nil
    guard let structure else { return }
    let editable = BuilderBox.canChange(structure)
    mode.isEnabled = editable
    mode.toolTip = editable ? "Repeat the finite structure in a P1 unit cell." :
      "This structure requires its periodic lattice or symmetry images."
    mode.removeAllItems()
    if editable
    {
      mode.addItems(withTitles: [Self.finite, Self.box])
      mode.selectItem(at: structure.periodicDomain == nil ? 0 : 1)
    }
    else { mode.addItem(withTitle: "Periodic · XYZ") }
  }

  func polymer(allowChain: Bool, continuous: Bool, boxed: Bool, changed: @escaping () -> Void)
  {
    generate = changed
    mode.isEnabled = true
    mode.toolTip = "A periodic box repeats the capped chains. A periodic chain bonds across X."
    mode.removeAllItems()
    mode.addItems(withTitles: [Self.finite, Self.box])
    if allowChain { mode.addItem(withTitle: Self.chain) }
    mode.selectItem(at: continuous && allowChain ? 2 : boxed ? 1 : 0)
  }

  func carbon(_ recipe: CarbonRecipe, changed: @escaping () -> Void)
  {
    generate = changed
    let label: String
    switch recipe.kind
    {
    case .graphene: label = "Periodic sheet · XY"
    case .graphite: label = "Periodic bulk · XYZ"
    case .cage: label = Self.box
    case .ribbon where recipe.edge == .zigzag: label = "Periodic ribbon · Y"
    default: label = "Periodic axis · X"
    }
    mode.isEnabled = true
    mode.toolTip = "Repeat along the indicated axes. Image separation sets the gap in the other directions."
    mode.removeAllItems()
    mode.addItems(withTitles: [Self.finite, label])
    mode.selectItem(at: recipe.periodic ? 1 : 0)
    updateCellControls()
  }

  @objc private func changed()
  {
    guard let structure, tabs?.activeStructure === structure else { return }
    if let generate { generate(); return }
    if tabs?.renderer?.changeBuilderBox(boxed ? BuilderBox.fitted(to: structure) : nil, in: structure) != true
    { useStructure() }
  }

  @objc private func editGroup() { tabs?.showLattice(symmetry: true) }

  @objc private func editCell()
  {
    guard let structure, tabs?.activeStructure === structure else { return }
    let editable = BuilderBox.canChange(structure)
    if !editable && group.isEnabled { tabs?.showLattice(symmetry: false); return }
    let editor = BuilderBoxEditor()
    editor.configure(structure, editable: editable) { [weak self, weak structure] cell in
      guard let self, let structure, tabs?.activeStructure === structure,
            tabs?.renderer?.changeBuilderBox(cell, in: structure) == true else { return false }
      panel?.close()
      return true
    }
    let popover = NSPopover()
    popover.contentViewController = editor
    popover.behavior = .transient
    popover.show(relativeTo: cell.bounds, of: cell, preferredEdge: .minX)
    panel = popover
  }
}

final class BuilderBoxEditor: NSViewController
{
  private let fields = (0..<6).map { _ in NSTextField(string: "") }
  private let message = NSTextField(labelWithString: "Cartesian coordinates stay fixed.")
  private var update: ((SKCell) -> Bool)?
  private weak var structure: Structure?

  func configure(_ structure: Structure, editable: Bool, update: @escaping (SKCell) -> Bool)
  {
    self.structure = structure
    self.update = update
    let c = structure.cell
    let values = [c.a, c.b, c.c, c.alpha * 180 / .pi, c.beta * 180 / .pi, c.gamma * 180 / .pi]
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
    let rows = [NSStackView(), NSStackView()]
    for (i, title) in ["a (Å)", "b (Å)", "c (Å)", "α (°)", "β (°)", "γ (°)"].enumerated()
    {
      let field = fields[i]
      field.stringValue = String(format: "%.10g", values[i])
      field.isEditable = editable
      field.setAccessibilityLabel(title)
      field.widthAnchor.constraint(equalToConstant: 78).isActive = true
      rows[i / 3].addArrangedSubview(NSTextField(labelWithString: title))
      rows[i / 3].addArrangedSubview(field)
    }
    for row in rows { stack.addArrangedSubview(row) }
    if editable
    {
      let save = NSButton(title: "Set Unit Cell", target: self, action: #selector(saveBox))
      save.keyEquivalent = "\r"
      stack.addArrangedSubview(NSStackView(views: [message, save]))
    }
    else
    {
      message.stringValue = structure.isFractional ? "Dimensions follow the repeat geometry." : "This cell has symmetry or boundary bonds."
      stack.addArrangedSubview(message)
    }
    view = stack
    preferredContentSize = stack.fittingSize
  }

  @objc private func saveBox()
  {
    guard let structure, let cell = CrystalGeometry.resizedCell(fields.compactMap(\.builderNumber), in: structure),
          update?(cell) == true else
    {
      message.stringValue = "Check the lengths and angles."
      message.textColor = .systemRed
      return
    }
  }
}
