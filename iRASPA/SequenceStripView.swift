/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Sofia Calero, Thijs J.H. Vlugt.

 D.Dubbeldam@uva.nl            http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 scaldia@upo.es                http://www.upo.es/raspa/sofiacalero.php
 t.j.h.vlugt@tudelft.nl        http://homepage.tudelft.nl/v9k6y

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

enum SequenceStripSecondaryStructure
{
  case helix
  case sheet
  case coil
  case nucleotide
  case group     // atoms: the group of the atom list that the atoms are in
  case none      // atoms: not in a group
}

enum SequenceStripRibbonColorScheme
{
  case byChain
  case rainbow
  case hydrophobicity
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
  let secondaryStructure: SequenceStripSecondaryStructure

  var hoverDescription: String
  {
    switch secondaryStructure
    {
    case .group, .none:
      return name
    case .helix, .sheet, .coil, .nucleotide:
      let prefix: String = chainLabel.isEmpty ? "" : "\(chainLabel): "
      let ssTag: String
      switch secondaryStructure
      {
      case .helix: ssTag = "α"
      case .sheet: ssTag = "β"
      case .coil: ssTag = "coil"
      case .nucleotide: ssTag = "nt"
      case .group, .none: ssTag = ""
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
                                        hasSequenceBreakBefore: false, disulfidePartner: nil, secondaryStructure: group == nil ? .none : .group))
    }
    return cells
  }

  private static let aminoAcidLetters: [String: String] = [
    "ALA": "A", "ARG": "R", "ASN": "N", "ASP": "D", "CYS": "C", "GLN": "Q", "GLU": "E", "GLY": "G", "HIS": "H", "ILE": "I",
    "LEU": "L", "LYS": "K", "MET": "M", "PHE": "F", "PRO": "P", "SER": "S", "THR": "T", "TRP": "W", "TYR": "Y", "VAL": "V",
    "SEC": "U", "PYL": "O", "MSE": "M", "HID": "H", "HIE": "H", "HIP": "H", "CYX": "C", "ASX": "B", "GLX": "Z"]
  private static let nucleotideLetters: [String: String] = [
    "DA": "A", "DT": "T", "DG": "G", "DC": "C", "DU": "U", "A": "A", "T": "T", "G": "G", "C": "C", "U": "U",
    "ADE": "A", "THY": "T", "GUA": "G", "CYT": "C", "URA": "U"]

  private static let knownIonResidueNames: Set<String> = [
    "ZN", "MG", "CA", "FE", "FE2", "MN", "CU", "CU1", "NA", "K", "CL", "BR", "IOD", "I", "F",
    "CO", "3CO", "NI", "3NI", "CD", "HG", "AU", "AG", "PT", "SR", "BA", "CS", "RB", "LI", "AL", "PB", "YB", "GD", "EU", "SM"]

  private static let kyteDoolittleHydrophobicity: [String: Double] = [
    "ILE": 4.5, "VAL": 4.2, "LEU": 3.8, "PHE": 2.8, "CYS": 2.5, "CYX": 2.5, "MET": 1.9, "MSE": 1.9, "ALA": 1.8,
    "GLY": -0.4, "THR": -0.7, "SER": -0.8, "TRP": -0.9, "TYR": -1.3, "PRO": -1.6, "HIS": -3.2, "HID": -3.2, "HIE": -3.2, "HIP": -3.2,
    "GLU": -3.5, "GLN": -3.5, "ASP": -3.5, "ASN": -3.5, "LYS": -3.9, "ARG": -4.5]

  private static let peptideBackboneHideNames: Set<String> = [
    "N", "C", "O", "OXT", "H", "HN", "H1", "H2", "H3", "HA", "HA2", "HA3", "1H", "2H", "3H", "1HA", "2HA"]
  private static let nucleotideBackboneHideNames: Set<String> = [
    "P", "OP1", "OP2", "OP3", "O1P", "O2P", "O5'", "O5*", "C5'", "C5*", "O3'", "O3*"]

  /// Whether an atom should be hidden when showing sidechains (or bases) on top of a ribbon.
  /// Keeps Cα (and N on Proline) visible so sidechain sticks connect seamlessly to the ribbon backbone.
  static func isBackboneOnlyAtom(_ atom: SKAsymmetricAtom, residueName: String) -> Bool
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
      // Glycine has no heavy sidechain; keep Cα visible so the residue is still marked when requested.
      return atomName != "CA"
    }
    return peptideBackboneHideNames.contains(atomName)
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

  static func rainbowColor(fraction: Double) -> NSColor
  {
    // Smooth N-terminus (blue) → cyan → green → yellow → C-terminus (red)
    let t: CGFloat = CGFloat(max(0.0, min(1.0, fraction)))
    let hue: CGFloat = 0.66 * (1.0 - t)
    return NSColor(calibratedHue: hue, saturation: 0.76, brightness: 0.88, alpha: 1.0)
  }

  static func hydrophobicityColor(for residueName: String) -> NSColor
  {
    let upper: String = residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    guard let value: Double = kyteDoolittleHydrophobicity[upper] else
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

  static func cartesianPosition(of atom: SKAsymmetricAtom, in structure: Structure?) -> SIMD3<Double>
  {
    guard let structure: Structure = structure else {return atom.position}
    return structure.isFractional ? structure.cell.convertToCartesian(atom.position) : atom.position
  }

  /// Finds all polymer residue nodes having at least one atom within `cutoff` Å of any leaf atom in `sourceNodes`.
  static func bindingPocketResidues(around sourceNodes: [SKAtomTreeNode], residues: [SequenceStripResidue], structure: Structure, cutoff: Double) -> [SKAtomTreeNode]
  {
    var sourcePositions: [SIMD3<Double>] = []
    for node in sourceNodes
    {
      for leaf in node.flattenedLeafNodes()
      {
        sourcePositions.append(cartesianPosition(of: leaf.representedObject, in: structure))
      }
    }
    guard !sourcePositions.isEmpty else {return []}

    var minBound: SIMD3<Double> = sourcePositions[0]
    var maxBound: SIMD3<Double> = sourcePositions[0]
    for p in sourcePositions
    {
      minBound = SIMD3<Double>(min(minBound.x, p.x), min(minBound.y, p.y), min(minBound.z, p.z))
      maxBound = SIMD3<Double>(max(maxBound.x, p.x), max(maxBound.y, p.y), max(maxBound.z, p.z))
    }
    minBound -= SIMD3<Double>(repeating: cutoff)
    maxBound += SIMD3<Double>(repeating: cutoff)
    let cutoffSq: Double = cutoff * cutoff

    var pocket: [SKAtomTreeNode] = []
    for residue in residues
    {
      var inPocket: Bool = false
      for leaf in residue.node.flattenedLeafNodes()
      {
        let p: SIMD3<Double> = cartesianPosition(of: leaf.representedObject, in: structure)
        if p.x < minBound.x || p.x > maxBound.x || p.y < minBound.y || p.y > maxBound.y || p.z < minBound.z || p.z > maxBound.z
        {
          continue
        }
        for sp in sourcePositions
        {
          let d: SIMD3<Double> = p - sp
          if d.x * d.x + d.y * d.y + d.z * d.z <= cutoffSq
          {
            inPocket = true
            break
          }
        }
        if inPocket {break}
      }
      if inPocket
      {
        pocket.append(residue.node)
      }
    }
    return pocket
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
      let secondaryStructure: SequenceStripSecondaryStructure
      if isNucleotideStrand
      {
        secondaryStructure = .nucleotide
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

      for residueNode in segmentNode.childNodes where ProteinRibbonSegmentSupport.isResidueGroupNode(residueNode)
      {
        let firstAtom: SKAsymmetricAtom? = residueNode.descendantLeafNodes().first?.representedObject
        let residueName: String = (firstAtom?.residueName ?? "").trimmingCharacters(in: .whitespaces).uppercased()
        let letter: String = (isNucleotideStrand ? nucleotideLetters[residueName] : aminoAcidLetters[residueName]) ?? nucleotideLetters[residueName] ?? "X"
        let resSeq: Int? = firstAtom.map{$0.residueSequenceNumber}
        let hasBreak: Bool
        if let prev: RawResidue = rawResidues.last,
           prev.chainIndex == chainIndex,
           let prevNum: Int = prev.residueSequenceNumber,
           let currNum: Int = resSeq
        {
          hasBreak = currNum > prevNum + 1
        }
        else
        {
          hasBreak = false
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
      return ProteinRibbonSegmentSupport.isSecondaryStructureSegmentNode(node) || ProteinRibbonSegmentSupport.isDNAHelixGroupNode(node)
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

    // Detect disulfide bridges (CYS/CYX SG–SG within 1.5...2.6 Å) when a Structure is supplied.
    var disulfidePartners: [Int: String] = [:]
    if let structure: Structure = structure
    {
      var cysSulfurs: [(index: Int, position: SIMD3<Double>)] = []
      for (idx, r) in rawResidues.enumerated() where r.residueName == "CYS" || r.residueName == "CYX"
      {
        if let sg: SKAtomTreeNode = r.node.descendantLeafNodes().first(where: {
          let atom: SKAsymmetricAtom = $0.representedObject
          return atom.elementIdentifier == 16 && atom.displayName.trimmingCharacters(in: .whitespaces).uppercased() == "SG"
        })
        {
          cysSulfurs.append((idx, cartesianPosition(of: sg.representedObject, in: structure)))
        }
      }
      if cysSulfurs.count >= 2
      {
        for i in 0..<(cysSulfurs.count - 1)
        {
          let a = cysSulfurs[i]
          for j in (i + 1)..<cysSulfurs.count
          {
            let b = cysSulfurs[j]
            let d: SIMD3<Double> = a.position - b.position
            let distSq: Double = d.x * d.x + d.y * d.y + d.z * d.z
            if distSq >= 2.25 && distSq <= 6.76 // 1.5 Å ... 2.6 Å
            {
              let ra: RawResidue = rawResidues[a.index]
              let rb: RawResidue = rawResidues[b.index]
              let bLabel: String = (!rb.chainLabel.isEmpty && rb.chainLabel != ra.chainLabel) ? "\(rb.chainLabel): \(rb.name)" : rb.name
              let aLabel: String = (!ra.chainLabel.isEmpty && ra.chainLabel != rb.chainLabel) ? "\(ra.chainLabel): \(ra.name)" : ra.name
              disulfidePartners[a.index] = bLabel
              disulfidePartners[b.index] = aLabel
            }
          }
        }
      }
    }

    return rawResidues.enumerated().map { (idx, r) in
      SequenceStripResidue(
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
        secondaryStructure: r.secondaryStructure)
    }
  }

  static func isIonResidue(_ residueName: String, leafNodes: [SKAtomTreeNode]) -> Bool
  {
    let upper: String = residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if SKElement.isWaterResidueName(upper) {return false}
    if knownIonResidueNames.contains(upper) {return true}
    let heavyCount: Int = leafNodes.filter{$0.representedObject.elementIdentifier != 1}.count
    return heavyCount == 1 && leafNodes.count <= 2
  }
}

protocol SequenceStripViewDelegate: AnyObject
{
  /// The user selected these cells (an empty set clears the selection)
  func sequenceStrip(_ strip: SequenceStripView, select nodes: Set<SKAtomTreeNode>)
  /// A lane was painted over these residues; called repeatedly during the drag
  func sequenceStrip(_ strip: SequenceStripView, paint lane: SequenceStripLane, nodes: [SKAtomTreeNode], on: Bool)
  /// The drag over a lane ended
  func sequenceStripDidEndPainting(_ strip: SequenceStripView)
  /// A color lane (.ribbonColor or .atomColor) was clicked for these residues
  func sequenceStrip(_ strip: SequenceStripView, pickColor lane: SequenceStripLane, for nodes: [SKAtomTreeNode])
  /// The user-set color (.ribbonColor or .atomColor) of these residues is to be removed
  func sequenceStrip(_ strip: SequenceStripView, resetColor lane: SequenceStripLane, for nodes: [SKAtomTreeNode])
  /// Whether the atoms of the structure can be sorted into the building blocks of its material
  func sequenceStripCanAssignBuildingBlocks(_ strip: SequenceStripView) -> Bool
  /// The atoms are to be sorted (again) into the building blocks of the material
  func sequenceStripAssignBuildingBlocks(_ strip: SequenceStripView)
  /// The pointer is over this residue (nil: over none)
  func sequenceStrip(_ strip: SequenceStripView, hover residue: SequenceStripResidue?)
  /// The pointer is over a non-residue element (such as a chain header)
  func sequenceStrip(_ strip: SequenceStripView, hoverText text: String)
  /// Show only sidechain atoms (plus Cα) for the given polymer residue nodes
  func sequenceStrip(_ strip: SequenceStripView, showSidechainsFor nodes: [SKAtomTreeNode])
  /// Show or hide all atoms of the given polymer residue nodes
  func sequenceStrip(_ strip: SequenceStripView, setAtomsVisible visible: Bool, for nodes: [SKAtomTreeNode])
  /// Show or hide the ribbon of the given polymer residue nodes
  func sequenceStrip(_ strip: SequenceStripView, setRibbonVisible visible: Bool, for nodes: [SKAtomTreeNode])
  /// Isolate ribbon visibility to only the given polymer residue nodes
  func sequenceStrip(_ strip: SequenceStripView, isolateRibbon nodes: Set<SKAtomTreeNode>, actionTitle: String)
  /// Restore ribbon visibility for the entire polymer
  func sequenceStripShowAllRibbon(_ strip: SequenceStripView)
  /// Apply a ribbon color preset scheme to the given residue nodes (or entire polymer if empty)
  func sequenceStrip(_ strip: SequenceStripView, applyRibbonColorScheme scheme: SequenceStripRibbonColorScheme, to nodes: [SKAtomTreeNode])
  /// Reset ribbon colors for the entire polymer
  func sequenceStripResetAllRibbonColors(_ strip: SequenceStripView)
}

final class SequenceStripView: NSView
{
  static let residueCellWidth: CGFloat = 11.0
  // an element symbol has up to two letters
  static let atomCellWidth: CGFloat = 16.0
  static let chainHeaderWidth: CGFloat = 24.0
  static let numberRowY: CGFloat = 2.0
  static let numberRowHeight: CGFloat = 9.0
  static let structureRowHeight: CGFloat = 10.0
  static let letterRowHeight: CGFloat = 14.0
  // every lane is tall enough to carry its own label on the left
  static let laneHeight: CGFloat = 10.0
  static let colorLaneHeight: CGFloat = 8.0
  static let laneSpacing: CGFloat = 2.0
  static let groupSpacing: CGFloat = 4.0

  static func structureRowY(for content: SequenceStripContent) -> CGFloat
  {
    return content == .polymer ? (numberRowY + numberRowHeight + 1.0) : 3.0
  }

  static func letterRowY(for content: SequenceStripContent) -> CGFloat
  {
    return structureRowY(for: content) + structureRowHeight + 2.0
  }

  static func laneY(for content: SequenceStripContent) -> CGFloat
  {
    return letterRowY(for: content) + letterRowHeight + 3.0
  }

  static func contentHeight(_ content: SequenceStripContent) -> CGFloat
  {
    return laneRect(.atomColor, content: content).y + colorLaneHeight + 4.0
  }

  // a color lane sits directly under the lane it belongs to; without ribbon lanes the atom lanes take their place
  static func laneRect(_ lane: SequenceStripLane, content: SequenceStripContent) -> (y: CGFloat, height: CGFloat)
  {
    let baseY: CGFloat = laneY(for: content)
    let groupHeight: CGFloat = laneHeight + laneSpacing + colorLaneHeight + groupSpacing
    let atomsY: CGFloat = baseY + (content == .polymer ? groupHeight : 0.0)
    switch lane
    {
    case .ribbon: return (baseY, laneHeight)
    case .ribbonColor: return (baseY + laneHeight + laneSpacing, colorLaneHeight)
    case .atoms: return (atomsY, laneHeight)
    case .atomColor: return (atomsY + laneHeight + laneSpacing, colorLaneHeight)
    }
  }

  weak var delegate: SequenceStripViewDelegate?
  var isEnabled: Bool = true
  var drawsRibbonGlobally: Bool = true
  var drawsAtomsGlobally: Bool = true

  private struct ChainHeaderLayout
  {
    let chainIndex: Int
    let chainLabel: String
    let chainNode: SKAtomTreeNode?
    let firstCellIndex: Int
    let lastCellIndex: Int
    let rect: NSRect
  }

  private(set) var residues: [SequenceStripResidue] = []
  private(set) var content: SequenceStripContent = .polymer
  private var cellWidth: CGFloat = SequenceStripView.residueCellWidth
  private var cellX: [CGFloat] = []
  private var chainHeaders: [ChainHeaderLayout] = []
  private var selectedNodes: Set<SKAtomTreeNode> = []

  private enum DragMode
  {
    case none
    case select(anchor: Int, base: Set<SKAtomTreeNode>, toggling: Bool)
    case paint(lane: SequenceStripLane, anchor: Int, on: Bool, original: [Bool])
  }
  private var dragMode: DragMode = .none
  private var liveSelection: Set<SKAtomTreeNode>? = nil
  private var selectionAnchor: Int? = nil
  private var hoverIndex: Int? = nil
  private var hoverChainHeaderIndex: Int? = nil
  private var hoverTrackingArea: NSTrackingArea? = nil

  var isDragging: Bool
  {
    if case .none = dragMode {return false}
    return true
  }

  override var isFlipped: Bool {return true}
  override var acceptsFirstResponder: Bool {return false}
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {return true}

  // MARK: Data
  // =====================================================================

  func setResidues(_ newResidues: [SequenceStripResidue], content newContent: SequenceStripContent, selectedNodes newSelection: Set<SKAtomTreeNode>)
  {
    residues = newResidues
    content = newContent
    cellWidth = content == .polymer ? SequenceStripView.residueCellWidth : SequenceStripView.atomCellWidth
    selectedNodes = newSelection

    cellX = []
    cellX.reserveCapacity(residues.count)
    chainHeaders = []
    var x: CGFloat = 4.0
    var chainIndex: Int = -1
    var pendingHeaderStart: (chainIndex: Int, chainLabel: String, chainNode: SKAtomTreeNode?, firstCellIndex: Int, headerX: CGFloat)? = nil
    let letterY: CGFloat = SequenceStripView.letterRowY(for: content)

    for (idx, residue) in residues.enumerated()
    {
      if content == .polymer && residue.chainIndex != chainIndex
      {
        if let pending = pendingHeaderStart
        {
          let rect: NSRect = NSRect(x: pending.headerX + 2.0, y: letterY - 1.0, width: SequenceStripView.chainHeaderWidth - 4.0, height: SequenceStripView.letterRowHeight + 2.0)
          chainHeaders.append(ChainHeaderLayout(chainIndex: pending.chainIndex, chainLabel: pending.chainLabel, chainNode: pending.chainNode, firstCellIndex: pending.firstCellIndex, lastCellIndex: idx - 1, rect: rect))
        }
        chainIndex = residue.chainIndex
        let headerX: CGFloat = x
        x += SequenceStripView.chainHeaderWidth
        pendingHeaderStart = (chainIndex, residue.chainLabel, residue.chainNode, idx, headerX)
      }
      cellX.append(x)
      x += cellWidth
    }
    if let pending = pendingHeaderStart
    {
      let rect: NSRect = NSRect(x: pending.headerX + 2.0, y: letterY - 1.0, width: SequenceStripView.chainHeaderWidth - 4.0, height: SequenceStripView.letterRowHeight + 2.0)
      chainHeaders.append(ChainHeaderLayout(chainIndex: pending.chainIndex, chainLabel: pending.chainLabel, chainNode: pending.chainNode, firstCellIndex: pending.firstCellIndex, lastCellIndex: residues.count - 1, rect: rect))
    }

    if let anchor: Int = selectionAnchor, anchor >= residues.count
    {
      selectionAnchor = nil
    }
    if let h: Int = hoverChainHeaderIndex, h >= chainHeaders.count
    {
      hoverChainHeaderIndex = nil
    }
    self.setFrameSize(NSSize(width: x + 6.0, height: SequenceStripView.contentHeight(content)))
    self.needsDisplay = true
  }

  func setSelectedNodes(_ newSelection: Set<SKAtomTreeNode>)
  {
    selectedNodes = newSelection
    self.needsDisplay = true
  }

  func rectForCell(at index: Int) -> NSRect?
  {
    guard index >= 0 && index < cellX.count else {return nil}
    let startX: CGFloat = max(0.0, cellX[index] - SequenceStripView.chainHeaderWidth)
    return NSRect(x: startX, y: 0.0, width: SequenceStripView.chainHeaderWidth + 12.0 * cellWidth, height: SequenceStripView.contentHeight(content))
  }

  /// 2: the cell (or a group it is in) is selected, 1: some of its atoms are, 0: nothing of it is
  private func selectionState(of residue: SequenceStripResidue, in selection: Set<SKAtomTreeNode>) -> Int
  {
    if selection.isEmpty {return 0}
    var node: SKAtomTreeNode? = residue.node
    while let current: SKAtomTreeNode = node, current.parentNode != nil
    {
      if selection.contains(current) {return 2}
      node = current.parentNode
    }
    for leaf in residue.node.childNodes where selection.contains(leaf)
    {
      return 1
    }
    return 0
  }

  func firstSelectedResidueRect() -> NSRect?
  {
    for (index, residue) in residues.enumerated() where selectionState(of: residue, in: selectedNodes) > 0
    {
      return NSRect(x: cellX[index] - 3.0 * cellWidth, y: 0.0, width: 7.0 * cellWidth, height: SequenceStripView.contentHeight(content))
    }
    return nil
  }

  // MARK: Residue state
  // =====================================================================

  private func isGatedOff(_ residue: SequenceStripResidue) -> Bool
  {
    return !residue.node.areAllAncestorsVisible
  }

  private func isOn(_ lane: SequenceStripLane, _ residue: SequenceStripResidue) -> Bool
  {
    switch lane
    {
    case .ribbon:
      return residue.node.representedObject.isVisible
    case .atoms:
      if residue.node.isLeaf
      {
        return residue.node.representedObject.isVisible
      }
      return ProteinRibbonSegmentSupport.groupAtomsVisibilityState(residue.node) == true
    case .ribbonColor, .atomColor:
      return residueColor(lane, residue) != nil
    }
  }

  private func residueColor(_ lane: SequenceStripLane, _ residue: SequenceStripResidue) -> NSColor?
  {
    if lane == .ribbonColor
    {
      // the ribbon color of a residue is kept on its group node
      return residue.node.representedObject.colorOverride
    }
    if residue.node.isLeaf
    {
      return residue.node.representedObject.colorOverride
    }
    for leaf in residue.node.childNodes
    {
      if let color: NSColor = leaf.representedObject.colorOverride
      {
        return color
      }
    }
    return nil
  }

  // MARK: Drawing
  // =====================================================================

  override func draw(_ dirtyRect: NSRect)
  {
    guard !residues.isEmpty else {return}

    let firstIndex: Int = max(0, index(atX: dirtyRect.minX, clamped: true) - 1)
    let lastIndex: Int = min(residues.count - 1, index(atX: dirtyRect.maxX, clamped: true) + 1)
    guard firstIndex <= lastIndex else {return}

    let selection: Set<SKAtomTreeNode> = liveSelection ?? selectedNodes
    let letterFont: NSFont = NSFont.monospacedSystemFont(ofSize: 10.0, weight: .regular)
    let paragraphStyle: NSMutableParagraphStyle = NSMutableParagraphStyle()
    paragraphStyle.alignment = .center
    let structureY: CGFloat = SequenceStripView.structureRowY(for: content)
    let letterY: CGFloat = SequenceStripView.letterRowY(for: content)

    // clickable chain header badges
    if content == .polymer
    {
      for (headerIdx, header) in chainHeaders.enumerated() where header.rect.intersects(dirtyRect)
      {
        let label: String = header.chainLabel.isEmpty ? "•" : header.chainLabel
        let allSelected: Bool = !selection.isEmpty && (header.firstCellIndex...header.lastCellIndex).allSatisfy{selectionState(of: residues[$0], in: selection) == 2}
        let isHovered: Bool = (hoverChainHeaderIndex == headerIdx)
        let accent: NSColor = SequenceStripModel.chainAccentColor(at: header.chainIndex)
        let badgePath: NSBezierPath = NSBezierPath(roundedRect: header.rect, xRadius: 3.5, yRadius: 3.5)
        if allSelected
        {
          NSColor.selectedContentBackgroundColor.setFill()
          badgePath.fill()
        }
        else
        {
          accent.withAlphaComponent(isHovered ? 0.28 : 0.14).setFill()
          badgePath.fill()
          accent.withAlphaComponent(isHovered ? 0.75 : 0.35).setStroke()
          badgePath.lineWidth = 0.75
          badgePath.stroke()
        }
        let textColor: NSColor = allSelected ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 10.0), .foregroundColor: textColor, .paragraphStyle: paragraphStyle]
        NSString(string: label).draw(in: header.rect.offsetBy(dx: 0.0, dy: 1.0), withAttributes: attributes)
      }

      // residue number ruler (first residue of each chain + every 10th PDB residue number)
      let rulerFont: NSFont = NSFont.monospacedDigitSystemFont(ofSize: 7.5, weight: .regular)
      let rulerStyle: NSMutableParagraphStyle = NSMutableParagraphStyle()
      rulerStyle.alignment = .left
      let rulerAttrs: [NSAttributedString.Key: Any] = [.font: rulerFont, .foregroundColor: NSColor.tertiaryLabelColor, .paragraphStyle: rulerStyle]
      let tickColor: NSColor = NSColor.tertiaryLabelColor.withAlphaComponent(0.6)

      // Expand scan window slightly so labels starting just to the left of dirtyRect still draw cleanly
      let rulerFirst: Int = max(0, firstIndex - 4)
      let rulerLast: Int = min(residues.count - 1, lastIndex + 1)
      var lastLabelRightX: CGFloat = -1000.0
      for idx in rulerFirst...rulerLast
      {
        let r: SequenceStripResidue = residues[idx]
        guard let resNum: Int = r.residueSequenceNumber else {continue}
        let isChainStart: Bool = (idx == 0 || residues[idx - 1].chainIndex != r.chainIndex)
        let isTenTick: Bool = (resNum % 10 == 0)
        guard isChainStart || isTenTick else {continue}

        let x: CGFloat = cellX[idx]
        if isChainStart
        {
          lastLabelRightX = -1000.0
        }
        guard x >= lastLabelRightX + 4.0 else {continue}

        // If this is the chain start and a 10-multiple is within 2 residues, skip the start label so the 10-tick wins cleanly
        if isChainStart && !isTenTick
        {
          var nearbyTen: Bool = false
          for lookAhead in (idx + 1)..<min(residues.count, idx + 3)
          {
            if residues[lookAhead].chainIndex != r.chainIndex {break}
            if let nextNum: Int = residues[lookAhead].residueSequenceNumber, nextNum % 10 == 0
            {
              nearbyTen = true
              break
            }
          }
          if nearbyTen {continue}
        }

        let label: String = "\(resNum)"
        let size: NSSize = NSString(string: label).size(withAttributes: rulerAttrs)
        // Clip against the end of this chain so a label never runs into the next chain's header
        var chainEndX: CGFloat = x + size.width + 2.0
        if idx + 1 < residues.count
        {
          for k in idx..<min(residues.count, idx + 5)
          {
            if residues[k].chainIndex != r.chainIndex
            {
              chainEndX = cellX[k] - SequenceStripView.chainHeaderWidth
              break
            }
          }
        }
        if x + size.width <= chainEndX + 2.0
        {
          tickColor.setFill()
          NSRect(x: x + 0.5 * cellWidth - 0.5, y: SequenceStripView.numberRowY + SequenceStripView.numberRowHeight - 2.0, width: 1.0, height: 2.0).fill()
          NSString(string: label).draw(in: NSRect(x: x + 1.0, y: SequenceStripView.numberRowY - 0.5, width: ceil(size.width) + 2.0, height: SequenceStripView.numberRowHeight + 1.0), withAttributes: rulerAttrs)
          lastLabelRightX = x + ceil(size.width) + 2.0
        }
      }
    }

    // secondary structure (or the group of the atom list): one shape per run of cells of the same segment
    var runStart: Int = firstIndex
    while runStart > 0 && residues[runStart - 1].segmentIndex == residues[firstIndex].segmentIndex
    {
      runStart -= 1
    }
    while runStart <= lastIndex
    {
      var runEnd: Int = runStart
      while runEnd + 1 < residues.count && residues[runEnd + 1].segmentIndex == residues[runStart].segmentIndex
      {
        runEnd += 1
      }
      drawSecondaryStructure(residues[runStart].secondaryStructure, from: cellX[runStart], to: cellX[runEnd] + cellWidth)
      if residues[runStart].secondaryStructure == .group, let groupName: String = residues[runStart].node.parentNode?.displayName
      {
        // the name of the group, as far as it fits over its cells
        let nameRect: NSRect = NSRect(x: cellX[runStart] + 4.0, y: structureY - 1.0, width: cellX[runEnd] + cellWidth - cellX[runStart] - 8.0, height: SequenceStripView.structureRowHeight + 2.0)
        let nameStyle: NSMutableParagraphStyle = NSMutableParagraphStyle()
        nameStyle.lineBreakMode = .byTruncatingTail
        NSString(string: groupName).draw(in: nameRect, withAttributes: [.font: NSFont.systemFont(ofSize: 8.0), .foregroundColor: NSColor.labelColor, .paragraphStyle: nameStyle])
      }
      runStart = runEnd + 1
    }

    for index in firstIndex...lastIndex
    {
      let residue: SequenceStripResidue = residues[index]
      let x: CGFloat = cellX[index]
      let gatedOff: Bool = isGatedOff(residue)

      // sequence gap/break marker between non-contiguous PDB residue numbers
      if content == .polymer && residue.hasSequenceBreakBefore
      {
        let breakPath: NSBezierPath = NSBezierPath()
        breakPath.move(to: NSPoint(x: x - 0.5, y: structureY))
        breakPath.line(to: NSPoint(x: x - 0.5, y: letterY + SequenceStripView.letterRowHeight))
        breakPath.lineWidth = 1.0
        let pattern: [CGFloat] = [2.0, 1.5]
        breakPath.setLineDash(pattern, count: 2, phase: 0.0)
        NSColor.systemOrange.withAlphaComponent(0.75).setStroke()
        breakPath.stroke()
      }

      // letter, with the selection behind it
      let letterRect: NSRect = NSRect(x: x, y: letterY, width: cellWidth, height: SequenceStripView.letterRowHeight)
      let state: Int = selectionState(of: residue, in: selection)
      if state > 0
      {
        NSColor.selectedContentBackgroundColor.withAlphaComponent(state == 2 ? 1.0 : 0.35).setFill()
        letterRect.fill()
      }
      else if index == hoverIndex
      {
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        letterRect.fill()
      }
      let letterColor: NSColor = state == 2 ? NSColor.alternateSelectedControlTextColor : (gatedOff ? NSColor.tertiaryLabelColor : NSColor.labelColor)
      NSString(string: residue.letter).draw(in: letterRect.offsetBy(dx: 0.0, dy: 0.5), withAttributes: [.font: letterFont, .foregroundColor: letterColor, .paragraphStyle: paragraphStyle])

      // subtle golden S–S pip on disulfide-bonded cysteines
      if residue.disulfidePartner != nil
      {
        let pipColor: NSColor = (state == 2) ? NSColor.systemYellow : NSColor.systemYellow.blended(withFraction: 0.3, of: NSColor.systemOrange) ?? NSColor.systemYellow
        pipColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: x + cellWidth - 3.0, y: letterY + 1.0, width: 2.5, height: 2.5)).fill()
      }

      // lanes
      let alpha: CGFloat = gatedOff ? 0.25 : 1.0
      for lane in content.lanes where !lane.isColorLane
      {
        let laneRect: (y: CGFloat, height: CGFloat) = SequenceStripView.laneRect(lane, content: content)
        let cellRect: NSRect = NSRect(x: x, y: laneRect.y, width: cellWidth, height: laneRect.height)
        NSColor.labelColor.withAlphaComponent(0.08).setFill()
        cellRect.insetBy(dx: 0.0, dy: 2.5).fill()

        var isFilled: Bool = isOn(lane, residue)
        var isPartial: Bool = false
        if lane == .atoms && !isFilled && ProteinRibbonSegmentSupport.groupAtomsVisibilityState(residue.node) == nil
        {
          isFilled = true
          isPartial = true
        }
        if isFilled
        {
          let globalScale: CGFloat = (lane == .ribbon ? (drawsRibbonGlobally ? 1.0 : 0.35) : (drawsAtomsGlobally ? 1.0 : 0.35))
          (lane == .ribbon ? NSColor.systemTeal : NSColor.systemOrange).withAlphaComponent(alpha * globalScale).setFill()
          (isPartial ? cellRect.insetBy(dx: 0.0, dy: 2.0) : cellRect).fill()
        }
      }

      for lane in content.lanes where lane.isColorLane
      {
        let colorLane: (y: CGFloat, height: CGFloat) = SequenceStripView.laneRect(lane, content: content)
        let colorRect: NSRect = NSRect(x: x, y: colorLane.y, width: cellWidth, height: colorLane.height)
        if let color: NSColor = residueColor(lane, residue)
        {
          color.withAlphaComponent(alpha).setFill()
          colorRect.fill()
        }
        else
        {
          NSColor.labelColor.withAlphaComponent(0.08).setFill()
          colorRect.insetBy(dx: 0.0, dy: 2.0).fill()
        }
      }
    }
  }

  private func drawSecondaryStructure(_ secondaryStructure: SequenceStripSecondaryStructure, from x0: CGFloat, to x1: CGFloat)
  {
    let y: CGFloat = SequenceStripView.structureRowY(for: content)
    let height: CGFloat = SequenceStripView.structureRowHeight
    let middle: CGFloat = y + 0.5 * height

    switch secondaryStructure
    {
    case .helix:
      NSColor.systemRed.withAlphaComponent(0.8).setFill()
      NSBezierPath(roundedRect: NSRect(x: x0 + 1.0, y: y + 1.0, width: max(2.0, x1 - x0 - 2.0), height: height - 2.0), xRadius: 4.0, yRadius: 4.0).fill()
    case .sheet:
      let head: CGFloat = min(8.0, 0.5 * (x1 - x0))
      let arrow: NSBezierPath = NSBezierPath()
      arrow.move(to: NSPoint(x: x0 + 1.0, y: y + 3.0))
      arrow.line(to: NSPoint(x: x1 - head, y: y + 3.0))
      arrow.line(to: NSPoint(x: x1 - head, y: y))
      arrow.line(to: NSPoint(x: x1 - 1.0, y: middle))
      arrow.line(to: NSPoint(x: x1 - head, y: y + height))
      arrow.line(to: NSPoint(x: x1 - head, y: y + height - 3.0))
      arrow.line(to: NSPoint(x: x0 + 1.0, y: y + height - 3.0))
      arrow.close()
      NSColor.systemBlue.withAlphaComponent(0.8).setFill()
      arrow.fill()
    case .coil:
      NSColor.secondaryLabelColor.setFill()
      NSRect(x: x0, y: middle - 0.5, width: x1 - x0, height: 1.0).fill()
    case .nucleotide:
      NSColor.systemPurple.withAlphaComponent(0.7).setFill()
      NSRect(x: x0 + 1.0, y: middle - 1.5, width: max(2.0, x1 - x0 - 2.0), height: 3.0).fill()
    case .group:
      // a plate that carries the name of the group
      NSColor.labelColor.withAlphaComponent(0.12).setFill()
      NSBezierPath(roundedRect: NSRect(x: x0 + 1.0, y: y, width: max(2.0, x1 - x0 - 2.0), height: height), xRadius: 3.0, yRadius: 3.0).fill()
    case .none:
      break
    }
  }

  // MARK: Hit testing
  // =====================================================================

  private enum Row
  {
    case structure
    case letters
    case lane(SequenceStripLane)
  }

  private func row(atY y: CGFloat) -> Row
  {
    if y < SequenceStripView.letterRowY(for: content)
    {
      return .structure
    }
    if y < SequenceStripView.laneY(for: content) - 1.0
    {
      return .letters
    }
    // the lane whose band (up to the start of the next lane) contains y
    var hitLane: SequenceStripLane = content.lanes[0]
    for lane in content.lanes where y >= SequenceStripView.laneRect(lane, content: content).y - 0.5
    {
      hitLane = lane
    }
    return .lane(hitLane)
  }

  private func chainHeaderIndex(at point: NSPoint) -> Int?
  {
    guard content == .polymer else {return nil}
    for (idx, header) in chainHeaders.enumerated() where header.rect.contains(point)
    {
      return idx
    }
    return nil
  }

  /// The cell at x; 'clamped' returns the nearest cell when x is between chains or outside the sequence
  private func index(atX x: CGFloat, clamped: Bool) -> Int
  {
    guard !cellX.isEmpty else {return -1}

    // last cell starting at or before x
    var low: Int = 0
    var high: Int = cellX.count - 1
    while low < high
    {
      let middle: Int = (low + high + 1) / 2
      if cellX[middle] <= x
      {
        low = middle
      }
      else
      {
        high = middle - 1
      }
    }
    if clamped
    {
      return low
    }
    return (x >= cellX[low] && x < cellX[low] + cellWidth) ? low : -1
  }

  private func segmentRange(containing index: Int) -> ClosedRange<Int>
  {
    var first: Int = index
    var last: Int = index
    while first > 0 && residues[first - 1].segmentIndex == residues[index].segmentIndex {first -= 1}
    while last + 1 < residues.count && residues[last + 1].segmentIndex == residues[index].segmentIndex {last += 1}
    return first...last
  }

  private func chainRange(containing index: Int) -> ClosedRange<Int>
  {
    var first: Int = index
    var last: Int = index
    while first > 0 && residues[first - 1].chainIndex == residues[index].chainIndex {first -= 1}
    while last + 1 < residues.count && residues[last + 1].chainIndex == residues[index].chainIndex {last += 1}
    return first...last
  }

  // MARK: Mouse
  // =====================================================================

  override func mouseDown(with event: NSEvent)
  {
    guard isEnabled, !residues.isEmpty else {return}

    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let toggling: Bool = event.modifierFlags.contains(.command)
    let extending: Bool = event.modifierFlags.contains(.shift)

    // Click on a chain header badge selects the entire chain
    if let headerIdx: Int = chainHeaderIndex(at: point)
    {
      let header: ChainHeaderLayout = chainHeaders[headerIdx]
      let nodes: Set<SKAtomTreeNode> = Set(residues[header.firstCellIndex...header.lastCellIndex].map{$0.node})
      let base: Set<SKAtomTreeNode> = (toggling || extending) ? selectedNodes : []
      selectionAnchor = header.firstCellIndex
      delegate?.sequenceStrip(self, select: (toggling && nodes.isSubset(of: base)) ? base.subtracting(nodes) : base.union(nodes))
      return
    }

    let hitIndex: Int = index(atX: point.x, clamped: false)

    switch row(atY: point.y)
    {
    case .structure:
      guard hitIndex >= 0 else
      {
        beginSelection(anchor: nil, toggling: toggling)
        return
      }
      // atoms that are not in a group have no band to click on
      guard residues[hitIndex].secondaryStructure != .none else {return}
      let range: ClosedRange<Int> = segmentRange(containing: hitIndex)
      let nodes: Set<SKAtomTreeNode> = Set(residues[range].map{$0.node})
      let base: Set<SKAtomTreeNode> = (toggling || extending) ? selectedNodes : []
      selectionAnchor = range.lowerBound
      delegate?.sequenceStrip(self, select: (toggling && nodes.isSubset(of: base)) ? base.subtracting(nodes) : base.union(nodes))

    case .letters:
      guard hitIndex >= 0 else
      {
        beginSelection(anchor: nil, toggling: toggling)
        return
      }
      if extending, let anchor: Int = selectionAnchor
      {
        dragMode = .select(anchor: anchor, base: [], toggling: false)
      }
      else
      {
        selectionAnchor = hitIndex
        dragMode = .select(anchor: hitIndex, base: toggling ? selectedNodes : [], toggling: toggling)
      }
      updateSelectionDrag(to: hitIndex)

    case .lane(let lane):
      guard hitIndex >= 0 else {return}
      if lane.isColorLane
      {
        delegate?.sequenceStrip(self, pickColor: lane, for: colorTargets(at: hitIndex))
        return
      }
      // the first cell decides whether the drag switches on or off
      let on: Bool = !isOn(lane, residues[hitIndex])
      dragMode = .paint(lane: lane, anchor: hitIndex, on: on, original: residues.map{isOn(lane, $0)})
      updatePaintDrag(to: hitIndex)
    }
  }

  /// A click on a selected cell addresses the selected cells, otherwise only the clicked one
  private func colorTargets(at index: Int) -> [SKAtomTreeNode]
  {
    let nodes: [SKAtomTreeNode] = residues.filter{selectionState(of: $0, in: selectedNodes) == 2}.map{$0.node}
    return nodes.contains(residues[index].node) ? nodes : [residues[index].node]
  }

  private var menuTargets: [SKAtomTreeNode] = []
  private var menuSegmentNodes: [SKAtomTreeNode] = []
  private var menuChainNodes: [SKAtomTreeNode] = []
  private var menuScopeTitle: String = ""

  // right-click: set or remove the color of the cell under the pointer (or of the selection it is part of), plus protein actions
  override func menu(for event: NSEvent) -> NSMenu?
  {
    guard isEnabled else {return nil}
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)

    let headerIdx: Int? = chainHeaderIndex(at: point)
    let hitIndex: Int = (headerIdx == nil) ? index(atX: point.x, clamped: false) : -1

    menuSegmentNodes = []
    menuChainNodes = []
    menuScopeTitle = ""

    if let hIdx: Int = headerIdx
    {
      let header: ChainHeaderLayout = chainHeaders[hIdx]
      menuTargets = residues[header.firstCellIndex...header.lastCellIndex].map{$0.node}
      menuChainNodes = menuTargets
      menuScopeTitle = header.chainLabel.isEmpty ? NSLocalizedString("Chain", comment: "") : String(format: NSLocalizedString("Chain %@", comment: ""), header.chainLabel)
    }
    else if hitIndex >= 0
    {
      menuTargets = colorTargets(at: hitIndex)
      if content == .polymer
      {
        let segRange: ClosedRange<Int> = segmentRange(containing: hitIndex)
        menuSegmentNodes = residues[segRange].map{$0.node}
        let chRange: ClosedRange<Int> = chainRange(containing: hitIndex)
        menuChainNodes = residues[chRange].map{$0.node}
        menuScopeTitle = menuTargets.count > 1
          ? String(format: NSLocalizedString("Selection (%d)", comment: ""), menuTargets.count)
          : residues[hitIndex].name
      }
    }
    else
    {
      menuTargets = []
    }

    let targetSet: Set<SKAtomTreeNode> = Set(menuTargets)
    let targetResidues: [SequenceStripResidue] = residues.filter{targetSet.contains($0.node)}

    let menu: NSMenu = NSMenu()
    menu.autoenablesItems = false

    if content == .polymer
    {
      if hitIndex >= 0
      {
        let ssName: String
        switch residues[hitIndex].secondaryStructure
        {
        case .helix: ssName = NSLocalizedString("Alpha-helix", comment: "")
        case .sheet: ssName = NSLocalizedString("Beta-sheet", comment: "")
        case .coil: ssName = NSLocalizedString("Coil", comment: "")
        case .nucleotide: ssName = NSLocalizedString("Strand", comment: "")
        case .group, .none: ssName = NSLocalizedString("Segment", comment: "")
        }
        let selectSegItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Select %@ (%d)", comment: ""), ssName, menuSegmentNodes.count), action: #selector(selectSegmentFromMenu(_:)), keyEquivalent: "")
        selectSegItem.target = self
        menu.addItem(selectSegItem)
      }
      if !menuChainNodes.isEmpty
      {
        let label: String = (headerIdx.map{chainHeaders[$0].chainLabel} ?? (hitIndex >= 0 ? residues[hitIndex].chainLabel : ""))
        let chainTitle: String = label.isEmpty ? NSLocalizedString("Select Chain", comment: "") : String(format: NSLocalizedString("Select Chain %@", comment: ""), label)
        let selectChainItem: NSMenuItem = NSMenuItem(title: chainTitle, action: #selector(selectChainFromMenu(_:)), keyEquivalent: "")
        selectChainItem.target = self
        menu.addItem(selectChainItem)
      }

      if !menuTargets.isEmpty
      {
        if !menu.items.isEmpty {menu.addItem(NSMenuItem.separator())}

        let showSidechainsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show Sidechain Atoms", comment: ""), action: #selector(showSidechainsFromMenu(_:)), keyEquivalent: "")
        showSidechainsItem.target = self
        menu.addItem(showSidechainsItem)

        let showAtomsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Atoms", comment: ""), action: #selector(showTargetAtomsFromMenu(_:)), keyEquivalent: "")
        showAtomsItem.target = self
        menu.addItem(showAtomsItem)

        let hideAtomsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Hide Atoms", comment: ""), action: #selector(hideTargetAtomsFromMenu(_:)), keyEquivalent: "")
        hideAtomsItem.target = self
        menu.addItem(hideAtomsItem)

        menu.addItem(NSMenuItem.separator())

        let isolateItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Show Only %@", comment: ""), menuScopeTitle), action: #selector(isolateRibbonFromMenu(_:)), keyEquivalent: "")
        isolateItem.target = self
        menu.addItem(isolateItem)

        let showAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show Entire Protein", comment: ""), action: #selector(showAllRibbonFromMenu(_:)), keyEquivalent: "")
        showAllItem.target = self
        menu.addItem(showAllItem)

        menu.addItem(NSMenuItem.separator())
      }
    }

    let entries: [(title: String, lane: SequenceStripLane, isReset: Bool)] = [
      (NSLocalizedString("Set Ribbon Color…", comment: ""), .ribbonColor, false),
      (NSLocalizedString("Reset Ribbon Color", comment: ""), .ribbonColor, true),
      (NSLocalizedString("Set Atom Color…", comment: ""), .atomColor, false),
      (NSLocalizedString("Reset Atom Color", comment: ""), .atomColor, true)]
    for entry in entries where !menuTargets.isEmpty && content.lanes.contains(entry.lane)
    {
      if entry.lane == .atomColor && !entry.isReset && !menu.items.isEmpty
      {
        menu.addItem(NSMenuItem.separator())
      }
      let item: NSMenuItem = NSMenuItem(title: entry.title, action: entry.isReset ? #selector(resetColorFromMenu(_:)) : #selector(setColorFromMenu(_:)), keyEquivalent: "")
      item.target = self
      item.tag = entry.lane.rawValue
      item.isEnabled = !entry.isReset || targetResidues.contains(where: {residueColor(entry.lane, $0) != nil})
      menu.addItem(item)
    }

    if content == .polymer
    {
      if !menu.items.isEmpty {menu.addItem(NSMenuItem.separator())}
      let colorSchemeMenu: NSMenu = NSMenu()
      let byChainItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("By Chain", comment: ""), action: #selector(colorRibbonByChainFromMenu(_:)), keyEquivalent: "")
      byChainItem.target = self
      colorSchemeMenu.addItem(byChainItem)

      let rainbowItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Rainbow (N → C)", comment: ""), action: #selector(colorRibbonRainbowFromMenu(_:)), keyEquivalent: "")
      rainbowItem.target = self
      colorSchemeMenu.addItem(rainbowItem)

      let hydroItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("By Hydrophobicity", comment: ""), action: #selector(colorRibbonHydrophobicityFromMenu(_:)), keyEquivalent: "")
      hydroItem.target = self
      colorSchemeMenu.addItem(hydroItem)

      colorSchemeMenu.addItem(NSMenuItem.separator())
      let resetAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset All Ribbon Colors", comment: ""), action: #selector(resetAllRibbonColorsFromMenu(_:)), keyEquivalent: "")
      resetAllItem.target = self
      colorSchemeMenu.addItem(resetAllItem)

      let schemeParent: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color Ribbon", comment: ""), action: nil, keyEquivalent: "")
      schemeParent.submenu = colorSchemeMenu
      menu.addItem(schemeParent)
    }

    // sort the atoms (again) into the building blocks of the material, after edits or for an older document
    if content == .atoms && delegate?.sequenceStripCanAssignBuildingBlocks(self) == true
    {
      if !menu.items.isEmpty
      {
        menu.addItem(NSMenuItem.separator())
      }
      let item: NSMenuItem = NSMenuItem(title: NSLocalizedString("Assign Building Blocks", comment: ""), action: #selector(assignBuildingBlocksFromMenu(_:)), keyEquivalent: "")
      item.target = self
      menu.addItem(item)
    }
    return menu.items.isEmpty ? nil : menu
  }

  @objc private func selectSegmentFromMenu(_ sender: NSMenuItem)
  {
    guard !menuSegmentNodes.isEmpty else {return}
    delegate?.sequenceStrip(self, select: Set(menuSegmentNodes))
  }

  @objc private func selectChainFromMenu(_ sender: NSMenuItem)
  {
    guard !menuChainNodes.isEmpty else {return}
    delegate?.sequenceStrip(self, select: Set(menuChainNodes))
  }

  @objc private func showSidechainsFromMenu(_ sender: NSMenuItem)
  {
    guard !menuTargets.isEmpty else {return}
    delegate?.sequenceStrip(self, showSidechainsFor: menuTargets)
  }

  @objc private func showTargetAtomsFromMenu(_ sender: NSMenuItem)
  {
    guard !menuTargets.isEmpty else {return}
    delegate?.sequenceStrip(self, setAtomsVisible: true, for: menuTargets)
  }

  @objc private func hideTargetAtomsFromMenu(_ sender: NSMenuItem)
  {
    guard !menuTargets.isEmpty else {return}
    delegate?.sequenceStrip(self, setAtomsVisible: false, for: menuTargets)
  }

  @objc private func isolateRibbonFromMenu(_ sender: NSMenuItem)
  {
    guard !menuTargets.isEmpty else {return}
    delegate?.sequenceStrip(self, isolateRibbon: Set(menuTargets), actionTitle: String(format: NSLocalizedString("Show Only %@", comment: ""), menuScopeTitle))
  }

  @objc private func showAllRibbonFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripShowAllRibbon(self)
  }

  @objc private func colorRibbonByChainFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStrip(self, applyRibbonColorScheme: .byChain, to: menuTargets)
  }

  @objc private func colorRibbonRainbowFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStrip(self, applyRibbonColorScheme: .rainbow, to: menuTargets)
  }

  @objc private func colorRibbonHydrophobicityFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStrip(self, applyRibbonColorScheme: .hydrophobicity, to: menuTargets)
  }

  @objc private func resetAllRibbonColorsFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripResetAllRibbonColors(self)
  }

  @objc private func assignBuildingBlocksFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripAssignBuildingBlocks(self)
  }

  @objc private func setColorFromMenu(_ sender: NSMenuItem)
  {
    guard let lane: SequenceStripLane = SequenceStripLane(rawValue: sender.tag) else {return}
    delegate?.sequenceStrip(self, pickColor: lane, for: menuTargets)
  }

  @objc private func resetColorFromMenu(_ sender: NSMenuItem)
  {
    guard let lane: SequenceStripLane = SequenceStripLane(rawValue: sender.tag) else {return}
    delegate?.sequenceStrip(self, resetColor: lane, for: menuTargets)
  }

  private func beginSelection(anchor: Int?, toggling: Bool)
  {
    // a click beside the sequence clears the selection
    if !toggling && !selectedNodes.isEmpty
    {
      selectionAnchor = nil
      delegate?.sequenceStrip(self, select: [])
    }
  }

  override func mouseDragged(with event: NSEvent)
  {
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let hitIndex: Int = index(atX: point.x, clamped: true)
    guard hitIndex >= 0 else {return}

    switch dragMode
    {
    case .none:
      return
    case .select:
      updateSelectionDrag(to: hitIndex)
    case .paint:
      updatePaintDrag(to: hitIndex)
    }
    self.autoscroll(with: event)
  }

  override func mouseUp(with event: NSEvent)
  {
    switch dragMode
    {
    case .none:
      break
    case .select:
      let selection: Set<SKAtomTreeNode> = liveSelection ?? selectedNodes
      dragMode = .none
      liveSelection = nil
      if selection != selectedNodes
      {
        delegate?.sequenceStrip(self, select: selection)
      }
      self.needsDisplay = true
    case .paint:
      dragMode = .none
      delegate?.sequenceStripDidEndPainting(self)
    }
  }

  private func updateSelectionDrag(to index: Int)
  {
    guard case .select(let anchor, let base, let toggling) = dragMode else {return}
    let nodes: Set<SKAtomTreeNode> = Set(residues[min(anchor, index)...max(anchor, index)].map{$0.node})
    if toggling && anchor == index && base.contains(residues[index].node)
    {
      liveSelection = base.subtracting(nodes)
    }
    else
    {
      liveSelection = base.union(nodes)
    }
    self.needsDisplay = true
  }

  private func updatePaintDrag(to index: Int)
  {
    guard case .paint(let lane, let anchor, let on, let original) = dragMode else {return}
    let range: ClosedRange<Int> = min(anchor, index)...max(anchor, index)

    // cells the drag moved away from again get their state back
    var switchOn: [SKAtomTreeNode] = []
    var switchOff: [SKAtomTreeNode] = []
    for (residueIndex, residue) in residues.enumerated()
    {
      let wanted: Bool = range.contains(residueIndex) ? on : original[residueIndex]
      if isOn(lane, residue) != wanted
      {
        if wanted
        {
          switchOn.append(residue.node)
        }
        else
        {
          switchOff.append(residue.node)
        }
      }
    }
    if !switchOn.isEmpty
    {
      delegate?.sequenceStrip(self, paint: lane, nodes: switchOn, on: true)
    }
    if !switchOff.isEmpty
    {
      delegate?.sequenceStrip(self, paint: lane, nodes: switchOff, on: false)
    }
    self.needsDisplay = true
  }

  // MARK: Hover
  // =====================================================================

  override func updateTrackingAreas()
  {
    super.updateTrackingAreas()
    if let hoverTrackingArea: NSTrackingArea = hoverTrackingArea
    {
      self.removeTrackingArea(hoverTrackingArea)
    }
    let trackingArea: NSTrackingArea = NSTrackingArea(rect: NSRect.zero, options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self, userInfo: nil)
    self.addTrackingArea(trackingArea)
    hoverTrackingArea = trackingArea
  }

  override func mouseMoved(with event: NSEvent)
  {
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    if let headerIdx: Int = chainHeaderIndex(at: point)
    {
      setHover(cellIndex: nil, chainHeaderIndex: headerIdx)
      return
    }
    let idx: Int = index(atX: point.x, clamped: false)
    setHover(cellIndex: idx >= 0 ? idx : nil, chainHeaderIndex: nil)
  }

  override func mouseExited(with event: NSEvent)
  {
    setHover(cellIndex: nil, chainHeaderIndex: nil)
  }

  private func setHover(cellIndex newCellIndex: Int?, chainHeaderIndex newHeaderIndex: Int?)
  {
    guard newCellIndex != hoverIndex || newHeaderIndex != hoverChainHeaderIndex else {return}
    hoverIndex = newCellIndex
    hoverChainHeaderIndex = newHeaderIndex
    if let hIdx: Int = newHeaderIndex, hIdx < chainHeaders.count
    {
      let header: ChainHeaderLayout = chainHeaders[hIdx]
      let count: Int = header.lastCellIndex - header.firstCellIndex + 1
      let title: String = header.chainLabel.isEmpty ? NSLocalizedString("Chain", comment: "") : String(format: NSLocalizedString("Chain %@", comment: ""), header.chainLabel)
      delegate?.sequenceStrip(self, hoverText: String(format: NSLocalizedString("%@ · %d res", comment: ""), title, count))
    }
    else
    {
      delegate?.sequenceStrip(self, hover: newCellIndex.map{residues[$0]})
    }
    self.needsDisplay = true
  }
}

/// The scroll bar stays visible whenever the sequence is wider than the strip (it is hidden only when everything fits),
/// also when the system preference is to show scroll bars only while scrolling.
final class SequenceStripScrollView: NSScrollView
{
  override var scrollerStyle: NSScroller.Style
  {
    get {return .legacy}
    set {super.scrollerStyle = .legacy}
  }
}

/// Kind of 3D polyhedra shown in the top row of the strip (zeolite/ZIF natural tiling cages or perovskite octahedra).
enum SequenceStripPolyhedraMode: Equatable
{
  case zeoliteTiles
  case zifTiles
  case perovskiteOctahedra

  var rowTitle: String
  {
    switch self
    {
    case .zeoliteTiles, .zifTiles:
      return NSLocalizedString("Tiles", comment: "")
    case .perovskiteOctahedra:
      return NSLocalizedString("Octahedra", comment: "")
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

  init(structureID: ObjectIdentifier, mode: SequenceStripPolyhedraMode, atomCount: Int, bondCount: Int, cellVolume: Double, isComputing: Bool)
  {
    self.structureID = structureID
    self.mode = mode
    self.atomCount = atomCount
    self.bondCount = bondCount
    self.cellVolume = cellVolume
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
      && abs(self.cellVolume - structure.cell.volume) < 1e-4
  }
}

protocol SequenceStripTilesViewDelegate: AnyObject
{
  func sequenceStripTiles(_ view: SequenceStripTilesView, select nodes: Set<SKAtomTreeNode>)
  func sequenceStripTiles(_ view: SequenceStripTilesView, isolate nodes: Set<SKAtomTreeNode>, actionTitle: String)
  func sequenceStripTilesShowAllAtoms(_ view: SequenceStripTilesView)
  func sequenceStripTiles(_ view: SequenceStripTilesView, pickColorFor nodes: [SKAtomTreeNode])
  func sequenceStripTiles(_ view: SequenceStripTilesView, resetColorFor nodes: [SKAtomTreeNode])
  func sequenceStripTiles(_ view: SequenceStripTilesView, hover text: String)
  func sequenceStripTilesToggleAllPolyhedra(_ view: SequenceStripTilesView)
  func sequenceStripTiles(_ view: SequenceStripTilesView, togglePolyhedronForType typeIndex: Int)
  func sequenceStripTiles(_ view: SequenceStripTilesView, isolatePolyhedronForType typeIndex: Int)
  func sequenceStripTiles(_ view: SequenceStripTilesView, pickPolyhedronColorForType typeIndex: Int)
  func sequenceStripTiles(_ view: SequenceStripTilesView, resetPolyhedronColorForType typeIndex: Int)
  func sequenceStripTiles(_ view: SequenceStripTilesView, setPolyhedraOpacity opacity: Double)
  func sequenceStripTilesTogglePolyhedraClipToUnitCell(_ view: SequenceStripTilesView)
  func sequenceStripTilesPolyhedraState(_ view: SequenceStripTilesView) -> (isDrawing: Bool, opacity: Double, clipToUnitCell: Bool)
}

/// Horizontal row of clickable cage/tile pills for zeolite natural tilings.
final class SequenceStripTilesView: NSView
{
  static let rowHeight: CGFloat = 20.0
  private static let pillHeight: CGFloat = 16.0
  private static let pillY: CGFloat = 2.0
  private static let pillSpacing: CGFloat = 4.0
  private static let pillLeadingPadding: CGFloat = 5.0
  private static let pillTrailingPadding: CGFloat = 6.0
  private static let swatchDiameter: CGFloat = 7.0
  private static let swatchTextGap: CGFloat = 4.0
  private static let swatchHitWidth: CGFloat = pillLeadingPadding + swatchDiameter + swatchTextGap

  weak var delegate: SequenceStripTilesViewDelegate?
  var isEnabled: Bool = true

  private var items: [SequenceStripTileItem] = []
  private var pillRects: [NSRect] = []
  private var selectedNodes: Set<SKAtomTreeNode> = []
  private var tilingSignature: String = ""
  private var polyhedraMode: SequenceStripPolyhedraMode = .zeoliteTiles
  private var hoverIndex: Int? = nil
  private var hoverOnSwatch: Bool = false
  private var trackingArea: NSTrackingArea? = nil

  override var isFlipped: Bool {return true}
  override var acceptsFirstResponder: Bool {return false}
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {return true}

  func setItems(_ newItems: [SequenceStripTileItem], signature: String, mode: SequenceStripPolyhedraMode = .zeoliteTiles, selectedNodes newSelection: Set<SKAtomTreeNode>)
  {
    items = newItems
    tilingSignature = signature
    polyhedraMode = mode
    selectedNodes = newSelection
    pillRects = []
    pillRects.reserveCapacity(items.count)

    let font: NSFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
    let attributes: [NSAttributedString.Key: Any] = [.font: font]
    var x: CGFloat = 4.0
    for item in items
    {
      let textSize: NSSize = NSString(string: item.title).size(withAttributes: attributes)
      let width: CGFloat = SequenceStripTilesView.swatchHitWidth + ceil(textSize.width) + SequenceStripTilesView.pillTrailingPadding
      pillRects.append(NSRect(x: x, y: SequenceStripTilesView.pillY, width: width, height: SequenceStripTilesView.pillHeight))
      x += width + SequenceStripTilesView.pillSpacing
    }
    if let h: Int = hoverIndex, h >= items.count
    {
      hoverIndex = nil
      hoverOnSwatch = false
    }
    self.setFrameSize(NSSize(width: max(x + 4.0, 20.0), height: SequenceStripTilesView.rowHeight))
    self.needsDisplay = true
  }

  func setSelectedNodes(_ newSelection: Set<SKAtomTreeNode>)
  {
    selectedNodes = newSelection
    self.needsDisplay = true
  }

  private func hitTest(at point: NSPoint) -> (index: Int, inSwatch: Bool)?
  {
    for (index, rect) in pillRects.enumerated() where rect.contains(point)
    {
      let inSwatch: Bool = point.x <= rect.minX + SequenceStripTilesView.swatchHitWidth
      return (index, inSwatch)
    }
    return nil
  }

  private func hitIndex(at point: NSPoint) -> Int?
  {
    return hitTest(at: point)?.index
  }

  /// 2: all atoms of this tile type are selected, 1: some are selected, 0: none are selected
  private func selectionState(of item: SequenceStripTileItem) -> Int
  {
    guard !selectedNodes.isEmpty, !item.nodes.isEmpty else {return 0}
    var selectedCount: Int = 0
    for node in item.nodes
    {
      var current: SKAtomTreeNode? = node
      var isSel: Bool = false
      while let c: SKAtomTreeNode = current, c.parentNode != nil
      {
        if selectedNodes.contains(c) {isSel = true; break}
        current = c.parentNode
      }
      if isSel {selectedCount += 1}
    }
    if selectedCount == 0 {return 0}
    return selectedCount == item.nodes.count ? 2 : 1
  }

  override func draw(_ dirtyRect: NSRect)
  {
    guard !items.isEmpty else {return}
    let font: NSFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
    let paragraphStyle: NSMutableParagraphStyle = NSMutableParagraphStyle()
    paragraphStyle.alignment = .left

    for (index, item) in items.enumerated()
    {
      let rect: NSRect = pillRects[index]
      guard rect.intersects(dirtyRect) else {continue}

      let state: Int = selectionState(of: item)
      let isHovered: Bool = (hoverIndex == index)
      let path: NSBezierPath = NSBezierPath(roundedRect: rect, xRadius: 4.0, yRadius: 4.0)

      if state == 2
      {
        NSColor.selectedContentBackgroundColor.setFill()
        path.fill()
      }
      else
      {
        let fillAlpha: CGFloat = state == 1 ? 0.30 : (item.isPolyhedronVisible ? 0.24 : (isHovered ? 0.22 : 0.12))
        item.accentColor.withAlphaComponent(fillAlpha).setFill()
        path.fill()

        let strokeAlpha: CGFloat = state == 1 ? 0.85 : (item.isPolyhedronVisible ? 0.80 : (isHovered ? 0.65 : 0.40))
        item.accentColor.withAlphaComponent(strokeAlpha).setStroke()
        path.lineWidth = (state == 1 || item.isPolyhedronVisible) ? 1.15 : 0.75
        path.stroke()
      }

      // Left-side 3D polyhedron visibility swatch: filled when this tile type's 3D polyhedron is shown, hollow when hidden.
      let d: CGFloat = SequenceStripTilesView.swatchDiameter
      let swatchRect: NSRect = NSRect(
        x: rect.minX + SequenceStripTilesView.pillLeadingPadding,
        y: rect.midY - 0.5 * d,
        width: d,
        height: d)
      let swatchPath: NSBezierPath = NSBezierPath(ovalIn: swatchRect)
      if item.isPolyhedronVisible
      {
        item.accentColor.setFill()
        swatchPath.fill()
        let ringColor: NSColor = (state == 2) ? NSColor.white.withAlphaComponent(0.9) : NSColor.labelColor.withAlphaComponent(0.35)
        ringColor.setStroke()
        swatchPath.lineWidth = 0.85
        swatchPath.stroke()
      }
      else
      {
        if isHovered && hoverOnSwatch
        {
          item.accentColor.withAlphaComponent(0.35).setFill()
          swatchPath.fill()
        }
        let ringColor: NSColor = (state == 2) ? NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.85) : item.accentColor.withAlphaComponent(0.85)
        ringColor.setStroke()
        swatchPath.lineWidth = 1.1
        swatchPath.stroke()
      }

      let textColor: NSColor = state == 2 ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor
      let textX: CGFloat = rect.minX + SequenceStripTilesView.swatchHitWidth
      let textRect: NSRect = NSRect(x: textX, y: rect.minY + 1.5, width: rect.maxX - textX - SequenceStripTilesView.pillTrailingPadding + 1.0, height: rect.height - 2.0)
      NSString(string: item.title).draw(in: textRect, withAttributes: [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraphStyle])
    }
  }

  override func mouseDown(with event: NSEvent)
  {
    guard isEnabled, !items.isEmpty else {return}
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let toggling: Bool = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.shift)

    guard let hit: (index: Int, inSwatch: Bool) = hitTest(at: point) else
    {
      if !toggling {delegate?.sequenceStripTiles(self, select: [])}
      return
    }
    let item: SequenceStripTileItem = items[hit.index]
    if hit.inSwatch
    {
      delegate?.sequenceStripTiles(self, togglePolyhedronForType: item.tileTypeIndex)
      return
    }
    if toggling
    {
      let next: Set<SKAtomTreeNode> = item.nodes.isSubset(of: selectedNodes) ? selectedNodes.subtracting(item.nodes) : selectedNodes.union(item.nodes)
      delegate?.sequenceStripTiles(self, select: next)
    }
    else
    {
      delegate?.sequenceStripTiles(self, select: item.nodes)
    }
  }

  private var menuItemTarget: SequenceStripTileItem? = nil

  override func menu(for event: NSEvent) -> NSMenu?
  {
    guard isEnabled, !items.isEmpty else {return nil}
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let hit: Int? = hitIndex(at: point)
    menuItemTarget = hit.map{items[$0]}

    let menu: NSMenu = NSMenu()
    menu.autoenablesItems = false

    let polyState: (isDrawing: Bool, opacity: Double, clipToUnitCell: Bool) = delegate?.sequenceStripTilesPolyhedraState(self) ?? (false, 0.35, false)

    let toggleAllTitle: String = polyState.isDrawing
      ? String(format: NSLocalizedString("Hide %@", comment: ""), polyhedraMode.plural3DTitle)
      : String(format: NSLocalizedString("Show %@", comment: ""), polyhedraMode.plural3DTitle)
    let toggleAllItem: NSMenuItem = NSMenuItem(title: toggleAllTitle, action: #selector(toggleAllPolyhedraFromMenu(_:)), keyEquivalent: "")
    toggleAllItem.target = self
    menu.addItem(toggleAllItem)

    if let item: SequenceStripTileItem = menuItemTarget
    {
      let toggleOneTitle: String = item.isPolyhedronVisible
        ? String(format: NSLocalizedString("Hide 3D %@", comment: ""), item.title)
        : String(format: NSLocalizedString("Show 3D %@", comment: ""), item.title)
      let toggleOneItem: NSMenuItem = NSMenuItem(title: toggleOneTitle, action: #selector(toggleSinglePolyhedronFromMenu(_:)), keyEquivalent: "")
      toggleOneItem.target = self
      menu.addItem(toggleOneItem)

      if items.count > 1
      {
        let isolatePolyItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Show Only 3D %@", comment: ""), item.title), action: #selector(isolateSinglePolyhedronFromMenu(_:)), keyEquivalent: "")
        isolatePolyItem.target = self
        menu.addItem(isolatePolyItem)
      }

      let polyColorItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Set %@…", comment: ""), polyhedraMode.colorItemLabel), action: #selector(setPolyhedronColorFromMenu(_:)), keyEquivalent: "")
      polyColorItem.target = self
      menu.addItem(polyColorItem)

      let resetPolyColorItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Reset %@", comment: ""), polyhedraMode.colorItemLabel), action: #selector(resetPolyhedronColorFromMenu(_:)), keyEquivalent: "")
      resetPolyColorItem.target = self
      menu.addItem(resetPolyColorItem)
    }

    let opacityMenu: NSMenu = NSMenu()
    let opacityPresets: [(String, Double)] = [("15%", 0.15), ("25%", 0.25), ("35%", 0.35), ("50%", 0.50), ("70%", 0.70)]
    for (label, value) in opacityPresets
    {
      let entry: NSMenuItem = NSMenuItem(title: label, action: #selector(setPolyhedraOpacityFromMenu(_:)), keyEquivalent: "")
      entry.target = self
      entry.representedObject = value
      entry.state = abs(polyState.opacity - value) < 0.03 ? .on : .off
      opacityMenu.addItem(entry)
    }
    let opacityParent: NSMenuItem = NSMenuItem(title: NSLocalizedString("Polyhedra Opacity", comment: ""), action: nil, keyEquivalent: "")
    opacityParent.submenu = opacityMenu
    menu.addItem(opacityParent)

    let clipItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Clip Polyhedra to Unit Cell", comment: ""), action: #selector(togglePolyhedraClipFromMenu(_:)), keyEquivalent: "")
    clipItem.target = self
    clipItem.state = polyState.clipToUnitCell ? .on : .off
    menu.addItem(clipItem)

    if let item: SequenceStripTileItem = menuItemTarget
    {
      menu.addItem(NSMenuItem.separator())

      let selectAllItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Select %@", comment: ""), item.title), action: #selector(selectTileTypeFromMenu(_:)), keyEquivalent: "")
      selectAllItem.target = self
      menu.addItem(selectAllItem)

      if item.hasDistinctInstances && item.instanceNodes.count > 1
      {
        let selectOneMenu: NSMenu = NSMenu()
        let isolateOneMenu: NSMenu = NSMenu()
        for (idx, _) in item.instanceNodes.enumerated()
        {
          let label: String = String(format: "%@ %d", polyhedraMode.singularName, idx + 1)
          let selEntry: NSMenuItem = NSMenuItem(title: label, action: #selector(selectSingleInstanceFromMenu(_:)), keyEquivalent: "")
          selEntry.target = self
          selEntry.tag = idx
          selectOneMenu.addItem(selEntry)

          let isoEntry: NSMenuItem = NSMenuItem(title: label, action: #selector(isolateSingleInstanceFromMenu(_:)), keyEquivalent: "")
          isoEntry.target = self
          isoEntry.tag = idx
          isolateOneMenu.addItem(isoEntry)
        }
        let selectOneParent: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Select Individual %@", comment: ""), polyhedraMode.singularName), action: nil, keyEquivalent: "")
        selectOneParent.submenu = selectOneMenu
        menu.addItem(selectOneParent)

        let isolateOneParent: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Show Only Individual %@", comment: ""), polyhedraMode.singularName), action: nil, keyEquivalent: "")
        isolateOneParent.submenu = isolateOneMenu
        menu.addItem(isolateOneParent)
      }

      menu.addItem(NSMenuItem.separator())

      let isolateTypeItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Show Only %@", comment: ""), item.title), action: #selector(isolateTileTypeFromMenu(_:)), keyEquivalent: "")
      isolateTypeItem.target = self
      menu.addItem(isolateTypeItem)

      let showAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Atoms", comment: ""), action: #selector(showAllAtomsFromMenu(_:)), keyEquivalent: "")
      showAllItem.target = self
      menu.addItem(showAllItem)

      menu.addItem(NSMenuItem.separator())

      let colorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Atom Color…", comment: ""), action: #selector(setTileColorFromMenu(_:)), keyEquivalent: "")
      colorItem.target = self
      menu.addItem(colorItem)

      let resetColorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset Atom Color", comment: ""), action: #selector(resetTileColorFromMenu(_:)), keyEquivalent: "")
      resetColorItem.target = self
      resetColorItem.isEnabled = item.nodes.contains(where: {$0.representedObject.colorOverride != nil})
      menu.addItem(resetColorItem)
    }

    if !tilingSignature.isEmpty
    {
      if !menu.items.isEmpty {menu.addItem(NSMenuItem.separator())}
      let copyItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Copy Tiling (%@)", comment: ""), tilingSignature), action: #selector(copyTilingSignatureFromMenu(_:)), keyEquivalent: "")
      copyItem.target = self
      menu.addItem(copyItem)
    }

    return menu.items.isEmpty ? nil : menu
  }

  @objc private func toggleAllPolyhedraFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripTilesToggleAllPolyhedra(self)
  }

  @objc private func toggleSinglePolyhedronFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, togglePolyhedronForType: item.tileTypeIndex)
  }

  @objc private func isolateSinglePolyhedronFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, isolatePolyhedronForType: item.tileTypeIndex)
  }

  @objc private func setPolyhedronColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, pickPolyhedronColorForType: item.tileTypeIndex)
  }

  @objc private func resetPolyhedronColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, resetPolyhedronColorForType: item.tileTypeIndex)
  }

  @objc private func setPolyhedraOpacityFromMenu(_ sender: NSMenuItem)
  {
    guard let opacity: Double = sender.representedObject as? Double else {return}
    delegate?.sequenceStripTiles(self, setPolyhedraOpacity: opacity)
  }

  @objc private func togglePolyhedraClipFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripTilesTogglePolyhedraClipToUnitCell(self)
  }

  @objc private func selectTileTypeFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, select: item.nodes)
  }

  @objc private func selectSingleInstanceFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget, sender.tag >= 0, sender.tag < item.instanceNodes.count else {return}
    delegate?.sequenceStripTiles(self, select: item.instanceNodes[sender.tag])
  }

  @objc private func isolateTileTypeFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, isolate: item.nodes, actionTitle: String(format: NSLocalizedString("Show Only %@", comment: ""), item.title))
  }

  @objc private func isolateSingleInstanceFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget, sender.tag >= 0, sender.tag < item.instanceNodes.count else {return}
    delegate?.sequenceStripTiles(self, isolate: item.instanceNodes[sender.tag], actionTitle: String(format: NSLocalizedString("Show Only %@", comment: ""), polyhedraMode.singularName))
  }

  @objc private func showAllAtomsFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripTilesShowAllAtoms(self)
  }

  @objc private func setTileColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, pickColorFor: Array(item.nodes))
  }

  @objc private func resetTileColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripTileItem = menuItemTarget else {return}
    delegate?.sequenceStripTiles(self, resetColorFor: Array(item.nodes))
  }

  @objc private func copyTilingSignatureFromMenu(_ sender: NSMenuItem)
  {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(tilingSignature, forType: .string)
  }

  // MARK: Hover
  // =====================================================================

  override func updateTrackingAreas()
  {
    super.updateTrackingAreas()
    if let existing: NSTrackingArea = trackingArea {self.removeTrackingArea(existing)}
    let area: NSTrackingArea = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
    self.addTrackingArea(area)
    trackingArea = area
  }

  override func mouseMoved(with event: NSEvent)
  {
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let hit: (index: Int, inSwatch: Bool)? = hitTest(at: point)
    setHover(hit?.index, onSwatch: hit?.inSwatch ?? false)
  }

  override func mouseExited(with event: NSEvent)
  {
    setHover(nil, onSwatch: false)
  }

  private func setHover(_ newIndex: Int?, onSwatch: Bool)
  {
    guard newIndex != hoverIndex || onSwatch != hoverOnSwatch else {return}
    hoverIndex = newIndex
    hoverOnSwatch = onSwatch
    self.needsDisplay = true
    let text: String
    if let idx: Int = newIndex
    {
      let item: SequenceStripTileItem = items[idx]
      if onSwatch
      {
        text = item.isPolyhedronVisible
          ? String(format: NSLocalizedString("Hide 3D %@ polyhedra", comment: ""), item.title)
          : String(format: NSLocalizedString("Show 3D %@ polyhedra", comment: ""), item.title)
      }
      else
      {
        text = item.detail
      }
    }
    else
    {
      text = ""
    }
    delegate?.sequenceStripTiles(self, hover: text)
  }
}

/// Kind of entity shown in the top pill bar for a protein or nucleic acid.
enum SequenceStripProteinPillKind: Equatable
{
  case chain(firstCellIndex: Int)
  case secondaryStructure(SequenceStripSecondaryStructure)
  case ligand
  case ion
  case water
}

/// One chain, secondary-structure class, ligand, ion group, or solvent pill shown in the top bar for proteins.
struct SequenceStripProteinPill
{
  let kind: SequenceStripProteinPillKind
  let title: String
  let detail: String
  let nodes: Set<SKAtomTreeNode>
  let accentColor: NSColor
  let isVisible: Bool
  let hasLeadingSeparator: Bool
}

protocol SequenceStripProteinBarViewDelegate: AnyObject
{
  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, select pill: SequenceStripProteinPill, toggling: Bool)
  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, toggleVisibility pill: SequenceStripProteinPill)
  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, isolate pill: SequenceStripProteinPill)
  func sequenceStripProteinBarShowAll(_ view: SequenceStripProteinBarView)
  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, showSidechainsFor pill: SequenceStripProteinPill)
  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, setAtomsVisible visible: Bool, for pill: SequenceStripProteinPill)
  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, selectPocketFor pill: SequenceStripProteinPill, cutoff: Double)
  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, showPocketSidechainsFor pill: SequenceStripProteinPill, cutoff: Double)
  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, isolateWithPocket pill: SequenceStripProteinPill, cutoff: Double)
  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, pickColor lane: SequenceStripLane, for pill: SequenceStripProteinPill)
  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, resetColor lane: SequenceStripLane, for pill: SequenceStripProteinPill)
  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, applyRibbonColorScheme scheme: SequenceStripRibbonColorScheme, to pill: SequenceStripProteinPill)
  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, hover text: String)
}

/// Horizontal row of clickable pills for protein chains, ligands, ions, and waters.
final class SequenceStripProteinBarView: NSView
{
  static let rowHeight: CGFloat = 20.0
  private static let pillHeight: CGFloat = 16.0
  private static let pillY: CGFloat = 2.0
  private static let pillSpacing: CGFloat = 4.0
  private static let separatorSpacing: CGFloat = 9.0
  private static let pillLeadingPadding: CGFloat = 5.0
  private static let pillTrailingPadding: CGFloat = 6.0
  private static let swatchDiameter: CGFloat = 7.0
  private static let swatchTextGap: CGFloat = 4.0
  private static let swatchHitWidth: CGFloat = pillLeadingPadding + swatchDiameter + swatchTextGap

  weak var delegate: SequenceStripProteinBarViewDelegate?
  var isEnabled: Bool = true

  private var items: [SequenceStripProteinPill] = []
  private var pillRects: [NSRect] = []
  private var separatorXs: [CGFloat] = []
  private var selectedNodes: Set<SKAtomTreeNode> = []
  private var hoverIndex: Int? = nil
  private var hoverOnSwatch: Bool = false
  private var trackingArea: NSTrackingArea? = nil

  override var isFlipped: Bool {return true}
  override var acceptsFirstResponder: Bool {return false}
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {return true}

  func setItems(_ newItems: [SequenceStripProteinPill], selectedNodes newSelection: Set<SKAtomTreeNode>)
  {
    items = newItems
    selectedNodes = newSelection
    pillRects = []
    pillRects.reserveCapacity(items.count)
    separatorXs = []

    let font: NSFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
    let attributes: [NSAttributedString.Key: Any] = [.font: font]
    var x: CGFloat = 4.0
    for (idx, item) in items.enumerated()
    {
      if idx > 0 && item.hasLeadingSeparator
      {
        separatorXs.append(x + 2.5)
        x += SequenceStripProteinBarView.separatorSpacing
      }
      let textSize: NSSize = NSString(string: item.title).size(withAttributes: attributes)
      let width: CGFloat = SequenceStripProteinBarView.swatchHitWidth + ceil(textSize.width) + SequenceStripProteinBarView.pillTrailingPadding
      pillRects.append(NSRect(x: x, y: SequenceStripProteinBarView.pillY, width: width, height: SequenceStripProteinBarView.pillHeight))
      x += width + SequenceStripProteinBarView.pillSpacing
    }
    if let h: Int = hoverIndex, h >= items.count
    {
      hoverIndex = nil
      hoverOnSwatch = false
    }
    self.setFrameSize(NSSize(width: max(x + 4.0, 20.0), height: SequenceStripProteinBarView.rowHeight))
    self.needsDisplay = true
  }

  func setSelectedNodes(_ newSelection: Set<SKAtomTreeNode>)
  {
    selectedNodes = newSelection
    self.needsDisplay = true
  }

  private func hitTest(at point: NSPoint) -> (index: Int, inSwatch: Bool)?
  {
    for (index, rect) in pillRects.enumerated() where rect.contains(point)
    {
      let inSwatch: Bool = point.x <= rect.minX + SequenceStripProteinBarView.swatchHitWidth
      return (index, inSwatch)
    }
    return nil
  }

  private func selectionState(of item: SequenceStripProteinPill) -> Int
  {
    guard !selectedNodes.isEmpty, !item.nodes.isEmpty else {return 0}
    var selectedCount: Int = 0
    for node in item.nodes
    {
      var current: SKAtomTreeNode? = node
      var isSel: Bool = false
      while let c: SKAtomTreeNode = current, c.parentNode != nil
      {
        if selectedNodes.contains(c) {isSel = true; break}
        current = c.parentNode
      }
      if !isSel && !node.childNodes.isEmpty && node.childNodes.contains(where: {selectedNodes.contains($0)})
      {
        return 1
      }
      if isSel {selectedCount += 1}
    }
    if selectedCount == 0 {return 0}
    return selectedCount == item.nodes.count ? 2 : 1
  }

  override func draw(_ dirtyRect: NSRect)
  {
    guard !items.isEmpty else {return}

    NSColor.separatorColor.withAlphaComponent(0.55).setFill()
    for sepX in separatorXs
    {
      NSRect(x: sepX, y: 4.0, width: 1.0, height: SequenceStripProteinBarView.rowHeight - 8.0).fill()
    }

    let font: NSFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
    let paragraphStyle: NSMutableParagraphStyle = NSMutableParagraphStyle()
    paragraphStyle.alignment = .left

    for (index, item) in items.enumerated()
    {
      let rect: NSRect = pillRects[index]
      guard rect.intersects(dirtyRect) else {continue}

      let state: Int = selectionState(of: item)
      let isHovered: Bool = (hoverIndex == index)
      let path: NSBezierPath = NSBezierPath(roundedRect: rect, xRadius: 4.0, yRadius: 4.0)

      if state == 2
      {
        NSColor.selectedContentBackgroundColor.setFill()
        path.fill()
      }
      else
      {
        let fillAlpha: CGFloat = state == 1 ? 0.30 : (item.isVisible ? 0.20 : (isHovered ? 0.18 : 0.08))
        item.accentColor.withAlphaComponent(fillAlpha).setFill()
        path.fill()

        let strokeAlpha: CGFloat = state == 1 ? 0.85 : (item.isVisible ? 0.72 : (isHovered ? 0.60 : 0.32))
        item.accentColor.withAlphaComponent(strokeAlpha).setStroke()
        path.lineWidth = (state == 1 || item.isVisible) ? 1.1 : 0.75
        path.stroke()
      }

      let d: CGFloat = SequenceStripProteinBarView.swatchDiameter
      let swatchRect: NSRect = NSRect(
        x: rect.minX + SequenceStripProteinBarView.pillLeadingPadding,
        y: rect.midY - 0.5 * d,
        width: d,
        height: d)
      let swatchPath: NSBezierPath = NSBezierPath(ovalIn: swatchRect)
      if item.isVisible
      {
        item.accentColor.setFill()
        swatchPath.fill()
        let ringColor: NSColor = (state == 2) ? NSColor.white.withAlphaComponent(0.9) : NSColor.labelColor.withAlphaComponent(0.35)
        ringColor.setStroke()
        swatchPath.lineWidth = 0.85
        swatchPath.stroke()
      }
      else
      {
        if isHovered && hoverOnSwatch
        {
          item.accentColor.withAlphaComponent(0.35).setFill()
          swatchPath.fill()
        }
        let ringColor: NSColor = (state == 2) ? NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.85) : item.accentColor.withAlphaComponent(0.85)
        ringColor.setStroke()
        swatchPath.lineWidth = 1.1
        swatchPath.stroke()
      }

      let textColor: NSColor = state == 2 ? NSColor.alternateSelectedControlTextColor : (item.isVisible ? NSColor.labelColor : NSColor.secondaryLabelColor)
      let textX: CGFloat = rect.minX + SequenceStripProteinBarView.swatchHitWidth
      let textRect: NSRect = NSRect(x: textX, y: rect.minY + 1.5, width: rect.maxX - textX - SequenceStripProteinBarView.pillTrailingPadding + 1.0, height: rect.height - 2.0)
      NSString(string: item.title).draw(in: textRect, withAttributes: [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraphStyle])
    }
  }

  override func mouseDown(with event: NSEvent)
  {
    guard isEnabled, !items.isEmpty else {return}
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let toggling: Bool = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.shift)

    guard let hit: (index: Int, inSwatch: Bool) = hitTest(at: point) else
    {
      return
    }
    let item: SequenceStripProteinPill = items[hit.index]
    if hit.inSwatch
    {
      delegate?.sequenceStripProteinBar(self, toggleVisibility: item)
      return
    }
    delegate?.sequenceStripProteinBar(self, select: item, toggling: toggling)
  }

  private var menuItemTarget: SequenceStripProteinPill? = nil

  override func menu(for event: NSEvent) -> NSMenu?
  {
    guard isEnabled, !items.isEmpty else {return nil}
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    guard let hit: (index: Int, inSwatch: Bool) = hitTest(at: point) else {return nil}
    let item: SequenceStripProteinPill = items[hit.index]
    menuItemTarget = item

    let menu: NSMenu = NSMenu()
    menu.autoenablesItems = false

    let selectItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Select %@", comment: ""), item.title), action: #selector(selectPillFromMenu(_:)), keyEquivalent: "")
    selectItem.target = self
    menu.addItem(selectItem)

    switch item.kind
    {
    case .chain, .secondaryStructure:
      let toggleTitle: String = item.isVisible
        ? String(format: NSLocalizedString("Hide %@ Ribbon", comment: ""), item.title)
        : String(format: NSLocalizedString("Show %@ Ribbon", comment: ""), item.title)
      let toggleItem: NSMenuItem = NSMenuItem(title: toggleTitle, action: #selector(toggleVisibilityFromMenu(_:)), keyEquivalent: "")
      toggleItem.target = self
      menu.addItem(toggleItem)

      let isolateItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Show Only %@", comment: ""), item.title), action: #selector(isolateFromMenu(_:)), keyEquivalent: "")
      isolateItem.target = self
      menu.addItem(isolateItem)

      let showAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show Entire Protein", comment: ""), action: #selector(showAllFromMenu(_:)), keyEquivalent: "")
      showAllItem.target = self
      menu.addItem(showAllItem)

      menu.addItem(NSMenuItem.separator())

      let sidechainsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show Sidechain Atoms", comment: ""), action: #selector(showSidechainsFromMenu(_:)), keyEquivalent: "")
      sidechainsItem.target = self
      menu.addItem(sidechainsItem)

      let showAtomsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Atoms", comment: ""), action: #selector(showAtomsFromMenu(_:)), keyEquivalent: "")
      showAtomsItem.target = self
      menu.addItem(showAtomsItem)

      let hideAtomsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Hide Atoms", comment: ""), action: #selector(hideAtomsFromMenu(_:)), keyEquivalent: "")
      hideAtomsItem.target = self
      menu.addItem(hideAtomsItem)

      menu.addItem(NSMenuItem.separator())

      let ribbonColorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Ribbon Color…", comment: ""), action: #selector(setRibbonColorFromMenu(_:)), keyEquivalent: "")
      ribbonColorItem.target = self
      menu.addItem(ribbonColorItem)

      let rainbowItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color Ribbon Rainbow (N → C)", comment: ""), action: #selector(colorRainbowFromMenu(_:)), keyEquivalent: "")
      rainbowItem.target = self
      menu.addItem(rainbowItem)

      let hydroItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color Ribbon by Hydrophobicity", comment: ""), action: #selector(colorHydrophobicityFromMenu(_:)), keyEquivalent: "")
      hydroItem.target = self
      menu.addItem(hydroItem)

      let resetRibbonItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset Ribbon Color", comment: ""), action: #selector(resetRibbonColorFromMenu(_:)), keyEquivalent: "")
      resetRibbonItem.target = self
      resetRibbonItem.isEnabled = item.nodes.contains(where: {$0.representedObject.colorOverride != nil})
      menu.addItem(resetRibbonItem)

    case .ligand, .ion:
      let cutoff: Double = (item.kind == .ion) ? 3.5 : 4.5
      let pocketNoun: String = (item.kind == .ion) ? NSLocalizedString("Coordination Shell (3.5 Å)", comment: "") : NSLocalizedString("Binding Pocket (4.5 Å)", comment: "")
      let pocketSideNoun: String = (item.kind == .ion) ? NSLocalizedString("Show Coordination Sidechains (3.5 Å)", comment: "") : NSLocalizedString("Show Pocket Sidechains (4.5 Å)", comment: "")

      let selectPocketItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Select %@", comment: ""), pocketNoun), action: #selector(selectPocketFromMenu(_:)), keyEquivalent: "")
      selectPocketItem.target = self
      selectPocketItem.representedObject = cutoff
      menu.addItem(selectPocketItem)

      let showPocketSideItem: NSMenuItem = NSMenuItem(title: pocketSideNoun, action: #selector(showPocketSidechainsFromMenu(_:)), keyEquivalent: "")
      showPocketSideItem.target = self
      showPocketSideItem.representedObject = cutoff
      menu.addItem(showPocketSideItem)

      let isolatePocketItem: NSMenuItem = NSMenuItem(title: String(format: NSLocalizedString("Focus on %@ & Pocket", comment: ""), item.title), action: #selector(isolateWithPocketFromMenu(_:)), keyEquivalent: "")
      isolatePocketItem.target = self
      isolatePocketItem.representedObject = cutoff
      menu.addItem(isolatePocketItem)

      menu.addItem(NSMenuItem.separator())

      let toggleTitle: String = item.isVisible
        ? String(format: NSLocalizedString("Hide %@ Atoms", comment: ""), item.title)
        : String(format: NSLocalizedString("Show %@ Atoms", comment: ""), item.title)
      let toggleItem: NSMenuItem = NSMenuItem(title: toggleTitle, action: #selector(toggleVisibilityFromMenu(_:)), keyEquivalent: "")
      toggleItem.target = self
      menu.addItem(toggleItem)

      let showAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show Entire Protein", comment: ""), action: #selector(showAllFromMenu(_:)), keyEquivalent: "")
      showAllItem.target = self
      menu.addItem(showAllItem)

      menu.addItem(NSMenuItem.separator())

      let colorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Atom Color…", comment: ""), action: #selector(setAtomColorFromMenu(_:)), keyEquivalent: "")
      colorItem.target = self
      menu.addItem(colorItem)

      let resetColorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset Atom Color", comment: ""), action: #selector(resetAtomColorFromMenu(_:)), keyEquivalent: "")
      resetColorItem.target = self
      resetColorItem.isEnabled = item.nodes.contains(where: {$0.descendantLeafNodes().contains(where: {$0.representedObject.colorOverride != nil})})
      menu.addItem(resetColorItem)

    case .water:
      let toggleTitle: String = item.isVisible
        ? NSLocalizedString("Hide Waters", comment: "")
        : NSLocalizedString("Show Waters", comment: "")
      let toggleItem: NSMenuItem = NSMenuItem(title: toggleTitle, action: #selector(toggleVisibilityFromMenu(_:)), keyEquivalent: "")
      toggleItem.target = self
      menu.addItem(toggleItem)

      menu.addItem(NSMenuItem.separator())

      let colorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Water Color…", comment: ""), action: #selector(setAtomColorFromMenu(_:)), keyEquivalent: "")
      colorItem.target = self
      menu.addItem(colorItem)

      let resetColorItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset Water Color", comment: ""), action: #selector(resetAtomColorFromMenu(_:)), keyEquivalent: "")
      resetColorItem.target = self
      resetColorItem.isEnabled = item.nodes.contains(where: {$0.descendantLeafNodes().contains(where: {$0.representedObject.colorOverride != nil})})
      menu.addItem(resetColorItem)
    }

    return menu
  }

  @objc private func selectPillFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget else {return}
    delegate?.sequenceStripProteinBar(self, select: item, toggling: false)
  }

  @objc private func toggleVisibilityFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget else {return}
    delegate?.sequenceStripProteinBar(self, toggleVisibility: item)
  }

  @objc private func isolateFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget else {return}
    delegate?.sequenceStripProteinBar(self, isolate: item)
  }

  @objc private func showAllFromMenu(_ sender: NSMenuItem)
  {
    delegate?.sequenceStripProteinBarShowAll(self)
  }

  @objc private func showSidechainsFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget else {return}
    delegate?.sequenceStripProteinBar(self, showSidechainsFor: item)
  }

  @objc private func showAtomsFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget else {return}
    delegate?.sequenceStripProteinBar(self, setAtomsVisible: true, for: item)
  }

  @objc private func hideAtomsFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget else {return}
    delegate?.sequenceStripProteinBar(self, setAtomsVisible: false, for: item)
  }

  @objc private func selectPocketFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget, let cutoff: Double = sender.representedObject as? Double else {return}
    delegate?.sequenceStripProteinBar(self, selectPocketFor: item, cutoff: cutoff)
  }

  @objc private func showPocketSidechainsFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget, let cutoff: Double = sender.representedObject as? Double else {return}
    delegate?.sequenceStripProteinBar(self, showPocketSidechainsFor: item, cutoff: cutoff)
  }

  @objc private func isolateWithPocketFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget, let cutoff: Double = sender.representedObject as? Double else {return}
    delegate?.sequenceStripProteinBar(self, isolateWithPocket: item, cutoff: cutoff)
  }

  @objc private func setRibbonColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget else {return}
    delegate?.sequenceStripProteinBar(self, pickColor: .ribbonColor, for: item)
  }

  @objc private func resetRibbonColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget else {return}
    delegate?.sequenceStripProteinBar(self, resetColor: .ribbonColor, for: item)
  }

  @objc private func colorRainbowFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget else {return}
    delegate?.sequenceStripProteinBar(self, applyRibbonColorScheme: .rainbow, to: item)
  }

  @objc private func colorHydrophobicityFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget else {return}
    delegate?.sequenceStripProteinBar(self, applyRibbonColorScheme: .hydrophobicity, to: item)
  }

  @objc private func setAtomColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget else {return}
    delegate?.sequenceStripProteinBar(self, pickColor: .atomColor, for: item)
  }

  @objc private func resetAtomColorFromMenu(_ sender: NSMenuItem)
  {
    guard let item: SequenceStripProteinPill = menuItemTarget else {return}
    delegate?.sequenceStripProteinBar(self, resetColor: .atomColor, for: item)
  }

  // MARK: Hover
  // =====================================================================

  override func updateTrackingAreas()
  {
    super.updateTrackingAreas()
    if let existing: NSTrackingArea = trackingArea {self.removeTrackingArea(existing)}
    let area: NSTrackingArea = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
    self.addTrackingArea(area)
    trackingArea = area
  }

  override func mouseMoved(with event: NSEvent)
  {
    let point: NSPoint = self.convert(event.locationInWindow, from: nil)
    let hit: (index: Int, inSwatch: Bool)? = hitTest(at: point)
    setHover(hit?.index, onSwatch: hit?.inSwatch ?? false)
  }

  override func mouseExited(with event: NSEvent)
  {
    setHover(nil, onSwatch: false)
  }

  private func setHover(_ newIndex: Int?, onSwatch: Bool)
  {
    guard newIndex != hoverIndex || onSwatch != hoverOnSwatch else {return}
    hoverIndex = newIndex
    hoverOnSwatch = onSwatch
    self.needsDisplay = true
    let text: String
    if let idx: Int = newIndex
    {
      let item: SequenceStripProteinPill = items[idx]
      if onSwatch
      {
        switch item.kind
        {
        case .chain, .secondaryStructure:
          text = item.isVisible
            ? String(format: NSLocalizedString("Hide %@ ribbon", comment: ""), item.title)
            : String(format: NSLocalizedString("Show %@ ribbon", comment: ""), item.title)
        case .ligand, .ion, .water:
          text = item.isVisible
            ? String(format: NSLocalizedString("Hide %@ atoms", comment: ""), item.title)
            : String(format: NSLocalizedString("Show %@ atoms", comment: ""), item.title)
        }
      }
      else
      {
        text = item.detail
      }
    }
    else
    {
      text = ""
    }
    delegate?.sequenceStripProteinBar(self, hover: text)
  }
}

protocol SequenceStripLaneLabelDelegate: AnyObject
{
  func sequenceStripPanelDidClickLaneLabel(_ lane: SequenceStripLane)
  func sequenceStripPanelMenuForLaneLabel(_ lane: SequenceStripLane) -> NSMenu?
}

/// Interactive lane label on the left of the sequence strip (left-click toggles all, right-click opens bulk actions).
final class SequenceStripLaneLabel: NSTextField
{
  let lane: SequenceStripLane
  weak var laneDelegate: SequenceStripLaneLabelDelegate?
  private var trackingArea: NSTrackingArea? = nil

  init(lane: SequenceStripLane, title: String)
  {
    self.lane = lane
    super.init(frame: .zero)
    self.stringValue = title
    self.isBezeled = false
    self.drawsBackground = false
    self.isEditable = false
    self.isSelectable = false
    self.font = NSFont.systemFont(ofSize: 9.0)
    self.textColor = NSColor.secondaryLabelColor
  }

  required init?(coder: NSCoder)
  {
    fatalError("init(coder:) has not been implemented")
  }

  override func updateTrackingAreas()
  {
    super.updateTrackingAreas()
    if let existing: NSTrackingArea = trackingArea {self.removeTrackingArea(existing)}
    if !lane.isColorLane
    {
      let area: NSTrackingArea = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
      self.addTrackingArea(area)
      trackingArea = area
    }
  }

  override func mouseEntered(with event: NSEvent)
  {
    if !lane.isColorLane {self.textColor = NSColor.labelColor}
  }

  override func mouseExited(with event: NSEvent)
  {
    if !lane.isColorLane {self.textColor = NSColor.secondaryLabelColor}
  }

  override func mouseDown(with event: NSEvent)
  {
    guard !lane.isColorLane else {super.mouseDown(with: event); return}
    laneDelegate?.sequenceStripPanelDidClickLaneLabel(lane)
  }

  override func menu(for event: NSEvent) -> NSMenu?
  {
    return laneDelegate?.sequenceStripPanelMenuForLaneLabel(lane)
  }
}

/// The strip with its lane labels, on a translucent background along the bottom of the 3D view.
final class SequenceStripPanel: NSVisualEffectView
{
  private static let topRowHeight: CGFloat = SequenceStripTilesView.rowHeight + 4.0

  // room for the strip, optional top pill row (zeolite/ZIF/perovskite tiles or protein chains/ligands), and horizontal scroll bar under it
  static func panelHeight(_ content: SequenceStripContent, hasTopRow: Bool = false) -> CGFloat
  {
    let topOffset: CGFloat = hasTopRow ? topRowHeight : 0.0
    return topOffset + SequenceStripView.contentHeight(content) + 6.0 + NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
  }
  private static let labelWidth: CGFloat = 108.0

  let stripView: SequenceStripView = SequenceStripView(frame: NSRect(x: 0, y: 0, width: 100, height: SequenceStripView.contentHeight(.polymer)))
  let tilesView: SequenceStripTilesView = SequenceStripTilesView(frame: NSRect(x: 0, y: 0, width: 100, height: SequenceStripTilesView.rowHeight))
  let proteinBarView: SequenceStripProteinBarView = SequenceStripProteinBarView(frame: NSRect(x: 0, y: 0, width: 100, height: SequenceStripProteinBarView.rowHeight))
  weak var laneLabelDelegate: SequenceStripLaneLabelDelegate?
  {
    didSet
    {
      for entry in laneLabels {entry.label.laneDelegate = laneLabelDelegate}
    }
  }
  private var currentContent: SequenceStripContent = .polymer
  private var hasTiles: Bool = false
  private var hasProteinBar: Bool = false
  private var heightConstraint: NSLayoutConstraint? = nil
  private var scrollViewTopConstraint: NSLayoutConstraint? = nil
  private var captionTopConstraint: NSLayoutConstraint? = nil
  private var hoverTopConstraint: NSLayoutConstraint? = nil
  private var laneLabels: [(lane: SequenceStripLane, label: SequenceStripLaneLabel, centerY: NSLayoutConstraint)] = []
  private let scrollView: NSScrollView = SequenceStripScrollView()
  private let tilesScrollView: NSScrollView = SequenceStripScrollView()
  private let proteinBarScrollView: NSScrollView = SequenceStripScrollView()
  private let tilesLabel: NSTextField = NSTextField(labelWithString: NSLocalizedString("Tiles", comment: ""))
  private let tiles3DButton: NSButton = NSButton(title: NSLocalizedString("3D", comment: ""), target: nil, action: nil)
  private let tilesDivider: NSView = NSView()
  private let hoverLabel: NSTextField = NSTextField(labelWithString: "")
  private let captionLabel: NSTextField = NSTextField(labelWithString: "")

  override var isFlipped: Bool {return true}

  override init(frame frameRect: NSRect)
  {
    super.init(frame: frameRect)

    self.material = .hudWindow
    self.blendingMode = .withinWindow
    self.state = .active
    self.wantsLayer = true
    self.layer?.cornerRadius = 8.0
    self.layer?.masksToBounds = true

    tilesScrollView.translatesAutoresizingMaskIntoConstraints = false
    tilesScrollView.drawsBackground = false
    tilesScrollView.hasHorizontalScroller = false
    tilesScrollView.hasVerticalScroller = false
    tilesScrollView.horizontalScrollElasticity = .allowed
    tilesScrollView.verticalScrollElasticity = .none
    tilesScrollView.documentView = tilesView
    tilesScrollView.isHidden = true
    self.addSubview(tilesScrollView)

    proteinBarScrollView.translatesAutoresizingMaskIntoConstraints = false
    proteinBarScrollView.drawsBackground = false
    proteinBarScrollView.hasHorizontalScroller = false
    proteinBarScrollView.hasVerticalScroller = false
    proteinBarScrollView.horizontalScrollElasticity = .allowed
    proteinBarScrollView.verticalScrollElasticity = .none
    proteinBarScrollView.documentView = proteinBarView
    proteinBarScrollView.isHidden = true
    self.addSubview(proteinBarScrollView)

    tilesLabel.translatesAutoresizingMaskIntoConstraints = false
    tilesLabel.font = NSFont.systemFont(ofSize: 9.0, weight: .medium)
    tilesLabel.textColor = NSColor.secondaryLabelColor
    tilesLabel.isHidden = true
    self.addSubview(tilesLabel)

    tiles3DButton.translatesAutoresizingMaskIntoConstraints = false
    tiles3DButton.isBordered = false
    tiles3DButton.wantsLayer = true
    tiles3DButton.layer?.cornerRadius = 3.5
    tiles3DButton.layer?.borderWidth = 0.75
    tiles3DButton.font = NSFont.systemFont(ofSize: 8.5, weight: .semibold)
    tiles3DButton.toolTip = NSLocalizedString("Toggle 3D translucent tile polyhedra", comment: "")
    tiles3DButton.target = self
    tiles3DButton.action = #selector(toggleAllTilePolyhedra(_:))
    tiles3DButton.isHidden = true
    self.addSubview(tiles3DButton)

    tilesDivider.translatesAutoresizingMaskIntoConstraints = false
    tilesDivider.wantsLayer = true
    tilesDivider.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor
    tilesDivider.isHidden = true
    self.addSubview(tilesDivider)

    scrollView.translatesAutoresizingMaskIntoConstraints = false
    scrollView.drawsBackground = false
    scrollView.hasHorizontalScroller = true
    scrollView.hasVerticalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.scrollerStyle = .legacy
    scrollView.horizontalScrollElasticity = .allowed
    scrollView.verticalScrollElasticity = .none
    scrollView.documentView = stripView
    self.addSubview(scrollView)

    hoverLabel.translatesAutoresizingMaskIntoConstraints = false
    hoverLabel.font = NSFont.systemFont(ofSize: 9.0)
    hoverLabel.textColor = NSColor.secondaryLabelColor
    hoverLabel.lineBreakMode = .byTruncatingTail
    self.addSubview(hoverLabel)

    // which structure the strip belongs to: the movie (and frame) that is selected
    captionLabel.translatesAutoresizingMaskIntoConstraints = false
    captionLabel.font = NSFont.boldSystemFont(ofSize: 9.0)
    captionLabel.textColor = NSColor.labelColor
    captionLabel.lineBreakMode = .byTruncatingMiddle
    self.addSubview(captionLabel)

    let scrollTop: NSLayoutConstraint = scrollView.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0)
    let hoverTop: NSLayoutConstraint = hoverLabel.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0 + SequenceStripView.letterRowY(for: .polymer) + 1.0)
    let captionTop: NSLayoutConstraint = captionLabel.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0 + SequenceStripView.structureRowY(for: .polymer) - 1.0)
    self.scrollViewTopConstraint = scrollTop
    self.hoverTopConstraint = hoverTop
    self.captionTopConstraint = captionTop

    var constraints: [NSLayoutConstraint] = [
      tilesScrollView.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: SequenceStripPanel.labelWidth),
      tilesScrollView.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -4.0),
      tilesScrollView.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0),
      tilesScrollView.heightAnchor.constraint(equalToConstant: SequenceStripTilesView.rowHeight),
      proteinBarScrollView.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: SequenceStripPanel.labelWidth),
      proteinBarScrollView.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -4.0),
      proteinBarScrollView.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.0),
      proteinBarScrollView.heightAnchor.constraint(equalToConstant: SequenceStripProteinBarView.rowHeight),
      tilesLabel.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 6.0),
      tilesLabel.centerYAnchor.constraint(equalTo: tilesScrollView.centerYAnchor),
      tiles3DButton.trailingAnchor.constraint(equalTo: self.leadingAnchor, constant: SequenceStripPanel.labelWidth - 4.0),
      tiles3DButton.centerYAnchor.constraint(equalTo: tilesScrollView.centerYAnchor),
      tiles3DButton.widthAnchor.constraint(equalToConstant: 24.0),
      tiles3DButton.heightAnchor.constraint(equalToConstant: 14.0),
      tilesDivider.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 6.0),
      tilesDivider.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -6.0),
      tilesDivider.topAnchor.constraint(equalTo: self.topAnchor, constant: SequenceStripPanel.topRowHeight - 1.0),
      tilesDivider.heightAnchor.constraint(equalToConstant: 0.5),
      scrollView.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: SequenceStripPanel.labelWidth),
      scrollView.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -4.0),
      scrollTop,
      scrollView.bottomAnchor.constraint(equalTo: self.bottomAnchor, constant: -2.0),
      hoverLabel.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 6.0),
      hoverLabel.widthAnchor.constraint(equalToConstant: SequenceStripPanel.labelWidth - 8.0),
      hoverTop,
      captionLabel.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 6.0),
      captionLabel.widthAnchor.constraint(equalToConstant: SequenceStripPanel.labelWidth - 8.0),
      captionTop]

    let laneTitles: [(SequenceStripLane, String)] = [(.ribbon, NSLocalizedString("Ribbon", comment: "")), (.ribbonColor, NSLocalizedString("Color", comment: "")),
                                                     (.atoms, NSLocalizedString("Atoms", comment: "")), (.atomColor, NSLocalizedString("Color", comment: ""))]
    for (lane, title) in laneTitles
    {
      let label: SequenceStripLaneLabel = SequenceStripLaneLabel(lane: lane, title: title)
      label.translatesAutoresizingMaskIntoConstraints = false
      self.addSubview(label)
      let laneRect: (y: CGFloat, height: CGFloat) = SequenceStripView.laneRect(lane, content: .polymer)
      // one label per lane; the color lanes are indented under the lane they belong to
      label.toolTip = lane.isColorLane
        ? NSLocalizedString("Click to set a color, right-click to reset it", comment: "")
        : NSLocalizedString("Click label to toggle all, right-click for options; drag cells to paint", comment: "")
      constraints.append(label.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: lane.isColorLane ? 14.0 : 6.0))
      let centerY: NSLayoutConstraint = label.centerYAnchor.constraint(equalTo: self.topAnchor, constant: 2.0 + laneRect.y + 0.5 * laneRect.height)
      constraints.append(centerY)
      laneLabels.append((lane, label, centerY))
    }
    let heightConstraint: NSLayoutConstraint = self.heightAnchor.constraint(equalToConstant: SequenceStripPanel.panelHeight(.polymer))
    constraints.append(heightConstraint)
    self.heightConstraint = heightConstraint
    NSLayoutConstraint.activate(constraints)
  }

  /// The panel is as high as the lanes of its content (plus optional top pill row) need, and labels those lanes
  func setContent(_ content: SequenceStripContent)
  {
    currentContent = content
    updateLayout()
  }

  func setTiles(_ items: [SequenceStripTileItem], signature: String, transitivity: SIMD4<Int>?, selectedNodes: Set<SKAtomTreeNode>, mode: SequenceStripPolyhedraMode = .zeoliteTiles, shows3DPolyhedra: Bool = false)
  {
    hasTiles = !items.isEmpty
    if hasTiles
    {
      hasProteinBar = false
      proteinBarScrollView.isHidden = true
      proteinBarView.setItems([], selectedNodes: [])
    }
    tilesScrollView.isHidden = !hasTiles
    if !hasProteinBar
    {
      tilesLabel.isHidden = !hasTiles
      tilesDivider.isHidden = !hasTiles
    }
    tiles3DButton.isHidden = !hasTiles
    if hasTiles
    {
      tilesLabel.stringValue = mode.rowTitle
      tiles3DButton.toolTip = String(format: NSLocalizedString("Toggle %@", comment: ""), mode.plural3DTitle)
      updateTiles3DButtonAppearance(active: shows3DPolyhedra)
      if let t: SIMD4<Int> = transitivity, !signature.isEmpty
      {
        tilesLabel.toolTip = "\(signature)  [\(t.x) \(t.y) \(t.z) \(t.w)]"
      }
      else
      {
        tilesLabel.toolTip = signature.isEmpty ? nil : signature
      }
    }
    tilesView.setItems(items, signature: signature, mode: mode, selectedNodes: selectedNodes)
    updateLayout()
  }

  func setProteinPills(_ items: [SequenceStripProteinPill], rowTitle: String, toolTip: String?, selectedNodes: Set<SKAtomTreeNode>)
  {
    hasProteinBar = !items.isEmpty
    if hasProteinBar
    {
      hasTiles = false
      tilesScrollView.isHidden = true
      tiles3DButton.isHidden = true
      tilesView.setItems([], signature: "", selectedNodes: [])
    }
    proteinBarScrollView.isHidden = !hasProteinBar
    if !hasTiles
    {
      tilesLabel.isHidden = !hasProteinBar
      tilesDivider.isHidden = !hasProteinBar
    }
    if hasProteinBar
    {
      tilesLabel.stringValue = rowTitle
      tilesLabel.toolTip = toolTip
    }
    proteinBarView.setItems(items, selectedNodes: selectedNodes)
    updateLayout()
  }

  private func updateTiles3DButtonAppearance(active: Bool)
  {
    let accent: NSColor = NSColor.controlAccentColor
    let font: NSFont = NSFont.systemFont(ofSize: 8.5, weight: .semibold)
    let paragraphStyle: NSMutableParagraphStyle = NSMutableParagraphStyle()
    paragraphStyle.alignment = .center
    let textColor: NSColor
    if active
    {
      tiles3DButton.layer?.backgroundColor = accent.withAlphaComponent(0.85).cgColor
      tiles3DButton.layer?.borderColor = accent.cgColor
      textColor = NSColor.white
    }
    else
    {
      tiles3DButton.layer?.backgroundColor = NSColor.clear.cgColor
      tiles3DButton.layer?.borderColor = NSColor.secondaryLabelColor.withAlphaComponent(0.45).cgColor
      textColor = NSColor.secondaryLabelColor
    }
    tiles3DButton.attributedTitle = NSAttributedString(
      string: NSLocalizedString("3D", comment: ""),
      attributes: [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraphStyle])
  }

  @objc private func toggleAllTilePolyhedra(_ sender: Any?)
  {
    guard tilesView.isEnabled else {return}
    tilesView.delegate?.sequenceStripTilesToggleAllPolyhedra(tilesView)
  }

  private func updateLayout()
  {
    let hasTopRow: Bool = hasTiles || hasProteinBar
    let topOffset: CGFloat = hasTopRow ? SequenceStripPanel.topRowHeight : 0.0
    heightConstraint?.constant = SequenceStripPanel.panelHeight(currentContent, hasTopRow: hasTopRow)
    scrollViewTopConstraint?.constant = 2.0 + topOffset
    captionTopConstraint?.constant = 2.0 + topOffset + (currentContent == .polymer ? SequenceStripView.numberRowY - 1.0 : SequenceStripView.structureRowY(for: currentContent) - 1.0)
    hoverTopConstraint?.constant = 2.0 + topOffset + SequenceStripView.letterRowY(for: currentContent) + 1.0
    for laneLabel in laneLabels
    {
      let laneRect: (y: CGFloat, height: CGFloat) = SequenceStripView.laneRect(laneLabel.lane, content: currentContent)
      laneLabel.label.isHidden = !currentContent.lanes.contains(laneLabel.lane)
      laneLabel.centerY.constant = 2.0 + topOffset + laneRect.y + 0.5 * laneRect.height
    }
  }

  required init?(coder: NSCoder)
  {
    fatalError("init(coder:) has not been implemented")
  }

  func setCaption(_ text: String)
  {
    captionLabel.stringValue = text
    captionLabel.toolTip = text
  }

  func setHoverText(_ text: String)
  {
    hoverLabel.stringValue = text
    hoverLabel.toolTip = text.isEmpty ? nil : text
  }

  func reveal(_ rect: NSRect)
  {
    stripView.scrollToVisible(rect)
  }
}

// MARK: -
// MARK: The sequence strip in the 3D view

extension RenderTabViewController: SequenceStripViewDelegate, SequenceStripTilesViewDelegate, SequenceStripProteinBarViewDelegate, SequenceStripLaneLabelDelegate
{
  static let showSequenceStripDefaultsKey: String = "showSequenceStrip"
  static let showAtomStripDefaultsKey: String = "showAtomStrip"

  /// The strip of a protein or DNA and the strip of atoms of any other structure each have their own setting.
  /// Until it is set, the strip of a polymer is shown, and the strip of atoms is shown for a structure whose atom list is
  /// laid out in groups (the building blocks of its material) and hidden for a plain list of atoms.
  private func showsStrip(for content: SequenceStripContent) -> Bool
  {
    switch content
    {
    case .polymer:
      return UserDefaults.standard.object(forKey: RenderTabViewController.showSequenceStripDefaultsKey) as? Bool ?? true
    case .atoms:
      return UserDefaults.standard.object(forKey: RenderTabViewController.showAtomStripDefaultsKey) as? Bool
        ?? (currentStripStructure?.atomTreeController.rootNodes.contains(where: {$0.isGroup}) ?? false)
    }
  }

  /// The strip is a detail view of the selected frame of the selected movie, like the panels on the right
  private var currentStripStructure: Structure?
  {
    return self.proxyProject?.representedObject.loadedProjectStructureNode?.sceneList.selectedScene?.selectedMovie?.selectedFrame?.object as? Structure
  }

  /// The kind of strip of the current structure
  private var currentStripContent: SequenceStripContent
  {
    guard let structure: Structure = currentStripStructure else {return .polymer}
    return SequenceStripModel.residues(of: structure.atomTreeController).isEmpty ? .atoms : .polymer
  }

  var showsSequenceStrip: Bool
  {
    return showsStrip(for: currentStripContent)
  }

  var sequenceStripMenuTitle: String
  {
    return currentStripContent == .polymer ? NSLocalizedString("Show Sequence Strip", comment: "") : NSLocalizedString("Show Atom Strip", comment: "")
  }

  @objc func toggleSequenceStrip(_ sender: NSMenuItem)
  {
    let content: SequenceStripContent = currentStripContent
    UserDefaults.standard.set(!showsStrip(for: content), forKey: content == .polymer ? RenderTabViewController.showSequenceStripDefaultsKey : RenderTabViewController.showAtomStripDefaultsKey)
    reloadSequenceStripNow()
  }

  func installSequenceStripIfNeeded()
  {
    guard sequenceStripPanel == nil else {return}

    let panel: SequenceStripPanel = SequenceStripPanel(frame: NSRect(x: 0, y: 0, width: 400, height: SequenceStripPanel.panelHeight(.polymer)))
    panel.translatesAutoresizingMaskIntoConstraints = false
    panel.isHidden = true
    panel.stripView.delegate = self
    panel.tilesView.delegate = self
    panel.proteinBarView.delegate = self
    panel.laneLabelDelegate = self
    self.view.addSubview(panel)
    NSLayoutConstraint.activate([
      panel.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 8.0),
      panel.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -8.0),
      panel.bottomAnchor.constraint(equalTo: self.view.bottomAnchor, constant: -8.0)])
    sequenceStripPanel = panel

    NotificationCenter.default.addObserver(self, selector: #selector(reloadSequenceStrip), name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(reloadSequenceStrip), name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: nil)

    reloadSequenceStripNow()
  }

  /// Coalesces the reloads asked for by one user action into one
  @objc func reloadSequenceStrip()
  {
    guard sequenceStripPanel != nil else {return}
    NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(reloadSequenceStripNow), object: nil)
    self.perform(#selector(reloadSequenceStripNow), with: nil, afterDelay: 0.0)
  }

  /// What the strip is to show: the residues of the current structure when it is a polymer, and its atoms otherwise;
  /// nil when that kind of strip is switched off (the cells are then not laid out at all) or there is nothing to show.
  private func sequenceStripCandidate() -> (structure: Structure, content: SequenceStripContent, residues: [SequenceStripResidue])?
  {
    guard let structure: Structure = currentStripStructure else {return nil}

    let residues: [SequenceStripResidue] = SequenceStripModel.residues(of: structure.atomTreeController, structure: structure)
    if !residues.isEmpty
    {
      return showsStrip(for: .polymer) ? (structure, .polymer, residues) : nil
    }
    guard showsStrip(for: .atoms) else {return nil}
    let atoms: [SequenceStripResidue] = SequenceStripModel.atoms(of: structure.atomTreeController)
    return atoms.isEmpty ? nil : (structure, .atoms, atoms)
  }

  /// "scene › movie › frame", leaving out the levels that have only one item
  func currentStructureCaption() -> String
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
          let scene: Scene = project.sceneList.selectedScene,
          let movie: Movie = scene.selectedMovie else {return ""}

    var components: [String] = []
    if project.sceneList.scenes.count > 1
    {
      components.append(scene.displayName)
    }
    components.append(movie.displayName)
    if movie.frames.count > 1, let frame: iRASPAObject = movie.selectedFrame, let index: Int = movie.frames.firstIndex(of: frame)
    {
      let numberOfSelectedFrames: Int = movie.selectedFrames.count
      components.append(numberOfSelectedFrames > 1 ? String(format: NSLocalizedString("%d frames", comment: ""), numberOfSelectedFrames)
                                                   : String(format: NSLocalizedString("frame %d of %d", comment: ""), index + 1, movie.frames.count))
    }
    return components.joined(separator: " › ")
  }

  /// The structure of the strip first, then the structures of the other selected frames of the movie that have the
  /// same sequence: painting and coloring apply to all of them, so that a trajectory behaves as one structure.
  private func sequenceStripTargets() -> [(structure: Structure, residues: [SequenceStripResidue])]
  {
    guard let structure: Structure = sequenceStripStructure, let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return []}
    let residues: [SequenceStripResidue] = stripView.residues

    var targets: [(structure: Structure, residues: [SequenceStripResidue])] = [(structure, residues)]
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let movie: Movie = project.sceneList.selectedScene?.selectedMovie
    {
      let letters: [String] = residues.map{$0.letter}
      for frame in movie.selectedFrames
      {
        if let otherStructure: Structure = frame.object as? Structure, otherStructure !== structure
        {
          let other: (content: SequenceStripContent, cells: [SequenceStripResidue]) = SequenceStripModel.cells(of: otherStructure.atomTreeController)
          if other.content == stripView.content && other.cells.map({$0.letter}) == letters
          {
            targets.append((otherStructure, other.cells))
          }
        }
      }
    }
    return targets
  }

  /// The given cells of the strip, and the same cells in the other selected frames
  private func sequenceStripTargetNodes(for nodes: [SKAtomTreeNode]) -> [(structure: Structure, nodes: [SKAtomTreeNode])]
  {
    let targets: [(structure: Structure, residues: [SequenceStripResidue])] = sequenceStripTargets()
    guard let primary: [SequenceStripResidue] = targets.first?.residues else {return []}

    let wanted: Set<SKAtomTreeNode> = Set(nodes)
    let indices: [Int] = primary.indices.filter{wanted.contains(primary[$0].node)}
    return targets.map{target in (target.structure, indices.map{target.residues[$0].node})}
  }

  @objc func reloadSequenceStripNow()
  {
    guard let panel: SequenceStripPanel = sequenceStripPanel, !panel.stripView.isDragging else {return}

    guard let candidate: (structure: Structure, content: SequenceStripContent, residues: [SequenceStripResidue]) = sequenceStripCandidate() else
    {
      sequenceStripStructure = nil
      sequenceStripSelection = []
      panel.stripView.setResidues([], content: .polymer, selectedNodes: [])
      panel.setTiles([], signature: "", transitivity: nil, selectedNodes: [])
      panel.setProteinPills([], rowTitle: "", toolTip: nil, selectedNodes: [])
      panel.isHidden = true
      self.view.window?.subtitle = currentStructureCaption()
      return
    }

    let selection: Set<SKAtomTreeNode> = candidate.structure.atomTreeController.selectedTreeNodes
    let selectionChanged: Bool = sequenceStripStructure !== candidate.structure || selection != sequenceStripSelection
    sequenceStripStructure = candidate.structure
    sequenceStripSelection = selection

    let isEnabled: Bool = self.proxyProject?.isEnabled ?? false
    panel.stripView.isEnabled = isEnabled
    panel.stripView.drawsRibbonGlobally = drawsRibbon(for: candidate.structure)
    panel.stripView.drawsAtomsGlobally = candidate.structure.drawAtoms
    panel.tilesView.isEnabled = isEnabled
    panel.proteinBarView.isEnabled = isEnabled
    panel.setContent(candidate.content)
    panel.stripView.setResidues(candidate.residues, content: candidate.content, selectedNodes: selection)
    if candidate.content == .polymer
    {
      updateSequenceStripProteinBar(for: candidate.structure, residues: candidate.residues, selection: selection, panel: panel)
    }
    else
    {
      panel.setProteinPills([], rowTitle: "", toolTip: nil, selectedNodes: selection)
      updateSequenceStripTiles(for: candidate.structure, content: candidate.content, selection: selection, panel: panel)
    }
    panel.isHidden = false

    // say where you are: on the strip and in the title bar of the window
    let caption: String = currentStructureCaption()
    panel.setCaption(caption)
    self.view.window?.subtitle = caption

    // bring a selection made elsewhere (3D view, atom list) into view
    if selectionChanged, let rect: NSRect = panel.stripView.firstSelectedResidueRect()
    {
      panel.reveal(rect)
    }
  }

  // MARK: The current structure
  // =====================================================================

  /// Clicking a structure in the 3D view makes it the current one: its movie becomes the selected movie, so that the
  /// panels on the right, the lists on the left and the strip all show what was clicked.
  func makeStructureCurrent(_ object: Object)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    for scene in project.sceneList.scenes
    {
      for movie in scene.movies where movie.frames.contains(where: {$0.object === object})
      {
        if project.sceneList.selectedScene === scene && scene.selectedMovie === movie
        {
          return
        }

        for otherScene in project.sceneList.scenes
        {
          otherScene.selectedMovies = []
        }
        project.sceneList.selectedScene = scene
        scene.selectedMovie = movie
        scene.selectedMovies = [movie]

        // the list on the left that is showing, and through it the panels on the right
        if let masterViewController: NSViewController = self.windowController?.masterTabViewController?.masterViewController as? NSViewController,
           let tabViewController: NSTabViewController = masterViewController.children.first as? NSTabViewController
        {
          let viewController: NSViewController? = tabViewController.tabViewItems[tabViewController.selectedTabViewItemIndex].viewController
          switch viewController
          {
          case let movieListViewController as MovieListViewController:
            movieListViewController.reloadData()
          case let frameListViewController as FrameListViewController:
            frameListViewController.reloadData()
          case let projectViewController as ProjectViewController:
            projectViewController.setDetailViewController()
          default:
            break
          }
        }
        reloadSequenceStrip()
        return
      }
    }
  }

  // MARK: SequenceStripViewDelegate
  // =====================================================================

  func sequenceStrip(_ strip: SequenceStripView, select nodes: Set<SKAtomTreeNode>)
  {
    guard let structure: Structure = sequenceStripStructure else {return}

    let previousAtomSelection: Set<SKAtomTreeNode> = structure.atomTreeController.selectedTreeNodes
    guard nodes != previousAtomSelection else {return}
    let previousBondSelection: IndexSet = structure.bondSetController.selectedObjects

    // the selection is already where the user is looking: do not scroll the strip to it
    sequenceStripSelection = nodes
    sequenceStripPanel?.tilesView.setSelectedNodes(nodes)
    sequenceStripPanel?.proteinBarView.setSelectedNodes(nodes)
    self.setCurrentSelection(object: structure, atomSelection: nodes, previousAtomSelection: previousAtomSelection, bondSelection: [], previousBondSelection: previousBondSelection)
    (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    self.redraw()
  }

  func sequenceStrip(_ strip: SequenceStripView, paint lane: SequenceStripLane, nodes: [SKAtomTreeNode], on: Bool)
  {
    for node in sequenceStripTargetNodes(for: nodes).flatMap({$0.nodes})
    {
      switch lane
      {
      case .ribbon:
        ProteinRibbonSegmentSupport.setGroupRibbonVisibility(node, isVisible: on)
      case .atoms:
        // a cell is a residue with its atoms, or an atom
        for leafNode in node.flattenedLeafNodes()
        {
          leafNode.representedObject.isVisible = on
        }
      case .ribbonColor, .atomColor:
        break
      }
    }
  }

  func sequenceStripDidEndPainting(_ strip: SequenceStripView)
  {
    guard let structure: Structure = sequenceStripStructure else {return}

    for target in sequenceStripTargets()
    {
      target.structure.atomTreeController.tag()
    }
    self.reloadData()
    self.reloadVisibility()
    self.redraw()

    // the atom list shows the same flags
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)

    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.updateChangeCount(.changeDone)
  }

  private func leafAtoms(of nodes: [SKAtomTreeNode]) -> [SKAsymmetricAtom]
  {
    var seen: Set<ObjectIdentifier> = []
    return nodes.flatMap{$0.flattenedLeafNodes()}.map{$0.representedObject}.filter{seen.insert(ObjectIdentifier($0)).inserted}
  }

  func sequenceStrip(_ strip: SequenceStripView, pickColor lane: SequenceStripLane, for nodes: [SKAtomTreeNode])
  {
    guard let structure: Structure = sequenceStripStructure, let firstNode: SKAtomTreeNode = nodes.first else {return}
    let mappedTargets: [(structure: Structure, nodes: [SKAtomTreeNode])] = sequenceStripTargetNodes(for: nodes)
    let targets: [(structure: Structure, nodes: [SKAtomTreeNode])] = mappedTargets.contains(where: {!$0.nodes.isEmpty}) ? mappedTargets : [(structure, nodes)]

    let isStillValid: () -> Bool = { [weak self, weak structure] in
      return structure != nil && self?.sequenceStripStructure === structure
    }

    if lane == .ribbonColor
    {
      var initialColor: NSColor = firstNode.representedObject.colorOverride ?? NSColor.white
      if firstNode.representedObject.colorOverride == nil, let ribbonSource: RKRenderRibbonSource = structure as? RKRenderRibbonSource
      {
        // start from the color the piece of ribbon has now
        let name: String = ProteinRibbonSegmentSupport.enclosingSecondaryStructureSegmentNode(for: firstNode)?.displayName ?? ""
        let color: SIMD3<Float> = name.hasPrefix("Alpha-helix") ? ribbonSource.ribbonHelixColor : (name.hasPrefix("Beta-sheet") ? ribbonSource.ribbonSheetColor : ribbonSource.ribbonCoilColor)
        initialColor = NSColor(deviceRed: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: 1.0)
      }
      AtomColorPicker.run(in: self.view, initialColor: initialColor, isStillValid: isStillValid,
        apply: { [weak self] color, isFirstChange in
          for target in targets
          {
            self?.setRibbonColorOverrides(Array(repeating: color, count: target.nodes.count), of: target.nodes, in: target.structure, registerUndo: isFirstChange)
          }
        })
      return
    }

    let atomTargets: [(structure: Structure, atoms: [SKAsymmetricAtom])] = targets.map{($0.structure, leafAtoms(of: $0.nodes))}
    guard let firstAtom: SKAsymmetricAtom = atomTargets.first?.atoms.first else {return}
    AtomColorPicker.run(in: self.view, initialColor: firstAtom.colorOverride ?? firstAtom.color, isStillValid: isStillValid,
      apply: { [weak self] color, isFirstChange in
        for target in atomTargets
        {
          self?.setColorOverrides(Array(repeating: color, count: target.atoms.count), of: target.atoms, in: target.structure, registerUndo: isFirstChange)
        }
      })
  }

  func sequenceStrip(_ strip: SequenceStripView, resetColor lane: SequenceStripLane, for nodes: [SKAtomTreeNode])
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    let mappedTargets: [(structure: Structure, nodes: [SKAtomTreeNode])] = sequenceStripTargetNodes(for: nodes)
    let targets: [(structure: Structure, nodes: [SKAtomTreeNode])] = mappedTargets.contains(where: {!$0.nodes.isEmpty}) ? mappedTargets : [(structure, nodes)]
    for target in targets
    {
      if lane == .ribbonColor
      {
        self.setRibbonColorOverrides(Array(repeating: nil, count: target.nodes.count), of: target.nodes, in: target.structure)
      }
      else
      {
        let asymmetricAtoms: [SKAsymmetricAtom] = leafAtoms(of: target.nodes)
        if !asymmetricAtoms.isEmpty
        {
          self.setColorOverrides(Array(repeating: nil, count: asymmetricAtoms.count), of: asymmetricAtoms, in: target.structure)
        }
      }
    }
  }

  /// The user-set ribbon color of a residue lives on its group node; the ribbon mesh picks it up when it is rebuilt
  func setRibbonColorOverrides(_ colorOverrides: [NSColor?], of residueNodes: [SKAtomTreeNode], in structure: Structure, registerUndo: Bool = true)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    if registerUndo
    {
      let oldColorOverrides: [NSColor?] = residueNodes.map{$0.representedObject.colorOverride}
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setRibbonColorOverrides(oldColorOverrides, of: residueNodes, in: structure)})
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Ribbon Color", comment: ""))
      }
    }

    for (residueNode, colorOverride) in zip(residueNodes, colorOverrides)
    {
      residueNode.representedObject.colorOverride = colorOverride
    }

    self.reloadData()
    self.redraw()

    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.updateChangeCount(.changeDone)
  }

  func sequenceStrip(_ strip: SequenceStripView, hover residue: SequenceStripResidue?)
  {
    sequenceStripPanel?.setHoverText(residue?.hoverDescription ?? "")
  }

  func sequenceStrip(_ strip: SequenceStripView, hoverText text: String)
  {
    sequenceStripPanel?.setHoverText(text)
  }

  // MARK: Protein strip actions (visibility, sidechains, pockets, ribbon schemes, lane labels)
  // =====================================================================

  private func drawsRibbon(for structure: Structure) -> Bool
  {
    if let editor: ProteinRibbonStructureEditor = structure as? ProteinRibbonStructureEditor {return editor.drawRibbon}
    if let editor: DNARibbonStructureEditor = structure as? DNARibbonStructureEditor {return editor.drawRibbon}
    return true
  }

  private func setDrawsRibbon(_ visible: Bool, for structure: Structure)
  {
    if let editor: ProteinRibbonStructureEditor = structure as? ProteinRibbonStructureEditor {editor.drawRibbon = visible}
    else if let editor: DNARibbonStructureEditor = structure as? DNARibbonStructureEditor {editor.drawRibbon = visible}
  }

  private func applyProteinVisibilityChange(
    in structure: Structure,
    groupVisibilities: [(node: SKAtomTreeNode, isVisible: Bool)],
    leafVisibilities: [(node: SKAtomTreeNode, isVisible: Bool)],
    drawRibbon: Bool? = nil,
    drawAtoms: Bool? = nil,
    drawBonds: Bool? = nil,
    actionName: String)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    let oldGroups: [(node: SKAtomTreeNode, isVisible: Bool)] = groupVisibilities.map{($0.node, $0.node.representedObject.isVisible)}
    let oldLeaves: [(node: SKAtomTreeNode, isVisible: Bool)] = leafVisibilities.map{($0.node, $0.node.representedObject.isVisible)}
    let oldDrawRibbon: Bool? = drawRibbon != nil ? drawsRibbon(for: structure) : nil
    let oldDrawAtoms: Bool? = drawAtoms != nil ? structure.drawAtoms : nil
    let oldDrawBonds: Bool? = drawBonds != nil ? structure.drawBonds : nil

    project.undoManager.registerUndo(withTarget: self, handler: { target in
      target.applyProteinVisibilityChange(
        in: structure,
        groupVisibilities: oldGroups,
        leafVisibilities: oldLeaves,
        drawRibbon: oldDrawRibbon,
        drawAtoms: oldDrawAtoms,
        drawBonds: oldDrawBonds,
        actionName: actionName)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    for (node, visible) in groupVisibilities
    {
      node.representedObject.isVisible = visible
    }
    for (node, visible) in leafVisibilities
    {
      node.representedObject.isVisible = visible
    }
    var appearanceChanged: Bool = false
    if let ribbonFlag: Bool = drawRibbon
    {
      setDrawsRibbon(ribbonFlag, for: structure)
      appearanceChanged = true
    }
    if let atomsFlag: Bool = drawAtoms
    {
      structure.drawAtoms = atomsFlag
      appearanceChanged = true
    }
    if let bondsFlag: Bool = drawBonds
    {
      structure.drawBonds = bondsFlag
      appearanceChanged = true
    }

    structure.atomTreeController.tag()
    self.reloadData()
    self.reloadVisibility()
    self.redraw()

    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
    if appearanceChanged
    {
      self.windowController?.detailTabViewController?.structureDetailTabViewController?.reloadData()
    }
    self.reloadSequenceStripNow()

    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.updateChangeCount(.changeDone)
  }

  /// Collects ancestor group nodes of `nodes` that are currently hidden so unhiding leaves/residues takes effect immediately.
  private func ancestorGroupsToUnhide(for nodes: [SKAtomTreeNode]) -> [(node: SKAtomTreeNode, isVisible: Bool)]
  {
    var seen: Set<ObjectIdentifier> = []
    var result: [(node: SKAtomTreeNode, isVisible: Bool)] = []
    for node in nodes
    {
      var current: SKAtomTreeNode? = node.parentNode
      while let c: SKAtomTreeNode = current, c.parentNode != nil
      {
        if !c.representedObject.isVisible && seen.insert(ObjectIdentifier(c)).inserted
        {
          result.append((c, true))
        }
        current = c.parentNode
      }
    }
    return result
  }

  func sequenceStrip(_ strip: SequenceStripView, showSidechainsFor nodes: [SKAtomTreeNode])
  {
    guard let structure: Structure = sequenceStripStructure, !nodes.isEmpty else {return}

    let groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = ancestorGroupsToUnhide(for: nodes)
    var leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = []
    var seenLeaf: Set<ObjectIdentifier> = []

    // If global drawAtoms is off, hide all other atoms first so only the requested sidechains appear on the ribbon.
    let activatingAtoms: Bool = !structure.drawAtoms
    if activatingAtoms
    {
      for leaf in structure.atomTreeController.flattenedLeafNodes()
      {
        if seenLeaf.insert(ObjectIdentifier(leaf)).inserted
        {
          leafChanges.append((leaf, false))
        }
      }
      // Replace visibility for target leaves below
      var targetMap: [ObjectIdentifier: Bool] = [:]
      for resNode in nodes
      {
        let resName: String = resNode.descendantLeafNodes().first?.representedObject.residueName ?? ""
        for leaf in resNode.flattenedLeafNodes()
        {
          targetMap[ObjectIdentifier(leaf)] = !SequenceStripModel.isBackboneOnlyAtom(leaf.representedObject, residueName: resName)
        }
      }
      leafChanges = leafChanges.map { entry in
        if let wanted: Bool = targetMap[ObjectIdentifier(entry.node)]
        {
          return (entry.node, wanted)
        }
        return entry
      }
    }
    else
    {
      for resNode in nodes
      {
        let resName: String = resNode.descendantLeafNodes().first?.representedObject.residueName ?? ""
        for leaf in resNode.flattenedLeafNodes() where seenLeaf.insert(ObjectIdentifier(leaf)).inserted
        {
          let show: Bool = !SequenceStripModel.isBackboneOnlyAtom(leaf.representedObject, residueName: resName)
          leafChanges.append((leaf, show))
        }
      }
    }

    // Also ensure HETATM ancestors remain valid if any non-polymer node slipped in
    if groupChanges.isEmpty && leafChanges.isEmpty {return}
    applyProteinVisibilityChange(
      in: structure,
      groupVisibilities: groupChanges,
      leafVisibilities: leafChanges,
      drawAtoms: activatingAtoms ? true : nil,
      drawBonds: activatingAtoms ? true : nil,
      actionName: NSLocalizedString("Show Sidechain Atoms", comment: ""))
  }

  func sequenceStrip(_ strip: SequenceStripView, setAtomsVisible visible: Bool, for nodes: [SKAtomTreeNode])
  {
    guard let structure: Structure = sequenceStripStructure, !nodes.isEmpty else {return}
    let activatingAtoms: Bool = visible && !structure.drawAtoms
    var groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = visible ? ancestorGroupsToUnhide(for: nodes) : []
    var seenGroups: Set<ObjectIdentifier> = Set(groupChanges.map{ObjectIdentifier($0.node)})
    if visible
    {
      for node in nodes where node.isGroup && !node.isPolymerResidueGroup && !node.representedObject.isVisible
      {
        if seenGroups.insert(ObjectIdentifier(node)).inserted
        {
          groupChanges.append((node, true))
        }
      }
    }

    let targetLeaves: Set<ObjectIdentifier> = Set(nodes.flatMap{$0.flattenedLeafNodes()}.map{ObjectIdentifier($0)})
    let leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)]
    if activatingAtoms
    {
      leafChanges = structure.atomTreeController.flattenedLeafNodes().map { ($0, targetLeaves.contains(ObjectIdentifier($0))) }
    }
    else
    {
      var seen: Set<ObjectIdentifier> = []
      leafChanges = nodes.flatMap{$0.flattenedLeafNodes()}.filter{seen.insert(ObjectIdentifier($0)).inserted}.map{($0, visible)}
    }

    applyProteinVisibilityChange(
      in: structure,
      groupVisibilities: groupChanges,
      leafVisibilities: leafChanges,
      drawAtoms: activatingAtoms ? true : nil,
      drawBonds: activatingAtoms ? true : nil,
      actionName: visible ? NSLocalizedString("Show Atoms", comment: "") : NSLocalizedString("Hide Atoms", comment: ""))
  }

  func sequenceStrip(_ strip: SequenceStripView, setRibbonVisible visible: Bool, for nodes: [SKAtomTreeNode])
  {
    guard let structure: Structure = sequenceStripStructure, !nodes.isEmpty else {return}
    let activatingRibbon: Bool = visible && !drawsRibbon(for: structure)
    var groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = visible ? ancestorGroupsToUnhide(for: nodes) : []
    var seen: Set<ObjectIdentifier> = Set(groupChanges.map{ObjectIdentifier($0.node)})

    if activatingRibbon, let stripResidues: [SequenceStripResidue] = sequenceStripPanel?.stripView.residues
    {
      let wanted: Set<SKAtomTreeNode> = Set(nodes)
      for r in stripResidues where seen.insert(ObjectIdentifier(r.node)).inserted
      {
        groupChanges.append((r.node, wanted.contains(r.node)))
      }
    }
    else
    {
      for node in nodes where seen.insert(ObjectIdentifier(node)).inserted
      {
        groupChanges.append((node, visible))
      }
    }

    applyProteinVisibilityChange(
      in: structure,
      groupVisibilities: groupChanges,
      leafVisibilities: [],
      drawRibbon: activatingRibbon ? true : nil,
      actionName: visible ? NSLocalizedString("Show Ribbon", comment: "") : NSLocalizedString("Hide Ribbon", comment: ""))
  }

  func sequenceStrip(_ strip: SequenceStripView, isolateRibbon nodes: Set<SKAtomTreeNode>, actionTitle: String)
  {
    guard let structure: Structure = sequenceStripStructure, let residues: [SequenceStripResidue] = sequenceStripPanel?.stripView.residues else {return}
    var groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = ancestorGroupsToUnhide(for: Array(nodes))
    var seen: Set<ObjectIdentifier> = Set(groupChanges.map{ObjectIdentifier($0.node)})
    for r in residues where seen.insert(ObjectIdentifier(r.node)).inserted
    {
      groupChanges.append((r.node, nodes.contains(r.node)))
    }
    let activatingRibbon: Bool = !drawsRibbon(for: structure)
    applyProteinVisibilityChange(
      in: structure,
      groupVisibilities: groupChanges,
      leafVisibilities: [],
      drawRibbon: activatingRibbon ? true : nil,
      actionName: actionTitle)
  }

  func sequenceStripShowAllRibbon(_ strip: SequenceStripView)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    var groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = []
    for node in structure.atomTreeController.flattenedNodes() where node.isGroup && !node.representedObject.isVisible
    {
      groupChanges.append((node, true))
    }
    let activatingRibbon: Bool = !drawsRibbon(for: structure)
    applyProteinVisibilityChange(
      in: structure,
      groupVisibilities: groupChanges,
      leafVisibilities: [],
      drawRibbon: activatingRibbon ? true : nil,
      actionName: NSLocalizedString("Show Entire Protein", comment: ""))
  }

  func sequenceStrip(_ strip: SequenceStripView, applyRibbonColorScheme scheme: SequenceStripRibbonColorScheme, to nodes: [SKAtomTreeNode])
  {
    guard sequenceStripStructure != nil,
          let residues: [SequenceStripResidue] = sequenceStripPanel?.stripView.residues,
          !residues.isEmpty else {return}

    let wantedSet: Set<SKAtomTreeNode> = Set(nodes)
    let scopedResidues: [SequenceStripResidue] = (nodes.count > 1) ? residues.filter{wantedSet.contains($0.node)} : residues
    guard !scopedResidues.isEmpty else {return}

    var targetNodes: [SKAtomTreeNode] = []
    var colors: [NSColor?] = []
    targetNodes.reserveCapacity(scopedResidues.count)
    colors.reserveCapacity(scopedResidues.count)

    switch scheme
    {
    case .byChain:
      for r in scopedResidues
      {
        targetNodes.append(r.node)
        colors.append(SequenceStripModel.chainAccentColor(at: r.chainIndex))
      }
    case .rainbow:
      // Compute N→C rainbow gradient independently per chain so multi-chain complexes look clean
      var countByChain: [Int: Int] = [:]
      for r in scopedResidues {countByChain[r.chainIndex, default: 0] += 1}
      var indexInChain: [Int: Int] = [:]
      for r in scopedResidues
      {
        let pos: Int = indexInChain[r.chainIndex, default: 0]
        indexInChain[r.chainIndex] = pos + 1
        let total: Int = max(1, (countByChain[r.chainIndex] ?? 1) - 1)
        targetNodes.append(r.node)
        colors.append(SequenceStripModel.rainbowColor(fraction: Double(pos) / Double(total)))
      }
    case .hydrophobicity:
      for r in scopedResidues
      {
        targetNodes.append(r.node)
        colors.append(SequenceStripModel.hydrophobicityColor(for: r.residueName))
      }
    }

    for target in sequenceStripTargetNodes(for: targetNodes) where target.nodes.count == colors.count
    {
      self.setRibbonColorOverrides(colors, of: target.nodes, in: target.structure, registerUndo: true)
    }
    self.reloadSequenceStripNow()
  }

  func sequenceStripResetAllRibbonColors(_ strip: SequenceStripView)
  {
    guard let residues: [SequenceStripResidue] = sequenceStripPanel?.stripView.residues, !residues.isEmpty else {return}
    let allNodes: [SKAtomTreeNode] = residues.map{$0.node}
    for target in sequenceStripTargetNodes(for: allNodes)
    {
      self.setRibbonColorOverrides(Array(repeating: nil, count: target.nodes.count), of: target.nodes, in: target.structure, registerUndo: true)
    }
    self.reloadSequenceStripNow()
  }

  // MARK: Protein top pill bar (chains, ligands, ions, waters)
  // =====================================================================

  private func updateSequenceStripProteinBar(for structure: Structure, residues: [SequenceStripResidue], selection: Set<SKAtomTreeNode>, panel: SequenceStripPanel)
  {
    let ribbonGlobalOn: Bool = drawsRibbon(for: structure)
    let atomsGlobalOn: Bool = structure.drawAtoms

    // 1. Collect polymer chains
    struct ChainSummary
    {
      let chainIndex: Int
      let chainLabel: String
      let firstCellIndex: Int
      var nodes: [SKAtomTreeNode]
      var helixCount: Int
      var sheetCount: Int
      var isNucleotide: Bool
    }
    var chains: [ChainSummary] = []
    var lastSegmentForChain: [Int: Int] = [:]
    for (idx, r) in residues.enumerated()
    {
      if chains.last?.chainIndex != r.chainIndex
      {
        chains.append(ChainSummary(chainIndex: r.chainIndex, chainLabel: r.chainLabel, firstCellIndex: idx, nodes: [], helixCount: 0, sheetCount: 0, isNucleotide: r.secondaryStructure == .nucleotide))
      }
      let cIdx: Int = chains.count - 1
      chains[cIdx].nodes.append(r.node)
      if lastSegmentForChain[r.chainIndex] != r.segmentIndex
      {
        lastSegmentForChain[r.chainIndex] = r.segmentIndex
        if r.secondaryStructure == .helix {chains[cIdx].helixCount += 1}
        else if r.secondaryStructure == .sheet {chains[cIdx].sheetCount += 1}
      }
    }

    // 2. Collect HETATM residues (ligands, ions, waters) across all chains and root
    struct HetatmEntry
    {
      let node: SKAtomTreeNode
      let residueName: String
      let chainLabel: String
      let resSeq: Int
      let leafCount: Int
      let isWater: Bool
      let isIon: Bool
    }
    var hetatms: [HetatmEntry] = []
    func collectHetatm(_ groupNode: SKAtomTreeNode, chainLabel: String)
    {
      for resNode in groupNode.childNodes where ProteinRibbonSegmentSupport.isResidueGroupNode(resNode)
      {
        let leaves: [SKAtomTreeNode] = resNode.descendantLeafNodes()
        guard let firstAtom: SKAsymmetricAtom = leaves.first?.representedObject else {continue}
        let resName: String = firstAtom.residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let displayResName: String = resName.isEmpty ? resNode.displayName : resName
        let isWater: Bool = SKElement.isWaterResidueName(displayResName)
        let isIon: Bool = !isWater && SequenceStripModel.isIonResidue(displayResName, leafNodes: leaves)
        hetatms.append(HetatmEntry(node: resNode, residueName: displayResName, chainLabel: chainLabel, resSeq: firstAtom.residueSequenceNumber, leafCount: leaves.count, isWater: isWater, isIon: isIon))
      }
    }
    for rootNode in structure.atomTreeController.rootNodes where rootNode.isGroup
    {
      if ProteinRibbonSegmentSupport.isChainGroupNode(rootNode)
      {
        let label: String = rootNode.displayName.hasPrefix("Chain ") ? String(rootNode.displayName.dropFirst(6)) : ""
        for child in rootNode.childNodes where ProteinRibbonSegmentSupport.isHetatmGroupNode(child)
        {
          collectHetatm(child, chainLabel: label)
        }
      }
      else if ProteinRibbonSegmentSupport.isHetatmGroupNode(rootNode)
      {
        collectHetatm(rootNode, chainLabel: "")
      }
    }

    let ligands: [HetatmEntry] = hetatms.filter{!$0.isWater && !$0.isIon}
    let ions: [HetatmEntry] = hetatms.filter{$0.isIon}
    let waters: [HetatmEntry] = hetatms.filter{$0.isWater}
    let multiChain: Bool = chains.count > 1

    var pills: [SequenceStripProteinPill] = []

    // Chain pills
    for chain in chains
    {
      let label: String = chain.chainLabel.isEmpty ? NSLocalizedString("Chain", comment: "") : (multiChain ? String(format: NSLocalizedString("Chain %@", comment: ""), chain.chainLabel) : String(format: NSLocalizedString("Chain %@", comment: ""), chain.chainLabel))
      let visible: Bool = ribbonGlobalOn && chain.nodes.contains(where: {ProteinRibbonSegmentSupport.isRibbonResidueVisible($0)})
      let detail: String
      if chain.isNucleotide
      {
        detail = String(format: NSLocalizedString("%@ — %d bases", comment: ""), label, chain.nodes.count)
      }
      else
      {
        detail = String(format: NSLocalizedString("%@ — %d res (%d α, %d β)", comment: ""), label, chain.nodes.count, chain.helixCount, chain.sheetCount)
      }
      pills.append(SequenceStripProteinPill(
        kind: .chain(firstCellIndex: chain.firstCellIndex),
        title: multiChain && !chain.chainLabel.isEmpty ? "\(chain.chainLabel) (\(chain.nodes.count))" : "\(label) (\(chain.nodes.count))",
        detail: detail,
        nodes: Set(chain.nodes),
        accentColor: SequenceStripModel.chainAccentColor(at: chain.chainIndex),
        isVisible: visible,
        hasLeadingSeparator: false))
    }

    // For a single-chain apo protein with no HETATMs, show quick α-Helix / β-Sheet / Coil pills so the bar is still useful
    if !multiChain && hetatms.isEmpty
    {
      let ssClasses: [(SequenceStripSecondaryStructure, String, NSColor)] = [
        (.helix, NSLocalizedString("α-Helix", comment: ""), NSColor.systemRed),
        (.sheet, NSLocalizedString("β-Sheet", comment: ""), NSColor.systemBlue),
        (.coil, NSLocalizedString("Coil", comment: ""), NSColor.secondaryLabelColor)]
      var addedFirstSS: Bool = false
      for (ss, title, color) in ssClasses
      {
        let matching: [SKAtomTreeNode] = residues.filter{$0.secondaryStructure == ss}.map{$0.node}
        guard !matching.isEmpty else {continue}
        let visible: Bool = ribbonGlobalOn && matching.contains(where: {ProteinRibbonSegmentSupport.isRibbonResidueVisible($0)})
        pills.append(SequenceStripProteinPill(
          kind: .secondaryStructure(ss),
          title: "\(title) (\(matching.count))",
          detail: String(format: NSLocalizedString("%@ — %d residues", comment: ""), title, matching.count),
          nodes: Set(matching),
          accentColor: color,
          isVisible: visible,
          hasLeadingSeparator: !addedFirstSS))
        addedFirstSS = true
      }
    }

    // Ligand pills: individual when few, or group repeated solvent/buffer molecules when crowded
    if !ligands.isEmpty
    {
      var countsByName: [String: Int] = [:]
      for lig in ligands {countsByName[lig.residueName, default: 0] += 1}
      let shouldGroupRepeated: Bool = ligands.count > 6
      var emittedGrouped: Set<String> = []
      var addedFirstLigand: Bool = false

      for lig in ligands
      {
        let count: Int = countsByName[lig.residueName] ?? 1
        if shouldGroupRepeated && count > 2
        {
          guard emittedGrouped.insert(lig.residueName).inserted else {continue}
          let groupEntries: [HetatmEntry] = ligands.filter{$0.residueName == lig.residueName}
          let nodes: [SKAtomTreeNode] = groupEntries.map{$0.node}
          let totalAtoms: Int = groupEntries.reduce(0){$0 + $1.leafCount}
          let visible: Bool = atomsGlobalOn && nodes.contains(where: {isHetatmNodeVisible($0)})
          pills.append(SequenceStripProteinPill(
            kind: .ligand,
            title: "\(lig.residueName) ×\(count)",
            detail: String(format: NSLocalizedString("Ligand %@ — %d copies, %d atoms", comment: ""), lig.residueName, count, totalAtoms),
            nodes: Set(nodes),
            accentColor: NSColor.systemOrange,
            isVisible: visible,
            hasLeadingSeparator: !addedFirstLigand))
          addedFirstLigand = true
        }
        else
        {
          let visible: Bool = atomsGlobalOn && isHetatmNodeVisible(lig.node)
          let chainSuffix: String = (multiChain && !lig.chainLabel.isEmpty) ? " (\(lig.chainLabel))" : ""
          let title: String = lig.resSeq > 0 ? "\(lig.residueName) \(lig.resSeq)\(chainSuffix)" : "\(lig.residueName)\(chainSuffix)"
          let detail: String = String(format: NSLocalizedString("Ligand %@ — %d atoms", comment: ""), title, lig.leafCount)
          pills.append(SequenceStripProteinPill(
            kind: .ligand,
            title: title,
            detail: detail,
            nodes: [lig.node],
            accentColor: NSColor.systemOrange,
            isVisible: visible,
            hasLeadingSeparator: !addedFirstLigand))
          addedFirstLigand = true
        }
      }
    }

    // Ion pills (grouped by element/residue name)
    if !ions.isEmpty
    {
      var order: [String] = []
      var grouped: [String: [HetatmEntry]] = [:]
      for ion in ions
      {
        if grouped[ion.residueName] == nil {order.append(ion.residueName)}
        grouped[ion.residueName, default: []].append(ion)
      }
      var addedFirstIon: Bool = false
      for name in order
      {
        guard let entries: [HetatmEntry] = grouped[name] else {continue}
        let nodes: [SKAtomTreeNode] = entries.map{$0.node}
        let visible: Bool = atomsGlobalOn && nodes.contains(where: {isHetatmNodeVisible($0)})
        let title: String = entries.count == 1 && entries[0].resSeq > 0 ? "\(name) \(entries[0].resSeq)" : "\(name) ×\(entries.count)"
        let detail: String = entries.count == 1
          ? String(format: NSLocalizedString("Ion %@", comment: ""), title)
          : String(format: NSLocalizedString("Ion %@ — %d ions", comment: ""), name, entries.count)
        pills.append(SequenceStripProteinPill(
          kind: .ion,
          title: title,
          detail: detail,
          nodes: Set(nodes),
          accentColor: NSColor.systemPurple,
          isVisible: visible,
          hasLeadingSeparator: !addedFirstIon))
        addedFirstIon = true
      }
    }

    // Water pill (all crystal waters aggregated into one clean toggle)
    if !waters.isEmpty
    {
      let nodes: [SKAtomTreeNode] = waters.map{$0.node}
      let visible: Bool = atomsGlobalOn && nodes.contains(where: {isHetatmNodeVisible($0)})
      let resLabel: String = waters[0].residueName
      pills.append(SequenceStripProteinPill(
        kind: .water,
        title: "\(resLabel) ×\(waters.count)",
        detail: String(format: NSLocalizedString("Solvent — %d water molecules", comment: ""), waters.count),
        nodes: Set(nodes),
        accentColor: NSColor.systemTeal,
        isVisible: visible,
        hasLeadingSeparator: ions.isEmpty))
    }

    let isDNA: Bool = chains.allSatisfy{$0.isNucleotide}
    let rowTitle: String = isDNA ? NSLocalizedString("Nucleic", comment: "") : NSLocalizedString("Protein", comment: "")
    let summary: String = String(format: NSLocalizedString("%d chain(s), %d residues, %d HETATM", comment: ""), chains.count, residues.count, hetatms.count)
    panel.setProteinPills(pills, rowTitle: rowTitle, toolTip: summary, selectedNodes: selection)
  }

  private func isHetatmNodeVisible(_ residueNode: SKAtomTreeNode) -> Bool
  {
    guard residueNode.representedObject.isVisible && residueNode.areAllAncestorsVisible else {return false}
    return residueNode.descendantLeafNodes().contains(where: {$0.representedObject.isVisible})
  }

  // MARK: SequenceStripProteinBarViewDelegate
  // =====================================================================

  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, select pill: SequenceStripProteinPill, toggling: Bool)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    let next: Set<SKAtomTreeNode>
    if toggling
    {
      next = pill.nodes.isSubset(of: sequenceStripSelection) ? sequenceStripSelection.subtracting(pill.nodes) : sequenceStripSelection.union(pill.nodes)
    }
    else
    {
      next = pill.nodes
    }
    sequenceStrip(stripView, select: next)
    stripView.setSelectedNodes(next)
    if case .chain(let firstCellIndex) = pill.kind, let rect: NSRect = stripView.rectForCell(at: firstCellIndex)
    {
      sequenceStripPanel?.reveal(rect)
    }
  }

  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, toggleVisibility pill: SequenceStripProteinPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    switch pill.kind
    {
    case .chain, .secondaryStructure:
      sequenceStrip(stripView, setRibbonVisible: !pill.isVisible, for: Array(pill.nodes))
    case .ligand, .ion, .water:
      sequenceStrip(stripView, setAtomsVisible: !pill.isVisible, for: Array(pill.nodes))
    }
  }

  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, isolate pill: SequenceStripProteinPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, isolateRibbon: pill.nodes, actionTitle: String(format: NSLocalizedString("Show Only %@", comment: ""), pill.title))
  }

  func sequenceStripProteinBarShowAll(_ view: SequenceStripProteinBarView)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStripShowAllRibbon(stripView)
  }

  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, showSidechainsFor pill: SequenceStripProteinPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, showSidechainsFor: Array(pill.nodes))
  }

  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, setAtomsVisible visible: Bool, for pill: SequenceStripProteinPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, setAtomsVisible: visible, for: Array(pill.nodes))
  }

  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, selectPocketFor pill: SequenceStripProteinPill, cutoff: Double)
  {
    guard let structure: Structure = sequenceStripStructure,
          let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    let pocket: [SKAtomTreeNode] = SequenceStripModel.bindingPocketResidues(around: Array(pill.nodes), residues: stripView.residues, structure: structure, cutoff: cutoff)
    guard !pocket.isEmpty else {NSSound.beep(); return}
    let next: Set<SKAtomTreeNode> = Set(pocket).union(pill.nodes)
    sequenceStrip(stripView, select: next)
    stripView.setSelectedNodes(next)
    if let rect: NSRect = stripView.firstSelectedResidueRect()
    {
      sequenceStripPanel?.reveal(rect)
    }
  }

  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, showPocketSidechainsFor pill: SequenceStripProteinPill, cutoff: Double)
  {
    guard let structure: Structure = sequenceStripStructure,
          let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    let pocket: [SKAtomTreeNode] = SequenceStripModel.bindingPocketResidues(around: Array(pill.nodes), residues: stripView.residues, structure: structure, cutoff: cutoff)
    guard !pocket.isEmpty else {NSSound.beep(); return}

    let activatingAtoms: Bool = !structure.drawAtoms
    var groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = ancestorGroupsToUnhide(for: pocket + Array(pill.nodes))
    var seenGroups: Set<ObjectIdentifier> = Set(groupChanges.map{ObjectIdentifier($0.node)})
    for ligNode in pill.nodes where ligNode.isGroup && !ligNode.representedObject.isVisible
    {
      if seenGroups.insert(ObjectIdentifier(ligNode)).inserted
      {
        groupChanges.append((ligNode, true))
      }
    }

    var targetLeafVisible: [ObjectIdentifier: Bool] = [:]
    for ligNode in pill.nodes
    {
      for leaf in ligNode.flattenedLeafNodes()
      {
        targetLeafVisible[ObjectIdentifier(leaf)] = true
      }
    }
    for resNode in pocket
    {
      let resName: String = resNode.descendantLeafNodes().first?.representedObject.residueName ?? ""
      for leaf in resNode.flattenedLeafNodes()
      {
        targetLeafVisible[ObjectIdentifier(leaf)] = !SequenceStripModel.isBackboneOnlyAtom(leaf.representedObject, residueName: resName)
      }
    }

    let leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)]
    if activatingAtoms
    {
      leafChanges = structure.atomTreeController.flattenedLeafNodes().map { ($0, targetLeafVisible[ObjectIdentifier($0)] ?? false) }
    }
    else
    {
      var seen: Set<ObjectIdentifier> = []
      leafChanges = (Array(pill.nodes) + pocket).flatMap{$0.flattenedLeafNodes()}.filter{seen.insert(ObjectIdentifier($0)).inserted}.map{($0, targetLeafVisible[ObjectIdentifier($0)] ?? true)}
    }

    applyProteinVisibilityChange(
      in: structure,
      groupVisibilities: groupChanges,
      leafVisibilities: leafChanges,
      drawAtoms: activatingAtoms ? true : nil,
      drawBonds: activatingAtoms ? true : nil,
      actionName: String(format: NSLocalizedString("Show %@ Pocket Sidechains", comment: ""), pill.title))

    let next: Set<SKAtomTreeNode> = Set(pocket).union(pill.nodes)
    sequenceStrip(stripView, select: next)
    stripView.setSelectedNodes(next)
  }

  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, isolateWithPocket pill: SequenceStripProteinPill, cutoff: Double)
  {
    guard let structure: Structure = sequenceStripStructure,
          let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    let pocket: [SKAtomTreeNode] = SequenceStripModel.bindingPocketResidues(around: Array(pill.nodes), residues: stripView.residues, structure: structure, cutoff: cutoff)
    let pocketSet: Set<SKAtomTreeNode> = Set(pocket)

    var groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = ancestorGroupsToUnhide(for: pocket + Array(pill.nodes))
    var seenGroups: Set<ObjectIdentifier> = Set(groupChanges.map{ObjectIdentifier($0.node)})
    for ligNode in pill.nodes where ligNode.isGroup && seenGroups.insert(ObjectIdentifier(ligNode)).inserted
    {
      groupChanges.append((ligNode, true))
    }
    for r in stripView.residues where seenGroups.insert(ObjectIdentifier(r.node)).inserted
    {
      groupChanges.append((r.node, pocketSet.contains(r.node)))
    }

    var targetLeafVisible: [ObjectIdentifier: Bool] = [:]
    for ligNode in pill.nodes
    {
      for leaf in ligNode.flattenedLeafNodes() {targetLeafVisible[ObjectIdentifier(leaf)] = true}
    }
    for resNode in pocket
    {
      let resName: String = resNode.descendantLeafNodes().first?.representedObject.residueName ?? ""
      for leaf in resNode.flattenedLeafNodes()
      {
        targetLeafVisible[ObjectIdentifier(leaf)] = !SequenceStripModel.isBackboneOnlyAtom(leaf.representedObject, residueName: resName)
      }
    }
    let leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = structure.atomTreeController.flattenedLeafNodes().map {
      ($0, targetLeafVisible[ObjectIdentifier($0)] ?? false)
    }

    applyProteinVisibilityChange(
      in: structure,
      groupVisibilities: groupChanges,
      leafVisibilities: leafChanges,
      drawRibbon: !drawsRibbon(for: structure) ? true : nil,
      drawAtoms: !structure.drawAtoms ? true : nil,
      drawBonds: !structure.drawBonds ? true : nil,
      actionName: String(format: NSLocalizedString("Focus on %@ & Pocket", comment: ""), pill.title))
  }

  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, pickColor lane: SequenceStripLane, for pill: SequenceStripProteinPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, pickColor: lane, for: Array(pill.nodes))
  }

  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, resetColor lane: SequenceStripLane, for pill: SequenceStripProteinPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, resetColor: lane, for: Array(pill.nodes))
  }

  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, applyRibbonColorScheme scheme: SequenceStripRibbonColorScheme, to pill: SequenceStripProteinPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, applyRibbonColorScheme: scheme, to: Array(pill.nodes))
  }

  func sequenceStripProteinBar(_ view: SequenceStripProteinBarView, hover text: String)
  {
    sequenceStripPanel?.setHoverText(text)
  }

  // MARK: SequenceStripLaneLabelDelegate
  // =====================================================================

  func sequenceStripPanelDidClickLaneLabel(_ lane: SequenceStripLane)
  {
    guard let structure: Structure = sequenceStripStructure,
          let stripView: SequenceStripView = sequenceStripPanel?.stripView,
          stripView.isEnabled else {return}

    switch lane
    {
    case .ribbon:
      let currentlyVisible: Bool = drawsRibbon(for: structure) && stripView.residues.contains(where: {ProteinRibbonSegmentSupport.isRibbonResidueVisible($0.node)})
      if currentlyVisible
      {
        applyProteinVisibilityChange(in: structure, groupVisibilities: [], leafVisibilities: [], drawRibbon: false, actionName: NSLocalizedString("Hide Ribbon", comment: ""))
      }
      else
      {
        sequenceStripShowAllRibbon(stripView)
      }
    case .atoms:
      if stripView.content == .polymer
      {
        let currentlyVisible: Bool = structure.drawAtoms && structure.atomTreeController.flattenedLeafNodes().contains(where: {$0.representedObject.isVisible})
        if currentlyVisible
        {
          applyProteinVisibilityChange(in: structure, groupVisibilities: [], leafVisibilities: [], drawAtoms: false, drawBonds: false, actionName: NSLocalizedString("Hide Atoms", comment: ""))
        }
        else
        {
          let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
          let anyLeafOn: Bool = allLeaves.contains(where: {$0.representedObject.isVisible})
          let leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = anyLeafOn ? [] : allLeaves.map{($0, true)}
          applyProteinVisibilityChange(in: structure, groupVisibilities: [], leafVisibilities: leafChanges, drawAtoms: true, drawBonds: true, actionName: NSLocalizedString("Show Atoms", comment: ""))
        }
      }
      else
      {
        let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
        let allOn: Bool = allLeaves.allSatisfy{$0.representedObject.isVisible}
        self.setTileAtomVisibilities(Array(repeating: !allOn, count: allLeaves.count), of: allLeaves, in: structure, actionName: allOn ? NSLocalizedString("Hide All Atoms", comment: "") : NSLocalizedString("Show All Atoms", comment: ""))
      }
    case .ribbonColor, .atomColor:
      break
    }
  }

  func sequenceStripPanelMenuForLaneLabel(_ lane: SequenceStripLane) -> NSMenu?
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView, stripView.isEnabled else {return nil}
    let menu: NSMenu = NSMenu()
    switch lane
    {
    case .ribbon:
      let showItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Ribbon", comment: ""), action: #selector(laneShowAllRibbon(_:)), keyEquivalent: "")
      showItem.target = self
      menu.addItem(showItem)

      let hideItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Hide All Ribbon", comment: ""), action: #selector(laneHideAllRibbon(_:)), keyEquivalent: "")
      hideItem.target = self
      menu.addItem(hideItem)

      menu.addItem(NSMenuItem.separator())

      let byChainItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color by Chain", comment: ""), action: #selector(laneColorRibbonByChain(_:)), keyEquivalent: "")
      byChainItem.target = self
      menu.addItem(byChainItem)

      let rainbowItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color Rainbow (N → C)", comment: ""), action: #selector(laneColorRibbonRainbow(_:)), keyEquivalent: "")
      rainbowItem.target = self
      menu.addItem(rainbowItem)

      let hydroItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color by Hydrophobicity", comment: ""), action: #selector(laneColorRibbonHydrophobicity(_:)), keyEquivalent: "")
      hydroItem.target = self
      menu.addItem(hydroItem)

      menu.addItem(NSMenuItem.separator())

      let resetItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset All Ribbon Colors", comment: ""), action: #selector(laneResetAllRibbonColors(_:)), keyEquivalent: "")
      resetItem.target = self
      menu.addItem(resetItem)

    case .atoms:
      let showAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Atoms", comment: ""), action: #selector(laneShowAllAtoms(_:)), keyEquivalent: "")
      showAllItem.target = self
      menu.addItem(showAllItem)

      if stripView.content == .polymer
      {
        let sidechainsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Sidechains Only", comment: ""), action: #selector(laneShowAllSidechains(_:)), keyEquivalent: "")
        sidechainsItem.target = self
        menu.addItem(sidechainsItem)
      }

      let hideAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Hide All Atoms", comment: ""), action: #selector(laneHideAllAtoms(_:)), keyEquivalent: "")
      hideAllItem.target = self
      menu.addItem(hideAllItem)

      menu.addItem(NSMenuItem.separator())

      let resetColorsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset All Atom Colors", comment: ""), action: #selector(laneResetAllAtomColors(_:)), keyEquivalent: "")
      resetColorsItem.target = self
      menu.addItem(resetColorsItem)

    case .ribbonColor:
      let resetItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset All Ribbon Colors", comment: ""), action: #selector(laneResetAllRibbonColors(_:)), keyEquivalent: "")
      resetItem.target = self
      menu.addItem(resetItem)

    case .atomColor:
      let resetItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset All Atom Colors", comment: ""), action: #selector(laneResetAllAtomColors(_:)), keyEquivalent: "")
      resetItem.target = self
      menu.addItem(resetItem)
    }
    return menu.items.isEmpty ? nil : menu
  }

  @objc private func laneShowAllRibbon(_ sender: NSMenuItem)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStripShowAllRibbon(stripView)
  }

  @objc private func laneHideAllRibbon(_ sender: NSMenuItem)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    applyProteinVisibilityChange(in: structure, groupVisibilities: [], leafVisibilities: [], drawRibbon: false, actionName: NSLocalizedString("Hide Ribbon", comment: ""))
  }

  @objc private func laneColorRibbonByChain(_ sender: NSMenuItem)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, applyRibbonColorScheme: .byChain, to: [])
  }

  @objc private func laneColorRibbonRainbow(_ sender: NSMenuItem)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, applyRibbonColorScheme: .rainbow, to: [])
  }

  @objc private func laneColorRibbonHydrophobicity(_ sender: NSMenuItem)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, applyRibbonColorScheme: .hydrophobicity, to: [])
  }

  @objc private func laneResetAllRibbonColors(_ sender: NSMenuItem)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStripResetAllRibbonColors(stripView)
  }

  @objc private func laneShowAllAtoms(_ sender: NSMenuItem)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    applyProteinVisibilityChange(in: structure, groupVisibilities: [], leafVisibilities: allLeaves.map{($0, true)}, drawAtoms: true, drawBonds: true, actionName: NSLocalizedString("Show All Atoms", comment: ""))
  }

  @objc private func laneShowAllSidechains(_ sender: NSMenuItem)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, showSidechainsFor: stripView.residues.map{$0.node})
  }

  @objc private func laneHideAllAtoms(_ sender: NSMenuItem)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    if sequenceStripPanel?.stripView.content == .polymer
    {
      applyProteinVisibilityChange(in: structure, groupVisibilities: [], leafVisibilities: [], drawAtoms: false, drawBonds: false, actionName: NSLocalizedString("Hide All Atoms", comment: ""))
    }
    else
    {
      let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
      self.setTileAtomVisibilities(Array(repeating: false, count: allLeaves.count), of: allLeaves, in: structure, actionName: NSLocalizedString("Hide All Atoms", comment: ""))
    }
  }

  @objc private func laneResetAllAtomColors(_ sender: NSMenuItem)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    let atoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map{$0.representedObject}
    guard !atoms.isEmpty else {return}
    self.setColorOverrides(Array(repeating: nil, count: atoms.count), of: atoms, in: structure)
    self.reloadSequenceStripNow()
  }

  // MARK: Building blocks of a material
  // =====================================================================

  func sequenceStripCanAssignBuildingBlocks(_ strip: SequenceStripView) -> Bool
  {
    return sequenceStripStructure?.canAssignBuildingBlocks ?? false
  }

  func sequenceStripAssignBuildingBlocks(_ strip: SequenceStripView)
  {
    guard let structure: Structure = sequenceStripStructure,
          let coordinates: SKBuildingBlockAssigner.Coordinates = structure.buildingBlockCoordinates else {return}

    // the bonds as they are now, including the ones the user changed
    let bonds: [SKBondNode] = structure.bondSetController.bonds.isEmpty ? structure.computeBonds() : structure.bondSetController.bonds
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map{$0.representedObject}
    guard let rootNodes: [SKAtomTreeNode] = SKBuildingBlockAssigner.build(from: asymmetricAtoms, bonds: bonds, materialType: structure.chemicalMaterialType, coordinates: coordinates) else
    {
      // no building blocks to be found
      NSSound.beep()
      return
    }
    self.setAtomTreeRootNodes(rootNodes, selectedNodes: [], of: structure)
  }

  /// Replaces the layout of the atom list. The atoms stay the same atoms; undo puts the very nodes back that were
  /// replaced, so that the actions before this one still find the tree they were recorded for.
  func setAtomTreeRootNodes(_ rootNodes: [SKAtomTreeNode], selectedNodes: Set<SKAtomTreeNode>, of structure: Structure)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    let oldRootNodes: [SKAtomTreeNode] = structure.atomTreeController.rootNodes
    let oldSelectedNodes: Set<SKAtomTreeNode> = structure.atomTreeController.selectedTreeNodes
    project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomTreeRootNodes(oldRootNodes, selectedNodes: oldSelectedNodes, of: structure)})
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(NSLocalizedString("Assign Building Blocks", comment: ""))
    }

    structure.atomTreeController.rootNodes = rootNodes
    structure.atomTreeController.selectedTreeNodes = selectedNodes
    structure.atomTreeController.updateFilteredNodes()
    structure.atomTreeController.tag()
    // the bonds are ordered by the tags of the atoms, which have changed
    SKBuildingBlockAssigner.reorderBonds(of: structure.bondSetController)

    // the atoms are in another order now: the ambient occlusion that was computed per atom no longer fits them
    self.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
    self.reloadData()
    self.redraw()

    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)

    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.updateChangeCount(.changeDone)
  }

  // MARK: Polyhedra row (zeolite/ZIF natural tiling cages and perovskite coordination octahedra)
  // =====================================================================

  private func polyhedraMode(for structure: Structure) -> SequenceStripPolyhedraMode?
  {
    let materialType: SKStructure.MaterialType = structure.chemicalMaterialType
    if SKBuildingBlockAssigner.schemes(for: materialType).contains(.secondaryBuildingUnits)
    {
      return .zeoliteTiles
    }
    switch materialType
    {
    case .zif:
      return .zifTiles
    case .perovskite:
      return .perovskiteOctahedra
    default:
      return nil
    }
  }

  private func updateSequenceStripTiles(for structure: Structure, content: SequenceStripContent, selection: Set<SKAtomTreeNode>, panel: SequenceStripPanel)
  {
    guard content == .atoms,
          let coordinates: SKBuildingBlockAssigner.Coordinates = structure.buildingBlockCoordinates,
          let mode: SequenceStripPolyhedraMode = polyhedraMode(for: structure) else
    {
      panel.setTiles([], signature: "", transitivity: nil, selectedNodes: selection)
      return
    }
    if case .nonPeriodic = coordinates
    {
      panel.setTiles([], signature: "", transitivity: nil, selectedNodes: selection)
      return
    }

    let leafNodes: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    let bondCount: Int = structure.bondSetController.bonds.count

    if let cache: SequenceStripTilingCache = sequenceStripTilingCache,
       cache.matches(structure: structure, mode: mode, atomCount: leafNodes.count, bondCount: bondCount)
    {
      applyCachedPolyhedra(cache, to: structure, leafNodes: leafNodes, selection: selection, panel: panel)
      return
    }

    let asymmetricAtoms: [SKAsymmetricAtom] = leafNodes.map{$0.representedObject}
    let bonds: [SKBondNode] = structure.bondSetController.bonds.isEmpty ? structure.computeBonds() : structure.bondSetController.bonds
    let atomIDs: [ObjectIdentifier] = asymmetricAtoms.map{ObjectIdentifier($0)}
    let cache: SequenceStripTilingCache = SequenceStripTilingCache(
      structureID: ObjectIdentifier(structure),
      mode: mode,
      atomCount: leafNodes.count,
      bondCount: bondCount,
      cellVolume: structure.cell.volume,
      isComputing: true)
    sequenceStripTilingCache = cache

    switch mode
    {
    case .perovskiteOctahedra:
      cache.isComputing = false
      if let mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra = SKCoordinationPolyhedraAssigner.computePerovskiteOctahedra(
           from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
      {
        cache.mappedCoordination = mapped
        cache.tileAtomIDs = mapped.polyhedra.map{$0.asymmetricAtomIndices.compactMap{($0 >= 0 && $0 < atomIDs.count) ? atomIDs[$0] : nil}}
        cache.tileTypeAtomIDs = mapped.polyhedronTypes.map{$0.asymmetricAtomIndices.compactMap{($0 >= 0 && $0 < atomIDs.count) ? atomIDs[$0] : nil}}
        if structure.drawPolyhedra
        {
          self.ensurePolyhedraBuilt(for: structure, cache: cache, forceRebuild: true)
          self.reloadPolyhedraData()
        }
      }
      applyCachedPolyhedra(cache, to: structure, leafNodes: leafNodes, selection: selection, panel: panel)

    case .zeoliteTiles, .zifTiles:
      let extractedNet: SKNaturalTilingAssigner.ExtractedNet? = (mode == .zeoliteTiles)
        ? SKNaturalTilingAssigner.extractNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
        : SKNaturalTilingAssigner.extractZIFNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)

      guard let net: SKNaturalTilingAssigner.ExtractedNet = extractedNet else
      {
        cache.isComputing = false
        panel.setTiles([], signature: "", transitivity: nil, selectedNodes: selection, mode: mode)
        return
      }

      panel.setTiles([], signature: "", transitivity: nil, selectedNodes: selection, mode: mode)

      DispatchQueue.global(qos: .userInitiated).async
      { [weak self, weak structure] in
        let mapped: SKNaturalTilingAssigner.MappedTiling? = SKNaturalTilingAssigner.compute(extractedNet: net)
        DispatchQueue.main.async
        {
          guard let self: RenderTabViewController = self,
                let structure: Structure = structure,
                self.sequenceStripTilingCache === cache else {return}
          cache.isComputing = false
          if let mapped: SKNaturalTilingAssigner.MappedTiling = mapped, mapped.tiling.isSpaceFilling
          {
            cache.mappedTiling = mapped
            cache.tileAtomIDs = mapped.tileAsymmetricAtomIndices.map{$0.compactMap{($0 >= 0 && $0 < atomIDs.count) ? atomIDs[$0] : nil}}
            cache.tileTypeAtomIDs = mapped.tileTypeAsymmetricAtomIndices.map{$0.compactMap{($0 >= 0 && $0 < atomIDs.count) ? atomIDs[$0] : nil}}

            if structure.drawPolyhedra
            {
              self.ensurePolyhedraBuilt(for: structure, cache: cache, forceRebuild: true)
              self.reloadPolyhedraData()
            }
          }
          if self.sequenceStripStructure === structure
          {
            self.reloadSequenceStripNow()
          }
        }
      }
    }
  }

  private func applyCachedPolyhedra(_ cache: SequenceStripTilingCache, to structure: Structure, leafNodes: [SKAtomTreeNode], selection: Set<SKAtomTreeNode>, panel: SequenceStripPanel)
  {
    if structure.drawPolyhedra && !structure.polyhedraMatchesCurrentCellTransform && cache.polyhedronTypeCount > 0
    {
      if ensurePolyhedraBuilt(for: structure, cache: cache, forceRebuild: true)
      {
        self.reloadPolyhedraData()
      }
    }

    if let mapped: SKNaturalTilingAssigner.MappedTiling = cache.mappedTiling
    {
      let tiling: SKNaturalTilingAssigner.NaturalTiling = mapped.tiling
      let items: [SequenceStripTileItem] = buildSequenceStripTileItems(for: structure, tiling: tiling, mode: cache.mode, tileAtomIDs: cache.tileAtomIDs, tileTypeAtomIDs: cache.tileTypeAtomIDs, leafNodes: leafNodes)
      let shows3D: Bool = structure.drawPolyhedra && structure.polyhedraDrawRanges.contains(where: {$0.isVisible})
      panel.setTiles(items, signature: tiling.signature, transitivity: tiling.transitivity, selectedNodes: selection, mode: cache.mode, shows3DPolyhedra: shows3D)
    }
    else if let mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra = cache.mappedCoordination
    {
      let items: [SequenceStripTileItem] = buildSequenceStripCoordinationItems(for: structure, mapped: mapped, polyAtomIDs: cache.tileAtomIDs, polyTypeAtomIDs: cache.tileTypeAtomIDs, leafNodes: leafNodes)
      let shows3D: Bool = structure.drawPolyhedra && structure.polyhedraDrawRanges.contains(where: {$0.isVisible})
      let summary: String = mapped.polyhedronTypes.map{"\($0.countPerUnitCell)× \($0.label)"}.joined(separator: " + ")
      panel.setTiles(items, signature: summary, transitivity: nil, selectedNodes: selection, mode: cache.mode, shows3DPolyhedra: shows3D)
    }
    else
    {
      panel.setTiles([], signature: "", transitivity: nil, selectedNodes: selection, mode: cache.mode)
    }
  }

  @discardableResult
  private func ensurePolyhedraBuilt(for structure: Structure, cache: SequenceStripTilingCache, visibleTypeIndices: Set<Int>? = nil, forceRebuild: Bool = false) -> Bool
  {
    let expectedCount: Int = cache.polyhedronTypeCount
    guard expectedCount > 0 else {return false}
    if !forceRebuild && !structure.polyhedraVertices.isEmpty && structure.polyhedraDrawRanges.count == expectedCount && structure.polyhedraMatchesCurrentCellTransform
    {
      return false
    }
    let existingColors: [NSColor]? = (structure.polyhedraDrawRanges.count == expectedCount)
      ? structure.polyhedraDrawRanges.map{NSColor(calibratedRed: CGFloat($0.color.x), green: CGFloat($0.color.y), blue: CGFloat($0.color.z), alpha: 1.0)}
      : nil
    let existingVisible: Set<Int>? = visibleTypeIndices ?? ((structure.polyhedraDrawRanges.count == expectedCount)
      ? Set(structure.polyhedraDrawRanges.indices.filter{structure.polyhedraDrawRanges[$0].isVisible})
      : nil)
    if let mapped: SKNaturalTilingAssigner.MappedTiling = cache.mappedTiling
    {
      structure.setNaturalTilingPolyhedra(mapped, colors: existingColors, visibleTypeIndices: existingVisible)
      return true
    }
    if let mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra = cache.mappedCoordination
    {
      structure.setCoordinationPolyhedra(mapped, colors: existingColors, visibleTypeIndices: existingVisible)
      return true
    }
    return false
  }

  private func buildSequenceStripTileItems(for structure: Structure, tiling: SKNaturalTilingAssigner.NaturalTiling, mode: SequenceStripPolyhedraMode, tileAtomIDs: [[ObjectIdentifier]], tileTypeAtomIDs: [[ObjectIdentifier]], leafNodes: [SKAtomTreeNode]) -> [SequenceStripTileItem]
  {
    var nodeOfAtomID: [ObjectIdentifier: SKAtomTreeNode] = [:]
    nodeOfAtomID.reserveCapacity(leafNodes.count)
    for leaf in leafNodes
    {
      nodeOfAtomID[ObjectIdentifier(leaf.representedObject)] = leaf
    }

    var items: [SequenceStripTileItem] = []
    items.reserveCapacity(tiling.tileTypes.count)
    let vertexUnitLabel: String = (mode == .zifTiles) ? "M" : "T"

    for (typeIdx, tileType) in tiling.tileTypes.enumerated()
    {
      let labelBody: String
      if let code: String = tileType.knownCode
      {
        labelBody = "\(code) \(tileType.faceSymbol)"
      }
      else
      {
        labelBody = tileType.faceSymbol
      }
      let title: String = "\(tileType.countPerUnitCell)× \(labelBody)"
      let detail: String = String(format: "%@ — %d/cell, %d %@, %d faces, %.0f Å³", labelBody, tileType.countPerUnitCell, tileType.vertexCount, vertexUnitLabel, tileType.faceCount, tileType.averageVolume)

      let typeNodes: Set<SKAtomTreeNode> = Set(tileTypeAtomIDs[typeIdx].compactMap{nodeOfAtomID[$0]})
      let instanceNodeSets: [Set<SKAtomTreeNode>] = tileType.tileIndices.map{tileIdx in
        Set(tileAtomIDs[tileIdx].compactMap{nodeOfAtomID[$0]})
      }
      let firstSet: Set<SKAtomTreeNode>? = instanceNodeSets.first
      let hasDistinctInstances: Bool = instanceNodeSets.contains(where: {$0 != firstSet})

      let accent: NSColor
      let isPolyVisible: Bool
      if typeIdx < structure.polyhedraDrawRanges.count
      {
        let c: SIMD4<Float> = structure.polyhedraDrawRanges[typeIdx].color
        accent = NSColor(calibratedRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1.0)
        isPolyVisible = structure.drawPolyhedra && structure.polyhedraDrawRanges[typeIdx].isVisible
      }
      else
      {
        accent = Structure.defaultTilePolyhedronColor(at: typeIdx)
        isPolyVisible = false
      }

      items.append(SequenceStripTileItem(
        tileTypeIndex: typeIdx,
        title: title,
        detail: detail,
        nodes: typeNodes,
        instanceNodes: instanceNodeSets,
        hasDistinctInstances: hasDistinctInstances,
        accentColor: accent,
        isPolyhedronVisible: isPolyVisible
      ))
    }
    return items
  }

  private func buildSequenceStripCoordinationItems(for structure: Structure, mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra, polyAtomIDs: [[ObjectIdentifier]], polyTypeAtomIDs: [[ObjectIdentifier]], leafNodes: [SKAtomTreeNode]) -> [SequenceStripTileItem]
  {
    var nodeOfAtomID: [ObjectIdentifier: SKAtomTreeNode] = [:]
    nodeOfAtomID.reserveCapacity(leafNodes.count)
    for leaf in leafNodes
    {
      nodeOfAtomID[ObjectIdentifier(leaf.representedObject)] = leaf
    }

    var items: [SequenceStripTileItem] = []
    items.reserveCapacity(mapped.polyhedronTypes.count)

    for (typeIdx, polyType) in mapped.polyhedronTypes.enumerated()
    {
      let title: String = "\(polyType.countPerUnitCell)× \(polyType.label)"
      let detail: String = String(format: "%@ — %d/cell, %.2f Å, %.1f Å³", polyType.label, polyType.countPerUnitCell, polyType.averageBondLength, polyType.averageVolume)

      let typeNodes: Set<SKAtomTreeNode> = Set(polyTypeAtomIDs[typeIdx].compactMap{nodeOfAtomID[$0]})
      let instanceNodeSets: [Set<SKAtomTreeNode>] = polyType.polyhedronIndices.map{polyIdx in
        Set(polyAtomIDs[polyIdx].compactMap{nodeOfAtomID[$0]})
      }
      let firstSet: Set<SKAtomTreeNode>? = instanceNodeSets.first
      let hasDistinctInstances: Bool = instanceNodeSets.contains(where: {$0 != firstSet})

      let accent: NSColor
      let isPolyVisible: Bool
      if typeIdx < structure.polyhedraDrawRanges.count
      {
        let c: SIMD4<Float> = structure.polyhedraDrawRanges[typeIdx].color
        accent = NSColor(calibratedRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1.0)
        isPolyVisible = structure.drawPolyhedra && structure.polyhedraDrawRanges[typeIdx].isVisible
      }
      else
      {
        accent = Structure.defaultTilePolyhedronColor(at: typeIdx)
        isPolyVisible = false
      }

      items.append(SequenceStripTileItem(
        tileTypeIndex: typeIdx,
        title: title,
        detail: detail,
        nodes: typeNodes,
        instanceNodes: instanceNodeSets,
        hasDistinctInstances: hasDistinctInstances,
        accentColor: accent,
        isPolyhedronVisible: isPolyVisible
      ))
    }
    return items
  }

  // MARK: SequenceStripTilesViewDelegate
  // =====================================================================

  func sequenceStripTiles(_ view: SequenceStripTilesView, select nodes: Set<SKAtomTreeNode>)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, select: nodes)
    sequenceStripPanel?.stripView.setSelectedNodes(nodes)
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, isolate nodes: Set<SKAtomTreeNode>, actionTitle: String)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    let newVisibilities: [Bool] = allLeaves.map{nodes.contains($0)}
    self.setTileAtomVisibilities(newVisibilities, of: allLeaves, in: structure, actionName: actionTitle)
  }

  func sequenceStripTilesShowAllAtoms(_ view: SequenceStripTilesView)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    self.setTileAtomVisibilities(Array(repeating: true, count: allLeaves.count), of: allLeaves, in: structure, actionName: NSLocalizedString("Show All Atoms", comment: ""))
  }

  private func setTileAtomVisibilities(_ visibilities: [Bool], of leafNodes: [SKAtomTreeNode], in structure: Structure, actionName: String)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    let oldVisibilities: [Bool] = leafNodes.map{$0.representedObject.isVisible}
    project.undoManager.registerUndo(withTarget: self, handler: {$0.setTileAtomVisibilities(oldVisibilities, of: leafNodes, in: structure, actionName: actionName)})
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    for (leaf, visible) in zip(leafNodes, visibilities)
    {
      leaf.representedObject.isVisible = visible
    }

    structure.atomTreeController.tag()
    self.reloadData()
    self.reloadVisibility()
    self.redraw()

    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)

    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.updateChangeCount(.changeDone)
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, pickColorFor nodes: [SKAtomTreeNode])
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, pickColor: .atomColor, for: nodes)
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, resetColorFor nodes: [SKAtomTreeNode])
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, resetColor: .atomColor, for: nodes)
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, hover text: String)
  {
    sequenceStripPanel?.setHoverText(text)
  }

  func sequenceStripTilesPolyhedraState(_ view: SequenceStripTilesView) -> (isDrawing: Bool, opacity: Double, clipToUnitCell: Bool)
  {
    guard let structure: Structure = sequenceStripStructure else {return (false, 0.35, false)}
    let isDrawing: Bool = structure.drawPolyhedra && structure.polyhedraDrawRanges.contains(where: {$0.isVisible})
    return (isDrawing, structure.polyhedraOpacity, structure.polyhedraClipToUnitCell)
  }

  func sequenceStripTilesToggleAllPolyhedra(_ view: SequenceStripTilesView)
  {
    guard let structure: Structure = sequenceStripStructure,
          let cache: SequenceStripTilingCache = sequenceStripTilingCache,
          cache.polyhedronTypeCount > 0 else {return}

    let currentlyDrawing: Bool = structure.drawPolyhedra && structure.polyhedraDrawRanges.contains(where: {$0.isVisible})
    if currentlyDrawing
    {
      structure.drawPolyhedra = false
      self.redraw()
    }
    else
    {
      let rebuilt: Bool = ensurePolyhedraBuilt(for: structure, cache: cache)
      for idx in structure.polyhedraDrawRanges.indices
      {
        structure.polyhedraDrawRanges[idx].isVisible = true
      }
      structure.drawPolyhedra = true
      if rebuilt
      {
        self.reloadPolyhedraData()
      }
      else
      {
        self.redraw()
      }
    }
    self.reloadSequenceStripNow()
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, togglePolyhedronForType typeIndex: Int)
  {
    guard let structure: Structure = sequenceStripStructure,
          let cache: SequenceStripTilingCache = sequenceStripTilingCache,
          typeIndex >= 0, typeIndex < cache.polyhedronTypeCount else {return}

    let rebuilt: Bool
    if !structure.drawPolyhedra
    {
      // Turning on a single polyhedron type while 3D polyhedra are globally off shows only that type.
      rebuilt = ensurePolyhedraBuilt(for: structure, cache: cache, visibleTypeIndices: [typeIndex])
      for idx in structure.polyhedraDrawRanges.indices
      {
        structure.polyhedraDrawRanges[idx].isVisible = (idx == typeIndex)
      }
      structure.drawPolyhedra = true
    }
    else
    {
      rebuilt = ensurePolyhedraBuilt(for: structure, cache: cache)
      structure.polyhedraDrawRanges[typeIndex].isVisible.toggle()
      if !structure.polyhedraDrawRanges.contains(where: {$0.isVisible})
      {
        structure.drawPolyhedra = false
      }
    }

    if rebuilt
    {
      self.reloadPolyhedraData()
    }
    else
    {
      self.redraw()
    }
    self.reloadSequenceStripNow()
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, isolatePolyhedronForType typeIndex: Int)
  {
    guard let structure: Structure = sequenceStripStructure,
          let cache: SequenceStripTilingCache = sequenceStripTilingCache,
          typeIndex >= 0, typeIndex < cache.polyhedronTypeCount else {return}

    let rebuilt: Bool = ensurePolyhedraBuilt(for: structure, cache: cache, visibleTypeIndices: [typeIndex])
    for idx in structure.polyhedraDrawRanges.indices
    {
      structure.polyhedraDrawRanges[idx].isVisible = (idx == typeIndex)
    }
    structure.drawPolyhedra = true
    if rebuilt
    {
      self.reloadPolyhedraData()
    }
    else
    {
      self.redraw()
    }
    self.reloadSequenceStripNow()
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, pickPolyhedronColorForType typeIndex: Int)
  {
    guard let structure: Structure = sequenceStripStructure,
          let cache: SequenceStripTilingCache = sequenceStripTilingCache,
          typeIndex >= 0, typeIndex < cache.polyhedronTypeCount else {return}

    let rebuilt: Bool = ensurePolyhedraBuilt(for: structure, cache: cache)
    if rebuilt
    {
      self.reloadPolyhedraData()
    }

    let current: SIMD4<Float> = structure.polyhedraDrawRanges[typeIndex].color
    let initialColor: NSColor = NSColor(calibratedRed: CGFloat(current.x), green: CGFloat(current.y), blue: CGFloat(current.z), alpha: 1.0)
    let isStillValid: () -> Bool = { [weak self, weak structure] in
      return structure != nil && self?.sequenceStripStructure === structure && typeIndex < (structure?.polyhedraDrawRanges.count ?? 0)
    }

    AtomColorPicker.run(in: self.view, initialColor: initialColor, isStillValid: isStillValid,
      apply: { [weak self, weak structure] color, _ in
        guard let self: RenderTabViewController = self,
              let structure: Structure = structure,
              typeIndex < structure.polyhedraDrawRanges.count else {return}
        structure.polyhedraDrawRanges[typeIndex].color = SIMD4<Float>(color: color)
        if !structure.drawPolyhedra
        {
          structure.drawPolyhedra = true
          structure.polyhedraDrawRanges[typeIndex].isVisible = true
        }
        self.redraw()
        self.reloadSequenceStripNow()
      })
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, resetPolyhedronColorForType typeIndex: Int)
  {
    guard let structure: Structure = sequenceStripStructure,
          typeIndex >= 0, typeIndex < structure.polyhedraDrawRanges.count else {return}
    structure.polyhedraDrawRanges[typeIndex].color = SIMD4<Float>(color: Structure.defaultTilePolyhedronColor(at: typeIndex))
    self.redraw()
    self.reloadSequenceStripNow()
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, setPolyhedraOpacity opacity: Double)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    structure.polyhedraOpacity = max(0.05, min(1.0, opacity))
    self.redraw()
  }

  func sequenceStripTilesTogglePolyhedraClipToUnitCell(_ view: SequenceStripTilesView)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    structure.polyhedraClipToUnitCell.toggle()
    self.reloadPolyhedraData()
  }
}
