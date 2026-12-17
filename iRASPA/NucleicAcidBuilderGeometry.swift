import Cocoa
import simd
import iRASPAKit
import SymmetryKit

/// One idealized helix. The input direction describes the text, while both
/// atom-tree chains are always numbered from their own 5′ end.
struct NucleicAcidRecipe: Codable
{
  struct Invalid: LocalizedError
  {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
  }

  enum Form: String, CaseIterable, Codable
  {
    case bDNA = "B-DNA", aDNA = "A-DNA", zDNA = "Z-DNA", aRNA = "A-RNA"

    var defaults: Parameters
    {
      switch self
      {
      case .bDNA: return Parameters(rise: 3.4, twist: 36, inclination: 0, displacement: 0)
      case .aDNA: return Parameters(rise: 2.6, twist: 32.7, inclination: 19, displacement: -4.5)
      case .zDNA: return Parameters(rise: 3.7, twist: -30, inclination: -6, displacement: 5)
      case .aRNA: return Parameters(rise: 2.8, twist: 32.7, inclination: 16, displacement: -4.5)
      }
    }
  }

  struct Parameters: Codable
  {
    var rise: Double
    var twist: Double
    var inclination: Double
    var displacement: Double
  }

  enum End: String, CaseIterable, Codable
  {
    case hydroxyl = "Hydroxyl", phosphate = "Phosphate"
  }

  static let limit = 256
  var sequence: String
  var form: Form = .bDNA
  var duplex = true
  var reverseInput = false
  var fivePrime: End = .hydroxyl
  var threePrime: End = .hydroxyl
  var custom: Parameters?
  var parameters: Parameters { custom ?? form.defaults }

  func strands() throws -> [[Character]]
  {
    var body = sequence.trimmingCharacters(in: .whitespacesAndNewlines)[...]
    if body.first == ">" { body = body.drop(while: { !$0.isNewline }) }
    guard !body.contains(">") else { throw Invalid("Use one FASTA record. Strand B is generated automatically.") }
    let alphabet = form == .aRNA ? "ACGU" : "ACGT"
    var bases: [Character] = []
    for c in body where !c.isWhitespace
    {
      guard c.isASCII, let base = c.uppercased().first, alphabet.contains(base) else
      { throw Invalid("Invalid base ‘\(c)’ at position \(bases.count + 1). Use \(alphabet).") }
      bases.append(base)
      guard bases.count <= Self.limit else { throw Invalid("Enter up to \(Self.limit) bases per strand.") }
    }
    guard !bases.isEmpty else { throw Invalid("Enter a sequence or paste a FASTA record.") }
    if reverseInput { bases.reverse() }
    guard duplex else { return [bases] }
    let partner: [Character] = bases.reversed().map {
      switch $0
      {
      case "A": return form == .aRNA ? "U" : "T"
      case "C": return "G"
      case "G": return "C"
      default: return "A"
      }
    }
    return [bases, partner]
  }

  func geometry() throws -> NucleicAcidGeometry
  {
    let strands = try strands()
    let p = parameters
    guard (2...5).contains(p.rise), (-35...35).contains(p.inclination), (-8...8).contains(p.displacement) else
    { throw Invalid("Use a rise of 2–5 Å, inclination of ±35° or less and displacement within ±8 Å.") }
    let range = form == .zDNA ? -50.0 ... -15.0 : 15.0 ... 50.0
    guard range.contains(p.twist) else
    { throw Invalid(form == .zDNA ? "Use a left-handed twist of −50° to −15°." : "Use a right-handed twist of 15° to 50°.") }
    return try NucleicAcidGeometry(recipe: self, strands: strands)
  }
}

struct NucleicAcidGeometry
{
  typealias Point = SIMD3<Double>
  typealias Order = Structure.BuilderBond.SKBondType
  struct Atom
  {
    let name: String
    let element: Int
    let position: Point
    let residue: String
    let number: Int
    let chain: Character
    let backbone: Bool
    let charge: Double
  }

  let form: NucleicAcidRecipe.Form
  let strands: [[Character]]
  private(set) var atoms: [Atom] = []
  private(set) var bonds: [(a: Int, b: Int, type: Order)] = []
  private(set) var nonAlternatingZ = false

  private(set) var traces: [[Int]] = []

  private struct Frame
  {
    let rotation: double3x3
    let origin: Point
    let sugar: [String: Point]
    func point(_ local: Point) -> Point { origin + rotation * local }
    subscript(_ name: String) -> Point { point(sugar[name]!) }
  }

  fileprivate init(recipe: NucleicAcidRecipe, strands: [[Character]]) throws
  {
    form = recipe.form
    self.strands = strands
    let firstPurine = "AG".contains(strands[0][0])
    let p = recipe.parameters
    let left = recipe.form == .zDNA
    let hand = left ? -1.0 : 1.0
    let count = strands[0].count
    func rotation(_ degrees: Double, _ axis: Point) -> double3x3
    {
      double3x3(simd_quatd(angle: degrees * .pi / 180, axis: axis))
    }
    let x = Point(1,0,0), y = Point(0,1,0), z = Point(0,0,1)
    let flip = rotation(180, x)
    let identity = matrix_identity_double3x3
    for (strand, bases) in strands.enumerated()
    {
      let partner = strand == 1
      let chain: Character = partner ? "B" : "A"
      func syn(_ level: Int) -> Bool
      {
        let primaryPurine = level.isMultiple(of: 2) == firstPurine
        return partner ? !primaryPurine : primaryPurine
      }
      func frame(_ i: Int) -> Frame
      {
        let level = partner ? count - 1 - i : i
        // The two Z half-steps differ by 40°. Flip the base normal and
        // alternate syn/anti frames, retaining the chirality of the sugar.
        let phase = left ? (syn(level) ? -1.0 : 1.0) : 0
        let height = Double(level) - Double(count - 1) / 2
        let turn = rotation(Double(level) * hand * p.twist, z)
        let strandRotation = (left ? flip : identity) * turn * (partner ? flip : identity)
        let step = strandRotation * rotation(phase * 10, z)
        let origin = z * (p.rise * height) + step * Point(p.displacement, -2.5 * phase, 0)
        let orientation = step * rotation(p.inclination, x) * rotation(phase * 6, y)
        let sugar: [String: Point]
        switch recipe.form
        {
        case .bDNA: sugar = Self.bDNA
        case .aDNA: sugar = Self.aDNA
        case .aRNA: sugar = Self.aRNA
        case .zDNA: sugar = syn(level) ? Self.zSyn : Self.zAnti
        }
        return Frame(rotation: orientation, origin: origin, sugar: sugar)
      }

      var previousO3: Int?
      var trace: [Int] = []
      let path = ["P", "O5'", "C5'", "C4'", "C3'", "O3'", "P3'"]
      for (i, base) in bases.enumerated()
      {
        try Task.checkCancellation()
        if left && syn(partner ? count - 1 - i : i) != "AG".contains(base) { nonAlternatingZ = true }
        let current = frame(i)
        let residue = (recipe.form == .aRNA ? "" : "D") + String(base)
        var site = Nucleotide(frame: current, residue: residue, chain: chain, number: i + 1, offset: atoms.count)
        site.addSugarAndBase(base)
        if let previousO3
        {
          try site.phosphate(o3: atoms[previousO3].position, o5: current["O5'"], reference: current["P"],
                             from: previousO3, to: site.ids["O5'"])
        }
        else if recipe.fivePrime == .phosphate
        {
          try site.phosphate(o3: frame(-1)["O3'"], o5: current["O5'"], reference: current["P"],
                             from: nil, to: site.ids["O5'"])
        }
        if i == count - 1 && recipe.threePrime == .phosphate
        {
          let next = frame(count)
          try site.phosphate(o3: current["O3'"], o5: next["O5'"], reference: next["P"],
                             from: site.ids["O3'"], to: nil)
        }
        trace.append(contentsOf: path.compactMap { site.ids[$0] })
        previousO3 = site.ids["O3'"]
        atoms.append(contentsOf: site.atoms)
        bonds.append(contentsOf: site.bonds)
      }
      traces.append(trace)
    }
  }

  private struct Nucleotide
  {
    let frame: Frame
    let residue: String
    let chain: Character
    let number: Int
    let offset: Int
    var ids: [String: Int] = [:]
    var atoms: [Atom] = []
    var bonds: [(a: Int, b: Int, type: Order)] = []

    @discardableResult
    mutating func add(_ name: String, _ position: Point, backbone: Bool = true, charge: Double = 0) -> Int
    {
      let element: Int
      switch name.first
      {
      case "P": element = 15
      case "O": element = 8
      case "N": element = 7
      default: element = 6
      }
      let index = offset + atoms.count
      ids[name] = index
      atoms.append(Atom(name: name, element: element, position: position, residue: residue, number: number,
                        chain: chain, backbone: backbone, charge: charge))
      return index
    }

    mutating func bond(_ a: String, _ b: String, _ order: Order = .single)
    {
      bonds.append((ids[a]!, ids[b]!, order))
    }

    mutating func addSugarAndBase(_ base: Character)
    {
      let sugar = SKNucleotideBase.riboseRingAtomNames()
      for name in sugar + ["C5'", "O5'", "O3'"] { add(name, frame[name]) }
      for (a, b) in zip(sugar, sugar.dropFirst() + [sugar[0]]) { bond(a,b) }
      bond("C4'", "C5'")
      bond("C5'", "O5'")
      bond("C3'", "O3'")
      if let oxygen = frame.sugar["O2'"]
      {
        add("O2'", frame.point(oxygen))
        bond("C2'", "O2'")
      }
      let kind = SKNucleotideBase.baseKindFromResidueName(residue)
      let ring = SKNucleotideBase.baseRingAtomNames(kind)
      for (name, x, y) in NucleicAcidGeometry.bases[base]!
      { add(name, frame.point(Point(x, y, 0)), backbone: false) }
      bond("C1'", SKNucleotideBase.baseAnchorAtomName(kind)!)
      for (a, b) in zip(ring, ring.dropFirst() + [ring[0]]) { bond(a,b,.partial_double) }
      if kind == .adenine || kind == .guanine { bond("C4", "C5", .partial_double) }
      switch kind
      {
      case .adenine: bond("C6", "N6")
      case .guanine: bond("C6", "O6", .double); bond("C2", "N2")
      case .cytosine: bond("C2", "O2", .double); bond("C4", "N4")
      case .uracil, .thymine:
        bond("C2", "O2", .double)
        bond("C4", "O4", .double)
        if kind == .thymine { bond("C5", "C7") }
      case .unknown: break
      }
    }

    /// Intersect the two P–O spheres and choose the point nearest the ideal
    /// phosphate. A missing neighbor at a terminus becomes a third free oxygen.
    mutating func phosphate(o3: Point, o5: Point, reference: Point, from: Int?, to: Int?) throws
    {
      let span = simd_distance(o3, o5)
      let center = (o3 + o5) / 2
      let axis = simd_normalize(o5 - o3)
      let radial = reference - center
      let outward = radial - simd_dot(radial, axis) * axis
      guard (1.95...3.05).contains(span), simd_length(outward) > 0.01 else
      { throw NucleicAcidRecipe.Invalid("The phosphate cannot bridge these settings. Adjust the helix or reset the preset.") }
      let normal = simd_normalize(outward)
      let p = center + normal * sqrt(1.607 * 1.607 - span * span / 4)
      let index = add(to == nil ? "P3'" : "P", p)
      if let from { bonds.append((from, index, .single)) }
      if let to { bonds.append((index, to, .single)) }
      let side = simd_cross(normal, axis)
      for i in 1...2
      {
        let unit = normal * 0.53 + side * ((i == 1 ? 1.0 : -1.0) * sqrt(1 - 0.53 * 0.53))
        let name = to == nil ? "O\(i)T" : "OP\(i)"
        let oxygen = add(name, p + 1.49 * unit, charge: i == 1 ? -1 : 0)
        bonds.append((index, oxygen, .partial_double))
      }
      if from == nil || to == nil
      {
        let direction = simd_normalize((from == nil ? o3 : o5) - p)
        let oxygen = add(to == nil ? "O3T" : "OP3", p + 1.49 * direction, charge: -1)
        bonds.append((index, oxygen, .partial_double))
      }
    }
  }

  func structure(document: iRASPADocument) throws -> Structure
  {
    let count = strands[0].count
    let units = strands.count == 2 ? "bp" : "nt"
    let structure = Structure.dna(name: "\(form.rawValue) (\(count) \(units))")
    structure.structureMaterialType = SKStructure.MaterialType.dnaRna.displayName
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
      atom.chainIdentifier = site.chain
      return atom
    }
    let tree = structure.atomTreeController
    tree.rootNodes = DNAAtomTreeBuilder.build(from: sites)
    structure.installBuilderChain(sites: sites, bonds: bonds, document: document)
    let ribbon = structure.dnaRibbon!
    ribbon.nucleicAcidTraceMode = .c3PrimeMode1
    ribbon.rebuildBackboneStructure(from: tree)
    guard ribbon.backbone.chains.count == strands.count,
          ribbon.backbone.chains.allSatisfy({ $0.residues.count == count }) else
    { throw NucleicAcidRecipe.Invalid("Could not resolve the nucleotide backbone.") }
    ribbon.drawRibbon = count > 1
    ribbon.deferRibbonMeshBuild()
    structure.drawAtoms = true
    structure.drawBonds = true
    structure.reComputeBoundingBox()
    return structure
  }

  // Planar base positions in Å, rounded from the standard base reference frames
  // of Olson et al., J. Mol. Biol. 313 (2001), Table 1, doi:10.1006/jmbi.2001.4987.
  private static let bases: [Character: [(String, Double, Double)]] = [
    "A": [
      ("N9", -1.291, 4.498), ("C8", 0.024, 4.897), ("N7", 0.877, 3.902),
      ("C5", 0.071, 2.771), ("C6", 0.369, 1.398), ("N6", 1.611, 0.909),
      ("N1", -0.668, 0.532), ("C2", -1.912, 1.023), ("N3", -2.320, 2.290),
      ("C4", -1.267, 3.124),
    ],
    "G": [
      ("N9", -1.289, 4.551), ("C8", 0.023, 4.962), ("N7", 0.870, 3.969),
      ("C5", 0.071, 2.833), ("C6", 0.424, 1.460), ("O6", 1.554, 0.955),
      ("N1", -0.700, 0.641), ("C2", -1.999, 1.087), ("N2", -2.949, 0.139),
      ("N3", -2.342, 2.364), ("C4", -1.265, 3.177),
    ],
    "C": [
      ("N1", -1.285, 4.542), ("C2", -1.472, 3.158), ("O2", -2.628, 2.709),
      ("N3", -0.391, 2.344), ("C4", 0.837, 2.868), ("N4", 1.875, 2.027),
      ("C5", 1.056, 4.275), ("C6", -0.023, 5.068),
    ],
    "T": [
      ("N1", -1.284, 4.500), ("C2", -1.462, 3.135), ("O2", -2.562, 2.608),
      ("N3", -0.298, 2.407), ("C4", 0.994, 2.897), ("O4", 1.944, 2.119),
      ("C5", 1.106, 4.338), ("C7", 2.466, 4.961), ("C6", -0.024, 5.057),
    ],
    "U": [
      ("N1", -1.284, 4.500), ("C2", -1.462, 3.131), ("O2", -2.563, 2.608),
      ("N3", -0.302, 2.397), ("C4", 0.989, 2.884), ("O4", 1.935, 2.094),
      ("C5", 1.089, 4.311), ("C6", -0.024, 5.053),
    ],
  ]

  // Idealized sugar conformations in the same frame. Fitted to the average
  // local positions in PDB 1BNA, 1ANA, 1RNA and the alternating sites of 1ZNA,
  // with ring closure and a shared 1.607 Å phosphodiester bond length.

  private static let bDNA: [String: Point] = [
    "C1'": Point(-2.480, 5.370, -0.003),
    "C2'": Point(-2.450, 6.562, 0.947),
    "C3'": Point(-3.385, 7.540, 0.241),
    "C4'": Point(-3.122, 7.260, -1.234),
    "O4'": Point(-2.526, 5.940, -1.296),
    "C5'": Point(-2.237, 8.263, -1.933),
    "O5'": Point(-1.251, 8.753, -1.021),
    "O3'": Point(-4.766, 7.253, 0.474),
    "P": Point(0.065, 9.481, -1.584),
  ]

  private static let aDNA: [String: Point] = [
    "C1'": Point(-2.481, 5.369, -0.001),
    "C2'": Point(-3.078, 5.613, 1.380),
    "C3'": Point(-2.667, 7.052, 1.669),
    "C4'": Point(-2.689, 7.676, 0.278),
    "O4'": Point(-2.167, 6.624, -0.572),
    "C5'": Point(-1.803, 8.889, 0.125),
    "O5'": Point(-0.432, 8.524, 0.299),
    "O3'": Point(-3.583, 7.685, 2.566),
    "P": Point(0.673, 9.672, 0.508),
  ]

  private static let aRNA: [String: Point] = [
    "C1'": Point(-2.481, 5.368, -0.001),
    "C2'": Point(-3.091, 5.542, 1.385),
    "C3'": Point(-2.485, 6.874, 1.811),
    "C4'": Point(-2.531, 7.641, 0.494),
    "O4'": Point(-2.148, 6.651, -0.493),
    "C5'": Point(-1.570, 8.801, 0.408),
    "O5'": Point(-0.222, 8.327, 0.455),
    "O3'": Point(-3.279, 7.518, 2.809),
    "P": Point(0.975, 9.367, 0.715),
    "O2'": Point(-4.498, 5.641, 1.278),
  ]

  private static let zAnti: [String: Point] = [
    "C1'": Point(-2.481, 5.372, -0.003),
    "C2'": Point(-3.137, 5.723, 1.328),
    "C3'": Point(-3.842, 7.037, 1.002),
    "C4'": Point(-2.918, 7.679, -0.028),
    "O4'": Point(-2.102, 6.611, -0.569),
    "C5'": Point(-2.027, 8.775, 0.505),
    "O5'": Point(-1.559, 8.415, 1.806),
    "O3'": Point(-5.150, 6.909, 0.436),
    "P": Point(-0.374, 9.217, 2.538),
  ]

  private static let zSyn: [String: Point] = [
    "C1'": Point(-2.482, 5.369, 0.001),
    "C2'": Point(-3.557, 4.871, -0.959),
    "C3'": Point(-4.870, 4.917, -0.183),
    "C4'": Point(-4.448, 5.002, 1.281),
    "O4'": Point(-3.027, 5.290, 1.304),
    "C5'": Point(-4.749, 3.778, 2.114),
    "O5'": Point(-4.024, 3.731, 3.347),
    "O3'": Point(-5.691, 6.019, -0.581),
    "P": Point(-4.585, 2.922, 4.619),
  ]

}
