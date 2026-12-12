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

// The bonds of a structure from the distances between its atoms: two atoms are bonded when they are closer than the
// sum of their bond-distance criteria (covalent radii) plus 0.4 Angstrom. In a periodic structure that is the distance
// to the nearest periodic image, and a bond to an image in another cell is an `.external` one.
//
// There is one search for all structures; they differ in where the positions of the atoms are (fractional for a
// crystal, Cartesian for a molecular crystal or a protein crystal, Cartesian without a cell for a molecule) and in
// what atoms on top of each other are taken for.

public enum SKBondSearch
{
  /// What two atoms closer than 0.1 Angstrom are
  private enum Duplicates
  {
    /// nothing special: they are just not bonded
    case none
    /// one of them is a `.duplicate`
    case always
    /// one of them is a `.duplicate`, unless they are different atoms that share a site with a partial occupancy
    case unlessPartiallyOccupied
  }

  /// The bonds between the atoms of a cell, with the positions of the atoms fractional (a crystal). Atoms on top of
  /// another atom are marked as `.duplicate` (all others as `.copy`) and get no bonds.
  public static func bonds(cell: SKCell, atoms: [SKAtomCopy], cancelHandler: (()-> Bool) = {return false}, updateHandler: (() -> ()) = {}) -> [SKBondNode]
  {
    let widths: SIMD3<Double> = cell.perpendicularWidths
    guard widths.x > 0.0001 && widths.y > 0.0001 && widths.z > 0.0001 else {return []}

    for atom in atoms
    {
      atom.type = .copy
    }

    let bonds: [SKBondNode] = search(atoms: atoms, positions: atoms.map{cell.convertToCartesian($0.position)},
                                     gridWidths: widths, gridPositions: atoms.map{widths * fract($0.position)},
                                     cell: cell, duplicates: .unlessPartiallyOccupied, minimumBondLength: 0.0,
                                     cancelHandler: cancelHandler, updateHandler: updateHandler) ?? []
    return bonds.filter{$0.atom1.type == .copy && $0.atom2.type == .copy}
  }

  /// The bonds between the atoms of a cell, with the positions of the atoms Cartesian (a molecular crystal, a protein
  /// crystal). Atoms on top of another atom are marked as `.duplicate` and get no bonds; atoms closer than
  /// 0.8 Angstrom are not bonded.
  public static func bonds(cell: SKCell, cartesianAtoms atoms: [SKAtomCopy], cancelHandler: (()-> Bool) = {return false}, updateHandler: (() -> ()) = {}) -> [SKBondNode]
  {
    let widths: SIMD3<Double> = cell.perpendicularWidths
    guard widths.x > 0.0001 && widths.y > 0.0001 && widths.z > 0.0001 else {return []}

    let bonds: [SKBondNode] = search(atoms: atoms, positions: atoms.map{$0.position},
                                     gridWidths: widths, gridPositions: atoms.map{widths * fract(cell.convertToFractional($0.position))},
                                     cell: cell, duplicates: .always, minimumBondLength: 0.8,
                                     cancelHandler: cancelHandler, updateHandler: updateHandler) ?? []
    return bonds.filter{$0.atom1.type == .copy && $0.atom2.type == .copy}
  }

  /// The bonds between atoms that are not periodic (a molecule, a protein), with the bounding box of their Cartesian
  /// positions. Atoms closer than 0.8 Angstrom are not bonded.
  public static func bonds(boundingBox: SKBoundingBox, atoms: [SKAtomCopy], cancelHandler: (()-> Bool) = {return false}, updateHandler: (() -> ()) = {}) -> [SKBondNode]
  {
    let widths: SIMD3<Double> = boundingBox.widths + SIMD3<Double>(x: 0.1, y: 0.1, z: 0.1)
    guard widths.x > 0.0001 && widths.y > 0.0001 && widths.z > 0.0001 else {return []}

    return search(atoms: atoms, positions: atoms.map{$0.position},
                  gridWidths: widths, gridPositions: atoms.map{$0.position - boundingBox.minimum},
                  cell: nil, duplicates: .none, minimumBondLength: 0.8,
                  cancelHandler: cancelHandler, updateHandler: updateHandler) ?? []
  }

  /// The search itself, with a cell list when the grid is large enough for one. `positions` are Cartesian;
  /// `gridPositions` are the positions in a box of `gridWidths` that the cell list divides (atoms outside of the box
  /// go to the cells at its sides). `cell` is nil for atoms that are not periodic. Returns nil when cancelled.
  private static func search(atoms: [SKAtomCopy], positions: [SIMD3<Double>], gridWidths: SIMD3<Double>, gridPositions: [SIMD3<Double>],
                             cell: SKCell?, duplicates: Duplicates, minimumBondLength: Double,
                             cancelHandler: (()-> Bool), updateHandler: (() -> ())) -> [SKBondNode]?
  {
    let cutoff: Double = 3.0
    let offsets: [[Int]] = [[0,0,0],[1,0,0],[1,1,0],[0,1,0],[-1,1,0],[0,0,1],[1,0,1],[1,1,1],[0,1,1],[-1,1,1],[-1,0,1],[-1,-1,1],[0,-1,1],[1,-1,1]]

    let bondDistanceCriteria: [Double] = atoms.map{$0.asymmetricParentAtom.bondDistanceCriteria}
    var computedBonds: [SKBondNode] = []

    func considerPair(_ i: Int, _ j: Int)
    {
      let separationVector: SIMD3<Double> = positions[i] - positions[j]
      let nearestSeparationVector: SIMD3<Double> = cell?.applyUnitCellBoundaryCondition(separationVector) ?? separationVector

      let bondCriteria: Double = bondDistanceCriteria[i] + bondDistanceCriteria[j] + 0.4
      let bondLength: Double = length(nearestSeparationVector)
      guard bondLength < bondCriteria else {return}

      if bondLength < 0.1 && duplicates != .none
      {
        // a duplicate when: (a) both occupancies are 1.0, or (b) when they are the same asymmetric type
        if duplicates == .always ||
           !(atoms[i].asymmetricParentAtom.occupancy < 1.0 || atoms[j].asymmetricParentAtom.occupancy < 1.0) ||
           (atoms[i].asymmetricIndex == atoms[j].asymmetricIndex)
        {
          atoms[i].type = .duplicate
        }
      }
      else if bondLength < minimumBondLength
      {
        // discard as being a bond
      }
      else if length(separationVector) > bondCriteria
      {
        computedBonds.append(SKBondNode(atom1: atoms[i], atom2: atoms[j], boundaryType: .external))
      }
      else
      {
        computedBonds.append(SKBondNode(atom1: atoms[i], atom2: atoms[j], boundaryType: .internal))
      }
    }

    let numberOfCells: [Int] = [Int(gridWidths.x/cutoff),Int(gridWidths.y/cutoff),Int(gridWidths.z/cutoff)]

    if (numberOfCells[0]>=3 && numberOfCells[1]>=3 && numberOfCells[2]>=3)
    {
      let totalNumberOfCells: Int = numberOfCells[0] * numberOfCells[1] * numberOfCells[2]
      let cutoffVector: SIMD3<Double> = SIMD3<Double>(x: gridWidths.x/Double(numberOfCells[0]), y: gridWidths.y/Double(numberOfCells[1]), z: gridWidths.z/Double(numberOfCells[2]))

      var head: [Int] = [Int](repeating: -1, count: totalNumberOfCells)
      var list: [Int] = [Int](repeating: -1, count: atoms.count)

      // create cell-list based on the bond-cutoff
      for i in 0..<atoms.count
      {
        let position: SIMD3<Double> = gridPositions[i]

        let ix: Int = max(0, min(numberOfCells[0] - 1, Int(position.x / cutoffVector.x)))
        let iy: Int = max(0, min(numberOfCells[1] - 1, Int(position.y / cutoffVector.y)))
        let iz: Int = max(0, min(numberOfCells[2] - 1, Int(position.z / cutoffVector.z)))
        let icell: Int = ix + iy * numberOfCells[0] + iz * numberOfCells[1] * numberOfCells[0]

        list[i] = head[icell]
        head[icell] = i
      }

      let bondProgress: Progress = Progress(totalUnitCount: Int64(totalNumberOfCells))
      bondProgress.completedUnitCount = 0

      for k1 in 0..<numberOfCells[0]
      {
        for k2 in 0..<numberOfCells[1]
        {
          for k3 in 0..<numberOfCells[2]
          {
            let icell_i: Int = k1 + k2 * numberOfCells[0] + k3 * numberOfCells[1] * numberOfCells[0]

            var i: Int = head[icell_i]
            while(i >= 0)
            {
              // loop over neighboring cells
              for offset in offsets
              {
                let off: [Int] = [(k1 + offset[0]+numberOfCells[0]) % numberOfCells[0],
                                  (k2 + offset[1]+numberOfCells[1]) % numberOfCells[1],
                                  (k3 + offset[2]+numberOfCells[2]) % numberOfCells[2]]
                let icell_j: Int = off[0] + off[1] * numberOfCells[0] + off[2] * numberOfCells[1] * numberOfCells[0]

                var j: Int = head[icell_j]
                while(j >= 0)
                {
                  if((i < j) || (icell_i != icell_j))
                  {
                    considerPair(i, j)
                  }
                  j=list[j]
                }
              }
              i=list[i]
            }

            bondProgress.completedUnitCount += 1

            if (bondProgress.completedUnitCount % 100 == 0)
            {
              updateHandler()
            }
            if cancelHandler()
            {
              return nil
            }
          }
        }
      }
    }
    else
    {
      let bondProgress: Progress = Progress(totalUnitCount: Int64(atoms.count))
      bondProgress.completedUnitCount = 0

      for i in 0..<atoms.count
      {
        for j in i+1..<atoms.count
        {
          considerPair(i, j)
        }

        bondProgress.completedUnitCount += 1

        if (bondProgress.completedUnitCount % 100 == 0)
        {
          updateHandler()
        }
        if cancelHandler()
        {
          return nil
        }
      }
    }

    return computedBonds
  }
}
