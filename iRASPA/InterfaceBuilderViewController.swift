import Cocoa
import simd
import iRASPAKit

final class InterfaceBuilderViewController: CrystalCutBuilderViewController, NSTextFieldDelegate
{
  private typealias Invalid = CrystalCutSource.Invalid
  @MainActor private final class Surface
  {
    let indices: [NSTextField]
    let layers: NSTextField
    let termination = NSPopUpButton()
    var cut: SlabCut?

    init(_ name: String, count: String)
    {
      indices = ["h","k","l"].map { CrystalCutBuilderViewController.field("\(name) \($0)", $0 == "l" ? "1" : "0") }
      layers = CrystalCutBuilderViewController.field("\(name) layers", count)
      termination.setAccessibilityLabel("\(name) contact plane")
      termination.toolTip = "Contact plane number, elements and height in a single bulk repeat."
    }

    func update(_ structure: Structure?) throws
    {
      do
      {
        guard let structure else { throw Invalid("Select a periodic crystal for each surface.") }
        let hkl = indices.compactMap { Int($0.stringValue) }
        guard hkl.count == 3 else { throw Invalid("Each surface needs three integer Miller indices.") }
        let next = try SlabCut(source: CrystalCutSource(structure), indices: SIMD3(hkl[0],hkl[1],hkl[2]))
        if cut?.source != next.source || cut?.indices != next.indices
        {
          termination.removeAllItems()
          termination.addItems(withTitles: next.layers.indices.map(next.terminationLabel))
          termination.isEnabled = next.layers.count > 1
        }
        cut = next
      }
      catch
      {
        cut = nil
        termination.removeAllItems()
        termination.isEnabled = false
        throw error
      }
    }
  }

  private let substrate = Surface("Substrate", count: "4")
  private let film = Surface("Film", count: "3")
  private let second = NSPopUpButton()
  private var selectedFilm: Structure? { second.selectedItem?.representedObject as? Structure }
  private let maxCells = field("Maximum surface cells", "25")
  private let mismatch = field("Maximum mismatch", "5")
  private let strain = field("Maximum strain", "5")
  private let twist = field("Film twist", "0")
  private let tolerance = field("Twist tolerance", "0.5")
  private let constraint = NSPopUpButton()
  private let u = field("Film shift u", "0")
  private let v = field("Film shift v", "0")
  private let gap = field("Interface gap", "2.5")
  private let pairs = field("Layer pairs", "1")
  private let mode = NSPopUpButton()
  private let tile = NSButton(checkboxWithTitle: "3 × 3 preview", target: nil, action: nil)
  private let vacuum = field("Vacuum", "15")
  private lazy var vacuumRow = row(label("Vacuum"), vacuum, label("Å"))
  private let cutoff = field("Overlap cutoff", "1")
  private let remove = NSButton(checkboxWithTitle: "Remove overlapping film atoms", target: nil, action: nil)
  private let summary = NSTextField(labelWithString: "")
  private let metrics = NSTextField(labelWithString: "")
  private let status = NSTextField(wrappingLabelWithString: "")
  private let model = ChainPreviewView()
  private lazy var create = NSButton(title: "Combine as Interface", target: self, action: #selector(build))
  private var geometry: InterfaceGeometry?
  private lazy var compare = NSButton(title: "Matches…", target: self, action: #selector(compareMatches))
  private var panel: NSPopover?
  private var chosen: InterfaceMatch?
  private var currentRecipe: InterfaceRecipe?
  private var pending: Task<Void, Never>?

  override func viewDidLoad()
  {
    super.viewDidLoad()
    source.setAccessibilityLabel("Substrate crystal")
    second.setAccessibilityLabel("Film crystal")
    second.target = self
    second.action = #selector(updateCuts)
    mode.addItems(withTitles: ["Epitaxial film", "Periodic stack"])
    mode.setAccessibilityLabel("Stack boundary")
    tile.target = self
    tile.action = #selector(updatePreview)
    tile.toolTip = "Show neighboring surface cells for stacks of up to 2,000 atoms. Only the central cell is saved."
    constraint.addItems(withTitles: ["Fixed substrate", "Shared strain", "Fixed film"])
    constraint.setAccessibilityLabel("In-plane strain")
    for menu in [source, second, substrate.termination, film.termination] as [NSControl]
    {
      menu.widthAnchor.constraint(equalToConstant: 205).isActive = true
      menu.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    for control in [substrate.termination, film.termination, constraint, mode, remove] as [NSControl]
    {
      control.target = self
      control.action = #selector(changed)
    }
    let inputs = [substrate.layers, film.layers, maxCells, mismatch, strain, twist, tolerance, u, v, gap, pairs, vacuum, cutoff]
    for field in inputs + substrate.indices + film.indices { field.delegate = self }
    maxCells.toolTip = "Maximum surface cells per material. Search the smallest substrate area first."
    mismatch.toolTip = "Maximum principal stretch deviation to match the unstrained film to the substrate."
    strain.toolTip = "Maximum absolute in-plane principal strain on either material after matching."
    constraint.toolTip = "Shared strain uses the mean of the aligned cell vectors. Layer heights are unchanged."
    twist.toolTip = "Counterclockwise rotation of the film about +Z relative to the oriented slab frames."
    tolerance.toolTip = "Maximum allowed difference from the requested twist in degrees."
    u.toolTip = "Fraction of the first matched cell vector. Fractions such as 1/3 are accepted."
    v.toolTip = "Fraction of the second matched cell vector."
    gap.toolTip = "Separation between outermost atomic planes at each substrate–film contact."
    cutoff.toolTip = "Flag film atoms closer than this distance to a substrate atom, including periodic images."
    pairs.toolTip = "Repeat the substrate and film together along the surface normal."
    vacuum.toolTip = "Separation between the outer surfaces of adjacent periodic images."
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 5
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    let header = row(heading, NSView(), NSButton(title: "Done", target: self, action: #selector(done)))
    stack.addArrangedSubview(header)
    for (surface, menu, name, face) in [(substrate,source as NSControl,"Substrate","Top"), (film,second,"Film","Bottom")]
    {
      let title = label(name)
      title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
      title.textColor = surface === substrate ? .systemBlue : .systemPurple
      title.widthAnchor.constraint(equalToConstant: 76).isActive = true
      stack.addArrangedSubview(row(title, menu, label("Layers"), surface.layers))
      let hkl = surface.indices
      stack.addArrangedSubview(row(label("h k l"), hkl[0], hkl[1], hkl[2], label(face), surface.termination))
    }
    let limits = row(label("Max cells"), maxCells, label("Mismatch %"), mismatch, label("Strain %"), strain)
    let rotation = row(label("Twist"), twist, label("±"), tolerance, label("°"), constraint)
    let offset = row(label("Shift u"), u, label("v"), v, label("Gap"), gap, label("Å"), label("Pairs"), pairs)
    let boundary = row(mode, vacuumRow, tile)
    let clashes = row(label("Overlap cutoff"), cutoff, label("Å"), remove)
    let actions = row(summary, NSView(), compare, create)
    summary.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
    metrics.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    for field in [summary, metrics, status] { field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
    for field in [summary, metrics] { field.lineBreakMode = .byTruncatingTail }
    for child in [limits, rotation, offset, boundary, clashes, actions, metrics, status] { stack.addArrangedSubview(child) }
    model.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(model)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
      stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
      header.widthAnchor.constraint(equalTo: stack.widthAnchor),
      actions.widthAnchor.constraint(equalTo: stack.widthAnchor),
      metrics.widthAnchor.constraint(equalTo: stack.widthAnchor),
      status.widthAnchor.constraint(equalTo: stack.widthAnchor),
      model.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
      model.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
      model.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 6),
      model.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10)
    ])
    invalidate()
  }

  override func deactivate()
  {
    invalidate()
    second.removeAllItems()
    substrate.cut = nil
    film.cut = nil
    super.deactivate()
  }

  override func updateSource(reset: Bool)
  {
    // A single crystal may supply both orientations for a twist boundary.
    let old = selectedFilm
    second.removeAllItems()
    let candidates = tabs?.inputs.filter { supports($0) } ?? []
    for (index, structure) in candidates.enumerated()
    {
      second.addItem(withTitle: "\(index + 1)  \(structure.displayName)")
      second.lastItem?.representedObject = structure
    }
    let previous = second.itemArray.first { $0.representedObject as? Structure === old }
    let other = second.itemArray.first { $0.representedObject as? Structure !== selectedSource }
    second.select(previous ?? other ?? second.itemArray.first)
    updateCuts()
  }

  func controlTextDidChange(_ notification: Notification)
  {
    if let field = notification.object as? NSTextField, (substrate.indices + film.indices).contains(field)
    { updateCuts() }
    else
    {
      if let field = notification.object as? NSTextField, [maxCells, mismatch, strain, twist, tolerance].contains(field)
      { chosen = nil }
      changed()
    }
  }

  @objc private func updateCuts()
  {
    chosen = nil
    do
    {
      try substrate.update(selectedSource)
      try film.update(selectedFilm)
      changed()
    }
    catch
    {
      invalidate()
      showError(error.localizedDescription)
    }
  }

  private func invalidate()
  {
    panel?.close()
    currentRecipe = nil
    compare.isEnabled = false
    pending?.cancel()
    pending = nil
    geometry = nil
    model.chain = nil
    tile.isEnabled = false
    create.isEnabled = false
    summary.stringValue = ""
    summary.toolTip = nil
    metrics.stringValue = ""
  }

  private func showError(_ message: String)
  {
    status.textColor = .systemRed
    status.stringValue = message
  }

  @objc private func changed()
  {
    invalidate()
    vacuumRow.isHidden = mode.indexOfSelectedItem != 0
    guard let lower = substrate.cut, let upper = film.cut else { return }
    let search = InterfaceMatch.Search(maxCells: Int(maxCells.stringValue) ?? 0,
      angle: twist.builderNumber ?? .nan, tolerance: tolerance.builderNumber ?? .nan,
      mismatch: (mismatch.builderNumber ?? .nan) / 100, strain: (strain.builderNumber ?? .nan) / 100,
      constraint: InterfaceMatch.Search.Constraint(rawValue: constraint.indexOfSelectedItem) ?? .fixedSubstrate)
    let recipe = InterfaceRecipe(search: search, substrateTop: substrate.termination.indexOfSelectedItem,
      filmBottom: film.termination.indexOfSelectedItem, substrateLayers: Int(substrate.layers.stringValue) ?? 0,
      filmLayers: Int(film.layers.stringValue) ?? 0, shift: SIMD2(u.builderNumber ?? .nan, v.builderNumber ?? .nan),
      gap: gap.builderNumber ?? .nan, repeats: Int(pairs.stringValue) ?? 0,
      vacuum: vacuumRow.isHidden ? nil : (vacuum.builderNumber ?? .nan),
      cutoff: cutoff.builderNumber ?? .nan, removeOverlaps: remove.state == .on)
    if chosen != nil, recipe.search.constraint != lastConstraint { self.chosen = nil }
    lastConstraint = recipe.search.constraint
    let choice = chosen
    currentRecipe = recipe
    status.textColor = .secondaryLabelColor
    status.stringValue = "Matching surface cells…"
    pending = Task.detached(priority: .userInitiated) { [weak self, recipe, lower, upper] in
      let result = Result { try recipe.geometry(substrate: lower, film: upper, chosen: choice) }
      await self?.display(result)
    }
  }

  private var lastConstraint = InterfaceMatch.Search.Constraint.fixedSubstrate

  @objc private func compareMatches()
  {
    guard let recipe = currentRecipe, let lower = substrate.cut, let upper = film.cut else { return }
    compare.isEnabled = false
    pending = Task.detached(priority: .userInitiated) { [weak self] in
      let result = Result { try recipe.candidates(substrate: lower, film: upper) }
      await self?.presentMatches(result)
    }
  }

  private func presentMatches(_ result: Result<[InterfaceCandidate], Error>)
  {
    guard !Task.isCancelled else { return }
    compare.isEnabled = true
    switch result
    {
    case .failure(let error): showError(error.localizedDescription)
    case .success(let candidates):
      guard !candidates.isEmpty else { showError("No matching stack within 12,000 atoms."); return }
      let plot = InterfaceMatchPlot(candidates: candidates, selected: geometry?.match)
      plot.choose = { [weak self] match in
        self?.chosen = match
        self?.changed()
      }
      let controller = NSViewController()
      controller.view = plot
      let popover = NSPopover()
      popover.behavior = .transient
      popover.contentViewController = controller
      popover.show(relativeTo: compare.bounds, of: compare, preferredEdge: .minY)
      panel = popover
    }
  }

  @objc private func updatePreview()
  {
    guard let stack = geometry else { return }
    let tilt = simd_quatd(angle: -1.55, axis: SIMD3<Double>(1,0,0)) *
      simd_quatd(angle: 0.28, axis: SIMD3<Double>(0,0,1))
    let cell = stack.cell.unitCell
    var positions: [SIMD3<Double>] = []
    var elements: [(Int,Bool)] = []
    var colors: [NSColor] = []
    var clashes = Set<Int>()
    let radius = tile.state == .on ? 1 : 0
    for i in -radius...radius
    {
      for j in -radius...radius
      {
        let shift = cell[0] * Double(i) + cell[1] * Double(j)
        for (index, atom) in stack.atoms.enumerated()
        {
          if stack.overlaps.contains(index) { clashes.insert(positions.count) }
          positions.append(tilt.act(atom.position + shift))
          let source = atom.isFilm ? stack.film : stack.substrate
          elements.append((source.sites[atom.source].element, false))
          colors.append(atom.isFilm ? .systemPurple : .systemBlue)
        }
      }
    }
    model.chain = ChainPreviewView.Model(positions: positions, atoms: elements, bonds: [], clashes: clashes,
      showHydrogen: true, depthCue: true, cell: double3x3(tilt) * cell, colors: colors)
  }

  private func display(_ result: Result<InterfaceGeometry, Error>)
  {
    guard !Task.isCancelled else { return }
    compare.isEnabled = true
    switch result
    {
    case .failure(let error): showError(error.localizedDescription)
    case .success(let stack):
      geometry = stack
      tile.isEnabled = stack.atoms.count <= 2000
      if !tile.isEnabled { tile.state = .off }
      updatePreview()
      let match = stack.match
      let a = Int(match.substrate.determinant.rounded()), b = Int(match.film.determinant.rounded())
      summary.stringValue = String(format: "%d atoms  ·  %d / %d cells  ·  %.3f°", stack.atoms.count, a, b, match.angle)
      func columns(_ m: simd_double2x2) -> String
      {
        String(format: "(%.0f, %.0f)  (%.0f, %.0f)", m[0].x, m[0].y, m[1].x, m[1].y)
      }
      summary.toolTip = "Substrate \(columns(match.substrate))\nFilm \(columns(match.film))"
      metrics.stringValue = String(format: "Mismatch %.3f%%   ·   Strain   substrate %.3f%%   film %.3f%%",
        100 * match.mismatch, 100 * match.substrateStrain, 100 * match.filmStrain)
      create.isEnabled = stack.overlaps.isEmpty
      if stack.overlaps.isEmpty
      {
        status.textColor = .secondaryLabelColor
        let removed = stack.removed > 0 ? "\(stack.removed) film atoms removed. " : ""
        status.stringValue = removed + "Blue substrate · Purple film. Drag to rotate."
      }
      else
      {
        status.textColor = .systemOrange
        status.stringValue = "\(stack.overlaps.count) film sites overlap. Adjust gap or shift, or enable removal."
      }
    }
  }

  @objc private func build()
  {
    guard let tabs, let renderer = tabs.renderer, renderer.canOpenBuilder,
          renderer.windowController?.isPlayingMovie != true,
          let document = renderer.windowController?.currentDocument, let selectedSource, let selectedFilm,
          let geometry else { return }
    do
    {
      let stack = try geometry.structure(substrate: selectedSource, film: selectedFilm, document: document)
      let inputs = "\(selectedSource.displayName) + \(selectedFilm.displayName)"
      let settings = "Gap \(gap.stringValue) Å · Shift \(u.stringValue), \(v.stringValue) · \(pairs.stringValue) pairs"
      BuilderHistory.record("\(inputs)\n\(summary.stringValue)\n\(metrics.stringValue)\n\(settings)\n\(summary.toolTip ?? "")", on: stack)
      guard tabs.insertDerivedStructure(stack) else { throw Invalid("Open the structure list to add an interface.") }
      renderer.reloadSequenceStrip()
    }
    catch
    {
      updateCuts()
      showError(error.localizedDescription)
    }
  }
}
