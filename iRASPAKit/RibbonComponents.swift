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

// MARK: - ProteinRibbonComponent

/// Composed protein cartoon/ribbon state and mesh builder shared by `Protein` and `ProteinCrystal`.
public final class ProteinRibbonComponent
{
  private static let archiveVersion: Int = 1
  
  /// Owning structure; wired automatically when assigned to `Structure.proteinRibbon`.
  public weak var owner: Structure? = nil
  
  public var backbone: ProteinBackbone = ProteinBackbone()
  public var drawRibbon: Bool = true
  public var ribbonScaleFactor: Double = 1.2
  public var ribbonColorSet: ProteinRibbonColorSet = .standardAcademic
  public var ribbonRepresentationStyle: ProteinRibbonRepresentationStyle = .default
  public var ribbonEdgeCueing: RKEdgeCueing = .off
  public var ribbonSecondaryStructureMethod: ProteinRibbonSecondaryStructureMethod = .stride
  public var ribbonSplineType: ProteinRibbonSplineType = .bSpline
  public var ribbonSubdivisionsPerSegment: Int = 24
  public var ribbonCrossSectionRingResolution: Int = 32
  public var ribbonCoilRadiusScale: Double = 0.35
  public var ribbonWidthClamp: Double = 0.125
  public var ribbonSheetArrowLengthExtent: Double = 1.5
  public var ribbonSheetArrowWingPosition: Double = 1.0
  public var ribbonSheetArrowPeakWidthFactor: Double = 2.5
  public var ribbonNormalSmoothingRadius: Int = 4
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
  public internal(set) var ribbonMesh: RKRibbonMesh = RKRibbonMesh()
  public let ribbonVisibilityCache: ProteinRibbonVisibilityCache = ProteinRibbonVisibilityCache()
  public var ribbonAmbientOcclusionPatchNumber: Int = 1
  public var ribbonAmbientOcclusionPatchSize: Int = 16
  public var ribbonAmbientOcclusionTextureSize: Int = 256
  public var ribbonAmbientOcclusionTextureWidth: Int = 2048
  public var ribbonAmbientOcclusionTextureHeight: Int = 64
  public var ribbonAmbientOcclusionStripHeight: Int = 64
  
  public init() {}
  
  public func copy() -> ProteinRibbonComponent
  {
    let copy: ProteinRibbonComponent = ProteinRibbonComponent()
    copy.copySettings(from: self)
    return copy
  }
  
  public func copySettings(from other: ProteinRibbonComponent)
  {
    drawRibbon = other.drawRibbon
    ribbonEdgeCueing = other.ribbonEdgeCueing
    ribbonScaleFactor = other.ribbonScaleFactor
    ribbonColorSet = other.ribbonColorSet
    ribbonRepresentationStyle = other.ribbonRepresentationStyle
    ribbonSecondaryStructureMethod = other.ribbonSecondaryStructureMethod
    ribbonSplineType = other.ribbonSplineType
    ribbonSubdivisionsPerSegment = other.ribbonSubdivisionsPerSegment
    ribbonCrossSectionRingResolution = other.ribbonCrossSectionRingResolution
    ribbonCoilRadiusScale = other.ribbonCoilRadiusScale
    ribbonWidthClamp = other.ribbonWidthClamp
    ribbonSheetArrowLengthExtent = other.ribbonSheetArrowLengthExtent
    ribbonSheetArrowWingPosition = other.ribbonSheetArrowWingPosition
    ribbonSheetArrowPeakWidthFactor = other.ribbonSheetArrowPeakWidthFactor
    ribbonNormalSmoothingRadius = other.ribbonNormalSmoothingRadius
    ribbonHDR = other.ribbonHDR
    ribbonHDRExposure = other.ribbonHDRExposure
    ribbonHue = other.ribbonHue
    ribbonSaturation = other.ribbonSaturation
    ribbonValue = other.ribbonValue
    ribbonAmbientOcclusion = other.ribbonAmbientOcclusion
    ribbonAmbientColor = other.ribbonAmbientColor
    ribbonDiffuseColor = other.ribbonDiffuseColor
    ribbonSpecularColor = other.ribbonSpecularColor
    ribbonAmbientIntensity = other.ribbonAmbientIntensity
    ribbonDiffuseIntensity = other.ribbonDiffuseIntensity
    ribbonSpecularIntensity = other.ribbonSpecularIntensity
    ribbonShininess = other.ribbonShininess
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
    guard drawRibbon else { return }
    rebuildRibbonMesh(from: structure)
  }
  
  public func rebuildRibbonMesh(from structure: Structure)
  {
    guard drawRibbon else { return }
    rebuildBackboneStructure(from: structure.atomTreeController)
    migrateLegacySheetArrowDefaultsIfNeeded()
    let atomCount: Int = structure.atomTreeController.flattenedLeafNodes().count
    let residueCount: Int = backbone.alphaCarbonResidueCount
    let effectiveParameters: ProteinRibbonMeshParameters = meshParameters.effectiveForStructure(atomCount: atomCount, residueCount: residueCount)
    ribbonMesh = ProteinRibbonMeshBuilder.build(from: backbone,
                                                radius: ribbonScaleFactor,
                                                contentShift: structure.cell.contentShift,
                                                parameters: effectiveParameters,
                                                secondaryStructureMethod: ribbonSecondaryStructureMethod)
    ProteinRibbonSegmentSupport.applyResidueRibbonColors(to: &ribbonMesh, controller: structure.atomTreeController)
    ribbonAmbientOcclusionStripHeight = effectiveParameters.crossSectionRingResolution
    ribbonVisibilityCache.invalidate()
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
    ribbon.ribbonHDR = try decoder.decode(Bool.self)
    ribbon.ribbonHDRExposure = try decoder.decode(Double.self)
    ribbon.ribbonHue = try decoder.decode(Double.self)
    ribbon.ribbonSaturation = try decoder.decode(Double.self)
    ribbon.ribbonValue = try decoder.decode(Double.self)
    ribbon.ribbonAmbientOcclusion = try decoder.decode(Bool.self)
    ribbon.ribbonAmbientColor = try decoder.decode(NSColor.self)
    ribbon.ribbonDiffuseColor = try decoder.decode(NSColor.self)
    ribbon.ribbonSpecularColor = try decoder.decode(NSColor.self)
    ribbon.ribbonAmbientIntensity = try decoder.decode(Double.self)
    ribbon.ribbonDiffuseIntensity = try decoder.decode(Double.self)
    ribbon.ribbonSpecularIntensity = try decoder.decode(Double.self)
    ribbon.ribbonShininess = try decoder.decode(Double.self)
    return ribbon
  }
}

// MARK: - DNARibbonComponent

/// Composed nucleic-acid cartoon/ribbon state and mesh builder shared by `DNA` and `DNACrystal`.
public final class DNARibbonComponent
{
  private static let archiveVersion: Int = 1
  public static let defaultRibbonColor: SIMD3<Float> = SIMD3<Float>(0.2, 0.6, 0.9)
  
  /// Owning structure; wired automatically when assigned to `Structure.dnaRibbon`.
  public weak var owner: Structure? = nil
  
  public var backbone: DNABackbone = DNABackbone()
  public var drawRibbon: Bool = true
  public var ribbonScaleFactor: Double = 1.0
  public var ribbonSubdivisionsPerSegment: Int = 24
  public var ribbonCrossSectionRingResolution: Int = 32
  public var nucleicAcidBackboneStyle: NucleicAcidBackboneStyle = .oval
  public var nucleicAcidTraceMode: NucleicAcidTraceMode = .phosphateMode4
  public var nucleicAcidRingMode: NucleicAcidRingMode = .filledPlanes
  public var nucleicAcidLadderMode: NucleicAcidLadderMode = .rungs
  public var nucleicAcidOvalLength: Double = 1.35
  public var nucleicAcidOvalWidth: Double = 0.25
  public var nucleicAcidRingWidth: Double = 0.1
  public var nucleicAcidLadderRadius: Double = 0.15
  public var ribbonHDR: Bool = false
  public var ribbonHDRExposure: Double = 1.5
  public var ribbonHue: Double = 1.0
  public var ribbonSaturation: Double = 0.5
  public var ribbonValue: Double = 1.0
  public var ribbonAmbientOcclusion: Bool = true
  public var ribbonAmbientColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var ribbonDiffuseColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var ribbonSpecularColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var ribbonAmbientIntensity: Double = 1.0
  public var ribbonDiffuseIntensity: Double = 1.0
  public var ribbonSpecularIntensity: Double = 0.5
  public var ribbonShininess: Double = 4.0
  public var ribbonEdgeCueing: RKEdgeCueing = .off
  public internal(set) var ribbonMesh: RKRibbonMesh = RKRibbonMesh()
  public var ribbonAmbientOcclusionPatchNumber: Int = 1
  public var ribbonAmbientOcclusionPatchSize: Int = 16
  public var ribbonAmbientOcclusionTextureSize: Int = 256
  public var ribbonAmbientOcclusionTextureWidth: Int = 2048
  public var ribbonAmbientOcclusionTextureHeight: Int = 64
  public var ribbonAmbientOcclusionStripHeight: Int = 64
  
  public init() {}
  
  public func copy() -> DNARibbonComponent
  {
    let copy: DNARibbonComponent = DNARibbonComponent()
    copy.copySettings(from: self)
    return copy
  }
  
  public func copySettings(from other: DNARibbonComponent)
  {
    drawRibbon = other.drawRibbon
    ribbonEdgeCueing = other.ribbonEdgeCueing
    ribbonScaleFactor = other.ribbonScaleFactor
    ribbonSubdivisionsPerSegment = other.ribbonSubdivisionsPerSegment
    ribbonCrossSectionRingResolution = other.ribbonCrossSectionRingResolution
    nucleicAcidBackboneStyle = other.nucleicAcidBackboneStyle
    nucleicAcidTraceMode = other.nucleicAcidTraceMode
    nucleicAcidRingMode = other.nucleicAcidRingMode
    nucleicAcidLadderMode = other.nucleicAcidLadderMode
    nucleicAcidOvalLength = other.nucleicAcidOvalLength
    nucleicAcidOvalWidth = other.nucleicAcidOvalWidth
    nucleicAcidRingWidth = other.nucleicAcidRingWidth
    nucleicAcidLadderRadius = other.nucleicAcidLadderRadius
    ribbonHDR = other.ribbonHDR
    ribbonHDRExposure = other.ribbonHDRExposure
    ribbonHue = other.ribbonHue
    ribbonSaturation = other.ribbonSaturation
    ribbonValue = other.ribbonValue
    ribbonAmbientOcclusion = other.ribbonAmbientOcclusion
    ribbonAmbientColor = other.ribbonAmbientColor
    ribbonDiffuseColor = other.ribbonDiffuseColor
    ribbonSpecularColor = other.ribbonSpecularColor
    ribbonAmbientIntensity = other.ribbonAmbientIntensity
    ribbonDiffuseIntensity = other.ribbonDiffuseIntensity
    ribbonSpecularIntensity = other.ribbonSpecularIntensity
    ribbonShininess = other.ribbonShininess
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
    guard drawRibbon else { return }
    rebuildRibbonMesh(from: structure)
  }
  
  public func rebuildRibbonMesh(from structure: Structure)
  {
    guard drawRibbon else { return }
    rebuildBackboneStructure(from: structure.atomTreeController)
    let atoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map{$0.representedObject}
    let atomCount: Int = atoms.count
    let residueCount: Int = backbone.nucleotideResidueCount
    let effectiveParameters: ProteinRibbonMeshParameters = meshParameters.effectiveForStructure(atomCount: atomCount, residueCount: residueCount)
    ribbonMesh = ProteinRibbonMeshBuilder.buildNucleicAcidRibbon(from: backbone,
                                                                 atoms: atoms,
                                                                 radius: ribbonScaleFactor,
                                                                 contentShift: structure.cell.contentShift,
                                                                 parameters: effectiveParameters)
    ribbonAmbientOcclusionStripHeight = effectiveParameters.crossSectionRingResolution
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
    encoder.encode(ribbonEdgeCueing.rawValue)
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
    ribbon.nucleicAcidRingMode = NucleicAcidRingMode(rawValue: try decoder.decode(Int.self)) ?? .filledPlanes
    ribbon.nucleicAcidLadderMode = NucleicAcidLadderMode(rawValue: try decoder.decode(Int.self)) ?? .rungs
    ribbon.nucleicAcidOvalLength = try decoder.decode(Double.self)
    ribbon.nucleicAcidOvalWidth = try decoder.decode(Double.self)
    ribbon.nucleicAcidRingWidth = try decoder.decode(Double.self)
    ribbon.nucleicAcidLadderRadius = try decoder.decode(Double.self)
    ribbon.ribbonHDR = try decoder.decode(Bool.self)
    ribbon.ribbonHDRExposure = try decoder.decode(Double.self)
    ribbon.ribbonHue = try decoder.decode(Double.self)
    ribbon.ribbonSaturation = try decoder.decode(Double.self)
    ribbon.ribbonValue = try decoder.decode(Double.self)
    ribbon.ribbonAmbientOcclusion = try decoder.decode(Bool.self)
    ribbon.ribbonAmbientColor = try decoder.decode(NSColor.self)
    ribbon.ribbonDiffuseColor = try decoder.decode(NSColor.self)
    ribbon.ribbonSpecularColor = try decoder.decode(NSColor.self)
    ribbon.ribbonAmbientIntensity = try decoder.decode(Double.self)
    ribbon.ribbonDiffuseIntensity = try decoder.decode(Double.self)
    ribbon.ribbonSpecularIntensity = try decoder.decode(Double.self)
    ribbon.ribbonShininess = try decoder.decode(Double.self)
    ribbon.ribbonEdgeCueing = RKEdgeCueing(rawValue: try decoder.decode(Int.self)) ?? .off
    return ribbon
  }
}

// MARK: - Component-Owned Ribbon Editor Conformances

/// `ProteinRibbonComponent` directly conforms to `ProteinRibbonStructureEditor` so `Structure`
/// itself never statically conforms to protein ribbon editor protocols.
extension ProteinRibbonComponent: ProteinRibbonStructureEditor
{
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
    let atoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap { $0.representedObject }
    structure.atomTreeController.rootNodes = ProteinAtomTreeBuilder.build(from: atoms,
                                                                          secondaryStructureMethod: ribbonSecondaryStructureMethod)
    structure.atomTreeController.tag()
    rebuildBackbone()
  }
}

/// `DNARibbonComponent` directly conforms to `DNARibbonStructureEditor` so `Structure`
/// itself never statically conforms to DNA ribbon editor protocols.
extension DNARibbonComponent: DNARibbonStructureEditor
{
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

// MARK: - Composed Ribbon Render-Source Conformance on Structure

/// `RKRenderRibbonSource` conformance on `Structure`, dynamically dispatching to `dnaRibbon` or `proteinRibbon`.
///
/// Active UI/rendering capabilities are gated via `Object.proteinRibbonEditor` (returns `proteinRibbon`),
/// `Object.dnaRibbonEditor` (returns `dnaRibbon`), and `RKRenderObject.rkRibbonSource`.
extension Structure: RKRenderRibbonSource
{
  private var activeProteinRibbon: ProteinRibbonComponent
  {
    if let existing: ProteinRibbonComponent = self.proteinRibbon
    {
      return existing
    }
    let created: ProteinRibbonComponent = ProteinRibbonComponent()
    self.proteinRibbon = created
    return created
  }
  
  private var activeDNARibbon: DNARibbonComponent
  {
    if let existing: DNARibbonComponent = self.dnaRibbon
    {
      return existing
    }
    let created: DNARibbonComponent = DNARibbonComponent()
    self.dnaRibbon = created
    return created
  }
  
  public var proteinBackbone: ProteinBackbone
  {
    get { return proteinRibbon?.backbone ?? ProteinBackbone() }
    set { activeProteinRibbon.backbone = newValue }
  }
  
  public var dnaBackbone: DNABackbone
  {
    get { return dnaRibbon?.backbone ?? DNABackbone() }
    set { activeDNARibbon.backbone = newValue }
  }
  
  // MARK: Shared Protein / DNA Ribbon Properties
  
  public var drawRibbon: Bool
  {
    get { return dnaRibbon?.drawRibbon ?? proteinRibbon?.drawRibbon ?? false }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.drawRibbon = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.drawRibbon = newValue }
    }
  }
  
  public var ribbonScaleFactor: Double
  {
    get { return dnaRibbon?.ribbonScaleFactor ?? proteinRibbon?.ribbonScaleFactor ?? 1.0 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonScaleFactor = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonScaleFactor = newValue }
    }
  }
  
  public var ribbonSubdivisionsPerSegment: Int
  {
    get { return dnaRibbon?.ribbonSubdivisionsPerSegment ?? proteinRibbon?.ribbonSubdivisionsPerSegment ?? 12 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonSubdivisionsPerSegment = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonSubdivisionsPerSegment = newValue }
    }
  }
  
  public var ribbonCrossSectionRingResolution: Int
  {
    get { return dnaRibbon?.ribbonCrossSectionRingResolution ?? proteinRibbon?.ribbonCrossSectionRingResolution ?? 12 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonCrossSectionRingResolution = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonCrossSectionRingResolution = newValue }
    }
  }
  
  public var ribbonHDR: Bool
  {
    get { return dnaRibbon?.ribbonHDR ?? proteinRibbon?.ribbonHDR ?? true }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonHDR = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonHDR = newValue }
    }
  }
  
  public var ribbonHDRExposure: Double
  {
    get { return dnaRibbon?.ribbonHDRExposure ?? proteinRibbon?.ribbonHDRExposure ?? 1.5 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonHDRExposure = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonHDRExposure = newValue }
    }
  }
  
  public var ribbonHue: Double
  {
    get { return dnaRibbon?.ribbonHue ?? proteinRibbon?.ribbonHue ?? 1.0 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonHue = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonHue = newValue }
    }
  }
  
  public var ribbonSaturation: Double
  {
    get { return dnaRibbon?.ribbonSaturation ?? proteinRibbon?.ribbonSaturation ?? 1.0 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonSaturation = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonSaturation = newValue }
    }
  }
  
  public var ribbonValue: Double
  {
    get { return dnaRibbon?.ribbonValue ?? proteinRibbon?.ribbonValue ?? 1.0 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonValue = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonValue = newValue }
    }
  }
  
  public var ribbonAmbientOcclusion: Bool
  {
    get { return dnaRibbon?.ribbonAmbientOcclusion ?? proteinRibbon?.ribbonAmbientOcclusion ?? false }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonAmbientOcclusion = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonAmbientOcclusion = newValue }
    }
  }
  
  public var ribbonAmbientColor: NSColor
  {
    get { return dnaRibbon?.ribbonAmbientColor ?? proteinRibbon?.ribbonAmbientColor ?? NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0) }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonAmbientColor = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonAmbientColor = newValue }
    }
  }
  
  public var ribbonDiffuseColor: NSColor
  {
    get { return dnaRibbon?.ribbonDiffuseColor ?? proteinRibbon?.ribbonDiffuseColor ?? NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0) }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonDiffuseColor = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonDiffuseColor = newValue }
    }
  }
  
  public var ribbonSpecularColor: NSColor
  {
    get { return dnaRibbon?.ribbonSpecularColor ?? proteinRibbon?.ribbonSpecularColor ?? NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0) }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonSpecularColor = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonSpecularColor = newValue }
    }
  }
  
  public var ribbonAmbientIntensity: Double
  {
    get { return dnaRibbon?.ribbonAmbientIntensity ?? proteinRibbon?.ribbonAmbientIntensity ?? 0.2 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonAmbientIntensity = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonAmbientIntensity = newValue }
    }
  }
  
  public var ribbonDiffuseIntensity: Double
  {
    get { return dnaRibbon?.ribbonDiffuseIntensity ?? proteinRibbon?.ribbonDiffuseIntensity ?? 1.0 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonDiffuseIntensity = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonDiffuseIntensity = newValue }
    }
  }
  
  public var ribbonSpecularIntensity: Double
  {
    get { return dnaRibbon?.ribbonSpecularIntensity ?? proteinRibbon?.ribbonSpecularIntensity ?? 1.0 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonSpecularIntensity = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonSpecularIntensity = newValue }
    }
  }
  
  public var ribbonShininess: Double
  {
    get { return dnaRibbon?.ribbonShininess ?? proteinRibbon?.ribbonShininess ?? 6.0 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonShininess = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonShininess = newValue }
    }
  }
  
  public var ribbonEdgeCueing: RKEdgeCueing
  {
    get { return dnaRibbon?.ribbonEdgeCueing ?? proteinRibbon?.ribbonEdgeCueing ?? .off }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonEdgeCueing = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonEdgeCueing = newValue }
    }
  }
  
  // MARK: Protein-Specific Ribbon Properties
  
  public var ribbonColorSet: ProteinRibbonColorSet
  {
    get { return proteinRibbon?.ribbonColorSet ?? .standardAcademic }
    set { activeProteinRibbon.ribbonColorSet = newValue }
  }
  
  public var ribbonRepresentationStyle: ProteinRibbonRepresentationStyle
  {
    get { return proteinRibbon?.ribbonRepresentationStyle ?? .default }
    set { activeProteinRibbon.ribbonRepresentationStyle = newValue }
  }
  
  public var ribbonSecondaryStructureMethod: ProteinRibbonSecondaryStructureMethod
  {
    get { return proteinRibbon?.ribbonSecondaryStructureMethod ?? .stride }
    set { activeProteinRibbon.ribbonSecondaryStructureMethod = newValue }
  }
  
  public var ribbonSplineType: ProteinRibbonSplineType
  {
    get { return proteinRibbon?.ribbonSplineType ?? .bSpline }
    set { activeProteinRibbon.ribbonSplineType = newValue }
  }
  
  public var ribbonCoilRadiusScale: Double
  {
    get { return proteinRibbon?.ribbonCoilRadiusScale ?? 0.35 }
    set { activeProteinRibbon.ribbonCoilRadiusScale = newValue }
  }
  
  public var ribbonWidthClamp: Double
  {
    get { return proteinRibbon?.ribbonWidthClamp ?? 0.125 }
    set { activeProteinRibbon.ribbonWidthClamp = newValue }
  }
  
  public var ribbonSheetArrowLengthExtent: Double
  {
    get { return proteinRibbon?.ribbonSheetArrowLengthExtent ?? 1.5 }
    set { activeProteinRibbon.ribbonSheetArrowLengthExtent = newValue }
  }
  
  public var ribbonSheetArrowWingPosition: Double
  {
    get { return proteinRibbon?.ribbonSheetArrowWingPosition ?? 1.0 }
    set { activeProteinRibbon.ribbonSheetArrowWingPosition = newValue }
  }
  
  public var ribbonSheetArrowPeakWidthFactor: Double
  {
    get { return proteinRibbon?.ribbonSheetArrowPeakWidthFactor ?? 2.5 }
    set { activeProteinRibbon.ribbonSheetArrowPeakWidthFactor = newValue }
  }
  
  public var ribbonNormalSmoothingRadius: Int
  {
    get { return proteinRibbon?.ribbonNormalSmoothingRadius ?? 4 }
    set { activeProteinRibbon.ribbonNormalSmoothingRadius = newValue }
  }
  
  // MARK: DNA-Specific Ribbon Properties
  
  public var nucleicAcidBackboneStyle: NucleicAcidBackboneStyle
  {
    get { return dnaRibbon?.nucleicAcidBackboneStyle ?? .oval }
    set { activeDNARibbon.nucleicAcidBackboneStyle = newValue }
  }
  
  public var nucleicAcidTraceMode: NucleicAcidTraceMode
  {
    get { return dnaRibbon?.nucleicAcidTraceMode ?? .phosphateMode4 }
    set { activeDNARibbon.nucleicAcidTraceMode = newValue }
  }
  
  public var nucleicAcidRingMode: NucleicAcidRingMode
  {
    get { return dnaRibbon?.nucleicAcidRingMode ?? .filledPlanes }
    set { activeDNARibbon.nucleicAcidRingMode = newValue }
  }
  
  public var nucleicAcidLadderMode: NucleicAcidLadderMode
  {
    get { return dnaRibbon?.nucleicAcidLadderMode ?? .rungs }
    set { activeDNARibbon.nucleicAcidLadderMode = newValue }
  }
  
  public var nucleicAcidOvalLength: Double
  {
    get { return dnaRibbon?.nucleicAcidOvalLength ?? 1.35 }
    set { activeDNARibbon.nucleicAcidOvalLength = newValue }
  }
  
  public var nucleicAcidOvalWidth: Double
  {
    get { return dnaRibbon?.nucleicAcidOvalWidth ?? 0.25 }
    set { activeDNARibbon.nucleicAcidOvalWidth = newValue }
  }
  
  public var nucleicAcidRingWidth: Double
  {
    get { return dnaRibbon?.nucleicAcidRingWidth ?? 0.12 }
    set { activeDNARibbon.nucleicAcidRingWidth = newValue }
  }
  
  public var nucleicAcidLadderRadius: Double
  {
    get { return dnaRibbon?.nucleicAcidLadderRadius ?? 0.25 }
    set { activeDNARibbon.nucleicAcidLadderRadius = newValue }
  }
  
  // MARK: Ribbon Mesh, Ambient Occlusion & Render Source Forwarding
  
  public var ribbonMesh: RKRibbonMesh
  {
    if let dna: DNARibbonComponent = dnaRibbon { return dna.ribbonMesh }
    if let protein: ProteinRibbonComponent = proteinRibbon { return protein.ribbonMesh }
    return RKRibbonMesh()
  }
  
  public var ribbonAmbientOcclusionPatchNumber: Int
  {
    get { return dnaRibbon?.ribbonAmbientOcclusionPatchNumber ?? proteinRibbon?.ribbonAmbientOcclusionPatchNumber ?? 0 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonAmbientOcclusionPatchNumber = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonAmbientOcclusionPatchNumber = newValue }
    }
  }
  
  public var ribbonAmbientOcclusionPatchSize: Int
  {
    get { return dnaRibbon?.ribbonAmbientOcclusionPatchSize ?? proteinRibbon?.ribbonAmbientOcclusionPatchSize ?? 16 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonAmbientOcclusionPatchSize = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonAmbientOcclusionPatchSize = newValue }
    }
  }
  
  public var ribbonAmbientOcclusionTextureSize: Int
  {
    get { return dnaRibbon?.ribbonAmbientOcclusionTextureSize ?? proteinRibbon?.ribbonAmbientOcclusionTextureSize ?? 1024 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonAmbientOcclusionTextureSize = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonAmbientOcclusionTextureSize = newValue }
    }
  }
  
  public var ribbonAmbientOcclusionTextureWidth: Int
  {
    get { return dnaRibbon?.ribbonAmbientOcclusionTextureWidth ?? proteinRibbon?.ribbonAmbientOcclusionTextureWidth ?? 1024 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonAmbientOcclusionTextureWidth = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonAmbientOcclusionTextureWidth = newValue }
    }
  }
  
  public var ribbonAmbientOcclusionTextureHeight: Int
  {
    get { return dnaRibbon?.ribbonAmbientOcclusionTextureHeight ?? proteinRibbon?.ribbonAmbientOcclusionTextureHeight ?? 1024 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonAmbientOcclusionTextureHeight = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonAmbientOcclusionTextureHeight = newValue }
    }
  }
  
  public var ribbonAmbientOcclusionStripHeight: Int
  {
    get { return dnaRibbon?.ribbonAmbientOcclusionStripHeight ?? proteinRibbon?.ribbonAmbientOcclusionStripHeight ?? 0 }
    set
    {
      if let dna: DNARibbonComponent = dnaRibbon { dna.ribbonAmbientOcclusionStripHeight = newValue }
      else if let protein: ProteinRibbonComponent = proteinRibbon { protein.ribbonAmbientOcclusionStripHeight = newValue }
    }
  }
  
  public var ribbonMaxSplineSampleCount: Int { return ribbonMesh.maxSplineSampleCount }
  public var ribbonCoilColor: SIMD3<Float>
  {
    if dnaRibbon != nil { return DNARibbonComponent.defaultRibbonColor }
    return proteinRibbon?.ribbonColorSet.coilColor ?? ProteinRibbonColorSet.pymol.coilColor
  }
  public var ribbonHelixColor: SIMD3<Float>
  {
    if dnaRibbon != nil { return DNARibbonComponent.defaultRibbonColor }
    return proteinRibbon?.ribbonColorSet.helixColor ?? ProteinRibbonColorSet.pymol.helixColor
  }
  public var ribbonSheetColor: SIMD3<Float>
  {
    if dnaRibbon != nil { return DNARibbonComponent.defaultRibbonColor }
    return proteinRibbon?.ribbonColorSet.sheetColor ?? ProteinRibbonColorSet.pymol.sheetColor
  }
  public var renderRibbonVertices: [RKVertex] { return ribbonMesh.vertices }
  public var renderRibbonIndices: [UInt32] { return ribbonMesh.indices }
  public var ribbonNumberOfVertices: Int { return ribbonMesh.vertices.count }
  public var ribbonNumberOfIndices: Int { return ribbonMesh.indices.count }
  public var ribbonChainDrawRanges: [RKRibbonChainDrawRange] { return ribbonMesh.chainDrawRanges }
  public var ribbonSegmentDrawRanges: [RKRibbonChainDrawRange] { return ribbonMesh.segmentDrawRanges }
  public var ribbonResidueDrawRanges: [RKRibbonChainDrawRange] { return ribbonMesh.residueDrawRanges }
  public var ribbonNumberOfChains: Int { return ribbonMesh.numberOfChains }
  public var ribbonNumberOfRings: Int { return ribbonMesh.numberOfRings }
  
  public var ribbonUsesSegmentVisibility: Bool
  {
    guard let protein: ProteinRibbonComponent = proteinRibbon, dnaRibbon == nil else { return false }
    return protein.ribbonVisibilityCache.usesSegmentVisibility(mesh: protein.ribbonMesh, controller: atomTreeController)
  }
  
  public var ribbonUsesResidueVisibility: Bool
  {
    guard let protein: ProteinRibbonComponent = proteinRibbon, dnaRibbon == nil else { return false }
    return protein.ribbonVisibilityCache.usesResidueVisibility(mesh: protein.ribbonMesh, controller: atomTreeController)
  }
  
  public func isRibbonSegmentDrawRangeVisible(at index: Int) -> Bool
  {
    guard let protein: ProteinRibbonComponent = proteinRibbon, dnaRibbon == nil else { return true }
    return protein.ribbonVisibilityCache.isSegmentDrawRangeVisible(at: index, mesh: protein.ribbonMesh, controller: atomTreeController)
  }
  
  public func isRibbonResidueDrawRangeVisible(at index: Int) -> Bool
  {
    guard let protein: ProteinRibbonComponent = proteinRibbon, dnaRibbon == nil else { return true }
    return protein.ribbonVisibilityCache.isResidueDrawRangeVisible(at: index, mesh: protein.ribbonMesh, controller: atomTreeController)
  }
  
  public func ribbonDrawRangesForEncoding() -> [RKRibbonChainDrawRange]
  {
    if let dna: DNARibbonComponent = dnaRibbon
    {
      return dna.ribbonMesh.chainDrawRanges
    }
    if let protein: ProteinRibbonComponent = proteinRibbon
    {
      return protein.ribbonVisibilityCache.drawRangesForEncoding(mesh: protein.ribbonMesh, controller: atomTreeController)
    }
    return []
  }
  
  public var renderSelectedRibbonSegmentDrawRangeIndices: Set<Int>
  {
    guard let protein: ProteinRibbonComponent = proteinRibbon, dnaRibbon == nil else { return [] }
    return ProteinRibbonSegmentSupport.selectedSegmentDrawRangeIndices(in: atomTreeController, mesh: protein.ribbonMesh)
  }
  
  public var renderSelectedRibbonResidueDrawRangeIndices: Set<Int>
  {
    guard let protein: ProteinRibbonComponent = proteinRibbon, dnaRibbon == nil else { return [] }
    return ProteinRibbonSegmentSupport.selectedResidueDrawRangeIndices(in: atomTreeController, mesh: protein.ribbonMesh)
  }
  
  public func rebuildBackboneStructure()
  {
    if let dna: DNARibbonComponent = dnaRibbon
    {
      dna.rebuildBackboneStructure(from: atomTreeController)
    }
    else if let protein: ProteinRibbonComponent = proteinRibbon
    {
      protein.rebuildBackboneStructure(from: atomTreeController)
    }
  }
  
  public func rebuildBackbone()
  {
    if let dna: DNARibbonComponent = dnaRibbon
    {
      dna.rebuildBackbone(from: self)
    }
    else if let protein: ProteinRibbonComponent = proteinRibbon
    {
      protein.rebuildBackbone(from: self)
    }
  }
  
  public func rebuildRibbonMesh()
  {
    if let dna: DNARibbonComponent = dnaRibbon
    {
      dna.rebuildRibbonMesh(from: self)
    }
    else if let protein: ProteinRibbonComponent = proteinRibbon
    {
      protein.rebuildRibbonMesh(from: self)
    }
  }
  
  public func applyFancyRibbonAppearance()
  {
    if let dna: DNARibbonComponent = dnaRibbon
    {
      dna.applyFancyRibbonAppearance()
    }
    else if let protein: ProteinRibbonComponent = proteinRibbon
    {
      protein.applyFancyRibbonAppearance()
    }
  }
  
  public func applyIllustrativeRibbonAppearance()
  {
    if let dna: DNARibbonComponent = dnaRibbon
    {
      dna.applyIllustrativeRibbonAppearance()
    }
    else if let protein: ProteinRibbonComponent = proteinRibbon
    {
      protein.applyIllustrativeRibbonAppearance()
    }
  }
}
