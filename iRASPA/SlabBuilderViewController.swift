import Cocoa
import simd
import iRASPAKit
import SymmetryKit

final class SlabBuilderViewController: NSViewController, StructureBuilder, NSTextFieldDelegate
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private weak var selectedSource: Structure?
  private weak var previousSelection: Structure?
  private weak var lastInsertion: Structure?
  private let picker = NSPopUpButton()
  private let source = NSPopUpButton()
  private let h = field("h", "0")
  private let k = field("k", "0")
  private let l = field("l", "1")
  private let termination = NSPopUpButton()
  private let size = NSPopUpButton()
  private let layers = field("Layers", "5")
  private let thickness = field("Minimum thickness", "10")
  private let vacuum = field("Vacuum", "15")
  private let u = field("U repeats", "2")
  private let v = field("V repeats", "2")
  private let frozen = field("Frozen layers", "0")
  private let symmetric = NSButton(checkboxWithTitle: "Symmetric faces", target: nil, action: nil)
  private let periodic = NSButton(checkboxWithTitle: "Periodic in plane", target: nil, action: nil)
  private let summary = NSTextField(labelWithString: "")
  private let status = NSTextField(wrappingLabelWithString: "")
  private let model = ChainPreviewView()
  private lazy var create = NSButton(title: "New Slab", target: self, action: #selector(build))
  private lazy var thicknessRow = row(thickness, label("Å"))
  private lazy var vacuumRow = row(label("Vacuum"), vacuum, label("Å"))
  private var cut: SlabCut?
  private var geometry: SlabGeometry?
  private var pending: Task<Void, Never>?
  let preview = BuilderPreview(frame: .zero)
  let isPlacing = false

  func supports(_ structure: Structure) -> Bool
  {
    structure.periodicDomain != nil && RenderTabViewController.builderCanEdit(structure)
  }

  func prefers(_ structure: Structure) -> Bool { false }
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
  }
  func deactivate()
  {
    invalidate()
    tabs = nil
    previousSelection = nil
    selectedSource = nil
    source.removeAllItems()
    cut = nil
  }

  private static func field(_ name: String, _ text: String) -> NSTextField
  {
    let field = NSTextField(string: text)
    field.placeholderString = name
    field.setAccessibilityLabel(name)
    field.widthAnchor.constraint(equalToConstant: 55).isActive = true
    return field
  }

  private func row(_ views: NSView...) -> NSStackView { NSStackView(views: views) }
  private func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

  override func viewDidLoad()
  {
    super.viewDidLoad()
    picker.setAccessibilityLabel("Builder")
    source.setAccessibilityLabel("Source crystal")
    termination.setAccessibilityLabel("Bottom termination")
    size.setAccessibilityLabel("Slab size")
    size.addItems(withTitles: ["Atomic layers", "Minimum thickness"])
    for field in [h,k,l,layers,thickness,u,v,vacuum,frozen] { field.delegate = self }
    periodic.state = .on
    for control in [size, termination, periodic, symmetric] as [NSControl]
    {
      control.target = self
      control.action = #selector(changed)
    }
    source.target = self
    source.action = #selector(selectSource)
    termination.toolTip = "First occupied plane, by layer number, elements and height in one bulk repeat."
    symmetric.toolTip = "Use the shortest stack at least this thick with mirror or inversion symmetry."
    vacuum.toolTip = "Total gap between the top plane and the next periodic image."
    frozen.toolTip = "Fix all three coordinates in this many layers, starting at the bottom."
    for menu in [source, termination]
    {
      menu.widthAnchor.constraint(lessThanOrEqualToConstant: 310).isActive = true
      menu.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 9
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    let header = row(picker, NSView(), NSButton(title: "Done", target: self, action: #selector(done)))
    let indices = row(label("Miller indices"), label("h"), h, label("k"), k, label("l"), l)
    let count = row(size, layers, thicknessRow, symmetric)
    let repeatRow = row(label("In-plane repeats"), u, label("×"), v, label("Freeze bottom"), frozen)
    let actions = row(summary, NSView(), create)
    summary.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
    summary.lineBreakMode = .byTruncatingMiddle
    summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    for child in [header, row(label("Source"), source), indices, row(label("Bottom plane"), termination),
                  count, repeatRow, row(periodic, vacuumRow), actions, status]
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

  func refresh()
  {
    guard let tabs else { return }
    tabs.configure(picker)
    let project = tabs.renderer?.proxyProject?.representedObject.loadedProjectStructureNode
    let candidates = project?.renderStructures.compactMap { $0 as? Structure }.filter { $0.isVisible && supports($0) } ?? []
    let active = tabs.activeStructure
    let old = selectedSource
    if active !== previousSelection && active !== lastInsertion { selectedSource = active }
    previousSelection = active
    if !candidates.contains(where: { $0 === selectedSource }) { selectedSource = candidates.first }
    source.removeAllItems()
    for (i, structure) in candidates.enumerated()
    {
      source.addItem(withTitle: "\(i + 1)  \(structure.displayName)")
      source.lastItem?.representedObject = structure
      if structure === selectedSource { source.selectItem(at: i) }
    }
    if old !== selectedSource { cut = nil }
    updateCut()
  }

  @objc private func selectSource()
  {
    selectedSource = source.selectedItem?.representedObject as? Structure
    cut = nil
    updateCut()
  }

  @objc private func done() { tabs?.renderer?.closeBuilder() }

  func controlTextDidChange(_ notification: Notification)
  {
    if let field = notification.object as? NSTextField, field === h || field === k || field === l { updateCut() }
    else { changed() }
  }

  private func invalidate()
  {
    pending?.cancel()
    pending = nil
    geometry = nil
    create.isEnabled = false
    summary.stringValue = ""
    model.chain = nil
  }

  private func showError(_ message: String)
  {
    status.textColor = .systemRed
    status.stringValue = message
  }

  private func updateCut()
  {
    do
    {
      guard let selectedSource else { throw SlabRecipe.Invalid("Select a periodic crystal.") }
      guard let h = Int(h.stringValue), let k = Int(k.stringValue), let l = Int(l.stringValue) else
      { throw SlabRecipe.Invalid("Enter three integer Miller indices.") }
      let snapshot = try SlabSource(selectedSource)
      let next = try SlabCut(source: snapshot, indices: SIMD3(h,k,l))
      if cut?.source != snapshot || cut?.indices != next.indices
      {
        termination.removeAllItems()
        termination.addItems(withTitles: next.layers.indices.map(next.terminationLabel))
        termination.isEnabled = next.layers.count > 1
      }
      cut = next
      changed()
    }
    catch
    {
      invalidate()
      cut = nil
      termination.removeAllItems()
      termination.isEnabled = false
      showError(error.localizedDescription)
    }
  }

  @objc private func changed()
  {
    invalidate()
    let byCount = size.indexOfSelectedItem == 0
    size.item(at: 0)?.title = symmetric.state == .on ? "Minimum layers" : "Atomic layers"
    layers.isHidden = !byCount
    thicknessRow.isHidden = byCount
    vacuumRow.isHidden = periodic.state == .off
    create.title = periodic.state == .on ? "New Slab" : "New Cluster"
    guard let cut else { return }
    let recipe = SlabRecipe(termination: termination.indexOfSelectedItem,
      size: byCount ? .layers(Int(layers.stringValue) ?? 0) : .thickness(thickness.builderNumber ?? 0),
      repeats: SIMD2(Int(u.stringValue) ?? 0, Int(v.stringValue) ?? 0),
      vacuum: vacuum.builderNumber ?? 0, periodic: periodic.state == .on,
      symmetric: symmetric.state == .on, frozen: Int(frozen.stringValue) ?? -1)
    status.stringValue = "Building the preview…"
    status.textColor = .secondaryLabelColor
    pending = Task.detached(priority: .userInitiated) { [weak self, cut, recipe] in
      let result = Result { try cut.geometry(recipe) }
      await self?.display(result, cut: cut)
    }
  }

  private func display(_ result: Result<SlabGeometry, Error>, cut: SlabCut)
  {
    guard !Task.isCancelled, let selectedSource else { return }
    switch result
    {
    case .failure(let error): showError(error.localizedDescription)
    case .success(let slab):
      let parents = selectedSource.atomTreeController.flattenedLeafNodes().map(\.representedObject)
      guard slab.source.sites.allSatisfy({ parents.indices.contains($0.parent) }) else { updateCut(); return }
      let tilt = simd_quatd(angle: -1.55, axis: SIMD3<Double>(1,0,0)) *
        simd_quatd(angle: 0.28, axis: SIMD3<Double>(0,0,1))
      let fixed = Set(slab.atoms.indices.filter { slab.atoms[$0].layer < slab.frozen })
      let colors = slab.atoms.map { site -> NSColor in
        let atom = parents[slab.source.sites[site.source].parent]
        return atom.colorOverride ?? atom.color
      }
      model.chain = ChainPreviewView.Model(positions: slab.atoms.map { tilt.act($0.position) },
        atoms: slab.atoms.map { (slab.source.sites[$0.source].element, false) }, bonds: [],
        highlighted: fixed, showHydrogen: true, depthCue: true,
        cell: slab.cell.map { double3x3(tilt) * $0.unitCell }, colors: colors)
      geometry = slab
      let count = slab.layerCount == 1 ? "1 layer" : "\(slab.layerCount) layers"
      let sites = slab.atoms.count == 1 ? "1 atom" : "\(slab.atoms.count) atoms"
      summary.stringValue = String(format: "%@  ·  %@  ·  %.3f Å  ·  %@", cut.title, count, slab.thickness, sites)
      let info = fixed.isEmpty ? "Drag to rotate." : "Fixed atoms are outlined."
      let charge = slab.netCharge
      let charged = abs(charge) > 1e-4
      let note = charged ? String(format: "Net charge %+.4g e. ", charge) : ""
      status.stringValue = String(format: "%@Plane spacing %.3f Å. %@", note, cut.spacing, info)
      status.textColor = charged ? .systemOrange : .secondaryLabelColor
      create.isEnabled = true
    }
  }

  @objc private func build()
  {
    guard let tabs, let renderer = tabs.renderer, renderer.canOpenBuilder,
          renderer.windowController?.isPlayingMovie != true,
          let document = renderer.windowController?.currentDocument, let selectedSource, let geometry else { return }
    do
    {
      let slab = try geometry.structure(from: selectedSource, document: document)
      lastInsertion = slab
      guard tabs.insertStructure(slab) else { throw SlabRecipe.Invalid("Open the structure list to add a slab.") }
      renderer.reloadSequenceStrip()
    }
    catch
    {
      updateCut()
      showError(error.localizedDescription)
    }
  }
}
