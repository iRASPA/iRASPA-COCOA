/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.

 DNA backbone trace follows PyMOL cartoon_nucleic_acid_mode 4 (O5' / phosphate / O3' centerline, C2'/C3' orientation).
 *************************************************************************************************************/

import Foundation
import simd
import SymmetryKit

public enum DNABackboneAtomRole
{
  case phosphate
  case o5Prime
  case c5Prime
  case c4Prime
  case o4Prime
  case c1Prime
  case c2Prime
  case c3Prime
  case o3Prime
}

public func dnaBackboneAtomRole(for atom: SKAsymmetricAtom) -> DNABackboneAtomRole?
{
  guard SKNucleotide.isNucleotideResidueName(atom.residueName) else {return nil}
  return dnaBackboneAtomRoleForName(atom.displayName)
}

private func dnaBackboneAtomRoleForName(_ atomName: String) -> DNABackboneAtomRole?
{
  let name: String = SKNucleotide.normalizedAtomName(atomName)
  switch name
  {
  case "P": return .phosphate
  case "O5'": return .o5Prime
  case "C5'": return .c5Prime
  case "C4'": return .c4Prime
  case "O4'": return .o4Prime
  case "C1'": return .c1Prime
  case "C2'": return .c2Prime
  case "C3'": return .c3Prime
  case "O3'": return .o3Prime
  default: return nil
  }
}

public struct DNABackboneResidue
{
  public var residueName: String
  public var residueSequenceNumber: Int
  public var codeForInsertionOfResidues: Character
  public var phosphate: SKAsymmetricAtom?
  public var o5Prime: SKAsymmetricAtom?
  public var c5Prime: SKAsymmetricAtom?
  public var c4Prime: SKAsymmetricAtom?
  public var o4Prime: SKAsymmetricAtom?
  public var c1Prime: SKAsymmetricAtom?
  public var c2Prime: SKAsymmetricAtom?
  public var c3Prime: SKAsymmetricAtom?
  public var o3Prime: SKAsymmetricAtom?

  public init(residueName: String,
              residueSequenceNumber: Int,
              codeForInsertionOfResidues: Character,
              phosphate: SKAsymmetricAtom?,
              o5Prime: SKAsymmetricAtom?,
              c5Prime: SKAsymmetricAtom?,
              c4Prime: SKAsymmetricAtom?,
              o4Prime: SKAsymmetricAtom?,
              c1Prime: SKAsymmetricAtom?,
              c2Prime: SKAsymmetricAtom?,
              c3Prime: SKAsymmetricAtom?,
              o3Prime: SKAsymmetricAtom?)
  {
    self.residueName = residueName
    self.residueSequenceNumber = residueSequenceNumber
    self.codeForInsertionOfResidues = codeForInsertionOfResidues
    self.phosphate = phosphate
    self.o5Prime = o5Prime
    self.c5Prime = c5Prime
    self.c4Prime = c4Prime
    self.o4Prime = o4Prime
    self.c1Prime = c1Prime
    self.c2Prime = c2Prime
    self.c3Prime = c3Prime
    self.o3Prime = o3Prime
  }

  public func ribbonCenterAtom() -> SKAsymmetricAtom?
  {
    if let phosphate: SKAsymmetricAtom = phosphate {return phosphate}
    if let c1Prime: SKAsymmetricAtom = c1Prime {return c1Prime}
    return c4Prime
  }

  public var backboneAtoms: [SKAsymmetricAtom]
  {
    return [phosphate, o5Prime, c5Prime, c4Prime, o4Prime, c1Prime, c3Prime, o3Prime].compactMap{$0}
  }
}

public struct DNABackboneChain
{
  public var chainIdentifier: Character
  public var residues: [DNABackboneResidue]

  public init(chainIdentifier: Character, residues: [DNABackboneResidue])
  {
    self.chainIdentifier = chainIdentifier
    self.residues = residues
  }
}

public struct DNABackbone
{
  public var chains: [DNABackboneChain] = []

  public init(chains: [DNABackboneChain] = [])
  {
    self.chains = chains
  }

  public var nucleotideResidueCount: Int
  {
    return chains.reduce(0) { partial, chain in
      partial + chain.residues.reduce(0) { $0 + ($1.ribbonCenterAtom() == nil ? 0 : 1) }
    }
  }

  public static func build(from atoms: [SKAsymmetricAtom]) -> DNABackbone
  {
    struct MutableResidue
    {
      var residueName: String
      var phosphate: SKAsymmetricAtom?
      var o5Prime: SKAsymmetricAtom?
      var c5Prime: SKAsymmetricAtom?
      var c4Prime: SKAsymmetricAtom?
      var o4Prime: SKAsymmetricAtom?
      var c1Prime: SKAsymmetricAtom?
      var c2Prime: SKAsymmetricAtom?
      var c3Prime: SKAsymmetricAtom?
      var o3Prime: SKAsymmetricAtom?
    }

    func assignRole(_ residue: inout MutableResidue, role: DNABackboneAtomRole, atom: SKAsymmetricAtom)
    {
      switch role
      {
      case .phosphate: residue.phosphate = atom
      case .o5Prime: residue.o5Prime = atom
      case .c5Prime: residue.c5Prime = atom
      case .c4Prime: residue.c4Prime = atom
      case .o4Prime: residue.o4Prime = atom
      case .c1Prime: residue.c1Prime = atom
      case .c2Prime: residue.c2Prime = atom
      case .c3Prime: residue.c3Prime = atom
      case .o3Prime: residue.o3Prime = atom
      }
    }

    var chainOrder: [Character] = []
    var residuesByChain: [Character: [PolymerResidueKey: MutableResidue]] = [:]
    var residueOrderByChain: [Character: [PolymerResidueKey]] = [:]

    for atom in atoms
    {
      guard SKNucleotide.isNucleotideResidueName(atom.residueName) else { continue }
      guard let role: DNABackboneAtomRole = dnaBackboneAtomRole(for: atom) else { continue }
      atom.backBoneAtom = true

      let chainID: Character = atom.chainIdentifier
      let key: PolymerResidueKey = PolymerResidueKey(atom: atom)

      if residuesByChain[chainID] == nil
      {
        chainOrder.append(chainID)
        residuesByChain[chainID] = [:]
        residueOrderByChain[chainID] = []
      }

      var chainResidues: [PolymerResidueKey: MutableResidue] = residuesByChain[chainID] ?? [:]
      if chainResidues[key] == nil
      {
        residueOrderByChain[chainID, default: []].append(key)
        chainResidues[key] = MutableResidue(residueName: atom.residueName)
      }

      var residue: MutableResidue = chainResidues[key] ?? MutableResidue(residueName: atom.residueName)
      assignRole(&residue, role: role, atom: atom)
      chainResidues[key] = residue
      residuesByChain[chainID] = chainResidues
    }

    var backbone: DNABackbone = DNABackbone()
    for chainId in chainOrder
    {
      guard let residueMap: [PolymerResidueKey: MutableResidue] = residuesByChain[chainId],
            let residueKeys: [PolymerResidueKey] = residueOrderByChain[chainId] else { continue }

      let sortedKeys: [PolymerResidueKey] = residueKeys.sorted()
      let residues: [DNABackboneResidue] = sortedKeys.compactMap
      { key in
        guard let mutableResidue: MutableResidue = residueMap[key] else {return nil}
        let residue: DNABackboneResidue = DNABackboneResidue(residueName: mutableResidue.residueName,
                                                             residueSequenceNumber: key.residueSequenceNumber,
                                                             codeForInsertionOfResidues: key.codeForInsertionOfResidues,
                                                             phosphate: mutableResidue.phosphate,
                                                             o5Prime: mutableResidue.o5Prime,
                                                             c5Prime: mutableResidue.c5Prime,
                                                             c4Prime: mutableResidue.c4Prime,
                                                             o4Prime: mutableResidue.o4Prime,
                                                             c1Prime: mutableResidue.c1Prime,
                                                             c2Prime: mutableResidue.c2Prime,
                                                             c3Prime: mutableResidue.c3Prime,
                                                             o3Prime: mutableResidue.o3Prime)
        return residue.ribbonCenterAtom() == nil ? nil : residue
      }
      if !residues.isEmpty
      {
        backbone.chains.append(DNABackboneChain(chainIdentifier: chainId, residues: residues))
      }
    }
    return backbone
  }

  public func toProteinBackbone() -> ProteinBackbone
  {
    var proteinChains: [ProteinBackboneChain] = []
    proteinChains.reserveCapacity(chains.count)
    for chain in chains
    {
      var proteinResidues: [ProteinBackboneResidue] = []
      proteinResidues.reserveCapacity(chain.residues.count)
      for residue in chain.residues
      {
        guard let centerAtom: SKAsymmetricAtom = residue.ribbonCenterAtom() else {continue}
        proteinResidues.append(ProteinBackboneResidue(residueName: residue.residueName,
                                                        residueSequenceNumber: residue.residueSequenceNumber,
                                                        codeForInsertionOfResidues: residue.codeForInsertionOfResidues,
                                                        nitrogen: residue.c2Prime ?? residue.o4Prime,
                                                        alphaCarbon: centerAtom,
                                                        carbonylCarbon: residue.c3Prime ?? residue.c5Prime,
                                                        carbonylOxygen: residue.c2Prime ?? residue.o3Prime))
      }
      if !proteinResidues.isEmpty
      {
        proteinChains.append(ProteinBackboneChain(chainIdentifier: chain.chainIdentifier, residues: proteinResidues))
      }
    }
    return ProteinBackbone(chains: proteinChains)
  }
}

// MARK: - Polymer Backbone

public struct PolymerPendantRing
{
  public var anchorNodeIndex: Int
  public var anchorAtom: SKAsymmetricAtom
  public var stemStartPosition: SIMD3<Double>
  public var attachmentPosition: SIMD3<Double>
  public var ringPositions: [SIMD3<Double>]
  public var isInChain: Bool

  public init(anchorNodeIndex: Int,
              anchorAtom: SKAsymmetricAtom,
              stemStartPosition: SIMD3<Double>,
              attachmentPosition: SIMD3<Double>,
              ringPositions: [SIMD3<Double>],
              isInChain: Bool)
  {
    self.anchorNodeIndex = anchorNodeIndex
    self.anchorAtom = anchorAtom
    self.stemStartPosition = stemStartPosition
    self.attachmentPosition = attachmentPosition
    self.ringPositions = ringPositions
    self.isInChain = isInChain
  }
}

public enum PolymerStereocenterSign: Int, Sendable
{
  case achiral = 0
  case plus = 1   // D / + side of local zigzag plane
  case minus = -1 // L / − side of local zigzag plane

  public var shortLabel: String
  {
    switch self
    {
    case .achiral: return ""
    case .plus: return "D"
    case .minus: return "L"
    }
  }
}

public enum PolymerDiadKind: Int, Sendable
{
  case none = 0
  case meso = 1    // m (same stereocenter sign: isotactic step)
  case racemo = 2  // r (opposite stereocenter sign: syndiotactic step)
}

public enum PolymerTacticityClass: Int, Sendable
{
  case achiral = 0
  case isotactic = 1
  case syndiotactic = 2
  case atactic = 3

  public var displayName: String
  {
    switch self
    {
    case .achiral: return "Achiral"
    case .isotactic: return "Isotactic"
    case .syndiotactic: return "Syndiotactic"
    case .atactic: return "Atactic"
    }
  }
}

public struct PolymerTacticitySummary: Sendable
{
  public var classification: PolymerTacticityClass
  public var stereocenterCount: Int
  public var mesoCount: Int
  public var racemoCount: Int

  public var totalDiads: Int { return mesoCount + racemoCount }

  public var mesoFraction: Double?
  {
    let total: Int = totalDiads
    guard total > 0 else { return nil }
    return Double(mesoCount) / Double(total)
  }

  public init(classification: PolymerTacticityClass = .achiral,
              stereocenterCount: Int = 0,
              mesoCount: Int = 0,
              racemoCount: Int = 0)
  {
    self.classification = classification
    self.stereocenterCount = stereocenterCount
    self.mesoCount = mesoCount
    self.racemoCount = racemoCount
  }
}

public struct PolymerBackboneNode
{
  public var atom: SKAsymmetricAtom
  public var position: SIMD3<Double>
  public var sideGroupDirection: SIMD3<Double>?
  public var sideGroupTipPosition: SIMD3<Double>?
  public var localPlaneNormal: SIMD3<Double>?
  public var stereocenter: PolymerStereocenterSign
  public var diadKind: PolymerDiadKind
  public var residueName: String
  public var residueSequenceNumber: Int

  public init(atom: SKAsymmetricAtom,
              position: SIMD3<Double>,
              sideGroupDirection: SIMD3<Double>?,
              sideGroupTipPosition: SIMD3<Double>? = nil,
              localPlaneNormal: SIMD3<Double>? = nil,
              stereocenter: PolymerStereocenterSign = .achiral,
              diadKind: PolymerDiadKind = .none,
              residueName: String,
              residueSequenceNumber: Int)
  {
    self.atom = atom
    self.position = position
    self.sideGroupDirection = sideGroupDirection
    self.sideGroupTipPosition = sideGroupTipPosition
    self.localPlaneNormal = localPlaneNormal
    self.stereocenter = stereocenter
    self.diadKind = diadKind
    self.residueName = residueName
    self.residueSequenceNumber = residueSequenceNumber
  }
}

public struct PolymerMonomer
{
  public var index: Int
  public var name: String
  public var shortCode: String
  public var formula: String
  public var nodeRange: Range<Int>
  public var stereocenter: PolymerStereocenterSign
  public var atoms: [SKAsymmetricAtom]

  public init(index: Int,
              name: String,
              shortCode: String,
              formula: String,
              nodeRange: Range<Int>,
              stereocenter: PolymerStereocenterSign = .achiral,
              atoms: [SKAsymmetricAtom])
  {
    self.index = index
    self.name = name
    self.shortCode = shortCode
    self.formula = formula
    self.nodeRange = nodeRange
    self.stereocenter = stereocenter
    self.atoms = atoms
  }
}

public enum PolymerMonomerCatalog
{
  private static let genericResidueNames: Set<String> = ["", "UNK", "MOL", "LIG", "POL", "RES", "DRG", "HET", "MON"]

  /// Extracts the monomer kind name (e.g. `"Styrene"` from `"Styrene 1"`) and 1-letter strip code.
  public static func parseMonomerDisplayName(_ displayName: String) -> (kindName: String, sequenceNumber: Int?, shortCode: String)
  {
    let trimmed: String = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    let parts: [Substring] = trimmed.split(separator: " ")
    if parts.count >= 2, let seq: Int = Int(parts.last ?? "")
    {
      let kind: String = parts.dropLast().joined(separator: " ")
      return (kind, seq, shortCode(forMonomerName: kind))
    }
    return (trimmed, nil, shortCode(forMonomerName: trimmed))
  }

  public static func shortCode(forMonomerName name: String) -> String
  {
    let lower: String = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    switch lower
    {
    case "styrene", "sty": return "S"
    case "ethylene", "eth": return "E"
    case "propylene", "prop", "pro": return "P"
    case "vinyl chloride", "pvc", "vc": return "V"
    case "tetrafluoroethylene", "tfe", "ptfe": return "F"
    case "ethylene oxide", "eo", "peo", "peg": return "O"
    case "propylene oxide", "po", "ppo": return "O"
    case "methyl methacrylate", "mma", "pmma": return "M"
    case "lactic acid", "lactide", "pla", "la": return "L"
    case "glycolic acid", "pga", "ga": return "G"
    case "acrylonitrile", "an", "pan": return "A"
    case "ethyleneimine", "ei", "pei": return "N"
    case "siloxane", "pdms", "dms": return "X"
    case "terephthalate", "pet": return "T"
    case "butadiene", "bd": return "B"
    case "isoprene", "ip": return "I"
    case "caprolactone", "pcl": return "C"
    case "amide", "nylon": return "N"
    case "urethane", "pu": return "U"
    default:
      if let ch: Character = name.first(where: { $0.isLetter })
      {
        return String(ch).uppercased()
      }
      return "M"
    }
  }

  public static func isGenericResidueName(_ residueName: String) -> Bool
  {
    return genericResidueNames.contains(residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
  }

  public static func hillFormula(for atoms: [SKAsymmetricAtom], elements: [SKElement]) -> String
  {
    var counts: [String: Int] = [:]
    for atom in atoms
    {
      let z: Int = atom.elementIdentifier
      let sym: String = (z >= 0 && z < elements.count && !elements[z].chemicalSymbol.isEmpty) ? elements[z].chemicalSymbol : "?"
      counts[sym, default: 0] += 1
    }
    var parts: [String] = []
    if let c: Int = counts.removeValue(forKey: "C")
    {
      parts.append(c == 1 ? "C" : "C\(c)")
      if let h: Int = counts.removeValue(forKey: "H")
      {
        parts.append(h == 1 ? "H" : "H\(h)")
      }
    }
    for sym in counts.keys.sorted()
    {
      if let n: Int = counts[sym]
      {
        parts.append(n == 1 ? sym : "\(sym)\(n)")
      }
    }
    return parts.joined()
  }

  public static func identifyMonomer(atoms: [SKAsymmetricAtom],
                                     explicitResidueName: String?,
                                     hasPendantSixRing: Bool,
                                     hasInChainSixRing: Bool,
                                     elements: [SKElement]) -> (name: String, shortCode: String, formula: String)
  {
    let formula: String = hillFormula(for: atoms, elements: elements)
    if let explicit: String = explicitResidueName?.trimmingCharacters(in: .whitespacesAndNewlines),
       !isGenericResidueName(explicit)
    {
      return (explicit, shortCode(forMonomerName: explicit), formula)
    }

    var heavyCounts: [Int: Int] = [:]
    for atom in atoms where atom.elementIdentifier > 1
    {
      heavyCounts[atom.elementIdentifier, default: 0] += 1
    }
    let c: Int = heavyCounts[6] ?? 0
    let n: Int = heavyCounts[7] ?? 0
    let o: Int = heavyCounts[8] ?? 0
    let f: Int = heavyCounts[9] ?? 0
    let si: Int = heavyCounts[14] ?? 0
    let cl: Int = heavyCounts[17] ?? 0
    let totalHeavy: Int = heavyCounts.values.reduce(0, +)

    if hasPendantSixRing && c == 8 && totalHeavy == 8 { return ("Styrene", "S", formula) }
    if hasInChainSixRing && c == 10 && o == 4 && totalHeavy == 14 { return ("PET", "T", formula) }
    if c == 2 && totalHeavy == 2 { return ("Ethylene", "E", formula) }
    if c == 3 && totalHeavy == 3 { return ("Propylene", "P", formula) }
    if c == 4 && totalHeavy == 4 { return ("Butadiene", "B", formula) }
    if c == 5 && totalHeavy == 5 { return ("Isoprene", "I", formula) }
    if c == 2 && cl == 1 && totalHeavy == 3 { return ("Vinyl Chloride", "V", formula) }
    if c == 2 && f == 4 && totalHeavy == 6 { return ("Tetrafluoroethylene", "F", formula) }
    if c == 2 && o == 1 && totalHeavy == 3 { return ("Ethylene Oxide", "O", formula) }
    if c == 3 && o == 1 && totalHeavy == 4 { return ("Propylene Oxide", "O", formula) }
    if c == 5 && o == 2 && totalHeavy == 7 { return ("Methyl Methacrylate", "M", formula) }
    if c == 3 && o == 2 && totalHeavy == 5 { return ("Lactic Acid", "L", formula) }
    if c == 2 && o == 2 && totalHeavy == 4 { return ("Glycolic Acid", "G", formula) }
    if c == 3 && n == 1 && totalHeavy == 4 { return ("Acrylonitrile", "A", formula) }
    if c == 2 && n == 1 && totalHeavy == 3 { return ("Ethyleneimine", "N", formula) }
    if c == 2 && si == 1 && o == 1 && totalHeavy == 4 { return ("Siloxane", "X", formula) }
    if c == 6 && o == 2 && totalHeavy == 8 { return ("Caprolactone", "C", formula) }

    return (formula.isEmpty ? "Monomer" : formula, "M", formula)
  }
}

public struct PolymerBackboneChain
{
  public var chainIndex: Int
  public var chainIdentifier: Character
  public var nodes: [PolymerBackboneNode]
  public var rings: [PolymerPendantRing]
  public var monomers: [PolymerMonomer]
  public var tacticity: PolymerTacticitySummary
  public var isClosedLoop: Bool
  /// Displacement to the next copy of the first node for a chain crossing
  /// the cell boundary. A translational repeat is distinct from a ring.
  public var repeatTranslation: SIMD3<Double>?

  public init(chainIndex: Int,
              chainIdentifier: Character,
              nodes: [PolymerBackboneNode],
              rings: [PolymerPendantRing],
              monomers: [PolymerMonomer] = [],
              tacticity: PolymerTacticitySummary = PolymerTacticitySummary(),
              isClosedLoop: Bool)
  {
    self.chainIndex = chainIndex
    self.chainIdentifier = chainIdentifier
    self.nodes = nodes
    self.rings = rings
    self.monomers = monomers
    self.tacticity = tacticity
    self.isClosedLoop = isClosedLoop
  }
}

public struct PolymerBackbone
{
  /// Stored in the four-character segment field alongside backbone flags,
  /// serial numbers and residue IDs for chains with an explicit vinyl repeat.
  public static let vinylSegment = "iRVP"

  public var chains: [PolymerBackboneChain] = []
  public var chainAtomIDs: Set<ObjectIdentifier> = []

  public init(chains: [PolymerBackboneChain] = [], chainAtomIDs: Set<ObjectIdentifier> = [])
  {
    self.chains = chains
    self.chainAtomIDs = chainAtomIDs
  }

  public var nodeCount: Int
  {
    return chains.reduce(0) { $0 + $1.nodes.count }
  }

  public var ringCount: Int
  {
    return chains.reduce(0) { $0 + $1.rings.count }
  }

  public var tacticity: PolymerTacticitySummary
  {
    let stereoTotal: Int = chains.reduce(0) { $0 + $1.tacticity.stereocenterCount }
    let mesoTotal: Int = chains.reduce(0) { $0 + $1.tacticity.mesoCount }
    let racemoTotal: Int = chains.reduce(0) { $0 + $1.tacticity.racemoCount }
    let totalDiads: Int = mesoTotal + racemoTotal
    let classification: PolymerTacticityClass
    if stereoTotal < 2 || totalDiads == 0
    {
      classification = .achiral
    }
    else
    {
      let frac: Double = Double(mesoTotal) / Double(totalDiads)
      if frac >= 0.85 { classification = .isotactic }
      else if frac <= 0.15 { classification = .syndiotactic }
      else { classification = .atactic }
    }
    return PolymerTacticitySummary(classification: classification,
                                   stereocenterCount: stereoTotal,
                                   mesoCount: mesoTotal,
                                   racemoCount: racemoTotal)
  }

  /// Extracts main-chain paths, pendant rings, and in-chain rings topologically from heavy-atom covalent
  /// connectivity. Supports linear, branched, cyclic, multi-chain, and periodic synthetic polymers.
  public static func build(from atoms: [SKAsymmetricAtom],
                           cell: SKCell? = nil,
                           isPeriodic: Bool = false,
                           isFractional: Bool = false,
                           bonds: [SKBondNode]? = nil) -> PolymerBackbone
  {
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    let heavyAtoms: [SKAsymmetricAtom] = atoms.filter { $0.elementIdentifier > 1 }
    let count: Int = heavyAtoms.count
    guard count >= 4 else { return PolymerBackbone() }

    let usePeriodicCell: Bool = isPeriodic && cell != nil
    let activeCell: SKCell? = cell

    var cartesianPositions: [SIMD3<Double>] = []
    var fractionalPositions: [SIMD3<Double>] = []
    var covalentRadii: [Double] = []
    cartesianPositions.reserveCapacity(count)
    covalentRadii.reserveCapacity(count)
    if usePeriodicCell { fractionalPositions.reserveCapacity(count) }

    for atom in heavyAtoms
    {
      let z: Int = atom.elementIdentifier
      let r: Double = (z >= 0 && z < elements.count && elements[z].covalentRadius > 0.1) ? elements[z].covalentRadius : 0.77
      covalentRadii.append(r)

      if let c: SKCell = activeCell, isFractional
      {
        cartesianPositions.append(c.convertToCartesian(atom.position))
        if usePeriodicCell { fractionalPositions.append(atom.position) }
      }
      else
      {
        cartesianPositions.append(atom.position)
        if usePeriodicCell, let c: SKCell = activeCell
        {
          fractionalPositions.append(c.convertToFractional(atom.position))
        }
      }
    }

    func minimumImageDelta(from i: Int, to j: Int) -> SIMD3<Double>
    {
      if usePeriodicCell, let c: SKCell = activeCell
      {
        var df: SIMD3<Double> = fractionalPositions[j] - fractionalPositions[i]
        df.x -= floor(df.x + 0.5)
        df.y -= floor(df.y + 0.5)
        df.z -= floor(df.z + 0.5)
        return c.convertToCartesian(df)
      }
      return cartesianPositions[j] - cartesianPositions[i]
    }

    // 1. Build heavy-atom covalent adjacency list.
    var adjacency: [[Int]] = Array(repeating: [], count: count)
    let bondTolerance: Double = 0.45
    let maxBondLength: Double = 2.6

    // Builder chains carry an exact graph. Close contacts in a coil must not
    // introduce shortcuts, and a short periodic repeat is not a molecular ring.
    let explicit = bonds?.isEmpty == false && atoms.allSatisfy { $0.segmentIdentifier == vinylSegment }
    var hydrogenParents: [ObjectIdentifier: Int] = [:]
    if explicit, let bonds
    {
      let indices = Dictionary(uniqueKeysWithValues: heavyAtoms.enumerated().map { (ObjectIdentifier($1), $0) })
      for bond in bonds
      {
        guard let a = bond.atom1.asymmetricParentAtom, let b = bond.atom2.asymmetricParentAtom else { continue }
        if a.elementIdentifier == 1 { hydrogenParents[ObjectIdentifier(a)] = indices[ObjectIdentifier(b)]; continue }
        if b.elementIdentifier == 1 { hydrogenParents[ObjectIdentifier(b)] = indices[ObjectIdentifier(a)]; continue }
        guard let i = indices[ObjectIdentifier(a)], let j = indices[ObjectIdentifier(b)], i != j else { continue }
        // A cured pendant bond joins two repeats, but does not change
        // either primary chain's ribbon path or its residue assignment.
        if !a.backBoneAtom && !b.backBoneAtom &&
           (a.chainIdentifier != b.chainIdentifier || a.residueSequenceNumber != b.residueSequenceNumber) { continue }
        adjacency[i].append(j)
        adjacency[j].append(i)
      }
    }
    else if usePeriodicCell, let c: SKCell = activeCell
    {
      let aLen: Double = max(c.a, 1.0)
      let bLen: Double = max(c.b, 1.0)
      let cLen: Double = max(c.c, 1.0)
      let nx: Int = max(1, min(64, Int(floor(aLen / maxBondLength))))
      let ny: Int = max(1, min(64, Int(floor(bLen / maxBondLength))))
      let nz: Int = max(1, min(64, Int(floor(cLen / maxBondLength))))

      if nx * ny * nz <= 8 || count <= 512
      {
        for i in 0..<count
        {
          let ri: Double = covalentRadii[i]
          for j in (i + 1)..<count
          {
            let maxD: Double = min(ri + covalentRadii[j] + bondTolerance, maxBondLength)
            let d2: Double = length_squared(minimumImageDelta(from: i, to: j))
            if d2 >= 0.16 && d2 <= maxD * maxD
            {
              adjacency[i].append(j)
              adjacency[j].append(i)
            }
          }
        }
      }
      else
      {
        struct GridKey: Hashable { let x: Int; let y: Int; let z: Int }
        var buckets: [GridKey: [Int]] = [:]
        buckets.reserveCapacity(count)
        for i in 0..<count
        {
          let f: SIMD3<Double> = fractionalPositions[i]
          let fx: Double = f.x - floor(f.x)
          let fy: Double = f.y - floor(f.y)
          let fz: Double = f.z - floor(f.z)
          let gx: Int = min(nx - 1, max(0, Int(floor(fx * Double(nx)))))
          let gy: Int = min(ny - 1, max(0, Int(floor(fy * Double(ny)))))
          let gz: Int = min(nz - 1, max(0, Int(floor(fz * Double(nz)))))
          buckets[GridKey(x: gx, y: gy, z: gz), default: []].append(i)
        }
        for i in 0..<count
        {
          let f: SIMD3<Double> = fractionalPositions[i]
          let fx: Double = f.x - floor(f.x)
          let fy: Double = f.y - floor(f.y)
          let fz: Double = f.z - floor(f.z)
          let gx: Int = min(nx - 1, max(0, Int(floor(fx * Double(nx)))))
          let gy: Int = min(ny - 1, max(0, Int(floor(fy * Double(ny)))))
          let gz: Int = min(nz - 1, max(0, Int(floor(fz * Double(nz)))))
          let ri: Double = covalentRadii[i]
          for dx in -1...1
          {
            let tx: Int = (gx + dx + nx) % nx
            for dy in -1...1
            {
              let ty: Int = (gy + dy + ny) % ny
              for dz in -1...1
              {
                let tz: Int = (gz + dz + nz) % nz
                guard let candidates: [Int] = buckets[GridKey(x: tx, y: ty, z: tz)] else { continue }
                for j in candidates where j > i
                {
                  let maxD: Double = min(ri + covalentRadii[j] + bondTolerance, maxBondLength)
                  let d2: Double = length_squared(minimumImageDelta(from: i, to: j))
                  if d2 >= 0.16 && d2 <= maxD * maxD
                  {
                    adjacency[i].append(j)
                    adjacency[j].append(i)
                  }
                }
              }
            }
          }
        }
      }
    }
    else
    {
      struct GridKey: Hashable { let x: Int; let y: Int; let z: Int }
      let cellSize: Double = maxBondLength
      var buckets: [GridKey: [Int]] = [:]
      buckets.reserveCapacity(count)
      for i in 0..<count
      {
        let p: SIMD3<Double> = cartesianPositions[i]
        let key: GridKey = GridKey(x: Int(floor(p.x / cellSize)),
                                   y: Int(floor(p.y / cellSize)),
                                   z: Int(floor(p.z / cellSize)))
        buckets[key, default: []].append(i)
      }
      for i in 0..<count
      {
        let p: SIMD3<Double> = cartesianPositions[i]
        let gx: Int = Int(floor(p.x / cellSize))
        let gy: Int = Int(floor(p.y / cellSize))
        let gz: Int = Int(floor(p.z / cellSize))
        let ri: Double = covalentRadii[i]
        for dx in -1...1
        {
          for dy in -1...1
          {
            for dz in -1...1
            {
              guard let candidates: [Int] = buckets[GridKey(x: gx + dx, y: gy + dy, z: gz + dz)] else { continue }
              for j in candidates where j > i
              {
                let maxD: Double = min(ri + covalentRadii[j] + bondTolerance, maxBondLength)
                let d2: Double = length_squared(cartesianPositions[j] - p)
                if d2 >= 0.16 && d2 <= maxD * maxD
                {
                  adjacency[i].append(j)
                  adjacency[j].append(i)
                }
              }
            }
          }
        }
      }
    }

    // 2. Find connected components.
    var visited: [Bool] = Array(repeating: false, count: count)
    var components: [[Int]] = []
    for start in 0..<count where !visited[start]
    {
      var queue: [Int] = [start]
      var head: Int = 0
      visited[start] = true
      while head < queue.count
      {
        let u: Int = queue[head]
        head += 1
        for v in adjacency[u] where !visited[v]
        {
          visited[v] = true
          queue.append(v)
        }
      }
      components.append(queue)
    }

    let largeComponents: [[Int]] = components.filter { $0.count >= 6 }
    var polymerComponents: [[Int]] = largeComponents.isEmpty ? components.filter { $0.count >= 4 } : largeComponents
    guard !polymerComponents.isEmpty else { return PolymerBackbone() }

    // Sort deterministically so chain colors are stable.
    polymerComponents.sort
    { lhs, rhs in
      if lhs.count != rhs.count { return lhs.count > rhs.count }
      let lTag: Int = lhs.map { heavyAtoms[$0].tag }.min() ?? 0
      let rTag: Int = rhs.map { heavyAtoms[$0].tag }.min() ?? 0
      return lTag < rTag
    }

    var chains: [PolymerBackboneChain] = []
    var chainAtomIDs: Set<ObjectIdentifier> = []

    for (chainIndex, component) in polymerComponents.enumerated()
    {
      for idx in component
      {
        chainAtomIDs.insert(ObjectIdentifier(heavyAtoms[idx]))
      }

      // 3. Detect chordless minimal rings of size 5...7 within this component.
      let compSet: Set<Int> = Set(component)
      var seenRingKeys: Set<[Int]> = []
      var rings: [[Int]] = []

      for u in component where !explicit || !heavyAtoms[u].backBoneAtom
      {
        for v in adjacency[u] where v > u && compSet.contains(v)
        {
          // BFS from u to v avoiding edge (u, v), max depth 6.
          var parent: [Int: Int] = [u: -1]
          var depth: [Int: Int] = [u: 0]
          var queue: [Int] = [u]
          var head: Int = 0
          var found: Bool = false

          while head < queue.count
          {
            let curr: Int = queue[head]
            head += 1
            let d: Int = depth[curr] ?? 0
            if d >= 6 { continue }
            for next in adjacency[curr]
            {
              if (curr == u && next == v) || (curr == v && next == u) { continue }
              if parent[next] != nil { continue }
              parent[next] = curr
              depth[next] = d + 1
              if next == v
              {
                found = true
                break
              }
              queue.append(next)
            }
            if found { break }
          }

          if found
          {
            var cycle: [Int] = []
            var curr: Int = v
            while curr != -1
            {
              cycle.append(curr)
              curr = parent[curr] ?? -1
            }
            if cycle.count >= 5 && cycle.count <= 7
            {
              let key: [Int] = cycle.sorted()
              if !seenRingKeys.contains(key)
              {
                // Verify chordless (every vertex in cycle has exactly 2 neighbors in cycle).
                let cycleSet: Set<Int> = Set(cycle)
                let chordless: Bool = cycle.allSatisfy
                { node in
                  let inCycleDegree: Int = adjacency[node].reduce(0) { $0 + (cycleSet.contains($1) ? 1 : 0) }
                  return inCycleDegree == 2
                }
                if chordless
                {
                  seenRingKeys.insert(key)
                  rings.append(cycle)
                }
              }
            }
          }
        }
      }

      // 4. Group fused rings (sharing >= 2 atoms) and classify pendant vs in-chain rings.
      var ringClusterID: [Int] = Array(repeating: -1, count: rings.count)
      var ringClusters: [[Int]] = []
      let ringSets: [Set<Int>] = rings.map { Set($0) }
      for r in 0..<rings.count where ringClusterID[r] == -1
      {
        let cid: Int = ringClusters.count
        var cluster: [Int] = [r]
        ringClusterID[r] = cid
        var head: Int = 0
        while head < cluster.count
        {
          let curr: Int = cluster[head]
          head += 1
          for other in 0..<rings.count where ringClusterID[other] == -1
          {
            if ringSets[curr].intersection(ringSets[other]).count >= 2
            {
              ringClusterID[other] = cid
              cluster.append(other)
            }
          }
        }
        ringClusters.append(cluster)
      }

      var excludedPendantVertices: Set<Int> = []
      var pendantRingInfos: [(ring: [Int], attachmentVertex: Int, anchorVertex: Int)] = []
      var inChainRingInfos: [[Int]] = []

      for cluster in ringClusters
      {
        var clusterVertices: Set<Int> = []
        for r in cluster { clusterVertices.formUnion(rings[r]) }

        // Find external neighbors and count major external branches (size >= 4 heavy atoms).
        var majorAttachments: [(ringVertex: Int, externalVertex: Int)] = []
        var minorSubstituentVertices: Set<Int> = []

        for rv in clusterVertices
        {
          for nb in adjacency[rv] where !clusterVertices.contains(nb)
          {
            // BFS from nb without entering clusterVertices (stop once we know size >= 4).
            var subVisited: Set<Int> = [nb]
            var q: [Int] = [nb]
            var h: Int = 0
            while h < q.count && subVisited.count < 4
            {
              let curr: Int = q[h]
              h += 1
              for nxt in adjacency[curr] where !clusterVertices.contains(nxt) && !subVisited.contains(nxt)
              {
                subVisited.insert(nxt)
                q.append(nxt)
              }
            }
            if subVisited.count >= 4
            {
              majorAttachments.append((ringVertex: rv, externalVertex: nb))
            }
            else
            {
              minorSubstituentVertices.formUnion(subVisited)
            }
          }
        }

        if majorAttachments.count == 1
        {
          let attach: (ringVertex: Int, externalVertex: Int) = majorAttachments[0]
          excludedPendantVertices.formUnion(clusterVertices)
          excludedPendantVertices.formUnion(minorSubstituentVertices)
          for r in cluster
          {
            let ringVerts: [Int] = rings[r]
            let attachVert: Int = ringVerts.contains(attach.ringVertex) ? attach.ringVertex : ringVerts[0]
            pendantRingInfos.append((ring: ringVerts, attachmentVertex: attachVert, anchorVertex: attach.externalVertex))
          }
        }
        else if majorAttachments.count >= 2
        {
          for r in cluster
          {
            inChainRingInfos.append(rings[r])
          }
        }
      }

      // 5. Extract main-chain path on the core graph (component minus pendant rings).
      var coreVertices: [Int] = component.filter { !excludedPendantVertices.contains($0) }
      if coreVertices.count < 3
      {
        // Fallback: e.g., a small isolated aromatic ring molecule.
        coreVertices = component
        excludedPendantVertices.removeAll()
        pendantRingInfos.removeAll()
      }
      let coreSet: Set<Int> = Set(coreVertices)

      func coreBFS(from start: Int) -> (farthest: Int, parent: [Int: Int])
      {
        var parent: [Int: Int] = [start: -1]
        var queue: [Int] = [start]
        var head: Int = 0
        var last: Int = start
        while head < queue.count
        {
          let curr: Int = queue[head]
          head += 1
          last = curr
          for nxt in adjacency[curr] where coreSet.contains(nxt) && parent[nxt] == nil
          {
            parent[nxt] = curr
            queue.append(nxt)
          }
        }
        return (last, parent)
      }

      // Check for a pure macrocycle (every core vertex has degree 2 in core).
      let isPureCycle: Bool = coreVertices.count >= 6 && coreVertices.allSatisfy
      { v in
        let deg: Int = adjacency[v].reduce(0) { $0 + (coreSet.contains($1) ? 1 : 0) }
        return deg == 2
      }

      var rawPath: [Int] = []
      var isClosedLoop: Bool = false

      let marked = explicit ? component.filter { heavyAtoms[$0].backBoneAtom }.sorted {
        heavyAtoms[$0].serialNumber < heavyAtoms[$1].serialNumber
      } : []
      if marked.count >= 4 && zip(marked, marked.dropFirst()).allSatisfy({ adjacency[$0].contains($1) })
      {
        rawPath = marked
      }
      else if isPureCycle
      {
        let startVertex: Int = coreVertices.min(by: { heavyAtoms[$0].tag < heavyAtoms[$1].tag }) ?? coreVertices[0]
        var seen: Set<Int> = [startVertex]
        rawPath.append(startVertex)
        var curr: Int = startVertex
        while true
        {
          let nextCandidates: [Int] = adjacency[curr].filter { coreSet.contains($0) && !seen.contains($0) }
          guard let nxt: Int = nextCandidates.first else { break }
          seen.insert(nxt)
          rawPath.append(nxt)
          curr = nxt
        }
        isClosedLoop = rawPath.count >= 6
      }
      else
      {
        // Start from lowest-tag core vertex for deterministic orientation.
        let seed: Int = coreVertices.min(by: { heavyAtoms[$0].tag < heavyAtoms[$1].tag }) ?? coreVertices[0]
        let pass1: (farthest: Int, parent: [Int: Int]) = coreBFS(from: seed)
        let pass2: (farthest: Int, parent: [Int: Int]) = coreBFS(from: pass1.farthest)

        var curr: Int = pass2.farthest
        while curr != -1
        {
          rawPath.append(curr)
          curr = pass2.parent[curr] ?? -1
        }
        rawPath.reverse()
        // Keep deterministic end-to-end order (lowest atom tag first).
        if let first: Int = rawPath.first, let last: Int = rawPath.last, heavyAtoms[last].tag < heavyAtoms[first].tag
        {
          rawPath.reverse()
        }
      }

      guard rawPath.count >= 2 else { continue }

      // 6. Unwrap coordinates continuously along the backbone path.
      var unwrappedPositions: [SIMD3<Double>] = []
      unwrappedPositions.reserveCapacity(rawPath.count)
      unwrappedPositions.append(cartesianPositions[rawPath[0]])
      for k in 1..<rawPath.count
      {
        let delta: SIMD3<Double> = minimumImageDelta(from: rawPath[k - 1], to: rawPath[k])
        unwrappedPositions.append(unwrappedPositions[k - 1] + delta)
      }

      // Map core atom index -> path index & unwrapped position.
      var pathIndexByVertex: [Int: Int] = [:]
      for (k, v) in rawPath.enumerated()
      {
        pathIndexByVertex[v] = k
      }

      // Helper to find nearest backbone path index for any vertex (follows short linker stems from pendant rings).
      func resolveBackboneAnchor(from startVertex: Int) -> (nodeIndex: Int, pathToBackbone: [Int])?
      {
        if let idx: Int = pathIndexByVertex[startVertex]
        {
          return (idx, [startVertex])
        }
        var parent: [Int: Int] = [startVertex: -1]
        var queue: [Int] = [startVertex]
        var head: Int = 0
        while head < queue.count
        {
          let curr: Int = queue[head]
          head += 1
          for nxt in adjacency[curr] where parent[nxt] == nil && !excludedPendantVertices.contains(nxt)
          {
            parent[nxt] = curr
            if let idx: Int = pathIndexByVertex[nxt]
            {
              var stem: [Int] = []
              var p: Int = nxt
              while p != -1
              {
                stem.append(p)
                p = parent[p] ?? -1
              }
              return (idx, stem)
            }
            queue.append(nxt)
          }
        }
        return nil
      }

      // Unwrap a ring starting from a known anchor vertex and position.
      func unwrapRing(_ ringVertices: [Int], startingAt anchorVertex: Int, anchorPos: SIMD3<Double>, viaStem stem: [Int]) -> (attachmentPos: SIMD3<Double>, ringPositions: [SIMD3<Double>])
      {
        var posByVertex: [Int: SIMD3<Double>] = [anchorVertex: anchorPos]
        // Walk stem from backbone anchor to attachment vertex.
        if stem.count >= 2
        {
          for s in 1..<stem.count
          {
            let prev: Int = stem[s - 1]
            let curr: Int = stem[s]
            if let prevPos: SIMD3<Double> = posByVertex[prev]
            {
              posByVertex[curr] = prevPos + minimumImageDelta(from: prev, to: curr)
            }
          }
        }
        // Bridge from stem end into ring attachment vertex.
        let stemEnd: Int = stem.last ?? anchorVertex
        let attachIdxInRing: Int = ringVertices.firstIndex(where: { adjacency[stemEnd].contains($0) || $0 == stemEnd }) ?? 0
        let attachVertex: Int = ringVertices[attachIdxInRing]
        if posByVertex[attachVertex] == nil, let endPos: SIMD3<Double> = posByVertex[stemEnd]
        {
          posByVertex[attachVertex] = endPos + minimumImageDelta(from: stemEnd, to: attachVertex)
        }
        let attachPos: SIMD3<Double> = posByVertex[attachVertex] ?? anchorPos

        // Unwrap around the ring in cyclic order.
        var orderedPositions: [SIMD3<Double>] = Array(repeating: attachPos, count: ringVertices.count)
        orderedPositions[attachIdxInRing] = attachPos
        var prevIdx: Int = attachIdxInRing
        for step in 1..<ringVertices.count
        {
          let currIdx: Int = (attachIdxInRing + step) % ringVertices.count
          let delta: SIMD3<Double> = minimumImageDelta(from: ringVertices[prevIdx], to: ringVertices[currIdx])
          orderedPositions[currIdx] = orderedPositions[prevIdx] + delta
          prevIdx = currIdx
        }
        return (attachPos, orderedPositions)
      }

      var builtRings: [PolymerPendantRing] = []
      var sideDirectionsByNode: [Int: [SIMD3<Double>]] = [:]

      // Build pendant rings.
      for info in pendantRingInfos
      {
        guard let resolved = resolveBackboneAnchor(from: info.anchorVertex) else { continue }
        let anchorNodeIdx: Int = resolved.nodeIndex
        let anchorVertex: Int = rawPath[anchorNodeIdx]
        let anchorPos: SIMD3<Double> = unwrappedPositions[anchorNodeIdx]
        let unwrapped = unwrapRing(info.ring, startingAt: anchorVertex, anchorPos: anchorPos, viaStem: resolved.pathToBackbone)

        let ringCenter: SIMD3<Double> = unwrapped.ringPositions.reduce(SIMD3<Double>(0.0, 0.0, 0.0), +) / Double(unwrapped.ringPositions.count)
        let dir: SIMD3<Double> = ringCenter - anchorPos
        if length_squared(dir) > 1.0e-8
        {
          sideDirectionsByNode[anchorNodeIdx, default: []].append(normalize(dir))
        }

        builtRings.append(PolymerPendantRing(anchorNodeIndex: anchorNodeIdx,
                                             anchorAtom: heavyAtoms[anchorVertex],
                                             stemStartPosition: anchorPos,
                                             attachmentPosition: unwrapped.attachmentPos,
                                             ringPositions: unwrapped.ringPositions,
                                             isInChain: false))
      }

      // Build in-chain rings (e.g., PET phenylene, cellulose pyranose).
      for ringVerts in inChainRingInfos
      {
        guard let anchorPair = ringVerts.compactMap({ v -> (Int, Int)? in
          guard let idx: Int = pathIndexByVertex[v] else { return nil }
          return (v, idx)
        }).min(by: { $0.1 < $1.1 }) else { continue }
        let anchorVertex: Int = anchorPair.0
        let anchorNodeIdx: Int = anchorPair.1
        let anchorPos: SIMD3<Double> = unwrappedPositions[anchorNodeIdx]
        let unwrapped = unwrapRing(ringVerts, startingAt: anchorVertex, anchorPos: anchorPos, viaStem: [anchorVertex])
        builtRings.append(PolymerPendantRing(anchorNodeIndex: anchorNodeIdx,
                                             anchorAtom: heavyAtoms[anchorVertex],
                                             stemStartPosition: anchorPos,
                                             attachmentPosition: unwrapped.attachmentPos,
                                             ringPositions: unwrapped.ringPositions,
                                             isInChain: true))
      }

      // Add off-backbone heavy-atom side-group directions for nodes without pendant rings.
      for (k, v) in rawPath.enumerated()
      {
        let atom: SKAsymmetricAtom = heavyAtoms[v]
        atom.backBoneAtom = true
        if sideDirectionsByNode[k] == nil
        {
          for nb in adjacency[v] where pathIndexByVertex[nb] == nil
          {
            let delta: SIMD3<Double> = minimumImageDelta(from: v, to: nb)
            if length_squared(delta) > 1.0e-8
            {
              sideDirectionsByNode[k, default: []].append(normalize(delta))
            }
          }
        }
      }

      // Build PolymerBackboneNode array with conformation-invariant stereocenter handedness (D/L) & diads (m/r).
      func sideBranchPriority(from startVertex: Int, blocking backboneVertex: Int) -> (heavyCount: Int, rootZ: Int, zSum: Int)
      {
        var seen: Set<Int> = [backboneVertex, startVertex]
        var queue: [Int] = [startVertex]
        var head: Int = 0
        var zSum: Int = 0
        while head < queue.count && queue.count < 64
        {
          let curr: Int = queue[head]
          head += 1
          zSum += heavyAtoms[curr].elementIdentifier
          for nxt in adjacency[curr] where compSet.contains(nxt) && !seen.contains(nxt)
          {
            seen.insert(nxt)
            queue.append(nxt)
          }
        }
        return (queue.count, heavyAtoms[startVertex].elementIdentifier, zSum)
      }

      var nodes: [PolymerBackboneNode] = []
      nodes.reserveCapacity(rawPath.count)
      let pathCount: Int = rawPath.count
      // Across a translational seam the terminal sites are neighbors for
      // stereochemistry, but the ribbon must not close back through the cell.
      let periodicRepeat = explicit && usePeriodicCell && adjacency[rawPath[0]].contains(rawPath[pathCount - 1])
      let cyclicNeighbors = isClosedLoop || periodicRepeat

      for (k, v) in rawPath.enumerated()
      {
        let atom: SKAsymmetricAtom = heavyAtoms[v]
        var sideDir: SIMD3<Double>? = nil
        if let dirs: [SIMD3<Double>] = sideDirectionsByNode[k], !dirs.isEmpty
        {
          let sum: SIMD3<Double> = dirs.reduce(SIMD3<Double>(0.0, 0.0, 0.0), +)
          if length_squared(sum) > 1.0e-8 { sideDir = normalize(sum) }
        }

        var stereoSign: PolymerStereocenterSign = .achiral
        var planeNormal: SIMD3<Double>? = nil
        var sideTipPos: SIMD3<Double>? = nil

        let prevIdx: Int? = (k > 0) ? (k - 1) : (cyclicNeighbors ? (pathCount - 1) : nil)
        let nextIdx: Int? = (k + 1 < pathCount) ? (k + 1) : (cyclicNeighbors ? 0 : nil)
        let offBackboneNeighbors: [Int] = adjacency[v].filter { pathIndexByVertex[$0] == nil }

        if let pIdx: Int = prevIdx, let nIdx: Int = nextIdx, !offBackboneNeighbors.isEmpty
        {
          // Identify priority substituent R (single heavy side group, or heavier of 2 distinct heavy side groups).
          var priorityNeighbor: Int? = nil
          if offBackboneNeighbors.count == 1
          {
            priorityNeighbor = offBackboneNeighbors[0]
          }
          else if offBackboneNeighbors.count == 2
          {
            let p0 = sideBranchPriority(from: offBackboneNeighbors[0], blocking: v)
            let p1 = sideBranchPriority(from: offBackboneNeighbors[1], blocking: v)
            if p0 != p1
            {
              priorityNeighbor = (p0 > p1) ? offBackboneNeighbors[0] : offBackboneNeighbors[1]
            }
          }

          if let prioNb: Int = priorityNeighbor
          {
            // Reject achiral terminal gem-identical groups (e.g. isopropyl -CH(CH3)2 at polypropylene chain ends)
            // where the side group has the exact same branch signature as either backbone end branch.
            let prioSig = sideBranchPriority(from: prioNb, blocking: v)
            let isAchiralTerminalGem: Bool = !cyclicNeighbors &&
              ((k == 1 && sideBranchPriority(from: rawPath[pIdx], blocking: v) == prioSig) ||
               (k == pathCount - 2 && sideBranchPriority(from: rawPath[nIdx], blocking: v) == prioSig))

            if !isAchiralTerminalGem
            {
              let vPrevRaw: SIMD3<Double> = (k > 0) ? (unwrappedPositions[pIdx] - unwrappedPositions[k]) : minimumImageDelta(from: v, to: rawPath[pIdx])
              let vNextRaw: SIMD3<Double> = (k + 1 < pathCount) ? (unwrappedPositions[nIdx] - unwrappedPositions[k]) : minimumImageDelta(from: v, to: rawPath[nIdx])
              let vRRaw: SIMD3<Double> = minimumImageDelta(from: v, to: prioNb)

              if length_squared(vPrevRaw) > 1.0e-8 && length_squared(vNextRaw) > 1.0e-8 && length_squared(vRRaw) > 1.0e-8
              {
                let vPrev: SIMD3<Double> = normalize(vPrevRaw)
                let vNext: SIMD3<Double> = normalize(vNextRaw)
                let vR: SIMD3<Double> = normalize(vRRaw)
                let normalRaw: SIMD3<Double> = cross(vPrev, vNext)
                let normalLen: Double = sqrt(length_squared(normalRaw))
                if normalLen > 0.15
                {
                  let unitNormal: SIMD3<Double> = normalRaw / normalLen
                  let signedProj: Double = dot(unitNormal, vR)
                  // |signedProj| ~= 0.82 for tetrahedral sp3 stereocenters, ~0.0 for planar sp2 (C=O, aromatic)
                  if abs(signedProj) > 0.25
                  {
                    stereoSign = signedProj > 0.0 ? .plus : .minus
                    planeNormal = unitNormal
                    sideTipPos = unwrappedPositions[k] + vRRaw
                    if sideDir == nil { sideDir = vR }
                  }
                }
              }
            }
          }
        }

        nodes.append(PolymerBackboneNode(atom: atom,
                                         position: unwrappedPositions[k],
                                         sideGroupDirection: sideDir,
                                         sideGroupTipPosition: sideTipPos,
                                         localPlaneNormal: planeNormal,
                                         stereocenter: stereoSign,
                                         diadKind: .none,
                                         residueName: atom.residueName,
                                         residueSequenceNumber: atom.residueSequenceNumber))
      }

      // Compute meso (m) vs racemo (r) diads between consecutive stereocenters along the chain.
      let stereoNodeIndices: [Int] = nodes.indices.filter { nodes[$0].stereocenter != .achiral }
      var mesoCount: Int = 0
      var racemoCount: Int = 0
      if stereoNodeIndices.count >= 2
      {
        for s in 0..<(stereoNodeIndices.count - 1)
        {
          let iA: Int = stereoNodeIndices[s]
          let iB: Int = stereoNodeIndices[s + 1]
          let diad: PolymerDiadKind = (nodes[iA].stereocenter == nodes[iB].stereocenter) ? .meso : .racemo
          if diad == .meso { mesoCount += 1 }
          else { racemoCount += 1 }
          for idx in iA..<iB
          {
            nodes[idx].diadKind = diad
          }
        }
        let firstStereo = stereoNodeIndices[0]
        let lastStereo = stereoNodeIndices[stereoNodeIndices.count - 1]
        if periodicRepeat
        {
          let seam: PolymerDiadKind = nodes[firstStereo].stereocenter == nodes[lastStereo].stereocenter ? .meso : .racemo
          if seam == .meso { mesoCount += 1 } else { racemoCount += 1 }
          for idx in 0..<firstStereo { nodes[idx].diadKind = seam }
          for idx in lastStereo..<nodes.count { nodes[idx].diadKind = seam }
        }
        else
        {
          let leadDiad: PolymerDiadKind = nodes[firstStereo].diadKind
          for idx in 0..<firstStereo { nodes[idx].diadKind = leadDiad }
          let trailDiad: PolymerDiadKind = nodes[lastStereo - 1].diadKind
          for idx in lastStereo..<nodes.count { nodes[idx].diadKind = trailDiad }
        }
      }

      let tacticityClass: PolymerTacticityClass
      let totalDiads: Int = mesoCount + racemoCount
      if stereoNodeIndices.count < 2 || totalDiads == 0
      {
        tacticityClass = .achiral
      }
      else
      {
        let mesoFrac: Double = Double(mesoCount) / Double(totalDiads)
        if mesoFrac >= 0.85 { tacticityClass = .isotactic }
        else if mesoFrac <= 0.15 { tacticityClass = .syndiotactic }
        else { tacticityClass = .atactic }
      }
      let chainTacticity: PolymerTacticitySummary = PolymerTacticitySummary(classification: tacticityClass,
                                                                            stereocenterCount: stereoNodeIndices.count,
                                                                            mesoCount: mesoCount,
                                                                            racemoCount: racemoCount)

      // 7. Assign every heavy atom in this component to its nearest backbone node via multi-source BFS.
      var ownerNodeByHeavyVertex: [Int: Int] = [:]
      var bfsQueue: [Int] = []
      bfsQueue.reserveCapacity(component.count)
      for (k, v) in rawPath.enumerated()
      {
        ownerNodeByHeavyVertex[v] = k
        bfsQueue.append(v)
      }
      var bfsHead: Int = 0
      while bfsHead < bfsQueue.count
      {
        let curr: Int = bfsQueue[bfsHead]
        bfsHead += 1
        guard let ownerNode: Int = ownerNodeByHeavyVertex[curr] else { continue }
        for nb in adjacency[curr] where compSet.contains(nb) && ownerNodeByHeavyVertex[nb] == nil
        {
          ownerNodeByHeavyVertex[nb] = ownerNode
          bfsQueue.append(nb)
        }
      }

      var atomsByNode: [[SKAsymmetricAtom]] = Array(repeating: [], count: rawPath.count)
      for idx in component
      {
        let ownerNode: Int = ownerNodeByHeavyVertex[idx] ?? 0
        atomsByNode[ownerNode].append(heavyAtoms[idx])
      }

      // Attach hydrogens (elementIdentifier == 1) bonded to heavy atoms of this component.
      let hydrogenAtoms: [SKAsymmetricAtom] = atoms.filter { $0.elementIdentifier == 1 }
      if !hydrogenAtoms.isEmpty
      {
        let maxHBondDistSq: Double = 1.35 * 1.35
        if explicit
        {
          for atom in hydrogenAtoms
          {
            guard let parent = hydrogenParents[ObjectIdentifier(atom)], let i = ownerNodeByHeavyVertex[parent] else { continue }
            atomsByNode[i].append(atom)
            chainAtomIDs.insert(ObjectIdentifier(atom))
          }
        }
        else if usePeriodicCell, let c: SKCell = activeCell
        {
          for hAtom in hydrogenAtoms
          {
            let hFrac: SIMD3<Double> = isFractional ? hAtom.position : c.convertToFractional(hAtom.position)
            var bestHeavy: Int = -1
            var bestDistSq: Double = maxHBondDistSq
            for heavyIdx in component
            {
              var df: SIMD3<Double> = fractionalPositions[heavyIdx] - hFrac
              df.x -= floor(df.x + 0.5)
              df.y -= floor(df.y + 0.5)
              df.z -= floor(df.z + 0.5)
              let d2: Double = length_squared(c.convertToCartesian(df))
              if d2 < bestDistSq
              {
                bestDistSq = d2
                bestHeavy = heavyIdx
              }
            }
            if bestHeavy >= 0, let ownerNode: Int = ownerNodeByHeavyVertex[bestHeavy]
            {
              atomsByNode[ownerNode].append(hAtom)
              chainAtomIDs.insert(ObjectIdentifier(hAtom))
            }
          }
        }
        else
        {
          struct HGridKey: Hashable { let x: Int; let y: Int; let z: Int }
          let hCellSize: Double = 1.5
          var compGrid: [HGridKey: [Int]] = [:]
          compGrid.reserveCapacity(component.count)
          for heavyIdx in component
          {
            let p: SIMD3<Double> = cartesianPositions[heavyIdx]
            let key: HGridKey = HGridKey(x: Int(floor(p.x / hCellSize)),
                                         y: Int(floor(p.y / hCellSize)),
                                         z: Int(floor(p.z / hCellSize)))
            compGrid[key, default: []].append(heavyIdx)
          }
          for hAtom in hydrogenAtoms
          {
            let hp: SIMD3<Double> = (activeCell != nil && isFractional) ? activeCell!.convertToCartesian(hAtom.position) : hAtom.position
            let gx: Int = Int(floor(hp.x / hCellSize))
            let gy: Int = Int(floor(hp.y / hCellSize))
            let gz: Int = Int(floor(hp.z / hCellSize))
            var bestHeavy: Int = -1
            var bestDistSq: Double = maxHBondDistSq
            for dx in -1...1
            {
              for dy in -1...1
              {
                for dz in -1...1
                {
                  guard let candidates: [Int] = compGrid[HGridKey(x: gx + dx, y: gy + dy, z: gz + dz)] else { continue }
                  for heavyIdx in candidates
                  {
                    let d2: Double = length_squared(cartesianPositions[heavyIdx] - hp)
                    if d2 < bestDistSq
                    {
                      bestDistSq = d2
                      bestHeavy = heavyIdx
                    }
                  }
                }
              }
            }
            if bestHeavy >= 0, let ownerNode: Int = ownerNodeByHeavyVertex[bestHeavy]
            {
              atomsByNode[ownerNode].append(hAtom)
              chainAtomIDs.insert(ObjectIdentifier(hAtom))
            }
          }
        }
      }

      // 8. Segment backbone nodes into ordered monomer repeat units.
      let monomers: [PolymerMonomer] = segmentChainIntoMonomers(nodes: nodes,
                                                                rawPath: rawPath,
                                                                adjacency: adjacency,
                                                                pathIndexByVertex: pathIndexByVertex,
                                                                heavyAtoms: heavyAtoms,
                                                                rings: builtRings,
                                                                atomsByNode: atomsByNode,
                                                                elements: elements)

      let chainID: Character = nodes.first?.atom.chainIdentifier ?? "A"
      chains.append(PolymerBackboneChain(chainIndex: chainIndex,
                                         chainIdentifier: chainID,
                                         nodes: nodes,
                                         rings: builtRings,
                                         monomers: monomers,
                                         tacticity: chainTacticity,
                                         isClosedLoop: isClosedLoop))
      if periodicRepeat
      {
        let last = pathCount - 1
        let step = minimumImageDelta(from: rawPath[last], to: rawPath[0])
        chains[chains.count - 1].repeatTranslation = unwrappedPositions[last] + step - unwrappedPositions[0]
      }
    }

    return PolymerBackbone(chains: chains, chainAtomIDs: chainAtomIDs)
  }

  private static func segmentChainIntoMonomers(nodes: [PolymerBackboneNode],
                                               rawPath: [Int],
                                               adjacency: [[Int]],
                                               pathIndexByVertex: [Int: Int],
                                               heavyAtoms: [SKAsymmetricAtom],
                                               rings: [PolymerPendantRing],
                                               atomsByNode: [[SKAsymmetricAtom]],
                                               elements: [SKElement]) -> [PolymerMonomer]
  {
    let n: Int = nodes.count
    guard n > 0 else { return [] }

    // Map anchorNodeIndex -> rings anchored there.
    var ringsByAnchor: [Int: [PolymerPendantRing]] = [:]
    for ring in rings
    {
      ringsByAnchor[ring.anchorNodeIndex, default: []].append(ring)
    }

    // Check if the input file already defines explicit distinct monomer residues along the chain.
    struct ExplicitResID: Equatable, Hashable { let seq: Int; let name: String }
    let explicitIDs: [ExplicitResID] = nodes.map
    {
      ExplicitResID(seq: $0.residueSequenceNumber, name: $0.residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
    }
    let uniqueExplicitIDs: Set<ExplicitResID> = Set(explicitIDs)

    var monomerRanges: [Range<Int>] = []
    if uniqueExplicitIDs.count >= 2
    {
      var runStart: Int = 0
      for i in 1...n
      {
        if i == n || explicitIDs[i] != explicitIDs[runStart]
        {
          monomerRanges.append(runStart..<i)
          runStart = i
        }
      }
    }
    else
    {
      // Uniform residue IDs (e.g. all UNK 1): detect topological repeat period P along the backbone.
      var signatures: [String] = []
      signatures.reserveCapacity(n)
      for (k, v) in rawPath.enumerated()
      {
        let z: Int = heavyAtoms[v].elementIdentifier
        let sym: String = (z >= 0 && z < elements.count) ? elements[z].chemicalSymbol : "?"
        let offBackboneElements: [String] = adjacency[v].filter { pathIndexByVertex[$0] == nil }.map
        { nb in
          let nz: Int = heavyAtoms[nb].elementIdentifier
          return (nz >= 0 && nz < elements.count) ? elements[nz].chemicalSymbol : "?"
        }.sorted()
        let ringTags: [String] = (ringsByAnchor[k] ?? []).map
        { ring in
          "\(ring.isInChain ? "IR" : "PR")\(ring.ringPositions.count)"
        }.sorted()
        let extra: String = (offBackboneElements + ringTags).joined(separator: ",")
        signatures.append(extra.isEmpty ? sym : "\(sym)(\(extra))")
      }

      let maxPeriod: Int = min(12, max(2, n / 2))
      var chosenPeriod: Int = 2
      if n >= 4
      {
        var foundPeriod: Int? = nil
        for p in 2...maxPeriod
        {
          let compareCount: Int = n - p
          guard compareCount >= 2 else { continue }
          var matches: Int = 0
          for k in 0..<compareCount
          {
            if signatures[k] == signatures[k + p] { matches += 1 }
          }
          let score: Double = Double(matches) / Double(compareCount)
          if score >= 0.75
          {
            foundPeriod = p
            break
          }
        }
        chosenPeriod = foundPeriod ?? 2
      }
      else
      {
        chosenPeriod = n
      }

      let remainder: Int = n % chosenPeriod
      if remainder == 0 || n <= chosenPeriod
      {
        var start: Int = 0
        while start < n
        {
          let end: Int = min(n, start + chosenPeriod)
          monomerRanges.append(start..<end)
          start = end
        }
      }
      else
      {
        // Check whether an extra terminal cap is at the start or end so interior repeat units align.
        let leadingMismatch: Bool = (chosenPeriod < n) && (signatures[0] != signatures[chosenPeriod])
        if leadingMismatch && remainder <= 2
        {
          // Absorb leading cap into the first monomer so all subsequent units stay in phase.
          var start: Int = remainder + chosenPeriod
          monomerRanges.append(0..<min(n, start))
          while start < n
          {
            let end: Int = min(n, start + chosenPeriod)
            monomerRanges.append(start..<end)
            start = end
          }
        }
        else
        {
          var start: Int = 0
          while start < n
          {
            let remaining: Int = n - start
            if remaining < chosenPeriod && !monomerRanges.isEmpty
            {
              // Absorb short trailing end-cap into last monomer.
              let prev: Range<Int> = monomerRanges.removeLast()
              monomerRanges.append(prev.lowerBound..<n)
              break
            }
            let end: Int = min(n, start + chosenPeriod)
            monomerRanges.append(start..<end)
            start = end
          }
        }
      }
    }

    var monomers: [PolymerMonomer] = []
    monomers.reserveCapacity(monomerRanges.count)
    for (idx, range) in monomerRanges.enumerated()
    {
      var monomerAtoms: [SKAsymmetricAtom] = []
      var hasPendant6: Bool = false
      var hasInChain6: Bool = false
      for k in range
      {
        monomerAtoms.append(contentsOf: atomsByNode[k])
        for ring in ringsByAnchor[k] ?? [] where ring.ringPositions.count == 6
        {
          if ring.isInChain { hasInChain6 = true }
          else { hasPendant6 = true }
        }
      }

      let rawExplicitName: String? = (uniqueExplicitIDs.count >= 2) ? nodes[range.lowerBound].residueName : nil
      let identity = PolymerMonomerCatalog.identifyMonomer(atoms: monomerAtoms,
                                                           explicitResidueName: rawExplicitName,
                                                           hasPendantSixRing: hasPendant6,
                                                           hasInChainSixRing: hasInChain6,
                                                           elements: elements)
      let seqIndex: Int = (uniqueExplicitIDs.count >= 2 && nodes[range.lowerBound].residueSequenceNumber > 0)
        ? nodes[range.lowerBound].residueSequenceNumber
        : (idx + 1)

      let monomerStereo: PolymerStereocenterSign = range.compactMap({ nodes[$0].stereocenter == .achiral ? nil : nodes[$0].stereocenter }).first ?? .achiral
      monomers.append(PolymerMonomer(index: seqIndex,
                                     name: identity.name,
                                     shortCode: identity.shortCode,
                                     formula: identity.formula,
                                     nodeRange: range,
                                     stereocenter: monomerStereo,
                                     atoms: monomerAtoms))
    }

    return monomers
  }
}
