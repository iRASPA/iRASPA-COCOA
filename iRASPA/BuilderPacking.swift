import Cocoa
import simd
import iRASPAKit
import SymmetryKit

/// Snapshot only value types before running a placement search off the main thread.
struct BuilderPacking
{
  typealias Point = SIMD3<Double>
  typealias Invalid = CrystalCutSource.Invalid
  enum Mode: Int { case pack, adsorb, align, merge }

  struct Guest
  {
    let sites: [Point]  // Input coordinates expressed in the host frame.
    let count: Int
  }

  struct Placement
  {
    let component: Int
    let positions: [Point]
  }

  struct Output
  {
    var placements: [Placement] = []
    var freeFraction: Double?
    var trials = 0
  }

  var mode: Mode
  var cell: double3x3?
  var host: [Point]
  var anchor: Point?
  var guests: [Guest]
  var minimum = 2.0
  var seed: UInt64 = 42
  var angles = Point.zero
  var offset = Point.zero
  var randomRotation = true

  private struct Random
  {
    var state: UInt64
    mutating func uniform() -> Double
    {
      state = state &* 6364136223846793005 &+ 1442695040888963407
      return Double(state >> 11) / 9007199254740992
    }
    mutating func point() -> Point { Point(uniform(), uniform(), uniform()) }
    mutating func rotation() -> simd_quatd
    {
      let u = uniform(), a = 2 * Double.pi * uniform(), b = 2 * Double.pi * uniform()
      return simd_quatd(ix: sqrt(1-u)*sin(a), iy: sqrt(1-u)*cos(a), iz: sqrt(u)*sin(b), r: sqrt(u)*cos(b))
    }
  }

  /// In a skew cell a component-wise nearest image can miss a contact. Reciprocal
  /// row lengths bound the translations to check along each fractional axis.
  private struct Contacts
  {
    let cell: double3x3?
    let inverse: double3x3
    let extent: Point
    let square: Double
    let scale: Point
    var bins: [SIMD3<Int>: [Point]] = [:]

    init(cell: double3x3?, minimum: Double) throws
    {
      self.cell = cell
      square = minimum * minimum
      inverse = cell?.inverse ?? matrix_identity_double3x3
      let r = inverse.transpose
      extent = Point(simd_length(r[0]), simd_length(r[1]), simd_length(r[2])) * minimum
      guard extent.min() > 0, extent.max().isFinite, cell == nil || extent.max() <= 2 else
      { throw Invalid("The unit cell is too narrow for this cutoff.") }
      scale = cell == nil ? Point(repeating: 1 / minimum) : simd_clamp(floor(1 / extent), Point(repeating: 1), Point(repeating: 10000))
    }

    private func key(_ point: Point) -> SIMD3<Int>
    {
      let p = cell == nil ? point : fract(inverse * point)
      return SIMD3<Int>(floor(p * scale))
    }

    mutating func add(_ point: Point) { bins[key(point), default: []].append(point) }

    func close(_ delta: Point, imagesOnly: Bool = false) -> Bool
    {
      guard let cell else { return !imagesOnly && simd_length_squared(delta) < square }
      let f = inverse * delta
      let low = ceil(f - extent), high = floor(f + extent)
      if (high - low).min() < 0 { return false }
      for x in Int(low.x)...Int(high.x)
      {
        for y in Int(low.y)...Int(high.y)
        {
          for z in Int(low.z)...Int(high.z)
          {
            if imagesOnly && x == 0 && y == 0 && z == 0 { continue }
            let image = Point(Double(x),Double(y),Double(z))
            if simd_length_squared(cell * (f - image)) < square { return true }
          }
        }
      }
      return false
    }

    func overlaps(_ point: Point) -> Bool
    {
      let index = key(point)
      func neighbours(_ axis: Int) -> [Int]
      {
        let i = index[axis]
        if cell == nil { return [i-1, i, i+1] }
        let n = Int(scale[axis])
        return n < 3 ? Array(0..<n) : [(i+n-1)%n, i%n, (i+1)%n]
      }
      let ys = neighbours(1), zs = neighbours(2)
      for x in neighbours(0)
      {
        for y in ys
        {
          for z in zs
          {
            if let sites = bins[SIMD3(x,y,z)], sites.contains(where: { close(point - $0) }) { return true }
          }
        }
      }
      return false
    }
  }

  func generate() throws -> Output
  {
    guard !guests.isEmpty, (0.1...20).contains(minimum), abs(angles).max() <= 360,
          simd_length(angles).isFinite, simd_length(offset) < 1e5,
          guests.allSatisfy({ (1...2000).contains($0.count) && (1...512).contains($0.sites.count) }),
          guests.reduce(0, { $0 + $1.count * $1.sites.count }) <= 12000,
          host.allSatisfy({ simd_length($0) < 1e6 }), guests.allSatisfy({ $0.sites.allSatisfy { simd_length($0) < 1e6 } }) else
    { throw Invalid("Use 1–2,000 copies, ≤512 sites per guest, ≤12,000 added atoms, a 0.1–20 Å cutoff and rotations within ±360°.") }
    guard mode != .pack || cell != nil else { throw Invalid("Packing needs a periodic host.") }
    guard mode == .pack || guests.allSatisfy({ $0.count == 1 }) else { throw Invalid("Choose one copy per input for this operation.") }
    if let cell, !cell.determinant.isFinite || cell.determinant < 1e-8 { throw Invalid("Invalid host cell.") }
    var contacts = try Contacts(cell: cell, minimum: minimum)
    var result = Output()
    for point in host { contacts.add(point) }
    var rng = Random(state: seed)
    if mode == .pack, let cell
    {
      var probes = Random(state: seed ^ 0xfedcb)
      var free = 0
      for _ in 0..<1024
      {
        try Task.checkCancellation()
        if !contacts.overlaps(cell * probes.point()) { free += 1 }
      }
      result.freeFraction = Double(free) / 1024
    }
    let radians = angles * (.pi / 180)
    let rotation = simd_quatd(angle: radians.z, axis: Point(0,0,1)) *
      simd_quatd(angle: radians.y, axis: Point(0,1,0)) * simd_quatd(angle: radians.x, axis: Point(1,0,0))
    let center = anchor ?? host.reduce(.zero,+) / Double(max(1,host.count))
    guard simd_length(center) < 1e6 else { throw Invalid("Invalid selection center.") }
    let top = host.map(\.z).max() ?? 0
    var budget = 20_000_000
    for (index, guest) in guests.enumerated()
    {
      let centroid = guest.sites.reduce(.zero,+) / Double(guest.sites.count)
      let centered = guest.sites.map { $0 - centroid }
      for _ in 0..<guest.count
      {
        var placed = false
        for _ in 0..<(mode == .pack ? 1000 : 1)
        {
          try Task.checkCancellation()
          result.trials += 1
          guard result.trials <= 100000 else { break }
          let q = mode == .pack && randomRotation ? rng.rotation() : rotation
          let rotated = centered.map(q.act)
          var destination = center + offset
          switch mode
          {
          case .pack: destination = cell! * rng.point()
          case .merge: destination = centroid + offset
          case .align: break
          case .adsorb: destination.z = (anchor?.z ?? top) + offset.z - (rotated.map(\.z).min() ?? 0)
          }
          let positions = rotated.map { $0 + destination }
          if positions.contains(where: contacts.overlaps) { continue }
          if cell != nil
          {
            var collision = false
            for i in positions.indices
            {
              budget -= i + 1
              guard budget > 0 else { throw Invalid("Too many image checks. Reduce guest size or count.") }
              if positions[...i].contains(where: { contacts.close(positions[i] - $0, imagesOnly: true) })
              { collision = true; break }
            }
            if collision { continue }
          }
          for site in positions { contacts.add(site) }
          result.placements.append(Placement(component: index, positions: positions))
          placed = true
          break
        }
        guard placed else
        { throw Invalid("Overlap after \(result.placements.count) placements. Adjust the offset, cutoff or loading. No partial result saved.") }
      }
    }
    return result
  }
}

@MainActor
struct BuilderAssembly
{
  typealias Point = BuilderPacking.Point
  typealias Invalid = BuilderPacking.Invalid
  let host: Structure
  let sources: [Structure]
  let crystal: CrystalCutSource?
  let signatures: [UInt64]
  let hostElements: [Int]
  var request: BuilderPacking

  init(host: Structure, inputs: [(Structure, Int)], mode: BuilderPacking.Mode) throws
  {
    self.host = host
    sources = inputs.map { $0.0 }
    guard !inputs.isEmpty, sources.allSatisfy({ $0 !== host && $0.periodicDomain == nil }) else
    { throw Invalid("Add a separate finite molecule to the project and choose it as input.") }
    signatures = ([host] + sources).map(BuilderHistory.fingerprint)
    let tree = host.atomTreeController
    let leaves = tree.flattenedLeafNodes()
    let selected = Set(tree.selectedTreeNodes.flatMap { $0.flattenedLeafNodes() })
    var sites: [Point] = [], anchors: [Point] = []
    if host.periodicDomain != nil && !leaves.isEmpty
    {
      let source = try CrystalCutSource(host)
      crystal = source
      hostElements = source.sites.map(\.element)
      for site in source.sites
      {
        let p = source.cell * site.fractional
        sites.append(p)
        if selected.contains(leaves[site.parent]) { anchors.append(p) }
      }
    }
    else
    {
      crystal = nil
      hostElements = leaves.map { $0.representedObject.elementIdentifier }
      for leaf in leaves
      {
        let p = leaf.representedObject.position + host.cell.contentShift
        sites.append(p)
        if selected.contains(leaf) { anchors.append(p) }
      }
    }
    let center = host.cell.boundingBox.center
    let guests = inputs.map { source, count in
      let points = source.atomTreeController.flattenedLeafNodes().map { node -> Point in
        let world = source.absoluteCartesianScenePosition(for: node.representedObject.position, replicaPosition: .zero)
        return center + host.orientation.inverse.act(world - host.origin - center)
      }
      return BuilderPacking.Guest(sites: points, count: count)
    }
    // A selected adsorption site can straddle the unit-cell boundary.
    if let first = anchors.first, host.periodicDomain != nil
    {
      anchors = anchors.map { first + BuilderSite.displacement($0 - first, in: host) }
    }
    let anchor = anchors.isEmpty ? nil : anchors.reduce(.zero,+) / Double(anchors.count)
    request = BuilderPacking(mode: mode, cell: host.periodicDomain == nil ? nil : host.cell.unitCell,
                             host: sites, anchor: anchor, guests: guests)
  }

  func product(_ output: BuilderPacking.Output, document: iRASPADocument) throws -> Structure
  {
    guard signatures == ([host] + sources).map(BuilderHistory.fingerprint) else
    { throw Invalid("An input changed. Preview the assembly again.") }
    let latest = try BuilderAssembly(host: host, inputs: zip(sources, request.guests).map { ($0, $1.count) }, mode: request.mode)
    guard latest.request.host == request.host, latest.request.anchor == request.anchor,
          latest.request.guests.map(\.sites) == request.guests.map(\.sites) else
    { throw Invalid("The input positions or selection changed. Preview the assembly again.") }
    let result: Structure
    let name = host.displayName + " + " + sources.map(\.displayName).joined(separator: " + ")
    let flip = host.cell.contentFlip
    if let crystal, host.spaceGroupHallNumber != 1 || flip.x || flip.y || flip.z || host.cell.contentShift != .zero
    {
      // Asymmetric guests must not be repeated by the host's symmetry operators.
      let center = crystal.cell * Point(repeating: 0.5)
      let sites = request.host.enumerated().map {
        CrystalCutSource.Placement(source: $0.offset, position: $0.element - center, group: 0, fixed: false)
      }
      result = try crystal.structure(from: host, document: document, name: name, cell: SKCell(unitCell: crystal.cell),
                                     labels: [host.displayName], atoms: sites, boundary: .periodic)
    }
    else
    {
      result = Structure(clone: host)
      result.displayName = name
      if result.periodicDomain != nil && result.spaceGroupHallNumber != 1 { result.spaceGroupHallNumber = 1 }
    }
    let tree = result.atomTreeController
    let bonds = result.bondSetController
    tree.selectedTreeNodes = []
    tree.selectedTreeNode = nil
    bonds.selectedObjects = []
    let templates = sources.map { $0.atomTreeController.flattenedLeafNodes().map(\.representedObject) }
    var added: [Structure.BuilderBond] = []
    for (index, placement) in output.placements.enumerated()
    {
      let source = sources[placement.component]
      let title = "\(source.displayName) \(index + 1)"
      let parent = SKAsymmetricAtom(displayName: title, elementId: 6, uniqueForceFieldName: "C",
        position: .zero, charge: 0, color: .black, drawRadius: 0, bondDistanceCriteria: 0, occupancy: 1)
      parent.symmetryType = .container
      let group = SKAtomTreeNode(representedObject: parent, groupKind: .custom)
      var copies: [SKAsymmetricAtom: SKAsymmetricAtom] = [:]
      for (old, p) in zip(templates[placement.component], placement.positions)
      {
        let atom = SKAsymmetricAtom(atom: old)
        atom.fractional = result.isFractional
        atom.position = result.isFractional ? result.cell.convertToFractional(p) : p - result.cell.contentShift
        result.expandSymmetry(asymmetricAtom: atom)
        SKAtomTreeNode(representedObject: atom).append(inParent: group)
        copies[old] = atom
      }
      tree.insertNode(group, atArrangedObjectIndexPath: IndexPath(index: tree.rootNodes.count))
      for edge in source.bondSetController.arrangedObjects
      {
        guard let a = copies[edge.atom1], let b = copies[edge.atom2],
              let first = a.copies.first, let second = b.copies.first else { throw Invalid("Invalid guest bond.") }
        var bond = Structure.BuilderBond(a,b)
        bond.bondType = edge.bondType
        bond.isVisible = edge.isVisible
        let d = BuilderSite.cartesian(first.position - second.position, in: result)
        let external = simd_length(d - BuilderSite.displacement(d, in: result)) > 1e-6
        bond.copies = [SKBondNode(atom1: first, atom2: second, boundaryType: external ? .external : .internal)]
        added.append(bond)
      }
    }
    tree.tag()
    tree.updateFilteredNodes()
    bonds.arrangedObjects.append(contentsOf: added)
    bonds.tag()
    result.reComputeBoundingBox()
    result.recomputeDensityProperties()
    let inputs = zip(sources, request.guests).map { "\($1.count) × \($0.displayName)" }.joined(separator: ", ")
    let operation = ["Pack unit cell","Adsorb above +Z","Align centers","Merge scene positions"][request.mode.rawValue]
    let settings = request.mode == .pack ? "Seed \(request.seed)" :
      "Offset \(request.offset.x), \(request.offset.y), \(request.offset.z) Å"
    let orientation = request.mode == .pack && request.randomRotation ? "Random orientation" :
      "XYZ rotation \(request.angles.x), \(request.angles.y), \(request.angles.z)°"
    BuilderHistory.record("\(operation) · \(host.displayName)\n\(inputs)\nMinimum \(request.minimum) Å · \(settings)\n\(orientation)", on: result)
    return result
  }
}

final class BuilderPackingPanel: NSStackView, NSTextFieldDelegate
{
  private weak var tabs: MaterialsBuilderTabViewController?
  private let host: Structure
  private let modes = NSPopUpButton()
  private let input = NSPopUpButton()
  private let count = NSTextField(string: "1")
  private let minimum = NSTextField(string: "2.0")
  private let seed = NSTextField(string: "42")
  private let random = NSButton(checkboxWithTitle: "Random orientation", target: nil, action: nil)
  private let angles = (0..<3).map { _ in NSTextField(string: "0") }
  private let offset = ["0","0","3"].map { NSTextField(string: $0) }
  private let summary = NSTextField(wrappingLabelWithString: "")
  private let components = NSTextField(labelWithString: "")
  private weak var overlay: BuilderPreview?
  private lazy var create = NSButton(title: "Build in New Scene", target: self, action: #selector(build))
  private var counts: [Int: Int] = [:]
  private var pending: Task<Void, Never>?
  private var preview: (BuilderAssembly, BuilderPacking.Output)?
  private var mode: BuilderPacking.Mode { BuilderPacking.Mode(rawValue: modes.indexOfSelectedItem) ?? .pack }

  init(tabs: MaterialsBuilderTabViewController, host: Structure)
  {
    self.tabs = tabs
    self.overlay = tabs.activeBuilder?.preview
    self.host = host
    super.init(frame: .zero)
    orientation = .vertical
    spacing = 6
    modes.addItems(withTitles: ["Pack unit cell","Adsorb above +Z","Align centers","Merge scene positions"])
    modes.autoenablesItems = false
    modes.item(at: 0)?.isEnabled = host.periodicDomain != nil
    modes.selectItem(at: host.periodicDomain == nil ? 1 : 0)
    modes.target = self
    modes.action = #selector(modeChanged)
    random.state = .on
    random.target = self
    random.action = #selector(invalidate)
    for (i, guest) in tabs.inputs.enumerated() where guest !== host && guest.periodicDomain == nil && !guest.atomTreeController.rootNodes.isEmpty
    {
      input.addItem(withTitle: "\(i + 1)  \(guest.displayName)")
      input.lastItem?.representedObject = guest
    }
    input.target = self
    input.action = #selector(inputChanged)
    input.widthAnchor.constraint(equalToConstant: 188).isActive = true
    input.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    for field in [count, minimum, seed] + angles + offset
    {
      field.widthAnchor.constraint(equalToConstant: 55).isActive = true
      field.delegate = self
    }
    func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }
    func row(_ views: NSView...) { addArrangedSubview(NSStackView(views: views)) }
    row(label("Operation"), modes)
    row(input, label("Copies"), count, NSButton(title: "Set", target: self, action: #selector(commitCount)))
    components.lineBreakMode = .byTruncatingMiddle
    components.font = .systemFont(ofSize: 11)
    row(components)
    row(label("Minimum Å"), minimum, label("Seed"), seed, random)
    row(label("Rotation XYZ °"), angles[0], angles[1], angles[2])
    row(label("Offset XYZ Å"), offset[0], offset[1], offset[2])
    for label in [summary, components]
    {
      label.widthAnchor.constraint(equalToConstant: 388).isActive = true
      label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    summary.font = .systemFont(ofSize: 11)
    summary.preferredMaxLayoutWidth = 388
    summary.maximumNumberOfLines = 3
    summary.heightAnchor.constraint(equalToConstant: 44).isActive = true
    addArrangedSubview(summary)
    row(NSButton(title: "Cancel", target: self, action: #selector(cancelPacking)),
        NSButton(title: "Preview", target: self, action: #selector(generate)), create)
    modeChanged()
  }

  required init?(coder: NSCoder) { fatalError("Programmatic packing panel") }
  deinit { pending?.cancel() }

  @objc private func cancelPacking() { tabs?.commonTools.closePanel() }

  func dismiss()
  {
    pending?.cancel()
    overlay?.packingProduct = nil
    overlay = nil
  }

  @objc private func modeChanged()
  {
    counts.removeAll()
    count.stringValue = "1"
    offset[2].stringValue = mode == .adsorb ? "3" : "0"
    invalidate()
  }

  @objc private func inputChanged()
  {
    count.stringValue = String(counts[input.indexOfSelectedItem] ?? 1)
    invalidate()
  }

  func controlTextDidChange(_ notification: Notification) { invalidate() }

  @objc private func invalidate()
  {
    pending?.cancel()
    create.isEnabled = false
    overlay?.packingProduct = nil
    preview = nil
    random.isEnabled = mode == .pack
    count.isEnabled = mode == .pack
    seed.isEnabled = mode == .pack
    for field in angles { field.isEnabled = mode != .pack || random.state == .off }
    for field in offset { field.isEnabled = mode != .pack }
    let items = counts.keys.sorted().map { "\(counts[$0]!) × \(input.item(at: $0)!.title)" }
    components.stringValue = items.isEmpty ? "Preview uses the current input. Set adds it to a mixture." : items.joined(separator: "  ·  ")
    components.toolTip = components.stringValue
    summary.textColor = .secondaryLabelColor
    if input.numberOfItems == 0 { summary.stringValue = "Add a visible molecule in Scenes to use as an input."; return }
    switch mode
    {
    case .pack: summary.stringValue = "Set copies for each guest. Set zero to remove a guest. Minimum distance includes periodic images."
    case .merge: summary.stringValue = "Preserve scene positions, then rotate each input around its center and apply the offset."
    case .align: summary.stringValue = "Align the guest centroid with the selected atoms or host centroid, then apply the offset."
    case .adsorb: summary.stringValue = "Set the gap above selected atoms or the top of the host with Z. X and Y offset the center."
    }
  }

  @objc private func commitCount() { _ = setCount() }

  private func setCount() -> Bool
  {
    invalidate()
    guard input.indexOfSelectedItem >= 0 else { return false }
    guard let n = Int(count.stringValue), (0...2000).contains(n) else
    { summary.stringValue = "Enter 0–2,000 copies."; return false }
    counts[input.indexOfSelectedItem] = n == 0 ? nil : n
    invalidate()
    return true
  }

  @objc private func generate()
  {
    guard setCount(), let tabs, tabs.activeStructure === host else { return }
    do
    {
      let inputs = counts.keys.sorted().map { (input.item(at: $0)!.representedObject as! Structure, counts[$0]!) }
      var assembly = try BuilderAssembly(host: host, inputs: inputs, mode: mode)
      func point(_ fields: [NSTextField]) -> SIMD3<Double>
      {
        SIMD3(fields[0].builderNumber ?? .nan, fields[1].builderNumber ?? .nan, fields[2].builderNumber ?? .nan)
      }
      assembly.request.minimum = minimum.builderNumber ?? .nan
      if mode == .pack
      {
        guard let value = UInt64(seed.stringValue) else { throw BuilderPacking.Invalid("Enter a nonnegative integer seed.") }
        assembly.request.seed = value
      }
      else { assembly.request.offset = point(offset) }
      assembly.request.randomRotation = random.state == .on
      if angles[0].isEnabled { assembly.request.angles = point(angles) }
      let request = assembly.request
      summary.stringValue = "Checking contacts…"
      let worker = Task.detached(priority: .userInitiated) { try request.generate() }
      pending = Task { [weak self, assembly] in
        let result = await withTaskCancellationHandler(operation: { await worker.result }, onCancel: { worker.cancel() })
        guard !Task.isCancelled else { return }
        do { self?.display(assembly, try result.get()) }
        catch { self?.showError(error) }
      }
    }
    catch { showError(error) }
  }

  private func showError(_ error: Error)
  {
    summary.stringValue = error.localizedDescription
    summary.textColor = .systemRed
  }

  private func display(_ assembly: BuilderAssembly, _ output: BuilderPacking.Output)
  {
    guard let tabs, tabs.activeStructure === host, let overlay, overlay === tabs.activeBuilder?.preview else { return }
    guard assembly.signatures == ([host] + assembly.sources).map(BuilderHistory.fingerprint) else
    { showError(BuilderPacking.Invalid("An input changed. Preview the assembly again.")); return }
    let request = assembly.request
    let center = request.cell.map { $0 * SIMD3<Double>(repeating: 0.5) } ?? .zero
    var positions = request.host.map { $0 - center }
    var elements = assembly.hostElements
    var occupancies = assembly.crystal?.sites.map(\.occupancy)
      ?? host.atomTreeController.flattenedLeafNodes().map(\.representedObject.occupancy)
    var colors = Array(repeating: NSColor.secondaryLabelColor, count: positions.count)
    let palette: [NSColor] = [.systemOrange, .systemTeal, .systemPurple, .systemBlue]
    let templates = assembly.sources.map { $0.atomTreeController.flattenedLeafNodes().map(\.representedObject) }
    var mass = 0.0
    for item in output.placements
    {
      for (atom, p) in zip(templates[item.component], item.positions)
      {
        positions.append(p - center)
        elements.append(atom.elementIdentifier)
        occupancies.append(atom.occupancy)
        colors.append(palette[item.component % palette.count])
        mass += PredefinedElements.sharedInstance.elementSet[atom.elementIdentifier].mass * atom.occupancy
      }
    }
    overlay.packingProduct = BuilderProduct(positions: positions, elements: elements,
      cell: request.cell, colors: colors, occupancies: occupancies)
    var text = "\(output.placements.count) molecules  ·  \(output.trials) attempts"
    if let cell = request.cell
    {
      text += String(format: "  ·  Guest density %.4f g/cm³", 1.66053906660 * mass / cell.determinant)
    }
    if let fraction = output.freeFraction { text += String(format: "\n%.1f%% of sampled points clear the host cutoff.", 100 * fraction) }
    summary.stringValue = text
    preview = (assembly, output)
    create.isEnabled = true
  }

  @objc private func build()
  {
    guard let tabs, tabs.activeStructure === host, let (assembly, output) = preview,
          let document = tabs.renderer?.windowController?.currentDocument else { return }
    do
    {
      guard assembly.sources.allSatisfy({ source in tabs.inputs.contains { $0 === source } }) else
      { throw BuilderPacking.Invalid("An input is no longer available.") }
      let result = try assembly.product(output, document: document)
      guard tabs.insertDerivedStructure(result) else { throw BuilderPacking.Invalid("Open the scene list to add the assembly.") }
    }
    catch { showError(error) }
  }
}
