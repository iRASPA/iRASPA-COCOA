import Cocoa
import simd
import struct MathKit.Bool3
import iRASPAKit
import SymmetryKit

/// A value snapshot of one physical unit cell. Display replicas must not
/// multiply the cut, and the original atom tree must stay untouched.
struct CrystalCutSource: Equatable
{
  struct Invalid: LocalizedError
  {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
  }

  struct Site: Equatable
  {
    let parent: Int
    let element: Int
    let occupancy: Double
    let charge: Double
    let fractional: SIMD3<Double>
  }
  let cell: double3x3
  let sites: [Site]
  let rotations: [double3x3]

  init(_ structure: Structure) throws
  {
    guard let domain = structure.periodicDomain else { throw Invalid("Select a periodic crystal.") }
    let lattice = structure.cell
    cell = lattice.unitCell
    guard cell.determinant.isFinite, cell.determinant > 1e-8, lattice.perpendicularWidths.min() >= 0.1,
          (0..<3).allSatisfy({ simd_length(lattice.unitCell[$0]) <= 10000 }) else
    { throw Invalid("Select a crystal with a valid right-handed cell.") }
    // Point operations, without repeated rotations from centering translations.
    var unique: [double3x3] = []
    let flip = lattice.contentFlip
    let axes = double3x3(diagonal: SIMD3<Double>(flip.x ? -1 : 1, flip.y ? -1 : 1, flip.z ? -1 : 1))
    for op in domain.spaceGroup.symmetryOperationsFractional()
    {
      let rotation = axes * op.rotation * axes
      if !unique.contains(rotation) { unique.append(rotation) }
    }
    rotations = unique
    let atoms = structure.atomTreeController.flattenedLeafNodes().map(\.representedObject)
    var expanded: [Site] = []
    for (index, atom) in atoms.enumerated()
    {
      let fractional = domain.isFractional ? atom.position : lattice.inverseUnitCell * atom.position
      let images: [SIMD3<Double>]
      if atom.copies.isEmpty
      {
        images = domain.spaceGroup.listOfSymmetricPositions(fractional)
      }
      else
      {
        images = atom.copies.filter { $0.type == .copy }.map {
          domain.isFractional ? $0.position : lattice.inverseUnitCell * $0.position
        }
      }
      // Special positions may have coincident images before a bond search.
      // Keep distinct parents so disordered occupancies are preserved.
      var seen = Set<SIMD3<Int>>()
      for image in images
      {
        guard simd_length(image).isFinite else { throw Invalid("A source position is invalid.") }
        let shift = lattice.contentShift
        let one = SIMD3<Double>(repeating: 1)
        let position: SIMD3<Double>
        if domain.isFractional
        {
          position = fract(SIMD3<Double>.flip(v: fract(image), flip: lattice.contentFlip, boundary: one) + shift)
        }
        else
        {
          let shifted = fract(image + lattice.inverseUnitCell * shift)
          position = fract(SIMD3<Double>.flip(v: shifted, flip: lattice.contentFlip, boundary: one))
        }
        guard simd_length(position).isFinite else { throw Invalid("The cell shift is invalid.") }
        let key = SIMD3<Int>(round(position * 1e7)) % 10_000_000
        if seen.insert(key).inserted
        {
          expanded.append(Site(parent: index, element: atom.elementIdentifier, occupancy: atom.occupancy,
                               charge: atom.charge, fractional: position))
        }
      }
    }
    guard !expanded.isEmpty else { throw Invalid("Select a crystal containing atoms.") }
    sites = expanded
  }
}

extension CrystalCutSource
{
  struct Placement
  {
    let source: Int
    let position: SIMD3<Double>
    let group: Int
    let fixed: Bool
  }

  enum Boundary { case isolated, slab, periodic }

  @MainActor private func siteParents(in original: Structure) throws -> [SKAsymmetricAtom]
  {
    guard try CrystalCutSource(original) == self else
    { throw Invalid("The source changed. Review the updated preview.") }
    let parents = original.atomTreeController.flattenedLeafNodes().map(\.representedObject)
    return sites.map { parents[$0.parent] }
  }

  /// For a two-material cut, indices into the second source follow the first source's sites.
  @MainActor func structure(from original: Structure, document: iRASPADocument, name: String, cell: SKCell?,
                            labels: [String], atoms: [Placement], boundary: Boundary,
                            second: (CrystalCutSource, Structure)? = nil) throws -> Structure
  {
    var parents = try siteParents(in: original)
    if let (snapshot, other) = second { parents += try snapshot.siteParents(in: other) }
    let structure = cell == nil ? Structure.molecule(name: name) : Structure.crystal(name: name)
    if let cell { structure.cell = cell }
    structure.structureMaterialType = original.structureMaterialType
    structure.atomForceFieldIdentifier = original.atomForceFieldIdentifier
    structure.atomColorSchemeIdentifier = original.atomColorSchemeIdentifier
    let groups = labels.map { label -> SKAtomTreeNode in
      let container = SKAsymmetricAtom(displayName: label, elementId: 6, uniqueForceFieldName: "C",
                                       position: .zero, charge: 0, color: .black, drawRadius: 0,
                                       bondDistanceCriteria: 0, occupancy: 1)
      container.symmetryType = .container
      return SKAtomTreeNode(representedObject: container, groupKind: .custom)
    }
    for (i,site) in atoms.enumerated()
    {
      let atom = SKAsymmetricAtom(atom: parents[site.source])
      atom.fractional = cell != nil
      if let cell
      {
        let fractional = cell.inverseUnitCell * site.position + SIMD3<Double>(repeating: 0.5)
        // Round off a tiny negative residual at a cell edge without
        // shifting all the other sites or the vacuum midpoint.
        atom.position = SIMD3(abs(fractional.x) < 1e-10 ? 0 : fractional.x,
                              abs(fractional.y) < 1e-10 ? 0 : fractional.y, fractional.z)
      }
      else { atom.position = site.position }
      atom.serialNumber = i + 1
      let fixed = site.fixed
      atom.isFixed = Bool3(fixed, fixed, fixed)
      SKAtomTreeNode(representedObject: atom).append(inParent: groups[site.group])
    }
    let tree = structure.atomTreeController
    tree.rootNodes = groups
    structure.expandSymmetry()
    tree.tag()
    tree.updateFilteredNodes()
    structure.setRepresentationStyle(style: .licorice, colorSets: document.colorSets)
    structure.setRepresentationForceField(forceField: original.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets)
    structure.reComputeBoundingBox()
    // Never connect the two free faces across the vacuum, even for species
    // with unusually large bond-distance criteria.
    let bonds = structure.computeBonds()
    structure.bondSetController.bonds = bonds.filter {
      if cell == nil || boundary == .periodic { return true }
      if boundary == .isolated { return $0.boundaryType == .internal }
      return abs($0.atom1.position.z - $0.atom2.position.z) <= 0.5
    }
    structure.bondSetController.tag()
    tree.tag()
    if cell != nil { structure.recomputeDensityProperties() }
    return structure
  }
}

/// Keep the same bulk source selected when a newly inserted cut becomes active.
class CrystalCutBuilderViewController: NSViewController, StructureBuilder
{
  private(set) weak var tabs: MaterialsBuilderTabViewController?
  private(set) weak var selectedSource: Structure?
  private weak var previousSelection: Structure?
  weak var lastInsertion: Structure?
  let picker = NSPopUpButton()
  let source = NSPopUpButton()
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
    tabs = nil
    previousSelection = nil
    selectedSource = nil
    source.removeAllItems()
  }

  static func field(_ name: String, _ text: String) -> NSTextField
  {
    let field = NSTextField(string: text)
    field.placeholderString = name
    field.setAccessibilityLabel(name)
    field.widthAnchor.constraint(equalToConstant: 55).isActive = true
    return field
  }

  func row(_ views: NSView...) -> NSStackView { NSStackView(views: views) }
  func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

  override func viewDidLoad()
  {
    super.viewDidLoad()
    picker.setAccessibilityLabel("Builder")
    source.setAccessibilityLabel("Source crystal")
    source.target = self
    source.action = #selector(selectSource)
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
    updateSource(reset: old !== selectedSource)
  }

  @objc private func selectSource()
  {
    selectedSource = source.selectedItem?.representedObject as? Structure
    updateSource(reset: true)
  }

  func updateSource(reset: Bool) {}
  @objc func done() { tabs?.renderer?.closeBuilder() }
}
