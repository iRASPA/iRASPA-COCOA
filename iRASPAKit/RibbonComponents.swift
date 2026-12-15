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
import BinaryCodable

// MARK: - Shared Ribbon Appearance

/// Shared material, geometry resolution, and ambient-occlusion layout state owned by both
/// `ProteinRibbonComponent` and `DNARibbonComponent`.
public struct RibbonAppearance
{
  public var drawRibbon: Bool = true
  public var ribbonScaleFactor: Double = 1.2
  public var ribbonSubdivisionsPerSegment: Int = 24
  public var ribbonCrossSectionRingResolution: Int = 32
  public var ribbonEdgeCueing: RKEdgeCueing = .off
  
  public var ribbonHDR: Bool = true
  public var ribbonHDRExposure: Double = 1.5
  public var ribbonHue: Double = 1.0
  public var ribbonSaturation: Double = 1.0
  public var ribbonValue: Double = 1.0
  public var ribbonAmbientOcclusion: Bool = false
  public var ribbonAmbientColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var ribbonDiffuseColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var ribbonSpecularColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var ribbonAmbientIntensity: Double = 0.2
  public var ribbonDiffuseIntensity: Double = 1.0
  public var ribbonSpecularIntensity: Double = 1.0
  public var ribbonShininess: Double = 6.0
  
  public var ribbonAmbientOcclusionPatchNumber: Int = 1
  public var ribbonAmbientOcclusionPatchSize: Int = 16
  public var ribbonAmbientOcclusionTextureSize: Int = 256
  public var ribbonAmbientOcclusionTextureWidth: Int = 2048
  public var ribbonAmbientOcclusionTextureHeight: Int = 64
  public var ribbonAmbientOcclusionStripHeight: Int = 64
  
  public static let proteinDefaults: RibbonAppearance = RibbonAppearance()
  
  public static var dnaDefaults: RibbonAppearance
  {
    var defaults: RibbonAppearance = RibbonAppearance()
    defaults.ribbonScaleFactor = 1.0
    defaults.ribbonHDR = true
    defaults.ribbonHDRExposure = 1.5
    defaults.ribbonSaturation = 1.0
    defaults.ribbonAmbientOcclusion = false
    defaults.ribbonAmbientIntensity = 0.2
    defaults.ribbonDiffuseIntensity = 1.0
    defaults.ribbonSpecularIntensity = 1.0
    defaults.ribbonShininess = 6.0
    defaults.ribbonEdgeCueing = .off
    return defaults
  }
  
  public static var polymerDefaults: RibbonAppearance
  {
    var defaults: RibbonAppearance = RibbonAppearance()
    defaults.ribbonScaleFactor = 1.0
    defaults.ribbonSubdivisionsPerSegment = 8
    defaults.ribbonCrossSectionRingResolution = 16
    defaults.ribbonHDR = true
    defaults.ribbonHDRExposure = 1.5
    defaults.ribbonSaturation = 1.0
    defaults.ribbonAmbientOcclusion = false
    defaults.ribbonAmbientIntensity = 0.2
    defaults.ribbonDiffuseIntensity = 1.0
    defaults.ribbonSpecularIntensity = 1.0
    defaults.ribbonShininess = 6.0
    defaults.ribbonEdgeCueing = .off
    return defaults
  }
  
  public init() {}

  internal func encodeMaterialProperties(to encoder: BinaryEncoder)
  {
    encoder.encode(ribbonHDR)
    encoder.encode(ribbonHDRExposure)
    encoder.encode(ribbonHue)
    encoder.encode(ribbonSaturation)
    encoder.encode(ribbonValue)
    encoder.encode(ribbonAmbientOcclusion)
    encoder.encode(ribbonAmbientColor)
    encoder.encode(ribbonDiffuseColor)
    encoder.encode(ribbonSpecularColor)
    encoder.encode(ribbonAmbientIntensity)
    encoder.encode(ribbonDiffuseIntensity)
    encoder.encode(ribbonSpecularIntensity)
    encoder.encode(ribbonShininess)
  }

  internal mutating func decodeMaterialProperties(from decoder: BinaryDecoder) throws
  {
    ribbonHDR = try decoder.decode(Bool.self)
    ribbonHDRExposure = try decoder.decode(Double.self)
    ribbonHue = try decoder.decode(Double.self)
    ribbonSaturation = try decoder.decode(Double.self)
    ribbonValue = try decoder.decode(Double.self)
    ribbonAmbientOcclusion = try decoder.decode(Bool.self)
    ribbonAmbientColor = try decoder.decode(NSColor.self)
    ribbonDiffuseColor = try decoder.decode(NSColor.self)
    ribbonSpecularColor = try decoder.decode(NSColor.self)
    ribbonAmbientIntensity = try decoder.decode(Double.self)
    ribbonDiffuseIntensity = try decoder.decode(Double.self)
    ribbonSpecularIntensity = try decoder.decode(Double.self)
    ribbonShininess = try decoder.decode(Double.self)
  }
}

/// Forwarding mixin for ribbon components backed by `RibbonAppearance` and `RKRibbonMesh`.
public protocol RibbonAppearanceBacked: AnyObject
{
  var owner: Structure? { get }
  var appearance: RibbonAppearance { get set }
  var ribbonMesh: RKRibbonMesh { get }
}

extension RibbonAppearanceBacked
{
  public var isVisible: Bool { return owner?.isVisible ?? true }
  
  public var drawRibbon: Bool
  {
    get { return appearance.drawRibbon }
    set { appearance.drawRibbon = newValue }
  }
  public var ribbonScaleFactor: Double
  {
    get { return appearance.ribbonScaleFactor }
    set { appearance.ribbonScaleFactor = newValue }
  }
  public var ribbonSubdivisionsPerSegment: Int
  {
    get { return appearance.ribbonSubdivisionsPerSegment }
    set { appearance.ribbonSubdivisionsPerSegment = newValue }
  }
  public var ribbonCrossSectionRingResolution: Int
  {
    get { return appearance.ribbonCrossSectionRingResolution }
    set { appearance.ribbonCrossSectionRingResolution = newValue }
  }
  public var ribbonEdgeCueing: RKEdgeCueing
  {
    get { return appearance.ribbonEdgeCueing }
    set { appearance.ribbonEdgeCueing = newValue }
  }
  public var ribbonHDR: Bool
  {
    get { return appearance.ribbonHDR }
    set { appearance.ribbonHDR = newValue }
  }
  public var ribbonHDRExposure: Double
  {
    get { return appearance.ribbonHDRExposure }
    set { appearance.ribbonHDRExposure = newValue }
  }
  public var ribbonHue: Double
  {
    get { return appearance.ribbonHue }
    set { appearance.ribbonHue = newValue }
  }
  public var ribbonSaturation: Double
  {
    get { return appearance.ribbonSaturation }
    set { appearance.ribbonSaturation = newValue }
  }
  public var ribbonValue: Double
  {
    get { return appearance.ribbonValue }
    set { appearance.ribbonValue = newValue }
  }
  public var ribbonAmbientOcclusion: Bool
  {
    get { return appearance.ribbonAmbientOcclusion }
    set { appearance.ribbonAmbientOcclusion = newValue }
  }
  public var ribbonAmbientColor: NSColor
  {
    get { return appearance.ribbonAmbientColor }
    set { appearance.ribbonAmbientColor = newValue }
  }
  public var ribbonDiffuseColor: NSColor
  {
    get { return appearance.ribbonDiffuseColor }
    set { appearance.ribbonDiffuseColor = newValue }
  }
  public var ribbonSpecularColor: NSColor
  {
    get { return appearance.ribbonSpecularColor }
    set { appearance.ribbonSpecularColor = newValue }
  }
  public var ribbonAmbientIntensity: Double
  {
    get { return appearance.ribbonAmbientIntensity }
    set { appearance.ribbonAmbientIntensity = newValue }
  }
  public var ribbonDiffuseIntensity: Double
  {
    get { return appearance.ribbonDiffuseIntensity }
    set { appearance.ribbonDiffuseIntensity = newValue }
  }
  public var ribbonSpecularIntensity: Double
  {
    get { return appearance.ribbonSpecularIntensity }
    set { appearance.ribbonSpecularIntensity = newValue }
  }
  public var ribbonShininess: Double
  {
    get { return appearance.ribbonShininess }
    set { appearance.ribbonShininess = newValue }
  }
  public var ribbonAmbientOcclusionPatchNumber: Int
  {
    get { return appearance.ribbonAmbientOcclusionPatchNumber }
    set { appearance.ribbonAmbientOcclusionPatchNumber = newValue }
  }
  public var ribbonAmbientOcclusionPatchSize: Int
  {
    get { return appearance.ribbonAmbientOcclusionPatchSize }
    set { appearance.ribbonAmbientOcclusionPatchSize = newValue }
  }
  public var ribbonAmbientOcclusionTextureSize: Int
  {
    get { return appearance.ribbonAmbientOcclusionTextureSize }
    set { appearance.ribbonAmbientOcclusionTextureSize = newValue }
  }
  public var ribbonAmbientOcclusionTextureWidth: Int
  {
    get { return appearance.ribbonAmbientOcclusionTextureWidth }
    set { appearance.ribbonAmbientOcclusionTextureWidth = newValue }
  }
  public var ribbonAmbientOcclusionTextureHeight: Int
  {
    get { return appearance.ribbonAmbientOcclusionTextureHeight }
    set { appearance.ribbonAmbientOcclusionTextureHeight = newValue }
  }
  public var ribbonAmbientOcclusionStripHeight: Int
  {
    get { return appearance.ribbonAmbientOcclusionStripHeight }
    set { appearance.ribbonAmbientOcclusionStripHeight = newValue }
  }
  
  public var ribbonMaxSplineSampleCount: Int { return ribbonMesh.maxSplineSampleCount }
  public var renderRibbonVertices: [RKVertex] { return ribbonMesh.vertices }
  public var renderRibbonIndices: [UInt32] { return ribbonMesh.indices }
  public var ribbonNumberOfVertices: Int { return ribbonMesh.vertices.count }
  public var ribbonNumberOfIndices: Int { return ribbonMesh.indices.count }
  public var ribbonChainDrawRanges: [RKRibbonChainDrawRange] { return ribbonMesh.chainDrawRanges }
  public var ribbonSegmentDrawRanges: [RKRibbonChainDrawRange] { return ribbonMesh.segmentDrawRanges }
  public var ribbonResidueDrawRanges: [RKRibbonChainDrawRange] { return ribbonMesh.residueDrawRanges }
  public var ribbonNumberOfChains: Int { return ribbonMesh.numberOfChains }
  public var ribbonNumberOfRings: Int { return ribbonMesh.numberOfRings }
}

// MARK: - Ribbon Mesh Cache

private final class RibbonMeshCacheEntry
{
  let mesh: RKRibbonMesh

  init(_ mesh: RKRibbonMesh)
  {
    self.mesh = mesh
  }
}

public enum RibbonMeshCache
{
  public static let defaultTotalCostLimit: Int = 1 * 1024 * 1024 * 1024 // 1 GB

  fileprivate static let shared: NSCache<NSNumber, RibbonMeshCacheEntry> = {
    let cache: NSCache<NSNumber, RibbonMeshCacheEntry> = NSCache<NSNumber, RibbonMeshCacheEntry>()
    cache.name = "iRASPA.RibbonMeshCache"
    cache.totalCostLimit = defaultTotalCostLimit
    return cache
  }()

  private static let keyLock: NSLock = NSLock()
  private static var nextKeyValue: Int64 = 0

  public static var totalCostLimit: Int
  {
    get { return shared.totalCostLimit }
    set { shared.totalCostLimit = newValue }
  }

  public static func removeAllObjects()
  {
    shared.removeAllObjects()
  }

  public static func byteCost(of mesh: RKRibbonMesh) -> Int
  {
    let vertexBytes: Int = mesh.vertices.count * MemoryLayout<RKVertex>.stride
    let indexBytes: Int = mesh.indices.count * MemoryLayout<UInt32>.stride
    let rangeBytes: Int = (mesh.chainDrawRanges.count + mesh.segmentDrawRanges.count + mesh.residueDrawRanges.count) * MemoryLayout<RKRibbonChainDrawRange>.stride
    return max(1, vertexBytes + indexBytes + rangeBytes)
  }

  fileprivate static func makeKey() -> NSNumber
  {
    keyLock.lock()
    nextKeyValue &+= 1
    let value: Int64 = nextKeyValue
    keyLock.unlock()
    return NSNumber(value: value)
  }

  fileprivate static func mesh(forKey key: NSNumber?) -> RKRibbonMesh?
  {
    guard let key: NSNumber = key else { return nil }
    return shared.object(forKey: key)?.mesh
  }

  fileprivate static func store(_ mesh: RKRibbonMesh, forKey key: NSNumber)
  {
    shared.setObject(RibbonMeshCacheEntry(mesh), forKey: key, cost: byteCost(of: mesh))
  }

  fileprivate static func remove(forKey key: NSNumber?)
  {
    guard let key: NSNumber = key else { return }
    shared.removeObject(forKey: key)
  }
}

// MARK: - ProteinRibbonComponent

/// Composed protein cartoon/ribbon state, editor, and render source shared by `Protein` and `ProteinCrystal`.
public final class ProteinRibbonComponent: RibbonAppearanceBacked
{
  private static let archiveVersion: Int = 1
  
  /// Owning structure; wired automatically when assigned to `Structure.proteinRibbon`.
  public weak var owner: Structure? = nil
  
  private var _backbone: ProteinBackbone = ProteinBackbone()
  public internal(set) var isBackboneDeferred: Bool = false
  public var backbone: ProteinBackbone
  {
    get
    {
      if isBackboneDeferred, let structure: Structure = owner
      {
        isBackboneDeferred = false
        rebuildBackboneStructure(from: structure.atomTreeController)
      }
      return _backbone
    }
    set
    {
      _backbone = newValue
      isBackboneDeferred = false
    }
  }
  public var appearance: RibbonAppearance = .proteinDefaults
  
  public var ribbonColorSet: ProteinRibbonColorSet = .standardAcademic
  public var ribbonRepresentationStyle: ProteinRibbonRepresentationStyle = .default
  public var ribbonSecondaryStructureMethod: ProteinRibbonSecondaryStructureMethod = .stride
  public var ribbonSplineType: ProteinRibbonSplineType = .bSpline
  public var ribbonCoilRadiusScale: Double = 0.35
  public var ribbonWidthClamp: Double = 0.125
  public var ribbonSheetArrowLengthExtent: Double = 1.5
  public var ribbonSheetArrowWingPosition: Double = 1.0
  public var ribbonSheetArrowPeakWidthFactor: Double = 2.5
  public var ribbonNormalSmoothingRadius: Int = 4
  
  private var ribbonMeshCacheKey: NSNumber? = nil
  private var hasBuiltRibbonMesh: Bool = false
  public internal(set) var isRibbonMeshDeferred: Bool = false
  public var isRibbonMeshCached: Bool
  {
    return !isRibbonMeshDeferred && RibbonMeshCache.mesh(forKey: ribbonMeshCacheKey) != nil
  }
  public var ribbonMesh: RKRibbonMesh
  {
    get
    {
      if !isRibbonMeshDeferred, let cachedMesh: RKRibbonMesh = RibbonMeshCache.mesh(forKey: ribbonMeshCacheKey)
      {
        return cachedMesh
      }
      if (isRibbonMeshDeferred || hasBuiltRibbonMesh) && drawRibbon, let structure: Structure = owner
      {
        return buildAndCacheRibbonMesh(from: structure)
      }
      return RKRibbonMesh()
    }
    set
    {
      isRibbonMeshDeferred = false
      hasBuiltRibbonMesh = false
      if newValue.vertices.isEmpty && newValue.indices.isEmpty
      {
        RibbonMeshCache.remove(forKey: ribbonMeshCacheKey)
      }
      else
      {
        let key: NSNumber = ribbonMeshCacheKey ?? RibbonMeshCache.makeKey()
        ribbonMeshCacheKey = key
        RibbonMeshCache.store(newValue, forKey: key)
      }
    }
  }
  public let ribbonVisibilityCache: ProteinRibbonVisibilityCache = ProteinRibbonVisibilityCache()

  deinit
  {
    RibbonMeshCache.remove(forKey: ribbonMeshCacheKey)
  }

  public func deferRibbonMeshBuild()
  {
    RibbonMeshCache.remove(forKey: ribbonMeshCacheKey)
    isRibbonMeshDeferred = true
    hasBuiltRibbonMesh = false
    ribbonVisibilityCache.invalidate()
  }

  public func deferBackboneAndRibbonMeshBuild()
  {
    _backbone = ProteinBackbone()
    isBackboneDeferred = true
    deferRibbonMeshBuild()
  }
  
  public init() {}
  
  public func copy() -> ProteinRibbonComponent
  {
    let copy: ProteinRibbonComponent = ProteinRibbonComponent()
    copy.copySettings(from: self)
    return copy
  }
  
  public func copySettings(from other: ProteinRibbonComponent)
  {
    appearance = other.appearance
    ribbonColorSet = other.ribbonColorSet
    ribbonRepresentationStyle = other.ribbonRepresentationStyle
    ribbonSecondaryStructureMethod = other.ribbonSecondaryStructureMethod
    ribbonSplineType = other.ribbonSplineType
    ribbonCoilRadiusScale = other.ribbonCoilRadiusScale
    ribbonWidthClamp = other.ribbonWidthClamp
    ribbonSheetArrowLengthExtent = other.ribbonSheetArrowLengthExtent
    ribbonSheetArrowWingPosition = other.ribbonSheetArrowWingPosition
    ribbonSheetArrowPeakWidthFactor = other.ribbonSheetArrowPeakWidthFactor
    ribbonNormalSmoothingRadius = other.ribbonNormalSmoothingRadius
  }
  
  public func migrateLegacySheetArrowDefaultsIfNeeded()
  {
    let length: Double = ribbonSheetArrowLengthExtent
    let wing: Double = ribbonSheetArrowWingPosition
    let peak: Double = ribbonSheetArrowPeakWidthFactor
    let legacyPaddle: Bool = abs(length - 2.5) < 1.0e-9 && abs(wing - 1.0) < 1.0e-9 && abs(peak - 4.0) < 1.0e-9
    let tooSubtle: Bool = abs(length - 1.5) < 1.0e-9 && abs(wing - 0.5) < 1.0e-9 && abs(peak - 1.5) < 1.0e-9
    let longDiamond: Bool = abs(length - 2.0) < 1.0e-9 && abs(wing - 1.0) < 1.0e-9 && abs(peak - 2.5) < 1.0e-9
    guard legacyPaddle || tooSubtle || longDiamond else { return }
    ribbonSheetArrowLengthExtent = 1.5
    ribbonSheetArrowWingPosition = 1.0
    ribbonSheetArrowPeakWidthFactor = 2.5
  }
  
  public var meshParameters: ProteinRibbonMeshParameters
  {
    return ProteinRibbonMeshParameters(splineType: ribbonSplineType,
                                       subdivisionsPerSegment: ribbonSubdivisionsPerSegment,
                                       crossSectionRingResolution: ribbonCrossSectionRingResolution,
                                       coilRadiusScale: ribbonCoilRadiusScale,
                                       ribbonWidthClamp: ribbonWidthClamp,
                                       sheetArrowLengthExtent: ribbonSheetArrowLengthExtent,
                                       sheetArrowWingPosition: ribbonSheetArrowWingPosition,
                                       sheetArrowPeakWidthFactor: ribbonSheetArrowPeakWidthFactor,
                                       normalSmoothingRadius: ribbonNormalSmoothingRadius)
  }
  
  public func rebuildBackboneStructure(from controller: SKAtomTreeController)
  {
    let atoms: [SKAsymmetricAtom] = controller.flattenedLeafNodes().compactMap{$0.representedObject}
    self.backbone = ProteinBackbone.build(from: atoms)
  }
  
  public func rebuildBackbone(from structure: Structure)
  {
    guard drawRibbon else
    {
      backbone = ProteinBackbone()
      ribbonMesh = RKRibbonMesh()
      ribbonVisibilityCache.invalidate()
      return
    }
    rebuildRibbonMesh(from: structure)
  }
  
  public func rebuildRibbonMesh(from structure: Structure)
  {
    _ = buildAndCacheRibbonMesh(from: structure)
  }

  @discardableResult
  private func buildAndCacheRibbonMesh(from structure: Structure) -> RKRibbonMesh
  {
    guard drawRibbon else
    {
      backbone = ProteinBackbone()
      RibbonMeshCache.remove(forKey: ribbonMeshCacheKey)
      isRibbonMeshDeferred = false
      hasBuiltRibbonMesh = false
      ribbonVisibilityCache.invalidate()
      return RKRibbonMesh()
    }
    rebuildBackboneStructure(from: structure.atomTreeController)
    migrateLegacySheetArrowDefaultsIfNeeded()
    let atomCount: Int = structure.atomTreeController.flattenedLeafNodes().count
    let residueCount: Int = backbone.alphaCarbonResidueCount
    let effectiveParameters: ProteinRibbonMeshParameters = meshParameters.effectiveForStructure(atomCount: atomCount, residueCount: residueCount)
    var builtMesh: RKRibbonMesh = ProteinRibbonMeshBuilder.build(from: backbone,
                                                                 radius: ribbonScaleFactor,
                                                                 contentShift: structure.cell.contentShift,
                                                                 parameters: effectiveParameters,
                                                                 secondaryStructureMethod: ribbonSecondaryStructureMethod)
    ProteinRibbonSegmentSupport.applyResidueRibbonColors(to: &builtMesh, controller: structure.atomTreeController)
    let key: NSNumber = ribbonMeshCacheKey ?? RibbonMeshCache.makeKey()
    ribbonMeshCacheKey = key
    isRibbonMeshDeferred = false
    hasBuiltRibbonMesh = true
    RibbonMeshCache.store(builtMesh, forKey: key)
    ribbonAmbientOcclusionStripHeight = effectiveParameters.crossSectionRingResolution
    ribbonVisibilityCache.invalidate()
    return builtMesh
  }
  
  // MARK: Composed Binary Archive Codec
  
  public func encode(to encoder: BinaryEncoder)
  {
    encoder.encode(ProteinRibbonComponent.archiveVersion)
    encoder.encode(drawRibbon)
    encoder.encode(ribbonScaleFactor)
    encoder.encode(ribbonColorSet.rawValue)
    encoder.encode(ribbonRepresentationStyle.rawValue)
    encoder.encode(ribbonEdgeCueing.rawValue)
    encoder.encode(ribbonSecondaryStructureMethod.rawValue)
    encoder.encode(ribbonSplineType.rawValue)
    encoder.encode(ribbonSubdivisionsPerSegment)
    encoder.encode(ribbonCrossSectionRingResolution)
    encoder.encode(ribbonCoilRadiusScale)
    encoder.encode(ribbonWidthClamp)
    encoder.encode(ribbonSheetArrowLengthExtent)
    encoder.encode(ribbonSheetArrowWingPosition)
    encoder.encode(ribbonSheetArrowPeakWidthFactor)
    encoder.encode(ribbonNormalSmoothingRadius)
    appearance.encodeMaterialProperties(to: encoder)
  }
  
  public static func decode(from decoder: BinaryDecoder) throws -> ProteinRibbonComponent
  {
    let version: Int = try decoder.decode(Int.self)
    guard version <= ProteinRibbonComponent.archiveVersion else
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    let ribbon: ProteinRibbonComponent = ProteinRibbonComponent()
    ribbon.drawRibbon = try decoder.decode(Bool.self)
    ribbon.ribbonScaleFactor = try decoder.decode(Double.self)
    ribbon.ribbonColorSet = ProteinRibbonColorSet(rawValue: try decoder.decode(String.self)) ?? .standardAcademic
    ribbon.ribbonRepresentationStyle = ProteinRibbonRepresentationStyle(rawValue: try decoder.decode(String.self)) ?? .default
    ribbon.ribbonEdgeCueing = RKEdgeCueing(rawValue: try decoder.decode(Int.self)) ?? .off
    ribbon.ribbonSecondaryStructureMethod = ProteinRibbonSecondaryStructureMethod(rawValue: try decoder.decode(String.self)) ?? .stride
    ribbon.ribbonSplineType = ProteinRibbonSplineType(rawValue: try decoder.decode(String.self)) ?? .bSpline
    ribbon.ribbonSubdivisionsPerSegment = try decoder.decode(Int.self)
    ribbon.ribbonCrossSectionRingResolution = try decoder.decode(Int.self)
    ribbon.ribbonCoilRadiusScale = try decoder.decode(Double.self)
    ribbon.ribbonWidthClamp = try decoder.decode(Double.self)
    ribbon.ribbonSheetArrowLengthExtent = try decoder.decode(Double.self)
    ribbon.ribbonSheetArrowWingPosition = try decoder.decode(Double.self)
    ribbon.ribbonSheetArrowPeakWidthFactor = try decoder.decode(Double.self)
    ribbon.ribbonNormalSmoothingRadius = try decoder.decode(Int.self)
    try ribbon.appearance.decodeMaterialProperties(from: decoder)
    return ribbon
  }
}

// MARK: - DNARibbonComponent

/// Composed nucleic-acid cartoon/ribbon state, editor, and render source shared by `DNA` and `DNACrystal`.
public final class DNARibbonComponent: RibbonAppearanceBacked
{
  private static let archiveVersion: Int = 2
  public static let defaultRibbonColor: SIMD3<Float> = DNARibbonColorSet.ndbStandard.backboneColor
  
  /// Owning structure; wired automatically when assigned to `Structure.dnaRibbon`.
  public weak var owner: Structure? = nil
  
  private var _backbone: DNABackbone = DNABackbone()
  public internal(set) var isBackboneDeferred: Bool = false
  public var backbone: DNABackbone
  {
    get
    {
      if isBackboneDeferred, let structure: Structure = owner
      {
        isBackboneDeferred = false
        rebuildBackboneStructure(from: structure.atomTreeController)
      }
      return _backbone
    }
    set
    {
      _backbone = newValue
      isBackboneDeferred = false
    }
  }
  public var appearance: RibbonAppearance = .dnaDefaults
  
  public var ribbonColorSet: DNARibbonColorSet = .ndbStandard
  public var ribbonRepresentationStyle: ProteinRibbonRepresentationStyle = .default
  public var nucleicAcidBackboneStyle: NucleicAcidBackboneStyle = .oval
  public var nucleicAcidTraceMode: NucleicAcidTraceMode = .phosphateMode4
  public var nucleicAcidBaseStyle: NucleicAcidBaseStyle = .slabs
  public var nucleicAcidShow3PrimeArrow: Bool = true
  public var nucleicAcidOvalLength: Double = 1.35
  public var nucleicAcidOvalWidth: Double = 0.25
  public var nucleicAcidRingWidth: Double = 0.1
  public var nucleicAcidLadderRadius: Double = 0.15
  
  public var nucleicAcidRingMode: NucleicAcidRingMode
  {
    get { return nucleicAcidBaseStyle.legacyRingMode }
    set { nucleicAcidBaseStyle = NucleicAcidBaseStyle.fromLegacy(ringMode: newValue, ladderMode: nucleicAcidLadderMode) }
  }
  
  public var nucleicAcidLadderMode: NucleicAcidLadderMode
  {
    get { return nucleicAcidBaseStyle.legacyLadderMode }
    set { nucleicAcidBaseStyle = NucleicAcidBaseStyle.fromLegacy(ringMode: nucleicAcidRingMode, ladderMode: newValue) }
  }
  
  private var ribbonMeshCacheKey: NSNumber? = nil
  private var hasBuiltRibbonMesh: Bool = false
  public internal(set) var isRibbonMeshDeferred: Bool = false
  public var isRibbonMeshCached: Bool
  {
    return !isRibbonMeshDeferred && RibbonMeshCache.mesh(forKey: ribbonMeshCacheKey) != nil
  }
  public var ribbonMesh: RKRibbonMesh
  {
    get
    {
      if !isRibbonMeshDeferred, let cachedMesh: RKRibbonMesh = RibbonMeshCache.mesh(forKey: ribbonMeshCacheKey)
      {
        return cachedMesh
      }
      if (isRibbonMeshDeferred || hasBuiltRibbonMesh) && drawRibbon, let structure: Structure = owner
      {
        return buildAndCacheRibbonMesh(from: structure)
      }
      return RKRibbonMesh()
    }
    set
    {
      isRibbonMeshDeferred = false
      hasBuiltRibbonMesh = false
      if newValue.vertices.isEmpty && newValue.indices.isEmpty
      {
        RibbonMeshCache.remove(forKey: ribbonMeshCacheKey)
      }
      else
      {
        let key: NSNumber = ribbonMeshCacheKey ?? RibbonMeshCache.makeKey()
        ribbonMeshCacheKey = key
        RibbonMeshCache.store(newValue, forKey: key)
      }
    }
  }
  public let ribbonVisibilityCache: ProteinRibbonVisibilityCache = ProteinRibbonVisibilityCache()

  deinit
  {
    RibbonMeshCache.remove(forKey: ribbonMeshCacheKey)
  }

  public func deferRibbonMeshBuild()
  {
    RibbonMeshCache.remove(forKey: ribbonMeshCacheKey)
    isRibbonMeshDeferred = true
    hasBuiltRibbonMesh = false
    ribbonVisibilityCache.invalidate()
  }

  public func deferBackboneAndRibbonMeshBuild()
  {
    _backbone = DNABackbone()
    isBackboneDeferred = true
    deferRibbonMeshBuild()
  }
  
  public init() {}
  
  public func copy() -> DNARibbonComponent
  {
    let copy: DNARibbonComponent = DNARibbonComponent()
    copy.copySettings(from: self)
    return copy
  }
  
  public func copySettings(from other: DNARibbonComponent)
  {
    appearance = other.appearance
    ribbonColorSet = other.ribbonColorSet
    ribbonRepresentationStyle = other.ribbonRepresentationStyle
    nucleicAcidBackboneStyle = other.nucleicAcidBackboneStyle
    nucleicAcidTraceMode = other.nucleicAcidTraceMode
    nucleicAcidBaseStyle = other.nucleicAcidBaseStyle
    nucleicAcidShow3PrimeArrow = other.nucleicAcidShow3PrimeArrow
    nucleicAcidOvalLength = other.nucleicAcidOvalLength
    nucleicAcidOvalWidth = other.nucleicAcidOvalWidth
    nucleicAcidRingWidth = other.nucleicAcidRingWidth
    nucleicAcidLadderRadius = other.nucleicAcidLadderRadius
  }
  
  public var meshParameters: ProteinRibbonMeshParameters
  {
    return ProteinRibbonMeshParameters(splineType: .bSpline,
                                       subdivisionsPerSegment: ribbonSubdivisionsPerSegment,
                                       crossSectionRingResolution: ribbonCrossSectionRingResolution,
                                       coilRadiusScale: 0.35,
                                       ribbonWidthClamp: 0.125,
                                       sheetArrowLengthExtent: 1.5,
                                       sheetArrowWingPosition: 1.0,
                                       sheetArrowPeakWidthFactor: 2.5,
                                       normalSmoothingRadius: 4,
                                       nucleicAcidRendering: true,
                                       nucleicAcidBackboneStyle: nucleicAcidBackboneStyle,
                                       nucleicAcidTraceMode: nucleicAcidTraceMode,
                                       nucleicAcidRingMode: nucleicAcidRingMode,
                                       nucleicAcidLadderMode: nucleicAcidLadderMode,
                                       nucleicAcidBaseStyle: nucleicAcidBaseStyle,
                                       nucleicAcidShow3PrimeArrow: nucleicAcidShow3PrimeArrow,
                                       nucleicAcidOvalLength: nucleicAcidOvalLength,
                                       nucleicAcidOvalWidth: nucleicAcidOvalWidth,
                                       nucleicAcidRingWidth: nucleicAcidRingWidth,
                                       nucleicAcidLadderRadius: nucleicAcidLadderRadius)
  }
  
  public func rebuildBackboneStructure(from controller: SKAtomTreeController)
  {
    let atoms: [SKAsymmetricAtom] = controller.flattenedLeafNodes().compactMap{$0.representedObject}
    self.backbone = DNABackbone.build(from: atoms)
  }
  
  public func rebuildBackbone(from structure: Structure)
  {
    guard drawRibbon else
    {
      backbone = DNABackbone()
      ribbonMesh = RKRibbonMesh()
      ribbonVisibilityCache.invalidate()
      return
    }
    rebuildRibbonMesh(from: structure)
  }
  
  public func rebuildRibbonMesh(from structure: Structure)
  {
    _ = buildAndCacheRibbonMesh(from: structure)
  }

  @discardableResult
  private func buildAndCacheRibbonMesh(from structure: Structure) -> RKRibbonMesh
  {
    guard drawRibbon else
    {
      backbone = DNABackbone()
      RibbonMeshCache.remove(forKey: ribbonMeshCacheKey)
      isRibbonMeshDeferred = false
      hasBuiltRibbonMesh = false
      ribbonVisibilityCache.invalidate()
      return RKRibbonMesh()
    }
    rebuildBackboneStructure(from: structure.atomTreeController)
    let atoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map{$0.representedObject}
    let atomCount: Int = atoms.count
    let residueCount: Int = backbone.nucleotideResidueCount
    let effectiveParameters: ProteinRibbonMeshParameters = meshParameters.effectiveForStructure(atomCount: atomCount, residueCount: residueCount)
    var builtMesh: RKRibbonMesh = ProteinRibbonMeshBuilder.buildNucleicAcidRibbon(from: backbone,
                                                                                  atoms: atoms,
                                                                                  radius: ribbonScaleFactor,
                                                                                  contentShift: structure.cell.contentShift,
                                                                                  parameters: effectiveParameters)
    ProteinRibbonSegmentSupport.applyResidueRibbonColors(to: &builtMesh, controller: structure.atomTreeController)
    let key: NSNumber = ribbonMeshCacheKey ?? RibbonMeshCache.makeKey()
    ribbonMeshCacheKey = key
    isRibbonMeshDeferred = false
    hasBuiltRibbonMesh = true
    RibbonMeshCache.store(builtMesh, forKey: key)
    ribbonAmbientOcclusionStripHeight = effectiveParameters.crossSectionRingResolution
    ribbonVisibilityCache.invalidate()
    return builtMesh
  }
  
  // MARK: Composed Binary Archive Codec
  
  public func encode(to encoder: BinaryEncoder)
  {
    encoder.encode(DNARibbonComponent.archiveVersion)
    encoder.encode(drawRibbon)
    encoder.encode(ribbonScaleFactor)
    encoder.encode(ribbonSubdivisionsPerSegment)
    encoder.encode(ribbonCrossSectionRingResolution)
    encoder.encode(nucleicAcidBackboneStyle.rawValue)
    encoder.encode(nucleicAcidTraceMode.rawValue)
    encoder.encode(nucleicAcidRingMode.rawValue)
    encoder.encode(nucleicAcidLadderMode.rawValue)
    encoder.encode(nucleicAcidOvalLength)
    encoder.encode(nucleicAcidOvalWidth)
    encoder.encode(nucleicAcidRingWidth)
    encoder.encode(nucleicAcidLadderRadius)
    appearance.encodeMaterialProperties(to: encoder)
    encoder.encode(ribbonEdgeCueing.rawValue)
    encoder.encode(ribbonColorSet.rawValue)
    encoder.encode(ribbonRepresentationStyle.rawValue)
    encoder.encode(nucleicAcidBaseStyle.rawValue)
    encoder.encode(nucleicAcidShow3PrimeArrow)
  }
  
  public static func decode(from decoder: BinaryDecoder) throws -> DNARibbonComponent
  {
    let version: Int = try decoder.decode(Int.self)
    guard version <= DNARibbonComponent.archiveVersion else
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    let ribbon: DNARibbonComponent = DNARibbonComponent()
    ribbon.drawRibbon = try decoder.decode(Bool.self)
    ribbon.ribbonScaleFactor = try decoder.decode(Double.self)
    ribbon.ribbonSubdivisionsPerSegment = try decoder.decode(Int.self)
    ribbon.ribbonCrossSectionRingResolution = try decoder.decode(Int.self)
    ribbon.nucleicAcidBackboneStyle = NucleicAcidBackboneStyle(rawValue: try decoder.decode(Int.self)) ?? .oval
    ribbon.nucleicAcidTraceMode = NucleicAcidTraceMode(rawValue: try decoder.decode(Int.self)) ?? .phosphateMode4
    let legacyRingMode: NucleicAcidRingMode = NucleicAcidRingMode(rawValue: try decoder.decode(Int.self)) ?? .filledPlanes
    let legacyLadderMode: NucleicAcidLadderMode = NucleicAcidLadderMode(rawValue: try decoder.decode(Int.self)) ?? .rungs
    ribbon.nucleicAcidOvalLength = try decoder.decode(Double.self)
    ribbon.nucleicAcidOvalWidth = try decoder.decode(Double.self)
    ribbon.nucleicAcidRingWidth = try decoder.decode(Double.self)
    ribbon.nucleicAcidLadderRadius = try decoder.decode(Double.self)
    try ribbon.appearance.decodeMaterialProperties(from: decoder)
    ribbon.ribbonEdgeCueing = RKEdgeCueing(rawValue: try decoder.decode(Int.self)) ?? .off
    if version >= 2
    {
      ribbon.ribbonColorSet = DNARibbonColorSet(rawValue: try decoder.decode(String.self)) ?? .ndbStandard
      ribbon.ribbonRepresentationStyle = ProteinRibbonRepresentationStyle(rawValue: try decoder.decode(String.self)) ?? .default
      ribbon.nucleicAcidBaseStyle = NucleicAcidBaseStyle(rawValue: try decoder.decode(Int.self)) ?? .slabs
      ribbon.nucleicAcidShow3PrimeArrow = try decoder.decode(Bool.self)
    }
    else
    {
      ribbon.nucleicAcidBaseStyle = NucleicAcidBaseStyle.fromLegacy(ringMode: legacyRingMode, ladderMode: legacyLadderMode)
      ribbon.recheckRibbonRepresentationStyle()
    }
    return ribbon
  }
}

// MARK: - PolymerRibbonComponent

/// Composed synthetic-polymer backbone/ribbon state, editor, and render source attached to `Structure.polymerRibbon`.
public final class PolymerRibbonComponent: RibbonAppearanceBacked
{
  private static let archiveVersion: Int = 1
  public static let defaultRibbonColor: SIMD3<Float> = SIMD3<Float>(0.20, 0.56, 0.86)
  
  /// Owning structure; wired automatically when assigned to `Structure.polymerRibbon`.
  public weak var owner: Structure? = nil
  
  private var _backbone: PolymerBackbone = PolymerBackbone()
  public internal(set) var isBackboneDeferred: Bool = false
  public var backbone: PolymerBackbone
  {
    get
    {
      if isBackboneDeferred
      {
        isBackboneDeferred = false
        rebuildBackboneStructure()
      }
      return _backbone
    }
    set
    {
      _backbone = newValue
      isBackboneDeferred = false
    }
  }
  public var appearance: RibbonAppearance = .polymerDefaults
  
  public var ribbonRepresentationStyle: ProteinRibbonRepresentationStyle = .default
  public var polymerRibbonStyle: PolymerRibbonStyle = .tubeAndRings
  public var polymerColorScheme: PolymerRibbonColorScheme = .byChain
  
  private var ribbonMeshCacheKey: NSNumber? = nil
  private var hasBuiltRibbonMesh: Bool = false
  public internal(set) var isRibbonMeshDeferred: Bool = false
  public var isRibbonMeshCached: Bool
  {
    return !isRibbonMeshDeferred && RibbonMeshCache.mesh(forKey: ribbonMeshCacheKey) != nil
  }
  public var ribbonMesh: RKRibbonMesh
  {
    get
    {
      if !isRibbonMeshDeferred, let cachedMesh: RKRibbonMesh = RibbonMeshCache.mesh(forKey: ribbonMeshCacheKey)
      {
        return cachedMesh
      }
      if (isRibbonMeshDeferred || hasBuiltRibbonMesh) && drawRibbon, let structure: Structure = owner
      {
        return buildAndCacheRibbonMesh(from: structure)
      }
      return RKRibbonMesh()
    }
    set
    {
      isRibbonMeshDeferred = false
      hasBuiltRibbonMesh = false
      if newValue.vertices.isEmpty && newValue.indices.isEmpty
      {
        RibbonMeshCache.remove(forKey: ribbonMeshCacheKey)
      }
      else
      {
        let key: NSNumber = ribbonMeshCacheKey ?? RibbonMeshCache.makeKey()
        ribbonMeshCacheKey = key
        RibbonMeshCache.store(newValue, forKey: key)
      }
    }
  }
  public let ribbonVisibilityCache: ProteinRibbonVisibilityCache = ProteinRibbonVisibilityCache()

  deinit
  {
    RibbonMeshCache.remove(forKey: ribbonMeshCacheKey)
  }

  public func deferRibbonMeshBuild()
  {
    RibbonMeshCache.remove(forKey: ribbonMeshCacheKey)
    isRibbonMeshDeferred = true
    hasBuiltRibbonMesh = false
    ribbonVisibilityCache.invalidate()
  }

  public func deferBackboneAndRibbonMeshBuild()
  {
    _backbone = PolymerBackbone()
    isBackboneDeferred = true
    deferRibbonMeshBuild()
  }
  
  public init() {}
  
  public func copy() -> PolymerRibbonComponent
  {
    let copy: PolymerRibbonComponent = PolymerRibbonComponent()
    copy.copySettings(from: self)
    return copy
  }
  
  public func copySettings(from other: PolymerRibbonComponent)
  {
    appearance = other.appearance
    ribbonRepresentationStyle = other.ribbonRepresentationStyle
    polymerRibbonStyle = other.polymerRibbonStyle
    polymerColorScheme = other.polymerColorScheme
  }
  
  public var meshParameters: ProteinRibbonMeshParameters
  {
    return ProteinRibbonMeshParameters(splineType: .bSpline,
                                       subdivisionsPerSegment: ribbonSubdivisionsPerSegment,
                                       crossSectionRingResolution: ribbonCrossSectionRingResolution,
                                       coilRadiusScale: 0.38,
                                       ribbonWidthClamp: 0.125,
                                       sheetArrowLengthExtent: 1.5,
                                       sheetArrowWingPosition: 1.0,
                                       sheetArrowPeakWidthFactor: 2.5,
                                       normalSmoothingRadius: 4)
  }
  
  public func rebuildBackboneStructure(from controller: SKAtomTreeController,
                                       cell: SKCell? = nil,
                                       isPeriodic: Bool = false,
                                       isFractional: Bool = false)
  {
    let atoms: [SKAsymmetricAtom] = controller.flattenedLeafNodes().map { $0.representedObject }
    self.backbone = PolymerBackbone.build(from: atoms,
                                          cell: cell,
                                          isPeriodic: isPeriodic,
                                          isFractional: isFractional,
                                          bonds: atoms.first?.segmentIdentifier == PolymerBackbone.vinylSegment && owner?.atomTreeController === controller
                                            ? owner?.bondSetController.bonds : nil)
  }
  
  public func rebuildBackbone(from structure: Structure)
  {
    guard drawRibbon else
    {
      backbone = PolymerBackbone()
      ribbonMesh = RKRibbonMesh()
      ribbonVisibilityCache.invalidate()
      return
    }
    rebuildRibbonMesh(from: structure)
  }
  
  public func rebuildRibbonMesh(from structure: Structure)
  {
    _ = buildAndCacheRibbonMesh(from: structure)
  }

  @discardableResult
  private func buildAndCacheRibbonMesh(from structure: Structure) -> RKRibbonMesh
  {
    guard drawRibbon else
    {
      backbone = PolymerBackbone()
      RibbonMeshCache.remove(forKey: ribbonMeshCacheKey)
      isRibbonMeshDeferred = false
      hasBuiltRibbonMesh = false
      ribbonVisibilityCache.invalidate()
      return RKRibbonMesh()
    }
    let isPeriodic: Bool = structure.periodicDomain != nil
    let isFractional: Bool = structure.periodicDomain?.isFractional ?? false
    rebuildBackboneStructure(from: structure.atomTreeController,
                             cell: structure.cell,
                             isPeriodic: isPeriodic,
                             isFractional: isFractional)
    let atomCount: Int = structure.atomTreeController.flattenedLeafNodes().count
    let effectiveParameters: ProteinRibbonMeshParameters = meshParameters.effectiveForStructure(atomCount: atomCount,
                                                                                              residueCount: backbone.nodeCount)
    let shift: SIMD3<Double> = isFractional ? SIMD3<Double>(0.0, 0.0, 0.0) : structure.cell.contentShift
    var builtMesh: RKRibbonMesh = PolymerRibbonMeshBuilder.build(from: backbone,
                                                                 radius: ribbonScaleFactor,
                                                                 contentShift: shift,
                                                                 parameters: effectiveParameters,
                                                                 style: polymerRibbonStyle,
                                                                 colorScheme: polymerColorScheme)
    ProteinRibbonSegmentSupport.applyResidueRibbonColors(to: &builtMesh, controller: structure.atomTreeController)
    let key: NSNumber = ribbonMeshCacheKey ?? RibbonMeshCache.makeKey()
    ribbonMeshCacheKey = key
    isRibbonMeshDeferred = false
    hasBuiltRibbonMesh = true
    RibbonMeshCache.store(builtMesh, forKey: key)
    ribbonAmbientOcclusionStripHeight = effectiveParameters.crossSectionRingResolution
    ribbonVisibilityCache.invalidate()
    return builtMesh
  }
  
  // MARK: Composed Binary Archive Codec
  
  public func encode(to encoder: BinaryEncoder)
  {
    encoder.encode(PolymerRibbonComponent.archiveVersion)
    encoder.encode(drawRibbon)
    encoder.encode(ribbonScaleFactor)
    encoder.encode(ribbonSubdivisionsPerSegment)
    encoder.encode(ribbonCrossSectionRingResolution)
    encoder.encode(polymerRibbonStyle.rawValue)
    encoder.encode(polymerColorScheme.rawValue)
    encoder.encode(ribbonRepresentationStyle.rawValue)
    encoder.encode(ribbonEdgeCueing.rawValue)
    appearance.encodeMaterialProperties(to: encoder)
  }
  
  public static func decode(from decoder: BinaryDecoder) throws -> PolymerRibbonComponent
  {
    let version: Int = try decoder.decode(Int.self)
    guard version <= PolymerRibbonComponent.archiveVersion else
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    let ribbon: PolymerRibbonComponent = PolymerRibbonComponent()
    ribbon.drawRibbon = try decoder.decode(Bool.self)
    ribbon.ribbonScaleFactor = try decoder.decode(Double.self)
    ribbon.ribbonSubdivisionsPerSegment = try decoder.decode(Int.self)
    ribbon.ribbonCrossSectionRingResolution = try decoder.decode(Int.self)
    ribbon.polymerRibbonStyle = PolymerRibbonStyle(rawValue: try decoder.decode(Int.self)) ?? .tubeAndRings
    ribbon.polymerColorScheme = PolymerRibbonColorScheme(rawValue: try decoder.decode(Int.self)) ?? .byChain
    ribbon.ribbonRepresentationStyle = ProteinRibbonRepresentationStyle(rawValue: try decoder.decode(String.self)) ?? .default
    ribbon.ribbonEdgeCueing = RKEdgeCueing(rawValue: try decoder.decode(Int.self)) ?? .off
    try ribbon.appearance.decodeMaterialProperties(from: decoder)
    return ribbon
  }
}

// MARK: - Component-Owned Ribbon Editor & Render-Source Conformances

/// `ProteinRibbonComponent` directly conforms to `ProteinRibbonStructureEditor` and `RKRenderRibbonSource`.
extension ProteinRibbonComponent: ProteinRibbonStructureEditor, RKRenderRibbonSource
{
  public var ribbonCoilColor: SIMD3<Float> { return ribbonColorSet.coilColor }
  public var ribbonHelixColor: SIMD3<Float> { return ribbonColorSet.helixColor }
  public var ribbonSheetColor: SIMD3<Float> { return ribbonColorSet.sheetColor }
  
  public var ribbonUsesSegmentVisibility: Bool
  {
    guard let structure: Structure = owner else { return false }
    return ribbonVisibilityCache.usesSegmentVisibility(mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public var ribbonUsesResidueVisibility: Bool
  {
    guard let structure: Structure = owner else { return false }
    return ribbonVisibilityCache.usesResidueVisibility(mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public func isRibbonSegmentDrawRangeVisible(at index: Int) -> Bool
  {
    guard let structure: Structure = owner else { return true }
    return ribbonVisibilityCache.isSegmentDrawRangeVisible(at: index, mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public func isRibbonResidueDrawRangeVisible(at index: Int) -> Bool
  {
    guard let structure: Structure = owner else { return true }
    return ribbonVisibilityCache.isResidueDrawRangeVisible(at: index, mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public func ribbonDrawRangesForEncoding() -> [RKRibbonChainDrawRange]
  {
    guard let structure: Structure = owner else { return ribbonMesh.chainDrawRanges }
    return ribbonVisibilityCache.drawRangesForEncoding(mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public var renderSelectedRibbonSegmentDrawRangeIndices: Set<Int>
  {
    guard let structure: Structure = owner else { return [] }
    return ProteinRibbonSegmentSupport.selectedSegmentDrawRangeIndices(in: structure.atomTreeController, mesh: ribbonMesh)
  }
  
  public var renderSelectedRibbonResidueDrawRangeIndices: Set<Int>
  {
    guard let structure: Structure = owner else { return [] }
    return ProteinRibbonSegmentSupport.selectedResidueDrawRangeIndices(in: structure.atomTreeController, mesh: ribbonMesh)
  }
  
  public func rebuildBackboneStructure()
  {
    guard let structure: Structure = owner else { return }
    rebuildBackboneStructure(from: structure.atomTreeController)
  }
  
  public func rebuildBackbone()
  {
    guard let structure: Structure = owner else { return }
    rebuildBackbone(from: structure)
  }
  
  public func rebuildRibbonMesh()
  {
    guard let structure: Structure = owner else { return }
    rebuildRibbonMesh(from: structure)
  }
  
  public func rebuildRibbonSecondaryStructureHierarchy()
  {
    guard let structure: Structure = owner else { return }
    ProteinAtomTreeBuilder.rebuildHierarchy(in: structure.atomTreeController,
                                            secondaryStructureMethod: ribbonSecondaryStructureMethod)
    rebuildBackbone()
  }
}

/// `DNARibbonComponent` directly conforms to `DNARibbonStructureEditor` and `RKRenderRibbonSource`.
extension DNARibbonComponent: DNARibbonStructureEditor, RKRenderRibbonSource
{
  public var ribbonCoilColor: SIMD3<Float> { return ribbonColorSet.backboneColor }
  public var ribbonHelixColor: SIMD3<Float> { return ribbonColorSet.backboneColor }
  public var ribbonSheetColor: SIMD3<Float> { return ribbonColorSet.backboneColor }
  
  public var ribbonNucleicBackboneColor: SIMD3<Float> { return ribbonColorSet.backboneColor }
  public var ribbonNucleicAdenineColor: SIMD3<Float> { return ribbonColorSet.adenineColor }
  public var ribbonNucleicCytosineColor: SIMD3<Float> { return ribbonColorSet.cytosineColor }
  public var ribbonNucleicGuanineColor: SIMD3<Float> { return ribbonColorSet.guanineColor }
  public var ribbonNucleicThymineColor: SIMD3<Float> { return ribbonColorSet.thymineColor }
  public var ribbonNucleicUracilColor: SIMD3<Float> { return ribbonColorSet.uracilColor }
  
  public var ribbonUsesSegmentVisibility: Bool
  {
    guard let structure: Structure = owner else { return false }
    return ribbonVisibilityCache.usesSegmentVisibility(mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public var ribbonUsesResidueVisibility: Bool
  {
    guard let structure: Structure = owner else { return false }
    return ribbonVisibilityCache.usesResidueVisibility(mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public func isRibbonSegmentDrawRangeVisible(at index: Int) -> Bool
  {
    guard let structure: Structure = owner else { return true }
    return ribbonVisibilityCache.isSegmentDrawRangeVisible(at: index, mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public func isRibbonResidueDrawRangeVisible(at index: Int) -> Bool
  {
    guard let structure: Structure = owner else { return true }
    return ribbonVisibilityCache.isResidueDrawRangeVisible(at: index, mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public func ribbonDrawRangesForEncoding() -> [RKRibbonChainDrawRange]
  {
    guard let structure: Structure = owner else { return ribbonMesh.chainDrawRanges }
    return ribbonVisibilityCache.drawRangesForEncoding(mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public var renderSelectedRibbonSegmentDrawRangeIndices: Set<Int>
  {
    guard let structure: Structure = owner else { return [] }
    return ProteinRibbonSegmentSupport.selectedSegmentDrawRangeIndices(in: structure.atomTreeController, mesh: ribbonMesh)
  }
  
  public var renderSelectedRibbonResidueDrawRangeIndices: Set<Int>
  {
    guard let structure: Structure = owner else { return [] }
    return ProteinRibbonSegmentSupport.selectedResidueDrawRangeIndices(in: structure.atomTreeController, mesh: ribbonMesh)
  }
  
  public func rebuildBackboneStructure()
  {
    guard let structure: Structure = owner else { return }
    rebuildBackboneStructure(from: structure.atomTreeController)
  }
  
  public func rebuildBackbone()
  {
    guard let structure: Structure = owner else { return }
    rebuildBackbone(from: structure)
  }
  
  public func rebuildRibbonMesh()
  {
    guard let structure: Structure = owner else { return }
    rebuildRibbonMesh(from: structure)
  }
}

/// `PolymerRibbonComponent` directly conforms to `PolymerRibbonStructureEditor` and `RKRenderRibbonSource`.
extension PolymerRibbonComponent: PolymerRibbonStructureEditor, RKRenderRibbonSource
{
  public var ribbonCoilColor: SIMD3<Float> { return PolymerRibbonComponent.defaultRibbonColor }
  public var ribbonHelixColor: SIMD3<Float> { return PolymerRibbonComponent.defaultRibbonColor }
  public var ribbonSheetColor: SIMD3<Float> { return PolymerRibbonComponent.defaultRibbonColor }
  
  public var ribbonUsesSegmentVisibility: Bool
  {
    guard let structure: Structure = owner else { return false }
    return ribbonVisibilityCache.usesSegmentVisibility(mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public var ribbonUsesResidueVisibility: Bool
  {
    guard let structure: Structure = owner else { return false }
    return ribbonVisibilityCache.usesResidueVisibility(mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public func isRibbonSegmentDrawRangeVisible(at index: Int) -> Bool
  {
    guard let structure: Structure = owner else { return true }
    return ribbonVisibilityCache.isSegmentDrawRangeVisible(at: index, mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public func isRibbonResidueDrawRangeVisible(at index: Int) -> Bool
  {
    guard let structure: Structure = owner else { return true }
    return ribbonVisibilityCache.isResidueDrawRangeVisible(at: index, mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public func ribbonDrawRangesForEncoding() -> [RKRibbonChainDrawRange]
  {
    guard let structure: Structure = owner else { return ribbonMesh.chainDrawRanges }
    return ribbonVisibilityCache.drawRangesForEncoding(mesh: ribbonMesh, controller: structure.atomTreeController)
  }
  
  public var renderSelectedRibbonSegmentDrawRangeIndices: Set<Int>
  {
    guard let structure: Structure = owner else { return [] }
    return ProteinRibbonSegmentSupport.selectedSegmentDrawRangeIndices(in: structure.atomTreeController, mesh: ribbonMesh)
  }
  
  public var renderSelectedRibbonResidueDrawRangeIndices: Set<Int>
  {
    guard let structure: Structure = owner else { return [] }
    return ProteinRibbonSegmentSupport.selectedResidueDrawRangeIndices(in: structure.atomTreeController, mesh: ribbonMesh)
  }
  
  public func rebuildBackboneStructure()
  {
    guard let structure: Structure = owner else { return }
    let isPeriodic: Bool = structure.periodicDomain != nil
    let isFractional: Bool = structure.periodicDomain?.isFractional ?? false
    rebuildBackboneStructure(from: structure.atomTreeController,
                             cell: structure.cell,
                             isPeriodic: isPeriodic,
                             isFractional: isFractional)
  }
  
  public func rebuildBackbone()
  {
    guard let structure: Structure = owner else { return }
    rebuildBackbone(from: structure)
  }
  
  public func rebuildRibbonMesh()
  {
    guard let structure: Structure = owner else { return }
    rebuildRibbonMesh(from: structure)
  }
}

// MARK: - Lightweight Convenience Dispatch on Structure

extension Structure
{
  public func rebuildBackboneStructure()
  {
    if let dna: DNARibbonComponent = dnaRibbon { dna.rebuildBackboneStructure(from: atomTreeController) }
    else if let protein: ProteinRibbonComponent = proteinRibbon { protein.rebuildBackboneStructure(from: atomTreeController) }
    else if let polymer: PolymerRibbonComponent = polymerRibbon { polymer.rebuildBackboneStructure() }
  }
  
  public func rebuildBackbone()
  {
    if let dna: DNARibbonComponent = dnaRibbon { dna.rebuildBackbone(from: self) }
    else if let protein: ProteinRibbonComponent = proteinRibbon { protein.rebuildBackbone(from: self) }
    else if let polymer: PolymerRibbonComponent = polymerRibbon { polymer.rebuildBackbone(from: self) }
  }
  
  public func rebuildRibbonMesh()
  {
    if let dna: DNARibbonComponent = dnaRibbon { dna.rebuildRibbonMesh(from: self) }
    else if let protein: ProteinRibbonComponent = proteinRibbon { protein.rebuildRibbonMesh(from: self) }
    else if let polymer: PolymerRibbonComponent = polymerRibbon { polymer.rebuildRibbonMesh(from: self) }
  }

  public func deferBackboneAndRibbonMeshBuild()
  {
    if let dna: DNARibbonComponent = dnaRibbon { dna.deferBackboneAndRibbonMeshBuild() }
    else if let protein: ProteinRibbonComponent = proteinRibbon { protein.deferBackboneAndRibbonMeshBuild() }
    else if let polymer: PolymerRibbonComponent = polymerRibbon { polymer.deferBackboneAndRibbonMeshBuild() }
  }
  
  public func applyFancyRibbonAppearance()
  {
    if let dna: DNARibbonComponent = dnaRibbon { dna.applyFancyRibbonAppearance() }
    else if let protein: ProteinRibbonComponent = proteinRibbon { protein.applyFancyRibbonAppearance() }
    else if let polymer: PolymerRibbonComponent = polymerRibbon { polymer.applyFancyRibbonAppearance() }
  }
  
  public func applyIllustrativeRibbonAppearance()
  {
    if let dna: DNARibbonComponent = dnaRibbon { dna.applyIllustrativeRibbonAppearance() }
    else if let protein: ProteinRibbonComponent = proteinRibbon { protein.applyIllustrativeRibbonAppearance() }
    else if let polymer: PolymerRibbonComponent = polymerRibbon { polymer.applyIllustrativeRibbonAppearance() }
  }
}
