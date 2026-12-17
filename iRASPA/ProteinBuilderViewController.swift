import Cocoa
import RenderKit
import iRASPAKit
import SymmetryKit

final class ProteinBuilderViewController: NSViewController, StructureBuilder, NSTextViewDelegate, NSTextFieldDelegate
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private let heading = BuilderHeader(frame: .zero)
  private let chainPicker = NSPopUpButton()
  private let chiPicker = NSPopUpButton()
  private let chi = field("χ")
  private let rotamerLabel = NSTextField(labelWithString: "Rotamer χ₁")
  private var liveAngle: ProteinEditDraft.Angle?
  private var recipeRows: [NSView] = []
  private var editRows: [NSView] = []
  private var draft: ProteinEditDraft?
  // Undo and redo exchange whole trees. Associate warnings with the tree
  // produced by the insertion without retaining it past the undo history.
  private let linkWarnings = NSMapTable<SKAtomTreeController, NSString>(
    keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)
  // While composing a sequence, project undo must restore the editable
  // text and settings without generating another edit. Discard these
  // snapshots on leaving the selection, when coordinates become authoritative.
  private final class SequenceState
  {
    let recipe: ProteinRecipe
    let text: String
    let format: ProteinRecipe.Format
    let header: String
    let index: Int
    let geometry: ProteinGeometry

    @MainActor init(_ editor: ProteinBuilderViewController, geometry: ProteinGeometry)
    {
      recipe = editor.recipe
      text = editor.sequence.string
      format = editor.inputFormat
      header = editor.fastaHeader
      index = editor.index
      self.geometry = geometry
    }
  }
  private let sequences = NSMapTable<SKAtomTreeController, SequenceState>(
    keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)
  private weak var selectedProtein: Structure?
  private weak var selectedTree: SKAtomTreeController?
  private var editing = false
  private let format = NSPopUpButton()
  private let editor = ProteinSequenceView.scrollableTextView()
  private lazy var sequenceHeight = editor.heightAnchor.constraint(equalToConstant: ProteinSequenceView.rowHeight)
  private var sequence: ProteinSequenceView { editor.documentView as! ProteinSequenceView }
  private var pendingInsertion: Int?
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
  private var recipe = ProteinRecipe(residues: [])
  private var inputFormat = ProteinRecipe.Format.triplets
  private var chainFormat = ProteinRecipe.Format.triplets
  private var chainRanges: [NSRange] = []
  private var fastaHeader = ""
  private var index = 0
  private var chain: ProteinGeometry?
  private var pending: Task<Void, Never>?
  let preview = BuilderPreview(frame: .zero)
  let isPlacing = false

  func supports(_ structure: Structure) -> Bool
  {
    structure.proteinRibbon != nil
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
    selectStructure()
  }

  func deactivate()
  {
    pending?.cancel()
    preview.showClashes(nil, in: nil)
    liveAngle = nil
    draft = nil
    sequences.removeAllObjects()
    selectedProtein = nil
    selectedTree = nil
    tabs = nil
  }

  func refresh()
  {
    tabs?.configure(heading)
    let protein = tabs?.activeStructure.flatMap { $0.proteinRibbon == nil ? nil : $0 }
    if selectedProtein !== protein || selectedTree !== protein?.atomTreeController { selectStructure() }
  }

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

    menu(chainPicker, "Protein chain", [], #selector(changeChain))
    menu(chiPicker, "Side-chain angle", [], #selector(changeChi))
    chi.delegate = self
    chi.toolTip = "Side-chain dihedral in degrees"
    menu(format, "Sequence format", ProteinRecipe.Format.allCases.map(\.rawValue), #selector(changeFormat))
    format.selectItem(withTitle: inputFormat.rawValue)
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
    editor.hasHorizontalScroller = false
    editor.hasVerticalScroller = true
    editor.autohidesScrollers = true
    editor.scrollerStyle = .legacy
    // A longer sequence should scroll without asking Auto Layout to grow the window.
    sequenceHeight.priority = .defaultLow
    sequence.setAccessibilityLabel("Amino acid sequence")
    sequence.toolTip = "Drop on a residue to replace it, or in a gap to insert."
    sequence.isRichText = false
    sequence.isAutomaticDashSubstitutionEnabled = false
    sequence.isAutomaticSpellingCorrectionEnabled = false
    sequence.isContinuousSpellCheckingEnabled = false
    sequence.allowsUndo = true
    sequence.font = ProteinSequenceView.sequenceFont
    sequence.isHorizontallyResizable = false
    sequence.isVerticallyResizable = true
    sequence.autoresizingMask = [.width]
    sequence.textContainer?.widthTracksTextView = true
    sequence.textContainer?.heightTracksTextView = false
    sequence.textContainerInset = NSSize(width: 4, height: 5)
    // Allow both ends of a wrapped line to move aside for the drop marker.
    sequence.textContainer?.lineFragmentPadding = ProteinSequenceView.gapWidth / 2 + 2
    sequence.delegate = self
    sequence.boundary = { [weak self] raw in self?.insertionPoint(raw) }
    sequence.residueRange = { [weak self] i in self?.residueRange(at: i) }
    sequence.replaceResidue = { [weak self] code, i in self?.replaceResidue(code, at: i) ?? false }
    sequence.insertResidue = { [weak self] code, raw in self?.insertResidue(code, at: raw) ?? false }
    let strip = NSStackView()
    strip.setAccessibilityLabel("Drag amino acids into the sequence")
    strip.orientation = .vertical
    strip.alignment = .leading
    strip.spacing = 3
    for start in stride(from: 0, to: ProteinRecipe.codes.count, by: 10)
    {
      let tiles = NSStackView()
      tiles.spacing = 3
      tiles.distribution = .fillEqually
      for code in ProteinRecipe.codes.dropFirst(start).prefix(10)
      {
        let button = ProteinResidueButton(code)
        button.target = self
        button.action = #selector(insertAtCursor(_:))
        button.heightAnchor.constraint(equalToConstant: 23).isActive = true
        tiles.addArrangedSubview(button)
      }
      strip.addArrangedSubview(tiles)
      tiles.widthAnchor.constraint(equalTo: strip.widthAnchor).isActive = true
    }

    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    let header = row(heading, NSView(), NSButton(title: "Done", target: self, action: #selector(done)))
    let settings = row(label("Sequence"), format, NSView())
    let backbone = row(label("Backbone"), shape, shuffle)
    let site = row(label("Residue"), position, residue, rotamerLabel, rotamer)
    let angles = row(label("φ"), phi, label("ψ"), psi, label("ω"), omega, label("°"), applyAll, reset)
    let ends = row(label("N-terminus"), aminoEnd, label("C-terminus"), carboxylEnd)
    let selected = row(label("Chain"), chainPicker, NSView(), chiPicker, chi, label("°"))
    let actions = row(summary, NSView())
    recipeRows = [backbone, ends, applyAll, reset, rotamerLabel, rotamer]
    editRows = [selected]
    summary.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
    summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    for child in [header, settings, editor, strip, backbone, selected, site, angles, ends, actions, status]
    { stack.addArrangedSubview(child) }
    model.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(model)
    // Keep the preview drawable in compact windows. The sequence can scroll
    // sooner if the controls and preview need the remaining space.
    let previewHeight = model.heightAnchor.constraint(greaterThanOrEqualToConstant: 52)
    previewHeight.priority = .defaultLow + 1
    NSLayoutConstraint.activate([
      previewHeight,
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
      stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
      header.widthAnchor.constraint(equalTo: stack.widthAnchor),
      strip.widthAnchor.constraint(equalTo: stack.widthAnchor),
      editor.widthAnchor.constraint(equalTo: stack.widthAnchor),
      sequenceHeight,
      editor.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, multiplier: 1.0 / 3),
      actions.widthAnchor.constraint(equalTo: stack.widthAnchor),
      status.widthAnchor.constraint(equalTo: stack.widthAnchor),
      model.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
      model.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
      model.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 8),
      model.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12)
    ])
  }

  override func viewDidLayout()
  {
    super.viewDidLayout()
    updateSequenceHeight()
  }

  private func updateSequenceHeight()
  {
    // Use the wrapped lines from the same layout that supplies drop targets.
    // The extra line fragment holds the caret after a trailing newline.
    guard editor.contentSize.width > 0, let container = sequence.textContainer,
          let layout = sequence.layoutManager else { return }
    layout.ensureLayout(for: container)
    let height = max(ProteinSequenceView.rowHeight, layout.usedRect(for: container).maxY,
                     layout.extraLineFragmentRect.maxY)
    let border = editor.bounds.height - editor.contentSize.height
    let preferred = ceil(height + 2 * sequence.textContainerInset.height + border)
    if sequenceHeight.constant != preferred { sequenceHeight.constant = preferred }
  }

  // A selected protein and a new recipe share the controls, never the geometry.
  private func selectStructure()
  {
    let oldSelection = selectedKey
    let protein = tabs?.activeStructure.flatMap { $0.proteinRibbon == nil ? nil : $0 }
    let sameProtein = selectedProtein === protein
    selectedProtein = protein
    selectedTree = protein?.atomTreeController
    draft = nil
    editing = selectedTree.map { !$0.rootNodes.isEmpty && sequences.object(forKey: $0) == nil } ?? false
    configureSequence(selecting: sameProtein ? oldSelection : nil)
  }

  private func configureSequence(selecting key: ProteinEditDraft.Key?)
  {
    liveAngle = nil
    status.toolTip = nil
    invalidate()
    for v in recipeRows { v.isHidden = editing }
    for v in editRows { v.isHidden = !editing }
    format.selectItem(withTitle: (editing ? chainFormat : inputFormat).rawValue)
    chainRanges.removeAll()
    sequence.isEditable = !editing
    sequence.allowsUndo = false
    sequence.updateDragTypeRegistration()
    if !editing
    {
      if let selectedTree, let state = sequences.object(forKey: selectedTree)
      {
        recipe = state.recipe
        sequence.string = state.text
        fastaHeader = state.header
        index = state.index
        inputFormat = state.format
        format.selectItem(withTitle: inputFormat.rawValue)
        shape.selectItem(withTitle: recipe.shape.rawValue)
        aminoEnd.selectItem(withTitle: recipe.aminoEnd.rawValue)
        carboxylEnd.selectItem(withTitle: recipe.carboxylEnd.rawValue)
        position.removeAllItems()
        position.addItems(withTitles: recipe.residues.indices.map { String($0 + 1) })
        position.selectItem(at: index)
        enableSequenceControls()
        updateSequenceHeight()
        showGeometry(state.geometry)
        return
      }
      sequence.string = ""
      fastaHeader = ""
      updateSequence()
      return
    }

    sequence.string = ""
    summary.stringValue = ""
    chainPicker.removeAllItems()
    position.removeAllItems()
    chiPicker.removeAllItems()
    for field in [phi, psi, omega, chi] { field.stringValue = ""; field.isEnabled = false }
    residue.isEnabled = false
    guard let protein = selectedProtein else { return }
    do
    {
      draft = try ProteinEditDraft(protein)
      guard let draft else { return }
      for chain in draft.chains
      {
        let id = chain[0].chain
        chainPicker.addItem(withTitle: id.isWhitespace ? "(blank)" : String(id))
      }
      let selected = key ?? draft.atoms.selectedTreeNode.map { ProteinEditDraft.Key($0.representedObject) }
      let i = selected.flatMap { id in draft.chains.firstIndex { $0.contains(id) } } ?? 0
      chainPicker.selectItem(at: i)
      showChain(at: selected.flatMap { draft.chains[i].firstIndex(of: $0) } ?? 0)
    }
    catch { showError(error) }
  }

  private var selectedKey: ProteinEditDraft.Key?
  {
    let i = chainPicker.indexOfSelectedItem, j = position.indexOfSelectedItem
    guard let draft, draft.chains.indices.contains(i), draft.chains[i].indices.contains(j) else { return nil }
    return draft.chains[i][j]
  }

  func textViewDidChangeSelection(_ notification: Notification)
  {
    guard editing, let draft, notification.object as? NSTextView === sequence,
          draft.chains.indices.contains(chainPicker.indexOfSelectedItem) else { return }
    let selection = sequence.selectedRange()
    guard chainRanges.count == position.numberOfItems,
          let index = chainRanges.lastIndex(where: { $0.location <= selection.location }),
          NSMaxRange(selection) <= NSMaxRange(chainRanges[index]),
          index != position.indexOfSelectedItem || selection != chainRanges[index] else { return }
    position.selectItem(at: index)
    displayResidue()
  }

  @objc private func changeChain() { showChain(at: 0) }

  private func showChain(at offset: Int)
  {
    guard let draft, draft.chains.indices.contains(chainPicker.indexOfSelectedItem) else { return }
    let keys = draft.chains[chainPicker.indexOfSelectedItem]
    position.removeAllItems()
    // Retain the actual UTF-16 ranges, including nonstandard PDB residue
    // names, so selection and drag targets use the same boundaries.
    var text = ""
    chainRanges = keys.map { key in
      let code = draft.code(key)
      if chainFormat == .triplets && !text.isEmpty { text += " " }
      let label = chainFormat == .triplets ? (code.isEmpty ? "UNK" : code) : (ProteinStripSupport.aminoAcidLetters[code] ?? "X")
      let range = NSRange(location: text.utf16.count, length: label.utf16.count)
      text += label
      return range
    }
    sequence.string = text
    updateSequenceHeight()
    position.addItems(withTitles: keys.map(\.label))
    position.isEnabled = true
    position.selectItem(at: offset)
    summary.stringValue = "\(keys.count) residues in chain"
    displayResidue()
  }

  private func displayResidue()
  {
    guard let draft, let key = selectedKey else { return }
    let code = draft.code(key)
    residue.selectItem(at: ProteinRecipe.codes.firstIndex(of: code) ?? -1)
    residue.isEnabled = true
    sequence.setSelectedRange(chainRanges[position.indexOfSelectedItem])
    sequence.scrollRangeToVisible(sequence.selectedRange())
    for (field, kind) in [(phi, ProteinEditDraft.Angle.phi), (psi, .psi), (omega, .omega)]
    {
      showAngle(field, kind)
    }
    chiPicker.removeAllItems()
    for kind in ProteinEditDraft.Angle.allCases.dropFirst(3) where draft.angle(kind, at: key) != nil
    { chiPicker.addItem(withTitle: kind.rawValue) }
    chiPicker.isEnabled = chiPicker.numberOfItems > 0
    changeChi()
    model.chain = draft.preview(key)
    editStatus()
  }

  private func showAngle(_ field: NSTextField, _ kind: ProteinEditDraft.Angle?)
  {
    let value = kind.flatMap { angle in selectedKey.flatMap { draft?.angle(angle, at: $0) } }
    field.isEnabled = value != nil
    field.stringValue = value.map { String(format: "%.2f", $0) } ?? ""
  }

  private var selectedChi: ProteinEditDraft.Angle?
  {
    chiPicker.titleOfSelectedItem.flatMap(ProteinEditDraft.Angle.init(rawValue:))
  }

  @objc private func changeChi()
  {
    liveAngle = nil
    showAngle(chi, selectedChi)
  }

  private func clashWarning(_ contacts: ProteinClashes) -> String?
  {
    guard contacts.pairs > 0 else { return nil }
    let count = contacts.pairs == 1 ? "1 clash" : "\(contacts.pairs) clashes"
    return "\(count) (< \(ProteinClashCheck.cutoff) Å) · \(contacts.atoms.count) atoms outlined in orange."
  }

  private func editStatus()
  {
    guard let draft, let key = selectedKey else { return }
    preview.showClashes(model.chain, in: draft.source)
    let warnings = [linkWarnings.object(forKey: draft.source.atomTreeController) as String?,
                    clashWarning(draft.contacts)].compactMap { $0 }
    let message = warnings.joined(separator: " ")
    status.toolTip = warnings.isEmpty ? nil : message
    status.textColor = warnings.isEmpty ? .secondaryLabelColor : .systemOrange
    status.stringValue = warnings.isEmpty
      ? "\(draft.code(key)) \(key.label) · Changes are immediate. Use ⌘Z to undo."
      : message
  }

  private func editAngle(_ field: NSTextField)
  {
    guard let key = selectedKey, field.isEnabled else { return }
    let kind: ProteinEditDraft.Angle?
    if field === phi { kind = .phi }
    else if field === psi { kind = .psi }
    else if field === omega { kind = .omega }
    else { kind = selectedChi }
    guard let kind, let value = field.builderNumber, (-180...180).contains(value) else
    {
      showError(ProteinRecipe.Invalid("Enter an angle between −180° and 180°."))
      return
    }
    do
    {
      try editProtein("Change \(kind.rawValue) Angle", angle: kind) { working, _ in
        try working.rotate(kind, at: key, to: value)
      }
      model.chain = draft?.preview(key)
      editStatus()
    }
    catch
    {
      showAngle(field, kind)
      showError(error)
    }
  }

  func controlTextDidEndEditing(_ notification: Notification)
  {
    guard editing, let field = notification.object as? NSTextField else { return }
    liveAngle = nil
    let kind: ProteinEditDraft.Angle? = field === phi ? .phi : field === psi ? .psi : field === omega ? .omega : selectedChi
    showAngle(field, kind)
  }

  /// Each discrete action starts from the current document. While typing one
  /// angle, keep updating the installed tree. Its undo captures the final
  /// value for redo without opening a group across AppKit events.
  private func editProtein(_ action: String, angle: ProteinEditDraft.Angle? = nil,
                           change: (ProteinEditDraft, iRASPADocument) throws -> Void) throws
  {
    guard editing, let draft, let tabs, let renderer = tabs.renderer, renderer.canOpenBuilder,
          renderer.windowController?.isPlayingMovie != true,
          let document = renderer.windowController?.currentDocument,
          let project = renderer.proxyProject?.representedObject.loadedProjectStructureNode,
          tabs.activeStructure === draft.source, selectedTree === draft.source.atomTreeController else
    { throw ProteinRecipe.Invalid("Select an editable protein before making changes.") }

    let continuing = angle != nil && liveAngle == angle && draft.source.atomTreeController === draft.atoms
    let working = continuing ? draft : try ProteinEditDraft(draft.source)
    try change(working, document)
    guard working.changed else { return }
    // Reload notifications are synchronous. Preserve the active field editor
    // and selection while publishing our own change, but reload on undo/redo.
    self.draft = working
    selectedTree = working.atoms
    liveAngle = angle
    if continuing
    {
      renderer.refreshProteinEdit(working.source, project: project, document: document, recordChange: false)
      return
    }
    project.undoManager.beginUndoGrouping()
    renderer.installProteinEdit(working.source, atoms: working.atoms, bonds: working.bonds,
                                project: project, document: document, action: action)
    project.undoManager.endUndoGrouping()
  }

  @objc private func done() { tabs?.renderer?.closeBuilder() }
  func textDidChange(_ notification: Notification) { if !editing { updateSequence() } }

  @objc private func insertAtCursor(_ sender: ProteinResidueButton)
  {
    _ = insertResidue(sender.code, at: NSMaxRange(sequence.selectedRange()))
  }

  /// NSTextView uses UTF-16 offsets. Keep the FASTA title out of the drop
  /// zone and snap a pointer inside a three-letter code to its nearer edge.
  private func insertionPoint(_ raw: Int) -> (offset: Int, index: Int, newline: Bool)?
  {
    let text = sequence.string
    guard (0...text.utf16.count).contains(raw) else { return nil }
    if editing
    {
      guard let draft, draft.chains.indices.contains(chainPicker.indexOfSelectedItem) else { return nil }
      guard let i = chainRanges.firstIndex(where: { NSMaxRange($0) > raw }) else
      { return (raw, chainRanges.count, false) }
      let range = chainRanges[i]
      if raw <= range.location { return (raw, i, false) }
      if raw - range.location < NSMaxRange(range) - raw { return (range.location, i, false) }
      return (NSMaxRange(range), i + 1, false)
    }
    var body = text.drop(while: \.isWhitespace)
    var offset = raw
    if inputFormat == .letters, body.first == ">"
    {
      body = body.drop(while: { !$0.isNewline })
      if body.isEmpty { return (text.utf16.count, 0, true) }
      body = body.dropFirst()
      offset = max(offset, body.startIndex.utf16Offset(in: text))
    }
    let tokens = body.split { $0.isWhitespace || (inputFormat == .triplets && ($0 == "," || $0 == "-")) }
    if !tokens.isEmpty, (try? ProteinRecipe.parse(text, format: inputFormat)) == nil { return nil }
    var i = 0
    for token in tokens
    {
      let start = token.startIndex.utf16Offset(in: text)
      let end = token.endIndex.utf16Offset(in: text)
      if offset <= start { break }
      if inputFormat == .triplets
      {
        if offset < end { offset = offset - start < end - offset ? start : end }
        if offset >= end { i += 1 }
      }
      else { i += min(end, offset) - start }
      if offset <= end { break }
    }
    return (offset, i, false)
  }

  private func insertResidue(_ code: String, at raw: Int) -> Bool
  {
    guard ProteinRecipe.codes.contains(code), let point = insertionPoint(raw) else { return false }
    do
    {
      if editing
      {
        try editProtein("Insert \(code)") { working, document in
          let cuts = try working.insert(code, chain: chainPicker.indexOfSelectedItem, at: point.index, document: document)
          if !cuts.isEmpty
          {
            let count = cuts.count == 1 ? "1 cross-link" : "\(cuts.count) cross-links"
            let message = "Removed \(count) (\(cuts.joined(separator: ", "))). Use ⌘Z to undo."
            linkWarnings.setObject(message as NSString, forKey: working.atoms)
          }
        }
        showChain(at: point.index)
        return true
      }
      let text = sequence.string as NSString
      var token = (point.newline ? "\n" : "") + ProteinStripSupport.aminoAcidLetters[code]!
      if inputFormat == .triplets
      {
        func adjacentLetter(_ i: Int) -> Bool
        {
          i >= 0 && i < text.length && text.substring(with: NSRange(location: i, length: 1)).first?.isLetter == true
        }
        token = (adjacentLetter(point.offset - 1) ? " " : "") + code + (adjacentLetter(point.offset) ? " " : "")
      }
      let range = NSRange(location: point.offset, length: 0)
      let result = text.replacingCharacters(in: range, with: token)
      let parsed = try ProteinRecipe.parse(result, format: inputFormat)
      // Native text insertion supplies the caret and scrolling. Keep
      // custom settings attached to their residues, including repeated letters.
      pendingInsertion = point.index
      defer { pendingInsertion = nil }
      sequence.breakUndoCoalescing()
      sequence.insertText(token, replacementRange: range)
      sequence.breakUndoCoalescing()
      guard sequence.string == result else { return false }
      if recipe.residues != parsed { updateSequence() }
      sequence.scrollRangeToVisible(sequence.selectedRange())
      return true
    }
    catch { showError(error); return false }
  }

  @objc private func changeFormat()
  {
    let newFormat = ProteinRecipe.Format.allCases[format.indexOfSelectedItem]
    if editing
    {
      chainFormat = newFormat
      if selectedKey != nil { showChain(at: position.indexOfSelectedItem) }
      return
    }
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
    if let chain, let selectedTree
    {
      updateSequenceHeight()
      sequences.setObject(SequenceState(self, geometry: chain), forKey: selectedTree)
    }
    else { updateSequence() }
  }

  private func updateSequence()
  {
    updateSequenceHeight()
    if sequence.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      invalidate()
      recipe = ProteinRecipe(residues: [])
      residue.selectItem(at: -1)
      rotamer.selectItem(at: -1)
      index = 0
      position.removeAllItems()
      shape.selectItem(withTitle: recipe.shape.rawValue)
      aminoEnd.selectItem(withTitle: recipe.aminoEnd.rawValue)
      carboxylEnd.selectItem(withTitle: recipe.carboxylEnd.rawValue)
      for control in [position, residue, rotamer, phi, psi, omega, reset, applyAll, shape, shuffle] as [NSControl]
      { control.isEnabled = false }
      for field in [phi, psi, omega] { field.stringValue = "" }
      summary.stringValue = ""
      status.textColor = .secondaryLabelColor
      status.stringValue = "Type a sequence or drag the first residue into the sequence above."
      if selectedTree?.rootNodes.isEmpty == false
      {
        do { try installSequence(nil) } catch { showError(error) }
      }
      return
    }
    do
    {
      let parsed = try ProteinRecipe.parse(sequence.string, format: inputFormat)
      var chooseAt: Int?
      if parsed != recipe.residues
      {
        let prefix = zip(parsed, recipe.residues).prefix(while: { $0 == $1 }).count
        // Text input has no drop location. Confirm that the rest of the
        // sequence is unchanged before treating it as one insertion.
        let inserted = parsed.count == recipe.residues.count + 1 &&
          parsed.dropFirst(prefix + 1).elementsEqual(recipe.residues.dropFirst(prefix))
        if inserted
        {
          let insertion = pendingInsertion ?? prefix
          chooseAt = insertion
          func shifted<T>(_ settings: [Int: T]) -> [Int: T]
          {
            Dictionary(uniqueKeysWithValues: settings.map { ($0.key >= insertion ? $0.key + 1 : $0.key, $0.value) })
          }
          recipe.overrides = shifted(recipe.overrides)
          recipe.rotamers = shifted(recipe.rotamers)
        }
        else
        {
          if parsed.count == recipe.residues.count,
             parsed.dropFirst(prefix + 1).elementsEqual(recipe.residues.dropFirst(prefix + 1))
          { chooseAt = prefix }
          recipe.rotamers = recipe.rotamers.filter { parsed.indices.contains($0.key) && parsed[$0.key] == recipe.residues[$0.key] }
          if parsed.count != recipe.residues.count
          {
            recipe.overrides = recipe.overrides.filter { $0.key < prefix }
            recipe.rotamers = recipe.rotamers.filter { $0.key < prefix }
          }
        }
        recipe.residues = parsed
        position.removeAllItems()
        position.addItems(withTitles: (1...parsed.count).map(String.init))
        index = min(chooseAt ?? index, parsed.count - 1)
        position.selectItem(at: index)
      }
      enableSequenceControls()
      updateGeometry(choosingRotamerAt: chooseAt)
    }
    catch
    {
      for control in [position, residue, rotamer, phi, psi, omega, reset, applyAll, shape, shuffle] as [NSControl]
      { control.isEnabled = false }
      invalidate()
      showError(error)
    }
  }

  private func enableSequenceControls()
  {
    for control in [position, residue, phi, psi, omega, reset, shape, applyAll] as [NSControl] { control.isEnabled = true }
    showPosition()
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
    if editing { displayResidue(); return }
    index = position.indexOfSelectedItem
    showPosition()
    if let chain { highlight(chain) }
    else { updateGeometry() }
  }

  @objc private func mutate()
  {
    guard let code = residue.titleOfSelectedItem else { return }
    _ = replaceResidue(code, at: position.indexOfSelectedItem)
  }

  /// The popup and direct drops both replace just the residue, keeping
  /// FASTA titles, separators and line breaks intact.
  private func residueRange(at i: Int) -> NSRange?
  {
    guard i >= 0 else { return nil }
    if editing
    {
      return chainRanges.indices.contains(i) ? chainRanges[i] : nil
    }
    let text = sequence.string
    var body = text.drop(while: \.isWhitespace)
    if inputFormat == .letters
    {
      if body.first == ">" { body = body.drop(while: { !$0.isNewline }) }
      guard let start = body.indices.lazy.filter({ !body[$0].isWhitespace }).dropFirst(i).first else { return nil }
      return NSRange(start..<text.index(after: start), in: text)
    }
    let tokens = body.split { $0.isWhitespace || $0 == "," || $0 == "-" }
    guard tokens.indices.contains(i) else { return nil }
    return NSRange(tokens[i].startIndex..<tokens[i].endIndex, in: text)
  }

  private func replaceResidue(_ code: String, at i: Int) -> Bool
  {
    guard ProteinRecipe.codes.contains(code), let range = residueRange(at: i) else { return false }
    if editing
    {
      let chain = chainPicker.indexOfSelectedItem
      guard let draft, draft.chains.indices.contains(chain), draft.chains[chain].indices.contains(i) else { return false }
      let key = draft.chains[chain][i]
      do
      {
        if code != draft.code(key)
        {
          try editProtein("Mutate to \(code)") { working, document in
            try working.mutate(key, to: code, document: document)
          }
        }
        showChain(at: i)
        return true
      }
      catch { displayResidue(); showError(error); return false }
    }
    guard recipe.residues.indices.contains(i) else { return false }
    position.selectItem(at: i)
    index = i
    if code == recipe.residues[i] { selectPosition(); return true }
    let token = inputFormat == .letters ? ProteinStripSupport.aminoAcidLetters[code]! : code
    sequence.breakUndoCoalescing()
    sequence.insertText(token, replacementRange: range)
    sequence.breakUndoCoalescing()
    return recipe.residues[i] == code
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
    if editing
    {
      if let field = notification.object as? NSTextField { editAngle(field) }
      return
    }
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
    preview.showClashes(nil, in: nil)
  }

  private func showError(_ error: Error)
  {
    summary.stringValue = ""
    status.toolTip = nil
    status.stringValue = error.localizedDescription
    status.textColor = .systemRed
  }

  private func updateGeometry(choosingRotamerAt edit: Int? = nil)
  {
    invalidate()
    guard applyAll.isEnabled else { return }
    if recipe.residues.count > 32
    {
      summary.stringValue = ""
      status.textColor = .secondaryLabelColor
      status.stringValue = "Building the preview…"
      pending = Task.detached(priority: .userInitiated) { [weak self, recipe] in
        let result = Result { try recipe.preview(choosingRotamerAt: edit) }
        await self?.display(result)
      }
    }
    else { display(Result { try recipe.preview(choosingRotamerAt: edit) }) }
  }

  private func highlight(_ geometry: ProteinGeometry)
  {
    model.chain?.highlighted = Set(geometry.atoms.indices.filter { geometry.atoms[$0].number == index + 1 })
  }

  private func display(_ result: Result<(ProteinGeometry, [Int: ProteinRecipe.Rotamer]), Error>)
  {
    guard !editing, !Task.isCancelled else { return }
    switch result
    {
    case .failure(let error): showError(error)
    case .success(let (geometry, rotamers)):
      if recipe.rotamers != rotamers
      {
        recipe.rotamers = rotamers
        showPosition()
      }
      do { try installSequence(geometry) }
      catch { showError(error); return }
      showGeometry(geometry)
    }
  }

  private func showGeometry(_ geometry: ProteinGeometry)
  {
    chain = geometry
    model.chain = ChainPreviewView.Model(positions: geometry.atoms.map(\.position),
      atoms: geometry.atoms.map { ($0.element, $0.backbone) },
      bonds: geometry.bonds.map { ($0.a, $0.b) }, clashes: geometry.clashes)
    highlight(geometry)
    let count = recipe.residues.count
    let label = count == 1 ? "1 residue" : "\(count) residues"
    summary.stringValue = "\(label)   ·   \(geometry.atoms.count) atoms"
    let warning = clashWarning(geometry.contacts)
    status.textColor = warning == nil ? .secondaryLabelColor : .systemOrange
    status.stringValue = warning ?? "Drag to rotate. The selected residue is outlined."
    preview.showClashes(model.chain, in: selectedProtein)
  }

  // Keep the frame, cell, representation and scene identity of the selected protein.
  private func installSequence(_ geometry: ProteinGeometry?) throws
  {
    guard !editing, let protein = selectedProtein, let tabs, tabs.activeStructure === protein,
          selectedTree === protein.atomTreeController, let renderer = tabs.renderer,
          renderer.windowController?.isPlayingMovie != true,
          let project = renderer.proxyProject?.representedObject.loadedProjectStructureNode,
          let document = renderer.windowController?.currentDocument else { return }
    let generated = try geometry?.structure(document: document)
    let atoms = generated?.atomTreeController ?? SKAtomTreeController()
    selectedTree = atoms
    if let geometry { sequences.setObject(SequenceState(self, geometry: geometry), forKey: atoms) }
    project.undoManager.beginUndoGrouping()
    defer { project.undoManager.endUndoGrouping() }
    renderer.installProteinEdit(protein, atoms: atoms, bonds: generated?.bondSetController ?? SKBondSetController(),
                                project: project, document: document, action: "Edit Protein Sequence")
  }
}

/// The private pasteboard type keeps ordinary text editing and file drops separate.
final class ProteinResidueButton: NSButton, NSDraggingSource
{
  static let type = NSPasteboard.PasteboardType("org.iraspa.protein.residue")
  let code: String

  init(_ code: String)
  {
    self.code = code
    super.init(frame: .zero)
    let letter = ProteinStripSupport.aminoAcidLetters[code]!
    title = code
    isBordered = false
    font = .monospacedSystemFont(ofSize: 14, weight: .semibold)
    toolTip = "\(code) (\(letter)) — Drag into the sequence or click to insert at the cursor."
    setAccessibilityLabel("Insert \(code)")
    setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
  }

  required init?(coder: NSCoder) { fatalError("Programmatic view") }

  override func draw(_ dirtyRect: NSRect)
  {
    SequenceStripModel.hydrophobicityColor(for: code).withAlphaComponent(isHighlighted ? 0.9 : 0.55).setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
    super.draw(dirtyRect)
  }

  override func mouseDown(with event: NSEvent)
  {
    guard let window else { return }
    highlight(true)
    defer { highlight(false) }
    while let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged])
    {
      if next.type == .leftMouseUp
      {
        if bounds.contains(convert(next.locationInWindow, from: nil)) { performClick(nil) }
        return
      }
      let start = event.locationInWindow, p = next.locationInWindow
      guard hypot(p.x - start.x, p.y - start.y) >= 3 else { continue }
      let item = draggingItem(at: p)
      beginDraggingSession(with: [item], event: next, source: self)
      return
    }
  }

  func draggingItem(at pointerInWindow: NSPoint) -> NSDraggingItem
  {
    let pasteboardItem = NSPasteboardItem()
    pasteboardItem.setString(code, forType: Self.type)
    let item = NSDraggingItem(pasteboardWriter: pasteboardItem)
    let image = NSImage(size: bounds.size)
    if let bitmap = bitmapImageRepForCachingDisplay(in: bounds)
    {
      cacheDisplay(in: bounds, to: bitmap)
      image.addRepresentation(bitmap)
    }
    // Anchor the tile to the drag event, independent of where the button
    // was grabbed. Window coordinates increase upwards even for flipped views.
    // A pointer over a FASTA title targets the start of the row below.
    let clearance = 1.5 * ProteinSequenceView.rowHeight + 3
    let frame = NSRect(x: pointerInWindow.x + 16, y: pointerInWindow.y - clearance - bounds.height,
                       width: bounds.width, height: bounds.height)
    item.setDraggingFrame(convert(frame, from: nil), contents: image)
    return item
  }

  func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation
  {
    context == .withinApplication ? .copy : []
  }
}

final class ProteinSequenceView: NSTextView
{
  static let sequenceFont = NSFont.monospacedSystemFont(ofSize: 26, weight: .regular)
  static let rowHeight = ceil(NSLayoutManager().defaultLineHeight(for: sequenceFont))
  static let gapWidth: CGFloat = 24

  enum Marker: Equatable
  {
    case insert(offset: Int, gap: NSRect)
    case replace(index: Int, rect: NSRect)
  }

  var boundary: ((Int) -> (offset: Int, index: Int, newline: Bool)?)?
  var residueRange: ((Int) -> NSRange?)?
  var replaceResidue: ((String, Int) -> Bool)?
  var insertResidue: ((String, Int) -> Bool)?
  private(set) var marker: Marker? { didSet { if marker != oldValue { needsDisplay = true } } }

  override func updateDragTypeRegistration()
  {
    super.updateDragTypeRegistration()
    // AppKit removes ordinary text drop types when the loaded sequence is
    // read-only. Residue drops still go through the structure editor.
    registerForDraggedTypes([ProteinResidueButton.type])
  }

  private func residue(_ sender: NSDraggingInfo) -> String?
  {
    sender.draggingPasteboard.string(forType: ProteinResidueButton.type)
  }

  private func textRect(_ range: NSRange) -> NSRect
  {
    guard let window else { return .zero }
    let rect = firstRect(forCharacterRange: range, actualRange: nil)
    return convert(window.convertFromScreen(rect), from: nil)
  }

  private func updateMarker(_ sender: NSDraggingInfo) -> NSDragOperation
  {
    if let event = NSApp.currentEvent, event.type == .leftMouseDragged { autoscroll(with: event) }
    let point = convert(sender.draggingLocation, from: nil)
    let raw = min(characterIndexForInsertion(at: point), string.utf16.count)
    guard window != nil, let code = residue(sender), ProteinRecipe.codes.contains(code),
          let boundary = boundary?(raw) else { marker = nil; return [] }

    // Hit-test the original layout. Moving text aside for the gap must
    // never change the target underneath a stationary pointer.
    var caret = textRect(NSRange(location: boundary.offset, length: 0))
    for i in [boundary.index - 1, boundary.index]
    {
      guard let range = residueRange?(i) else { continue }
      let rect = textRect(range)
      if point.y < rect.minY || point.y >= rect.maxY { continue }
      if rect.insetBy(dx: min(4, rect.width * 0.25), dy: 0).contains(point)
      {
        marker = .replace(index: i, rect: rect)
        return .copy
      }
      // A soft wrap gives one text offset two visible positions. Show
      // the gap at the edge of the row the user is pointing at.
      if NSMaxRange(range) == boundary.offset { caret = rect.offsetBy(dx: rect.width, dy: 0) }
      if range.location == boundary.offset { caret = rect }
    }
    let gap = NSRect(x: caret.minX.rounded() - Self.gapWidth / 2, y: caret.minY,
                     width: Self.gapWidth, height: caret.height)
    marker = .insert(offset: boundary.offset, gap: gap)
    return .copy
  }

  override func draw(_ dirtyRect: NSRect)
  {
    super.draw(dirtyRect)
    guard let marker else { return }
    let accent = NSColor.controlAccentColor
    switch marker
    {
    case let .replace(_, rect):
      let outline = NSBezierPath(roundedRect: rect.insetBy(dx: -0.5, dy: 0), xRadius: 3, yRadius: 3)
      accent.withAlphaComponent(0.25).setFill()
      outline.fill()
      accent.setStroke()
      outline.lineWidth = 1.5
      outline.stroke()
    case let .insert(_, gap):
      // Redraw just the two halves of this line, leaving a temporary slot.
      // No temporary characters, selection changes, or text undo entries.
      let line = NSRect(x: bounds.minX, y: gap.minY, width: bounds.width, height: gap.height)
      guard dirtyRect.intersects(line), let context = NSGraphicsContext.current?.cgContext else { return }
      backgroundColor.setFill()
      line.fill()
      for left in [true, false]
      {
        context.saveGState()
        let x = left ? line.minX : gap.maxX
        let width = left ? gap.minX - line.minX : line.maxX - gap.maxX
        context.clip(to: NSRect(x: x, y: line.minY, width: max(0, width), height: line.height))
        context.translateBy(x: left ? -gap.width / 2 : gap.width / 2, y: 0)
        super.draw(line)
        context.restoreGState()
      }
      NSColor.selectedContentBackgroundColor.setFill()
      NSBezierPath(roundedRect: gap.insetBy(dx: 1, dy: 0), xRadius: 4, yRadius: 4).fill()
      NSColor.alternateSelectedControlTextColor.setFill()
      NSRect(x: gap.midX - 7, y: gap.midY - 1.5, width: 14, height: 3).fill()
      NSRect(x: gap.midX - 1.5, y: gap.midY - 7, width: 3, height: 14).fill()
    }
  }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation
  {
    residue(sender) == nil ? super.draggingEntered(sender) : updateMarker(sender)
  }

  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation
  {
    residue(sender) == nil ? super.draggingUpdated(sender) : updateMarker(sender)
  }

  override func draggingExited(_ sender: NSDraggingInfo?)
  {
    marker = nil
    if let sender, residue(sender) != nil { return }
    super.draggingExited(sender)
  }

  override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool
  {
    residue(sender) == nil ? super.prepareForDragOperation(sender) : marker != nil
  }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool
  {
    guard let code = residue(sender) else { return super.performDragOperation(sender) }
    defer { marker = nil }
    switch marker
    {
    case let .replace(index, _): return replaceResidue?(code, index) == true
    case let .insert(offset, _): return insertResidue?(code, offset) == true
    case nil: return false
    }
  }

  override func concludeDragOperation(_ sender: NSDraggingInfo?)
  {
    marker = nil
    if let sender, residue(sender) != nil { return }
    super.concludeDragOperation(sender)
  }
}
