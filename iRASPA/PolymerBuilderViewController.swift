import Cocoa
import simd
import iRASPAKit
import SymmetryKit

final class PolymerBuilderViewController: NSViewController, StructureBuilder, NSTextFieldDelegate
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private let picker = NSPopUpButton()
  private let sequence = NSPopUpButton()
  private let first = NSPopUpButton()
  private let second = NSPopUpButton()
  private let tacticity = NSPopUpButton()
  private let shape = NSPopUpButton()
  private let periodic = NSButton(checkboxWithTitle: "Periodic chain", target: nil, action: nil)
  private let count = field("Repeat units", "12")
  private let secondCount = field("B units", "6")
  private let seed = field("Seed", "42")
  private let length = field("C–C length", "1.54")
  private let angle = field("C–C–C angle", "112")
  private let clearance = field("Transverse gap", "8")
  private let composition = NSStackView()
  private lazy var shuffle = NSButton(title: "Reseed", target: self, action: #selector(reseed))
  private let model = PolymerPreviewView()
  private let summary = NSTextField(labelWithString: "")
  private let status = NSTextField(wrappingLabelWithString: "")
  private lazy var create = NSButton(title: "New Polymer", target: self, action: #selector(build))
  private var chain: PolymerGeometry?
  private var chainName = ""
  private var pending: Task<Void, Never>?
  let preview = BuilderPreview(frame: .zero)
  let isPlacing = false

  // This page creates a new structure. Existing polymer atom trees stay
  // protected from fragment edits by the other builder pages.
  func supports(_ structure: Structure) -> Bool
  {
    structure.polymerRibbon != nil || RenderTabViewController.builderCanEdit(structure)
  }
  func prefers(_ structure: Structure) -> Bool { structure.polymerRibbon != nil }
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
    changed()
  }
  func deactivate()
  {
    pending?.cancel()
    tabs = nil
  }
  func refresh() { tabs?.configure(picker) }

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
    picker.setAccessibilityLabel("Builder")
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
    let header = row(picker, NSView(), NSButton(title: "Done", target: self, action: #selector(done)))
    let settings = row(label("Sequence"), sequence, label("Total units"), count)
    let a = row(label("Monomer A"), first)
    composition.addArrangedSubview(label("B units"))
    composition.addArrangedSubview(secondCount)
    let b = row(label("Monomer B"), second, composition)
    let stereo = row(label("Tacticity"), tacticity, label("Seed"), seed, shuffle)
    let geometry = row(label("Backbone"), label("C–C"), length, label("Å"), label("C–C–C"), angle, label("°"))
    let cell = row(periodic, label("Transverse gap"), clearance, label("Å"))
    let actions = row(summary, NSView(), create)
    summary.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
    summary.lineBreakMode = .byTruncatingMiddle
    summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    for child in [header, settings, a, b, stereo, row(label("Conformation"), shape), geometry, cell, actions, status]
    { stack.addArrangedSubview(child) }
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
    pending?.cancel()
    pending = nil
    chain = nil
    model.chain = nil
    create.isEnabled = false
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
        await self?.display(result, for: recipe)
      }
    }
    else
    {
      display(Result { try recipe.geometry() }, for: recipe)
    }
  }

  private func showError(_ message: String)
  {
    summary.stringValue = ""
    status.stringValue = message
    status.textColor = .systemRed
  }

  private func display(_ result: Result<PolymerGeometry, Error>, for recipe: PolymerRecipe)
  {
    guard !Task.isCancelled else { return }
    switch result
    {
    case .failure(let error):
      showError(error.localizedDescription)
    case .success(let geometry):
      chain = geometry
      model.chain = geometry
      create.isEnabled = true
      chainName = recipe.name
      summary.stringValue = "\(recipe.name)   ·   \(geometry.atoms.count) atoms"
      let kind = recipe.periodic ? "P1 cell with a continuous chain along a." : "Hydrogen-capped chain."
      status.stringValue = kind + " Drag to rotate the heavy-atom preview."
      status.textColor = .secondaryLabelColor
    }
  }

  @objc private func build()
  {
    guard let tabs, let renderer = tabs.renderer, renderer.canOpenBuilder,
          renderer.windowController?.isPlayingMovie != true,
          let document = renderer.windowController?.currentDocument, let chain else { return }
    do
    {
      let polymer = try chain.structure(name: chainName, document: document)
      guard tabs.insertStructure(polymer) else { throw PolymerRecipe.Invalid("Open the structure list to create a polymer.") }
      renderer.reloadSequenceStrip()
    }
    catch
    {
      status.stringValue = error.localizedDescription
      status.textColor = .systemRed
    }
  }
}

/// Orthographic heavy-atom preview. Draw the unwrapped chain so the repeat
/// boundary never cuts a side group in half.
private final class PolymerPreviewView: NSView
{
  var chain: PolymerGeometry? { didSet { needsDisplay = true } }
  private var rotation = simd_quatd(angle: 0.3, axis: SIMD3<Double>(1, 0, 0))

  override func mouseDragged(with event: NSEvent)
  {
    let pitch = simd_quatd(angle: Double(event.deltaY) * 0.015, axis: SIMD3<Double>(1,0,0))
    let yaw = simd_quatd(angle: Double(event.deltaX) * 0.015, axis: SIMD3<Double>(0,1,0))
    rotation = simd_normalize(pitch * yaw * rotation)
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect)
  {
    guard let chain, bounds.height > 32 else { return }
    NSColor.controlBackgroundColor.setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    let positions = chain.previewPositions.map { rotation.act($0) }
    var lo = positions[0], hi = lo
    for p in positions { lo = simd_min(lo, p); hi = simd_max(hi, p) }
    let scale = min((bounds.width - 26) / max(hi.x - lo.x, 1), (bounds.height - 26) / max(hi.y - lo.y, 1))
    let middle = (lo + hi) / 2
    func point(_ i: Int) -> NSPoint
    {
      let p = (positions[i] - middle) * scale
      return NSPoint(x: bounds.midX + p.x, y: bounds.midY + p.y)
    }
    let radius = min(5.5, max(1.0, scale * 0.18))
    let segments = NSBezierPath()
    segments.lineWidth = max(1, radius * 0.65)
    for bond in chain.bonds where chain.atoms[bond.a].element != 1 && chain.atoms[bond.b].element != 1
    {
      if chain.cell != nil && bond.b == 0 { continue }
      segments.move(to: point(bond.a))
      segments.line(to: point(bond.b))
    }
    NSColor.secondaryLabelColor.setStroke()
    segments.stroke()
    for i in chain.atoms.indices.sorted(by: { positions[$0].z < positions[$1].z }) where chain.atoms[i].element != 1
    {
      let atom = chain.atoms[i]
      let color: NSColor
      switch atom.element
      {
      case 7: color = .systemBlue
      case 8: color = .systemRed
      case 9, 17: color = .systemGreen
      default: color = atom.backbone ? .controlAccentColor : .secondaryLabelColor
      }
      color.setFill()
      let p = point(i)
      NSBezierPath(ovalIn: NSRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)).fill()
    }
  }
}
