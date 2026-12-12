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

// The sites of a perovskite ABX3. The B-cations are surrounded by six anions, and every anion is shared by two
// octahedra (or is at the end of one, in a layered perovskite), so that there are no separate building blocks: the
// atoms are laid out by their site. The A-site holds what is left: cations, or molecules in a hybrid perovskite.

extension SKBuildingBlockAssigner
{
  /// The elements on the X-site: oxygen and the halogens
  private static let anionAtomicNumbers: Set<Int> = [8, 9, 17, 35, 53]

  /// The A, B and X sites of a perovskite, or nil when the structure is not one of octahedra that share corners with
  /// something on the A-site
  static func perovskiteSites(_ graph: SKBondGraph) -> SKBuildingBlocks?
  {
    let atomicNumbers: [Int] = graph.atomicNumbers
    let count: Int = graph.count
    let isAnion: [Bool] = atomicNumbers.map{anionAtomicNumbers.contains($0)}

    // B: a metal with six anions around it
    var isOctahedral: [Bool] = Array(repeating: false, count: count)
    for atom in 0..<count where !SKBondGraph.nonmetalAtomicNumbers.contains(atomicNumbers[atom])
    {
      isOctahedral[atom] = graph.neighbors[atom].filter({isAnion[$0.index]}).count == 6
    }
    guard isOctahedral.contains(true) else {return nil}

    // X: the anions of the octahedra, each in one or two of them
    var isShared: [Bool] = Array(repeating: false, count: count)
    for atom in 0..<count where isAnion[atom]
    {
      let numberOfOctahedra: Int = graph.neighbors[atom].filter({isOctahedral[$0.index]}).count
      if numberOfOctahedra > 2 {return nil}
      isShared[atom] = numberOfOctahedra > 0
    }

    // A: the rest, per connected piece
    let pieces: [SKBondGraph.Piece] = graph.pieces(of: (0..<count).map{!isOctahedral[$0] && !isShared[$0]})
    guard !pieces.isEmpty else {return nil}

    var blocks: SKBuildingBlocks = SKBuildingBlocks()
    for piece in pieces
    {
      blocks.append(piece.atoms, SKBuildingBlockLabel(title: "A site", name: formula(of: piece.atoms.map{atomicNumbers[$0]}), order: 0))
    }
    // all atoms of an element on the B-site are one block, and so are those on the X-site
    for (title, isOnSite, order) in [("B site", isOctahedral, 1), ("X site", isShared, 2)]
    {
      for atomicNumber in Set((0..<count).filter{isOnSite[$0]}.map{atomicNumbers[$0]}).sorted()
      {
        let atoms: [Int] = (0..<count).filter{isOnSite[$0] && atomicNumbers[$0] == atomicNumber}
        blocks.append(atoms, SKBuildingBlockLabel(title: title, name: formula(of: [atomicNumber]), order: order))
      }
    }
    return blocks
  }
}
