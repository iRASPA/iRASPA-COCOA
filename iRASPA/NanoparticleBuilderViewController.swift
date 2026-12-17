import Cocoa
import simd
import iRASPAKit

final class NanoparticleBuilderViewController: CrystalCutBuilderViewController, NSTextFieldDelegate, NSTextViewDelegate
{
  private let shape = NSPopUpButton()
  private let sizeLabel = NSTextField(labelWithString: "")
  private let x = field("Size X", "20")
  private let y = field("Size Y", "16")
  private let z = field("Size Z", "12")
  private let inradius = field("Wulff inradius", "10")
  private let center = ["Center x", "Center y", "Center z"].map { field($0, "0.5") }
  private let editor = NSTextView.scrollableTextView()
  private var facets: NSTextView { editor.documentView as! NSTextView }
  private let facetLabel = NSTextField(labelWithString: "")
  private let symmetry = NSButton(checkboxWithTitle: "Crystal symmetry", target: nil, action: nil)
  private let opposite = NSButton(checkboxWithTitle: "Opposite faces", target: nil, action: nil)
  private let cutoff = field("Neighbor cutoff", "3.2")
  private let minimum = field("Minimum neighbors", "0")
  private let periodic = NSButton(checkboxWithTitle: "Periodic box", target: nil, action: nil)
  private let gap = field("Vacuum gap", "10")
  private let coloring = NSPopUpButton()
  private let summary = NSTextField(labelWithString: "")
  private let counts = NSTextField(labelWithString: "")
  private let status = NSTextField(wrappingLabelWithString: "")
  private let model = ChainPreviewView()
  private lazy var create = NSButton(title: "Extract Particle", target: self, action: #selector(build))
  private lazy var dimensionY = row(label("×"), y)
  private lazy var dimensionZ = row(label("×"), z)
  private lazy var dimensions = row(sizeLabel, x, inradius, dimensionY, dimensionZ, label("Å"))
  private lazy var vacuum = row(label("Gap"), gap, label("Å"))
  private lazy var facetRow = row(editor, facetOptions())
  private var snapshot: CrystalCutSource?
  private var geometry: NanoparticleGeometry?
  private var pending: Task<Void, Never>?
  private var selectedShape: NanoparticleRecipe.Shape { NanoparticleRecipe.Shape.allCases[shape.indexOfSelectedItem] }
  private var distances = "1 0 0  10\n0 1 0  10\n0 0 1  10\n1 1 1  12"
  private static let exampleEnergies = "1 0 0  1.0\n0 1 0  1.0\n0 0 1  1.0\n1 1 1  0.9"
  private var energies = NanoparticleBuilderViewController.exampleEnergies

  private func facetOptions() -> NSStackView
  {
    let options = row(facetLabel, symmetry, opposite)
    options.orientation = .vertical
    options.alignment = .leading
    options.spacing = 4
    return options
  }

  override func viewDidLoad()
  {
    super.viewDidLoad()
    source.widthAnchor.constraint(lessThanOrEqualToConstant: 385).isActive = true
    source.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    shape.setAccessibilityLabel("Particle shape")
    shape.addItems(withTitles: NanoparticleRecipe.Shape.allCases.map(\.rawValue))
    shape.target = self
    shape.action = #selector(changeShape)
    coloring.setAccessibilityLabel("Preview colors")
    coloring.addItems(withTitles: ["Surface", "Coordination", "Elements"])
    coloring.target = self
    coloring.action = #selector(updatePreview)
    for field in [x, y, z, inradius, cutoff, minimum, gap] + center { field.delegate = self }
    symmetry.state = .on
    opposite.state = .on
    for button in [symmetry, opposite, periodic]
    {
      button.target = self
      button.action = #selector(changed)
    }
    symmetry.toolTip = "Expand Miller indices with the source crystal’s point operations."
    opposite.toolTip = "Include the negative of each normal with the same value."
    minimum.toolTip = "Repeatedly remove atoms with fewer neighbors than this minimum. Zero keeps all atoms."
    cutoff.toolTip = "Count atoms within this distance in the particle and in the uncut crystal."
    gap.toolTip = "Minimum separation between periodic images along each Cartesian axis."
    editor.borderType = .bezelBorder
    editor.widthAnchor.constraint(equalToConstant: 210).isActive = true
    editor.heightAnchor.constraint(equalToConstant: 79).isActive = true
    facets.setAccessibilityLabel("Facet indices and values")
    facets.isRichText = false
    facets.isAutomaticDashSubstitutionEnabled = false
    facets.isAutomaticSpellingCorrectionEnabled = false
    facets.isContinuousSpellCheckingEnabled = false
    facets.allowsUndo = true
    facets.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
    facets.textContainerInset = NSSize(width: 4, height: 4)
    facets.delegate = self
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    let header = row(heading, NSView(), NSButton(title: "Done", target: self, action: #selector(done)))
    let settings = row(label("Shape"), shape, dimensions)
    let origin = row(label("Fractional center"), label("x"), center[0], label("y"), center[1], label("z"), center[2])
    let neighbors = row(label("Neighbor cutoff"), cutoff, label("Å"), label("Minimum neighbors"), minimum)
    let options = row(periodic, vacuum, label("Color"), coloring)
    let actions = row(summary, NSView(), create)
    summary.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
    counts.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    counts.lineBreakMode = .byTruncatingTail
    for field in [summary, counts, status] { field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
    for child in [header, row(label("Source"), source), settings, origin, facetRow, neighbors,
                  options, actions, counts, status] { stack.addArrangedSubview(child) }
    model.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(model)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
      stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
      header.widthAnchor.constraint(equalTo: stack.widthAnchor),
      actions.widthAnchor.constraint(equalTo: stack.widthAnchor),
      counts.widthAnchor.constraint(equalTo: stack.widthAnchor),
      status.widthAnchor.constraint(equalTo: stack.widthAnchor),
      model.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
      model.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
      model.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 8),
      model.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12)
    ])
    changeShape()
  }

  override func deactivate()
  {
    invalidate()
    snapshot = nil
    super.deactivate()
  }

  override func updateSource(reset: Bool)
  {
    do
    {
      guard let selectedSource else { throw CrystalCutSource.Invalid("Select a periodic crystal.") }
      snapshot = try CrystalCutSource(selectedSource)
      changed()
    }
    catch
    {
      snapshot = nil
      invalidate()
      showError(error.localizedDescription)
    }
  }

  @objc private func changeShape()
  {
    let type = selectedShape
    facetRow.isHidden = !type.hasFacets
    dimensions.isHidden = type == .faceted
    inradius.isHidden = type != .wulff
    x.isHidden = type == .wulff
    dimensionY.isHidden = type != .ellipsoid
    dimensionZ.isHidden = type != .ellipsoid && type != .cylinder
    switch type
    {
    case .sphere: sizeLabel.stringValue = "Diameter"
    case .cube: sizeLabel.stringValue = "Edge"
    case .ellipsoid: sizeLabel.stringValue = "X × Y × Z"
    case .cylinder: sizeLabel.stringValue = "Diameter × height (Z)"
    case .faceted, .wulff:
      sizeLabel.stringValue = "Inradius"
      let wulff = type == .wulff
      facets.string = wulff ? energies : distances
      facets.toolTip = wulff ? "Enter one h k l γ row per facet. Distances scale with γ." :
        "One h k l row per facet, followed by its distance from the center in Å."
    }
    changed()
  }

  func controlTextDidChange(_ notification: Notification) { changed() }

  func textDidChange(_ notification: Notification)
  {
    if selectedShape == .wulff { energies = facets.string }
    else if selectedShape == .faceted { distances = facets.string }
    changed()
  }

  private func invalidate()
  {
    pending?.cancel()
    pending = nil
    geometry = nil
    model.chain = nil
    create.isEnabled = false
    summary.stringValue = ""
    counts.stringValue = ""
    counts.toolTip = nil
  }

  private func showError(_ message: String)
  {
    status.stringValue = message
    status.textColor = .systemRed
  }

  @objc private func changed()
  {
    invalidate()
    vacuum.isHidden = periodic.state == .off
    if selectedShape == .wulff
    {
      facetLabel.stringValue = energies == Self.exampleEnergies ? "h k l  γ (example energies)" : "h k l  γ (relative energy)"
    }
    else { facetLabel.stringValue = "h k l  distance (Å)" }
    guard let snapshot else { return }
    let size = selectedShape == .wulff ? inradius : x
    let recipe = NanoparticleRecipe(shape: selectedShape,
      center: SIMD3(center[0].builderNumber ?? -1, center[1].builderNumber ?? -1, center[2].builderNumber ?? -1),
      dimensions: SIMD3(size.builderNumber ?? 0, y.builderNumber ?? 0, z.builderNumber ?? 0),
      facets: facets.string, useSymmetry: symmetry.state == .on, oppositeFaces: opposite.state == .on,
      cutoff: cutoff.builderNumber ?? 0, minimumCoordination: Int(minimum.stringValue) ?? -1,
      periodic: periodic.state == .on, gap: gap.builderNumber ?? 0)
    status.textColor = .secondaryLabelColor
    status.stringValue = "Building the preview…"
    pending = Task.detached(priority: .userInitiated) { [weak self, recipe, snapshot] in
      let result = Result { try recipe.geometry(in: snapshot) }
      await self?.display(result)
    }
  }

  private func display(_ result: Result<NanoparticleGeometry, Error>)
  {
    guard !Task.isCancelled else { return }
    switch result
    {
    case .failure(let error): showError(error.localizedDescription)
    case .success(let particle):
      geometry = particle
      let faces = particle.faces.isEmpty ? "" : " · \(particle.faces.count) faces"
      summary.stringValue = "\(particle.atoms.count) atoms · \(particle.surfaceCount) surface" + faces
      let bins = particle.histogram.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }
      counts.stringValue = "Coordination   " + bins.joined(separator: "  ·  ")
      counts.toolTip = counts.stringValue
      updatePreview()
      create.isEnabled = true
    }
  }

  @objc private func updatePreview()
  {
    guard let geometry, let selectedSource else { return }
    let parents = selectedSource.atomTreeController.flattenedLeafNodes().map(\.representedObject)
    guard geometry.source.sites.allSatisfy({ parents.indices.contains($0.parent) }) else
    { updateSource(reset: true); return }
    let low = geometry.histogram.keys.min() ?? 0, high = geometry.histogram.keys.max() ?? 0
    var colors: [NSColor] = []
    let legend: String
    switch coloring.indexOfSelectedItem
    {
    case 1:
      colors = geometry.atoms.map {
        let t = Double($0.coordination - low) / Double(max(1, high - low))
        return NSColor.systemOrange.blended(withFraction: t, of: .systemBlue) ?? .systemBlue
      }
      legend = "Orange to blue shows low to high coordination."
    case 2:
      colors = geometry.atoms.map {
        let atom = parents[geometry.source.sites[$0.source].parent]
        return atom.colorOverride ?? atom.color
      }
      legend = "Element colors. Drag to rotate."
    default:
      colors = geometry.atoms.map {
        switch $0.environment
        {
        case .surface: return .systemOrange
        case .interior: return .systemBlue
        case .unclassified: return .systemGray
        }
      }
      legend = "Orange surface · Blue interior. Drag to rotate."
    }
    let turn = simd_quatd(angle: -0.46, axis: SIMD3<Double>(0,1,0))
    model.chain = ChainPreviewView.Model(positions: geometry.atoms.map { turn.act($0.position) },
      atoms: geometry.atoms.map { (geometry.source.sites[$0.source].element, false) }, bonds: [],
      showHydrogen: true, depthCue: true, cell: geometry.cell.map { double3x3(turn) * $0.unitCell },
      colors: colors, faces: geometry.faces.map { $0.map { turn.act($0) } })
    let removed = geometry.removed == 0 ? "" : "\(geometry.removed) removed. "
    let unknown = geometry.atoms.filter { $0.environment == .unclassified }.count
    status.textColor = unknown > 0 ? .systemOrange : .secondaryLabelColor
    status.stringValue = unknown > 0 ? "\(unknown) atoms lack bulk neighbors. Increase the cutoff to classify them." : removed + legend
  }

  @objc private func build()
  {
    guard let tabs, let renderer = tabs.renderer, renderer.canOpenBuilder,
          renderer.windowController?.isPlayingMovie != true,
          let document = renderer.windowController?.currentDocument, let selectedSource, let geometry else { return }
    do
    {
      let particle = try geometry.structure(from: selectedSource, document: document)
      BuilderHistory.record("Particle from \(selectedSource.displayName)\n\(particle.displayName)\n\(summary.stringValue)\nNeighbor cutoff \(cutoff.stringValue) Å · Minimum \(minimum.stringValue)", on: particle)
      guard tabs.insertDerivedStructure(particle) else
      { throw CrystalCutSource.Invalid("Open the structure list to add a particle.") }
      renderer.reloadSequenceStrip()
    }
    catch
    {
      updateSource(reset: true)
      showError(error.localizedDescription)
    }
  }
}
