import Cocoa
import simd
import SymmetryKit
import iRASPAKit

final class CrystalBuilderViewController: NSViewController, StructureBuilder
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private let picker = NSPopUpButton()
  private let summary = NSTextField(labelWithString: "")
  private let status = NSTextField(wrappingLabelWithString: "")
  private let mode = NSSegmentedControl(labels: ["Lattice", "Symmetry", "Atoms", "Defects", "Supercell"],
                                        trackingMode: .selectOne, target: nil, action: nil)
  private let preset = NSPopUpButton()
  private let parameters = ["a", "b", "c", "α", "β", "γ"].map { field($0) }
  private let group = NSPopUpButton()
  private let element = field("Element", "C")
  private let position = ["x", "y", "z"].map { field($0, "0") }
  private let occupancy = field("Occupancy", "1")
  private let multiplicity = NSTextField(labelWithString: "")
  private let defect = NSPopUpButton()
  private let matrix = (0..<9).map { field("M\($0 / 3 + 1)\($0 % 3 + 1)", $0 % 4 == 0 ? "2" : "0") }
  private lazy var apply = NSButton(title: "Apply", target: self, action: #selector(commit))
  private lazy var update = NSButton(title: "Update Selected Site", target: self, action: #selector(commit))
  private var sections: [NSStackView] = []
  private var coordinates: NSStackView!
  private var displayedPosition: SIMD3<Double>?
  private weak var displayedStructure: Structure?
  private weak var displayedSite: SKAtomTreeNode?
  private var displayedCell: SKCell?
  private var displayedHall: Int?
  let preview = BuilderPreview(frame: .zero)
  let isPlacing = false

  func supports(_ structure: Structure) -> Bool
  {
    RenderTabViewController.builderCanEdit(structure) && structure.periodicDomain != nil
  }

  func prefers(_ structure: Structure) -> Bool { structure.materialType == .crystal }
  func place(at point: NSPoint) {}
  func invalidatePlacement() {}
  func drag(_ sender: NSDraggingInfo, drop: Bool) -> Bool { false }
  func handleKey(_ event: NSEvent) -> Bool
  {
    guard event.keyCode == 53 else { return false }
    done()
    return true
  }

  func activate(in tabs: MaterialsBuilderTabViewController)
  {
    self.tabs = tabs
    _ = view
    NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged),
      name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: nil)
  }

  func deactivate()
  {
    NotificationCenter.default.removeObserver(self, name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: nil)
    tabs = nil
    displayedStructure = nil
  }

  @objc private func selectionChanged() { refresh() }
  @objc private func done() { tabs?.renderer?.closeBuilder() }
  @objc private func create()
  {
    if tabs?.createStructure() != true { status.stringValue = "Open the structure list to create a crystal." }
  }

  private static func field(_ label: String, _ value: String = "") -> NSTextField
  {
    let field = NSTextField(string: value)
    field.setAccessibilityLabel(label)
    field.placeholderString = label
    field.widthAnchor.constraint(equalToConstant: 94).isActive = true
    field.cell?.usesSingleLineMode = true
    field.cell?.isScrollable = true
    return field
  }

  // Conventional settings for the 14 Bravais lattices. Presets populate an empty cell.
  private static let lattices: [(String, Int, [Double])] = [
    ("Triclinic P", 2, [5,6,7,75,80,85]),
    ("Monoclinic P", 10, [5,6,7,90,105,90]), ("Monoclinic C", 12, [5,6,7,90,105,90]),
    ("Orthorhombic P", 47, [5,6,7,90,90,90]), ("Orthorhombic C", 65, [5,6,7,90,90,90]),
    ("Orthorhombic I", 71, [5,6,7,90,90,90]), ("Orthorhombic F", 69, [5,6,7,90,90,90]),
    ("Tetragonal P", 123, [5,5,7,90,90,90]), ("Tetragonal I", 139, [5,5,7,90,90,90]),
    ("Rhombohedral R (hexagonal axes)", 166, [5,5,7,90,90,120]),
    ("Hexagonal P", 191, [5,5,7,90,90,120]),
    ("Cubic P", 221, [5,5,5,90,90,90]), ("Cubic I", 229, [5,5,5,90,90,90]),
    ("Cubic F", 225, [5,5,5,90,90,90])
  ]

  override func viewDidLoad()
  {
    super.viewDidLoad()
    func row(_ views: NSView...) -> NSStackView { NSStackView(views: views) }
    func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 14
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    let header = row(picker, NSView(), NSButton(title: "New Crystal", target: self, action: #selector(create)),
                     NSButton(title: "Done", target: self, action: #selector(done)))
    picker.setAccessibilityLabel("Builder")
    summary.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
    summary.lineBreakMode = .byTruncatingMiddle
    summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    mode.selectedSegment = 0
    mode.target = self
    mode.action = #selector(modeChanged)
    preset.addItem(withTitle: "Custom cell")
    preset.addItems(withTitles: Self.lattices.map { $0.0 })
    preset.target = self
    preset.action = #selector(presetChanged)
    for setting in SKSpacegroup.spaceGroupData where setting.number > 0
    {
      group.addItem(withTitle: "\(setting.spaceGroupNumber)  \(setting.HM)    ·    Hall \(setting.number)  \(setting.Hall)")
      group.lastItem?.tag = setting.number
    }
    group.setAccessibilityLabel("Space group and Hall setting")
    defect.addItems(withTitles: ["Vacancy", "Substitution", "Interstitial"])
    defect.target = self
    defect.action = #selector(modeChanged)
    for field in position
    {
      NotificationCenter.default.addObserver(self, selector: #selector(updateMultiplicity),
        name: NSControl.textDidChangeNotification, object: field)
    }
    let lattice = column(row(label("Bravais preset"), preset),
                         row(label("a"), parameters[0], label("b"), parameters[1], label("c"), parameters[2], label("Å")),
                         row(label("α"), parameters[3], label("β"), parameters[4], label("γ"), parameters[5], label("°")))
    let symmetry = column(label("International number, Hermann–Mauguin symbol and Hall setting"), group)
    coordinates = row(label("x"), position[0], label("y"), position[1], label("z"), position[2])
    let sites = column(row(label("Element"), element, label("Occupancy"), occupancy),
                       coordinates, multiplicity)
    let defects = column(row(label("Defect"), defect))
    let transformation = column(label("New basis = current basis × M. Diagonal entries set repetitions."),
                                row(matrix[0], matrix[1], matrix[2]), row(matrix[3], matrix[4], matrix[5]),
                                row(matrix[6], matrix[7], matrix[8]))
    sections = [lattice, symmetry, sites, defects, transformation]
    for child in [header, summary, mode, lattice, symmetry, defects, sites, transformation, row(apply, update), status] as [NSView]
    {
      stack.addArrangedSubview(child)
    }
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
      stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
      header.widthAnchor.constraint(equalTo: stack.widthAnchor),
      summary.widthAnchor.constraint(equalTo: stack.widthAnchor),
      mode.widthAnchor.constraint(equalTo: stack.widthAnchor),
      status.widthAnchor.constraint(equalTo: stack.widthAnchor)
    ])
  }

  private func column(_ rows: NSView...) -> NSStackView
  {
    let stack = NSStackView(views: rows)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    return stack
  }

  private func selectedSite(in structure: Structure) -> SKAtomTreeNode?
  {
    let selected = structure.atomTreeController.selectedTreeNodes
    guard selected.count == 1, let node = selected.first, !node.isGroup else { return nil }
    return node
  }

  func refresh()
  {
    tabs?.configure(picker)
    let structure = tabs?.activeStructure
    let changed = displayedStructure !== structure
    displayedStructure = structure
    guard let structure, let symmetry = structure.periodicDomain?.spaceGroup else
    {
      summary.stringValue = "No crystal selected"
      modeChanged()
      return
    }
    let cell = structure.cell
    let hall = symmetry.spaceGroupSetting.number
    summary.stringValue = "\(structure.displayName)    ·    \(symmetry.spaceGroupSetting.HM)    ·    \(String(format: "%.3f", cell.volume)) Å³"
    if changed || displayedHall != hall || displayedCell?.unitCell != cell.unitCell
    {
      displayedHall = hall
      displayedCell = cell
      resetParameters()
      group.selectItem(withTag: hall)
    }
    preset.isEnabled = structure.atomTreeController.rootNodes.isEmpty
    if !preset.isEnabled { preset.selectItem(at: 0) }
    let node = selectedSite(in: structure)
    if changed || displayedSite !== node || displayedPosition != node?.representedObject.position
    {
      displayedPosition = node?.representedObject.position
      displayedSite = node
      if let atom = node?.representedObject
      {
        let p = structure.isFractional ? atom.position : cell.inverseUnitCell * atom.position
        let elements = PredefinedElements.sharedInstance.elementSet
        element.stringValue = elements.indices.contains(atom.elementIdentifier) ? elements[atom.elementIdentifier].chemicalSymbol : ""
        occupancy.doubleValue = atom.occupancy
        for i in 0..<3 { position[i].stringValue = String(p[i]) }
      }
    }
    modeChanged()
  }

  private func resetParameters()
  {
    guard let cell = displayedCell else { return }
    preset.selectItem(at: 0)
    let values = [cell.a, cell.b, cell.c, cell.alpha * 180 / .pi, cell.beta * 180 / .pi, cell.gamma * 180 / .pi]
    for (field, value) in zip(parameters, values) { field.stringValue = String(format: "%.12g", value) }
  }

  @objc private func presetChanged()
  {
    guard preset.indexOfSelectedItem > 0 else { resetParameters(); modeChanged(); return }
    let (_, number, values) = Self.lattices[preset.indexOfSelectedItem - 1]
    for (field, value) in zip(parameters, values) { field.doubleValue = value }
    status.stringValue = "Apply sets space group \(number) and the displayed cell parameters."
  }

  @objc private func modeChanged()
  {
    let index = mode.selectedSegment
    let interstitial = index == 3 && defect.indexOfSelectedItem == 2
    for (i, section) in sections.enumerated() { section.isHidden = i != index }
    sections[2].isHidden = index != 2 && !interstitial && !(index == 3 && defect.indexOfSelectedItem == 1)
    coordinates.isHidden = index == 3 && !interstitial
    occupancy.isEnabled = index == 2 || interstitial
    multiplicity.isHidden = index == 3 && !interstitial
    updateMultiplicity()
    update.isHidden = index != 2
    update.isEnabled = displayedSite != nil && displayedStructure != nil
    apply.title = ["Apply Lattice", "Apply Symmetry", "Add Site", "Create Defect", "Make Supercell"][index]
    apply.isEnabled = displayedStructure != nil && (index != 3 || interstitial || displayedSite != nil)
    guard displayedStructure != nil else { status.stringValue = "Select an editable crystal or create one."; return }
    if index == 0 && preset.indexOfSelectedItem > 0 { presetChanged(); return }
    status.stringValue = [
      "Lengths are in Å and angles in degrees. Fractional coordinates stay fixed. Presets set symmetry on empty cells.",
      "Subgroups preserve existing positions. Other changes generate new symmetry images from each asymmetric site.",
      "Enter fractional coordinates. Select one atom in the viewport to edit its site and all symmetry images.",
      "Vacancies and substitutions require one selected site. Changes affect all symmetry images. Use P1 for individual defects.",
      "Creates a P1 cell from the unit cell, rebuilding bonds and flattening atom groups. Use a positive determinant."
    ][index]
  }

  private func number(_ field: NSTextField) -> Double?
  {
    let parts = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: ",", with: ".").components(separatedBy: "/")
    guard parts.count <= 2, let value = Double(parts[0]) else { return nil }
    let result = parts.count == 1 ? value : value / (Double(parts[1]) ?? 0)
    return result.isFinite ? result : nil
  }

  private var fractionalPosition: SIMD3<Double>?
  {
    let p = position.compactMap(number)
    guard p.count == 3, p.allSatisfy({ abs($0) < 1e9 }) else { return nil }
    return SIMD3<Double>(p[0], p[1], p[2])
  }

  @objc private func updateMultiplicity()
  {
    guard let p = fractionalPosition, let group = displayedStructure?.periodicDomain?.spaceGroup else
    { multiplicity.stringValue = ""; return }
    if let site = group.wyckoffPosition(at: p, tolerance: 1e-7)
    {
      multiplicity.stringValue = "Wyckoff position  \(site.symbol)     ·     Site point group  \(site.siteSymmetry)     ·     Order  \(site.stabilizerOrder)"
    }
    else
    {
      let order = group.siteSymmetryFractionalProjector(at: p, tolerance: 1e-7).stabilizerOrder
      multiplicity.stringValue = "Site multiplicity  \(group.operationSet().count / order)     ·     Site symmetry order  \(order)"
    }
  }

  @objc private func commit(_ sender: NSButton)
  {
    guard let renderer = tabs?.renderer, renderer.canOpenBuilder, renderer.windowController?.isPlayingMovie != true,
          let structure = tabs?.activeStructure,
          structure === displayedStructure, supports(structure) else { refresh(); return }
    let state: CrystalState?
    switch mode.selectedSegment
    {
    case 0:
      var source = structure
      if preset.indexOfSelectedItem > 0
      {
        guard structure.atomTreeController.rootNodes.isEmpty else { refresh(); return }
        let number = Self.lattices[preset.indexOfSelectedItem - 1].1
        source = Structure(copy: structure)
        source.spaceGroupHallNumber = SKSpacegroup.HallSymbolForConventionalSpaceGroupNumber(number)
      }
      state = CrystalGeometry.lattice(parameters.compactMap(number), in: source)
      if state == nil { status.stringValue = "Check the cell size, angles and space-group constraints."; return }
    case 1:
      guard let hall = group.selectedItem?.tag, CrystalGeometry.canRebuildBonds(in: structure.cell),
            CrystalGeometry.compatible(structure.cell, with: SKSpacegroup(HallNumber: hall))
      else { status.stringValue = "This setting requires a different cell metric. Adjust the lattice first."; return }
      if hall == structure.spaceGroupHallNumber && structure.periodicDomain?.spaceGroup.cifSymmetryOperations == nil
      { status.stringValue = "This setting is already active."; return }
      state = structure.setSpaceGroup(number: hall)
    case 4:
      state = CrystalGeometry.supercell(matrix.compactMap { Int($0.stringValue) }, in: structure)
      if state == nil { status.stringValue = "Check cell size. Use integers from −100 to 100, a positive determinant and at most 100,000 sites."; return }
    default:
      editSite(in: structure, renderer: renderer, updateSelected: sender === update)
      return
    }
    guard let state, renderer.applyCrystalState(state, to: structure, name: apply.title) else
    { status.stringValue = "Could not apply the crystal edit."; return }
    displayedCell = nil
    refresh()
  }

  private func editSite(in structure: Structure, renderer: RenderTabViewController, updateSelected: Bool)
  {
    let operation = mode.selectedSegment == 3 ? defect.indexOfSelectedItem : -1
    let replacing = updateSelected || operation == 0 || operation == 1
    let node = replacing ? selectedSite(in: structure) : nil
    if replacing && (node == nil || node !== displayedSite) { refresh(); return }
    var replacement: SKAsymmetricAtom?
    if operation != 0
    {
      let elements = PredefinedElements.sharedInstance.elementSet
      let symbol = element.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      guard let id = elements.firstIndex(where: { $0.chemicalSymbol.lowercased() == symbol.lowercased() }), id > 0 else
      { status.stringValue = "Enter an element symbol, such as Si."; return }
      let e = elements[id]
      let atom = node.map { SKAsymmetricAtom(atom: $0.representedObject) } ??
        SKAsymmetricAtom(displayName: e.chemicalSymbol, elementId: id, uniqueForceFieldName: e.chemicalSymbol,
                         position: .zero, charge: 0, color: .black, drawRadius: structure.drawRadius(elementId: id),
                         bondDistanceCriteria: e.covalentRadius, occupancy: 1)
      if let original = node?.representedObject
      {
        atom.isVisible = original.isVisible
        atom.isVisibleEnabled = original.isVisibleEnabled
      }
      if atom.elementIdentifier != id
      {
        atom.elementIdentifier = id
        atom.displayName = e.chemicalSymbol
        atom.uniqueForceFieldName = e.chemicalSymbol
        atom.drawRadius = structure.drawRadius(elementId: id)
        atom.bondDistanceCriteria = e.covalentRadius
        atom.colorOverride = nil
      }
      if operation != 1
      {
        guard let p = fractionalPosition, let value = number(occupancy), value > 0 && value <= 1 else
        { status.stringValue = "Enter fractional x, y, z and occupancy greater than 0 and at most 1."; return }
        let cell = structure.cell
        for other in structure.atomTreeController.flattenedLeafNodes() where other !== node
        {
          for image in other.representedObject.copies where image.type == .copy
          {
            let f = structure.isFractional ? image.position : cell.inverseUnitCell * image.position
            let d = p - f
            if length(cell.unitCell * (d - round(d))) < 0.1
            { status.stringValue = "A symmetry-equivalent site already exists here."; return }
          }
        }
        atom.position = structure.isFractional ? p : cell.unitCell * p
        atom.occupancy = value
      }
      atom.fractional = structure.isFractional
      replacement = atom
    }
    let name = operation < 0 ? (updateSelected ? update.title : apply.title) : defect.titleOfSelectedItem ?? "Defect"
    guard renderer.editCrystalSite(structure, replacing: node, with: replacement, name: name) else
    { status.stringValue = "Could not edit this site."; return }
    refresh()
  }
}
