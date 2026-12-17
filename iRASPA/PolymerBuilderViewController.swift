import Cocoa
import iRASPAKit
import SymmetryKit

final class PolymerBuilderViewController: NSViewController, StructureBuilder, NSTextFieldDelegate
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private let heading = BuilderHeader(frame: .zero)
  private let sequence = NSPopUpButton()
  private let mechanism = NSPopUpButton()
  private let architecture = NSPopUpButton()
  private let alternating = NSTextField(labelWithString: "Alternating")
  private let unitsLabel = NSTextField(labelWithString: "Total units")
  private let chains = field("Number of chains", "3")
  private let cutoff = field("Cross-link cutoff", "6")
  private let conversion = field("Pendant conversion", "50")
  private let loops = NSButton(checkboxWithTitle: "Allow intramolecular loops", target: nil, action: nil)
  private let networkSettings = NSStackView()
  private let reactionSettings = NSStackView()
  private let conformation = NSStackView()
  private let backbone = NSStackView()
  private let first = NSButton()
  private let second = NSButton()
  private var monomerA = PolymerRecipe.Monomer.propylene
  private var monomerB = PolymerRecipe.Monomer.ethylene
  private var library: NSPopover?
  private let tacticity = NSPopUpButton()
  private let shape = NSPopUpButton()
  private let gapRow = NSStackView()
  private let count = field("Repeat units", "")
  private let secondCount = field("B units", "6")
  private let seed = field("Seed", "42")
  private let length = field("C–C length", "1.54")
  private let angle = field("C–C–C angle", "112")
  private let clearance = field("Transverse gap", "8")
  private let composition = NSStackView()
  private lazy var shuffle = NSButton(title: "Reseed", target: self, action: #selector(reseed))
  private let summary = NSTextField(labelWithString: "")
  private let status = NSTextField(wrappingLabelWithString: "")
  private let target = BuilderRecipeTarget<PolymerRecipe>()
  private var pending: Task<Void, Never>?
  let preview = BuilderPreview(frame: .zero)
  let isPlacing = false

  func supports(_ structure: Structure) -> Bool
  {
    prefers(structure)
  }
  func prefers(_ structure: Structure) -> Bool { structure.polymerRibbon != nil || structure.chemicalMaterialType == .polymer }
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
    refresh()
  }
  func deactivate()
  {
    pending?.cancel()
    library?.close()
    library = nil
    target.clear()
    tabs = nil
  }
  func refresh()
  {
    guard let tabs else { return }
    tabs.configure(heading)
    guard target.bind(tabs, summary: summary, status: status) else { return }
    pending?.cancel()
    heading.boundary.useStructure()
    guard target.editor.isHidden else { return }
    let r = target.recipe ?? PolymerRecipe()
    library?.close()
    monomerA = r.first
    monomerB = r.second
    sequence.selectItem(withTitle: r.sequence.rawValue)
    tacticity.selectItem(withTitle: r.tacticity.rawValue)
    shape.selectItem(withTitle: r.shape.rawValue)
    count.stringValue = target.recipe == nil ? "" : String(r.count)
    secondCount.integerValue = r.secondCount
    seed.stringValue = String(r.seed)
    length.doubleValue = r.length
    angle.doubleValue = r.angle
    clearance.doubleValue = r.clearance
    configureBoundary(allowChain: true, continuous: r.periodic)
    var network = PolymerNetwork()
    var growth: String?
    var mode: String?
    switch r.construction
    {
    case .thiolMichael: growth = "Thiol–Michael"
    case .network(let saved): network = saved; mode = saved.architecture.rawValue
    case nil: break
    }
    chains.integerValue = network.chains
    conversion.doubleValue = network.conversion
    cutoff.doubleValue = network.cutoff
    loops.state = network.allowLoops ? .on : .off
    updateChoices(sequence: r.sequence, growth: growth, mode: mode)
    previewRecipe(commit: false)
  }

  private static func field(_ label: String, _ text: String) -> NSTextField
  {
    let field = NSTextField(string: text)
    field.placeholderString = label
    field.setAccessibilityLabel(label)
    field.widthAnchor.constraint(equalToConstant: 65).isActive = true
    return field
  }

  override func viewDidLoad()
  {
    super.viewDidLoad()
    func row(_ views: NSView...) -> NSStackView { NSStackView(views: views) }
    func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }
    func menu(_ popup: NSPopUpButton, _ name: String, _ items: [String])
    {
      popup.setAccessibilityLabel(name)
      popup.addItems(withTitles: items)
      popup.target = self
      popup.action = #selector(changed)
    }
    menu(sequence, "Sequence", PolymerRecipe.SequenceType.allCases.map(\.rawValue))
    for (index, button) in [first, second].enumerated()
    {
      button.setAccessibilityLabel(index == 0 ? "Monomer A" : "Monomer B")
      button.bezelStyle = .rounded
      button.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
      button.imagePosition = .imageLeading
      button.lineBreakMode = .byTruncatingTail
      button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      button.target = self
      button.action = #selector(browse(_:))
    }
    menu(mechanism, "Polymerization", [])
    menu(architecture, "Architecture", [])
    mechanism.toolTip = "Thiol–Michael addition uses 1,6-hexanedithiol to connect both ends of a diacrylate."
    architecture.toolTip = "Branched joins separate components. Cross-linked also allows cycles."
    loops.toolTip = "Allow links within a connected component, including the same primary chain."
    conversion.toolTip = "Target percentage of pendant double bonds consumed after primary-chain growth."
    cutoff.toolTip = "Maximum initial separation of reacting carbons, in Å."
    loops.target = self
    loops.action = #selector(changed)
    menu(tacticity, "Tacticity", PolymerRecipe.Tacticity.allCases.map(\.rawValue))
    menu(shape, "Conformation", PolymerRecipe.Shape.allCases.map(\.rawValue))
    for field in [count, secondCount, seed, length, angle, clearance, chains, cutoff, conversion] { field.delegate = self }
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    let header = row(heading, NSView(), NSButton(title: "Done", target: self, action: #selector(done)))
    let settings = row(label("Sequence"), sequence, alternating, unitsLabel, count)
    let a = row(label("Monomer A"), first)
    composition.addArrangedSubview(label("B units"))
    composition.addArrangedSubview(secondCount)
    let b = row(label("Monomer B"), second, composition)
    let stereo = row(label("Tacticity"), tacticity, label("Seed"), seed, shuffle)
    let growth = row(label("Growth"), mechanism, architecture)
    for child in [label("Conformation"), shape] { conformation.addArrangedSubview(child) }
    for child in [label("Backbone"), label("C–C"), length, label("Å"), label("C–C–C"), angle, label("°")]
    { backbone.addArrangedSubview(child) }
    for child in [label("Chains"), chains, label("Pendant conversion"), conversion, label("%")]
    { networkSettings.addArrangedSubview(child) }
    for child in [label("Cutoff"), cutoff, label("Å"), loops] { reactionSettings.addArrangedSubview(child) }
    for control in [label("Transverse gap"), clearance, label("Å")] { gapRow.addArrangedSubview(control) }
    let actions = row(summary, NSView())
    summary.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
    summary.lineBreakMode = .byTruncatingMiddle
    summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    target.controls = [settings, a, b, growth, stereo, conformation, backbone, networkSettings, reactionSettings, gapRow]
    stack.addArrangedSubview(header)
    stack.addArrangedSubview(heading.boundary)
    for control in target.controls { stack.addArrangedSubview(control) }
    for child in [target.editor, actions, status] { stack.addArrangedSubview(child) }
    preview.statistics.attach(to: stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
      stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
      header.widthAnchor.constraint(equalTo: stack.widthAnchor),
      a.widthAnchor.constraint(equalTo: stack.widthAnchor),
      b.widthAnchor.constraint(equalTo: stack.widthAnchor),
      actions.widthAnchor.constraint(equalTo: stack.widthAnchor),
      status.widthAnchor.constraint(equalTo: stack.widthAnchor),
      stack.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -8)
    ])
  }

  @objc private func browse(_ sender: NSButton)
  {
    let primary = sender === first
    let picker = PolymerMonomerBrowser(current: primary ? monomerA : monomerB, partner: primary ? nil : monomerA)
    picker.picked = { [weak self] item in
      guard let self else { return }
      self.library?.close()
      self.chooseMonomer(item, primary: primary)
    }
    let panel = NSPopover()
    panel.contentViewController = picker
    panel.behavior = .transient
    panel.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minX)
    library = panel
  }

  func chooseMonomer(_ item: PolymerRecipe.Monomer, primary: Bool)
  {
    guard target.editor.isHidden else { return }
    if primary
    {
      monomerA = item
      if monomerB.kind != item.kind || monomerB == item
      {
        monomerB = PolymerRecipe.Monomer.allCases.first { $0.kind == item.kind && $0 != item } ?? .ethylene
      }
      if item.kind != .vinyl
      {
        shape.selectItem(at: 0)
      }
    }
    else { monomerB = item }
    changed()
  }

  func controlTextDidChange(_ notification: Notification) { changed() }
  @objc private func done() { tabs?.renderer?.closeBuilder() }
  @objc private func reseed()
  {
    seed.stringValue = String(UInt64.random(in: 0...999999))
    changed()
  }

  @objc private func changed()
  {
    guard target.editor.isHidden else { return }
    previewRecipe(commit: true)
  }

  private func updateChoices(sequence: PolymerRecipe.SequenceType, growth: String?, mode: String?)
  {
    func select(_ menu: NSPopUpButton, _ titles: [String], _ wanted: String?)
    {
      if menu.itemTitles != titles { menu.removeAllItems(); menu.addItems(withTitles: titles) }
      menu.selectItem(at: wanted.flatMap { titles.firstIndex(of: $0) } ?? 0)
      menu.isEnabled = titles.count > 1
    }
    let reactive = monomerA.remainingSites > 0 || (sequence != .single && monomerB.remainingSites > 0)
    let primary: String
    switch monomerA.kind
    {
    case .vinyl: primary = reactive ? "Radical addition" : "Vinyl addition"
    case .diene: primary = "1,4 addition"
    case .amide, .ester: primary = "Step-growth repeat"
    case .sugar: primary = "Glycosidic linkage"
    case .siloxane: primary = "Si–O linkage"
    case .thiol: primary = "Thiol–Michael"
    }
    let michael = sequence == .single && monomerA.template?.michael != nil
    select(mechanism, michael ? [primary, "Thiol–Michael"] : [primary], growth)
    let network = reactive && mechanism.title != "Thiol–Michael"
    select(architecture, network ? ["Comb"] + PolymerNetwork.Architecture.allCases.map(\.rawValue) : ["Linear"], mode)
  }

  private func configureBoundary(allowChain: Bool, continuous: Bool)
  {
    let boundary = heading.boundary
    boundary.polymer(allowChain: allowChain, continuous: continuous, boxed: boundary.boxed) { [weak self] in
      guard let self, let structure = self.tabs?.activeStructure else { return }
      // Only a change to or from a bonded seam needs to rebuild the chain.
      let choice = self.heading.boundary
      if !choice.continuous && !structure.isFractional && self.pending == nil &&
         choice.boxed != (structure.periodicDomain != nil)
      {
        self.tabs?.renderer?.changeBuilderBox(choice.boxed ? BuilderBox.fitted(to: structure) : nil, in: structure)
      }
      else { self.changed() }
    }
  }

  private func previewRecipe(commit: Bool)
  {
    pending?.cancel()
    pending = nil
    var recipe = PolymerRecipe()
    recipe.first = monomerA
    recipe.second = monomerB
    first.title = monomerA.title
    second.title = monomerB.title
    first.toolTip = monomerA.family + " · " + monomerA.title
    second.toolTip = monomerB.family + " · " + monomerB.title
    recipe.sequence = PolymerRecipe.SequenceType.allCases[sequence.indexOfSelectedItem]
    updateChoices(sequence: recipe.sequence, growth: mechanism.title, mode: architecture.title)
    let mode = PolymerNetwork.Architecture(rawValue: architecture.title)
    let michael = mechanism.title == "Thiol–Michael"
    let vinyl = monomerA.kind == .vinyl && !michael
    unitsLabel.stringValue = mode != nil ? "Units/chain" : michael ? "Diacrylates" : "Total units"
    alternating.isHidden = !michael
    sequence.isHidden = michael
    networkSettings.isHidden = mode == nil
    reactionSettings.isHidden = mode == nil
    loops.isHidden = mode != .crossLinked
    conformation.isHidden = mode != nil || michael
    backbone.isHidden = mode != nil || michael
    if mode != nil || michael { shape.selectItem(at: 0) }
    if michael
    {
      recipe.construction = .thiolMichael
      second.title = "1,6-Hexanedithiol (HDT)"
      second.toolTip = "One extra dithiol leaves an –SH group at each end."
    }
    if let mode
    {
      recipe.construction = .network(PolymerNetwork(architecture: mode, chains: Int(chains.stringValue) ?? 0,
        conversion: conversion.builderNumber ?? -1, cutoff: cutoff.builderNumber ?? 0, allowLoops: loops.state == .on))
    }
    for control in [shape, angle, length] as [NSControl] { control.isEnabled = vinyl }
    if !vinyl || mode != nil
    {
      length.doubleValue = recipe.length
      angle.doubleValue = recipe.angle
    }
    recipe.shape = PolymerRecipe.Shape.allCases[shape.indexOfSelectedItem]
    recipe.tacticity = PolymerRecipe.Tacticity.allCases[tacticity.indexOfSelectedItem]
    recipe.count = Int(count.stringValue) ?? 0
    recipe.secondCount = Int(secondCount.stringValue) ?? -1
    recipe.length = length.builderNumber ?? 0
    recipe.angle = angle.builderNumber ?? 0
    let boundary = heading.boundary
    configureBoundary(allowChain: vinyl, continuous: boundary.continuous)
    recipe.periodic = boundary.continuous
    recipe.clearance = clearance.builderNumber ?? 0
    second.isEnabled = recipe.sequence != .single
    composition.isHidden = recipe.sequence != .block && recipe.sequence != .random
    gapRow.isHidden = !recipe.periodic
    tacticity.isEnabled = vinyl && (recipe.first.substituted || (second.isEnabled && recipe.second.substituted))
    seed.isEnabled = mode != nil || recipe.sequence == .random || recipe.shape == .coil || (tacticity.isEnabled && recipe.tacticity == .atactic)
    shuffle.isEnabled = seed.isEnabled
    if count.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      status.textColor = .secondaryLabelColor
      summary.stringValue = ""
      let hint = vinyl ? "Enter the number of repeat units to start a chain." : "This repeat has fixed backbone geometry. Enter a count for a finite chain."
      if michael { status.stringValue = "Enter the number of diacrylates to connect with 1,6-hexanedithiol." }
      else if mode != nil { status.stringValue = "Enter the number of repeats per primary chain." }
      else { status.stringValue = monomerA.remainingSites > 0 ? "Comb · \(monomerA.remainingSites) pendant C=C per A unit. Enter a repeat count." : hint }
      if commit, target.recipe != nil, let tabs
      {
        target.install(StructureAddition.polymer.make(), recipe: nil, in: tabs, boxed: boundary.boxed)
      }
      return
    }
    if seed.isEnabled
    {
      guard let value = UInt64(seed.stringValue) else
      { showError("Enter a nonnegative integer seed."); return }
      recipe.seed = value
    }
    let usesLibrary = monomerA.template != nil || (second.isEnabled && monomerB.template != nil)
    if ((usesLibrary ? 2 : 25)...256).contains(recipe.count)
    {
      summary.stringValue = recipe.name
      status.textColor = .secondaryLabelColor
      status.stringValue = "Building the structure…"
      pending = Task.detached(priority: .userInitiated) { [weak self, recipe] in
        let result = Result { try recipe.geometry() }
        await self?.display(result, for: recipe, commit: commit)
      }
    }
    else
    {
      display(Result { try recipe.geometry() }, for: recipe, commit: commit)
    }
  }

  private func showError(_ message: String)
  {
    summary.stringValue = ""
    status.stringValue = message
    status.textColor = .systemRed
  }

  private func display(_ result: Result<PolymerGeometry, Error>, for recipe: PolymerRecipe, commit: Bool)
  {
    guard !Task.isCancelled else { return }
    pending = nil
    switch result
    {
    case .failure(let error):
      showError(error.localizedDescription)
    case .success(let geometry):
      summary.stringValue = "\(recipe.name)   ·   \(geometry.atoms.count) atoms"
      let sites = geometry.remainingSites
      if let report = geometry.network, case .network(let settings) = recipe.construction
      {
        let percent = String(format: "%.1f", report.conversion)
        let connectivity = report.components == 1 ? "Connected" : "\(report.components) components"
        let links = report.links.count == 1 ? "1 link" : "\(report.links.count) links"
        let cycles = report.loops == 1 ? "1 loop" : "\(report.loops) loops"
        status.stringValue = "\(connectivity) · \(links) · \(cycles) · \(percent)% pendant conversion."
        if report.conversion + 0.001 < settings.conversion
        {
          if (settings.architecture == .branched || !settings.allowLoops) && report.components == 1
          { status.stringValue += " Further links would close loops." }
          else { status.stringValue += " Target limited by eligible pairs and fit." }
        }
      }
      else if case .thiolMichael = recipe.construction
      {
        status.stringValue = "Linear · \(recipe.count) diacrylates + \(recipe.count + 1) dithiols · two terminal –SH groups."
      }
      else if sites > 0
      {
        status.stringValue = "Comb · \(sites) unreacted pendant C=C bonds. No cross-links formed."
      }
      else if recipe.first.kind != .vinyl
      {
        status.stringValue = "Finite chain · fixed repeat geometry."
      }
      else
      {
        let kind = recipe.periodic ? "P1 cell with a continuous chain along a." : "Hydrogen-capped chain."
        status.stringValue = kind
      }
      if geometry.extensionTwist != 0
      {
        status.stringValue += " Backbone twist \(Int(geometry.extensionTwist))° per repeat."
      }
      status.textColor = .secondaryLabelColor
      guard let tabs else { return }
      if commit, let document = tabs.renderer?.windowController?.currentDocument
      {
        do { target.install(try geometry.structure(name: recipe.name, document: document), recipe: recipe, in: tabs, boxed: heading.boundary.boxed) }
        catch { showError(error.localizedDescription); return }
      }
      preview.clearMarkers()
      if let structure = tabs.activeStructure, geometry.network != nil || sites > 0
      {
        preview.markPolymer(in: structure)
        if !preview.links.isEmpty { status.stringValue += " Pink links." }
        if !preview.reactive.isEmpty { status.stringValue += " Teal C=C sites." }
      }
    }
  }
}
