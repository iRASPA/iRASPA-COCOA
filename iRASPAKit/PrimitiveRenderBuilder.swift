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

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Foundation
import simd
import MathKit
import RenderKit
import SymmetryKit

/// Geometric shape represented by a `Primitive` object.
public enum PrimitiveShape: Int, Sendable
{
  case ellipsoid = 0
  case cylinder = 1
  case polygonalPrism = 2
}

/// Unified stateless render-attribute, bounding-box, filtering, and mechanics builder for all 6 `Primitive`
/// variants (`EllipsoidPrimitive`, `CylinderPrimitive`, `PolygonalPrismPrimitive`, and their `Crystal*`
/// periodic counterparts).
public enum PrimitiveRenderBuilder
{
  public static func initializeDefaultCenterAtom(on primitive: Primitive, isPeriodic: Bool)
  {
    let displayName: String = "center"
    let color: NSColor = NSColor.yellow
    let drawRadius: Double = 5.0
    let bondDistanceCriteria: Double = 0.0
    let asymmetricAtom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: displayName, elementId: 0, uniqueForceFieldName: displayName, position: SIMD3<Double>(0, 0, 0), charge: 0.0, color: color, drawRadius: drawRadius, bondDistanceCriteria: bondDistanceCriteria, occupancy: 1.0)
    primitive.expandSymmetry(asymmetricAtom: asymmetricAtom)
    let atomTreeNode: SKAtomTreeNode = SKAtomTreeNode(representedObject: asymmetricAtom)
    primitive.atomTreeController.insertNode(atomTreeNode, inItem: nil, atIndex: 0)
    if isPeriodic
    {
      primitive.atomTreeController.tag()
      primitive.drawUnitCell = true
    }
    primitive.reComputeBoundingBox()
  }
  
  public static func renderObjects(for primitive: Primitive, selectedOnly: Bool) -> [RKInPerInstanceAttributesAtoms]
  {
    let nodes: [SKAtomTreeNode] = selectedOnly
      ? primitive.atomTreeController.allSelectedNodes
      : primitive.atomTreeController.flattenedLeafNodes()
    let asymmetricAtoms: [SKAsymmetricAtom] = nodes.compactMap{$0.representedObject}
    let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    let white: SIMD4<Float> = SIMD4<Float>(1.0, 1.0, 1.0, 1.0)
    
    if primitive.isPeriodicPrimitive
    {
      let numberOfReplicas: Int = primitive.cell.totalNumberOfReplicas
      let minR: SIMD3<Int32> = primitive.cell.minimumReplica
      let maxR: SIMD3<Int32> = primitive.cell.maximumReplica
      
      var data: [RKInPerInstanceAttributesAtoms] = [RKInPerInstanceAttributesAtoms](repeating: RKInPerInstanceAttributesAtoms(), count: numberOfReplicas * atoms.count)
      var index: Int = 0
      
      for asymmetricAtom in asymmetricAtoms
      {
        for copy in asymmetricAtom.copies where copy.type == .copy
        {
          let pos: SIMD3<Double> = SIMD3<Double>.flip(v: copy.position, flip: primitive.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
          let w: Float = (copy.asymmetricParentAtom.isVisible && copy.asymmetricParentAtom.isVisibleEnabled && asymmetricAtom.symmetryType != .container) ? 1.0 : -1.0
          let tag: UInt32 = selectedOnly ? UInt32(copy.asymmetricIndex) : 0
          
          for k1 in Int(minR.x)...Int(maxR.x)
          {
            for k2 in Int(minR.y)...Int(maxR.y)
            {
              for k3 in Int(minR.z)...Int(maxR.z)
              {
                let fractionalPosition: SIMD3<Double> = SIMD3<Double>(x: pos.x + Double(k1), y: pos.y + Double(k2), z: pos.z + Double(k3)) + primitive.cell.contentShift
                let cartesianPosition: SIMD3<Double> = primitive.cell.convertToCartesian(fractionalPosition)
                let atomPosition: SIMD4<Float> = SIMD4<Float>(x: Float(cartesianPosition.x), y: Float(cartesianPosition.y), z: Float(cartesianPosition.z), w: w)
                let instanceTag: UInt32 = selectedOnly ? tag : UInt32(index)
                data[index] = RKInPerInstanceAttributesAtoms(position: atomPosition, ambient: white, diffuse: white, specular: white, scale: 1.0, tag: instanceTag)
                index += 1
              }
            }
          }
        }
      }
      return data
    }
    else
    {
      var data: [RKInPerInstanceAttributesAtoms] = [RKInPerInstanceAttributesAtoms](repeating: RKInPerInstanceAttributesAtoms(), count: atoms.count)
      var index: Int = 0
      
      for asymmetricAtom in asymmetricAtoms
      {
        for copy in asymmetricAtom.copies where copy.type == .copy
        {
          let pos: SIMD3<Double> = copy.position + primitive.cell.contentShift
          let w: Float = (copy.asymmetricParentAtom.isVisible && copy.asymmetricParentAtom.isVisibleEnabled && asymmetricAtom.symmetryType != .container) ? 1.0 : -1.0
          let atomPosition: SIMD4<Float> = SIMD4<Float>(x: Float(pos.x), y: Float(pos.y), z: Float(pos.z), w: w)
          let instanceTag: UInt32 = selectedOnly ? UInt32(copy.asymmetricIndex) : UInt32(index)
          data[index] = RKInPerInstanceAttributesAtoms(position: atomPosition, ambient: white, diffuse: white, specular: white, scale: 1.0, tag: instanceTag)
          index += 1
        }
      }
      return data
    }
  }
  
  public static func filterCartesianAtomPositions(for primitive: Primitive, _ filter: (SIMD3<Double>) -> Bool) -> IndexSet
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = primitive.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    let rotationMatrix: double4x4 = double4x4(transformation: double4x4(simd_quatd: primitive.orientation), aroundPoint: primitive.cell.boundingBox.center)
    var data: IndexSet = IndexSet()
    
    if primitive.isPeriodicPrimitive
    {
      let minR: SIMD3<Int32> = primitive.cell.minimumReplica
      let maxR: SIMD3<Int32> = primitive.cell.maximumReplica
      
      for (asymmetricIndex, asymmetricAtom) in asymmetricAtoms.enumerated()
      {
        guard asymmetricAtom.isVisible && asymmetricAtom.isVisibleEnabled else { continue }
        for copy in asymmetricAtom.copies where copy.type == .copy
        {
          let pos: SIMD3<Double> = SIMD3<Double>.flip(v: copy.position, flip: primitive.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
          for k1 in Int(minR.x)...Int(maxR.x)
          {
            for k2 in Int(minR.y)...Int(maxR.y)
            {
              for k3 in Int(minR.z)...Int(maxR.z)
              {
                let fractionalPosition: SIMD3<Double> = SIMD3<Double>(x: pos.x + Double(k1), y: pos.y + Double(k2), z: pos.z + Double(k3)) + primitive.cell.contentShift
                let cartesianPosition: SIMD3<Double> = primitive.cell.convertToCartesian(fractionalPosition)
                let rotated: SIMD4<Double> = rotationMatrix * SIMD4<Double>(x: cartesianPosition.x, y: cartesianPosition.y, z: cartesianPosition.z, w: 1.0)
                let absoluteCartesianPosition: SIMD3<Double> = SIMD3<Double>(rotated.x, rotated.y, rotated.z) + primitive.origin
                if filter(absoluteCartesianPosition)
                {
                  data.insert(asymmetricIndex)
                }
              }
            }
          }
        }
      }
    }
    else
    {
      for (asymmetricIndex, asymmetricAtom) in asymmetricAtoms.enumerated()
      {
        guard asymmetricAtom.isVisible && asymmetricAtom.isVisibleEnabled else { continue }
        for copy in asymmetricAtom.copies where copy.type == .copy
        {
          let pos: SIMD3<Double> = copy.position + primitive.cell.contentShift
          let rotated: SIMD4<Double> = rotationMatrix * SIMD4<Double>(x: pos.x, y: pos.y, z: pos.z, w: 1.0)
          let absoluteCartesianPosition: SIMD3<Double> = SIMD3<Double>(rotated.x, rotated.y, rotated.z) + primitive.origin
          if filter(absoluteCartesianPosition)
          {
            data.insert(asymmetricIndex)
          }
        }
      }
    }
    return data
  }
  
  public static func boundingBox(for primitive: Primitive) -> SKBoundingBox
  {
    if primitive.isPeriodicPrimitive
    {
      let minR: SIMD3<Int32> = primitive.cell.minimumReplica
      let maxR: SIMD3<Int32> = primitive.cell.maximumReplica
      let cell: double3x3 = primitive.cell.unitCell
      
      let c0: SIMD3<Double> = cell * SIMD3<Double>(x: Double(minR.x), y: Double(minR.y), z: Double(minR.z))
      let c1: SIMD3<Double> = cell * SIMD3<Double>(x: Double(maxR.x + 1), y: Double(minR.y), z: Double(minR.z))
      let c2: SIMD3<Double> = cell * SIMD3<Double>(x: Double(maxR.x + 1), y: Double(maxR.y + 1), z: Double(minR.z))
      let c3: SIMD3<Double> = cell * SIMD3<Double>(x: Double(minR.x), y: Double(maxR.y + 1), z: Double(minR.z))
      let c4: SIMD3<Double> = cell * SIMD3<Double>(x: Double(minR.x), y: Double(minR.y), z: Double(maxR.z + 1))
      let c5: SIMD3<Double> = cell * SIMD3<Double>(x: Double(maxR.x + 1), y: Double(minR.y), z: Double(maxR.z + 1))
      let c6: SIMD3<Double> = cell * SIMD3<Double>(x: Double(maxR.x + 1), y: Double(maxR.y + 1), z: Double(maxR.z + 1))
      let c7: SIMD3<Double> = cell * SIMD3<Double>(x: Double(minR.x), y: Double(maxR.y + 1), z: Double(maxR.z + 1))
      
      let minimum: SIMD3<Double> = SIMD3<Double>(x: min(c0.x, c1.x, c2.x, c3.x, c4.x, c5.x, c6.x, c7.x),
                                                 y: min(c0.y, c1.y, c2.y, c3.y, c4.y, c5.y, c6.y, c7.y),
                                                 z: min(c0.z, c1.z, c2.z, c3.z, c4.z, c5.z, c6.z, c7.z))
      let maximum: SIMD3<Double> = SIMD3<Double>(x: max(c0.x, c1.x, c2.x, c3.x, c4.x, c5.x, c6.x, c7.x),
                                                 y: max(c0.y, c1.y, c2.y, c3.y, c4.y, c5.y, c6.y, c7.y),
                                                 z: max(c0.z, c1.z, c2.z, c3.z, c4.z, c5.z, c6.z, c7.z))
      return SKBoundingBox(minimum: minimum, maximum: maximum)
    }
    else
    {
      let asymmetricAtoms: [SKAsymmetricAtom] = primitive.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
      let copies: [SKAtomCopy] = asymmetricAtoms.flatMap { $0.copies }.filter { $0.type == .copy }
      guard !copies.isEmpty else
      {
        return SKBoundingBox(minimum: SIMD3<Double>(0.0, 0.0, 0.0), maximum: SIMD3<Double>(0.0, 0.0, 0.0))
      }

      let transformationMatrix: double4x4 = double4x4(Double3x3: primitive.primitiveTransformationMatrix)
      let primitiveModelMatrix: double4x4 = double4x4(simd_quatd: primitive.primitiveOrientation)
      let combinedShapeMatrix: double4x4 = primitiveModelMatrix * transformationMatrix
      
      let vertices: [RKVertex]
      switch primitive.primitiveShape
      {
      case .ellipsoid:
        vertices = MetalSphereGeometry().vertices
      case .cylinder:
        vertices = MetalCylinderGeometry(r: 1.0, s: primitive.primitiveNumberOfSides).vertices
      case .polygonalPrism:
        vertices = MetalNSidedPrismGeometry(r: 1.0, s: primitive.primitiveNumberOfSides).vertices
      }
      
      var minimum: SIMD3<Double> = SIMD3<Double>(repeating: Double.greatestFiniteMagnitude)
      var maximum: SIMD3<Double> = SIMD3<Double>(repeating: -Double.greatestFiniteMagnitude)
      
      for copy in copies
      {
        let shifted: SIMD3<Double> = copy.position + primitive.cell.contentShift
        let offset: SIMD4<Double> = SIMD4<Double>(shifted.x, shifted.y, shifted.z, 1.0)
        for vertex in vertices
        {
          let vertexPosition: SIMD4<Double> = SIMD4<Double>(Double(vertex.position.x), Double(vertex.position.y), Double(vertex.position.z), Double(vertex.position.w))
          let pos: SIMD4<Double> = combinedShapeMatrix * vertexPosition + offset
          let p: SIMD3<Double> = SIMD3<Double>(pos.x, pos.y, pos.z)
          minimum = min(minimum, p)
          maximum = max(maximum, p)
        }
      }
      return SKBoundingBox(minimum: minimum, maximum: maximum)
    }
  }
  
  public static func effectiveCell(for primitive: Primitive) -> SKCell
  {
    return primitive.isPeriodicPrimitive ? primitive.cell : SKCell(boundingBox: primitive.cell.boundingBox)
  }
  
  public static func centerOfMassOfSelection(for primitive: Primitive, atoms: [SKAtomCopy]) -> SIMD3<Double>
  {
    guard !atoms.isEmpty else { return SIMD3<Double>(0.0, 0.0, 0.0) }
    
    if primitive.isPeriodicPrimitive
    {
      var cosSum: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
      var sinSum: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
      let count: Double = Double(atoms.count)
      for atom in atoms
      {
        let angle: SIMD3<Double> = atom.position * 2.0 * Double.pi
        cosSum += SIMD3<Double>(cos(angle.x), cos(angle.y), cos(angle.z))
        sinSum += SIMD3<Double>(sin(angle.x), sin(angle.y), sin(angle.z))
      }
      cosSum /= count
      sinSum /= count
      let comFrac: SIMD3<Double> = SIMD3<Double>((atan2(-sinSum.x, -cosSum.x) + Double.pi) / (2.0 * Double.pi),
                                                 (atan2(-sinSum.y, -cosSum.y) + Double.pi) / (2.0 * Double.pi),
                                                 (atan2(-sinSum.z, -cosSum.z) + Double.pi) / (2.0 * Double.pi))
      return primitive.cell.convertToCartesian(comFrac)
    }
    else
    {
      var com: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
      for atom in atoms
      {
        com += atom.position
      }
      return com / Double(atoms.count)
    }
  }
  
  public static func matrixOfInertia(for primitive: Primitive, atoms: [SKAtomCopy]) -> double3x3
  {
    var inertiaMatrix: double3x3 = double3x3()
    let com: SIMD3<Double> = centerOfMassOfSelection(for: primitive, atoms: atoms)
    if primitive.isPeriodicPrimitive
    {
      let fracCom: SIMD3<Double> = primitive.cell.convertToFractional(com)
      for atom in atoms
      {
        var ds: SIMD3<Double> = atom.position - fracCom
        ds -= floor(ds + SIMD3<Double>(0.5, 0.5, 0.5))
        let dr: SIMD3<Double> = primitive.cell.convertToCartesian(ds)
        accumulateUnitMassInertia(&inertiaMatrix, dr: dr)
      }
    }
    else
    {
      for atom in atoms
      {
        let dr: SIMD3<Double> = atom.position - com
        accumulateUnitMassInertia(&inertiaMatrix, dr: dr)
      }
    }
    return inertiaMatrix
  }
  
  private static func accumulateUnitMassInertia(_ m: inout double3x3, dr: SIMD3<Double>)
  {
    m[0][0] += dr.y * dr.y + dr.z * dr.z
    m[0][1] -= dr.x * dr.y
    m[0][2] -= dr.x * dr.z
    m[1][0] -= dr.y * dr.x
    m[1][1] += dr.x * dr.x + dr.z * dr.z
    m[1][2] -= dr.y * dr.z
    m[2][0] -= dr.z * dr.x
    m[2][1] -= dr.z * dr.y
    m[2][2] += dr.x * dr.x + dr.y * dr.y
  }
  
  public static func translatedPositionsSelectionCartesian(for primitive: Primitive, atoms: [SKAsymmetricAtom], by translation: SIMD3<Double>) -> [SIMD3<Double>]
  {
    if primitive.isPeriodicPrimitive
    {
      let fractionalTranslation: SIMD3<Double> = primitive.cell.convertToFractional(translation)
      return atoms.map{$0.position + fractionalTranslation}
    }
    return atoms.map{$0.position + translation}
  }
  
  public static func translatedBodyFramePositionsSelectionCartesian(for primitive: Primitive, atoms: [SKAsymmetricAtom], by shift: SIMD3<Double>) -> [SIMD3<Double>]
  {
    let translation: SIMD3<Double> = primitive.selectionBodyFixedBasis * shift
    return translatedPositionsSelectionCartesian(for: primitive, atoms: atoms, by: translation)
  }
  
  public static func rotatedPositionsSelectionCartesian(for primitive: Primitive, atoms: [SKAsymmetricAtom], by quaternion: simd_quatd) -> [SIMD3<Double>]
  {
    return rotatedPositions(for: primitive, atoms: atoms, rotationMatrix: double3x3(quaternion))
  }
  
  public static func rotatedBodyFramePositionsSelectionCartesian(for primitive: Primitive, atoms: [SKAsymmetricAtom], by quaternion: simd_quatd) -> [SIMD3<Double>]
  {
    let basis: double3x3 = primitive.selectionBodyFixedBasis
    return rotatedPositions(for: primitive, atoms: atoms, rotationMatrix: basis * double3x3(quaternion) * basis.inverse)
  }
  
  private static func rotatedPositions(for primitive: Primitive, atoms: [SKAsymmetricAtom], rotationMatrix: double3x3) -> [SIMD3<Double>]
  {
    let copies: [SKAtomCopy] = atoms.flatMap{$0.copies}.filter{$0.type == .copy}
    let com: SIMD3<Double> = centerOfMassOfSelection(for: primitive, atoms: copies)
    
    if primitive.isPeriodicPrimitive
    {
      let comFrac: SIMD3<Double> = primitive.cell.convertToFractional(com)
      return atoms.map { atom in
        var ds: SIMD3<Double> = fract(atom.position) - comFrac
        ds -= floor(ds + SIMD3<Double>(0.5, 0.5, 0.5))
        let rotated: SIMD3<Double> = rotationMatrix * primitive.cell.convertToCartesian(ds)
        return fract(primitive.cell.convertToFractional(rotated) + comFrac)
      }
    }
    else
    {
      return atoms.map { atom in
        return rotationMatrix * (atom.position - com) + com
      }
    }
  }
  
  public static func absoluteCartesianModelPosition(for primitive: Primitive, position: SIMD3<Double>, replicaPosition: SIMD3<Int32>) -> SIMD3<Double>
  {
    if primitive.isPeriodicPrimitive
    {
      let pos: SIMD3<Double> = SIMD3<Double>.flip(v: position, flip: primitive.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
      let fractionalPosition: SIMD3<Double> = SIMD3<Double>(x: pos.x + Double(replicaPosition.x), y: pos.y + Double(replicaPosition.y), z: pos.z + Double(replicaPosition.z)) + primitive.cell.contentShift
      return primitive.cell.convertToCartesian(fractionalPosition)
    }
    return position + primitive.cell.contentShift
  }
  
  public static func absoluteCartesianScenePosition(for primitive: Primitive, position: SIMD3<Double>, replicaPosition: SIMD3<Int32>) -> SIMD3<Double>
  {
    let rotationMatrix: double4x4 = double4x4(transformation: double4x4(simd_quatd: primitive.orientation), aroundPoint: primitive.cell.boundingBox.center)
    let modelPosition: SIMD3<Double> = absoluteCartesianModelPosition(for: primitive, position: position, replicaPosition: replicaPosition)
    let rotated: SIMD4<Double> = rotationMatrix * SIMD4<Double>(x: modelPosition.x, y: modelPosition.y, z: modelPosition.z, w: 1.0)
    return SIMD3<Double>(rotated.x, rotated.y, rotated.z) + primitive.origin
  }
  
  public static func expandSymmetry(asymmetricAtom: SKAsymmetricAtom)
  {
    if asymmetricAtom.copies.count != 1
    {
      let newAtom: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: asymmetricAtom, position: asymmetricAtom.position)
      newAtom.type = .copy
      asymmetricAtom.copies = [newAtom]
    }
    else
    {
      asymmetricAtom.copies[0].type = .copy
      asymmetricAtom.copies[0].position = asymmetricAtom.position
    }
  }
}
