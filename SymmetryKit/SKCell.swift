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
import BinaryCodable
import simd
import MathKit

public struct SKCell: BinaryDecodable, BinaryEncodable
{
  private static var classVersionNumber: Int = 2
  
  public var zValue: Int = 1
  public var inverseUnitCell: double3x3 = double3x3()
  
  public var fullCell: double3x3 = double3x3()
  public var inverseFullCell: double3x3 = double3x3()
  
  public var boundingBox: SKBoundingBox = SKBoundingBox()
  
  public var contentShift: SIMD3<Double> = SIMD3<Double>(x: 0.0, y: 0.0, z: 0.0)
  public var contentFlip: Bool3 = Bool3(false,false,false)
  
  public var precision: Double = 1e-2
  
  public var enclosingBoundingBox: SKBoundingBox
  {
    let c0: SIMD3<Double> = unitCell * SIMD3<Double>(x: Double(minimumReplica.x),  y: Double(minimumReplica.y),  z: Double(minimumReplica.z))
    let c1: SIMD3<Double> = unitCell * SIMD3<Double>(x: Double(maximumReplica.x+1), y: Double(minimumReplica.y),   z: Double(minimumReplica.z))
    let c2: SIMD3<Double> = unitCell * SIMD3<Double>(x: Double(maximumReplica.x+1), y: Double(maximumReplica.y+1), z: Double(minimumReplica.z))
    let c3: SIMD3<Double> = unitCell * SIMD3<Double>(x: Double(minimumReplica.x),   y: Double(maximumReplica.y+1), z: Double(minimumReplica.z))
    let c4: SIMD3<Double> = unitCell * SIMD3<Double>(x: Double(minimumReplica.x),   y: Double(minimumReplica.y),   z: Double(maximumReplica.z+1))
    let c5: SIMD3<Double> = unitCell * SIMD3<Double>(x: Double(maximumReplica.x+1), y: Double(minimumReplica.y),   z: Double(maximumReplica.z+1))
    let c6: SIMD3<Double> = unitCell * SIMD3<Double>(x: Double(maximumReplica.x+1), y: Double(maximumReplica.y+1), z: Double(maximumReplica.z+1))
    let c7: SIMD3<Double> = unitCell * SIMD3<Double>(x: Double(minimumReplica.x),   y: Double(maximumReplica.y+1), z: Double(maximumReplica.z+1))
    
    let minimum = SIMD3<Double>(x: min(c0.x, c1.x, c2.x, c3.x, c4.x, c5.x, c6.x, c7.x),
                          y: min(c0.y, c1.y, c2.y, c3.y, c4.y, c5.y, c6.y, c7.y),
                          z: min(c0.z, c1.z, c2.z, c3.z, c4.z, c5.z, c6.z, c7.z))
    
    let maximum = SIMD3<Double>(x: max(c0.x, c1.x, c2.x, c3.x, c4.x, c5.x, c6.x, c7.x),
                          y: max(c0.y, c1.y, c2.y, c3.y, c4.y, c5.y, c6.y, c7.y),
                          z: max(c0.z, c1.z, c2.z, c3.z, c4.z, c5.z, c6.z, c7.z))
    
    return SKBoundingBox(minimum: minimum, maximum: maximum)
  }
  
  private var corners: [SIMD3<Double>]
  {
    return [SIMD3<Double>(x: 0.0, y: 0.0, z: 0.0),
            SIMD3<Double>(x: 1.0, y: 0.0, z: 0.0),
            SIMD3<Double>(x: 1.0, y: 1.0, z: 0.0),
            SIMD3<Double>(x: 0.0, y: 1.0, z: 0.0),
            SIMD3<Double>(x: 0.0, y: 0.0, z: 1.0),
            SIMD3<Double>(x: 1.0, y: 0.0, z: 1.0),
            SIMD3<Double>(x: 1.0, y: 1.0, z: 1.0),
            SIMD3<Double>(x: 0.0, y: 1.0, z: 1.0)]
  }
  
  
  public var unitCell: double3x3
  {
    didSet
    {
      inverseUnitCell = unitCell.inverse
      updateFullCell()
    }
  }
  
  // The full cell is the unit cell scaled by the replica counts, and the bounding box encloses it; every change of
  // the unit cell or the replicas has to carry both along (no setter but the one of the lattice parameters did so
  // for the bounding box).
  private mutating func updateFullCell()
  {
    let dx: Double = Double(maximumReplica.x - minimumReplica.x + 1)
    let dy: Double = Double(maximumReplica.y - minimumReplica.y + 1)
    let dz: Double = Double(maximumReplica.z - minimumReplica.z + 1)
    
    fullCell = double3x3([dx * unitCell[0], dy * unitCell[1], dz * unitCell[2]])
    inverseFullCell = fullCell.inverse
    
    boundingBox = enclosingBoundingBox
  }
  
  // exact 0 and 1 for right angles: cos(pi/2) is 6e-17 in floating point, sin(0) is 0
  private static func cosCellAngle(_ angle: Double) -> Double
  {
    return sin(0.5 * Double.pi - angle)
  }
  
  private static func sinCellAngle(_ angle: Double) -> Double
  {
    return cos(0.5 * Double.pi - angle)
  }
  
  // The unit cell of the lattice parameters in the canonical frame (a along x, b in the xy-plane), with exact zeros
  // for right angles.
  private static func canonicalUnitCell(a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double) -> double3x3
  {
    let cosAlpha: Double = cosCellAngle(alpha)
    let cosBeta: Double = cosCellAngle(beta)
    let cosGamma: Double = cosCellAngle(gamma)
    let sinGamma: Double = sinCellAngle(gamma)
    
    let temp: Double = (cosAlpha - cosGamma * cosBeta) / sinGamma
    
    let v1: SIMD3<Double> = SIMD3<Double>(x: a, y: 0.0, z: 0.0)
    let v2: SIMD3<Double> = SIMD3<Double>(x: b * cosGamma, y: b * sinGamma, z: 0.0)
    let v3: SIMD3<Double> = SIMD3<Double>(x: c * cosBeta, y: c * temp, z: c * sqrt(max(0.0, 1.0 - cosBeta * cosBeta - temp * temp)))
    return double3x3([v1, v2, v3])
  }
  
  // The transformation that takes the canonical frame (a along x, b in the xy-plane) to the frame the cell is actually
  // in: the identity for a cell in the canonical frame (kept exactly, so that its zeros stay exact), otherwise the cell
  // times the inverse of its canonical form. Axes rebuilt from new lattice parameters are carried over with it, so
  // that a rotated cell keeps its orientation.
  private var orientation: double3x3
  {
    // only a triangular cell with a positive diagonal is the canonical form: a triangular one with a negative diagonal
    // entry is rotated (by 180 degrees about an axis) or left-handed, and keeps that orientation through the product
    if unitCell[0][1] == 0.0 && unitCell[0][2] == 0.0 && unitCell[1][2] == 0.0 &&
       unitCell[0][0] > 0.0 && unitCell[1][1] > 0.0 && unitCell[2][2] > 0.0
    {
      return matrix_identity_double3x3
    }
    return unitCell * SKCell.canonicalUnitCell(a: self.a, b: self.b, c: self.c, alpha: self.alpha, beta: self.beta, gamma: self.gamma).inverse
  }
  
  // An axis brought to a length. An axis of no length has no direction to keep, and takes the given one (the ratio
  // of the lengths was a division by zero, and the cell not a number).
  private static func scaledAxis(_ axis: SIMD3<Double>, length newLength: Double, fallback: SIMD3<Double>) -> SIMD3<Double>
  {
    let current: Double = length(axis)
    return current > 0.0 ? (newLength / current) * axis : newLength * fallback
  }
  
  // The angle between two axes. Clamped: round-off puts the cosine of (nearly) collinear axes a little beyond +-1,
  // where acos gives NaN.
  private static func angle(_ u: SIMD3<Double>, _ v: SIMD3<Double>) -> Double
  {
    let cosine: Double = dot(u, v) / (length(u) * length(v))
    return acos(Swift.min(Swift.max(cosine, -1.0), 1.0))
  }
  
  
  public  init()
  {
    self.init(a: 20.0, b: 20.0, c: 20.0, alpha: 90.0*Double.pi/180.0, beta: 90.0*Double.pi/180.0, gamma: 90.0*Double.pi/180.0)
  }
  
  public init(a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double)
  {
    // exact zeros for right angles (see canonicalUnitCell)
    unitCell = SKCell.canonicalUnitCell(a: a, b: b, c: c, alpha: alpha, beta: beta, gamma: gamma)
    inverseUnitCell = unitCell.inverse
    updateFullCell()
  }
  
  public init(boundingBox: SKBoundingBox)
  {
    self.minimumReplica = SIMD3<Int32>(0,0,0)
    self.maximumReplica = SIMD3<Int32>(0,0,0)
    
    // a flat box, that of a planar molecule, is given a thickness: a cell without volume has no inverse
    let minimumThickness: Double = 1.0e-6
    let v1: SIMD3<Double> = SIMD3<Double>(max(fabs(boundingBox.maximum.x-boundingBox.minimum.x), minimumThickness), 0.0, 0.0)
    let v2: SIMD3<Double> = SIMD3<Double>(0.0, max(fabs(boundingBox.maximum.y-boundingBox.minimum.y), minimumThickness), 0.0)
    let v3: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, max(fabs(boundingBox.maximum.z-boundingBox.minimum.z), minimumThickness))
    
    unitCell = double3x3([v1, v2, v3])
    inverseUnitCell = unitCell.inverse
    fullCell = unitCell
    inverseFullCell = fullCell.inverse
    self.boundingBox = self.enclosingBoundingBox
  }
  
  
  public init(cell: SKCell)
  {
    self.unitCell = cell.unitCell
    self.inverseUnitCell = cell.inverseUnitCell
    self.fullCell = cell.fullCell
    self.inverseFullCell = cell.inverseFullCell
    self.boundingBox = cell.boundingBox
    self.contentShift = cell.contentShift
  }
  
  public init(unitCell: double3x3)
  {
    self.unitCell = unitCell
    self.inverseUnitCell = unitCell.inverse
    self.fullCell = unitCell
    self.inverseFullCell = unitCell.inverse
    self.boundingBox = self.enclosingBoundingBox
  }
  
  
  public var minimumReplica: SIMD3<Int32> = SIMD3<Int32>(0,0,0)
  {
    didSet
    {
      updateFullCell()
    }
  }
  
  public var maximumReplica: SIMD3<Int32> = SIMD3<Int32>(0,0,0)
  {
    didSet
    {
      updateFullCell()
    }
  }
  
  
  // assumes for-loop in order (outer to inner): (1) atoms, (2) x, (3) y, (4) z
  public func replicaFromIndex(_ index: Int) -> SIMD3<Int32>
  {
    let dx: Int = maximumReplicaX - minimumReplicaX + 1
    let dy: Int = maximumReplicaY - minimumReplicaY + 1
    let dz: Int = maximumReplicaZ - minimumReplicaZ + 1
    let n: Int = dx * dy * dz
    
    // no replicas (a maximum below a minimum) is a division by zero, and a negative index a negative remainder
    if dx <= 0 || dy <= 0 || dz <= 0
    {
      return minimumReplica
    }
    let wrapped: Int = ((index % n) + n) % n
    
    // (the order of the atom instances in this port: x slowest, z fastest; raspa3 instances in the order of its
    // renderTranslationVectors and decodes x fastest)
    let k1 = ( wrapped / (dz * dy) ) + minimumReplicaX
    let k2 = ( wrapped / dz ) % dy + minimumReplicaY
    let k3 = wrapped % dz + minimumReplicaZ
    
    return SIMD3<Int32>(x: Int32(k1), y: Int32(k2), z: Int32(k3))
  }
  
  public init(superCell: SKCell)
  {
    let v1: SIMD3<Double> = Double(superCell.maximumReplica.x - superCell.minimumReplica.x + 1) * superCell.unitCell[0]
    let v2: SIMD3<Double> = Double(superCell.maximumReplica.y - superCell.minimumReplica.y + 1) * superCell.unitCell[1]
    let v3: SIMD3<Double> = Double(superCell.maximumReplica.z - superCell.minimumReplica.z + 1) * superCell.unitCell[2]
    unitCell = double3x3([v1, v2, v3])
    inverseUnitCell = unitCell.inverse
    fullCell = unitCell
    inverseFullCell = fullCell.inverse
    
    minimumReplica = SIMD3<Int32>(0,0,0)
    maximumReplica = SIMD3<Int32>(0,0,0)
    
    boundingBox = enclosingBoundingBox
  }
  
  
  
  public var box: double3x3
  {
    get
    {
      return fullCell
    }
    set(newValue)
    {
      // a maximum below a minimum is no replica to divide over
      let dx: Double = Double(max(maximumReplica.x - minimumReplica.x + 1, 1))
      let dy: Double = Double(max(maximumReplica.y - minimumReplica.y + 1, 1))
      let dz: Double = Double(max(maximumReplica.z - minimumReplica.z + 1, 1))
      
      // the unit cell is the box divided over the replicas (the old unit cell used to be divided instead, and the
      // box itself was overwritten by the observer of the unit cell); the observer of the unit cell updates the
      // inverse unit cell and the bounding box
      unitCell = double3x3([newValue[0] / dx, newValue[1] / dy, newValue[2] / dz])
      
      // the box is the one that was given
      fullCell = newValue
      inverseFullCell = newValue.inverse
    }
  }
  
  public var translationVectors: [SIMD3<Double>]
  {
    var vectors: [SIMD3<Double>] = []
    
    for k3 in minimumReplicaZ...maximumReplicaZ
    {
      for k2 in minimumReplicaY...maximumReplicaY
      {
        for k1 in minimumReplicaX...maximumReplicaX
        {
          vectors.append(SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3)))
        }
      }
    }
    
    return vectors
  }
  
  public var renderTranslationVectors: [SIMD4<Float>]
  {
    var vectors: [SIMD4<Float>] = []
    
    for k3 in minimumReplica.z...maximumReplica.z
    {
      for k2 in minimumReplica.y...maximumReplica.y
      {
        for k1 in minimumReplica.x...maximumReplica.x
        {
          vectors.append(SIMD4<Float>(x: Float(k1), y: Float(k2), z: Float(k3), w: 0.0))
        }
      }
    }
    
    return vectors
  }
  
  public var numberOfReplicas: SIMD3<Int32>
  {
    let dx = maximumReplica.x - minimumReplica.x + 1
    let dy = maximumReplica.y - minimumReplica.y + 1
    let dz = maximumReplica.z - minimumReplica.z + 1
      
    return SIMD3<Int32>(dx,dy,dz)
  }
  
  public var totalNumberOfReplicas: Int
  {
    let dx = maximumReplica.x - minimumReplica.x + 1
    let dy = maximumReplica.y - minimumReplica.y + 1
    let dz = maximumReplica.z - minimumReplica.z + 1
      
    return Int(dx * dy * dz)
  }
  
  public var minimumReplicaX: Int
  {
    get
    {
      return Int(minimumReplica.x)
    }
    set
    {
      // (the observer of the replicas updates the full cell and the bounding box)
      minimumReplica.x = Int32(newValue)
    }
  }
  
  public var minimumReplicaY: Int
  {
    get
    {
      return Int(minimumReplica.y)
    }
    set
    {
      // (the observer of the replicas updates the full cell and the bounding box)
      minimumReplica.y = Int32(newValue)
    }
  }
  
  public var minimumReplicaZ: Int
  {
    get
    {
      return Int(minimumReplica.z)
    }
    set
    {
      // (the observer of the replicas updates the full cell and the bounding box)
      minimumReplica.z = Int32(newValue)
    }
  }
  
  public var maximumReplicaX: Int
  {
    get
    {
      return Int(maximumReplica.x)
    }
    set(newValue)
    {
      // (the observer of the replicas updates the full cell and the bounding box)
      maximumReplica.x = Int32(newValue)
    }
  }
  
  public var maximumReplicaY: Int
  {
    get
    {
      return Int(maximumReplica.y)
    }
    set
    {
      // (the observer of the replicas updates the full cell and the bounding box)
      maximumReplica[1] = Int32(newValue)
    }
  }
  
  public var maximumReplicaZ: Int
  {
    get
    {
      return Int(maximumReplica.z)
    }
    set
    {
      // (the observer of the replicas updates the full cell and the bounding box)
      maximumReplica.z = Int32(newValue)
    }
  }
  
  
  
  public var lengths: (a: Double, b: Double, c: Double)
  {
    let column1: SIMD3<Double> = unitCell[0]
    let column2: SIMD3<Double> = unitCell[1]
    let column3: SIMD3<Double> = unitCell[2]
    let length1: Double = length(column1)
    let length2: Double = length(column2)
    let length3: Double = length(column3)
    return (length1,length2, length3)
  }
  
  public var a: Double
  {
    get
    {
      return length(unitCell[0])
    }
    set(newValue)
    {
      // the axis is scaled where it is, so that a rotated cell keeps its orientation (the cell used to be rebuilt
      // in the canonical frame); the observer of the unit cell updates the full cell and the bounding box
      unitCell = double3x3([SKCell.scaledAxis(unitCell[0], length: newValue, fallback: SIMD3<Double>(1.0, 0.0, 0.0)), unitCell[1], unitCell[2]])
    }
  }
  
  public var b: Double
  {
    get
    {
      return length(unitCell[1])
    }
    set(newValue)
    {
      // the axis is scaled where it is, so that a rotated cell keeps its orientation (the cell used to be rebuilt
      // in the canonical frame); the observer of the unit cell updates the full cell and the bounding box
      unitCell = double3x3([unitCell[0], SKCell.scaledAxis(unitCell[1], length: newValue, fallback: SIMD3<Double>(0.0, 1.0, 0.0)), unitCell[2]])
    }
  }
  
  public var c: Double
  {
    get
    {
      return length(unitCell[2])
    }
    set(newValue)
    {
      // the axis is scaled where it is, so that a rotated cell keeps its orientation (the cell used to be rebuilt
      // in the canonical frame); the observer of the unit cell updates the full cell and the bounding box
      unitCell = double3x3([unitCell[0], unitCell[1], SKCell.scaledAxis(unitCell[2], length: newValue, fallback: SIMD3<Double>(0.0, 0.0, 1.0))])
    }
  }
  
  public var alpha: Double
  {
    get
    {
      return SKCell.angle(unitCell[1], unitCell[2])
    }
    set(newValue)
    {
      // all three axes from the lattice parameters, carried into the frame the cell is in (the cell used to be
      // rebuilt in the canonical frame, which turned a rotated cell)
      unitCell = self.orientation * SKCell.canonicalUnitCell(a: self.a, b: self.b, c: self.c, alpha: newValue, beta: self.beta, gamma: self.gamma)
    }
  }
  
  public var beta: Double
  {
    get
    {
      return SKCell.angle(unitCell[0], unitCell[2])
    }
    set(newValue)
    {
      // all three axes from the lattice parameters, carried into the frame the cell is in (the cell used to be
      // rebuilt in the canonical frame, which turned a rotated cell)
      unitCell = self.orientation * SKCell.canonicalUnitCell(a: self.a, b: self.b, c: self.c, alpha: self.alpha, beta: newValue, gamma: self.gamma)
    }
  }
  
  public var gamma: Double
  {
    get
    {
      return SKCell.angle(unitCell[0], unitCell[1])
    }
    set(newValue)
    {
      // all three axes from the lattice parameters, carried into the frame the cell is in (the cell used to be
      // rebuilt in the canonical frame, which turned a rotated cell)
      unitCell = self.orientation * SKCell.canonicalUnitCell(a: self.a, b: self.b, c: self.c, alpha: self.alpha, beta: self.beta, gamma: newValue)
    }
  }
  
  public var latticeParameters: (a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double)
  {
    get
    {
      let column1: SIMD3<Double> = unitCell[0]
      let column2: SIMD3<Double> = unitCell[1]
      let column3: SIMD3<Double> = unitCell[2]
      let length1: Double = length(column1)
      let length2: Double = length(column2)
      let length3: Double = length(column3)
    
      return (length1,length2,length3,
              SKCell.angle(column2, column3),
              SKCell.angle(column1, column3),
              SKCell.angle(column1, column2))
    }
    set(newValue)
    {
      // all six parameters at once: the cell in the canonical frame (the observer of the unit cell updates the
      // inverse, the full cell and the bounding box)
      unitCell = SKCell.canonicalUnitCell(a: newValue.a, b: newValue.b, c: newValue.c, alpha: newValue.alpha, beta: newValue.beta, gamma: newValue.gamma)
    }
  }
  
  public var orthorhombic: Bool
  {
    let angles: (a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double) = self.latticeParameters
    
    return (fabs(angles.alpha - Double.pi / 2.0) < 0.001) && (fabs(angles.beta - Double.pi / 2.0) < 0.001) && (fabs(angles.gamma - Double.pi / 2.0) < 0.001)
  }
  
  public var volume: Double
  {
    let column1: SIMD3<Double> = unitCell[0]
    let column2: SIMD3<Double> = unitCell[1]
    let column3: SIMD3<Double> = unitCell[2]
    
    let v2: SIMD3<Double> = cross(column2, column3)
    
    // the triple product is signed: a left-handed cell has a negative determinant but the same volume
    return fabs(dot(column1,v2))
  }
  
  public var perpendicularWidths: SIMD3<Double>
  {
    let column1: SIMD3<Double> = unitCell[0]
    let column2: SIMD3<Double> = unitCell[1]
    let column3: SIMD3<Double> = unitCell[2]
    
    let v1: SIMD3<Double> = cross(column1, column2)
    let v2: SIMD3<Double> = cross(column2, column3)
    let v3: SIMD3<Double> = cross(column3, column1)
    
    // the widths are distances between opposite faces, so the signed triple product of a left-handed cell is not
    // taken as it is (the widths came out negative)
    let volume: Double = fabs(dot(column1,v2))
    
    return SIMD3<Double>(x: volume/length(v2), y: volume/length(v3), z: volume/length(v1))
  }
  
  public var properties: (volume: Double, perpendicularWidths: SIMD3<Double>, lengths: (a: Double, b: Double, c: Double), angles: (alpha: Double, beta: Double,gamma: Double))
  {
    let column1: SIMD3<Double> = unitCell[0]
    let column2: SIMD3<Double> = unitCell[1]
    let column3: SIMD3<Double> = unitCell[2]
    let a: Double = length(column1)
    let b: Double = length(column2)
    let c: Double = length(column3)
    let lengths: (Double, Double, Double) = (a,b,c)
    
    let v1: SIMD3<Double> = cross(column1, column2)
    let v2: SIMD3<Double> = cross(column2, column3)
    let v3: SIMD3<Double> = cross(column3, column1)
    
    
    let volume: Double = fabs(dot(column1,v2))
    
    let perpendicularWidths: SIMD3<Double> = SIMD3<Double>(x: volume/length(v2), y: volume/length(v3), z: volume/length(v1))
    
    let angles: (Double, Double, Double) = (SKCell.angle(column2, column3),
                                            SKCell.angle(column1, column3),
                                            SKCell.angle(column1, column2))
    
    return (volume, perpendicularWidths, lengths, angles)
  }
  
  public func applyFullCellBoundaryCondition(_ dr: SIMD3<Double>) -> SIMD3<Double>
  {
    // convert from xyz to abc
    var s: SIMD3<Double> = inverseFullCell * dr
    
    // apply boundary condition
    s.x -= rint(s.x)
    s.y -= rint(s.y)
    s.z -= rint(s.z)
    
    // convert from abc to xyz and return value
    return fullCell * s
  }
  
  public func applyUnitCellBoundaryCondition(_ dr: SIMD3<Double>) -> SIMD3<Double>
  {
    // convert from xyz to abc
    var s: SIMD3<Double> = inverseUnitCell * dr
    
    // apply boundary condition
    s.x -= rint(s.x)
    s.y -= rint(s.y)
    s.z -= rint(s.z)
    
    // convert from abc to xyz and return value
    return unitCell * s
  }
  
  
  public func convertToCartesian(_ s: SIMD3<Double>) -> SIMD3<Double>
  {
    return unitCell * s
  }
  
  public func convertToFractional(_ s: SIMD3<Double>) -> SIMD3<Double>
  {
    return inverseUnitCell * s
  }
  
  public func convertToNormalizedFractional(_ r: SIMD3<Double>) -> SIMD3<Double>
  {
    var s: SIMD3<Double> = inverseUnitCell * r
    
    s.x -= rint(s.x)
    s.y -= rint(s.y)
    s.z -= rint(s.z)
    
    if(s.x<0.0)
    {
      s.x += 1.0
    }
    if(s.x>1.0)
    {
      s.x -= 1.0
    }
    
    if(s.y<0.0)
    {
      s.y += 1.0
    }
    if(s.y>1.0)
    {
      s.y -= 1.0
    }
    
    if(s.z<0.0)
    {
      s.z += 1.0
    }
    if(s.z>1.0)
    {
      s.z -= 1.0
    }
    return s
    
  }
  
  public func numberOfReplicas(forCutoff cutoff: Double) -> SIMD3<Int32>
  {
    let column1: SIMD3<Double> = unitCell[0]
    let column2: SIMD3<Double> = unitCell[1]
    let column3: SIMD3<Double> = unitCell[2]
    
    let v1: SIMD3<Double> = cross(column1, column2)
    let v2: SIMD3<Double> = cross(column2, column3)
    let v3: SIMD3<Double> = cross(column3, column1)
    
    // as in perpendicularWidths: a left-handed cell gave negative widths and so zero or negative replica counts
    let volume: Double = fabs(dot(column1,v2))
    
    let perpendicularWith: SIMD3<Double> = SIMD3<Double>(x: volume/length(v2), y: volume/length(v3), z: volume/length(v1))
    
    // (a width added to in the denominator gave one replica too few to a cell just narrower than a multiple of twice
    // the cut-off)
    let replicas: SIMD3<Int32> = SIMD3<Int32>(Int32(ceil(2.0 * cutoff / perpendicularWith.x)),
                              Int32(ceil(2.0 * cutoff / perpendicularWith.y)),
                              Int32(ceil(2.0 * cutoff / perpendicularWith.z)))
    
    
    return replicas
  }
  
  public static func average(_ cells: [SKCell]) -> SKCell
  {
    //let cell: RKCell = RKCell(a: 0.0, b: 0.0, c: 0.0, alpha: 0.0, beta: 0.0, gamma: 0.0)
    
    //return cells.reduce(cell, combine: +) / Double(cells.count)
    let cell: (a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double) = (0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
    let avg: (a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double) = cells.reduce(cell){ $0 + $1.latticeParameters } / Double(cells.count)
    return SKCell(a: avg.a, b: avg.b, c: avg.c, alpha: avg.alpha, beta: avg.beta, gamma: avg.gamma)
  }
  
  public func binaryEncode(to encoder: BinaryEncoder)
  {
    encoder.encode(SKCell.classVersionNumber)
    
    encoder.encode(unitCell)
    encoder.encode(minimumReplica)
    encoder.encode(maximumReplica)
    
    encoder.encode(unitCell)
    encoder.encode(inverseUnitCell)
    
    encoder.encode(fullCell)
    encoder.encode(inverseFullCell)
    
    encoder.encode(boundingBox)
    
    encoder.encode(contentShift)
    
    encoder.encode(precision)
    
    encoder.encode(contentFlip)
  }
  
  public init(fromBinary decoder: BinaryDecoder) throws
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    if readVersionNumber > SKCell.classVersionNumber
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    unitCell = try decoder.decode(double3x3.self)
    minimumReplica = try decoder.decode(SIMD3<Int32>.self)
    maximumReplica = try decoder.decode(SIMD3<Int32>.self)
    
    unitCell = try decoder.decode(double3x3.self)
    inverseUnitCell = try decoder.decode(double3x3.self)
    
    fullCell = try decoder.decode(double3x3.self)
    inverseFullCell = try decoder.decode(double3x3.self)
    
    boundingBox = try decoder.decode(SKBoundingBox.self)
    
    contentShift = try decoder.decode(SIMD3<Double>.self)
    
    precision = try decoder.decode(Double.self)
    
    if readVersionNumber >= 2 // introduced in version 2
    {
      contentFlip = try decoder.decode(Bool3.self)
    }
  }
  
}

public func +(left: SKCell, right: SKCell) -> SKCell
{
  let cell1: (a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double) = left.latticeParameters
  let cell2: (a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double) = right.latticeParameters
  
  return SKCell(a: cell1.a + cell2.a,
                b: cell1.b + cell2.b,
                c: cell1.c + cell2.c,
                alpha: cell1.alpha + cell2.alpha,
                beta: cell1.beta + cell2.beta,
                gamma: cell1.gamma + cell2.gamma)
}

public func /(left: SKCell, right: Double) -> SKCell
{
  let cell1: (a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double) = left.latticeParameters
  return SKCell(a: cell1.a / right,
                b: cell1.b / right,
                c: cell1.c / right,
                alpha: cell1.alpha / right,
                beta: cell1.beta / right,
                gamma: cell1.gamma / right)
}

public func +(left: (a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double), right: (a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double)) -> (a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double)
{
  return (left.a + right.a, left.b + right.b, left.c + right.c, left.alpha + right.alpha, left.beta + right.beta, left.gamma + right.gamma)
}

public func /(left: (a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double), right: Double) -> (a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double)
{
  return (left.a / right, left.b / right, left.c / right, left.alpha / right, left.beta / right, left.gamma / right)
}

