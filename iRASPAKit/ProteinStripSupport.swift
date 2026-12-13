/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Sofia Calero, Thijs J.H. Vlugt.

 D.Dubbeldam@uva.nl            http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 scaldia@upo.es                http://www.upo.es/raspa/sofiacalero.php
 t.j.h.vlugt@tudelft.nl        http://homepage.tudelft.nl/v9k6y

 Permission is hereby granted, free of charge, to any person obtaining a copy
 of this software and associated documentation files (the "Software"), to deal
 in the Software without restriction, including without limitation the rights
 to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the Software is
 furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in
 all copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 THE SOFTWARE.
 *************************************************************************************************************/

import Foundation
import SymmetryKit
import MathKit

/// Pure, UI-independent helpers supporting the protein/nucleic-acid sequence strip:
/// backbone vs. sidechain atom filtering, HETATM ion classification, disulfide bridge detection,
/// binding-pocket radius queries, sequence-break detection, hydrophobicity scoring, and sequence search.
public enum ProteinStripSupport
{
  public struct ResidueDescriptor
  {
    public let chainIndex: Int
    public let chainLabel: String
    public let residueName: String
    public let letter: String
    public let displayName: String
    public let residueSequenceNumber: Int?

    public init(chainIndex: Int, chainLabel: String, residueName: String, letter: String, displayName: String, residueSequenceNumber: Int?)
    {
      self.chainIndex = chainIndex
      self.chainLabel = chainLabel
      self.residueName = residueName
      self.letter = letter
      self.displayName = displayName
      self.residueSequenceNumber = residueSequenceNumber
    }
  }

  public struct DisulfideResult
  {
    /// Maps residue index -> partner display label (e.g. "CYS 38" or "B: CYS 38")
    public let partnersByIndex: [Int: String]
    /// Sorted unique disulfide residue-index pairs (i < j)
    public let pairs: [(Int, Int)]

    public init(partnersByIndex: [Int: String], pairs: [(Int, Int)])
    {
      self.partnersByIndex = partnersByIndex
      self.pairs = pairs
    }
  }

  public struct BasePairInfo
  {
    public let partnerIndex: Int
    public let partnerLabel: String
    public let bondLabel: String

    public init(partnerIndex: Int, partnerLabel: String, bondLabel: String)
    {
      self.partnerIndex = partnerIndex
      self.partnerLabel = partnerLabel
      self.bondLabel = bondLabel
    }
  }

  public struct BasePairResult
  {
    /// Maps residue index -> base-pair partner info
    public let infoByIndex: [Int: BasePairInfo]
    /// Sorted unique base-pair residue-index pairs (i < j)
    public let pairs: [(Int, Int)]
    /// Fraction of G+C bases among all recognized nucleotides (nil if none)
    public let gcFraction: Double?

    public init(infoByIndex: [Int: BasePairInfo], pairs: [(Int, Int)], gcFraction: Double?)
    {
      self.infoByIndex = infoByIndex
      self.pairs = pairs
      self.gcFraction = gcFraction
    }
  }

  public static let aminoAcidLetters: [String: String] = [
    "ALA": "A", "ARG": "R", "ASN": "N", "ASP": "D", "CYS": "C", "GLN": "Q", "GLU": "E", "GLY": "G", "HIS": "H", "ILE": "I",
    "LEU": "L", "LYS": "K", "MET": "M", "PHE": "F", "PRO": "P", "SER": "S", "THR": "T", "TRP": "W", "TYR": "Y", "VAL": "V",
    "SEC": "U", "PYL": "O", "MSE": "M", "HID": "H", "HIE": "H", "HIP": "H", "HSD": "H", "HSE": "H", "HSP": "H",
    "CYX": "C", "CYM": "C", "ASH": "D", "GLH": "E", "ASX": "B", "GLX": "Z"]

  public static let nucleotideLetters: [String: String] = [
    "DA": "A", "DT": "T", "DG": "G", "DC": "C", "DU": "U",
    "DA5": "A", "DT5": "T", "DG5": "G", "DC5": "C", "DU5": "U",
    "DA3": "A", "DT3": "T", "DG3": "G", "DC3": "C", "DU3": "U",
    "RA": "A", "RC": "C", "RG": "G", "RU": "U",
    "RA5": "A", "RC5": "C", "RG5": "G", "RU5": "U",
    "RA3": "A", "RC3": "C", "RG3": "G", "RU3": "U",
    "A": "A", "T": "T", "G": "G", "C": "C", "U": "U",
    "A5": "A", "C5": "C", "G5": "G", "U5": "U",
    "A3": "A", "C3": "C", "G3": "G", "U3": "U",
    "ADE": "A", "THY": "T", "GUA": "G", "CYT": "C", "URA": "U", "URI": "U"]

  private static let knownIonResidueNames: Set<String> = [
    "ZN", "MG", "CA", "FE", "FE2", "MN", "CU", "CU1", "NA", "K", "CL", "BR", "IOD", "I", "F",
    "CO", "3CO", "NI", "3NI", "CD", "HG", "AU", "AG", "PT", "SR", "BA", "CS", "RB", "LI", "AL", "PB", "YB", "GD", "EU", "SM"]

  private static let kyteDoolittleHydrophobicity: [String: Double] = [
    "ILE": 4.5, "VAL": 4.2, "LEU": 3.8, "PHE": 2.8, "CYS": 2.5, "CYX": 2.5, "CYM": 2.5, "MET": 1.9, "MSE": 1.9, "ALA": 1.8,
    "GLY": -0.4, "THR": -0.7, "SER": -0.8, "TRP": -0.9, "TYR": -1.3, "PRO": -1.6,
    "HIS": -3.2, "HID": -3.2, "HIE": -3.2, "HIP": -3.2, "HSD": -3.2, "HSE": -3.2, "HSP": -3.2,
    "GLU": -3.5, "GLH": -3.5, "GLN": -3.5, "ASP": -3.5, "ASH": -3.5, "ASN": -3.5, "LYS": -3.9, "ARG": -4.5]

  private static let peptideBackboneHideNames: Set<String> = [
    "N", "C", "O", "OXT", "H", "HN", "H1", "H2", "H3", "HA", "HA2", "HA3", "1H", "2H", "3H", "1HA", "2HA"]

  private static let nucleotideBackboneHideNames: Set<String> = [
    "P", "OP1", "OP2", "OP3", "O1P", "O2P", "O5'", "O5*", "C5'", "C5*", "O3'", "O3*"]

  /// Whether an atom should be hidden when showing sidechains (or nucleobases) on top of a ribbon.
  /// Keeps Cα (and N on Proline) visible so sidechain sticks connect seamlessly to the ribbon backbone.
  public static func isBackboneOnlyAtom(_ atom: SKAsymmetricAtom, residueName: String) -> Bool
  {
    let atomName: String = atom.displayName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    let upperRes: String = residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if nucleotideLetters[upperRes] != nil
    {
      return nucleotideBackboneHideNames.contains(atomName)
    }
    if upperRes == "PRO" && atomName == "N"
    {
      return false
    }
    if upperRes == "GLY"
    {
      return atomName != "CA"
    }
    return peptideBackboneHideNames.contains(atomName)
  }

  /// Classifies a non-water HETATM residue as a monatomic/metal ion vs. a multi-atom organic ligand.
  public static func isIonResidue(_ residueName: String, leafNodes: [SKAtomTreeNode]) -> Bool
  {
    let upper: String = residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if SKElement.isWaterResidueName(upper) {return false}
    if knownIonResidueNames.contains(upper) {return true}
    let heavyCount: Int = leafNodes.filter{$0.representedObject.elementIdentifier != 1}.count
    return heavyCount == 1 && leafNodes.count <= 2
  }

  public static func kyteDoolittleScore(for residueName: String) -> Double?
  {
    let upper: String = residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    return kyteDoolittleHydrophobicity[upper]
  }

  public static func isPurine(_ residueName: String) -> Bool
  {
    let kind: SKNucleotideBaseKind = SKNucleotideBase.baseKindFromResidueName(residueName)
    return kind == .adenine || kind == .guanine
  }

  public static func isPyrimidine(_ residueName: String) -> Bool
  {
    let kind: SKNucleotideBaseKind = SKNucleotideBase.baseKindFromResidueName(residueName)
    return kind == .cytosine || kind == .thymine || kind == .uracil
  }

  /// Detects Watson–Crick (A=T, A=U, G≡C) and wobble (G·U) base pairs and computes GC content.
  /// Works for antiparallel duplexes across chains as well as intramolecular RNA stems (separated by >= 3 nt).
  public static func detectBasePairs(
    in residues: [(node: SKAtomTreeNode, residueName: String, displayName: String, chainLabel: String)],
    structure: Structure?) -> BasePairResult
  {
    struct CandidateBase
    {
      let index: Int
      let kind: SKNucleotideBaseKind
      let chainLabel: String
      let hbondAtom: SIMD3<Double>?
      let c1Prime: SIMD3<Double>?
      let baseCentroid: SIMD3<Double>?
    }

    var candidates: [CandidateBase] = []
    var totalNucleotides: Int = 0
    var gcCount: Int = 0

    for (idx, r) in residues.enumerated()
    {
      let kind: SKNucleotideBaseKind = SKNucleotideBase.baseKindFromResidueName(r.residueName)
      guard kind != .unknown else {continue}
      totalNucleotides += 1
      if kind == .guanine || kind == .cytosine
      {
        gcCount += 1
      }

      let isPurineBase: Bool = (kind == .adenine || kind == .guanine)
      let targetHBondName: String = isPurineBase ? "N1" : "N3"
      var hbondPos: SIMD3<Double>? = nil
      var c1Pos: SIMD3<Double>? = nil
      var ringSum: SIMD3<Double> = .zero
      var ringCount: Int = 0

      for leaf in r.node.descendantLeafNodes()
      {
        let atom: SKAsymmetricAtom = leaf.representedObject
        let atomName: String = atom.displayName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let pos: SIMD3<Double> = cartesianPositions(of: atom, in: structure).first ?? cartesianPosition(of: atom, in: structure)
        if atomName == targetHBondName
        {
          hbondPos = pos
        }
        else if atomName == "C1'" || atomName == "C1*"
        {
          c1Pos = pos
        }
        if !atomName.hasSuffix("'") && !atomName.hasSuffix("*") && atomName != "P" && !atomName.hasPrefix("OP") && !atomName.hasPrefix("O1P") && !atomName.hasPrefix("O2P") && atom.elementIdentifier != 1
        {
          ringSum += pos
          ringCount += 1
        }
      }

      let centroid: SIMD3<Double>? = ringCount > 0 ? (ringSum / Double(ringCount)) : nil
      candidates.append(CandidateBase(index: idx, kind: kind, chainLabel: r.chainLabel, hbondAtom: hbondPos, c1Prime: c1Pos, baseCentroid: centroid))
    }

    let gcFraction: Double? = totalNucleotides > 0 ? (Double(gcCount) / Double(totalNucleotides)) : nil
    guard candidates.count >= 2 else
    {
      return BasePairResult(infoByIndex: [:], pairs: [], gcFraction: gcFraction)
    }

    func canonicalBondLabel(_ a: SKNucleotideBaseKind, _ b: SKNucleotideBaseKind) -> (label: String, penalty: Double)?
    {
      switch (a, b)
      {
      case (.adenine, .thymine), (.thymine, .adenine): return ("A=T", 0.0)
      case (.adenine, .uracil), (.uracil, .adenine):   return ("A=U", 0.0)
      case (.guanine, .cytosine), (.cytosine, .guanine): return ("G≡C", 0.0)
      case (.guanine, .uracil), (.uracil, .guanine):   return ("G·U", 0.8)
      default: return nil
      }
    }

    struct ScoredPair
    {
      let a: Int
      let b: Int
      let score: Double
      let bondLabel: String
    }

    var scoredPairs: [ScoredPair] = []
    for i in 0..<(candidates.count - 1)
    {
      let ca: CandidateBase = candidates[i]
      for j in (i + 1)..<candidates.count
      {
        let cb: CandidateBase = candidates[j]
        // Same-chain pairs must be separated by at least 3 residues (RNA stem loop).
        if ca.chainLabel == cb.chainLabel && abs(cb.index - ca.index) < 4
        {
          continue
        }
        guard let pairing = canonicalBondLabel(ca.kind, cb.kind) else {continue}

        let score: Double?
        if let ha: SIMD3<Double> = ca.hbondAtom, let hb: SIMD3<Double> = cb.hbondAtom
        {
          let hbDist: Double = sqrt(squaredDistance(ha, hb, in: structure))
          if hbDist >= 2.0 && hbDist <= 4.0
          {
            if let c1a: SIMD3<Double> = ca.c1Prime, let c1b: SIMD3<Double> = cb.c1Prime
            {
              let c1Dist: Double = sqrt(squaredDistance(c1a, c1b, in: structure))
              if c1Dist >= 7.5 && c1Dist <= 13.5
              {
                score = abs(hbDist - 2.95) + 0.15 * abs(c1Dist - 10.6) + pairing.penalty
              }
              else
              {
                score = nil
              }
            }
            else
            {
              score = abs(hbDist - 2.95) + pairing.penalty
            }
          }
          else
          {
            score = nil
          }
        }
        else if let ba: SIMD3<Double> = ca.baseCentroid, let bb: SIMD3<Double> = cb.baseCentroid
        {
          let dist: Double = sqrt(squaredDistance(ba, bb, in: structure))
          score = (dist >= 3.0 && dist <= 7.8) ? (abs(dist - 5.4) + 1.5 + pairing.penalty) : nil
        }
        else
        {
          score = nil
        }

        if let s: Double = score
        {
          scoredPairs.append(ScoredPair(a: ca.index, b: cb.index, score: s, bondLabel: pairing.label))
        }
      }
    }

    scoredPairs.sort { $0.score < $1.score }
    var matched: Set<Int> = []
    var infoByIndex: [Int: BasePairInfo] = [:]
    var pairs: [(Int, Int)] = []

    for candidate in scoredPairs
    {
      guard !matched.contains(candidate.a) && !matched.contains(candidate.b) else {continue}
      matched.insert(candidate.a)
      matched.insert(candidate.b)
      let ra = residues[candidate.a]
      let rb = residues[candidate.b]
      let bLabel: String = (!rb.chainLabel.isEmpty && rb.chainLabel != ra.chainLabel) ? "\(rb.chainLabel): \(rb.displayName)" : rb.displayName
      let aLabel: String = (!ra.chainLabel.isEmpty && ra.chainLabel != rb.chainLabel) ? "\(ra.chainLabel): \(ra.displayName)" : ra.displayName
      infoByIndex[candidate.a] = BasePairInfo(partnerIndex: candidate.b, partnerLabel: bLabel, bondLabel: candidate.bondLabel)
      infoByIndex[candidate.b] = BasePairInfo(partnerIndex: candidate.a, partnerLabel: aLabel, bondLabel: candidate.bondLabel)
      pairs.append((min(candidate.a, candidate.b), max(candidate.a, candidate.b)))
    }

    pairs.sort { $0.0 < $1.0 }
    return BasePairResult(infoByIndex: infoByIndex, pairs: pairs, gcFraction: gcFraction)
  }

  public static func hasSequenceBreak(previousChainIndex: Int, previousResSeq: Int?, currentChainIndex: Int, currentResSeq: Int?) -> Bool
  {
    guard previousChainIndex == currentChainIndex,
          let prevNum: Int = previousResSeq,
          let currNum: Int = currentResSeq else
    {
      return false
    }
    return currNum > prevNum + 1
  }

  public static func cartesianPosition(of atom: SKAsymmetricAtom, in structure: Structure?) -> SIMD3<Double>
  {
    guard let structure: Structure = structure else {return atom.position}
    return structure.isFractional ? structure.cell.convertToCartesian(atom.position) : atom.position
  }

  private static func cartesianPositions(of atom: SKAsymmetricAtom, in structure: Structure?) -> [SIMD3<Double>]
  {
    let copies: [SKAtomCopy] = atom.copies.filter { $0.type == .copy }
    if !copies.isEmpty
    {
      guard let structure: Structure = structure else { return copies.map { $0.position } }
      return copies.map { structure.isFractional ? structure.cell.convertToCartesian($0.position) : $0.position }
    }
    return [cartesianPosition(of: atom, in: structure)]
  }

  private static func squaredDistance(_ a: SIMD3<Double>, _ b: SIMD3<Double>, in structure: Structure?) -> Double
  {
    let delta: SIMD3<Double>
    if let structure: Structure = structure, structure.periodic
    {
      var frac: SIMD3<Double> = structure.cell.convertToFractional(a - b)
      frac -= rint(frac)
      delta = structure.cell.convertToCartesian(frac)
    }
    else
    {
      delta = a - b
    }
    return delta.x * delta.x + delta.y * delta.y + delta.z * delta.z
  }

  /// Detects covalent disulfide bridges (CYS/CYX SG–SG distance in 1.5...2.6 Å).
  public static func detectDisulfideBridges(
    in residues: [(node: SKAtomTreeNode, residueName: String, displayName: String, chainLabel: String)],
    structure: Structure?) -> DisulfideResult
  {
    var cysSulfurs: [(index: Int, positions: [SIMD3<Double>])] = []
    for (idx, r) in residues.enumerated()
    {
      let normalizedName: String = r.residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
      guard normalizedName == "CYS" || normalizedName == "CYX" else {continue}
      if let sg: SKAtomTreeNode = r.node.descendantLeafNodes().first(where: {
        let atom: SKAsymmetricAtom = $0.representedObject
        return atom.elementIdentifier == 16 && atom.displayName.trimmingCharacters(in: .whitespaces).uppercased() == "SG"
      })
      {
        cysSulfurs.append((idx, cartesianPositions(of: sg.representedObject, in: structure)))
      }
    }

    var partners: [Int: String] = [:]
    var pairs: [(Int, Int)] = []
    guard cysSulfurs.count >= 2 else {return DisulfideResult(partnersByIndex: partners, pairs: pairs)}

    for i in 0..<(cysSulfurs.count - 1)
    {
      let a = cysSulfurs[i]
      for j in (i + 1)..<cysSulfurs.count
      {
        let b = cysSulfurs[j]
        var bonded: Bool = false
        for posA in a.positions
        {
          for posB in b.positions
          {
            let distSq: Double = squaredDistance(posA, posB, in: structure)
            if distSq >= 2.25 && distSq <= 6.76 // 1.5 Å ... 2.6 Å
            {
              bonded = true
              break
            }
          }
          if bonded {break}
        }
        if bonded
        {
          let ra = residues[a.index]
          let rb = residues[b.index]
          let bLabel: String = (!rb.chainLabel.isEmpty && rb.chainLabel != ra.chainLabel) ? "\(rb.chainLabel): \(rb.displayName)" : rb.displayName
          let aLabel: String = (!ra.chainLabel.isEmpty && ra.chainLabel != rb.chainLabel) ? "\(ra.chainLabel): \(ra.displayName)" : ra.displayName
          partners[a.index] = bLabel
          partners[b.index] = aLabel
          pairs.append((a.index, b.index))
        }
      }
    }
    return DisulfideResult(partnersByIndex: partners, pairs: pairs)
  }

  /// Finds all polymer residue nodes having at least one atom within `cutoff` Å of any leaf atom in `sourceNodes`.
  public static func bindingPocketResidues(
    around sourceNodes: [SKAtomTreeNode],
    residueNodes: [SKAtomTreeNode],
    structure: Structure?,
    cutoff: Double) -> [SKAtomTreeNode]
  {
    var sourcePositions: [SIMD3<Double>] = []
    for node in sourceNodes
    {
      for leaf in node.flattenedLeafNodes()
      {
        sourcePositions.append(contentsOf: cartesianPositions(of: leaf.representedObject, in: structure))
      }
    }
    guard !sourcePositions.isEmpty else {return []}

    let isPeriodic: Bool = structure?.periodic ?? false
    var minBound: SIMD3<Double> = sourcePositions[0]
    var maxBound: SIMD3<Double> = sourcePositions[0]
    if !isPeriodic
    {
      for p in sourcePositions
      {
        minBound = SIMD3<Double>(min(minBound.x, p.x), min(minBound.y, p.y), min(minBound.z, p.z))
        maxBound = SIMD3<Double>(max(maxBound.x, p.x), max(maxBound.y, p.y), max(maxBound.z, p.z))
      }
      minBound -= SIMD3<Double>(repeating: cutoff)
      maxBound += SIMD3<Double>(repeating: cutoff)
    }
    let cutoffSq: Double = cutoff * cutoff

    var pocket: [SKAtomTreeNode] = []
    for resNode in residueNodes
    {
      var inPocket: Bool = false
      for leaf in resNode.flattenedLeafNodes()
      {
        for p in cartesianPositions(of: leaf.representedObject, in: structure)
        {
          if !isPeriodic && (p.x < minBound.x || p.x > maxBound.x || p.y < minBound.y || p.y > maxBound.y || p.z < minBound.z || p.z > maxBound.z)
          {
            continue
          }
          for sp in sourcePositions
          {
            if squaredDistance(p, sp, in: structure) <= cutoffSq
            {
              inPocket = true
              break
            }
          }
          if inPocket {break}
        }
        if inPocket {break}
      }
      if inPocket
      {
        pocket.append(resNode)
      }
    }
    return pocket
  }

  /// Searches polymer residues by:
  /// - residue number: "142", "A:142", "A 142"
  /// - residue range: "40-55", "A:40-55"
  /// - 3-letter residue name (+ optional number/chain): "HIS", "HIS 64", "A:HIS 64"
  /// - 1-letter sequence motif (with 'X' or '?' wildcard): "RGD", "GXGXXG", "CXXC"
  public static func searchResidues(query rawQuery: String, in entries: [ResidueDescriptor]) -> [Int]
  {
    let trimmed: String = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    guard !trimmed.isEmpty, !entries.isEmpty else {return []}

    // Optional chain prefix "A:..."
    var chainFilter: String? = nil
    var body: String = trimmed
    if let colonIdx: String.Index = trimmed.firstIndex(of: ":")
    {
      let prefix: String = String(trimmed[..<colonIdx]).trimmingCharacters(in: .whitespaces)
      let rest: String = String(trimmed[trimmed.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
      if !prefix.isEmpty && !rest.isEmpty
      {
        chainFilter = prefix
        body = rest
      }
    }

    func matchesChain(_ entry: ResidueDescriptor) -> Bool
    {
      guard let wanted: String = chainFilter else {return true}
      return entry.chainLabel.uppercased() == wanted
    }

    // 1. Numeric range "40-55"
    if let dashIdx: String.Index = body.firstIndex(of: "-"), dashIdx != body.startIndex
    {
      let lhsStr: String = String(body[..<dashIdx]).trimmingCharacters(in: .whitespaces)
      let rhsStr: String = String(body[body.index(after: dashIdx)...]).trimmingCharacters(in: .whitespaces)
      if let low: Int = Int(lhsStr), let high: Int = Int(rhsStr)
      {
        let lo: Int = min(low, high)
        let hi: Int = max(low, high)
        return entries.indices.filter { idx in
          let e: ResidueDescriptor = entries[idx]
          guard matchesChain(e), let num: Int = e.residueSequenceNumber else {return false}
          return num >= lo && num <= hi
        }
      }
    }

    // 2. Single integer "142"
    if let exactNum: Int = Int(body)
    {
      return entries.indices.filter { idx in
        matchesChain(entries[idx]) && entries[idx].residueSequenceNumber == exactNum
      }
    }

    // 3. Space-separated tokens: "A 142" or "HIS 64" or "A HIS 64"
    let tokens: [String] = body.split(whereSeparator: {$0.isWhitespace}).map{String($0)}
    if tokens.count == 2
    {
      if let num: Int = Int(tokens[1])
      {
        // Could be "<chain> <num>" (1-char chain) or "<resName> <num>"
        if chainFilter == nil && tokens[0].count == 1 && entries.contains(where: {$0.chainLabel.uppercased() == tokens[0]})
        {
          return entries.indices.filter { idx in
            entries[idx].chainLabel.uppercased() == tokens[0] && entries[idx].residueSequenceNumber == num
          }
        }
        return entries.indices.filter { idx in
          let e: ResidueDescriptor = entries[idx]
          return matchesChain(e) && e.residueName.uppercased() == tokens[0] && e.residueSequenceNumber == num
        }
      }
    }
    else if tokens.count == 3, chainFilter == nil, let num: Int = Int(tokens[2])
    {
      return entries.indices.filter { idx in
        let e: ResidueDescriptor = entries[idx]
        return e.chainLabel.uppercased() == tokens[0] && e.residueName.uppercased() == tokens[1] && e.residueSequenceNumber == num
      }
    }

    // 4. Compact "<resName><num>" like "HIS64" or "ALA42"
    if tokens.count == 1
    {
      let lettersPrefix: String = String(body.prefix(while: {$0.isLetter}))
      let digitsSuffix: String = String(body.dropFirst(lettersPrefix.count))
      if !lettersPrefix.isEmpty && !digitsSuffix.isEmpty, let num: Int = Int(digitsSuffix)
      {
        if lettersPrefix.count == 1 && chainFilter == nil && entries.contains(where: {$0.chainLabel.uppercased() == lettersPrefix})
        {
          return entries.indices.filter { idx in
            entries[idx].chainLabel.uppercased() == lettersPrefix && entries[idx].residueSequenceNumber == num
          }
        }
        return entries.indices.filter { idx in
          let e: ResidueDescriptor = entries[idx]
          return matchesChain(e) && (e.residueName.uppercased() == lettersPrefix || e.letter.uppercased() == lettersPrefix) && e.residueSequenceNumber == num
        }
      }
    }

    // 5. Exact 3-letter residue name match (e.g. "HIS", "CYS", "TRP") when matching residue names exist
    if tokens.count == 1 && body.count >= 2 && body.count <= 4
    {
      let byResName: [Int] = entries.indices.filter { idx in
        matchesChain(entries[idx]) && entries[idx].residueName.uppercased() == body
      }
      if !byResName.isEmpty
      {
        return byResName
      }
    }

    // 6. Contiguous 1-letter sequence motif within a chain
    //    - Proteins: 'X' / '?' wildcards
    //    - Nucleic acids: full IUPAC degenerate nucleotide alphabet (R=A/G, Y=C/T/U, W=A/T/U, S=G/C, M=A/C, K=G/T/U, B/D/H/V, N/X/?)
    guard !body.contains(where: {$0.isNumber}) else {return []}
    let motif: [Character] = Array(body.filter{$0.isLetter || $0 == "?"})
    guard !motif.isEmpty else {return []}

    let isNucleicSequence: Bool = entries.allSatisfy { nucleotideLetters[$0.residueName.uppercased()] != nil }

    func matchesLetter(_ letter: String, pattern pat: Character) -> Bool
    {
      if pat == "X" || pat == "?" {return true}
      let upperLetter: String = letter.uppercased()
      if !isNucleicSequence
      {
        return upperLetter == String(pat)
      }
      switch pat
      {
      case "A": return upperLetter == "A"
      case "C": return upperLetter == "C"
      case "G": return upperLetter == "G"
      case "T", "U": return upperLetter == "T" || upperLetter == "U"
      case "R": return upperLetter == "A" || upperLetter == "G"
      case "Y": return upperLetter == "C" || upperLetter == "T" || upperLetter == "U"
      case "W": return upperLetter == "A" || upperLetter == "T" || upperLetter == "U"
      case "S": return upperLetter == "G" || upperLetter == "C"
      case "M": return upperLetter == "A" || upperLetter == "C"
      case "K": return upperLetter == "G" || upperLetter == "T" || upperLetter == "U"
      case "B": return upperLetter == "C" || upperLetter == "G" || upperLetter == "T" || upperLetter == "U"
      case "D": return upperLetter == "A" || upperLetter == "G" || upperLetter == "T" || upperLetter == "U"
      case "H": return upperLetter == "A" || upperLetter == "C" || upperLetter == "T" || upperLetter == "U"
      case "V": return upperLetter == "A" || upperLetter == "C" || upperLetter == "G"
      case "N": return true
      default: return upperLetter == String(pat)
      }
    }

    var matched: Set<Int> = []
    let n: Int = entries.count
    let m: Int = motif.count
    if m <= n
    {
      for start in 0...(n - m)
      {
        let chainIdx: Int = entries[start].chainIndex
        guard matchesChain(entries[start]) else {continue}
        var ok: Bool = true
        for offset in 0..<m
        {
          let e: ResidueDescriptor = entries[start + offset]
          if e.chainIndex != chainIdx {ok = false; break}
          if offset > 0
          {
            let prev: ResidueDescriptor = entries[start + offset - 1]
            if hasSequenceBreak(previousChainIndex: prev.chainIndex,
                                previousResSeq: prev.residueSequenceNumber,
                                currentChainIndex: e.chainIndex,
                                currentResSeq: e.residueSequenceNumber)
            {
              ok = false
              break
            }
          }
          if !matchesLetter(e.letter, pattern: motif[offset]) {ok = false; break}
        }
        if ok
        {
          for offset in 0..<m {matched.insert(start + offset)}
        }
      }
    }
    return matched.sorted()
  }
}
