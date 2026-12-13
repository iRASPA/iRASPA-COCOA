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

// MARK: - Protocol-backed capability forwarding

/// Capability protocol for `Structure` facades backed by `ProteinRibbonComponent`.
public protocol ProteinRibbonBacked: ProteinRibbonStructureEditor, RKRenderRibbonSource where Self: Structure
{
}

extension ProteinRibbonBacked
{
  private var ribbon: ProteinRibbonComponent
  {
    if let existing: ProteinRibbonComponent = self.proteinRibbon
    {
      return existing
    }
    let created: ProteinRibbonComponent = ProteinRibbonComponent()
    self.proteinRibbon = created
    return created
  }
  
  public var backbone: ProteinBackbone
  {
    get { return ribbon.backbone }
    set { ribbon.backbone = newValue }
  }
  
  public var drawRibbon: Bool
  {
    get { return ribbon.drawRibbon }
    set { ribbon.drawRibbon = newValue }
  }
  
  public var ribbonScaleFactor: Double
  {
    get { return ribbon.ribbonScaleFactor }
    set { ribbon.ribbonScaleFactor = newValue }
  }
  
  public var ribbonColorSet: ProteinRibbonColorSet
  {
    get { return ribbon.ribbonColorSet }
    set { ribbon.ribbonColorSet = newValue }
  }
  
  public var ribbonRepresentationStyle: ProteinRibbonRepresentationStyle
  {
    get { return ribbon.ribbonRepresentationStyle }
    set { ribbon.ribbonRepresentationStyle = newValue }
  }
  
  public var ribbonEdgeCueing: RKEdgeCueing
  {
    get { return ribbon.ribbonEdgeCueing }
    set { ribbon.ribbonEdgeCueing = newValue }
  }
  
  public var ribbonSecondaryStructureMethod: ProteinRibbonSecondaryStructureMethod
  {
    get { return ribbon.ribbonSecondaryStructureMethod }
    set { ribbon.ribbonSecondaryStructureMethod = newValue }
  }
  
  public var ribbonSplineType: ProteinRibbonSplineType
  {
    get { return ribbon.ribbonSplineType }
    set { ribbon.ribbonSplineType = newValue }
  }
  
  public var ribbonSubdivisionsPerSegment: Int
  {
    get { return ribbon.ribbonSubdivisionsPerSegment }
    set { ribbon.ribbonSubdivisionsPerSegment = newValue }
  }
  
  public var ribbonCrossSectionRingResolution: Int
  {
    get { return ribbon.ribbonCrossSectionRingResolution }
    set { ribbon.ribbonCrossSectionRingResolution = newValue }
  }
  
  public var ribbonCoilRadiusScale: Double
  {
    get { return ribbon.ribbonCoilRadiusScale }
    set { ribbon.ribbonCoilRadiusScale = newValue }
  }
  
  public var ribbonWidthClamp: Double
  {
    get { return ribbon.ribbonWidthClamp }
    set { ribbon.ribbonWidthClamp = newValue }
  }
  
  public var ribbonSheetArrowLengthExtent: Double
  {
    get { return ribbon.ribbonSheetArrowLengthExtent }
    set { ribbon.ribbonSheetArrowLengthExtent = newValue }
  }
  
  public var ribbonSheetArrowWingPosition: Double
  {
    get { return ribbon.ribbonSheetArrowWingPosition }
    set { ribbon.ribbonSheetArrowWingPosition = newValue }
  }
  
  public var ribbonSheetArrowPeakWidthFactor: Double
  {
    get { return ribbon.ribbonSheetArrowPeakWidthFactor }
    set { ribbon.ribbonSheetArrowPeakWidthFactor = newValue }
  }
  
  public var ribbonNormalSmoothingRadius: Int
  {
    get { return ribbon.ribbonNormalSmoothingRadius }
    set { ribbon.ribbonNormalSmoothingRadius = newValue }
  }
  
  public var ribbonHDR: Bool
  {
    get { return ribbon.ribbonHDR }
    set { ribbon.ribbonHDR = newValue }
  }
  
  public var ribbonHDRExposure: Double
  {
    get { return ribbon.ribbonHDRExposure }
    set { ribbon.ribbonHDRExposure = newValue }
  }
  
  public var ribbonHue: Double
  {
    get { return ribbon.ribbonHue }
    set { ribbon.ribbonHue = newValue }
  }
  
  public var ribbonSaturation: Double
  {
    get { return ribbon.ribbonSaturation }
    set { ribbon.ribbonSaturation = newValue }
  }
  
  public var ribbonValue: Double
  {
    get { return ribbon.ribbonValue }
    set { ribbon.ribbonValue = newValue }
  }
  
  public var ribbonAmbientOcclusion: Bool
  {
    get { return ribbon.ribbonAmbientOcclusion }
    set { ribbon.ribbonAmbientOcclusion = newValue }
  }
  
  public var ribbonAmbientColor: NSColor
  {
    get { return ribbon.ribbonAmbientColor }
    set { ribbon.ribbonAmbientColor = newValue }
  }
  
  public var ribbonDiffuseColor: NSColor
  {
    get { return ribbon.ribbonDiffuseColor }
    set { ribbon.ribbonDiffuseColor = newValue }
  }
  
  public var ribbonSpecularColor: NSColor
  {
    get { return ribbon.ribbonSpecularColor }
    set { ribbon.ribbonSpecularColor = newValue }
  }
  
  public var ribbonAmbientIntensity: Double
  {
    get { return ribbon.ribbonAmbientIntensity }
    set { ribbon.ribbonAmbientIntensity = newValue }
  }
  
  public var ribbonDiffuseIntensity: Double
  {
    get { return ribbon.ribbonDiffuseIntensity }
    set { ribbon.ribbonDiffuseIntensity = newValue }
  }
  
  public var ribbonSpecularIntensity: Double
  {
    get { return ribbon.ribbonSpecularIntensity }
    set { ribbon.ribbonSpecularIntensity = newValue }
  }
  
  public var ribbonShininess: Double
  {
    get { return ribbon.ribbonShininess }
    set { ribbon.ribbonShininess = newValue }
  }
  
  public var ribbonMesh: RKRibbonMesh
  {
    return ribbon.ribbonMesh
  }
  
  public var ribbonAmbientOcclusionPatchNumber: Int
  {
    get { return ribbon.ribbonAmbientOcclusionPatchNumber }
    set { ribbon.ribbonAmbientOcclusionPatchNumber = newValue }
  }
  
  public var ribbonAmbientOcclusionPatchSize: Int
  {
    get { return ribbon.ribbonAmbientOcclusionPatchSize }
    set { ribbon.ribbonAmbientOcclusionPatchSize = newValue }
  }
  
  public var ribbonAmbientOcclusionTextureSize: Int
  {
    get { return ribbon.ribbonAmbientOcclusionTextureSize }
    set { ribbon.ribbonAmbientOcclusionTextureSize = newValue }
  }
  
  public var ribbonAmbientOcclusionTextureWidth: Int
  {
    get { return ribbon.ribbonAmbientOcclusionTextureWidth }
    set { ribbon.ribbonAmbientOcclusionTextureWidth = newValue }
  }
  
  public var ribbonAmbientOcclusionTextureHeight: Int
  {
    get { return ribbon.ribbonAmbientOcclusionTextureHeight }
    set { ribbon.ribbonAmbientOcclusionTextureHeight = newValue }
  }
  
  public var ribbonAmbientOcclusionStripHeight: Int
  {
    get { return ribbon.ribbonAmbientOcclusionStripHeight }
    set { ribbon.ribbonAmbientOcclusionStripHeight = newValue }
  }
  
  public var ribbonMaxSplineSampleCount: Int { return ribbon.ribbonMesh.maxSplineSampleCount }
  public var ribbonCoilColor: SIMD3<Float> { return ribbon.ribbonColorSet.coilColor }
  public var ribbonHelixColor: SIMD3<Float> { return ribbon.ribbonColorSet.helixColor }
  public var ribbonSheetColor: SIMD3<Float> { return ribbon.ribbonColorSet.sheetColor }
  public var renderRibbonVertices: [RKVertex] { return ribbon.ribbonMesh.vertices }
  public var renderRibbonIndices: [UInt32] { return ribbon.ribbonMesh.indices }
  public var ribbonNumberOfVertices: Int { return ribbon.ribbonMesh.vertices.count }
  public var ribbonNumberOfIndices: Int { return ribbon.ribbonMesh.indices.count }
  public var ribbonChainDrawRanges: [RKRibbonChainDrawRange] { return ribbon.ribbonMesh.chainDrawRanges }
  public var ribbonSegmentDrawRanges: [RKRibbonChainDrawRange] { return ribbon.ribbonMesh.segmentDrawRanges }
  public var ribbonResidueDrawRanges: [RKRibbonChainDrawRange] { return ribbon.ribbonMesh.residueDrawRanges }
  public var ribbonNumberOfChains: Int { return ribbon.ribbonMesh.numberOfChains }
  public var ribbonNumberOfRings: Int { return ribbon.ribbonMesh.numberOfRings }
  
  public var ribbonUsesSegmentVisibility: Bool
  {
    return ribbon.ribbonVisibilityCache.usesSegmentVisibility(mesh: ribbon.ribbonMesh, controller: atomTreeController)
  }
  
  public var ribbonUsesResidueVisibility: Bool
  {
    return ribbon.ribbonVisibilityCache.usesResidueVisibility(mesh: ribbon.ribbonMesh, controller: atomTreeController)
  }
  
  public func isRibbonSegmentDrawRangeVisible(at index: Int) -> Bool
  {
    return ribbon.ribbonVisibilityCache.isSegmentDrawRangeVisible(at: index, mesh: ribbon.ribbonMesh, controller: atomTreeController)
  }
  
  public func isRibbonResidueDrawRangeVisible(at index: Int) -> Bool
  {
    return ribbon.ribbonVisibilityCache.isResidueDrawRangeVisible(at: index, mesh: ribbon.ribbonMesh, controller: atomTreeController)
  }
  
  public func ribbonDrawRangesForEncoding() -> [RKRibbonChainDrawRange]
  {
    return ribbon.ribbonVisibilityCache.drawRangesForEncoding(mesh: ribbon.ribbonMesh, controller: atomTreeController)
  }
  
  public var renderSelectedRibbonSegmentDrawRangeIndices: Set<Int>
  {
    return ProteinRibbonSegmentSupport.selectedSegmentDrawRangeIndices(in: atomTreeController, mesh: ribbon.ribbonMesh)
  }
  
  public var renderSelectedRibbonResidueDrawRangeIndices: Set<Int>
  {
    return ProteinRibbonSegmentSupport.selectedResidueDrawRangeIndices(in: atomTreeController, mesh: ribbon.ribbonMesh)
  }
  
  public func rebuildBackboneStructure()
  {
    ribbon.rebuildBackboneStructure(from: atomTreeController)
  }
  
  public func rebuildBackbone()
  {
    ribbon.rebuildBackbone(from: self)
  }
  
  public func rebuildRibbonMesh()
  {
    ribbon.rebuildRibbonMesh(from: self)
  }
}

/// Capability protocol for `Structure` facades backed by `DNARibbonComponent`.
public protocol DNARibbonBacked: DNARibbonStructureEditor, RKRenderRibbonSource where Self: Structure
{
}

extension DNARibbonBacked
{
  private var ribbon: DNARibbonComponent
  {
    if let existing: DNARibbonComponent = self.dnaRibbon
    {
      return existing
    }
    let created: DNARibbonComponent = DNARibbonComponent()
    self.dnaRibbon = created
    return created
  }
  
  public var backbone: DNABackbone
  {
    get { return ribbon.backbone }
    set { ribbon.backbone = newValue }
  }
  
  public var drawRibbon: Bool
  {
    get { return ribbon.drawRibbon }
    set { ribbon.drawRibbon = newValue }
  }
  
  public var ribbonScaleFactor: Double
  {
    get { return ribbon.ribbonScaleFactor }
    set { ribbon.ribbonScaleFactor = newValue }
  }
  
  public var ribbonSubdivisionsPerSegment: Int
  {
    get { return ribbon.ribbonSubdivisionsPerSegment }
    set { ribbon.ribbonSubdivisionsPerSegment = newValue }
  }
  
  public var ribbonCrossSectionRingResolution: Int
  {
    get { return ribbon.ribbonCrossSectionRingResolution }
    set { ribbon.ribbonCrossSectionRingResolution = newValue }
  }
  
  public var nucleicAcidBackboneStyle: NucleicAcidBackboneStyle
  {
    get { return ribbon.nucleicAcidBackboneStyle }
    set { ribbon.nucleicAcidBackboneStyle = newValue }
  }
  
  public var nucleicAcidTraceMode: NucleicAcidTraceMode
  {
    get { return ribbon.nucleicAcidTraceMode }
    set { ribbon.nucleicAcidTraceMode = newValue }
  }
  
  public var nucleicAcidRingMode: NucleicAcidRingMode
  {
    get { return ribbon.nucleicAcidRingMode }
    set { ribbon.nucleicAcidRingMode = newValue }
  }
  
  public var nucleicAcidLadderMode: NucleicAcidLadderMode
  {
    get { return ribbon.nucleicAcidLadderMode }
    set { ribbon.nucleicAcidLadderMode = newValue }
  }
  
  public var nucleicAcidOvalLength: Double
  {
    get { return ribbon.nucleicAcidOvalLength }
    set { ribbon.nucleicAcidOvalLength = newValue }
  }
  
  public var nucleicAcidOvalWidth: Double
  {
    get { return ribbon.nucleicAcidOvalWidth }
    set { ribbon.nucleicAcidOvalWidth = newValue }
  }
  
  public var nucleicAcidRingWidth: Double
  {
    get { return ribbon.nucleicAcidRingWidth }
    set { ribbon.nucleicAcidRingWidth = newValue }
  }
  
  public var nucleicAcidLadderRadius: Double
  {
    get { return ribbon.nucleicAcidLadderRadius }
    set { ribbon.nucleicAcidLadderRadius = newValue }
  }
  
  public var ribbonHDR: Bool
  {
    get { return ribbon.ribbonHDR }
    set { ribbon.ribbonHDR = newValue }
  }
  
  public var ribbonHDRExposure: Double
  {
    get { return ribbon.ribbonHDRExposure }
    set { ribbon.ribbonHDRExposure = newValue }
  }
  
  public var ribbonHue: Double
  {
    get { return ribbon.ribbonHue }
    set { ribbon.ribbonHue = newValue }
  }
  
  public var ribbonSaturation: Double
  {
    get { return ribbon.ribbonSaturation }
    set { ribbon.ribbonSaturation = newValue }
  }
  
  public var ribbonValue: Double
  {
    get { return ribbon.ribbonValue }
    set { ribbon.ribbonValue = newValue }
  }
  
  public var ribbonAmbientOcclusion: Bool
  {
    get { return ribbon.ribbonAmbientOcclusion }
    set { ribbon.ribbonAmbientOcclusion = newValue }
  }
  
  public var ribbonAmbientColor: NSColor
  {
    get { return ribbon.ribbonAmbientColor }
    set { ribbon.ribbonAmbientColor = newValue }
  }
  
  public var ribbonDiffuseColor: NSColor
  {
    get { return ribbon.ribbonDiffuseColor }
    set { ribbon.ribbonDiffuseColor = newValue }
  }
  
  public var ribbonSpecularColor: NSColor
  {
    get { return ribbon.ribbonSpecularColor }
    set { ribbon.ribbonSpecularColor = newValue }
  }
  
  public var ribbonAmbientIntensity: Double
  {
    get { return ribbon.ribbonAmbientIntensity }
    set { ribbon.ribbonAmbientIntensity = newValue }
  }
  
  public var ribbonDiffuseIntensity: Double
  {
    get { return ribbon.ribbonDiffuseIntensity }
    set { ribbon.ribbonDiffuseIntensity = newValue }
  }
  
  public var ribbonSpecularIntensity: Double
  {
    get { return ribbon.ribbonSpecularIntensity }
    set { ribbon.ribbonSpecularIntensity = newValue }
  }
  
  public var ribbonShininess: Double
  {
    get { return ribbon.ribbonShininess }
    set { ribbon.ribbonShininess = newValue }
  }
  
  public var ribbonEdgeCueing: RKEdgeCueing
  {
    get { return ribbon.ribbonEdgeCueing }
    set { ribbon.ribbonEdgeCueing = newValue }
  }
  
  public var ribbonMesh: RKRibbonMesh
  {
    return ribbon.ribbonMesh
  }
  
  public var ribbonAmbientOcclusionPatchNumber: Int
  {
    get { return ribbon.ribbonAmbientOcclusionPatchNumber }
    set { ribbon.ribbonAmbientOcclusionPatchNumber = newValue }
  }
  
  public var ribbonAmbientOcclusionPatchSize: Int
  {
    get { return ribbon.ribbonAmbientOcclusionPatchSize }
    set { ribbon.ribbonAmbientOcclusionPatchSize = newValue }
  }
  
  public var ribbonAmbientOcclusionTextureSize: Int
  {
    get { return ribbon.ribbonAmbientOcclusionTextureSize }
    set { ribbon.ribbonAmbientOcclusionTextureSize = newValue }
  }
  
  public var ribbonAmbientOcclusionTextureWidth: Int
  {
    get { return ribbon.ribbonAmbientOcclusionTextureWidth }
    set { ribbon.ribbonAmbientOcclusionTextureWidth = newValue }
  }
  
  public var ribbonAmbientOcclusionTextureHeight: Int
  {
    get { return ribbon.ribbonAmbientOcclusionTextureHeight }
    set { ribbon.ribbonAmbientOcclusionTextureHeight = newValue }
  }
  
  public var ribbonAmbientOcclusionStripHeight: Int
  {
    get { return ribbon.ribbonAmbientOcclusionStripHeight }
    set { ribbon.ribbonAmbientOcclusionStripHeight = newValue }
  }
  
  public var ribbonMaxSplineSampleCount: Int { return ribbon.ribbonMesh.maxSplineSampleCount }
  public var ribbonCoilColor: SIMD3<Float> { return DNARibbonComponent.defaultRibbonColor }
  public var ribbonHelixColor: SIMD3<Float> { return DNARibbonComponent.defaultRibbonColor }
  public var ribbonSheetColor: SIMD3<Float> { return DNARibbonComponent.defaultRibbonColor }
  public var renderRibbonVertices: [RKVertex] { return ribbon.ribbonMesh.vertices }
  public var renderRibbonIndices: [UInt32] { return ribbon.ribbonMesh.indices }
  public var ribbonNumberOfVertices: Int { return ribbon.ribbonMesh.vertices.count }
  public var ribbonNumberOfIndices: Int { return ribbon.ribbonMesh.indices.count }
  public var ribbonChainDrawRanges: [RKRibbonChainDrawRange] { return ribbon.ribbonMesh.chainDrawRanges }
  public var ribbonSegmentDrawRanges: [RKRibbonChainDrawRange] { return ribbon.ribbonMesh.segmentDrawRanges }
  public var ribbonResidueDrawRanges: [RKRibbonChainDrawRange] { return ribbon.ribbonMesh.residueDrawRanges }
  public var ribbonUsesSegmentVisibility: Bool { return false }
  public var ribbonUsesResidueVisibility: Bool { return false }
  public func isRibbonSegmentDrawRangeVisible(at index: Int) -> Bool { return true }
  public func isRibbonResidueDrawRangeVisible(at index: Int) -> Bool { return true }
  public func ribbonDrawRangesForEncoding() -> [RKRibbonChainDrawRange] { return ribbon.ribbonMesh.chainDrawRanges }
  public var renderSelectedRibbonSegmentDrawRangeIndices: Set<Int> { return [] }
  public var renderSelectedRibbonResidueDrawRangeIndices: Set<Int> { return [] }
  public var ribbonNumberOfChains: Int { return ribbon.ribbonMesh.numberOfChains }
  public var ribbonNumberOfRings: Int { return ribbon.ribbonMesh.numberOfRings }
  
  public func rebuildBackboneStructure()
  {
    ribbon.rebuildBackboneStructure(from: atomTreeController)
  }
  
  public func rebuildBackbone()
  {
    ribbon.rebuildBackbone(from: self)
  }
  
  public func rebuildRibbonMesh()
  {
    ribbon.rebuildRibbonMesh(from: self)
  }
}
