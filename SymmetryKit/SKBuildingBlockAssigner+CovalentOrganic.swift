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

// The building blocks of a covalent organic framework (and of a porous aromatic framework): nodes and linkers.
//   1. the bonds that are in a ring are found; atoms joined by ring bonds are a ring system (a phenylene, a boroxine,
//      a triphenylene with its boronate esters), and what lies between ring systems are the atoms that are in no ring
//      (the carbon of tetraphenylmethane, the C=N of an imine)
//   2. the bonds between these fragments are cut
//   3. a fragment at the end of a single bond (a methyl group) is part of what it is bonded to
//   4. a fragment with three or more bonds to other fragments is a node; fragments with two, strung together, are
//      one linker
// What is not part of the framework (molecules in the pores) is a guest.

extension SKBuildingBlockAssigner
{
  /// The largest ring that holds a fragment together (the inner ring of a porphyrin has 16 atoms); the rings that the
  /// framework itself makes around its pores are much larger
  private static let largestRing: Int = 18

  private struct Site: Hashable
  {
    let atom: Int32
    let x: Int32
    let y: Int32
    let z: Int32

    init(_ atom: Int, _ cell: SIMD3<Int32>)
    {
      self.atom = Int32(atom)
      self.x = cell.x
      self.y = cell.y
      self.z = cell.z
    }
  }

  /// The nodes and linkers of a covalent organic framework, or nil when the structure has no framework that comes
  /// apart into nodes with something between them
  static func covalentNodesAndLinkers(_ graph: SKBondGraph) -> SKBuildingBlocks?
  {
    let atomicNumbers: [Int] = graph.atomicNumbers
    let count: Int = graph.count

    // the framework: what repeats; the rest are guests
    let pieces: [SKBondGraph.Piece] = graph.pieces(of: Array(repeating: true, count: count))
    var isFramework: [Bool] = Array(repeating: false, count: count)
    for piece in pieces where piece.periodicity > 0
    {
      for atom in piece.atoms
      {
        isFramework[atom] = true
      }
    }
    let isHeavy: [Bool] = atomicNumbers.indices.map{isFramework[$0] && atomicNumbers[$0] != 1}
    // an organic framework: an oxide has no bonds to cut, though one of its bonds may be in no small ring
    guard (0..<count).contains(where: {isFramework[$0] && atomicNumbers[$0] == 6}) else {return nil}

    /// Whether there is another way from the atom to its neighbor than the bond itself, of at most so many bonds
    func isRingBond(_ atom: Int, _ neighbor: SKBondGraph.Neighbor, largestRing: Int) -> Bool
    {
      let target: Site = Site(neighbor.index, neighbor.shift)
      var visited: Set<Site> = [Site(atom, SIMD3<Int32>(0, 0, 0))]
      var shell: [(atom: Int, cell: SIMD3<Int32>)] = [(atom, SIMD3<Int32>(0, 0, 0))]
      for step in 1..<largestRing
      {
        var nextShell: [(atom: Int, cell: SIMD3<Int32>)] = []
        for site in shell
        {
          for next in graph.neighbors[site.atom] where isHeavy[next.index]
          {
            let cell: SIMD3<Int32> = site.cell &+ next.shift
            let key: Site = Site(next.index, cell)
            if key == target
            {
              // the bond itself is the way of one step from the atom
              if step == 1 && site.atom == atom {continue}
              return true
            }
            if visited.insert(key).inserted
            {
              nextShell.append((next.index, cell))
            }
          }
        }
        if nextShell.isEmpty {return false}
        shell = nextShell
      }
      return false
    }

    // 1. the ring bonds, and the fragments they hold together
    var parent: [Int] = Array(0..<count)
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
    var isInRing: [Bool] = Array(repeating: false, count: count)
    var otherBonds: [(Int, Int)] = []
    for atom in 0..<count where isHeavy[atom]
    {
      for neighbor in graph.neighbors[atom] where isHeavy[neighbor.index] && atom < neighbor.index
      {
        // the small rings are found fast; only the bonds that are in none are searched further
        if isRingBond(atom, neighbor, largestRing: 8) || isRingBond(atom, neighbor, largestRing: largestRing)
        {
          isInRing[atom] = true
          isInRing[neighbor.index] = true
          parent[root(atom)] = root(neighbor.index)
        }
        else
        {
          otherBonds.append((atom, neighbor.index))
        }
      }
    }
    // atoms that are in no ring and bonded to each other are one fragment
    for (atom1, atom2) in otherBonds where !isInRing[atom1] && !isInRing[atom2]
    {
      parent[root(atom1)] = root(atom2)
    }

    // 2. and 3. the bonds between the fragments; a fragment with one such bond is merged into its neighbor
    func numberOfBonds() -> [Int: Int]
    {
      var number: [Int: Int] = [:]
      for (atom1, atom2) in otherBonds where root(atom1) != root(atom2)
      {
        number[root(atom1), default: 0] += 1
        number[root(atom2), default: 0] += 1
      }
      return number
    }
    while true
    {
      let number: [Int: Int] = numberOfBonds()
      var hasMerged: Bool = false
      for (atom1, atom2) in otherBonds
      {
        let root1: Int = root(atom1)
        let root2: Int = root(atom2)
        guard root1 != root2 else {continue}
        // the fragment with the single bond goes into the other one, which keeps its own number of bonds
        if number[root1] == 1
        {
          parent[root1] = root2
          hasMerged = true
        }
        else if number[root2] == 1
        {
          parent[root2] = root1
          hasMerged = true
        }
      }
      if !hasMerged {break}
    }

    // 4. nodes, and linkers: fragments with two bonds that are bonded to each other are one linker
    var number: [Int: Int] = numberOfBonds()
    let isNode: Set<Int> = Set(number.filter{$0.value >= 3}.keys)
    guard !isNode.isEmpty else {return nil}
    for (atom1, atom2) in otherBonds
    {
      let root1: Int = root(atom1)
      let root2: Int = root(atom2)
      if root1 != root2 && !isNode.contains(root1) && !isNode.contains(root2)
      {
        parent[root1] = root2
      }
    }
    number = numberOfBonds()

    // the hydrogens go with the atom they are on
    for atom in 0..<count where isFramework[atom] && atomicNumbers[atom] == 1
    {
      if let heavy: Int = graph.neighbors[atom].map({$0.index}).first(where: {isHeavy[$0]})
      {
        parent[atom] = root(heavy)
      }
    }

    var atomsOfFragment: [Int: [Int]] = [:]
    var order: [Int] = []
    for atom in 0..<count where isFramework[atom]
    {
      let fragment: Int = root(atom)
      if atomsOfFragment[fragment] == nil
      {
        order.append(fragment)
      }
      atomsOfFragment[fragment, default: []].append(atom)
    }
    guard order.count >= 2 else {return nil}

    var blocks: SKBuildingBlocks = SKBuildingBlocks()
    for fragment in order
    {
      let atoms: [Int] = atomsOfFragment[fragment] ?? []
      // a node that was merged into: the bonds are counted again
      let isNodeFragment: Bool = (number[fragment] ?? 0) >= 3
      blocks.append(atoms, SKBuildingBlockLabel(title: isNodeFragment ? "Node" : linkerTitle, name: formula(of: atoms.map{atomicNumbers[$0]}), order: isNodeFragment ? 0 : 1))
    }
    for piece in pieces where piece.periodicity == 0
    {
      blocks.append(piece.atoms, SKBuildingBlockLabel(title: guestTitle, name: formula(of: piece.atoms.map{atomicNumbers[$0]}), order: 3))
    }
    return blocks
  }
}
