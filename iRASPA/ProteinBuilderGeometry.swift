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
    try geometry.findClashes()
    return geometry
  }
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
  private(set) var clashes: Set<Int> = []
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

  /// Conservative visual warning for heavy atoms separated by at least three bonds.
  fileprivate mutating func findClashes() throws
  {
    let cutoff = 2.1
    var neighbors = Array(repeating: Set<Int>(), count: atoms.count)
    for (a, b, _) in bonds { neighbors[a].insert(b); neighbors[b].insert(a) }
    var cells: [SIMD3<Int>: [Int]] = [:]
    for (i, atom) in atoms.enumerated() where atom.element != 1
    {
      if i.isMultiple(of: 64) { try Task.checkCancellation() }
      let p = atom.position / cutoff
      let key = SIMD3<Int>(Int(floor(p.x)), Int(floor(p.y)), Int(floor(p.z)))
      for x in -1...1
      {
        for y in -1...1
        {
          for z in -1...1
          {
            guard let nearby = cells[key &+ SIMD3(x,y,z)] else { continue }
            for j in nearby where simd_distance_squared(atoms[j].position, atom.position) < cutoff * cutoff
            {
              if neighbors[i].contains(j) || !neighbors[i].isDisjoint(with: neighbors[j]) { continue }
              clashes.insert(i)
              clashes.insert(j)
            }
          }
        }
      }
      cells[key, default: []].append(i)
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
    structure.expandSymmetry()
    tree.tag()
    tree.updateFilteredNodes()
    let controller = structure.bondSetController
    controller.arrangedObjects = bonds.map { edge in
      let a = sites[edge.a], b = sites[edge.b]
      var bond = Bond(a, b)
      bond.bondType = edge.type
      bond.copies = [SKBondNode(atom1: a.copies[0], atom2: b.copies[0], boundaryType: .internal)]
      return bond
    }
    controller.tag()
    structure.setRepresentationStyle(style: .licorice, colorSets: document.colorSets)
    structure.setRepresentationForceField(forceField: structure.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets)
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
