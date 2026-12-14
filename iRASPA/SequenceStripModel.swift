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

import Cocoa
import iRASPAKit
import SymmetryKit
import RenderKit

// The strip lays a structure out as a row of cells, with lanes under the cells:
//   Ribbon: is the piece of ribbon of the cell shown, with under it the user-set color of that piece of ribbon
//   Atoms:  are the atoms of the cell shown, with under it the user-set color of those atoms
// A protein (or DNA) has one cell per residue, its one-letter sequence. Any other structure has one cell per atom, labeled
// with its element and in the order of the atom list, and has no ribbon lanes; the band above the cells shows the groups
// of the atom list.
// The cells select (two-way linked with the 3D view and the atom list), the lanes are painted by dragging.
// The lanes read and write the same flags as the rows of the atom list; a group that is switched off there still gates
// everything under it, which the strip shows by dimming the lanes.

enum SequenceStripLane: Int
{
  case ribbon = 0
  case ribbonColor = 1
  case atoms = 2
  case atomColor = 3

  var isColorLane: Bool {return self == .ribbonColor || self == .atomColor}
  static let all: [SequenceStripLane] = [.ribbon, .ribbonColor, .atoms, .atomColor]
}

/// What the cells of the strip are
enum SequenceStripContent
{
  case polymer   // the residues of a protein or DNA
  case atoms     // the atoms of any other structure

  var lanes: [SequenceStripLane]
  {
    return self == .polymer ? SequenceStripLane.all : [.atoms, .atomColor]
  }
}

enum SequenceStripSecondaryStructure: Equatable
{
  case helix
  case sheet
  case coil
  case nucleotide
  case monomer   // synthetic polymer repeat unit
  case group     // atoms: the group of the atom list that the atoms are in
  case none      // atoms: not in a group
}

enum SequenceStripRibbonColorScheme
{
  case byChain
  case rainbow
  case hydrophobicity
  case byBaseType
  case byPurinePyrimidine
}

struct SequenceStripResidue
{
  let node: SKAtomTreeNode
  let letter: String
  let residueName: String
  let name: String
  let chainLabel: String
  let chainIndex: Int
  let chainNode: SKAtomTreeNode?
  let segmentIndex: Int
  let residueSequenceNumber: Int?
  let hasSequenceBreakBefore: Bool
  let disulfidePartner: String?
  let basePairPartner: String?
  let basePairPartnerNode: SKAtomTreeNode?
  let basePairBondLabel: String?
  let stereocenter: PolymerStereocenterSign
  let secondaryStructure: SequenceStripSecondaryStructure

  var hoverDescription: String
  {
    switch secondaryStructure
    {
    case .group, .none:
      return name
    case .nucleotide:
      let prefix: String = chainLabel.isEmpty ? "" : "\(chainLabel): "
      let classTag: String
      if ProteinStripSupport.isPurine(residueName)
      {
        classTag = NSLocalizedString("purine", comment: "")
      }
      else if ProteinStripSupport.isPyrimidine(residueName)
      {
        classTag = NSLocalizedString("pyrimidine", comment: "")
      }
      else
      {
        classTag = "nt"
      }
      var text: String = "\(prefix)\(name) · \(classTag)"
      if let partner: String = basePairPartner
      {
        let bond: String = basePairBondLabel.map{" (\($0))"} ?? ""
        text += " · paired \(partner)\(bond)"
      }
      return text
    case .monomer:
      let prefix: String = chainLabel.isEmpty ? "" : "\(chainLabel): "
      let leafCount: Int = node.descendantLeafNodes().count
      let stereoSuffix: String
      switch stereocenter
      {
      case .plus: stereoSuffix = " · D (+)"
      case .minus: stereoSuffix = " · L (−)"
      case .achiral: stereoSuffix = ""
      }
      return "\(prefix)\(name)\(stereoSuffix) · \(leafCount) atoms"
    case .helix, .sheet, .coil:
      let prefix: String = chainLabel.isEmpty ? "" : "\(chainLabel): "
      let ssTag: String
      switch secondaryStructure
      {
      case .helix: ssTag = "α"
      case .sheet: ssTag = "β"
      case .coil: ssTag = "coil"
      case .nucleotide, .monomer, .group, .none: ssTag = ""
      }
      var text: String = "\(prefix)\(name) · \(ssTag)"
      if let partner: String = disulfidePartner
      {
        text += " · S–S \(partner)"
      }
      return text
    }
  }
}

/// Kind of 3D polyhedra shown in the top row of the strip (zeolite/ZIF natural tiling cages, perovskite octahedra, or MOF metal coordination polyhedra).
enum SequenceStripPolyhedraMode: Equatable
{
  case zeoliteTiles
  case zifTiles
  case perovskiteOctahedra
  case mofPolyhedra

  var rowTitle: String
  {
    switch self
    {
    case .zeoliteTiles, .zifTiles:
      return NSLocalizedString("Tiles", comment: "")
    case .perovskiteOctahedra:
      return NSLocalizedString("Octahedra", comment: "")
    case .mofPolyhedra:
      return NSLocalizedString("Polyhedra", comment: "")
    }
  }

  var singularName: String
  {
    switch self
    {
    case .zeoliteTiles, .zifTiles:
      return NSLocalizedString("Cage", comment: "")
    case .perovskiteOctahedra:
      return NSLocalizedString("Octahedron", comment: "")
    case .mofPolyhedra:
      return NSLocalizedString("Polyhedron", comment: "")
    }
  }

  var plural3DTitle: String
  {
    switch self
    {
    case .zeoliteTiles, .zifTiles:
      return NSLocalizedString("3D Tile Polyhedra", comment: "")
    case .perovskiteOctahedra:
      return NSLocalizedString("3D Octahedra", comment: "")
    case .mofPolyhedra:
      return NSLocalizedString("3D Metal Polyhedra", comment: "")
    }
  }

  var colorItemLabel: String
  {
    switch self
    {
    case .zeoliteTiles, .zifTiles:
      return NSLocalizedString("3D Tile Color", comment: "")
    case .perovskiteOctahedra:
      return NSLocalizedString("3D Octahedron Color", comment: "")
    case .mofPolyhedra:
      return NSLocalizedString("3D Polyhedron Color", comment: "")
    }
  }
}

/// One natural-tiling cage type or coordination polyhedron type displayed as a clickable pill in the strip.
struct SequenceStripTileItem
{
  let tileTypeIndex: Int
  let title: String
  let detail: String
  let nodes: Set<SKAtomTreeNode>
  /// per individual cage/polyhedron instance in the unit cell (distinct sets in P1 or lower-symmetry supercells)
  let instanceNodes: [Set<SKAtomTreeNode>]
  let hasDistinctInstances: Bool
  let accentColor: NSColor
  let isPolyhedronVisible: Bool
}

/// Cached polyhedra result (natural tiling for zeolites/ZIFs or coordination octahedra for perovskites)
/// for the structure currently shown in the strip.
final class SequenceStripTilingCache
{
  let structureID: ObjectIdentifier
  let mode: SequenceStripPolyhedraMode
  let atomCount: Int
  let bondCount: Int
  let cellVolume: Double
  let polyhedraCacheVersion: UInt64
  var isComputing: Bool
  var mappedTiling: SKNaturalTilingAssigner.MappedTiling?
  var mappedCoordination: SKCoordinationPolyhedraAssigner.MappedPolyhedra?
  var tiling: SKNaturalTilingAssigner.NaturalTiling?
  {
    return mappedTiling?.tiling
  }
  var polyhedronTypeCount: Int
  {
    if let tiling: SKNaturalTilingAssigner.NaturalTiling = mappedTiling?.tiling {return tiling.tileTypes.count}
    if let coord: SKCoordinationPolyhedraAssigner.MappedPolyhedra = mappedCoordination {return coord.polyhedronTypes.count}
    return 0
  }
  /// per instance: asymmetric atom ObjectIdentifiers
  var tileAtomIDs: [[ObjectIdentifier]]
  /// per type: asymmetric atom ObjectIdentifiers across all instances of that type
  var tileTypeAtomIDs: [[ObjectIdentifier]]

  init(structureID: ObjectIdentifier, mode: SequenceStripPolyhedraMode, atomCount: Int, bondCount: Int, cellVolume: Double, polyhedraCacheVersion: UInt64, isComputing: Bool)
  {
    self.structureID = structureID
    self.mode = mode
    self.atomCount = atomCount
    self.bondCount = bondCount
    self.cellVolume = cellVolume
    self.polyhedraCacheVersion = polyhedraCacheVersion
    self.isComputing = isComputing
    self.mappedTiling = nil
    self.mappedCoordination = nil
    self.tileAtomIDs = []
    self.tileTypeAtomIDs = []
  }

  func matches(structure: Structure, mode: SequenceStripPolyhedraMode, atomCount: Int, bondCount: Int) -> Bool
  {
    return structureID == ObjectIdentifier(structure)
      && self.mode == mode
      && self.atomCount == atomCount
      && self.bondCount == bondCount
      && self.polyhedraCacheVersion == structure.polyhedraCacheVersion
      && abs(self.cellVolume - structure.cell.volume) < 1e-4
  }
}

/// Kind of entity shown in the top pill bar for proteins/nucleic acids or MOF/COF building-block materials.
enum SequenceStripEntityPillKind: Equatable
{
  case chain(firstCellIndex: Int)
  case secondaryStructure(SequenceStripSecondaryStructure)
  case disulfides(pairCount: Int)
  case basePairs(pairCount: Int)
  case ligand
  case ion
  case water
  case buildingBlock
}

/// One chain, disulfide set, secondary-structure class, ligand, ion group, water group, or MOF/COF building block pill.
struct SequenceStripEntityPill
{
  let kind: SequenceStripEntityPillKind
  let title: String
  let detail: String
  let nodes: Set<SKAtomTreeNode>
  let accentColor: NSColor
  let isVisible: Bool
  let hasLeadingSeparator: Bool
}

/// The cells of a structure: the residues of its polymer chains in sequence order, or else its atoms in the order of the atom list.
enum SequenceStripModel
{
  /// A structure with more atoms than this gets no strip of atoms: it is worked on in the atom list
  static let maximumNumberOfAtomCells: Int = 20000

  static func cells(of controller: SKAtomTreeController, structure: Structure? = nil) -> (content: SequenceStripContent, cells: [SequenceStripResidue])
  {
    let residues: [SequenceStripResidue] = residues(of: controller, structure: structure)
    if !residues.isEmpty
    {
      return (.polymer, residues)
    }
    return (.atoms, atoms(of: controller))
  }

  /// One cell per atom; consecutive atoms of the same group of the atom list share a band above the cells
  static func atoms(of controller: SKAtomTreeController) -> [SequenceStripResidue]
  {
    let leafNodes: [SKAtomTreeNode] = controller.flattenedLeafNodes()
    guard leafNodes.count <= maximumNumberOfAtomCells else {return []}

    var cells: [SequenceStripResidue] = []
    cells.reserveCapacity(leafNodes.count)
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    var segmentIndex: Int = -1
    var currentGroup: SKAtomTreeNode? = nil
    for leafNode in leafNodes
    {
      let group: SKAtomTreeNode? = leafNode.isRootNode() ? nil : leafNode.parentNode
      if segmentIndex < 0 || group !== currentGroup
      {
        currentGroup = group
        segmentIndex += 1
      }
      let atom: SKAsymmetricAtom = leafNode.representedObject
      let symbol: String = (atom.elementIdentifier >= 0 && atom.elementIdentifier < elements.count) ? elements[atom.elementIdentifier].chemicalSymbol : "?"
      let name: String = group.map{"\($0.displayName) › \(atom.displayName)"} ?? atom.displayName
      cells.append(SequenceStripResidue(node: leafNode, letter: symbol, residueName: "", name: name, chainLabel: "", chainIndex: 0,
                                        chainNode: nil, segmentIndex: segmentIndex, residueSequenceNumber: nil,
                                        hasSequenceBreakBefore: false, disulfidePartner: nil,
                                        basePairPartner: nil, basePairPartnerNode: nil, basePairBondLabel: nil,
                                        stereocenter: .achiral,
                                        secondaryStructure: group == nil ? .none : .group))
    }
    return cells
  }

  static func chainAccentColor(at index: Int) -> NSColor
  {
    let palette: [NSColor] = [
      NSColor(calibratedRed: 0.22, green: 0.56, blue: 0.86, alpha: 1.0),
      NSColor(calibratedRed: 0.86, green: 0.45, blue: 0.24, alpha: 1.0),
      NSColor(calibratedRed: 0.24, green: 0.68, blue: 0.46, alpha: 1.0),
      NSColor(calibratedRed: 0.68, green: 0.40, blue: 0.80, alpha: 1.0),
      NSColor(calibratedRed: 0.84, green: 0.66, blue: 0.20, alpha: 1.0),
      NSColor(calibratedRed: 0.22, green: 0.68, blue: 0.72, alpha: 1.0),
      NSColor(calibratedRed: 0.82, green: 0.34, blue: 0.48, alpha: 1.0),
      NSColor(calibratedRed: 0.50, green: 0.66, blue: 0.26, alpha: 1.0)]
    return palette[abs(index) % palette.count]
  }

  static func buildingBlockAccentColor(for displayName: String, index: Int) -> NSColor
  {
    let lower: String = displayName.lowercased()
    if lower.hasPrefix("metal") || lower.hasPrefix("node") || lower.hasPrefix("cluster")
    {
      return NSColor(calibratedRed: 0.26, green: 0.54, blue: 0.88, alpha: 1.0)
    }
    if lower.hasPrefix("linker") || lower.hasPrefix("ligand")
    {
      return NSColor(calibratedRed: 0.22, green: 0.68, blue: 0.46, alpha: 1.0)
    }
    if lower.hasPrefix("coordinated")
    {
      return NSColor(calibratedRed: 0.88, green: 0.52, blue: 0.22, alpha: 1.0)
    }
    if lower.hasPrefix("guest") || lower.hasPrefix("solvent") || lower.hasPrefix("molecule")
    {
      return NSColor(calibratedRed: 0.66, green: 0.40, blue: 0.82, alpha: 1.0)
    }
    if lower == "other"
    {
      return NSColor.secondaryLabelColor
    }
    return chainAccentColor(at: index)
  }

  static func rainbowColor(fraction: Double) -> NSColor
  {
    let t: CGFloat = CGFloat(max(0.0, min(1.0, fraction)))
    let hue: CGFloat = 0.66 * (1.0 - t)
    return NSColor(calibratedHue: hue, saturation: 0.76, brightness: 0.88, alpha: 1.0)
  }

  static func nucleotideBaseColor(for residueName: String, colorSet: DNARibbonColorSet = .ndbStandard) -> NSColor
  {
    let kind: SKNucleotideBaseKind = SKNucleotideBase.baseKindFromResidueName(residueName)
    let rgb: SIMD3<Float> = colorSet.color(for: kind)
    return NSColor(calibratedRed: CGFloat(rgb.x), green: CGFloat(rgb.y), blue: CGFloat(rgb.z), alpha: 1.0)
  }

  static func purinePyrimidineColor(for residueName: String) -> NSColor
  {
    if ProteinStripSupport.isPurine(residueName)
    {
      let rgb: SIMD3<Float> = DNARibbonColorSet.purinePyrimidine.adenineColor
      return NSColor(calibratedRed: CGFloat(rgb.x), green: CGFloat(rgb.y), blue: CGFloat(rgb.z), alpha: 1.0)
    }
    if ProteinStripSupport.isPyrimidine(residueName)
    {
      let rgb: SIMD3<Float> = DNARibbonColorSet.purinePyrimidine.cytosineColor
      return NSColor(calibratedRed: CGFloat(rgb.x), green: CGFloat(rgb.y), blue: CGFloat(rgb.z), alpha: 1.0)
    }
    return NSColor(calibratedRed: 0.72, green: 0.72, blue: 0.74, alpha: 1.0)
  }

  static func monomerTintColor(for monomerName: String) -> NSColor
  {
    let upper: String = monomerName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    switch upper
    {
    case "STYRENE", "STY":
      return NSColor(calibratedRed: 0.22, green: 0.56, blue: 0.86, alpha: 1.0)
    case "ETHYLENE", "ETH":
      return NSColor(calibratedRed: 0.24, green: 0.68, blue: 0.46, alpha: 1.0)
    case "PROPYLENE", "PROP", "PRO":
      return NSColor(calibratedRed: 0.86, green: 0.54, blue: 0.22, alpha: 1.0)
    case "ETHYLENE OXIDE", "PEO", "PEG", "EO":
      return NSColor(calibratedRed: 0.18, green: 0.68, blue: 0.72, alpha: 1.0)
    case "METHYL METHACRYLATE", "MMA", "PMMA":
      return NSColor(calibratedRed: 0.66, green: 0.38, blue: 0.82, alpha: 1.0)
    case "VINYL CHLORIDE", "PVC", "VC":
      return NSColor(calibratedRed: 0.26, green: 0.72, blue: 0.36, alpha: 1.0)
    case "TETRAFLUOROETHYLENE", "PTFE", "TFE":
      return NSColor(calibratedRed: 0.42, green: 0.68, blue: 0.88, alpha: 1.0)
    case "PET", "TEREPHTHALATE":
      return NSColor(calibratedRed: 0.82, green: 0.36, blue: 0.48, alpha: 1.0)
    default:
      var hash: Int = 0
      for scalar in upper.unicodeScalars { hash = hash &* 31 &+ Int(scalar.value) }
      return chainAccentColor(at: abs(hash))
    }
  }

  static func hydrophobicityColor(for residueName: String) -> NSColor
  {
    guard let value: Double = ProteinStripSupport.kyteDoolittleScore(for: residueName) else
    {
      return NSColor(calibratedRed: 0.72, green: 0.72, blue: 0.74, alpha: 1.0)
    }
    if value >= 0.0
    {
      let t: CGFloat = CGFloat(min(1.0, value / 4.5))
      return NSColor(calibratedRed: 0.94 + 0.02 * t, green: 0.94 - 0.48 * t, blue: 0.92 - 0.76 * t, alpha: 1.0)
    }
    else
    {
      let t: CGFloat = CGFloat(min(1.0, -value / 4.5))
      return NSColor(calibratedRed: 0.92 - 0.74 * t, green: 0.94 - 0.36 * t, blue: 0.96 - 0.06 * t, alpha: 1.0)
    }
  }

  static func residues(of controller: SKAtomTreeController, structure: Structure? = nil) -> [SequenceStripResidue]
  {
    struct RawResidue
    {
      let node: SKAtomTreeNode
      let letter: String
      let residueName: String
      let name: String
      let chainLabel: String
      let chainIndex: Int
      let chainNode: SKAtomTreeNode?
      let segmentIndex: Int
      let residueSequenceNumber: Int?
      let hasSequenceBreakBefore: Bool
      let secondaryStructure: SequenceStripSecondaryStructure
    }

    var rawResidues: [RawResidue] = []
    var chainIndex: Int = 0
    var segmentIndex: Int = 0

    func appendSegment(_ segmentNode: SKAtomTreeNode, chainLabel: String, chainNode: SKAtomTreeNode?)
    {
      let isNucleotideStrand: Bool = ProteinRibbonSegmentSupport.isDNAHelixGroupNode(segmentNode)
      let isPolymerChain: Bool = ProteinRibbonSegmentSupport.isPolymerChainGroupNode(segmentNode)
      let secondaryStructure: SequenceStripSecondaryStructure
      if isNucleotideStrand
      {
        secondaryStructure = .nucleotide
      }
      else if isPolymerChain
      {
        secondaryStructure = .monomer
      }
      else if segmentNode.displayName.hasPrefix("Alpha-helix")
      {
        secondaryStructure = .helix
      }
      else if segmentNode.displayName.hasPrefix("Beta-sheet")
      {
        secondaryStructure = .sheet
      }
      else
      {
        secondaryStructure = .coil
      }

      var localMonomerIndex: Int = 0
      for residueNode in segmentNode.childNodes where ProteinRibbonSegmentSupport.isResidueGroupNode(residueNode)
      {
        localMonomerIndex += 1
        let firstAtom: SKAsymmetricAtom? = residueNode.descendantLeafNodes().first?.representedObject
        let residueName: String
        let letter: String
        let resSeq: Int?
        let hasBreak: Bool

        if isPolymerChain
        {
          let parsed = PolymerMonomerCatalog.parseMonomerDisplayName(residueNode.displayName)
          residueName = parsed.kindName.uppercased()
          letter = parsed.shortCode
          resSeq = parsed.sequenceNumber ?? localMonomerIndex
          hasBreak = false
        }
        else
        {
          residueName = (firstAtom?.residueName ?? "").trimmingCharacters(in: .whitespaces).uppercased()
          letter = (isNucleotideStrand ? ProteinStripSupport.nucleotideLetters[residueName] : ProteinStripSupport.aminoAcidLetters[residueName])
            ?? ProteinStripSupport.nucleotideLetters[residueName] ?? "X"
          resSeq = firstAtom.map{$0.residueSequenceNumber}
          hasBreak = rawResidues.last.map { prev in
            ProteinStripSupport.hasSequenceBreak(previousChainIndex: prev.chainIndex, previousResSeq: prev.residueSequenceNumber, currentChainIndex: chainIndex, currentResSeq: resSeq)
          } ?? false
        }

        rawResidues.append(RawResidue(
          node: residueNode,
          letter: letter,
          residueName: residueName,
          name: residueNode.displayName,
          chainLabel: chainLabel,
          chainIndex: chainIndex,
          chainNode: chainNode,
          segmentIndex: segmentIndex,
          residueSequenceNumber: resSeq,
          hasSequenceBreakBefore: hasBreak,
          secondaryStructure: secondaryStructure))
      }
      segmentIndex += 1
    }

    func isSegment(_ node: SKAtomTreeNode) -> Bool
    {
      return ProteinRibbonSegmentSupport.isSegmentOrHelixGroupNode(node)
    }

    var looseSegmentsOpen: Bool = false
    for rootNode in controller.rootNodes where rootNode.isGroup
    {
      if ProteinRibbonSegmentSupport.isChainGroupNode(rootNode)
      {
        if looseSegmentsOpen
        {
          chainIndex += 1
          looseSegmentsOpen = false
        }
        let count: Int = rawResidues.count
        let label: String = rootNode.displayName.hasPrefix("Chain ") ? String(rootNode.displayName.dropFirst(6)) : ""
        for childNode in rootNode.childNodes where isSegment(childNode)
        {
          appendSegment(childNode, chainLabel: label, chainNode: rootNode)
        }
        if rawResidues.count > count
        {
          chainIndex += 1
        }
      }
      else if isSegment(rootNode)
      {
        // a structure with a single chain has no chain level
        appendSegment(rootNode, chainLabel: "", chainNode: nil)
        looseSegmentsOpen = true
      }
    }

    var disulfidePartners: [Int: String] = [:]
    var basePairInfo: [Int: ProteinStripSupport.BasePairInfo] = [:]
    if let structure: Structure = structure
    {
      let input = rawResidues.map { (node: $0.node, residueName: $0.residueName, displayName: $0.name, chainLabel: $0.chainLabel) }
      if rawResidues.contains(where: { $0.secondaryStructure == .nucleotide })
      {
        basePairInfo = ProteinStripSupport.detectBasePairs(in: input, structure: structure).infoByIndex
      }
      if rawResidues.contains(where: { $0.secondaryStructure == .helix || $0.secondaryStructure == .sheet || $0.secondaryStructure == .coil })
      {
        disulfidePartners = ProteinStripSupport.detectDisulfideBridges(in: input, structure: structure).partnersByIndex
      }
    }

    let polymerMonomers: [PolymerMonomer] = structure?.polymerRibbon?.backbone.chains.flatMap { $0.monomers } ?? []
    var monomerCursor: Int = 0

    return rawResidues.enumerated().map { (idx, r) in
      let bp: ProteinStripSupport.BasePairInfo? = basePairInfo[idx]
      let partnerNode: SKAtomTreeNode? = bp.flatMap { ($0.partnerIndex >= 0 && $0.partnerIndex < rawResidues.count) ? rawResidues[$0.partnerIndex].node : nil }
      var stereo: PolymerStereocenterSign = .achiral
      if r.secondaryStructure == .monomer && monomerCursor < polymerMonomers.count
      {
        stereo = polymerMonomers[monomerCursor].stereocenter
        monomerCursor += 1
      }
      return SequenceStripResidue(
        node: r.node,
        letter: r.letter,
        residueName: r.residueName,
        name: r.name,
        chainLabel: r.chainLabel,
        chainIndex: r.chainIndex,
        chainNode: r.chainNode,
        segmentIndex: r.segmentIndex,
        residueSequenceNumber: r.residueSequenceNumber,
        hasSequenceBreakBefore: r.hasSequenceBreakBefore,
        disulfidePartner: disulfidePartners[idx],
        basePairPartner: bp?.partnerLabel,
        basePairPartnerNode: partnerNode,
        basePairBondLabel: bp?.bondLabel,
        stereocenter: stereo,
        secondaryStructure: r.secondaryStructure)
    }
  }
}
