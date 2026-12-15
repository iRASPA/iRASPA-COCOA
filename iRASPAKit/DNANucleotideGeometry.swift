/*************************************************************************************************************
 The MIT License
 
 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.
 
 Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
 documentation files (the "Software"), to deal in the Software without restriction, including without limitation
 the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and
 to permit persons to whom the Software is furnished to do so, subject to the following conditions:
 
 The above copyright notice and this permission notice shall be included in all copies or substantial portions
 of the Software.
 
 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED
 TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL
 THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
 CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
 DEALINGS IN THE SOFTWARE.
 *************************************************************************************************************/

import Foundation
import simd
import SymmetryKit

/// Ribose ring, base ring and glycosidic anchor of a single nucleotide, addressed by its PDB residue key.
public struct DNANucleotideResidueGeometry
{
  public var chainIdentifier: Character = " "
  public var residueSequenceNumber: Int = 0
  public var codeForInsertionOfResidues: Character = " "
  public var residueName: String = ""
  public var globalResidueIndex: Int = -1
  public var centerAtomTag: Int = -1
  
  public var baseKind: SKNucleotideBaseKind = .unknown
  public var c1Prime: SKAsymmetricAtom?
  public var c3Prime: SKAsymmetricAtom?
  public var phosphate: SKAsymmetricAtom?
  public var baseAnchor: SKAsymmetricAtom?
  public var riboseRingAtoms: [SKAsymmetricAtom] = []
  public var baseRingAtoms: [SKAsymmetricAtom] = []
  
  public init()
  {
  }
  
  public func riboseRingPositions(contentShift: SIMD3<Double>) -> [SIMD3<Double>]
  {
    return riboseRingAtoms.map{$0.position + contentShift}
  }
  
  public func baseRingPositions(contentShift: SIMD3<Double>) -> [SIMD3<Double>]
  {
    return baseRingAtoms.map{$0.position + contentShift}
  }
  
  public func c1PrimePosition(contentShift: SIMD3<Double>) -> SIMD3<Double>?
  {
    return c1Prime.map{$0.position + contentShift}
  }

  public func c3PrimePosition(contentShift: SIMD3<Double>) -> SIMD3<Double>?
  {
    return c3Prime.map{$0.position + contentShift}
  }
  
  public func baseAnchorPosition(contentShift: SIMD3<Double>) -> SIMD3<Double>?
  {
    return baseAnchor.map{$0.position + contentShift}
  }
  
  public func phosphatePosition(contentShift: SIMD3<Double>) -> SIMD3<Double>?
  {
    return phosphate.map{$0.position + contentShift}
  }

  public func backboneConnectorPosition(traceMode: NucleicAcidTraceMode, contentShift: SIMD3<Double>) -> SIMD3<Double>?
  {
    switch traceMode
    {
    case .c3PrimeMode1:
      return c3PrimePosition(contentShift: contentShift) ?? c1PrimePosition(contentShift: contentShift) ?? phosphatePosition(contentShift: contentShift)
    case .phosphateMode4:
      return phosphatePosition(contentShift: contentShift) ?? c3PrimePosition(contentShift: contentShift) ?? c1PrimePosition(contentShift: contentShift)
    }
  }
}

/// Two residues of different chains joined by a Watson-Crick pair (indices into `DNANucleotideGeometry.residues`).
public struct DNANucleotideBasePair
{
  public var residueGeometryIndexA: Int = -1
  public var residueGeometryIndexB: Int = -1
  
  public init(residueGeometryIndexA: Int, residueGeometryIndexB: Int)
  {
    self.residueGeometryIndexA = residueGeometryIndexA
    self.residueGeometryIndexB = residueGeometryIndexB
  }
}

public struct DNANucleotideGeometry
{
  public var residues: [DNANucleotideResidueGeometry] = []
  
  public init(residues: [DNANucleotideResidueGeometry] = [])
  {
    self.residues = residues
  }
  
  private typealias ResidueKey = PolymerResidueKey
  
  public static func build(from atoms: [SKAsymmetricAtom]) -> DNANucleotideGeometry
  {
    var residueNames: [ResidueKey: String] = [:]
    var atomsByName: [ResidueKey: [String: SKAsymmetricAtom]] = [:]
    
    for atom in atoms
    {
      guard SKNucleotide.isNucleotideResidueName(atom.residueName) else { continue }
      let key: ResidueKey = ResidueKey(atom: atom)
      if residueNames[key]?.isEmpty ?? true
      {
        residueNames[key] = atom.residueName
      }
      atomsByName[key, default: [:]][SKNucleotide.normalizedAtomName(atom.displayName)] = atom
    }
    
    var geometry: DNANucleotideGeometry = DNANucleotideGeometry()
    geometry.residues.reserveCapacity(atomsByName.count)
    
    var globalIndex: Int = 0
    for key in atomsByName.keys.sorted()
    {
      guard let namedAtoms: [String: SKAsymmetricAtom] = atomsByName[key] else {continue}
      
      var residue: DNANucleotideResidueGeometry = DNANucleotideResidueGeometry()
      residue.chainIdentifier = key.chainIdentifier
      residue.residueSequenceNumber = key.residueSequenceNumber
      residue.codeForInsertionOfResidues = key.codeForInsertionOfResidues
      residue.residueName = residueNames[key] ?? ""
      residue.globalResidueIndex = globalIndex
      globalIndex += 1
      residue.baseKind = SKNucleotideBase.baseKindFromResidueName(residue.residueName)
      residue.c1Prime = atomNamed(namedAtoms, name: "C1'")
      residue.c3Prime = atomNamed(namedAtoms, name: "C3'")
      residue.phosphate = atomNamed(namedAtoms, name: "P")
      residue.centerAtomTag = (residue.phosphate ?? residue.c1Prime ?? atomNamed(namedAtoms, name: "C4'"))?.tag ?? -1
      if let anchorName: String = SKNucleotideBase.baseAnchorAtomName(residue.baseKind)
      {
        residue.baseAnchor = atomNamed(namedAtoms, name: anchorName)
      }
      residue.riboseRingAtoms = collectRingAtoms(namedAtoms, names: SKNucleotideBase.riboseRingAtomNames())
      residue.baseRingAtoms = collectRingAtoms(namedAtoms, names: SKNucleotideBase.baseRingAtomNames(residue.baseKind))
      geometry.residues.append(residue)
    }
    return geometry
  }
  
  /// Renumbers the residues in the order the ribbon stations count them, so that pick indices match the mesh.
  public static func assignGlobalResidueIndicesFromBackbone(_ geometry: inout DNANucleotideGeometry,
                                                            backbone: DNABackbone)
  {
    for index in 0..<geometry.residues.count
    {
      geometry.residues[index].globalResidueIndex = -1
    }
    var globalIndex: Int = 0
    for chain in backbone.chains
    {
      for backboneResidue in chain.residues
      {
        guard let centerAtom: SKAsymmetricAtom = backboneResidue.ribbonCenterAtom() else {continue}
        for index in 0..<geometry.residues.count
        {
          if geometry.residues[index].chainIdentifier != chain.chainIdentifier {continue}
          if geometry.residues[index].residueSequenceNumber != backboneResidue.residueSequenceNumber {continue}
          if geometry.residues[index].codeForInsertionOfResidues != backboneResidue.codeForInsertionOfResidues {continue}
          geometry.residues[index].globalResidueIndex = globalIndex
          geometry.residues[index].centerAtomTag = centerAtom.tag
          break
        }
        globalIndex += 1
      }
    }
  }
  
  /// Prefer the same N1–N3 contact as the sequence strip. In a twisted helix
  /// an adjacent base can have a shorter glycosidic anchor distance.
  public static func detectWatsonCrickPairs(_ geometry: DNANucleotideGeometry) -> [DNANucleotideBasePair]
  {
    let minPairDistance: Double = 7.0
    let maxPairDistance: Double = 11.5
    let minPairDistanceSquared: Double = minPairDistance * minPairDistance
    let maxPairDistanceSquared: Double = maxPairDistance * maxPairDistance

    let kinds = geometry.residues.map { SKNucleotideBase.baseKindFromResidueName($0.residueName) }
    let contacts = geometry.residues.enumerated().map { index, residue -> SIMD3<Double>? in
      let purine = kinds[index] == .adenine || kinds[index] == .guanine
      let name = purine ? "N1" : "N3"
      return residue.baseRingAtoms.first { SKNucleotide.normalizedAtomName($0.displayName) == name }?.position
    }
    var candidates: [(indexA: Int, indexB: Int, score: Double)] = []
    for indexA in 0..<geometry.residues.count
    {
      let residueA: DNANucleotideResidueGeometry = geometry.residues[indexA]
      guard let anchorAtomA: SKAsymmetricAtom = residueA.baseAnchor else {continue}
      let anchorA: SIMD3<Double> = anchorAtomA.position

      for indexB in (indexA + 1)..<geometry.residues.count
      {
        let residueB: DNANucleotideResidueGeometry = geometry.residues[indexB]
        if residueB.chainIdentifier == residueA.chainIdentifier {continue}
        guard let anchorAtomB: SKAsymmetricAtom = residueB.baseAnchor else {continue}
        guard SKNucleotideBase.areWatsonCrickComplementary(kinds[indexA], kinds[indexB]) else {continue}
        let delta: SIMD3<Double> = anchorAtomB.position - anchorA
        let distanceSquared: Double = length_squared(delta)
        if distanceSquared >= minPairDistanceSquared && distanceSquared <= maxPairDistanceSquared
        {
          // Incomplete residues retain the anchor-only ordering, after full contacts.
          var score = sqrt(distanceSquared)
          if let a = contacts[indexA], let b = contacts[indexB]
          {
            let distance = simd_distance(a, b)
            guard (2.0...4.0).contains(distance) else {continue}
            score = abs(distance - 2.95)
          }
          candidates.append((indexA: indexA, indexB: indexB, score: score))
        }
      }
    }

    candidates.sort { $0.score < $1.score }

    var paired: Set<Int> = []
    var pairs: [DNANucleotideBasePair] = []
    for candidate in candidates
    {
      if paired.contains(candidate.indexA) || paired.contains(candidate.indexB) {continue}
      paired.insert(candidate.indexA)
      paired.insert(candidate.indexB)
      pairs.append(DNANucleotideBasePair(residueGeometryIndexA: candidate.indexA,
                                         residueGeometryIndexB: candidate.indexB))
    }
    return pairs
  }
  
  private static func atomNamed(_ namedAtoms: [String: SKAsymmetricAtom], name: String) -> SKAsymmetricAtom?
  {
    return namedAtoms[SKNucleotide.normalizedAtomName(name)]
  }
  
  private static func collectRingAtoms(_ namedAtoms: [String: SKAsymmetricAtom], names: [String]) -> [SKAsymmetricAtom]
  {
    return names.compactMap{atomNamed(namedAtoms, name: $0)}
  }
}
