import Cocoa
import iRASPAKit
import SymmetryKit

final class PolymerBuilderViewController: NSViewController, StructureBuilder, NSTextFieldDelegate
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private let heading = BuilderHeader(frame: .zero)
  private let sequence = NSPopUpButton()
  private let first = NSPopUpButton()
  private let second = NSPopUpButton()
  private let tacticity = NSPopUpButton()
  private let shape = NSPopUpButton()
  private let periodic = NSButton(checkboxWithTitle: "Periodic chain", target: nil, action: nil)
  private let count = field("Repeat units", "")
  private let secondCount = field("B units", "6")
  private let seed = field("Seed", "42")
  private let length = field("C–C length", "1.54")
  private let angle = field("C–C–C angle", "112")
  private let clearance = field("Transverse gap", "8")
  private let composition = NSStackView()
  private lazy var shuffle = NSButton(title: "Reseed", target: self, action: #selector(reseed))
  private let model = ChainPreviewView()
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
    target.clear()
    tabs = nil
  }
  func refresh()
  {
    guard let tabs else { return }
    tabs.configure(heading)
    guard target.bind(tabs, model: model, summary: summary, status: status) else { return }
    pending?.cancel()
    guard target.editor.isHidden else { return }
    let r = target.recipe ?? PolymerRecipe()
    first.selectItem(withTitle: r.first.title)
    second.selectItem(withTitle: r.second.title)
    sequence.selectItem(withTitle: r.sequence.rawValue)
    tacticity.selectItem(withTitle: r.tacticity.rawValue)
    shape.selectItem(withTitle: r.shape.rawValue)
    count.stringValue = target.recipe == nil ? "" : String(r.count)
    secondCount.integerValue = r.secondCount
    seed.stringValue = String(r.seed)
    length.doubleValue = r.length
    angle.doubleValue = r.angle
    clearance.doubleValue = r.clearance
    periodic.state = r.periodic ? .on : .off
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
    menu(first, "Monomer A", PolymerRecipe.Monomer.allCases.map(\.title))
    menu(second, "Monomer B", PolymerRecipe.Monomer.allCases.map(\.title))
    first.selectItem(withTitle: PolymerRecipe.Monomer.propylene.title)
    menu(tacticity, "Tacticity", PolymerRecipe.Tacticity.allCases.map(\.rawValue))
    menu(shape, "Conformation", PolymerRecipe.Shape.allCases.map(\.rawValue))
    for field in [count, secondCount, seed, length, angle, clearance] { field.delegate = self }
    periodic.target = self
    periodic.action = #selector(changed)
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    let header = row(heading, NSView(), NSButton(title: "Done", target: self, action: #selector(done)))
    let settings = row(label("Sequence"), sequence, label("Total units"), count)
    let a = row(label("Monomer A"), first)
    composition.addArrangedSubview(label("B units"))
    composition.addArrangedSubview(secondCount)
    let b = row(label("Monomer B"), second, composition)
    let stereo = row(label("Tacticity"), tacticity, label("Seed"), seed, shuffle)
    let geometry = row(label("Backbone"), label("C–C"), length, label("Å"), label("C–C–C"), angle, label("°"))
    let cell = row(periodic, label("Transverse gap"), clearance, label("Å"))
    let actions = row(summary, NSView())
    summary.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
    summary.lineBreakMode = .byTruncatingMiddle
    summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    target.controls = [settings, a, b, stereo, row(label("Conformation"), shape), geometry, cell]
    stack.addArrangedSubview(header)
    for control in target.controls { stack.addArrangedSubview(control) }
    for child in [target.editor, actions, status] { stack.addArrangedSubview(child) }
    model.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(model)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
      stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
      header.widthAnchor.constraint(equalTo: stack.widthAnchor),
      actions.widthAnchor.constraint(equalTo: stack.widthAnchor),
      status.widthAnchor.constraint(equalTo: stack.widthAnchor),
      model.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
      model.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
      model.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 8),
      model.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12)
    ])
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

  private func previewRecipe(commit: Bool)
  {
    pending?.cancel()
    pending = nil
    model.chain = nil
    var recipe = PolymerRecipe()
    recipe.first = PolymerRecipe.Monomer.allCases[first.indexOfSelectedItem]
    recipe.second = PolymerRecipe.Monomer.allCases[second.indexOfSelectedItem]
    recipe.sequence = PolymerRecipe.SequenceType.allCases[sequence.indexOfSelectedItem]
    recipe.shape = PolymerRecipe.Shape.allCases[shape.indexOfSelectedItem]
    recipe.tacticity = PolymerRecipe.Tacticity.allCases[tacticity.indexOfSelectedItem]
    recipe.count = Int(count.stringValue) ?? 0
    recipe.secondCount = Int(secondCount.stringValue) ?? -1
    recipe.length = length.builderNumber ?? 0
    recipe.angle = angle.builderNumber ?? 0
    recipe.periodic = periodic.state == .on
    recipe.clearance = clearance.builderNumber ?? 0
    second.isEnabled = recipe.sequence != .single
    composition.isHidden = recipe.sequence != .block && recipe.sequence != .random
    clearance.isEnabled = recipe.periodic
    tacticity.isEnabled = recipe.first.substituted || (second.isEnabled && recipe.second.substituted)
    seed.isEnabled = recipe.sequence == .random || recipe.shape == .coil || (tacticity.isEnabled && recipe.tacticity == .atactic)
    shuffle.isEnabled = seed.isEnabled
    if count.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      status.textColor = .secondaryLabelColor
      summary.stringValue = ""
      status.stringValue = "Enter the number of repeat units to start a chain."
      if commit, target.recipe != nil, let tabs { target.install(StructureAddition.polymer.make(), recipe: nil, in: tabs) }
      return
    }
    if seed.isEnabled
    {
      guard let value = UInt64(seed.stringValue) else
      { showError("Enter a nonnegative integer seed."); return }
      recipe.seed = value
    }
    if (25...256).contains(recipe.count)
    {
      summary.stringValue = recipe.name
      status.textColor = .secondaryLabelColor
      status.stringValue = "Building the preview…"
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
    switch result
    {
    case .failure(let error):
      showError(error.localizedDescription)
    case .success(let geometry):
      // Keep side groups intact at the cell boundary and omit the periodic seam.
      model.chain = ChainPreviewView.Model(positions: geometry.previewPositions,
        atoms: geometry.atoms.map { ($0.element, $0.backbone) },
        bonds: geometry.bonds.filter { geometry.cell == nil || $0.b != 0 }.map { ($0.a, $0.b) })
      summary.stringValue = "\(recipe.name)   ·   \(geometry.atoms.count) atoms"
      let kind = recipe.periodic ? "P1 cell with a continuous chain along a." : "Hydrogen-capped chain."
      status.stringValue = kind + " Drag to rotate the heavy-atom preview."
      status.textColor = .secondaryLabelColor
      guard commit, let tabs, let document = tabs.renderer?.windowController?.currentDocument else { return }
      do { target.install(try geometry.structure(name: recipe.name, document: document), recipe: recipe, in: tabs) }
      catch { showError(error.localizedDescription) }
    }
  }
}
