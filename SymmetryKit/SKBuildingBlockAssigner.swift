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

import Cocoa
import simd

// Lays the atoms of a structure out as its building blocks. What a building block is depends on the material:
//   - metal-organic frameworks: metal nodes and organic linkers, cut at the bonds between them
//   - zeolites: secondary building units, with the oxygens that link two units apart
//   - covalent organic frameworks: nodes and linkers, cut at the bonds between ring systems
//   - perovskites: the A, B and X sites
//   - molecular crystals, ionic liquids, carbons, layered materials: the molecules, ions, chains, tubes and layers
//     that the structure falls apart into
// Each of these is a scheme that sorts the atoms of the unit cell into blocks, from the bond graph of the cell
// (`SKBondGraph`). The material type says which schemes are tried, see `schemes(for:)`.
//
// The atom tree holds the symmetry-unique atoms, so there is one group per building block that symmetry does not map
// onto another one: IRMOF-1 has one metal node and one linker in Fm-3m, and 8 metal nodes and 24 linkers in P1.
// Several building blocks of the same role and formula are gathered in a group of that kind ("Linker C8H4O4").

/// What a building block is: its role ("Linker"), and what tells it from other blocks with that role ("C8H4O4")
public struct SKBuildingBlockLabel: Hashable
{
  public let title: String
  public let name: String
  /// the order in the atom list: what the structure is built of first, guests last
  public let order: Int
  /// the name in words ("5-ring with a branch"), also shown with each of several blocks of this kind
  public let detail: String

  public init(title: String, name: String, order: Int, detail: String = "")
  {
    self.detail = detail
    self.title = title
    self.name = name
    self.order = order
  }
}

/// The atoms of the cell sorted into building blocks: the atoms of each block, and what the block is
public struct SKBuildingBlocks
{
  public var componentAtoms: [[Int]]
  public var labels: [SKBuildingBlockLabel?]

  public init(componentAtoms: [[Int]] = [], labels: [SKBuildingBlockLabel?] = [])
  {
    self.componentAtoms = componentAtoms
    self.labels = labels
  }

  mutating func append(_ atoms: [Int], _ label: SKBuildingBlockLabel)
  {
    componentAtoms.append(atoms)
    labels.append(label)
  }
}

/// The bonds between the atoms of the unit cell
public struct SKBondGraph
{
  /// a neighbor, with the cell it is in relative to the cell of the atom
  public typealias Neighbor = (index: Int, shift: SIMD3<Int32>)

  public let atomicNumbers: [Int]
  public let neighbors: [[Neighbor]]
  /// atoms that symmetry maps onto each other have the same class
  public let symmetryClass: [Int]

  public var count: Int {return atomicNumbers.count}

  public init(atomicNumbers: [Int], neighbors: [[Neighbor]], symmetryClass: [Int])
  {
    self.atomicNumbers = atomicNumbers
    self.neighbors = neighbors
    self.symmetryClass = symmetryClass
  }

  /// Not metals
  static let nonmetalAtomicNumbers: Set<Int> = [1, 2, 5, 6, 7, 8, 9, 10, 14, 15, 16, 17, 18, 33, 34, 35, 36, 52, 53, 54, 85, 86]

  /// A connected piece of the structure, and the number of directions it repeats in: 0 for a molecule, 1 for a chain,
  /// 2 for a layer, 3 for a framework
  struct Piece
  {
    let atoms: [Int]
    let periodicity: Int
  }

  /// The connected pieces of a part of the structure; bonds to atoms outside that part are left out
  func pieces(of isIncluded: [Bool]) -> [Piece]
  {
    var pieces: [Piece] = []
    var isVisited: [Bool] = Array(repeating: false, count: count)
    var cell: [SIMD3<Int32>] = Array(repeating: SIMD3<Int32>(0, 0, 0), count: count)
    for seed in 0..<count where isIncluded[seed] && !isVisited[seed]
    {
      var members: [Int] = [seed]
      isVisited[seed] = true
      // the lattice vectors along which the piece is bonded to its own image
      var basis: [SIMD3<Int>] = []
      var next: Int = 0
      while next < members.count
      {
        let index: Int = members[next]
        next += 1
        for neighbor in neighbors[index] where isIncluded[neighbor.index]
        {
          if !isVisited[neighbor.index]
          {
            isVisited[neighbor.index] = true
            cell[neighbor.index] = cell[index] &+ neighbor.shift
            members.append(neighbor.index)
          }
          else if basis.count < 3
          {
            let difference: SIMD3<Int32> = cell[index] &+ neighbor.shift &- cell[neighbor.index]
            let vector: SIMD3<Int> = SIMD3<Int>(Int(difference.x), Int(difference.y), Int(difference.z))
            func cross(_ a: SIMD3<Int>, _ b: SIMD3<Int>) -> SIMD3<Int>
            {
              return SIMD3<Int>(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
            }
            let isIndependent: Bool
            switch basis.count
            {
            case 0: isIndependent = vector != SIMD3<Int>(0, 0, 0)
            case 1: isIndependent = cross(basis[0], vector) != SIMD3<Int>(0, 0, 0)
            default:
              let normal: SIMD3<Int> = cross(basis[0], basis[1])
              isIndependent = normal.x * vector.x + normal.y * vector.y + normal.z * vector.z != 0
            }
            if isIndependent
            {
              basis.append(vector)
            }
          }
        }
      }
      pieces.append(Piece(atoms: members, periodicity: basis.count))
    }
    return pieces
  }
}

public enum SKBuildingBlockAssigner
{
  /// A way to sort the atoms of a structure into building blocks
  public enum Scheme
  {
    /// the secondary building units of a zeolite
    case secondaryBuildingUnits
    /// the composite building units of a zeolite
    case compositeBuildingUnits
    /// the metal nodes and linkers of a metal-organic framework
    case metalOrganic
    /// the nodes and linkers of a covalent organic framework
    case covalentOrganic
    /// the A, B and X sites of a perovskite
    case perovskite
    /// the molecules, ions, chains, tubes and layers that the structure falls apart into
    case pieces
  }

  /// The schemes that are tried for a material, in this order; the first one that applies is taken. No schemes: the
  /// material has no building blocks (an alloy, a glass), or has its own layout (a protein).
  public static func schemes(for materialType: SKStructure.MaterialType) -> [Scheme]
  {
    switch materialType
    {
    case .zeolite, .silica, .aluminosilicate, .aluminophosphate, .metallophosphate, .silicoaluminophosphate:
      // a framework with silicon in it passes for a zeolite by its elements, also when it is an organic one
      return [.secondaryBuildingUnits, .compositeBuildingUnits, .covalentOrganic, .pieces]
    case .mof, .zif:
      return [.metalOrganic, .pieces]
    case .cof, .paf, .pim:
      return [.covalentOrganic, .pieces]
    case .perovskite:
      return [.perovskite, .pieces]
    case .molecule, .molecularCrystal, .hof, .ionicLiquid, .carbon, .polymer, .clay, .oxide:
      return [.pieces]
    case .unspecified:
      return [.secondaryBuildingUnits, .compositeBuildingUnits, .metalOrganic, .covalentOrganic, .pieces]
    case .protein, .dnaRna, .alloy, .glass:
      return []
    }
  }

  /// Where the positions of the atoms are. This tells in which cell the atom at the other end of a bond is.
  public enum Coordinates
  {
    /// fractional positions in the unit cell (a crystal)
    case fractional
    /// Cartesian positions in this unit cell (a molecular crystal)
    case cartesian(SKCell)
    /// Cartesian positions without periodicity (a molecule)
    case nonPeriodic
  }

  /// Whether the atom tree is laid out in building blocks
  public static func hasBuildingBlocks(_ controller: SKAtomTreeController) -> Bool
  {
    return controller.rootNodes.contains(where: {$0.groupKind == .buildingBlockKind || $0.groupKind == .buildingBlock})
  }

  /// Sorts the atoms of the tree, however they are grouped now, into the building blocks that the bonds give.
  /// Returns `false`, and leaves the atom tree as it is, when the structure does not come apart (see `build`).
  @discardableResult
  public static func assignBuildingBlocks(in controller: SKAtomTreeController, bonds: [SKBondNode], materialType: SKStructure.MaterialType, coordinates: Coordinates = .fractional) -> Bool
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = controller.flattenedLeafNodes().map{$0.representedObject}
    guard let rootNodes: [SKAtomTreeNode] = build(from: asymmetricAtoms, bonds: bonds, materialType: materialType, coordinates: coordinates) else {return false}
    controller.rootNodes = rootNodes
    controller.tag()
    return true
  }

  /// Sorts the atoms into building blocks from the bonds of the bond set, and puts the bond set in order again.
  @discardableResult
  public static func assignBuildingBlocks(in controller: SKAtomTreeController, bondSetController: SKBondSetController, materialType: SKStructure.MaterialType, coordinates: Coordinates = .fractional) -> Bool
  {
    guard assignBuildingBlocks(in: controller, bonds: bondSetController.bonds, materialType: materialType, coordinates: coordinates) else {return false}
    reorderBonds(of: bondSetController)
    return true
  }

  /// The atoms are in another order and have other tags. A bond set is ordered by those tags (the atoms within a bond,
  /// and the bonds among each other), so it is put together again from the same bonds; their type and visibility are kept.
  public static func reorderBonds(of bondSetController: SKBondSetController)
  {
    var previousBonds: [Set<ObjectIdentifier>: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = [:]
    for asymmetricBond in bondSetController.arrangedObjects
    {
      previousBonds[[ObjectIdentifier(asymmetricBond.atom1), ObjectIdentifier(asymmetricBond.atom2)]] = asymmetricBond
    }

    bondSetController.bonds = bondSetController.bonds.map{bond in
      let reorderedBond: SKBondNode = SKBondNode(atom1: bond.atom1, atom2: bond.atom2, boundaryType: bond.boundaryType)
      reorderedBond.bondOrder = bond.bondOrder
      return reorderedBond
    }
    for index in bondSetController.arrangedObjects.indices
    {
      let asymmetricBond: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom> = bondSetController.arrangedObjects[index]
      if let previousBond: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom> = previousBonds[[ObjectIdentifier(asymmetricBond.atom1), ObjectIdentifier(asymmetricBond.atom2)]]
      {
        bondSetController.arrangedObjects[index].isVisible = previousBond.isVisible
        bondSetController.arrangedObjects[index].bondType = previousBond.bondType
      }
    }
    bondSetController.selectedObjects = []
    bondSetController.tag()
  }

  /// Builds the periodic bond graph from asymmetric atoms and bonds, or nil when there are no copy atoms.
  public static func buildGraph(from asymmetricAtoms: [SKAsymmetricAtom], bonds: [SKBondNode], coordinates: Coordinates = .fractional) -> (graph: SKBondGraph, atoms: [SKAtomCopy], indexOfAsymmetricAtom: [ObjectIdentifier: Int])?
  {
    let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    guard !atoms.isEmpty else {return nil}

    var indexOfAtom: [ObjectIdentifier: Int] = [:]
    indexOfAtom.reserveCapacity(atoms.count)
    for (index, atom) in atoms.enumerated()
    {
      indexOfAtom[ObjectIdentifier(atom)] = index
    }

    var neighbors: [[SKBondGraph.Neighbor]] = Array(repeating: [], count: atoms.count)
    for bond in bonds
    {
      guard let index1: Int = indexOfAtom[ObjectIdentifier(bond.atom1)],
            let index2: Int = indexOfAtom[ObjectIdentifier(bond.atom2)], index1 != index2 else {continue}
      // the bond is to the nearest image
      let shift: SIMD3<Int32>
      switch coordinates
      {
      case .fractional:
        let separation: SIMD3<Double> = atoms[index2].position - atoms[index1].position
        shift = SIMD3<Int32>(Int32(-separation.x.rounded()), Int32(-separation.y.rounded()), Int32(-separation.z.rounded()))
      case let .cartesian(cell):
        let separation: SIMD3<Double> = cell.convertToFractional(atoms[index2].position - atoms[index1].position)
        shift = SIMD3<Int32>(Int32(-separation.x.rounded()), Int32(-separation.y.rounded()), Int32(-separation.z.rounded()))
      case .nonPeriodic:
        shift = SIMD3<Int32>(0, 0, 0)
      }
      neighbors[index1].append((index2, shift))
      neighbors[index2].append((index1, SIMD3<Int32>(0, 0, 0) &- shift))
    }

    let atomicNumbers: [Int] = atoms.map{$0.asymmetricParentAtom.elementIdentifier}

    var indexOfAsymmetricAtom: [ObjectIdentifier: Int] = [:]
    for (index, asymmetricAtom) in asymmetricAtoms.enumerated()
    {
      indexOfAsymmetricAtom[ObjectIdentifier(asymmetricAtom)] = index
    }
    // atoms that symmetry maps onto each other have the same class
    let symmetryClass: [Int] = atoms.indices.map{indexOfAsymmetricAtom[ObjectIdentifier(atoms[$0].asymmetricParentAtom)] ?? (asymmetricAtoms.count + $0)}

    let graph: SKBondGraph = SKBondGraph(atomicNumbers: atomicNumbers, neighbors: neighbors, symmetryClass: symmetryClass)
    return (graph: graph, atoms: atoms, indexOfAsymmetricAtom: indexOfAsymmetricAtom)
  }

  /// The groups of building blocks, or nil when none of the schemes of the material applies to the structure.
  /// The atoms keep their order within a group.
  public static func build(from asymmetricAtoms: [SKAsymmetricAtom], bonds: [SKBondNode], materialType: SKStructure.MaterialType, coordinates: Coordinates = .fractional) -> [SKAtomTreeNode]?
  {
    let schemes: [Scheme] = schemes(for: materialType)
    return build(from: asymmetricAtoms, bonds: bonds, schemes: schemes, materialType: materialType, coordinates: coordinates)
  }

  /// The groups of building blocks using an explicit list of schemes to try in order.
  public static func build(from asymmetricAtoms: [SKAsymmetricAtom], bonds: [SKBondNode], schemes: [Scheme], materialType: SKStructure.MaterialType = .unspecified, coordinates: Coordinates = .fractional) -> [SKAtomTreeNode]?
  {
    guard !schemes.isEmpty else {return nil}
    guard let built = buildGraph(from: asymmetricAtoms, bonds: bonds, coordinates: coordinates) else {return nil}
    let graph: SKBondGraph = built.graph
    let atoms: [SKAtomCopy] = built.atoms
    let indexOfAsymmetricAtom: [ObjectIdentifier: Int] = built.indexOfAsymmetricAtom

    var assigned: SKBuildingBlocks? = nil
    for scheme in schemes
    {
      switch scheme
      {
      case .secondaryBuildingUnits: assigned = secondaryBuildingUnits(graph)
      case .compositeBuildingUnits: assigned = compositeBuildingUnits(graph)
      case .metalOrganic: assigned = metalNodesAndLinkers(graph)
      case .covalentOrganic: assigned = covalentNodesAndLinkers(graph)
      case .perovskite: assigned = perovskiteSites(graph)
      case .pieces: assigned = pieces(graph, materialType: materialType)
      }
      if assigned != nil {break}
    }
    guard let blocks: SKBuildingBlocks = assigned else {return nil}

    // the symmetry-unique atoms take the building block of their copies. Building blocks that share a
    //    symmetry-unique atom are mapped onto each other by symmetry: they are one group of the atom tree.
    var parent: [Int] = Array(asymmetricAtoms.indices)
    func root(_ index: Int) -> Int
    {
      var index: Int = index
      while parent[index] != index
      {
        parent[index] = parent[parent[index]]
        index = parent[index]
      }
      return index
    }
    var labelOfAsymmetricAtom: [SKBuildingBlockLabel?] = Array(repeating: nil, count: asymmetricAtoms.count)
    for (identifier, members) in blocks.componentAtoms.enumerated() where !members.isEmpty
    {
      var first: Int? = nil
      for member in members
      {
        guard let index: Int = indexOfAsymmetricAtom[ObjectIdentifier(atoms[member].asymmetricParentAtom)] else {continue}
        if labelOfAsymmetricAtom[index] == nil
        {
          labelOfAsymmetricAtom[index] = blocks.labels[identifier]
        }
        if let first: Int = first
        {
          parent[root(index)] = root(first)
        }
        else
        {
          first = index
        }
      }
    }

    // the building blocks in the order of their first atom, gathered per kind
    var kindOrder: [SKBuildingBlockLabel] = []
    var blocksOfKind: [SKBuildingBlockLabel: [Int]] = [:]
    var atomsOfBlock: [Int: [SKAsymmetricAtom]] = [:]
    var otherAtoms: [SKAsymmetricAtom] = []
    for (index, asymmetricAtom) in asymmetricAtoms.enumerated()
    {
      guard let label: SKBuildingBlockLabel = labelOfAsymmetricAtom[index] else
      {
        // an atom without a copy in the cell (a duplicate of another atom)
        otherAtoms.append(asymmetricAtom)
        continue
      }
      let block: Int = root(index)
      if atomsOfBlock[block] == nil
      {
        if blocksOfKind[label] == nil
        {
          kindOrder.append(label)
        }
        blocksOfKind[label, default: []].append(block)
      }
      atomsOfBlock[block, default: []].append(asymmetricAtom)
    }

    guard !kindOrder.isEmpty else {return nil}

    var rootNodes: [SKAtomTreeNode] = []
    // nodes first, then linkers, coordinated groups and guests; within a role in the order of the atoms
    for label in kindOrder.enumerated().sorted(by: {($0.element.order, $0.offset) < ($1.element.order, $1.offset)}).map({$0.element})
    {
      let blocks: [Int] = blocksOfKind[label] ?? []
      let detail: String = label.detail.isEmpty ? "" : " (\(label.detail))"
      let kindName: String = (label.name.isEmpty ? label.title : "\(label.title) \(label.name)") + detail
      if blocks.count == 1
      {
        rootNodes.append(makeGroupNode(displayName: kindName, groupKind: .buildingBlock, atoms: atomsOfBlock[blocks[0]] ?? []))
      }
      else
      {
        let kindNode: SKAtomTreeNode = makeGroupNode(displayName: kindName, groupKind: .buildingBlockKind, atoms: [])
        for (number, block) in blocks.enumerated()
        {
          makeGroupNode(displayName: "\(label.title) \(number + 1)" + detail, groupKind: .buildingBlock, atoms: atomsOfBlock[block] ?? []).append(inParent: kindNode)
        }
        rootNodes.append(kindNode)
      }
    }
    if !otherAtoms.isEmpty
    {
      rootNodes.append(makeGroupNode(displayName: "Other", groupKind: .custom, atoms: otherAtoms))
    }
    return rootNodes
  }

  // MARK: Pieces
  // =====================================================================

  /// The molecules, ions, chains (tubes) and layers that the structure falls apart into, with what is left of a
  /// framework as one block. Nil when the structure is one piece, or when nothing is bonded (a salt, a metal).
  static func pieces(_ graph: SKBondGraph, materialType: SKStructure.MaterialType) -> SKBuildingBlocks?
  {
    let pieces: [SKBondGraph.Piece] = graph.pieces(of: Array(repeating: true, count: graph.count))
    guard pieces.count >= 2, pieces.contains(where: {$0.atoms.count >= 2}) else {return nil}

    var blocks: SKBuildingBlocks = SKBuildingBlocks()
    for piece in pieces
    {
      let title: String
      let order: Int
      switch piece.periodicity
      {
      case 3: (title, order) = ("Framework", 0)
      case 2: (title, order) = ("Layer", 0)
      case 1: (title, order) = (materialType == .carbon ? "Tube" : "Chain", 0)
      default:
        if materialType == .ionicLiquid
        {
          (title, order) = ("Ion", 1)
        }
        else
        {
          (title, order) = piece.atoms.count == 1 ? ("Atom", 2) : ("Molecule", 1)
        }
      }
      blocks.append(piece.atoms, SKBuildingBlockLabel(title: title, name: formula(of: piece.atoms.map{graph.atomicNumbers[$0]}), order: order))
    }
    return blocks
  }

  // MARK: The tree
  // =====================================================================

  /// The formula of a block: carbon and hydrogen first when there is carbon, otherwise the metals first; the other elements in alphabetical order
  static func formula(of atomicNumbers: [Int]) -> String
  {
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    var counts: [String: Int] = [:]
    for atomicNumber in atomicNumbers
    {
      let symbol: String = (atomicNumber >= 0 && atomicNumber < elements.count) ? elements[atomicNumber].chemicalSymbol : "?"
      counts[symbol, default: 0] += 1
    }

    var symbols: [String] = counts.keys.sorted()
    if counts["C"] != nil
    {
      symbols = ["C"] + (counts["H"] != nil ? ["H"] : []) + symbols.filter{$0 != "C" && $0 != "H"}
    }
    else
    {
      let metals: Set<String> = Set(atomicNumbers.filter{!SKBondGraph.nonmetalAtomicNumbers.contains($0) && $0 >= 0 && $0 < elements.count}.map{elements[$0].chemicalSymbol})
      symbols = symbols.filter{metals.contains($0)} + symbols.filter{!metals.contains($0)}
    }
    return symbols.map{counts[$0] == 1 ? $0 : "\($0)\(counts[$0] ?? 0)"}.joined()
  }

  private static func makeGroupNode(displayName: String, groupKind: SKAtomTreeGroupKind, atoms: [SKAsymmetricAtom]) -> SKAtomTreeNode
  {
    let containerAtom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: displayName,
                                                           elementId: 0,
                                                           uniqueForceFieldName: "C",
                                                           position: SIMD3<Double>(0.0, 0.0, 0.0),
                                                           charge: 0.0,
                                                           color: NSColor.black,
                                                           drawRadius: 0.0,
                                                           bondDistanceCriteria: 0.0,
                                                           occupancy: 1.0)
    containerAtom.symmetryType = .container
    let groupNode: SKAtomTreeNode = SKAtomTreeNode(name: displayName, representedObject: containerAtom, isGroup: true, groupKind: groupKind)
    for atom in atoms
    {
      SKAtomTreeNode(representedObject: atom).append(inParent: groupNode)
    }
    return groupNode
  }
}
