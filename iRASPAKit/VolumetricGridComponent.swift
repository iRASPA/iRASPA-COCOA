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
import RenderKit
import SymmetryKit
import BinaryCodable

/// Composed volumetric scalar-field component shared by standalone volumetric objects
/// (`VolumetricData`, `RASPAVolumetricData`, `VTKVolumetricData`) and atomic+volumetric
/// structures (`VASPVolumetricData`, `GaussianCubeVolumetricData`).
///
/// Centralizes raw data-type normalization, summary statistics (`range`, `average`, `variance`),
/// encompassing power-of-two texture packing (`gridData`), periodic gradient computation
/// (`gridValueAndGradientData`), and composed binary serialization.
public final class VolumetricGridComponent
{
  private static let codecVersion: Int = 2
  
  /// Owning structure (when attached to an atomic+volumetric `Structure`); wired automatically by `Structure.volumetricGrid`.
  public weak var owner: Structure? = nil
  
  public var dimensions: SIMD3<Int32> = SIMD3<Int32>()
  public var spacing: SIMD3<Double> = SIMD3<Double>()
  public var range: (Double, Double) = (0.0, 0.0)
  public var data: Data = Data()
  public var average: Double = 0.0
  public var variance: Double = 0.0
  public var vaspType: SKStructure.VASPType = .CHGCAR
  public var sourceKind: Object.ObjectType = .volumetricData
  
  public init()
  {
  }
  
  public init(dimensions: SIMD3<Int32>,
              spacing: SIMD3<Double>,
              range: (Double, Double),
              data: Data,
              average: Double,
              variance: Double,
              vaspType: SKStructure.VASPType = .CHGCAR,
              sourceKind: Object.ObjectType = .volumetricData)
  {
    self.dimensions = dimensions
    self.spacing = spacing
    self.range = range
    self.data = data
    self.average = average
    self.variance = variance
    self.vaspType = vaspType
    self.sourceKind = sourceKind
  }
  
  public convenience init(copying viewer: VolumetricDataViewer, sourceKind: Object.ObjectType = .volumetricData)
  {
    self.init(dimensions: viewer.dimensions,
              spacing: viewer.spacing,
              range: viewer.range,
              data: viewer.data,
              average: viewer.average,
              variance: viewer.variance,
              sourceKind: sourceKind)
  }
  
  public func copy() -> VolumetricGridComponent
  {
    return VolumetricGridComponent(dimensions: self.dimensions,
                                   spacing: self.spacing,
                                   range: self.range,
                                   data: self.data,
                                   average: self.average,
                                   variance: self.variance,
                                   vaspType: self.vaspType,
                                   sourceKind: self.sourceKind)
  }
  
  // MARK: - Raw Data Ingestion
  
  /// Converts typed raw grid bytes (`SKStructure.DataType`) into normalized `Float` voxel data
  /// and computes `range`, `average`, and `variance`.
  public static func fromRawData(_ rawData: Data,
                                 dimensions: SIMD3<Int32>,
                                 spacing: SIMD3<Double>,
                                 dataType: SKStructure.DataType,
                                 sourceKind: Object.ObjectType = .volumetricData) -> VolumetricGridComponent
  {
    let dimX: Int = Int(dimensions.x)
    let dimY: Int = Int(dimensions.y)
    let dimZ: Int = Int(dimensions.z)
    let hasValidDimensions: Bool = dimX > 0 && dimY > 0 && dimZ > 0
    let totalCount: Int = hasValidDimensions ? (dimX * dimY * dimZ) : 0
    var densityData: [Float] = Array<Float>(repeating: Float(0.0), count: totalCount)
    
    let convertedFloats: [Float]
    switch dataType
    {
    case .Uint8:
      var raw: [UInt8] = Array<UInt8>(repeating: 0, count: rawData.count / MemoryLayout<UInt8>.stride)
      _ = raw.withUnsafeMutableBytes { rawData.copyBytes(to: $0) }
      convertedFloats = raw.map { Float($0) / Float(UInt8.max) }
    case .Int8:
      var raw: [Int8] = Array<Int8>(repeating: 0, count: rawData.count / MemoryLayout<Int8>.stride)
      _ = raw.withUnsafeMutableBytes { rawData.copyBytes(to: $0) }
      convertedFloats = raw.map { (Float($0) - Float(Int8.min)) / Float(UInt8.max) }
    case .Uint16:
      var raw: [UInt16] = Array<UInt16>(repeating: 0, count: rawData.count / MemoryLayout<UInt16>.stride)
      _ = raw.withUnsafeMutableBytes { rawData.copyBytes(to: $0) }
      convertedFloats = raw.map { Float($0) / Float(UInt16.max) }
    case .Int16:
      var raw: [Int16] = Array<Int16>(repeating: 0, count: rawData.count / MemoryLayout<Int16>.stride)
      _ = raw.withUnsafeMutableBytes { rawData.copyBytes(to: $0) }
      convertedFloats = raw.map { (Float($0) - Float(Int16.min)) / Float(UInt16.max) }
    case .Uint32:
      var raw: [UInt32] = Array<UInt32>(repeating: 0, count: rawData.count / MemoryLayout<UInt32>.stride)
      _ = raw.withUnsafeMutableBytes { rawData.copyBytes(to: $0) }
      convertedFloats = raw.map { Float($0) / Float(UInt32.max) }
    case .Int32:
      var raw: [Int32] = Array<Int32>(repeating: 0, count: rawData.count / MemoryLayout<Int32>.stride)
      _ = raw.withUnsafeMutableBytes { rawData.copyBytes(to: $0) }
      convertedFloats = raw.map { (Float($0) - Float(Int32.min)) / Float(UInt32.max) }
    case .Uint64:
      var raw: [UInt64] = Array<UInt64>(repeating: 0, count: rawData.count / MemoryLayout<UInt64>.stride)
      _ = raw.withUnsafeMutableBytes { rawData.copyBytes(to: $0) }
      convertedFloats = raw.map { Float($0) / Float(UInt64.max) }
    case .Int64:
      var raw: [Int64] = Array<Int64>(repeating: 0, count: rawData.count / MemoryLayout<Int64>.stride)
      _ = raw.withUnsafeMutableBytes { rawData.copyBytes(to: $0) }
      convertedFloats = raw.map { (Float($0) - Float(Int64.min)) / Float(UInt64.max) }
    case .Float:
      var raw: [Float] = Array<Float>(repeating: 0, count: rawData.count / MemoryLayout<Float>.stride)
      _ = raw.withUnsafeMutableBytes { rawData.copyBytes(to: $0) }
      convertedFloats = raw
    case .Double:
      var raw: [Double] = Array<Double>(repeating: 0, count: rawData.count / MemoryLayout<Double>.stride)
      _ = raw.withUnsafeMutableBytes { rawData.copyBytes(to: $0) }
      convertedFloats = raw.map { Float($0) }
    }
    
    var maximum: Float = -Float.greatestFiniteMagnitude
    var minimum: Float = Float.greatestFiniteMagnitude
    var mean: Double = 0.0
    var m2: Double = 0.0
    var sampleCount: Int = 0
    
    if hasValidDimensions && totalCount > 0 && convertedFloats.count >= totalCount
    {
      for x in 0..<dimX
      {
        for y in 0..<dimY
        {
          for z in 0..<dimZ
          {
            let flatIndex: Int = x + dimX * y + z * dimX * dimY
            let value: Float = convertedFloats[flatIndex]
            let doubleValue: Double = Double(value)
            sampleCount += 1
            let delta: Double = doubleValue - mean
            mean += delta / Double(sampleCount)
            let delta2: Double = doubleValue - mean
            m2 += delta * delta2
            if value > maximum { maximum = value }
            if value < minimum { minimum = value }
            densityData[flatIndex] = value
          }
        }
      }
    }
    else
    {
      minimum = 0.0
      maximum = 0.0
    }
    
    let average: Double = sampleCount > 0 ? mean : 0.0
    let variance: Double = sampleCount > 1 ? m2 / Double(sampleCount - 1) : 0.0
    let floatBufferData: Data = densityData.withUnsafeBufferPointer { Data(buffer: $0) }
    
    return VolumetricGridComponent(dimensions: dimensions,
                                   spacing: spacing,
                                   range: (Double(minimum), Double(maximum)),
                                   data: floatBufferData,
                                   average: average,
                                   variance: variance,
                                   sourceKind: sourceKind)
  }
  
  // MARK: - Power-of-Two Texture Packing & Gradient Computation
  
  public static func powerOfTwoCubicGridExponent(for dimensions: SIMD3<Int32>) -> Int
  {
    let largestSize: Int = Int(max(dimensions.x, dimensions.y, dimensions.z))
    var k: Int = 1
    while largestSize > Int(pow(2.0, Double(k)))
    {
      k += 1
    }
    return k
  }
  
  public static func defaultVolumeStepLength(forPowerOfTwoExponent k: Int) -> Double
  {
    return 0.5 / pow(2.0, Double(k))
  }
  
  public func gridData(encompassingPowerOfTwoCubicGridSize: Int) -> [Float]
  {
    let floatCount: Int = data.count / MemoryLayout<Float>.stride
    var copiedData: [Float] = [Float](repeating: Float(0.0), count: floatCount)
    if floatCount > 0
    {
      let byteCount: Int = floatCount * MemoryLayout<Float>.stride
      _ = copiedData.withUnsafeMutableBytes { data.copyBytes(to: $0, from: 0..<byteCount) }
    }
    
    guard encompassingPowerOfTwoCubicGridSize >= 0 else { return [] }
    let encompassingCubicGridSize: Int = 1 << encompassingPowerOfTwoCubicGridSize
    let numberOfValues: Int = encompassingCubicGridSize * encompassingCubicGridSize * encompassingCubicGridSize
    var newdata: [Float] = Array<Float>(repeating: 0.0, count: numberOfValues)
    
    let dimX: Int = Int(dimensions.x)
    let dimY: Int = Int(dimensions.y)
    let dimZ: Int = Int(dimensions.z)
    guard dimX > 0, dimY > 0, dimZ > 0,
          dimX <= encompassingCubicGridSize,
          dimY <= encompassingCubicGridSize,
          dimZ <= encompassingCubicGridSize else
    {
      return newdata
    }
    let requiredCount: Int = dimX * dimY * dimZ
    guard copiedData.count >= requiredCount else
    {
      return newdata
    }
    
    let dstPlaneStride: Int = encompassingCubicGridSize * encompassingCubicGridSize
    let srcPlaneStride: Int = dimX * dimY
    for x in 0..<dimX
    {
      for y in 0..<dimY
      {
        for z in 0..<dimZ
        {
          let index: Int = x + encompassingCubicGridSize * y + z * dstPlaneStride
          newdata[index] = copiedData[x + dimX * y + z * srcPlaneStride]
        }
      }
    }
    
    return newdata
  }
  
  public func gridValueAndGradientData(encompassingPowerOfTwoCubicGridSize: Int) -> [SIMD4<Float>]
  {
    let floatCount: Int = data.count / MemoryLayout<Float>.stride
    var copiedData: [Float] = [Float](repeating: Float(0.0), count: floatCount)
    if floatCount > 0
    {
      let byteCount: Int = floatCount * MemoryLayout<Float>.stride
      _ = copiedData.withUnsafeMutableBytes { data.copyBytes(to: $0, from: 0..<byteCount) }
    }
    
    let span: Double = range.1 - range.0
    if span != 0.0
    {
      for i in 0..<floatCount
      {
        let value: Float = copiedData[i]
        copiedData[i] = Float((Double(value) - range.0) / span)
      }
    }
    else
    {
      for i in 0..<floatCount
      {
        copiedData[i] = 0.0
      }
    }
    
    guard encompassingPowerOfTwoCubicGridSize >= 0 else { return [] }
    let encompassingCubicGridSize: Int = 1 << encompassingPowerOfTwoCubicGridSize
    let numberOfValues: Int = encompassingCubicGridSize * encompassingCubicGridSize * encompassingCubicGridSize
    var newdata: [SIMD4<Float>] = Array<SIMD4<Float>>(repeating: SIMD4<Float>(0.0, 0.0, 0.0, 0.0), count: numberOfValues)
    
    let dimX: Int = Int(dimensions.x)
    let dimY: Int = Int(dimensions.y)
    let dimZ: Int = Int(dimensions.z)
    guard dimX > 0, dimY > 0, dimZ > 0,
          dimX <= encompassingCubicGridSize,
          dimY <= encompassingCubicGridSize,
          dimZ <= encompassingCubicGridSize else
    {
      return newdata
    }
    let requiredCount: Int = dimX * dimY * dimZ
    guard copiedData.count >= requiredCount else
    {
      return newdata
    }
    
    let dstPlaneStride: Int = encompassingCubicGridSize * encompassingCubicGridSize
    let srcPlaneStride: Int = dimX * dimY
    for x in 0..<dimX
    {
      for y in 0..<dimY
      {
        for z in 0..<dimZ
        {
          let index: Int = x + encompassingCubicGridSize * y + z * dstPlaneStride
          let value: Float = copiedData[x + dimX * y + z * srcPlaneStride]
          
          let xi: Int = Int(Float(x) + 0.5)
          let xf: Float = Float(x) + 0.5 - Float(xi)
          let xd0: Float = copiedData[((xi - 1 + dimX) % dimX) + y * dimX + z * srcPlaneStride]
          let xd1: Float = copiedData[xi + y * dimX + z * srcPlaneStride]
          let xd2: Float = copiedData[((xi + 1 + dimX) % dimX) + y * dimX + z * srcPlaneStride]
          let gx: Float = (xd1 - xd0) * (1.0 - xf) + (xd2 - xd1) * xf
          
          let yi: Int = Int(Float(y) + 0.5)
          let yf: Float = Float(y) + 0.5 - Float(yi)
          let yd0: Float = copiedData[x + ((yi - 1 + dimY) % dimY) * dimX + z * srcPlaneStride]
          let yd1: Float = copiedData[x + yi * dimX + z * srcPlaneStride]
          let yd2: Float = copiedData[x + ((yi + 1 + dimY) % dimY) * dimX + z * srcPlaneStride]
          let gy: Float = (yd1 - yd0) * (1.0 - yf) + (yd2 - yd1) * yf
          
          let zi: Int = Int(Float(z) + 0.5)
          let zf: Float = Float(z) + 0.5 - Float(zi)
          let zd0: Float = copiedData[x + y * dimX + ((zi - 1 + dimZ) % dimZ) * srcPlaneStride]
          let zd1: Float = copiedData[x + y * dimX + zi * srcPlaneStride]
          let zd2: Float = copiedData[x + y * dimX + ((zi + 1 + dimZ) % dimZ) * srcPlaneStride]
          let gz: Float = (zd1 - zd0) * (1.0 - zf) + (zd2 - zd1) * zf
          
          newdata[index] = SIMD4<Float>(value, gx, gy, gz)
        }
      }
    }
    
    return newdata
  }
  
  // MARK: - Bounding Box Helpers
  
  /// Bounding box enclosing the replicated unit cell corners (`minimumReplica...(maximumReplica + 1)`).
  public static func cellCornerBoundingBox(for cell: SKCell) -> SKBoundingBox
  {
    let minimumReplica: SIMD3<Int32> = cell.minimumReplica
    let maximumReplica: SIMD3<Int32> = cell.maximumReplica
    
    let c0: SIMD3<Double> = cell.unitCell * SIMD3<Double>(x: Double(minimumReplica.x),     y: Double(minimumReplica.y),     z: Double(minimumReplica.z))
    let c1: SIMD3<Double> = cell.unitCell * SIMD3<Double>(x: Double(maximumReplica.x + 1), y: Double(minimumReplica.y),     z: Double(minimumReplica.z))
    let c2: SIMD3<Double> = cell.unitCell * SIMD3<Double>(x: Double(maximumReplica.x + 1), y: Double(maximumReplica.y + 1), z: Double(minimumReplica.z))
    let c3: SIMD3<Double> = cell.unitCell * SIMD3<Double>(x: Double(minimumReplica.x),     y: Double(maximumReplica.y + 1), z: Double(minimumReplica.z))
    let c4: SIMD3<Double> = cell.unitCell * SIMD3<Double>(x: Double(minimumReplica.x),     y: Double(minimumReplica.y),     z: Double(maximumReplica.z + 1))
    let c5: SIMD3<Double> = cell.unitCell * SIMD3<Double>(x: Double(maximumReplica.x + 1), y: Double(minimumReplica.y),     z: Double(maximumReplica.z + 1))
    let c6: SIMD3<Double> = cell.unitCell * SIMD3<Double>(x: Double(maximumReplica.x + 1), y: Double(maximumReplica.y + 1), z: Double(maximumReplica.z + 1))
    let c7: SIMD3<Double> = cell.unitCell * SIMD3<Double>(x: Double(minimumReplica.x),     y: Double(maximumReplica.y + 1), z: Double(maximumReplica.z + 1))
    
    let minimum: SIMD3<Double> = SIMD3<Double>(x: min(c0.x, c1.x, c2.x, c3.x, c4.x, c5.x, c6.x, c7.x),
                                               y: min(c0.y, c1.y, c2.y, c3.y, c4.y, c5.y, c6.y, c7.y),
                                               z: min(c0.z, c1.z, c2.z, c3.z, c4.z, c5.z, c6.z, c7.z))
    let maximum: SIMD3<Double> = SIMD3<Double>(x: max(c0.x, c1.x, c2.x, c3.x, c4.x, c5.x, c6.x, c7.x),
                                               y: max(c0.y, c1.y, c2.y, c3.y, c4.y, c5.y, c6.y, c7.y),
                                               z: max(c0.z, c1.z, c2.z, c3.z, c4.z, c5.z, c6.z, c7.z))
    
    return SKBoundingBox(minimum: minimum, maximum: maximum)
  }
  
  /// Bounding box enclosing only replicated fractional atoms (used by `GaussianCubeVolumetricData` when `drawUnitCell == false`).
  public static func fractionalAtomBoundingBox(for structure: Structure) -> SKBoundingBox
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap { $0.representedObject }
    let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap { $0.copies }.filter { $0.type == .copy }
    guard !atoms.isEmpty else
    {
      return SKBoundingBox(minimum: SIMD3<Double>(0.0, 0.0, 0.0), maximum: SIMD3<Double>(0.0, 0.0, 0.0))
    }

    var minimum: SIMD3<Double> = SIMD3<Double>(repeating: Double.greatestFiniteMagnitude)
    var maximum: SIMD3<Double> = SIMD3<Double>(repeating: -Double.greatestFiniteMagnitude)
    
    let minimumReplicaX: Int = Int(structure.cell.minimumReplica.x)
    let minimumReplicaY: Int = Int(structure.cell.minimumReplica.y)
    let minimumReplicaZ: Int = Int(structure.cell.minimumReplica.z)
    let maximumReplicaX: Int = Int(structure.cell.maximumReplica.x)
    let maximumReplicaY: Int = Int(structure.cell.maximumReplica.y)
    let maximumReplicaZ: Int = Int(structure.cell.maximumReplica.z)
    
    for atom in atoms
    {
      let radius: Double = (atom.asymmetricParentAtom?.drawRadius ?? 0.0) * structure.atomScaleFactor
      let flipped: SIMD3<Double> = SIMD3<Double>.flip(v: atom.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
      let pos: SIMD3<Double> = fract(flipped + structure.cell.contentShift)
      for k1 in minimumReplicaX...maximumReplicaX
      {
        for k2 in minimumReplicaY...maximumReplicaY
        {
          for k3 in minimumReplicaZ...maximumReplicaZ
          {
            let cartesianPosition: SIMD3<Double> = structure.cell.unitCell * (pos + SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3)))
            minimum = min(minimum, cartesianPosition - SIMD3<Double>(repeating: radius))
            maximum = max(maximum, cartesianPosition + SIMD3<Double>(repeating: radius))
          }
        }
      }
    }
    
    return SKBoundingBox(minimum: minimum, maximum: maximum)
  }
  
  // MARK: - Composed Binary Codec
  
  public func encode(to encoder: BinaryEncoder)
  {
    encoder.encode(VolumetricGridComponent.codecVersion)
    encoder.encode(self.dimensions)
    encoder.encode(self.spacing)
    encoder.encode(self.range.0)
    encoder.encode(self.range.1)
    encoder.encode(self.data)
    encoder.encode(self.average)
    encoder.encode(self.variance)
    encoder.encode(self.vaspType.rawValue)
    encoder.encode(self.sourceKind.rawValue)
  }
  
  public static func decode(from decoder: BinaryDecoder) throws -> VolumetricGridComponent
  {
    let version: Int = try decoder.decode(Int.self)
    guard version <= VolumetricGridComponent.codecVersion else
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    let dimensions: SIMD3<Int32> = try decoder.decode(SIMD3<Int32>.self)
    let spacing: SIMD3<Double> = try decoder.decode(SIMD3<Double>.self)
    let rangeLow: Double = try decoder.decode(Double.self)
    let rangeHigh: Double = try decoder.decode(Double.self)
    let data: Data = try decoder.decode(Data.self)
    let average: Double = try decoder.decode(Double.self)
    let variance: Double = try decoder.decode(Double.self)
    let vaspType: SKStructure.VASPType = SKStructure.VASPType(rawValue: try decoder.decode(Int.self)) ?? .CHGCAR
    let sourceKind: Object.ObjectType
    if version >= 2
    {
      sourceKind = Object.ObjectType(rawValue: try decoder.decode(Int.self)) ?? .volumetricData
    }
    else
    {
      sourceKind = .volumetricData
    }
    
    return VolumetricGridComponent(dimensions: dimensions,
                                   spacing: spacing,
                                   range: (rangeLow, rangeHigh),
                                   data: data,
                                   average: average,
                                   variance: variance,
                                   vaspType: vaspType,
                                   sourceKind: sourceKind)
  }
}

/// `VolumetricGridComponent` directly conforms to `VolumetricDataViewer` and `RKRenderVolumetricDataSource`
/// for structure-owned volumetric datasets (VASP CHGCAR/LOCPOT/ELFCAR and Gaussian Cube).
extension VolumetricGridComponent: AdsorptionSurfaceAppearanceBacked, VolumetricDataViewer, RKRenderVolumetricDataSource
{
  public var adsorptionSurfaceAppearance: AdsorptionSurfaceAppearance
  {
    return owner?.adsorptionSurfaceAppearance ?? AdsorptionSurfaceAppearance(defaultTransferFunction: .CoolWarmDiverging)
  }
  
  public var isVisible: Bool
  {
    return owner?.isVisible ?? true
  }
  
  public var isImmutable: Bool
  {
    return true
  }
  
  public var gridData: [Float]
  {
    return gridData(encompassingPowerOfTwoCubicGridSize: self.encompassingPowerOfTwoCubicGridSize)
  }
  
  public var wellFieldData: [Float]
  {
    return []
  }
  
  public var gridValueAndGradientData: [SIMD4<Float>]
  {
    return gridValueAndGradientData(encompassingPowerOfTwoCubicGridSize: self.encompassingPowerOfTwoCubicGridSize)
  }
}
