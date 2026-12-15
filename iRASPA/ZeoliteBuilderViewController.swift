import Cocoa
import simd
import SymmetryKit
import SimulationKit
import iRASPAKit

final class ZeoliteBuilderViewController: NSViewController, StructureBuilder
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private weak var displayedStructure: Structure?
  private let picker = NSPopUpButton()
  private let frameworks = NSPopUpButton()
  private let summary = NSTextField(labelWithString: "")
  private let balance = NSTextField(labelWithString: "")
  private let selection = NSTextField(labelWithString: "")
  private let status = NSTextField(wrappingLabelWithString: "")
  private let mode = NSSegmentedControl(labels: ["Framework sites", "Cations"], trackingMode: .selectOne, target: nil, action: nil)
  private let rule = NSButton(checkboxWithTitle: "Enforce Löwenstein’s rule (avoid Al–O–Al)", target: nil, action: nil)
  private let count = NSTextField(string: "1")
  private let ions = NSPopUpButton()
  private let position = ["x", "y", "z"].map { axis -> NSTextField in
    let field = NSTextField(string: "0")
    field.placeholderString = axis
    field.setAccessibilityLabel("Fractional " + axis)
    field.widthAnchor.constraint(equalToConstant: 78).isActive = true
    return field
  }
  private let sitePanel = NSStackView()
  private let ionPanel = NSStackView()
  private lazy var expand = NSButton(title: "Expand to P1", target: self, action: #selector(expandCell))
  private lazy var toAl = NSButton(title: "Si → Al", target: self, action: #selector(substitute))
  private lazy var toSi = NSButton(title: "Al → Si", target: self, action: #selector(substitute))
  private lazy var automatic = NSButton(title: "Add Al Automatically", target: self, action: #selector(substitute))
  private lazy var add = NSButton(title: "Add Cation", target: self, action: #selector(editCation))
  private lazy var remove = NSButton(title: "Remove Selected Cation", target: self, action: #selector(editCation))

  let preview = BuilderPreview(frame: .zero)
  let isPlacing = false
  func supports(_ structure: Structure) -> Bool
  {
    RenderTabViewController.builderCanEdit(structure) && structure.periodicDomain != nil
  }
  func prefers(_ structure: Structure) -> Bool { structure.chemicalMaterialType == .zeolite }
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
    NotificationCenter.default.removeObserver(self)
    tabs = nil
    displayedStructure = nil
  }

  override func viewDidLoad()
  {
    super.viewDidLoad()
    func row(_ views: NSView...) -> NSStackView { NSStackView(views: views) }
    func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }
    let stack = NSStackView()
    for panel in [stack, sitePanel, ionPanel]
    {
      panel.orientation = .vertical
      panel.alignment = .leading
      panel.spacing = 12
    }
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    picker.setAccessibilityLabel("Builder")
    frameworks.addItems(withTitles: BuilderTopology.zeolites.map { template in
      let sites = template.blocks.flatMap(\.atoms).filter { $0.element == 14 }.count
      return "\(template.name)   ·   \(sites) T sites"
    })
    frameworks.setAccessibilityLabel("Idealized framework")
    let header = row(picker, NSView(), NSButton(title: "Done", target: self, action: #selector(done)))
    let create = NSButton(title: "New Zeolite", target: self, action: #selector(createFramework))
    let source = row(label("Idealized P1 cell"), frameworks, create)
    summary.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
    summary.lineBreakMode = .byTruncatingMiddle
    summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    balance.toolTip = "Formal charge counts Li⁺, Na⁺, K⁺, Mg²⁺ and Ca²⁺ against framework Al. Force-field partial charges can differ."
    mode.selectedSegment = 0
    mode.target = self
    mode.action = #selector(selectionChanged)
    rule.state = .on
    rule.target = self
    rule.action = #selector(selectionChanged)
    count.widthAnchor.constraint(equalToConstant: 60).isActive = true
    count.setAccessibilityLabel("Number of Si sites to replace")
    sitePanel.addArrangedSubview(rule)
    sitePanel.addArrangedSubview(row(label("Selected sites"), toAl, toSi))
    sitePanel.addArrangedSubview(row(label("Si sites to replace"), count, automatic))
    ions.addItems(withTitles: ZeoliteFramework.cations.map(\.symbol))
    ions.setAccessibilityLabel("Extra-framework cation")
    ionPanel.addArrangedSubview(row(label("Ion"), ions, add, remove))
    ionPanel.addArrangedSubview(row(label("Fractional x"), position[0], label("y"), position[1], label("z"), position[2]))
    let details = row(summary, NSView(), expand)
    for child in [header, source, details, balance, mode, selection, sitePanel, ionPanel, status] as [NSView]
    {
      stack.addArrangedSubview(child)
    }
    status.textColor = .secondaryLabelColor
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
      stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
      header.widthAnchor.constraint(equalTo: stack.widthAnchor),
      details.widthAnchor.constraint(equalTo: stack.widthAnchor),
      mode.widthAnchor.constraint(equalTo: stack.widthAnchor),
      status.widthAnchor.constraint(equalTo: stack.widthAnchor)
    ])
  }

  @objc private func selectionChanged() { refresh() }
  @objc private func done() { tabs?.renderer?.closeBuilder() }
  @objc private func createFramework()
  {
    let index = frameworks.indexOfSelectedItem
    guard let tabs, BuilderTopology.zeolites.indices.contains(index), tabs.renderer?.windowController?.isPlayingMovie != true else { return }
    let created = tabs.createStructure(template: BuilderTopology.zeolites[index]) { structure in
      structure.structureMaterialType = SKStructure.MaterialType.zeolite.displayName
      structure.atomForceFieldIdentifier = SKForceFieldSet.aluminosilicateDisplayName
    }
    if !created { status.stringValue = "Could not create a zeolite in this project." }
  }

  func refresh()
  {
    tabs?.configure(picker)
    let structure = tabs?.activeStructure
    displayedStructure = structure
    sitePanel.isHidden = mode.selectedSegment != 0
    ionPanel.isHidden = mode.selectedSegment != 1
    for button in [toAl, toSi, automatic, add, remove, expand] { button.isEnabled = false }
    summary.stringValue = structure?.displayName ?? "No framework selected"
    balance.stringValue = ""
    selection.stringValue = ""
    guard let structure, let net = ZeoliteFramework(structure) else
    {
      status.stringValue = "Create a zeolite or open a fully occupied Si/Al framework with four bridging oxygens per T site."
      return
    }
    let si = net.total - net.aluminumCount
    let ratio = net.aluminumCount == 0 ? "∞" : String(format: "%.2f", Double(si) / Double(net.aluminumCount))
    summary.stringValue = "\(structure.displayName)    ·    Si \(si)    Al \(net.aluminumCount)    ·    Si/Al \(ratio)"
    let charge = net.cationCharge - Double(net.aluminumCount)
    let formatted = charge == 0 ? "0" : String(format: "%+.3g", charge)
    balance.stringValue = "Al–O–Al bridges  \(net.violations)     ·     Formal balance (cations − Al)  \(formatted) e"
    let independent = ZeoliteFramework.independentSites(structure)
    expand.isEnabled = !independent
    let selected = structure.atomTreeController.selectedTreeNodes
    let sites = net.nodes.indices.filter { selected.contains(net.nodes[$0]) }
    let allSites = !sites.isEmpty && sites.count == selected.count
    toAl.isEnabled = allSites && net.aluminum.isDisjoint(with: sites)
    toSi.isEnabled = allSites && net.aluminum.isSuperset(of: sites)
    automatic.isEnabled = independent
    add.isEnabled = independent
    remove.isEnabled = independent && selected.count == 1 && selected.contains { node in
      !node.isGroup && ZeoliteFramework.cations.contains { $0.number == node.representedObject.elementIdentifier }
    }
    if mode.selectedSegment == 0
    {
      selection.stringValue = "\(sites.count) of \(net.nodes.count) independent T sites selected"
    }
    else
    {
      selection.stringValue = String(format: "Framework Al  %d     ·     Cation charge  %+.3g e", net.aluminumCount, net.cationCharge)
    }
    if !independent
    {
      status.stringValue = "A substitution affects all symmetry images. Expand to P1 for individual edits and cations. Expansion flattens groups and rebuilds bonds."
    }
    else if mode.selectedSegment == 0
    {
      status.stringValue = "Select Si or Al in the viewport, or enter how many Si sites to replace automatically."
    }
    else
    {
      status.stringValue = "Enter a fractional position in a pore. The builder checks for overlaps within 1.5 Å. Use energy minimization to refine the position."
    }
  }

  private var context: (RenderTabViewController, Structure)?
  {
    guard let renderer = tabs?.renderer, renderer.canOpenBuilder, renderer.windowController?.isPlayingMovie != true,
          let structure = tabs?.activeStructure, structure === displayedStructure, supports(structure) else { return nil }
    return (renderer, structure)
  }

  @objc private func expandCell()
  {
    guard let (renderer, structure) = context, !ZeoliteFramework.independentSites(structure),
          let state = CrystalGeometry.supercell([1,0,0, 0,1,0, 0,0,1], in: structure),
          renderer.applyCrystalState(state, to: structure, name: "Expand Zeolite to P1") else
    { status.stringValue = "Could not expand this cell."; return }
    refresh()
  }

  @objc private func substitute(_ sender: NSButton)
  {
    guard let (renderer, structure) = context, let net = ZeoliteFramework(structure) else { refresh(); return }
    let enforce = rule.state == .on
    let indices: Set<Int>
    if sender === automatic
    {
      guard ZeoliteFramework.independentSites(structure), let n = Int(count.stringValue), n > 0, n <= net.total - net.aluminumCount else
      { status.stringValue = "Enter a positive integer no greater than the number of Si sites."; return }
      indices = net.candidates(limit: n, enforceRule: enforce)
      guard indices.count == n else
      { status.stringValue = "Found \(indices.count) compatible sites. Try fewer substitutions, select sites manually or make a supercell in Crystal Builder."; return }
    }
    else
    {
      let selected = structure.atomTreeController.selectedTreeNodes
      indices = Set(net.nodes.indices.filter { selected.contains(net.nodes[$0]) })
      guard !indices.isEmpty, indices.count == selected.count else { refresh(); return }
    }
    let target = sender === toSi ? 14 : 13
    guard indices.allSatisfy({ net.nodes[$0].representedObject.elementIdentifier != target }) else { refresh(); return }
    if target == 13 && enforce && !net.canAddAluminum(indices)
    {
      status.stringValue = "This substitution would create an Al–O–Al bridge. Check neighboring sites and symmetry images."
      return
    }
    guard renderer.substituteZeoliteSites(indices.map { net.nodes[$0] }, with: target, in: structure) else
    { status.stringValue = "Could not change the selected sites."; return }
    refresh()
  }

  @objc private func editCation(_ sender: NSButton)
  {
    guard let (renderer, structure) = context, ZeoliteFramework.independentSites(structure),
          ZeoliteFramework(structure) != nil else { refresh(); return }
    if sender === remove
    {
      let selected = structure.atomTreeController.selectedTreeNodes
      guard selected.count == 1, let node = selected.first, !node.isGroup,
            ZeoliteFramework.cations.contains(where: { $0.number == node.representedObject.elementIdentifier }),
            renderer.editCrystalSite(structure, replacing: node, with: nil, name: "Remove Cation") else { refresh(); return }
    }
    else
    {
      let p = position.compactMap(\.builderNumber)
      guard p.count == 3, let ion = ZeoliteFramework.cation(ions.indexOfSelectedItem, at: SIMD3(p[0], p[1], p[2]), in: structure) else
      { status.stringValue = "Enter valid fractional coordinates at least 1.5 Å from other atoms."; return }
      guard renderer.editCrystalSite(structure, replacing: nil, with: ion, name: "Add Cation", nonbonded: true) else
      { status.stringValue = "Could not place the cation."; return }
    }
    refresh()
  }
}
