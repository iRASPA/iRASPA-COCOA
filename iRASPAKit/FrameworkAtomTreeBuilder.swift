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
import SymmetryKit

// Lays the atoms of a metal-organic framework out as its building blocks: metal nodes, organic linkers, groups that are
// coordinated to a single node, and guests. The typing works on the bond graph of the unit cell:
//   1. the metals, and the atoms that only bridge metals (oxo, hydroxo, halide), form the metal nodes
//   2. the bonds between a node and anything else are cut; what remains connected is an organic fragment
//   3. a fragment that was bonded to two or more nodes is a linker, to one node a coordinated group, to none a guest
// Nodes are counted with their periodic image, so that a linker between a node and the image of that node is a linker.
// The atom tree holds the symmetry-unique atoms, so there is one group per building block that symmetry does not map
// onto another one: IRMOF-1 has one metal node and one linker in Fm-3m, and 8 metal nodes and 24 linkers in P1.
// Several building blocks of the same role and formula are gathered in a group of that kind ("Linker C8H4O4").

public enum FrameworkAtomTreeBuilder
{
  public enum BuildingBlock: Int
  {
    case node = 0
    case linker = 1
    case coordinated = 2
    case guest = 3

    var title: String
    {
      switch self
      {
      case .node: return "Metal node"
      case .linker: return "Linker"
      case .coordinated: return "Coordinated"
      case .guest: return "Guest"
      }
    }
  }

  /// Not metals: these never start a metal node.
  private static let nonmetalAtomicNumbers: Set<Int> = [1, 2, 5, 6, 7, 8, 9, 10, 14, 15, 16, 17, 18, 33, 34, 35, 36, 52, 53, 54, 85, 86]

  private struct Label: Hashable
  {
    let buildingBlock: BuildingBlock
    let formula: String
  }

  /// Replaces the flat list of atoms of a framework by its building blocks. Returns `false`, and leaves the atom tree
  /// as it is, when the structure does not come apart into at least one metal node and one linker.
  @discardableResult
  public static func applyHierarchy(to crystal: Crystal) -> Bool
  {
    let controller: SKAtomTreeController = crystal.atomTreeController
    guard !controller.rootNodes.contains(where: {$0.isGroup}) else {return false}

    // the bonds are computed for the typing only: the tree is tagged and the bonds are set once the groups are made
    controller.tag()
    return assignBuildingBlocks(in: controller, bonds: crystal.computeBonds())
  }

  /// Whether the atom tree is laid out in building blocks
  public static func hasBuildingBlocks(_ controller: SKAtomTreeController) -> Bool
  {
    return controller.rootNodes.contains(where: {$0.groupKind == .buildingBlockKind || $0.groupKind == .buildingBlock})
  }

  /// Sorts the atoms of the tree, however they are grouped now, into the building blocks that the bonds give.
  /// Returns `false`, and leaves the atom tree as it is, when there is not at least one metal node and one linker.
  @discardableResult
  public static func assignBuildingBlocks(in controller: SKAtomTreeController, bonds: [SKBondNode]) -> Bool
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = controller.flattenedLeafNodes().map{$0.representedObject}
    guard let rootNodes: [SKAtomTreeNode] = build(from: asymmetricAtoms, bonds: bonds) else {return false}
    controller.rootNodes = rootNodes
    controller.tag()
    return true
  }

  /// Sorts the atoms into building blocks from the bonds of the bond set, and puts the bond set in order again.
  @discardableResult
  public static func assignBuildingBlocks(in controller: SKAtomTreeController, bondSetController: SKBondSetController) -> Bool
  {
    guard assignBuildingBlocks(in: controller, bonds: bondSetController.bonds) else {return false}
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

  /// The groups of building blocks, or nil when there is not at least one metal node and one linker.
  /// The atoms keep their order within a group.
  public static func build(from asymmetricAtoms: [SKAsymmetricAtom], bonds: [SKBondNode]) -> [SKAtomTreeNode]?
  {
    let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    guard !atoms.isEmpty else {return nil}

    var indexOfAtom: [ObjectIdentifier: Int] = [:]
    indexOfAtom.reserveCapacity(atoms.count)
    for (index, atom) in atoms.enumerated()
    {
      indexOfAtom[ObjectIdentifier(atom)] = index
    }

    // a neighbor, with the cell it is in relative to the cell of the atom
    var neighbors: [[(index: Int, shift: SIMD3<Int32>)]] = Array(repeating: [], count: atoms.count)
    for bond in bonds
    {
      guard let index1: Int = indexOfAtom[ObjectIdentifier(bond.atom1)],
            let index2: Int = indexOfAtom[ObjectIdentifier(bond.atom2)], index1 != index2 else {continue}
      // the bond is to the nearest image
      let separation: SIMD3<Double> = atoms[index2].position - atoms[index1].position
      let shift: SIMD3<Int32> = SIMD3<Int32>(Int32(-separation.x.rounded()), Int32(-separation.y.rounded()), Int32(-separation.z.rounded()))
      neighbors[index1].append((index2, shift))
      neighbors[index2].append((index1, SIMD3<Int32>(0, 0, 0) &- shift))
    }

    let atomicNumbers: [Int] = atoms.map{$0.asymmetricParentAtom.elementIdentifier}
    let isMetal: [Bool] = atomicNumbers.map{!nonmetalAtomicNumbers.contains($0)}
    let isHydrogen: [Bool] = atomicNumbers.map{$0 == 1}

    // 1. the atoms of the metal nodes: the metals, the atoms that bridge metals and nothing else, and their hydrogens
    var isNodeAtom: [Bool] = isMetal
    for index in atoms.indices where !isMetal[index] && !isHydrogen[index]
    {
      let heavyNeighbors: [Int] = neighbors[index].map{$0.index}.filter{!isHydrogen[$0]}
      if heavyNeighbors.count >= 2 && heavyNeighbors.allSatisfy({isMetal[$0]})
      {
        isNodeAtom[index] = true
      }
    }
    for index in atoms.indices where isHydrogen[index]
    {
      if !neighbors[index].isEmpty && neighbors[index].allSatisfy({isNodeAtom[$0.index] && !isMetal[$0.index]})
      {
        isNodeAtom[index] = true
      }
    }

    // 2. what is connected, among the node atoms and among the other atoms: each atom gets its component and the cell
    //    it is in when the component is laid out as one piece
    var component: [Int] = Array(repeating: -1, count: atoms.count)
    var cell: [SIMD3<Int32>] = Array(repeating: SIMD3<Int32>(0, 0, 0), count: atoms.count)
    var componentAtoms: [[Int]] = []
    for seed in atoms.indices where component[seed] < 0
    {
      let identifier: Int = componentAtoms.count
      var members: [Int] = [seed]
      component[seed] = identifier
      var next: Int = 0
      while next < members.count
      {
        let index: Int = members[next]
        next += 1
        for neighbor in neighbors[index] where component[neighbor.index] < 0 && isNodeAtom[neighbor.index] == isNodeAtom[seed]
        {
          component[neighbor.index] = identifier
          cell[neighbor.index] = cell[index] &+ neighbor.shift
          members.append(neighbor.index)
        }
      }
      componentAtoms.append(members)
    }
    var isNode: [Bool] = componentAtoms.map{isNodeAtom[$0[0]]}

    // a single metal held by one organic fragment only (the metal of a porphyrin) is part of that fragment
    var mergedInto: [Int] = Array(componentAtoms.indices)
    for identifier in componentAtoms.indices where isNode[identifier] && componentAtoms[identifier].count == 1
    {
      let metal: Int = componentAtoms[identifier][0]
      let holders: Set<Int> = Set(neighbors[metal].map{component[$0.index]})
      if holders.count == 1, let holder: Int = holders.first, !isNode[holder],
         let neighbor: (index: Int, shift: SIMD3<Int32>) = neighbors[metal].first
      {
        mergedInto[identifier] = holder
        cell[metal] = cell[neighbor.index] &- neighbor.shift
      }
    }
    for identifier in componentAtoms.indices where mergedInto[identifier] != identifier
    {
      let holder: Int = mergedInto[identifier]
      for index in componentAtoms[identifier]
      {
        component[index] = holder
      }
      componentAtoms[holder].append(contentsOf: componentAtoms[identifier])
      componentAtoms[identifier] = []
      isNode[identifier] = false
    }

    // 3. the nodes that each fragment is bonded to, a node and its periodic image counted apart
    struct NodeImage: Hashable
    {
      let node: Int
      let image: SIMD3<Int32>
    }
    var attachedNodes: [Set<NodeImage>] = Array(repeating: [], count: componentAtoms.count)
    var nodeIsAttached: [Bool] = Array(repeating: false, count: componentAtoms.count)
    for index in atoms.indices where !isNode[component[index]]
    {
      for neighbor in neighbors[index] where isNode[component[neighbor.index]]
      {
        let image: SIMD3<Int32> = cell[index] &+ neighbor.shift &- cell[neighbor.index]
        attachedNodes[component[index]].insert(NodeImage(node: component[neighbor.index], image: image))
        nodeIsAttached[component[neighbor.index]] = true
      }
    }

    var labels: [Label?] = Array(repeating: nil, count: componentAtoms.count)
    for identifier in componentAtoms.indices where !componentAtoms[identifier].isEmpty
    {
      let buildingBlock: BuildingBlock
      if isNode[identifier]
      {
        // a metal that is bonded to nothing of the framework is an ion in the pores
        buildingBlock = nodeIsAttached[identifier] ? .node : .guest
      }
      else
      {
        switch attachedNodes[identifier].count
        {
        case 0: buildingBlock = .guest
        case 1: buildingBlock = .coordinated
        default: buildingBlock = .linker
        }
      }
      labels[identifier] = Label(buildingBlock: buildingBlock, formula: formula(of: componentAtoms[identifier].map{atomicNumbers[$0]}))
    }

    // 4. the symmetry-unique atoms take the building block of their copies. Building blocks that share a
    //    symmetry-unique atom are mapped onto each other by symmetry: they are one group of the atom tree.
    var indexOfAsymmetricAtom: [ObjectIdentifier: Int] = [:]
    for (index, asymmetricAtom) in asymmetricAtoms.enumerated()
    {
      indexOfAsymmetricAtom[ObjectIdentifier(asymmetricAtom)] = index
    }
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
    var labelOfAsymmetricAtom: [Label?] = Array(repeating: nil, count: asymmetricAtoms.count)
    for members in componentAtoms where !members.isEmpty
    {
      var first: Int? = nil
      for member in members
      {
        guard let index: Int = indexOfAsymmetricAtom[ObjectIdentifier(atoms[member].asymmetricParentAtom)] else {continue}
        if labelOfAsymmetricAtom[index] == nil
        {
          labelOfAsymmetricAtom[index] = labels[component[member]]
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
    var kindOrder: [Label] = []
    var blocksOfKind: [Label: [Int]] = [:]
    var atomsOfBlock: [Int: [SKAsymmetricAtom]] = [:]
    var otherAtoms: [SKAsymmetricAtom] = []
    for (index, asymmetricAtom) in asymmetricAtoms.enumerated()
    {
      guard let label: Label = labelOfAsymmetricAtom[index] else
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

    guard kindOrder.contains(where: {$0.buildingBlock == .node}),
          kindOrder.contains(where: {$0.buildingBlock == .linker}) else {return nil}

    var rootNodes: [SKAtomTreeNode] = []
    // nodes first, then linkers, coordinated groups and guests; within a role in the order of the atoms
    for label in kindOrder.enumerated().sorted(by: {($0.element.buildingBlock.rawValue, $0.offset) < ($1.element.buildingBlock.rawValue, $1.offset)}).map({$0.element})
    {
      let blocks: [Int] = blocksOfKind[label] ?? []
      let kindName: String = "\(label.buildingBlock.title) \(label.formula)"
      if blocks.count == 1
      {
        rootNodes.append(makeGroupNode(displayName: kindName, groupKind: .buildingBlock, atoms: atomsOfBlock[blocks[0]] ?? []))
      }
      else
      {
        let kindNode: SKAtomTreeNode = makeGroupNode(displayName: kindName, groupKind: .buildingBlockKind, atoms: [])
        for (number, block) in blocks.enumerated()
        {
          makeGroupNode(displayName: "\(label.buildingBlock.title) \(number + 1)", groupKind: .buildingBlock, atoms: atomsOfBlock[block] ?? []).append(inParent: kindNode)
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

  /// Carbon and hydrogen first when there is carbon, otherwise the metals first; the other elements in alphabetical order
  private static func formula(of atomicNumbers: [Int]) -> String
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
      let metals: Set<String> = Set(atomicNumbers.filter{!nonmetalAtomicNumbers.contains($0) && $0 >= 0 && $0 < elements.count}.map{elements[$0].chemicalSymbol})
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
