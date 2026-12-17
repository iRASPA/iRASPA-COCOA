import Cocoa
import simd
import iRASPAKit

/// Build a carbon lattice or edit the selected nanostructure.
final class CarbonBuilderViewController: NSViewController, StructureBuilder, NSTextFieldDelegate
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private let heading = BuilderHeader(frame: .zero)
  private let kind = NSPopUpButton()
  private let edge = NSPopUpButton()
  private let stacking = NSPopUpButton()
  private let cage = NSPopUpButton()
  private let periodic = NSButton(checkboxWithTitle: "Periodic", target: nil, action: nil)
  private let hydrogen = NSButton(checkboxWithTitle: "Hydrogen termination", target: nil, action: nil)
  private let length = field("Repeat units", "6")
  private let width = field("Width", "6")
  private let layers = field("Layers", "6")
  private let spacing = field("Layer spacing", "3.35")
  private let n = field("Chiral index n", "5")
  private let m = field("Chiral index m", "5")
  private let walls = field("Walls", "2")
  private let bond = field("C–C distance", "1.42")
  private let gap = field("Vacuum gap", "10")
  private let lengthLabel = NSTextField(labelWithString: "Repeats")
  private let widthLabel = NSTextField(labelWithString: "Width")
  private let summary = NSTextField(labelWithString: "")
  private let status = NSTextField(wrappingLabelWithString: "")
  private let model = ChainPreviewView()
  private let target = BuilderRecipeTarget<CarbonRecipe>()
  private lazy var dimensions = row(lengthLabel, length)
  private lazy var transverse = row(widthLabel, width)
  private lazy var ribbon = row(label("Edge"), edge)
  private lazy var graphite = row(label("Stacking"), stacking, label("Layers"), layers)
  private lazy var interlayer = row(label("Layer spacing"), spacing, label("Å"))
  private lazy var indices = row(label("Chirality"), label("n"), n, label("m"), m)
  private lazy var wallCount = row(label("Walls"), walls)
  private lazy var vacuum = row(label("Vacuum gap"), gap, label("Å"))
  private var pending: Task<Void, Never>?
  let preview = BuilderPreview(frame: .zero)
  let isPlacing = false

  func supports(_ structure: Structure) -> Bool { prefers(structure) && RenderTabViewController.builderCanEdit(structure) }
  func prefers(_ structure: Structure) -> Bool { structure.chemicalMaterialType == .carbon }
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
    let r = target.recipe ?? CarbonRecipe()
    if target.recipe == nil { kind.selectItem(at: 0) }
    else { kind.selectItem(withTitle: r.kind.rawValue) }
    edge.selectItem(withTitle: r.edge.rawValue)
    stacking.selectItem(withTitle: r.stacking.rawValue)
    cage.selectItem(withTitle: "C\(r.cage.rawValue)")
    length.integerValue = r.length
    width.integerValue = r.width
    n.integerValue = r.n
    m.integerValue = r.m
    layers.integerValue = r.layers
    walls.integerValue = r.walls
    spacing.doubleValue = r.spacing
    bond.doubleValue = r.bond
    gap.doubleValue = r.gap
    periodic.state = r.periodic ? .on : .off
    hydrogen.state = r.hydrogen ? .on : .off
    previewRecipe(commit: false)
  }

  private static func field(_ name: String, _ text: String) -> NSTextField
  {
    let field = NSTextField(string: text)
    field.placeholderString = name
    field.setAccessibilityLabel(name)
    field.widthAnchor.constraint(equalToConstant: 60).isActive = true
    return field
  }

  private func row(_ views: NSView...) -> NSStackView { NSStackView(views: views) }
  private func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

  override func viewDidLoad()
  {
    super.viewDidLoad()
    func menu(_ popup: NSPopUpButton, _ name: String, _ items: [String])
    {
      popup.setAccessibilityLabel(name)
      popup.addItems(withTitles: items)
      popup.target = self
      popup.action = #selector(changed)
    }
    menu(kind, "Structure", CarbonRecipe.Kind.allCases.map(\.rawValue))
    kind.insertItem(withTitle: "Choose a structure…", at: 0)
    kind.autoenablesItems = false
    kind.item(at: 0)?.isEnabled = false
    menu(edge, "Edge", CarbonRecipe.Edge.allCases.map(\.rawValue))
    menu(stacking, "Stacking", CarbonRecipe.Stacking.allCases.map(\.rawValue))
    menu(cage, "Cage", CarbonRecipe.Cage.allCases.map { "C\($0.rawValue)" })
    for field in [length, width, n, m, walls, layers, spacing, bond, gap] { field.delegate = self }
    for button in [periodic, hydrogen]
    {
      button.state = .on
      button.target = self
      button.action = #selector(changed)
    }
    bond.toolTip = "C–C distance in the flat lattice before rolling, or the edge length of a cage."
    gap.toolTip = "Total separation between periodic images in each free direction."
    walls.toolTip = "Outer walls share the inner chirality and axial repeat. The spacing is chosen near 3.4 Å."
    hydrogen.toolTip = "Add one hydrogen to each exposed two-coordinate carbon."
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    let header = row(heading, NSView(), NSButton(title: "Done", target: self, action: #selector(done)))
    let settings = row(label("Structure"), kind, cage, ribbon)
    dimensions.addArrangedSubview(transverse)
    indices.addArrangedSubview(wallCount)
    let distances = row(label("C–C"), bond, label("Å"), vacuum)
    let actions = row(summary, NSView())
    summary.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
    summary.lineBreakMode = .byTruncatingMiddle
    summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    target.controls = [settings, dimensions, graphite, interlayer, indices, row(periodic, hydrogen), distances]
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
    summary.stringValue = ""
    let empty = kind.indexOfSelectedItem <= 0
    for control in target.controls.dropFirst() { control.isHidden = empty }
    if empty
    {
      cage.isHidden = true
      ribbon.isHidden = true
      status.textColor = .secondaryLabelColor
      status.stringValue = "Choose a carbon structure to begin."
      return
    }
    var recipe = CarbonRecipe()
    recipe.kind = CarbonRecipe.Kind.allCases[kind.indexOfSelectedItem - 1]
    recipe.periodic = periodic.state == .on
    recipe.hydrogen = hydrogen.state == .on
    recipe.edge = CarbonRecipe.Edge.allCases[edge.indexOfSelectedItem]
    recipe.stacking = CarbonRecipe.Stacking.allCases[stacking.indexOfSelectedItem]
    recipe.cage = CarbonRecipe.Cage.allCases[cage.indexOfSelectedItem]
    recipe.length = Int(length.stringValue) ?? 0
    recipe.width = Int(width.stringValue) ?? 0
    recipe.layers = Int(layers.stringValue) ?? 0
    recipe.spacing = spacing.builderNumber ?? 0
    recipe.n = Int(n.stringValue) ?? -1
    recipe.m = Int(m.stringValue) ?? -1
    recipe.walls = Int(walls.stringValue) ?? 0
    recipe.bond = bond.builderNumber ?? 0
    recipe.gap = gap.builderNumber ?? 0

    let type = recipe.kind
    cage.isHidden = type != .cage
    ribbon.isHidden = type != .ribbon
    dimensions.isHidden = type == .cage
    transverse.isHidden = type.tubular
    lengthLabel.stringValue = type.tubular || type == .ribbon ? "Axial repeats" : "X repeats"
    widthLabel.stringValue = type == .ribbon ? (recipe.edge == .zigzag ? "Zigzag chains" : "Dimer lines") : "Y repeats"
    graphite.isHidden = type != .graphite
    interlayer.isHidden = type != .graphite
    indices.isHidden = !type.tubular
    wallCount.isHidden = type != .multiWall
    hydrogen.isHidden = !recipe.hasEdges
    vacuum.isHidden = !recipe.needsGap
    switch type
    {
    case .graphene: periodic.title = "Periodic sheet"
    case .graphite: periodic.title = "Periodic bulk"
    case .cage: periodic.title = "Periodic box"
    default: periodic.title = "Periodic along axis"
    }
    status.textColor = .secondaryLabelColor
    status.stringValue = "Building the preview…"
    pending = Task.detached(priority: .userInitiated) { [weak self, recipe] in
      let result = Result { try recipe.geometry() }
      await self?.display(result, recipe: recipe, commit: commit)
    }
  }

  private func display(_ result: Result<CarbonGeometry, Error>, recipe: CarbonRecipe, commit: Bool)
  {
    guard !Task.isCancelled else { return }
    switch result
    {
    case .failure(let error):
      status.stringValue = error.localizedDescription
      status.textColor = .systemRed
    case .success(let carbon):
      let tilt = simd_quatd(angle: recipe.kind.tubular ? 0.45 : 0.12, axis: SIMD3<Double>(0,1,0))
      let positions = carbon.previewPositions
      // Draw the unwrapped layers and omit the long bonds crossing the preview.
      let visible = carbon.bonds.filter { edge in
        simd_distance_squared(positions[edge.a], positions[edge.b]) < 4
      }
      model.chain = ChainPreviewView.Model(positions: positions.map { tilt.act($0) },
        atoms: carbon.atoms.map { ($0.element, !$0.group.isMultiple(of: 2)) },
        bonds: visible.map { ($0.a, $0.b) }, showHydrogen: true, depthCue: true)
      let hydrogens = carbon.atoms.filter { $0.element == 1 }.count
      let formula = "C\(carbon.atoms.count - hydrogens)" + (hydrogens == 0 ? "" : "H\(hydrogens)")
      summary.stringValue = recipe.kind == .cage ? carbon.name : "\(carbon.name)   ·   \(formula)"
      status.stringValue = "\(carbon.details)  ·  \(carbon.bonds.count) bonds. Drag to rotate."
      guard commit, let tabs, let document = tabs.renderer?.windowController?.currentDocument else { return }
      target.install(carbon.structure(document: document), recipe: recipe, in: tabs)
    }
  }
}
