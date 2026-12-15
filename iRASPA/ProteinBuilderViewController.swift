import Cocoa
import iRASPAKit
import SymmetryKit

/// The editable chain is a draft. Only New Protein changes the document.
final class ProteinBuilderViewController: NSViewController, StructureBuilder, NSTextViewDelegate, NSTextFieldDelegate
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private let picker = NSPopUpButton()
  private let format = NSPopUpButton()
  private let editor = NSTextView.scrollableTextView()
  private var sequence: NSTextView { editor.documentView as! NSTextView }
  private let shape = NSPopUpButton()
  private lazy var shuffle = NSButton(title: "Reseed", target: self, action: #selector(reseed))
  private let position = NSPopUpButton()
  private let residue = NSPopUpButton()
  private let rotamer = NSPopUpButton()
  private let aminoEnd = NSPopUpButton()
  private let carboxylEnd = NSPopUpButton()
  private let phi = field("φ")
  private let psi = field("ψ")
  private let omega = field("ω")
  private lazy var applyAll = NSButton(title: "Apply to All", target: self, action: #selector(applyAngles))
  private lazy var reset = NSButton(title: "Reset", target: self, action: #selector(resetAngles))
  private let model = ChainPreviewView()
  private let summary = NSTextField(labelWithString: "")
  private let status = NSTextField(wrappingLabelWithString: "")
  private lazy var create = NSButton(title: "New Protein", target: self, action: #selector(build))
  private var recipe = ProteinRecipe(residues: [])
  private var inputFormat = ProteinRecipe.Format.letters
  private var fastaHeader = ""
  private var index = 0
  private var chain: ProteinGeometry?
  private var pending: Task<Void, Never>?
  let preview = BuilderPreview(frame: .zero)
  let isPlacing = false

  func supports(_ structure: Structure) -> Bool
  {
    structure.proteinRibbon != nil || RenderTabViewController.builderCanEdit(structure)
  }

  func prefers(_ structure: Structure) -> Bool { structure.proteinRibbon != nil }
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
    updateSequence()
  }

  func deactivate()
  {
    pending?.cancel()
    tabs = nil
  }

  func refresh() { tabs?.configure(picker) }

  private static func field(_ label: String) -> NSTextField
  {
    let field = NSTextField(string: "")
    field.placeholderString = label
    field.setAccessibilityLabel(label)
    field.widthAnchor.constraint(equalToConstant: 54).isActive = true
    return field
  }

  override func viewDidLoad()
  {
    super.viewDidLoad()
    func row(_ views: NSView...) -> NSStackView { NSStackView(views: views) }
    func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }
    func menu(_ popup: NSPopUpButton, _ name: String, _ items: [String], _ action: Selector)
    {
      popup.setAccessibilityLabel(name)
      popup.addItems(withTitles: items)
      popup.target = self
      popup.action = action
    }

    picker.setAccessibilityLabel("Builder")
    menu(format, "Sequence format", ProteinRecipe.Format.allCases.map(\.rawValue), #selector(changeFormat))
    menu(shape, "Backbone preset", ProteinRecipe.Shape.allCases.map(\.rawValue), #selector(changeShape))
    menu(position, "Sequence position", [], #selector(selectPosition))
    menu(residue, "Amino acid", ProteinRecipe.codes, #selector(mutate))
    menu(rotamer, "Side-chain χ₁", ["−60°", "180°", "+60°"], #selector(changeRotamer))
    menu(aminoEnd, "N-terminus", ProteinRecipe.AminoEnd.allCases.map(\.rawValue), #selector(changeEnds))
    menu(carboxylEnd, "C-terminus", ProteinRecipe.CarboxylEnd.allCases.map(\.rawValue), #selector(changeEnds))
    for field in [phi, psi, omega] { field.delegate = self }
    phi.toolTip = "Rotation about N–CA in degrees. The first φ requires an acetyl cap."
    psi.toolTip = "Rotation about CA–C in degrees."
    omega.toolTip = "Rotation about the peptide bond to the next residue in degrees."
    shape.toolTip = "Choose a starting conformation for the whole chain. This resets individual backbone angles."
    reset.toolTip = "Restore the preset angles for the selected residue."
    applyAll.toolTip = "Set φ, ψ and ω for every residue to the displayed values in degrees."
    rotamer.toolTip = "Rotate the first side-chain bond. Alanine, glycine and proline are fixed."
    editor.borderType = .bezelBorder
    editor.heightAnchor.constraint(equalToConstant: 62).isActive = true
    sequence.setAccessibilityLabel("Amino acid sequence")
    sequence.isRichText = false
    sequence.isAutomaticDashSubstitutionEnabled = false
    sequence.isAutomaticSpellingCorrectionEnabled = false
    sequence.isContinuousSpellCheckingEnabled = false
    sequence.allowsUndo = true
    sequence.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
    sequence.textContainerInset = NSSize(width: 4, height: 5)
    sequence.string = "AAAAAAAAAAAA"
    sequence.delegate = self

    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 9
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    let header = row(picker, NSView(), NSButton(title: "Done", target: self, action: #selector(done)))
    let settings = row(label("Sequence"), format)
    let backbone = row(label("Backbone"), shape, shuffle)
    let site = row(label("Residue"), position, residue, label("Rotamer χ₁"), rotamer)
    let angles = row(label("φ"), phi, label("ψ"), psi, label("ω"), omega, label("°"), applyAll, reset)
    let ends = row(label("N-terminus"), aminoEnd, label("C-terminus"), carboxylEnd)
    let actions = row(summary, NSView(), create)
    summary.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
    summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    for child in [header, settings, editor, backbone, site, angles, ends, actions, status]
    { stack.addArrangedSubview(child) }
    model.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(model)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
      stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
      header.widthAnchor.constraint(equalTo: stack.widthAnchor),
      editor.widthAnchor.constraint(equalTo: stack.widthAnchor),
      actions.widthAnchor.constraint(equalTo: stack.widthAnchor),
      status.widthAnchor.constraint(equalTo: stack.widthAnchor),
      model.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
      model.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
      model.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 8),
      model.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12)
    ])
  }

  @objc private func done() { tabs?.renderer?.closeBuilder() }
  func textDidChange(_ notification: Notification) { updateSequence() }

  @objc private func changeFormat()
  {
    let newFormat = ProteinRecipe.Format.allCases[format.indexOfSelectedItem]
    guard newFormat != inputFormat else { return }
    if let codes = try? ProteinRecipe.parse(sequence.string, format: inputFormat)
    {
      if newFormat == .triplets
      {
        let header = sequence.string.trimmingCharacters(in: .whitespacesAndNewlines).prefix { !$0.isNewline }
        fastaHeader = header.first == ">" ? String(header) + "\n" : ""
        sequence.string = codes.joined(separator: " ")
      }
      else
      {
        sequence.string = fastaHeader + codes.compactMap { ProteinStripSupport.aminoAcidLetters[$0] }.joined()
      }
    }
    inputFormat = newFormat
    updateSequence()
  }

  private func updateSequence()
  {
    do
    {
      let parsed = try ProteinRecipe.parse(sequence.string, format: inputFormat)
      if parsed != recipe.residues
      {
        // Preserve edits only on unchanged positions when replacing or pasting text.
        recipe.rotamers = recipe.rotamers.filter { parsed.indices.contains($0.key) && parsed[$0.key] == recipe.residues[$0.key] }
        if parsed.count != recipe.residues.count
        {
          let prefix = zip(parsed, recipe.residues).prefix(while: { $0 == $1 }).count
          recipe.overrides = recipe.overrides.filter { $0.key < prefix }
          recipe.rotamers = recipe.rotamers.filter { $0.key < prefix }
        }
        recipe.residues = parsed
        position.removeAllItems()
        position.addItems(withTitles: (1...parsed.count).map(String.init))
        index = min(index, parsed.count - 1)
        position.selectItem(at: index)
      }
      for control in [position, residue, phi, psi, omega, reset, shape, applyAll] as [NSControl] { control.isEnabled = true }
      showPosition()
      updateGeometry()
    }
    catch
    {
      for control in [position, residue, rotamer, phi, psi, omega, reset, applyAll, shape, shuffle] as [NSControl]
      { control.isEnabled = false }
      invalidate()
      showError(error)
    }
  }

  private func showPosition()
  {
    let code = recipe.residues[index]
    residue.selectItem(withTitle: code)
    let available = ProteinRecipe.Rotamer.available(for: code)
    rotamer.isEnabled = available
    let value = recipe.rotamers[index] ?? .minus
    rotamer.selectItem(at: available ? ProteinRecipe.Rotamer.allCases.firstIndex(of: value)! : -1)
    let angles = recipe.angles(at: index)
    phi.doubleValue = angles.phi
    psi.doubleValue = angles.psi
    omega.doubleValue = angles.omega
    applyAll.isEnabled = true
    reset.isEnabled = recipe.overrides[index] != nil
    shuffle.isEnabled = recipe.shape == .coil
  }

  @objc private func selectPosition()
  {
    index = position.indexOfSelectedItem
    showPosition()
    if let chain { highlight(chain) }
    else { updateGeometry() }
  }

  @objc private func mutate()
  {
    // Replace just the selected token, preserving the FASTA header and line breaks.
    let code = ProteinRecipe.codes[residue.indexOfSelectedItem]
    guard code != recipe.residues[index] else { return }
    let text = sequence.string
    var body = text.drop(while: \.isWhitespace)
    if body.first == ">" { body = body.drop(while: { !$0.isNewline }) }
    let range: Range<String.Index>
    let replacement: String
    if inputFormat == .letters
    {
      let start = body.indices.filter { !body[$0].isWhitespace }[index]
      range = start..<text.index(after: start)
      replacement = ProteinStripSupport.aminoAcidLetters[code]!
    }
    else
    {
      let token = body.split { $0.isWhitespace || $0 == "," || $0 == "-" }[index]
      range = token.startIndex..<token.endIndex
      replacement = code
    }
    sequence.insertText(replacement, replacementRange: NSRange(range, in: text))
  }

  @objc private func changeRotamer()
  {
    recipe.rotamers[index] = ProteinRecipe.Rotamer.allCases[rotamer.indexOfSelectedItem]
    updateGeometry()
  }

  @objc private func changeShape()
  {
    recipe.shape = ProteinRecipe.Shape.allCases[shape.indexOfSelectedItem]
    recipe.overrides.removeAll()
    showPosition()
    updateGeometry()
  }

  @objc private func reseed()
  {
    recipe.seed = UInt64.random(in: 0...UInt64.max)
    changeShape()
  }

  @objc private func changeEnds()
  {
    recipe.aminoEnd = ProteinRecipe.AminoEnd.allCases[aminoEnd.indexOfSelectedItem]
    recipe.carboxylEnd = ProteinRecipe.CarboxylEnd.allCases[carboxylEnd.indexOfSelectedItem]
    if position.isEnabled { updateGeometry() }
  }

  @objc private func resetAngles()
  {
    recipe.overrides[index] = nil
    showPosition()
    updateGeometry()
  }

  @objc private func applyAngles()
  {
    let angles = recipe.angles(at: index)
    for i in recipe.residues.indices { recipe.overrides[i] = angles }
    showPosition()
    updateGeometry()
  }

  func controlTextDidChange(_ notification: Notification)
  {
    guard let phi = phi.builderNumber, let psi = psi.builderNumber, let omega = omega.builderNumber,
          [phi, psi, omega].allSatisfy({ (-180...180).contains($0) }) else
    {
      invalidate()
      applyAll.isEnabled = false
      reset.isEnabled = true
      showError(ProteinRecipe.Invalid("Enter angles between −180° and 180°."))
      return
    }
    recipe.overrides[index] = .init(phi: phi, psi: psi, omega: omega)
    reset.isEnabled = true
    applyAll.isEnabled = true
    updateGeometry()
  }

  private func invalidate()
  {
    pending?.cancel()
    pending = nil
    chain = nil
    model.chain = nil
    create.isEnabled = false
  }

  private func showError(_ error: Error)
  {
    summary.stringValue = ""
    status.stringValue = error.localizedDescription
    status.textColor = .systemRed
  }

  private func updateGeometry()
  {
    invalidate()
    guard applyAll.isEnabled else { return }
    if recipe.residues.count > 32
    {
      summary.stringValue = ""
      status.textColor = .secondaryLabelColor
      status.stringValue = "Building the preview…"
      pending = Task.detached(priority: .userInitiated) { [weak self, recipe] in
        let result = Result { try recipe.geometry() }
        await self?.display(result)
      }
    }
    else { display(Result { try recipe.geometry() }) }
  }

  private func highlight(_ geometry: ProteinGeometry)
  {
    model.chain?.highlighted = Set(geometry.atoms.indices.filter { geometry.atoms[$0].number == index + 1 })
  }

  private func display(_ result: Result<ProteinGeometry, Error>)
  {
    guard !Task.isCancelled else { return }
    switch result
    {
    case .failure(let error): showError(error)
    case .success(let geometry):
      chain = geometry
      model.chain = ChainPreviewView.Model(positions: geometry.atoms.map(\.position),
        atoms: geometry.atoms.map { ($0.element, $0.backbone) },
        bonds: geometry.bonds.map { ($0.a, $0.b) }, clashes: geometry.clashes)
      highlight(geometry)
      create.isEnabled = true
      let count = recipe.residues.count
      let label = count == 1 ? "1 residue" : "\(count) residues"
      summary.stringValue = "\(label)   ·   \(geometry.atoms.count) atoms"
      status.textColor = geometry.clashes.isEmpty ? .secondaryLabelColor : .systemOrange
      status.stringValue = geometry.clashes.isEmpty
        ? "Drag to rotate. The selected residue is outlined."
        : "\(geometry.clashes.count) atoms in clashes (< 2.1 Å) outlined in orange."
    }
  }

  @objc private func build()
  {
    guard let tabs, let renderer = tabs.renderer, renderer.canOpenBuilder,
          renderer.windowController?.isPlayingMovie != true,
          let document = renderer.windowController?.currentDocument, let chain else { return }
    do
    {
      let protein = try chain.structure(document: document)
      guard tabs.insertStructure(protein) else { throw ProteinRecipe.Invalid("Open the structure list to create a protein.") }
      renderer.reloadSequenceStrip()
    }
    catch { showError(error) }
  }
}
