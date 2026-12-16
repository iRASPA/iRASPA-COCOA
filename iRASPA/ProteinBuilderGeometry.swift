import Cocoa
import simd
import iRASPAKit
import SymmetryKit

/// An idealized, single-chain model. Edits refer to zero-based sequence positions.
struct ProteinRecipe
{
  struct Invalid: LocalizedError
  {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
  }

  enum Format: String, CaseIterable
  {
    case letters = "One-letter / FASTA", triplets = "Three-letter"
  }

  enum Shape: String, CaseIterable
  {
    case helix = "α-Helix", strand = "β-Strand", extended = "Extended", coil = "Random coil"
  }

  enum AminoEnd: String, CaseIterable
  {
    case charged = "Protonated (+1)", neutral = "Neutral", acetyl = "Acetyl (ACE)"
  }

  enum CarboxylEnd: String, CaseIterable
  {
    case charged = "COO⁻", neutral = "COOH", amide = "Amide (NH₂)"
  }

  enum Rotamer: Int, CaseIterable
  {
    case minus = -60, trans = 180, plus = 60
    static func available(for code: String) -> Bool { !["GLY", "ALA", "PRO"].contains(code) }
  }

  struct Angles: Equatable
  {
    var phi: Double
    var psi: Double
    var omega: Double = 180
  }

  static let codes = SKAminoAcidIdealGeometry.replaceableResidueCodes
  static let limit = 512
  private static let byLetter = Dictionary(uniqueKeysWithValues: codes.map { (ProteinStripSupport.aminoAcidLetters[$0]!, $0) })

  static func parse(_ text: String, format: Format) throws -> [String]
  {
    var input = text.trimmingCharacters(in: .whitespacesAndNewlines)[...]
    if format == .letters, input.first == ">"
    {
      input = input.drop(while: { !$0.isNewline })
      guard !input.contains(">") else { throw Invalid("Enter a single FASTA record.") }
    }
    let tokens = input.split { $0.isWhitespace || (format == .triplets && ($0 == "," || $0 == "-")) }
    var result: [String] = []
    for token in tokens
    {
      switch format
      {
      case .letters:
        for c in token
        {
          guard c.isASCII, let code = byLetter[c.uppercased()] else
          { throw Invalid("Unknown amino acid ‘\(c)’ at position \(result.count + 1).") }
          result.append(code)
          if result.count > limit { throw Invalid("Enter up to \(limit) residues.") }
        }
      case .triplets:
        guard token.count == 3, codes.contains(token.uppercased()) else
        { throw Invalid("Use three-letter codes separated by spaces, commas or hyphens.") }
        result.append(token.uppercased())
        if result.count > limit { throw Invalid("Enter up to \(limit) residues.") }
      }
    }
    guard !result.isEmpty else { throw Invalid("Enter an amino acid sequence.") }
    return result
  }

  var residues: [String]
  var shape: Shape = .helix
  var seed: UInt64 = 42
  var aminoEnd: AminoEnd = .charged
  var carboxylEnd: CarboxylEnd = .charged
  var overrides: [Int: Angles] = [:]
  var rotamers: [Int: Rotamer] = [:]

  func angles(at i: Int) -> Angles
  {
    if let custom = overrides[i] { return custom }
    switch shape
    {
    case .helix: return Angles(phi: -57, psi: -47)
    case .strand: return Angles(phi: -135, psi: 135)
    case .extended: return Angles(phi: -180, psi: 180)
    case .coil:
      // Stable per position so a change of residue doesn't reshuffle the chain.
      var value = seed &+ UInt64(i + 1) &* 0x9E3779B97F4A7C15
      value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
      value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
      let samples = [Angles(phi: -65, psi: -35), Angles(phi: -75, psi: 145),
                     Angles(phi: -120, psi: 130), Angles(phi: -90, psi: 5)]
      return samples[Int((value ^ (value >> 31)) % UInt64(samples.count))]
    }
  }

  func geometry() throws -> ProteinGeometry
  {
    guard (1...Self.limit).contains(residues.count) else { throw Invalid("Enter 1–\(Self.limit) residues.") }
    var geometry = ProteinGeometry()
    for (i, code) in residues.enumerated()
    {
      try Task.checkCancellation()
      let angles = angles(at: i)
      guard [angles.phi, angles.psi, angles.omega].allSatisfy({ (-180...180).contains($0) }) else
      { throw Invalid("Enter angles between −180° and 180°.") }
      guard Self.codes.contains(code), let ideal = SKAminoAcidIdealGeometry.idealCoordinates(for: code) else
      { throw Invalid("Missing ideal geometry for \(code).") }
      geometry.append(code, ideal: ideal, index: i, recipe: self)
    }
    let check = ProteinClashCheck(elements: geometry.atoms.map(\.element),
                                  edges: geometry.bonds.map { ($0.a, $0.b) })
    geometry.contacts = try check.evaluate(geometry.atoms.map(\.position))
    return geometry
  }

  /// A new chain has an explicit backbone preset. Only try alternatives
  /// for the edited side chain, leaving user-selected angles intact.
  func preview(choosingRotamerAt index: Int?) throws -> (ProteinGeometry, [Int: Rotamer])
  {
    var best = try geometry()
    var selected = rotamers
    if let index, residues.indices.contains(index), Rotamer.available(for: residues[index]),
       best.clashes.contains(where: { best.atoms[$0].number == index + 1 })
    {
      for rotamer in Rotamer.allCases where rotamer != (rotamers[index] ?? .minus)
      {
        var trial = self
        trial.rotamers[index] = rotamer
        let candidate = try trial.geometry()
        if candidate.contacts.improves(on: best.contacts)
        {
          best = candidate
          selected = trial.rotamers
          if best.clashes.isEmpty { break }
        }
      }
    }
    return (best, selected)
  }
}

/// One definition for both preview modes. Each pair is visited once, even
/// when both atoms are hidden by the ribbon representation.
struct ProteinClashes
{
  var atoms: Set<Int> = []
  var pairs = 0
  var overlap = 0.0

  func improves(on other: ProteinClashes) -> Bool
  {
    pairs < other.pairs || (pairs == other.pairs && overlap + 1e-8 < other.overlap)
  }
}

struct ProteinClashCheck
{
  static let cutoff = 2.1
  private let heavy: [Int]
  private let neighbors: [Set<Int>]
  private let alternates: [Character]

  init(elements: [Int], edges: [(Int, Int)], alternates: [Character] = [])
  {
    heavy = elements.indices.filter { elements[$0] != 1 }
    var graph = Array(repeating: Set<Int>(), count: elements.count)
    for (a, b) in edges { graph[a].insert(b); graph[b].insert(a) }
    neighbors = graph
    self.alternates = alternates
  }

  func evaluate(_ positions: [SIMD3<Double>]) throws -> ProteinClashes
  {
    let cutoff = Self.cutoff
    var result = ProteinClashes()
    var cells: [SIMD3<Int>: [Int]] = [:]
    for i in heavy
    {
      if i.isMultiple(of: 64) { try Task.checkCancellation() }
      let p = positions[i] / cutoff
      guard let x = Int(exactly: floor(p.x)), let y = Int(exactly: floor(p.y)), let z = Int(exactly: floor(p.z))
      else { throw ProteinRecipe.Invalid("Invalid coordinates for clash detection.") }
      let key = SIMD3<Int>(x, y, z)
      for offset in Self.offsets
      {
        guard let nearby = cells[key &+ offset] else { continue }
        for j in nearby
        {
          let d2 = simd_distance_squared(positions[j], positions[i])
          guard d2 < cutoff * cutoff, !neighbors[i].contains(j),
                neighbors[i].isDisjoint(with: neighbors[j]) else { continue }
          if !alternates.isEmpty, !alternates[i].isWhitespace, !alternates[j].isWhitespace,
             alternates[i] != alternates[j] { continue }
          result.atoms.insert(i)
          result.atoms.insert(j)
          result.pairs += 1
          let overlap = cutoff - sqrt(d2)
          result.overlap += overlap * overlap
        }
      }
      cells[key, default: []].append(i)
    }
    return result
  }

  private static let offsets: [SIMD3<Int>] = {
    var offsets: [SIMD3<Int>] = []
    for x in -1...1 { for y in -1...1 { for z in -1...1 { offsets.append(SIMD3(x,y,z)) } } }
    return offsets
  }()
}

struct ProteinGeometry
{
  typealias Point = SIMD3<Double>
  typealias Bond = SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>
  struct Atom
  {
    let name: String
    let element: Int
    let position: Point
    let residue: String
    let number: Int
    var charge: Double = 0
    var cap: Bool { residue == "ACE" || residue == "NH2" }
    var backbone: Bool { !cap && ["N", "CA", "C", "O"].contains(name) }
  }

  private(set) var atoms: [Atom] = []
  private(set) var bonds: [(a: Int, b: Int, type: Bond.SKBondType)] = []
  fileprivate(set) var contacts = ProteinClashes()
  var clashes: Set<Int> { contacts.atoms }
  private var previous: (n: Point, ca: Point, carbon: Int)?

  /// The x axis follows b→c. The projection of a defines zero dihedral.
  private func place(_ a: Point, _ b: Point, _ c: Point, _ local: Point, _ degrees: Double) -> Point
  {
    let x = simd_normalize(c - b)
    let z = simd_normalize(simd_cross(b - a, x))
    let y = simd_cross(z, x)
    let offset = x * local.x + y * local.y + z * local.z
    return c + simd_quatd(angle: degrees * .pi / 180, axis: x).act(offset)
  }

  private func next(_ a: Point, _ b: Point, _ c: Point, _ length: Double, _ angle: Double, _ torsion: Double) -> Point
  {
    let radians = angle * .pi / 180
    return place(a, b, c, Point(-cos(radians), sin(radians), 0) * length, torsion)
  }

  /// SymmetryKit stores the distal atoms in successive local χ frames.
  /// Branches and whole planar rings share the frame of their attachment.
  private func sideChain(_ code: String, _ ideal: [String: Point], _ chi: ProteinRecipe.Rotamer,
                         _ coordinates: inout [String: Point])
  {
    guard let localCB = ideal["CB"] else { return }
    let ca = coordinates["CA"]!, n = coordinates["N"]!
    // The residue frame is centered at CA, with C on +x and N in the xy plane.
    let x = simd_normalize(coordinates["C"]! - ca)
    let z = simd_normalize(simd_cross(x, n - ca))
    let cb = ca + double3x3(columns: (x, simd_cross(z, x), z)) * localCB
    coordinates["CB"] = cb
    let pivots: [String]
    switch code
    {
    case "ARG": pivots = ["CG", "CD", "NE"]
    case "LYS": pivots = ["CG", "CD", "CE"]
    case "MET": pivots = ["CG", "SD"]
    case "GLU", "GLN": pivots = ["CG", "CD"]
    case "ILE": pivots = ["CG1"]
    case "ALA", "CYS", "SER", "THR", "VAL": pivots = []
    default: pivots = ["CG"]
    }
    var a = n, b = ca, c = cb
    // Fixed proline pucker closes the CD–N bond at 1.47 Å with these templates.
    var angle = code == "PRO" ? -20.0 : Double(chi.rawValue)
    if code == "ILE" { coordinates["CG2"] = place(a, b, c, ideal["CG2"]!, angle) }
    for pivot in pivots
    {
      let p = place(a, b, c, ideal[pivot]!, angle)
      coordinates[pivot] = p
      (a, b, c) = (b, c, p)
      angle = 180
    }
    switch code
    {
    case "PRO": angle = 28
    case "PHE", "HIS", "TRP", "TYR": angle = 90
    case "ASP", "ASN", "GLU", "GLN": angle = -30
    default: break
    }
    for (name, local) in ideal where coordinates[name] == nil
    {
      coordinates[name] = place(a, b, c, local, angle)
    }
  }

  fileprivate mutating func append(_ code: String, ideal: [String: Point], index i: Int, recipe: ProteinRecipe)
  {
    let angles = recipe.angles(at: i)
    let localN = ideal["N"]!, localC = ideal["C"]!
    var n = localN, ca = Point.zero, c = localC
    if let previous
    {
      let last = atoms[previous.carbon].position
      let prior = recipe.angles(at: i - 1)
      n = next(previous.n, previous.ca, last, 1.329, 116.2, prior.psi)
      ca = next(previous.ca, last, n, simd_length(localN), 121.7, prior.omega)
      let nCaC = acos(localN.x / simd_length(localN)) * 180 / .pi
      c = next(last, n, ca, localC.x, nCaC, angles.phi)
    }
    let terminal = i + 1 == recipe.residues.count
    let carboxylate = terminal && recipe.carboxylEnd == .charged
    let o = next(n, ca, c, carboxylate ? 1.25 : 1.231, 120.8, angles.psi + 180)
    var coordinates = ["N": n, "CA": ca, "C": c, "O": o]
    sideChain(code, ideal, recipe.rotamers[i] ?? .minus, &coordinates)
    var ids: [String: Int] = [:]
    let names = ["N", "CA", "C", "O"] + coordinates.keys.filter { !["N","CA","C","O"].contains($0) }.sorted()
    for name in names
    {
      ids[name] = atoms.count
      let definition = SKElement.residueDefinitions[code + "+" + name]!
      atoms.append(Atom(name: name, element: SKElement.atomicNumber(forSymbol: definition.element)!,
                        position: coordinates[name]!, residue: code, number: i + 1))
    }
    if let previous { bonds.append((previous.carbon, ids["N"]!, .partial_double)) }
    var connected = Set<SIMD2<Int>>()
    for name in names
    {
      for other in SKElement.residueDefinitions[code + "+" + name]!.bondedAtoms
      {
        guard let j = ids[other], let k = ids[name] else { continue }
        guard connected.insert(SIMD2(min(j,k), max(j,k))).inserted else { continue }
        var order: Bond.SKBondType = .single
        let pair = Set([name, other])
        if pair.contains("O") { order = carboxylate ? .partial_double : .double }
        else if (code == "ASN" && pair.contains("OD1")) || (code == "GLN" && pair.contains("OE1")) { order = .double }
        else if (code == "ASP" && pair.contains(where: { $0.hasPrefix("OD") })) ||
                (code == "GLU" && pair.contains(where: { $0.hasPrefix("OE") })) ||
                (code == "ARG" && pair.contains("CZ")) ||
                (["HIS", "PHE", "TRP", "TYR"].contains(code) && pair.isDisjoint(with: ["N","CA","CB","OH"]))
        { order = .partial_double }
        bonds.append((k, j, order))
      }
    }
    if i == 0 { aminoEnd(recipe.aminoEnd, ids, angles.phi) }
    if terminal { carboxylEnd(recipe.carboxylEnd, ids, angles.psi) }
    previous = (n, ca, ids["C"]!)
  }

  @discardableResult
  private mutating func attach(_ name: String, _ element: Int, at position: Point, to parent: Int,
                               cap: String? = nil, order: Bond.SKBondType = .single) -> Int
  {
    let source = atoms[parent]
    let number = cap.map { $0 == "ACE" ? 0 : source.number + 1 } ?? source.number
    bonds.append((parent, atoms.count, order))
    atoms.append(Atom(name: name, element: element, position: position, residue: cap ?? source.residue, number: number))
    return atoms.count - 1
  }

  private mutating func aminoEnd(_ end: ProteinRecipe.AminoEnd, _ ids: [String: Int], _ phi: Double)
  {
    let index = ids["N"]!
    let c = atoms[ids["C"]!].position, ca = atoms[ids["CA"]!].position, n = atoms[index].position
    let ring = ids["CD"].flatMap { atoms[index].residue == "PRO" ? atoms[$0].position : nil }
    if end == .acetyl
    {
      let carbon = ring.map { n - 1.329 * simd_normalize(simd_normalize($0 - n) + simd_normalize(ca - n)) }
        ?? next(c, ca, n, 1.329, 121.7, phi)
      let ace = attach("C", 6, at: carbon, to: index, cap: "ACE", order: .partial_double)
      attach("O", 8, at: next(ca, n, carbon, 1.231, 123, 0), to: ace, order: .double)
      attach("CH3", 6, at: next(ca, n, carbon, 1.51, 116.2, 180), to: ace)
      return
    }
    if end == .charged { atoms[index].charge = 1 }
    let count = (end == .charged ? 3 : 2) - (ring == nil ? 0 : 1)
    for i in 0..<count
    {
      let angle = Double(i * 120) + (ring == nil ? 60 : 120)
      attach("H\(i + 1)", 1, at: next(ring ?? c, ca, n, 1.01, 109.5, angle), to: index)
    }
  }

  private mutating func carboxylEnd(_ end: ProteinRecipe.CarboxylEnd, _ ids: [String: Int], _ psi: Double)
  {
    let carbon = ids["C"]!
    let n = atoms[ids["N"]!].position, ca = atoms[ids["CA"]!].position, c = atoms[carbon].position
    switch end
    {
    case .amide:
      let pos = next(n, ca, c, 1.329, 116.2, psi)
      let amide = attach("N", 7, at: pos, to: carbon, cap: "NH2", order: .partial_double)
      attach("H1", 1, at: next(ca, c, pos, 1.01, 120, 0), to: amide)
      attach("H2", 1, at: next(ca, c, pos, 1.01, 120, 180), to: amide)
    case .charged, .neutral:
      let pos = next(n, ca, c, end == .charged ? 1.25 : 1.32, 117, psi)
      let oxygen = attach("OXT", 8, at: pos, to: carbon, order: end == .charged ? .partial_double : .single)
      if end == .charged { atoms[oxygen].charge = -1 }
      else { attach("HXT", 1, at: next(ca, c, pos, 0.97, 108, 180), to: oxygen) }
    }
  }

  func structure(document: iRASPADocument) throws -> Structure
  {
    let count = atoms.filter { $0.name == "CA" }.count
    let structure = Structure.protein(name: count == 1 ? atoms[0].residue : "Peptide (\(count) residues)")
    structure.structureMaterialType = SKStructure.MaterialType.protein.displayName
    let elements = PredefinedElements.sharedInstance.elementSet
    let sites: [SKAsymmetricAtom] = atoms.enumerated().map { index, site in
      let element = elements[site.element]
      let atom = SKAsymmetricAtom(displayName: site.name, elementId: site.element,
                                  uniqueForceFieldName: element.chemicalSymbol, position: site.position,
                                  charge: site.charge, color: .black, drawRadius: structure.drawRadius(elementId: site.element),
                                  bondDistanceCriteria: element.covalentRadius, occupancy: 1)
      atom.backBoneAtom = site.backbone
      atom.residueSequenceNumber = site.number
      atom.residueName = site.residue
      atom.serialNumber = index + 1
      atom.chainIdentifier = "A"
      atom.solvent = site.cap  // PDB HETATM groups stay outside the sequence strip.
      return atom
    }
    let tree = structure.atomTreeController
    tree.rootNodes = ProteinAtomTreeBuilder.build(from: sites)
    structure.installBuilderChain(sites: sites, bonds: bonds, document: document)
    let ribbon = structure.proteinRibbon!
    ribbon.rebuildBackboneStructure(from: tree)
    guard ribbon.backbone.chains.count == 1, ribbon.backbone.chains[0].residues.count == count else
    { throw ProteinRecipe.Invalid("Could not resolve the peptide backbone.") }
    ribbon.drawRibbon = count > 1
    ribbon.deferRibbonMeshBuild()
    structure.drawAtoms = true
    structure.drawBonds = true
    structure.reComputeBoundingBox()
    return structure
  }
}

/// A private copy of the imported atom hierarchy. The recipe is only used for
/// new side chains. All other coordinates come directly from the document.
final class ProteinEditDraft
{
  typealias Atom = SKAsymmetricAtom
  typealias Point = SIMD3<Double>
  typealias Invalid = ProteinRecipe.Invalid

  struct Key: Hashable
  {
    let chain: Character
    var number: Int
    var insertion: Character

    init(_ atom: Atom)
    {
      chain = atom.chainIdentifier
      number = atom.residueSequenceNumber
      insertion = atom.codeForInsertionOfResidues
    }

    var label: String { String(number) + (insertion.isWhitespace ? "" : String(insertion)) }
  }

  enum Angle: String, CaseIterable
  {
    case phi = "φ", psi = "ψ", omega = "ω", chi1 = "χ₁", chi2 = "χ₂", chi3 = "χ₃", chi4 = "χ₄", chi5 = "χ₅"
  }

  let source: Structure
  private let originalTree: SKAtomTreeController
  private let originalPositions: [Point]
  private let originalBonds: [ProteinGeometry.Bond]

  var sourceIsCurrent: Bool
  {
    guard source.atomTreeController === originalTree,
          source.bondSetController.arrangedObjects == originalBonds else { return false }
    let live = originalTree.flattenedLeafNodes()
    return live.count == originalPositions.count &&
      zip(live, originalPositions).allSatisfy { $0.representedObject.position == $1 }
  }
  let atoms: SKAtomTreeController
  let bonds: SKBondSetController
  private(set) var chains: [[Key]] = []
  private(set) var changed = false
  private var leaves: [SKAtomTreeNode] = []
  private var groups: [Key: [Atom]] = [:]
  private var neighbors: [Atom: Set<Atom>] = [:]
  private var nextSerial = 1
  private(set) var contacts = ProteinClashes()
  private var clashCheck = ProteinClashCheck(elements: [], edges: [])

  init(_ structure: Structure) throws
  {
    guard structure.proteinRibbon != nil, !structure.isFractional,
          let copy = ProteinAminoAcidResidueReplacer.snapshotAtomBondState(for: structure),
          copy.bonds.arrangedObjects.count == structure.bondSetController.arrangedObjects.count
    else { throw Invalid("Unable to copy the protein for editing.") }
    source = structure
    originalTree = structure.atomTreeController
    originalPositions = originalTree.flattenedLeafNodes().map { $0.representedObject.position }
    originalBonds = structure.bondSetController.arrangedObjects
    atoms = copy.atoms
    bonds = copy.bonds
    if let selected = originalTree.selectedTreeNode { atoms.selectedTreeNode = atoms.nodeAtIndexPath(selected.indexPath) }
    try rebuild()
    guard !chains.isEmpty else { throw Invalid("No amino acid residues were found in this structure.") }
    nextSerial = (leaves.map { $0.representedObject.serialNumber }.max() ?? 0) + 1
  }

  private func name(_ atom: Atom) -> String
  {
    atom.displayName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
  }

  func code(_ key: Key) -> String
  {
    groups[key]?.first?.residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
  }

  private func atom(_ key: Key, _ label: String) -> Atom?
  {
    guard let matches = groups[key]?.filter({ name($0) == label }), matches.count == 1 else { return nil }
    return matches[0]
  }

  private func connect(_ a: Atom, _ b: Atom)
  {
    neighbors[a, default: []].insert(b)
    neighbors[b, default: []].insert(a)
  }

  private static let disulfideRange = 1.5...2.6

  private func rebuild() throws
  {
    atoms.tag()
    leaves = atoms.flattenedLeafNodes()
    let sites = leaves.map(\.representedObject)
    let backbone = ProteinBackbone.build(from: sites)
    chains = backbone.chains.map { chain in
      chain.residues.compactMap { residue in
        (residue.alphaCarbon ?? residue.nitrogen ?? residue.carbonylCarbon ?? residue.carbonylOxygen).map(Key.init)
      }
    }.filter { !$0.isEmpty }
    groups = Dictionary(grouping: sites, by: Key.init)
    neighbors.removeAll(keepingCapacity: true)
    let sulfurs = sites.filter { $0.elementIdentifier == 16 && name($0) == "SG" }
    for (i, a) in sulfurs.enumerated()
    {
      for b in sulfurs.dropFirst(i + 1) where Self.disulfideRange.contains(simd_distance(a.position, b.position))
      { connect(a, b) }
    }
    for bond in bonds.arrangedObjects { connect(bond.atom1, bond.atom2) }
    // A PDB file may have no CONECT records. Complete the graph used to turn
    // a bond without adding inferred bonds to the document.
    for chain in chains
    {
      for (i, key) in chain.enumerated()
      {
        let prefix = code(key) + "+"
        let byName = Dictionary(grouping: groups[key] ?? [], by: name)
        for (label, sites) in byName
        {
          guard let definition = SKElement.residueDefinitions[prefix + label] else { continue }
          for other in definition.bondedAtoms
          {
            for a in sites { for b in byName[other] ?? [] where a !== b { connect(a, b) } }
          }
        }
        if i > 0, let c = atom(chain[i-1], "C"), let n = atom(key, "N"),
           simd_distance(c.position, n.position) < 1.8 { connect(c, n) }
      }
    }
    clashCheck = ProteinClashCheck(elements: sites.map(\.elementIdentifier), edges: edges(),
                                   alternates: sites.map(\.alternateLocationIndicator))
    contacts = try clashCheck.evaluate(sites.map(\.position))
  }

  private func edges() -> [(Int, Int)]
  {
    var edges: [(Int, Int)] = []
    for (a, adjacent) in neighbors
    {
      for b in adjacent where a.tag < b.tag { edges.append((a.tag, b.tag)) }
    }
    return edges
  }

  func preview(_ selected: Key) -> ChainPreviewView.Model
  {
    let sites = leaves.map(\.representedObject)
    return ChainPreviewView.Model(positions: sites.map(\.position),
      atoms: sites.map { ($0.elementIdentifier, $0.backBoneAtom) }, bonds: edges(),
      highlighted: Set((groups[selected] ?? []).map(\.tag)), clashes: contacts.atoms, showHydrogen: true)
  }

  // χ follows the conventional first branch at a fork. The terminal group
  // on a ring rotates as a unit about the bond leading into the ring.
  private func sidePath(_ code: String) -> [String]
  {
    let tail: [String]
    switch code
    {
    case "ARG": tail = ["CG","CD","NE","CZ","NH1"]
    case "LYS": tail = ["CG","CD","CE","NZ"]
    case "GLU","GLN": tail = ["CG","CD","OE1"]
    case "MET": tail = ["CG","SD","CE"]
    case "MSE": tail = ["CG","SE","CE"]
    case "ASP","ASN": tail = ["CG","OD1"]
    case "PHE","TYR","LEU","TRP": tail = ["CG","CD1"]
    case "HIS","HSD","HSE","HSP": tail = ["CG","ND1"]
    case "ILE": tail = ["CG1","CD1"]
    case "VAL": tail = ["CG1"]
    case "SER": tail = ["OG"]
    case "THR": tail = ["OG1"]
    case "CYS","CYX","CYM": tail = ["SG"]
    case "SEC": tail = ["SE"]
    case "PRO": tail = ["CG","CD"]
    default: return []
    }
    return ["N","CA","CB"] + tail
  }

  private func torsion(_ kind: Angle, at key: Key) -> [Atom]?
  {
    let n = atom(key, "N"), ca = atom(key, "CA"), c = atom(key, "C")
    func adjacent(_ site: Atom?, _ label: String) -> Atom?
    {
      guard let site, let list = neighbors[site]?.filter({
        $0.chainIdentifier == key.chain && Key($0) != key && name($0) == label &&
          simd_distance(site.position, $0.position) < 1.8
      }), list.count == 1 else { return nil }
      return list.first
    }
    let parts: [Atom?]
    switch kind
    {
    case .phi: parts = [adjacent(n, "C"), n, ca, c]
    case .psi: parts = [n, ca, c, adjacent(c, "N")]
    case .omega:
      let next = adjacent(c, "N")
      parts = [ca, c, next, next.flatMap { atom(Key($0), "CA") }]
    default:
      let path = sidePath(code(key))
      guard let end = Angle.allCases.firstIndex(of: kind), end < path.count else { return nil }
      parts = path[(end-3)...end].map { atom(key, $0) }
    }
    let sites = parts.compactMap { $0 }
    guard sites.count == 4 else { return nil }
    return sites
  }

  func angle(_ kind: Angle, at key: Key) -> Double?
  {
    guard let sites = torsion(kind, at: key) else { return nil }
    let p = sites.map(\.position)
    let axis = simd_normalize(p[2] - p[1])
    let u = simd_cross(p[1] - p[0], axis), v = simd_cross(axis, p[3] - p[2])
    guard simd_length_squared(u) > 1e-16, simd_length_squared(v) > 1e-16 else { return nil }
    return atan2(simd_dot(simd_cross(u, v), axis), simd_dot(u, v)) * 180 / .pi
  }

  /// Use the same connectivity checks for manual edits and placement trials.
  private struct Rotation
  {
    let origin: Point
    let axis: Point
    let angle: Double
    let moving: [Int]

    func apply(_ target: Double, to points: inout [Point])
    {
      let turn = simd_quatd(angle: (target - angle) * .pi / 180, axis: axis)
      for i in moving { points[i] = origin + turn.act(points[i] - origin) }
    }
  }

  private func rotation(_ kind: Angle, at key: Key, reversed: Bool = false) throws -> Rotation
  {
    guard var sites = torsion(kind, at: key), let current = angle(kind, at: key)
    else { throw Invalid("This angle is unavailable.") }
    if reversed { sites.reverse() }
    let b = sites[1], c = sites[2]
    // Cutting b–c must split the covalent graph. Never open a proline ring,
    // a disulfide, or a bond that connects two separate chains.
    var moving: Set<Atom> = [c]
    var stack = [c]
    while let a = stack.popLast()
    {
      for other in neighbors[a] ?? [] where !(a === c && other === b)
      {
        guard other !== b, other.chainIdentifier == key.chain else
        { throw Invalid("This rotation would break a ring or a cross-link.") }
        if moving.insert(other).inserted { stack.append(other) }
      }
    }
    guard moving.contains(sites[3]), !moving.contains(sites[0]), neighbors[b]?.contains(c) == true else
    { throw Invalid("The atoms defining this angle are disconnected.") }
    moving.remove(c)
    return Rotation(origin: c.position, axis: simd_normalize(c.position - b.position),
                    angle: current, moving: moving.map(\.tag))
  }

  private func applyPositions(_ positions: [Point], contacts: ProteinClashes)
  {
    for (i, leaf) in leaves.enumerated() where leaf.representedObject.position != positions[i]
    {
      let site = leaf.representedObject
      site.position = positions[i]
      source.expandSymmetry(asymmetricAtom: site)
    }
    self.contacts = contacts
  }

  func rotate(_ kind: Angle, at key: Key, to target: Double) throws
  {
    guard (-180...180).contains(target) else { throw Invalid("This angle is unavailable.") }
    var points = leaves.map { $0.representedObject.position }
    try rotation(kind, at: key).apply(target, to: &points)
    applyPositions(points, contacts: try clashCheck.evaluate(points))
    changed = true
  }

  /// Compare coordinate arrays only. The chosen placement is committed once
  /// so trial positions never enter the document or its undo history.
  private func choosePlacement(at key: Key, added: [Atom], moved: [Atom] = [],
                               insertion: Bool = false, prepend: Bool = false) throws
  {
    let allowed = Set((added + moved).map(\.tag))
    guard !contacts.atoms.isDisjoint(with: allowed) else { return }
    func trial(_ kind: Angle, reversed: Bool = false) -> Rotation?
    {
      guard let turn = try? rotation(kind, at: key, reversed: reversed),
            allowed.isSuperset(of: turn.moving) else { return nil }
      // A chain break can leave part of the displaced fragment outside
      // the connected component. Keep the entire fragment rigid.
      if kind != .chi1 && !Set(turn.moving).isSuperset(of: moved.map(\.tag)) { return nil }
      return turn
    }
    let chi = trial(.chi1)
    let phi = insertion && !prepend ? trial(.phi) : nil
    let psi = insertion ? trial(.psi, reversed: prepend) : nil
    guard chi != nil || phi != nil || psi != nil else { return }

    let original = leaves.map { $0.representedObject.position }
    var best = contacts
    var chosen = original
    var backbones: [(Double, Double)?] = [nil]
    if phi != nil || psi != nil
    {
      backbones += [(-135, 135), (-75, 145), (-90, 5), (-180, 180)]
    }
    var rotamers: [Double?] = [nil]
    if let chi
    {
      for option in ProteinRecipe.Rotamer.allCases where abs(chi.angle - Double(option.rawValue)) > 1e-6
      { rotamers.append(Double(option.rawValue)) }
    }
    search: for backbone in backbones
    {
      for rotamer in rotamers where backbone != nil || rotamer != nil
      {
        var points = original
        // Distal turns first, while all axes are in the original frame.
        if let rotamer { chi?.apply(rotamer, to: &points) }
        if let (p, q) = backbone
        {
          psi?.apply(q, to: &points)
          phi?.apply(p, to: &points)
        }
        let score = try clashCheck.evaluate(points)
        if score.improves(on: best)
        {
          best = score
          chosen = points
          if best.atoms.isDisjoint(with: allowed) { break search }
        }
      }
    }
    if best.improves(on: contacts)
    {
      applyPositions(chosen, contacts: best)
      // Refresh distance-derived connectivity for the final coordinates.
      try rebuild()
    }
  }

  func mutate(_ key: Key, to newCode: String, document: iRASPADocument) throws
  {
    guard newCode != code(key) else { return }
    guard let sites = groups[key], let n = atom(key, "N"), let ca = atom(key, "CA"), let c = atom(key, "C"),
          let parent = leaves[ca.tag].parentNode, Set(sites.map(name)).count == sites.count,
          sites.allSatisfy({ $0.residueName == ca.residueName && $0.alternateLocationIndicator.isWhitespace }) else
    { throw Invalid("Mutation needs a unique residue with N, CA and C and no alternate locations.") }

    let x = simd_normalize(c.position - ca.position)
    let z = simd_normalize(simd_cross(x, n.position - ca.position))
    guard simd_length(z).isFinite else { throw Invalid("The backbone cannot define a residue frame.") }
    let frame = double3x3(columns: (x, simd_cross(z, x), z))
    // The single-residue builder puts CA at the origin, C along x and N in
    // the xy plane. Keep the actual backbone, termini and peptide bonds.
    let template = try ProteinRecipe(residues: [newCode]).geometry()
    let backbone: Set<String> = ["N","CA","C","O","OXT","HXT","OT1","OT2","HA","H","HN","H1","H2","H3","1H","2H","3H"]
    var keep = backbone
    if newCode == "PRO"
    {
      // The new CD–N bond replaces one amine proton, if present.
      if let proton = sites.last(where: { $0.elementIdentifier == 1 && neighbors[n]?.contains($0) == true })
      { keep.remove(name(proton)) }
    }
    let remove = Set(sites.filter { !keep.contains(name($0)) })
    for old in remove where neighbors[old]?.contains(where: { Key($0) != key }) == true
    { throw Invalid("Mutation would remove a cross-linked side chain.") }

    var byName: [String: Atom] = ["N": n, "CA": ca]
    var additions: [Atom] = []
    for site in template.atoms where !site.cap && site.element != 1 && !backbone.contains(site.name)
    {
      let added = makeAtom(site, at: ca.position + frame * site.position, key: key, reference: ca)
      additions.append(added)
      byName[site.name] = added
    }
    source.setRepresentationForceField(forceField: source.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets, for: additions)
    source.setRepresentationColorScheme(colorSets: document.colorSets, for: additions)
    bonds.arrangedObjects.removeAll { remove.contains($0.atom1) || remove.contains($0.atom2) }
    bonds.selectedObjects = []
    for old in sites
    {
      if remove.contains(old)
      {
        removeSite(old, selecting: ca)
      }
      else { old.residueName = newCode }
    }
    if parent.groupKind == .residue
    {
      parent.displayName = "\(newCode) \(key.label)"
      parent.representedObject.displayName = parent.displayName
    }
    for added in additions
    {
      atoms.insertNode(SKAtomTreeNode(representedObject: added), inItem: parent, atIndex: parent.childNodes.count)
    }
    atoms.tag()
    for (i, j, order) in template.bonds
    {
      let left = template.atoms[i], right = template.atoms[j]
      guard !left.cap, !right.cap, let a = byName[left.name], let b = byName[right.name],
            additions.contains(a) || additions.contains(b) else { continue }
      addBond(a, b, order)
    }
    bonds.tag()
    try rebuild()
    try choosePlacement(at: key, added: additions)
    changed = true
  }

  private func makeAtom(_ site: ProteinGeometry.Atom, at position: Point, key: Key, reference: Atom) -> Atom
  {
    let element = PredefinedElements.sharedInstance.elementSet[site.element]
    let added = Atom(displayName: site.name, elementId: site.element, uniqueForceFieldName: element.chemicalSymbol,
      position: position, charge: site.charge, color: .black,
      drawRadius: source.drawRadius(elementId: site.element), bondDistanceCriteria: element.covalentRadius,
      occupancy: reference.occupancy)
    added.serialNumber = nextSerial
    nextSerial += 1
    added.chainIdentifier = key.chain
    added.residueSequenceNumber = key.number
    added.codeForInsertionOfResidues = key.insertion
    added.residueName = site.residue
    added.segmentIdentifier = reference.segmentIdentifier
    added.temperaturefactor = reference.temperaturefactor
    // Ribbon-only imports can have drawAtoms enabled and individual atoms hidden.
    added.isVisible = reference.isVisible
    source.expandSymmetry(asymmetricAtom: added)
    added.backBoneAtom = site.backbone
    return added
  }

  private func removeSite(_ old: Atom, selecting reference: Atom)
  {
    let node = leaves[old.tag]
    atoms.selectedTreeNodes.remove(node)
    if atoms.selectedTreeNode === node { atoms.selectedTreeNode = leaves[reference.tag] }
    atoms.removeNode(node)
  }

  private func addBond(_ a: Atom, _ b: Atom, _ order: ProteinGeometry.Bond.SKBondType)
  {
    var bond = ProteinGeometry.Bond(a, b)
    bond.bondType = order
    bond.copies = zip(bond.atom1.copies, bond.atom2.copies).map {
      SKBondNode(atom1: $0, atom2: $1, boundaryType: .internal)
    }
    bonds.arrangedObjects.append(bond)
  }

  /// Fit a short ideal fragment at the splice. Keep the existing structure
  /// fixed at either terminus. At an internal splice move the C-terminal
  /// fragment as a rigid body, preserving its internal distances and angles.
  /// Return the residue pairs whose links were removed, including inferred bridges.
  @discardableResult
  func insert(_ newCode: String, chain index: Int, at offset: Int, document: iRASPADocument) throws -> [String]
  {
    guard chains.indices.contains(index), (0...chains[index].count).contains(offset),
          ProteinRecipe.codes.contains(newCode) else { throw Invalid("Invalid insertion position.") }
    let chain = chains[index]
    let left = offset > 0 ? chain[offset - 1] : nil
    let right = offset < chain.count ? chain[offset] : nil
    let anchor = left ?? chain[0]
    guard let ca = atom(anchor, "CA"), let n = atom(anchor, "N"), let c = atom(anchor, "C"),
          let residueNode = leaves[ca.tag].parentNode, residueNode.groupKind == .residue,
          let parent = residueNode.parentNode, let row = parent.childNodes.firstIndex(where: { $0 === residueNode }),
          [left, right].compactMap({ $0 }).allSatisfy({ k in
            ProteinRecipe.codes.contains(code(k)) && groups[k]?.allSatisfy { $0.alternateLocationIndicator.isWhitespace } == true
          }) else { throw Invalid("Insert beside a complete standard residue without alternate locations.") }

    let before = left == nil, after = right == nil
    let end = before ? n : c
    // Collect the cuts first. A failed geometry or numbering check must
    // leave every bond intact. Bond equality uses unordered atom identities.
    var cuts = Set<ProteinGeometry.Bond>()
    let outside = (neighbors[end] ?? []).filter { Key($0) != anchor }
    let cap = (before || after) ? outside.first {
      code(Key($0)) == (before ? "ACE" : "NH2") && name($0) == (before ? "C" : "N")
    } : nil
    if before || after
    {
      for other in outside where other !== cap { cuts.insert(ProteinGeometry.Bond(end, other)) }
    }
    let capSites = cap.flatMap { groups[Key($0)] } ?? []
    let trimNames: Set<String> = before ? ["H1","H2","H3","1H","2H","3H"] : after ? ["OXT","HXT"] : []
    let remove = Set((groups[anchor] ?? []).filter { trimNames.contains(name($0)) })
    guard !after || atom(anchor, "OT2") == nil else { throw Invalid("Unsupported terminal group.") }
    for site in remove
    {
      for other in neighbors[site] ?? [] where Key(other) != anchor { cuts.insert(ProteinGeometry.Bond(site, other)) }
    }
    let middle = before ? 1 : 2
    let codes = [left.map(code), newCode, right.map(code)].compactMap { $0 }
    var recipe = ProteinRecipe(residues: codes)
    if before
    {
      let neutral = remove.count == (code(anchor) == "PRO" ? 1 : 2) && n.charge != 1
      recipe.aminoEnd = cap != nil ? .acetyl : neutral ? .neutral : .charged
    }
    if after { recipe.carboxylEnd = cap != nil ? .amide : atom(anchor, "HXT") == nil ? .charged : .neutral }
    if let right, let phi = angle(.phi, at: right)
    {
      recipe.overrides[middle] = .init(phi: phi, psi: -47)
    }
    let fragment = try recipe.geometry()
    func point(_ number: Int, _ label: String) throws -> Point
    {
      guard let p = fragment.atoms.first(where: { $0.number == number && $0.name == label })?.position else
      { throw Invalid("Incomplete residue template.") }
      return p
    }
    func basis(_ origin: Point, _ axis: Point, _ guide: Point) throws -> double3x3
    {
      let x = simd_normalize(axis - origin)
      let z = simd_normalize(simd_cross(x, guide - origin))
      guard simd_length(z).isFinite else { throw Invalid("The backbone cannot define a residue frame.") }
      return double3x3(columns: (x, simd_cross(z, x), z))
    }

    let origin = try point(before ? 2 : 1, before ? "N" : "C")
    let rotation: double3x3
    var moved: [(Atom, Point)] = []
    var replaced = cap
    if before
    {
      rotation = try basis(n.position, ca.position, c.position) * basis(origin, point(2,"CA"), point(2,"C")).transpose
    }
    else if after
    {
      guard let oxygen = atom(anchor, "O") else { throw Invalid("Missing terminal carbonyl oxygen.") }
      rotation = try basis(c.position, ca.position, oxygen.position) * basis(origin, point(1,"CA"), point(1,"O")).transpose
    }
    else
    {
      guard let right, let nextN = atom(right, "N"), let nextCA = atom(right, "CA"),
            neighbors[c]?.contains(nextN) == true, simd_distance(c.position, nextN.position) < 1.8
      else { throw Invalid("Cannot insert across a chain break.") }
      replaced = nextN
      rotation = try basis(c.position, ca.position, nextN.position) * basis(origin, point(1,"CA"), point(2,"N")).transpose
      let target = try point(3,"N")
      let turn = try rotation * basis(target, point(3,"CA"), point(2,"C")) * basis(nextN.position, nextCA.position, c.position).transpose
      let targetN = c.position + rotation * (target - origin)
      var suffix = Set(chain[offset...].flatMap { groups[$0] ?? [] })
      if let last = chain.last, let carbon = atom(last, "C")
      {
        for other in neighbors[carbon] ?? [] where code(Key(other)) == "NH2"
        { suffix.formUnion(groups[Key(other)] ?? []) }
      }
      for site in suffix
      {
        let destination = targetN + turn * (site.position - nextN.position)
        // Pairs entirely within the moving fragment keep their geometry.
        // The peptide bond at the splice is replaced separately below.
        for other in neighbors[site] ?? [] where !suffix.contains(other)
        {
          if site === nextN && other === c { continue }
          // Keep a bridge if the new coordinates still satisfy the same
          // distance test used by rebuild() and the sequence strip.
          if site.elementIdentifier == 16 && other.elementIdentifier == 16,
             name(site) == "SG", name(other) == "SG",
             Self.disulfideRange.contains(simd_distance(destination, other.position)) { continue }
          cuts.insert(ProteinGeometry.Bond(site, other))
        }
        moved.append((site, destination))
      }
    }
    func place(_ p: Point) -> Point { end.position + rotation * (p - origin) }
    for site in capSites
    {
      guard let match = fragment.atoms.first(where: { $0.cap && $0.name == name(site) }) else
      { throw Invalid("Unsupported terminal cap.") }
      for other in neighbors[site] ?? [] where other !== end && Key(other) != Key(site)
      { cuts.insert(ProteinGeometry.Bond(site, other)) }
      moved.append((site, place(match.position)))
    }

    let newKey = try insertionKey(left: left, right: right)
    for (site, p) in moved
    {
      site.position = p
      source.expandSymmetry(asymmetricAtom: site)
    }
    var mapped: [Int: Atom] = [:]
    var additions: [Atom] = []
    for (i, site) in fragment.atoms.enumerated()
    {
      if site.number == middle
      {
        if before && remove.isEmpty && site.element == 1 { continue }
        if after && remove.isEmpty && site.name == "OXT" { continue }
        let added = makeAtom(site, at: place(site.position), key: newKey, reference: ca)
        mapped[i] = added
        additions.append(added)
      }
      else if site.cap { mapped[i] = capSites.first { name($0) == site.name } }
      else if site.number < middle && site.name == "C" { mapped[i] = c }
      else if site.number > middle && site.name == "N" { mapped[i] = before ? n : replaced }
    }
    if before && n.charge == 1 { n.charge = 0 }
    if after, let oxygen = atom(anchor, "O")
    {
      for i in bonds.arrangedObjects.indices
      {
        let bond = bonds.arrangedObjects[i]
        if (bond.atom1 === c && bond.atom2 === oxygen) || (bond.atom2 === c && bond.atom1 === oxygen)
        { bonds.arrangedObjects[i].bondType = .double }
      }
    }
    bonds.arrangedObjects.removeAll {
      cuts.contains($0) || remove.contains($0.atom1) || remove.contains($0.atom2) ||
        ($0.atom1 === end && $0.atom2 === replaced) || ($0.atom2 === end && $0.atom1 === replaced)
    }
    bonds.selectedObjects = []
    for site in remove { removeSite(site, selecting: ca) }
    let label = "\(newCode) \(newKey.label)"
    let container = Atom(atom: residueNode.representedObject)
    container.displayName = label
    container.symmetryType = .container
    container.isVisible = residueNode.representedObject.isVisible
    container.isRibbonVisible = residueNode.representedObject.isRibbonVisible
    let group = SKAtomTreeNode(name: label, representedObject: container, groupKind: .residue)
    for site in additions { SKAtomTreeNode(representedObject: site).append(inParent: group) }
    atoms.insertNode(group, inItem: parent, atIndex: before ? row : row + 1)
    source.setRepresentationForceField(forceField: source.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets, for: additions)
    source.setRepresentationColorScheme(colorSets: document.colorSets, for: additions)
    atoms.tag()
    for (i, j, order) in fragment.bonds
    {
      guard let a = mapped[i], let b = mapped[j], additions.contains(a) || additions.contains(b) else { continue }
      addBond(a, b, order)
    }
    bonds.tag()
    try rebuild()
    try choosePlacement(at: newKey, added: additions, moved: moved.map { $0.0 }, insertion: true, prepend: before)
    changed = true

    func labelFor(_ atom: Atom) -> String
    {
      let key = Key(atom)
      let chain = key.chain.isWhitespace ? "" : String(key.chain)
      return "\(atom.residueName.trimmingCharacters(in: .whitespaces)) \(chain)\(key.label)"
    }
    let pairs = cuts.map { link in
      link.atom1.tag < link.atom2.tag ? (link.atom1, link.atom2) : (link.atom2, link.atom1)
    }
    return pairs.sorted { ($0.0.tag, $0.1.tag) < ($1.0.tag, $1.1.tag) }.map {
      "\(labelFor($0.0))–\(labelFor($0.1))"
    }
  }

  /// Keep existing residue numbers stable. Prefer free numbers, then PDB
  /// insertion codes. Shift a contiguous run of codes for repeated drops.
  private func insertionKey(left: Key?, right: Key?) throws -> Key
  {
    guard var key = left ?? right else { throw Invalid("Select a chain.") }
    key.number += left == nil ? -1 : 1
    key.insertion = " "
    if left == nil || right.map({ key.number < $0.number }) ?? true
    {
      if groups[key] == nil { return key }
    }
    if let left { key = left }
    let letters = Array(" ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    guard let start = letters.firstIndex(of: key.insertion), start + 1 < letters.count else
    { throw Invalid("No free insertion code at this position.") }
    key.insertion = letters[start + 1]
    var target = key
    var shifts: [(Key, Key)] = []
    for letter in letters.dropFirst(start + 2) where groups[target] != nil
    {
      var next = target
      next.insertion = letter
      shifts.append((target, next))
      target = next
    }
    guard groups[target] == nil, shifts.allSatisfy({ atom($0.0, "CA") != nil }) else
    { throw Invalid("No free insertion code at this position.") }
    for (old, new) in shifts.reversed()
    {
      for site in groups[old] ?? [] { site.codeForInsertionOfResidues = new.insertion }
      if let ca = atom(old, "CA"), let node = leaves[ca.tag].parentNode, node.groupKind == .residue
      {
        node.displayName = "\(code(old)) \(new.label)"
        node.representedObject.displayName = node.displayName
      }
    }
    return key
  }
}
