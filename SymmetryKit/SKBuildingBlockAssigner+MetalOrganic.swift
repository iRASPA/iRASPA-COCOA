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
import simd

// The building blocks of a metal-organic framework: metal nodes, organic linkers, groups that are coordinated to a
// single node, and guests. The typing works on the bond graph of the unit cell:
//   1. the metals, and the atoms that only bridge metals (oxo, hydroxo, halide), form the metal nodes
//   2. the bonds between a node and anything else are cut; what remains connected is an organic fragment
//   3. a fragment that was bonded to two or more nodes is a linker, to one node a coordinated group, to none a guest
// Nodes are counted with their periodic image, so that a linker between a node and the image of that node is a linker.

extension SKBuildingBlockAssigner
{
  static let nodeTitle: String = "Metal node"
  static let linkerTitle: String = "Linker"
  static let coordinatedTitle: String = "Coordinated"
  static let guestTitle: String = "Guest"

  /// The metal nodes, linkers, coordinated groups and guests of a metal-organic framework, or nil when there is not at
  /// least one metal node and one organic linker.
  static func metalNodesAndLinkers(_ graph: SKBondGraph) -> SKBuildingBlocks?
  {
    let atomicNumbers: [Int] = graph.atomicNumbers
    let nonmetalAtomicNumbers: Set<Int> = SKBondGraph.nonmetalAtomicNumbers
    let isMetal: [Bool] = atomicNumbers.map{!nonmetalAtomicNumbers.contains($0)}
    let isHydrogen: [Bool] = atomicNumbers.map{$0 == 1}

    // 1. the atoms of the metal nodes: the metals, the atoms that bridge metals and nothing else, and their hydrogens
    var isNodeAtom: [Bool] = isMetal
    for index in atomicNumbers.indices where !isMetal[index] && !isHydrogen[index]
    {
      let heavyNeighbors: [Int] = graph.neighbors[index].map{$0.index}.filter{!isHydrogen[$0]}
      if heavyNeighbors.count >= 2 && heavyNeighbors.allSatisfy({isMetal[$0]})
      {
        isNodeAtom[index] = true
      }
    }
    for index in atomicNumbers.indices where isHydrogen[index]
    {
      if !graph.neighbors[index].isEmpty && graph.neighbors[index].allSatisfy({isNodeAtom[$0.index] && !isMetal[$0.index]})
      {
        isNodeAtom[index] = true
      }
    }

    // 2. what is connected, among the node atoms and among the other atoms: each atom gets its component and the cell
    //    it is in when the component is laid out as one piece
    var component: [Int] = Array(repeating: -1, count: atomicNumbers.count)
    var cell: [SIMD3<Int32>] = Array(repeating: SIMD3<Int32>(0, 0, 0), count: atomicNumbers.count)
    var componentAtoms: [[Int]] = []
    for seed in atomicNumbers.indices where component[seed] < 0
    {
      let identifier: Int = componentAtoms.count
      var members: [Int] = [seed]
      component[seed] = identifier
      var next: Int = 0
      while next < members.count
      {
        let index: Int = members[next]
        next += 1
        for neighbor in graph.neighbors[index] where component[neighbor.index] < 0 && isNodeAtom[neighbor.index] == isNodeAtom[seed]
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
      let holders: Set<Int> = Set(graph.neighbors[metal].map{component[$0.index]})
      if holders.count == 1, let holder: Int = holders.first, !isNode[holder],
         let neighbor: (index: Int, shift: SIMD3<Int32>) = graph.neighbors[metal].first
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
    for index in atomicNumbers.indices where !isNode[component[index]]
    {
      for neighbor in graph.neighbors[index] where isNode[component[neighbor.index]]
      {
        let image: SIMD3<Int32> = cell[index] &+ neighbor.shift &- cell[neighbor.index]
        attachedNodes[component[index]].insert(NodeImage(node: component[neighbor.index], image: image))
        nodeIsAttached[component[neighbor.index]] = true
      }
    }

    var labels: [SKBuildingBlockLabel?] = Array(repeating: nil, count: componentAtoms.count)
    for identifier in componentAtoms.indices where !componentAtoms[identifier].isEmpty
    {
      let title: String
      let order: Int
      if isNode[identifier]
      {
        // a metal that is bonded to nothing of the framework is an ion in the pores
        (title, order) = nodeIsAttached[identifier] ? (nodeTitle, 0) : (guestTitle, 3)
      }
      else
      {
        switch attachedNodes[identifier].count
        {
        case 0: (title, order) = (guestTitle, 3)
        case 1: (title, order) = (coordinatedTitle, 2)
        default: (title, order) = (linkerTitle, 1)
        }
      }
      labels[identifier] = SKBuildingBlockLabel(title: title, name: formula(of: componentAtoms[identifier].map{atomicNumbers[$0]}), order: order)
    }

    // a framework of metal nodes with organic linkers: an oxide (a zeolite that is not divided into secondary
    // building units, an aluminophosphate) is not laid out as "metal nodes" with oxygen "linkers"
    guard labels.contains(where: {$0?.title == nodeTitle}),
          componentAtoms.indices.contains(where: {identifier in labels[identifier]?.title == linkerTitle && componentAtoms[identifier].contains(where: {atomicNumbers[$0] == 6})}) else {return nil}

    return SKBuildingBlocks(componentAtoms: componentAtoms, labels: labels)
  }
}
