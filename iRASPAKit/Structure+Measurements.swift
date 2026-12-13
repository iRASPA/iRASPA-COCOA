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
import RenderKit
import SymmetryKit

// MARK: - Measuring Distance, Angle, and Dihedral-Angles

extension Structure
{
  public func bondVector(_ bond: SKBondNode) -> SIMD3<Double>
  {
    return StructureRenderBuilder.bondVector(for: self, pos1: bond.atom1.position, pos2: bond.atom2.position)
  }

  public func asymmetricBondVector(_ bond: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>) -> SIMD3<Double>
  {
    return StructureRenderBuilder.bondVector(for: self, pos1: bond.atom1.position, pos2: bond.atom2.position)
  }

  public func asymmetricBondLength(_ asymmetricBond: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>) -> Double
  {
    return length(StructureRenderBuilder.bondVector(for: self, pos1: asymmetricBond.atom1.position, pos2: asymmetricBond.atom2.position))
  }

  public func bondLength(_ bond: SKBondNode) -> Double
  {
    return length(StructureRenderBuilder.bondVector(for: self, pos1: bond.atom1.position, pos2: bond.atom2.position))
  }

  public func bendAngle(_ atomA: SKAtomCopy, _ atomB: SKAtomCopy, _ atomC: SKAtomCopy) -> Double
  {
    let dr1: SIMD3<Double> = StructureRenderBuilder.bondVector(for: self, pos1: atomB.position, pos2: atomA.position)
    let dr2: SIMD3<Double> = StructureRenderBuilder.bondVector(for: self, pos1: atomB.position, pos2: atomC.position)
    let len1: Double = length(dr1)
    let len2: Double = length(dr2)
    guard len1 > 1.0e-12 && len2 > 1.0e-12 else { return 0.0 }

    let cosAngle: Double = max(-1.0, min(1.0, dot(dr1 / len1, dr2 / len2)))
    return acos(cosAngle)
  }

  public static func distance(_ atom1: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>), _ atom2: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>)) -> (Double, Double?)
  {
    var periodicLength: Double? = nil
    if atom1.structure === atom2.structure && atom1.structure.periodic
    {
      // Don't rotate, because for distances in the same structure we need to apply the periodic boundary conditions.
      // The rotation would be the same anyway, but applyFullCellBoundaryCondition can only be applied in the unrotated frame.
      let cartesianPosition1 = atom1.structure.absoluteCartesianModelPosition(for: atom1.copy.position, replicaPosition: atom1.replicaPosition)
      let cartesianPosition2 = atom2.structure.absoluteCartesianModelPosition(for: atom2.copy.position, replicaPosition: atom2.replicaPosition)
      periodicLength = length(atom1.structure.cell.applyFullCellBoundaryCondition(cartesianPosition2 - cartesianPosition1))
    }

    let absoluteCartesianPosition1 = atom1.structure.absoluteCartesianScenePosition(for: atom1.copy.position, replicaPosition: atom1.replicaPosition)
    let absoluteCartesianPosition2 = atom2.structure.absoluteCartesianScenePosition(for: atom2.copy.position, replicaPosition: atom2.replicaPosition)

    return (length(absoluteCartesianPosition2 - absoluteCartesianPosition1), periodicLength)
  }

  public static func bendAngle(_ atomA: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>), _ atomB: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>), _ atomC: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>)) -> (Double, Double?)
  {
    var periodicAngle: Double? = nil
    if (atomA.structure === atomB.structure) && (atomB.structure === atomC.structure) && atomA.structure.periodic
    {
      // Don't rotate, because for distances in the same structure we need to apply the periodic boundary conditions.
      // The rotation would be the same anyway, but applyFullCellBoundaryCondition can only be applied in the unrotated frame.
      let cartesianPositionA: SIMD3<Double> = atomA.structure.absoluteCartesianModelPosition(for: atomA.copy.position, replicaPosition: atomA.replicaPosition)
      let cartesianPositionB: SIMD3<Double> = atomB.structure.absoluteCartesianModelPosition(for: atomB.copy.position, replicaPosition: atomB.replicaPosition)
      let cartesianPositionC: SIMD3<Double> = atomC.structure.absoluteCartesianModelPosition(for: atomC.copy.position, replicaPosition: atomC.replicaPosition)
      let dr1: SIMD3<Double> = atomA.structure.cell.applyFullCellBoundaryCondition(cartesianPositionA - cartesianPositionB)
      let dr2: SIMD3<Double> = atomA.structure.cell.applyFullCellBoundaryCondition(cartesianPositionC - cartesianPositionB)
      let len1: Double = length(dr1)
      let len2: Double = length(dr2)
      if len1 > 1.0e-12 && len2 > 1.0e-12
      {
        periodicAngle = acos(max(-1.0, min(1.0, dot(dr1 / len1, dr2 / len2))))
      }
      else
      {
        periodicAngle = 0.0
      }
    }

    let cartesianPositionA: SIMD3<Double> = atomA.structure.absoluteCartesianScenePosition(for: atomA.copy.position, replicaPosition: atomA.replicaPosition)
    let cartesianPositionB: SIMD3<Double> = atomB.structure.absoluteCartesianScenePosition(for: atomB.copy.position, replicaPosition: atomB.replicaPosition)
    let cartesianPositionC: SIMD3<Double> = atomC.structure.absoluteCartesianScenePosition(for: atomC.copy.position, replicaPosition: atomC.replicaPosition)
    let dr1: SIMD3<Double> = cartesianPositionA - cartesianPositionB
    let dr2: SIMD3<Double> = cartesianPositionC - cartesianPositionB
    let len1: Double = length(dr1)
    let len2: Double = length(dr2)
    let directAngle: Double = (len1 > 1.0e-12 && len2 > 1.0e-12) ? acos(max(-1.0, min(1.0, dot(dr1 / len1, dr2 / len2)))) : 0.0

    return (directAngle, periodicAngle)
  }

  public static func dihedralAngle(_ atomA: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>), _ atomB: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>), _ atomC: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>), _ atomD: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>)) -> (Double, Double?)
  {
    var periodicAngle: Double? = nil
    if (atomA.structure === atomB.structure) && (atomB.structure === atomC.structure) && (atomC.structure === atomD.structure) && atomA.structure.periodic
    {
      // Don't rotate, because for distances in the same structure we need to apply the periodic boundary conditions.
      // The rotation would be the same anyway, but applyFullCellBoundaryCondition can only be applied in the unrotated frame.
      let cartesianPositionA: SIMD3<Double> = atomA.structure.absoluteCartesianModelPosition(for: atomA.copy.position, replicaPosition: atomA.replicaPosition)
      let cartesianPositionB: SIMD3<Double> = atomB.structure.absoluteCartesianModelPosition(for: atomB.copy.position, replicaPosition: atomB.replicaPosition)
      let cartesianPositionC: SIMD3<Double> = atomC.structure.absoluteCartesianModelPosition(for: atomC.copy.position, replicaPosition: atomC.replicaPosition)
      let cartesianPositionD: SIMD3<Double> = atomD.structure.absoluteCartesianModelPosition(for: atomD.copy.position, replicaPosition: atomD.replicaPosition)
      let dr1: SIMD3<Double> = cartesianPositionA - cartesianPositionB
      let dr2: SIMD3<Double> = cartesianPositionC - cartesianPositionB
      let dr3: SIMD3<Double> = cartesianPositionD - cartesianPositionC

      let Dab: SIMD3<Double> = atomA.structure.cell.applyFullCellBoundaryCondition(dr1)
      let Dbc: SIMD3<Double> = normalize(atomA.structure.cell.applyFullCellBoundaryCondition(dr2))
      let Dcd: SIMD3<Double> = atomA.structure.cell.applyFullCellBoundaryCondition(dr3)

      let dotAB = dot(Dab, Dbc)
      let dotCD = dot(Dcd, Dbc)

      let dr = normalize(Dab - dotAB * Dbc)
      let ds = normalize(Dcd - dotCD * Dbc)

      // compute Cos(Phi)
      // Phi is defined in protein convention Phi(trans)=Pi
      let cosPhi: Double = max(-1.0, min(1.0, dot(dr, ds)))

      let Pb: SIMD3<Double> = cross(Dbc, Dab)
      let Pc: SIMD3<Double> = cross(Dbc, Dcd)

      let sign: Double = dot(Dbc, cross(Pb, Pc))

      let Phi: Double = sign > 0.0 ? fabs(acos(cosPhi)) : -fabs(acos(cosPhi))

      if Phi < 0.0
      {
        periodicAngle = Phi + 2.0 * Double.pi
      }
      else
      {
        periodicAngle = Phi
      }
    }

    let cartesianPositionA: SIMD3<Double> = atomA.structure.absoluteCartesianScenePosition(for: atomA.copy.position, replicaPosition: atomA.replicaPosition)
    let cartesianPositionB: SIMD3<Double> = atomB.structure.absoluteCartesianScenePosition(for: atomB.copy.position, replicaPosition: atomB.replicaPosition)
    let cartesianPositionC: SIMD3<Double> = atomC.structure.absoluteCartesianScenePosition(for: atomC.copy.position, replicaPosition: atomC.replicaPosition)
    let cartesianPositionD: SIMD3<Double> = atomD.structure.absoluteCartesianScenePosition(for: atomD.copy.position, replicaPosition: atomD.replicaPosition)

    let Dab: SIMD3<Double> = cartesianPositionA - cartesianPositionB
    let Dbc: SIMD3<Double> = normalize(cartesianPositionC - cartesianPositionB)
    let Dcd: SIMD3<Double> = cartesianPositionD - cartesianPositionC

    let dotAB = dot(Dab, Dbc)
    let dotCD = dot(Dcd, Dbc)

    let dr = normalize(Dab - dotAB * Dbc)
    let ds = normalize(Dcd - dotCD * Dbc)

    // compute Cos(Phi)
    // Phi is defined in protein convention Phi(trans)=Pi
    let cosPhi: Double = max(-1.0, min(1.0, dot(dr, ds)))

    let Pb: SIMD3<Double> = cross(Dbc, Dab)
    let Pc: SIMD3<Double> = cross(Dbc, Dcd)

    let sign: Double = dot(Dbc, cross(Pb, Pc))

    let Phi: Double = sign > 0.0 ? fabs(acos(cosPhi)) : -fabs(acos(cosPhi))

    if Phi < 0.0
    {
      return (Phi + 2.0 * Double.pi, periodicAngle)
    }

    return (Phi, periodicAngle)
  }
}
