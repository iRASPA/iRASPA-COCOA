import Cocoa
import simd
import iRASPAKit

final class NucleicAcidBuilderViewController: NSViewController, StructureBuilder, NSTextViewDelegate, NSTextFieldDelegate
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private let heading = BuilderHeader(frame: .zero)
  private let form = NSPopUpButton()
  private let strands = NSPopUpButton()
  private let direction = NSPopUpButton()
  private let editor = NSTextView.scrollableTextView()
  private var sequence: NSTextView { editor.documentView as! NSTextView }
  private let partner = NSTextField(labelWithString: "")
  private let fivePrime = NSPopUpButton()
  private let threePrime = NSPopUpButton()
  private let rise = field("Rise")
  private let twist = field("Twist")
  private let inclination = field("Inclination")
  private let displacement = field("X displacement")
  private let summary = NSTextField(labelWithString: "")
  private let status = NSTextField(wrappingLabelWithString: "")
  private let target = BuilderRecipeTarget<NucleicAcidRecipe>()
  private let model = ChainPreviewView()
  private var pending: Task<Void, Never>?
  private var selectedForm: NucleicAcidRecipe.Form { NucleicAcidRecipe.Form.allCases[form.indexOfSelectedItem] }
  let preview = BuilderPreview(frame: .zero)
  let isPlacing = false

  func supports(_ structure: Structure) -> Bool
  {
    structure.dnaRibbon != nil
  }

  func prefers(_ structure: Structure) -> Bool { structure.dnaRibbon != nil }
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
    _ = view
    self.tabs = tabs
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
    let r = target.recipe ?? NucleicAcidRecipe(sequence: "")
    sequence.string = r.sequence
    form.selectItem(withTitle: r.form.rawValue)
    strands.selectItem(at: r.duplex ? 0 : 1)
    direction.selectItem(at: r.reverseInput ? 1 : 0)
    fivePrime.selectItem(withTitle: r.fivePrime.rawValue)
    threePrime.selectItem(withTitle: r.threePrime.rawValue)
    setParameters(r.parameters)
    previewRecipe(commit: false)
  }

  private static func field(_ name: String) -> NSTextField
  {
    let field = NSTextField(string: "")
    field.placeholderString = name
    field.setAccessibilityLabel(name)
    field.widthAnchor.constraint(equalToConstant: 60).isActive = true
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
    menu(form, "Helix", NucleicAcidRecipe.Form.allCases.map(\.rawValue))
    form.action = #selector(reset)
    menu(strands, "Strands", ["Double-stranded", "Single-stranded"])
    menu(direction, "Input direction", ["5′ → 3′", "3′ → 5′"])
    menu(fivePrime, "5′ end", NucleicAcidRecipe.End.allCases.map(\.rawValue))
    menu(threePrime, "3′ end", NucleicAcidRecipe.End.allCases.map(\.rawValue))
    direction.toolTip = "Read the sequence in this direction. Each chain is numbered from its own 5′ end."
    fivePrime.toolTip = "5′ group on each strand"
    threePrime.toolTip = "3′ group on each strand"
    for field in [rise, twist, inclination, displacement] { field.delegate = self }
    twist.toolTip = "Mean twist per base in degrees. Negative values are left-handed."
    editor.borderType = .bezelBorder
    editor.heightAnchor.constraint(equalToConstant: 56).isActive = true
    sequence.setAccessibilityLabel("Nucleotide sequence")
    sequence.isRichText = false
    sequence.isAutomaticDashSubstitutionEnabled = false
    sequence.isAutomaticSpellingCorrectionEnabled = false
    sequence.isContinuousSpellCheckingEnabled = false
    sequence.allowsUndo = false
    sequence.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
    sequence.textContainerInset = NSSize(width: 4, height: 5)
    sequence.delegate = self
    partner.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
    partner.lineBreakMode = .byTruncatingMiddle
    partner.isSelectable = true
    partner.textColor = .secondaryLabelColor
    summary.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
    for field in [summary, status, partner] { field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }

    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 9
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    let header = row(heading, NSView(), NSButton(title: "Done", target: self, action: #selector(done)))
    let settings = row(label("Helix"), form, strands, NSButton(title: "Reset Helix", target: self, action: #selector(reset)))
    let input = row(label("Strand A"), direction, label("Sequence or FASTA"))
    let step = row(label("Rise"), rise, label("Å"), label("Twist"), twist, label("°"))
    let plane = row(label("Inclination"), inclination, label("°"), label("X displacement"), displacement, label("Å"))
    let ends = row(label("5′ end"), fivePrime, label("3′ end"), threePrime)
    let actions = row(summary, NSView())
    target.controls = [settings, input, editor, partner, step, plane, ends]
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
      editor.widthAnchor.constraint(equalTo: stack.widthAnchor),
      partner.widthAnchor.constraint(equalTo: stack.widthAnchor),
      actions.widthAnchor.constraint(equalTo: stack.widthAnchor),
      status.widthAnchor.constraint(equalTo: stack.widthAnchor),
      model.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
      model.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
      model.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 8),
      model.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12)
    ])
  }

  @objc private func done() { tabs?.renderer?.closeBuilder() }
  func textDidChange(_ notification: Notification) { changed() }
  func controlTextDidChange(_ notification: Notification) { changed() }

  @objc private func reset()
  {
    setParameters(selectedForm.defaults)
    changed()
  }

  private func setParameters(_ preset: NucleicAcidRecipe.Parameters)
  {
    rise.doubleValue = preset.rise
    twist.doubleValue = preset.twist
    inclination.doubleValue = preset.inclination
    displacement.doubleValue = preset.displacement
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
    summary.stringValue = ""
    partner.stringValue = ""
    partner.toolTip = nil
    partner.isHidden = strands.indexOfSelectedItem == 1
    if sequence.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      status.textColor = .secondaryLabelColor
      status.stringValue = "Type or paste a nucleotide sequence to begin."
      if commit, target.recipe != nil, let tabs { target.install(StructureAddition.dna.make(), recipe: nil, in: tabs) }
      return
    }
    guard let rise = rise.builderNumber, let twist = twist.builderNumber,
          let inclination = inclination.builderNumber, let displacement = displacement.builderNumber else
    { showError("Enter a number in each helix field."); return }
    let recipe = NucleicAcidRecipe(sequence: sequence.string, form: selectedForm,
      duplex: strands.indexOfSelectedItem == 0, reverseInput: direction.indexOfSelectedItem == 1,
      fivePrime: NucleicAcidRecipe.End.allCases[fivePrime.indexOfSelectedItem],
      threePrime: NucleicAcidRecipe.End.allCases[threePrime.indexOfSelectedItem],
      custom: .init(rise: rise, twist: twist, inclination: inclination, displacement: displacement))
    if recipe.sequence.utf8.count > 32
    {
      status.textColor = .secondaryLabelColor
      status.stringValue = "Building the preview…"
      pending = Task.detached(priority: .userInitiated) { [weak self, recipe] in
        let result = Result { try recipe.geometry() }
        await self?.display(result, recipe: recipe, commit: commit)
      }
    }
    else { display(Result { try recipe.geometry() }, recipe: recipe, commit: commit) }
  }

  private func showError(_ message: String)
  {
    status.stringValue = message
    status.textColor = .systemRed
  }

  private func display(_ result: Result<NucleicAcidGeometry, Error>, recipe: NucleicAcidRecipe, commit: Bool)
  {
    guard !Task.isCancelled else { return }
    switch result
    {
    case .failure(let error): showError(error.localizedDescription)
    case .success(let chain):
      // Keep the helix nearly horizontal while showing the faces of the bases.
      let tilt = simd_quatd(angle: 1.24, axis: SIMD3<Double>(0,1,0))
      model.chain = ChainPreviewView.Model(positions: chain.atoms.map { tilt.act($0.position) },
        atoms: chain.atoms.map { ($0.element, $0.backbone) }, bonds: chain.bonds.map { ($0.a, $0.b) },
        strands: chain.traces)
      let duplex = chain.strands.count == 2
      if duplex
      {
        partner.stringValue = "Strand B  5′–\(String(chain.strands[1]))–3′"
        partner.toolTip = partner.stringValue
      }
      let units = duplex ? "bp" : "nt"
      summary.stringValue = "\(chain.form.rawValue)   ·   \(chain.strands[0].count) \(units)   ·   \(chain.atoms.count) atoms"
      status.textColor = chain.nonAlternatingZ ? .systemOrange : .secondaryLabelColor
      status.stringValue = chain.nonAlternatingZ
        ? "Z-DNA uses alternating syn/anti sites even for a nonalternating sequence."
        : "Drag to rotate. End groups apply to each strand."
      guard commit, let tabs, let document = tabs.renderer?.windowController?.currentDocument else { return }
      do { target.install(try chain.structure(document: document), recipe: recipe, in: tabs) }
      catch { showError(error.localizedDescription) }
    }
  }
}
