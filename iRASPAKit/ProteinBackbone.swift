/*************************************************************************************************************
 The MIT License
 
 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.
 
 D.Dubbeldam@uva.nl      http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 J.Vreede@uva.nl      https://www.uva.nl/en/profile/v/r/j.vreede/j.vreede.html
 S.Calero@tue.nl         https://www.tue.nl/en/research/researchers/sofia-calero/
 t.j.h.vlugt@tudelft.nl  http://homepage.tudelft.nl/v9k6y
 
 Permission is hereby granted, free of charge, to any person
 obtaining a copy of this software and associated documentation
 files (the "Software"), to deal in the Software without
 restriction, including without limitation the rights to use,
 copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the
 Software is furnished to do so, subject to the following
 conditions:
 
 The above copyright notice and this permission notice shall be
 included in all copies or substantial portions of the Software.
 
 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
 OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
 NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
 HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
 OTHER DEALINGS IN THE SOFTWARE.
 *************************************************************************************************************/

import Foundation
import SymmetryKit

internal struct PolymerResidueKey: Hashable, Comparable, Sendable
{
  let chainIdentifier: Character
  let residueSequenceNumber: Int
  let codeForInsertionOfResidues: Character

  init(chainIdentifier: Character, residueSequenceNumber: Int, codeForInsertionOfResidues: Character)
  {
    self.chainIdentifier = chainIdentifier
    self.residueSequenceNumber = residueSequenceNumber
    self.codeForInsertionOfResidues = codeForInsertionOfResidues
  }

  init(atom: SKAsymmetricAtom)
  {
    self.chainIdentifier = atom.chainIdentifier
    self.residueSequenceNumber = atom.residueSequenceNumber
    self.codeForInsertionOfResidues = atom.codeForInsertionOfResidues
  }

  static func < (lhs: PolymerResidueKey, rhs: PolymerResidueKey) -> Bool
  {
    if lhs.chainIdentifier != rhs.chainIdentifier { return lhs.chainIdentifier < rhs.chainIdentifier }
    if lhs.residueSequenceNumber != rhs.residueSequenceNumber { return lhs.residueSequenceNumber < rhs.residueSequenceNumber }
    return lhs.codeForInsertionOfResidues < rhs.codeForInsertionOfResidues
  }
}

public struct ProteinBackboneResidue
{
  public var residueName: String
  public var residueSequenceNumber: Int
  public var codeForInsertionOfResidues: Character
  public var nitrogen: SKAsymmetricAtom?
  public var alphaCarbon: SKAsymmetricAtom?
  public var carbonylCarbon: SKAsymmetricAtom?
  public var carbonylOxygen: SKAsymmetricAtom?
  
  public var backboneAtoms: [SKAsymmetricAtom]
  {
    return [nitrogen, alphaCarbon, carbonylCarbon, carbonylOxygen].compactMap{$0}
  }
  
  public init(residueName: String, residueSequenceNumber: Int, codeForInsertionOfResidues: Character, nitrogen: SKAsymmetricAtom?, alphaCarbon: SKAsymmetricAtom?, carbonylCarbon: SKAsymmetricAtom?, carbonylOxygen: SKAsymmetricAtom?)
  {
    self.residueName = residueName
    self.residueSequenceNumber = residueSequenceNumber
    self.codeForInsertionOfResidues = codeForInsertionOfResidues
    self.nitrogen = nitrogen
    self.alphaCarbon = alphaCarbon
    self.carbonylCarbon = carbonylCarbon
    self.carbonylOxygen = carbonylOxygen
  }
}

public struct ProteinBackboneChain
{
  public var chainIdentifier: Character
  public var residues: [ProteinBackboneResidue]
  
  public init(chainIdentifier: Character, residues: [ProteinBackboneResidue])
  {
    self.chainIdentifier = chainIdentifier
    self.residues = residues
  }
}

public struct ProteinBackbone
{
  public var chains: [ProteinBackboneChain] = []
  
  public init(chains: [ProteinBackboneChain] = [])
  {
    self.chains = chains
  }
  
  public var alphaCarbonResidueCount: Int
  {
    return chains.reduce(0) { partial, chain in
      partial + chain.residues.reduce(0) { $0 + ($1.alphaCarbon == nil ? 0 : 1) }
    }
  }
  
  public static func build(from atoms: [SKAsymmetricAtom]) -> ProteinBackbone
  {
    struct MutableResidue
    {
      var residueName: String
      var nitrogen: SKAsymmetricAtom?
      var alphaCarbon: SKAsymmetricAtom?
      var carbonylCarbon: SKAsymmetricAtom?
      var carbonylOxygen: SKAsymmetricAtom?
    }

    // Bucket atoms by residue first so HETATM ligands, waters, and metal ions (e.g. Ca2+ named "CA")
    // without a complete peptide triad (N, CA, C) are excluded, matching ProteinAtomTreeBuilder.
    var atomsByResidue: [PolymerResidueKey: [SKAsymmetricAtom]] = [:]
    for atom in atoms
    {
      let key: PolymerResidueKey = PolymerResidueKey(atom: atom)
      atomsByResidue[key, default: []].append(atom)
    }

    var excludedHetatmKeys: Set<PolymerResidueKey> = []
    for (key, residueAtoms) in atomsByResidue
    {
      let residueName: String = (residueAtoms.first?.residueName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
      let namedSolvent: Bool = SKElement.isWaterResidueName(residueName) || SKElement.isSolventAgentResidueName(residueName)
      let allSolvent: Bool = residueAtoms.allSatisfy { $0.solvent }
      guard allSolvent || namedSolvent else { continue }

      var hasN: Bool = false
      var hasCA: Bool = false
      var hasC: Bool = false
      for atom in residueAtoms
      {
        let atomName: String = atom.displayName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if atomName == "N" { hasN = true }
        else if atomName == "CA" { hasCA = true }
        else if atomName == "C" { hasC = true }
      }
      if !(hasN && hasCA && hasC)
      {
        excludedHetatmKeys.insert(key)
      }
    }
    
    var chainOrder: [Character] = []
    var residuesByChain: [Character: [PolymerResidueKey: MutableResidue]] = [:]
    var residueOrderByChain: [Character: [PolymerResidueKey]] = [:]
    
    for atom in atoms
    {
      let key: PolymerResidueKey = PolymerResidueKey(atom: atom)
      if excludedHetatmKeys.contains(key) { continue }
      guard let role: SKElement.SKBackboneAtomRole = atom.backboneAtomRole else { continue }
      atom.backBoneAtom = true
      
      let chainID: Character = atom.chainIdentifier
      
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
      switch role
      {
      case .nitrogen:
        residue.nitrogen = atom
      case .alphaCarbon:
        residue.alphaCarbon = atom
      case .carbonylCarbon:
        residue.carbonylCarbon = atom
      case .carbonylOxygen:
        let atomName: String = atom.displayName.uppercased().trimmingCharacters(in: .whitespaces)
        if let existing: SKAsymmetricAtom = residue.carbonylOxygen
        {
          let existingName: String = existing.displayName.uppercased().trimmingCharacters(in: .whitespaces)
          if existingName != "O" || atomName != "OXT"
          {
            residue.carbonylOxygen = atom
          }
        }
        else
        {
          residue.carbonylOxygen = atom
        }
      }
      chainResidues[key] = residue
      residuesByChain[chainID] = chainResidues
    }
    
    var backbone: ProteinBackbone = ProteinBackbone()
    for chainId in chainOrder
    {
      guard let residueMap: [PolymerResidueKey: MutableResidue] = residuesByChain[chainId],
            let residueKeys: [PolymerResidueKey] = residueOrderByChain[chainId] else { continue }
      
      let sortedKeys: [PolymerResidueKey] = residueKeys.sorted()
      
      let residues: [ProteinBackboneResidue] = sortedKeys.compactMap
      { key in
        guard let mutableResidue: MutableResidue = residueMap[key] else {return nil}
        return ProteinBackboneResidue(residueName: mutableResidue.residueName,
                                      residueSequenceNumber: key.residueSequenceNumber,
                                      codeForInsertionOfResidues: key.codeForInsertionOfResidues,
                                      nitrogen: mutableResidue.nitrogen,
                                      alphaCarbon: mutableResidue.alphaCarbon,
                                      carbonylCarbon: mutableResidue.carbonylCarbon,
                                      carbonylOxygen: mutableResidue.carbonylOxygen)
      }
      backbone.chains.append(ProteinBackboneChain(chainIdentifier: chainId, residues: residues))
    }
    
    return backbone
  }
}
