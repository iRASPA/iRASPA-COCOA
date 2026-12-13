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
import BinaryCodable
import RenderKit
import SymmetryKit

/// Self-contained, removable legacy `.irspdoc` binary archive reader.
///
/// Reads all pre-`"iRC2"` binary formats (Crystal, MolecularCrystal, Molecule, Protein v1–v9,
/// ProteinCrystal v1–v9, DNA v1–v3, DNACrystal v1–v3, all 6 Primitives v1–v2, and VolumetricData)
/// and hydrates the composed domain/ribbon/primitive facades.
///
/// **Removal instructions**: When legacy `.irspdoc` support is dropped, delete this file and remove
/// the single fallback call to `LegacyStructureArchiveAdapter.decodeLegacyObject` in `iRASPAObject.swift`.
public enum LegacyStructureArchiveAdapter
{
  private enum MagicNumber
  {
    static let crystal: Int = 0x6f6b6183
    static let molecularCrystal: Int = 0x6f6b6184
    static let proteinCrystal: Int = 0x6f6b6185
    static let molecule: Int = 0x6f6b6186
    static let protein: Int = 0x6f6b6187
    static let dnaCrystal: Int = 0x444e4185
    static let dna: Int = 0x444e4187
    
    static let crystalEllipsoidPrimitive: Int = 0x6f6b6189
    static let crystalCylinderPrimitive: Int = 0x6f6b6190
    static let crystalPolygonalPrismPrimitive: Int = 0x6f6b6191
    static let ellipsoidPrimitive: Int = 0x6f6b6192
    static let cylinderPrimitive: Int = 0x6f6b6193
    static let polygonalPrismPrimitive: Int = 0x6f6b6194
    
    static let raspaVolumetricData: Int = 0x6f6b6196
    static let vtkVolumetricData: Int = 0x6f6b6197
    static let vaspVolumetricData: Int = 0x6f6b6198
    static let gaussianCubeVolumetricData: Int = 0x6f6b6199
  }
  
  private enum LegacyVersion
  {
    static let crystal: Int = 2
    static let molecularCrystal: Int = 2
    static let molecule: Int = 2
    static let protein: Int = 9
    static let proteinCrystal: Int = 9
    static let dna: Int = 3
    static let dnaCrystal: Int = 3
    static let primitive: Int = 2
    static let volumetricSubclass: Int = 1
  }
  
  /// Single entry point called by `iRASPAObject.init(fromBinary:)` when a legacy `.irspdoc`
  /// `SKStructure.Kind` tag (rather than the `"iRC2"` composed envelope marker) is encountered.
  public static func decodeLegacyObject(kind: SKStructure.Kind, from decoder: BinaryDecoder) throws -> Object
  {
    switch kind
    {
    case .structure:
      return try decoder.decode(Structure.self)
      
    case .crystal:
      return try decodeLegacyPeriodicStructure(kind: .crystal,
                                               coordinateRepresentation: .fractional,
                                               periodicFollowsDrawUnitCell: false,
                                               hasExternalPeriodicBonds: true,
                                               maxVersion: LegacyVersion.crystal,
                                               expectedMagic: MagicNumber.crystal,
                                               from: decoder)
      
    case .molecularCrystal:
      return try decodeLegacyPeriodicStructure(kind: .molecularCrystal,
                                               coordinateRepresentation: .cartesian,
                                               periodicFollowsDrawUnitCell: true,
                                               hasExternalPeriodicBonds: false,
                                               maxVersion: LegacyVersion.molecularCrystal,
                                               expectedMagic: MagicNumber.molecularCrystal,
                                               from: decoder)
      
    case .molecule:
      return try decodeLegacyMolecule(from: decoder)
      
    case .protein:
      return try decodeLegacyProtein(isPeriodic: false, expectedMagic: MagicNumber.protein, from: decoder)
      
    case .proteinCrystal:
      return try decodeLegacyProtein(isPeriodic: true, expectedMagic: MagicNumber.proteinCrystal, from: decoder)
      
    case .dna:
      return try decodeLegacyDNA(isPeriodic: false, expectedMagic: MagicNumber.dna, from: decoder)
      
    case .dnaCrystal:
      return try decodeLegacyDNA(isPeriodic: true, expectedMagic: MagicNumber.dnaCrystal, from: decoder)
      
    case .crystalEllipsoidPrimitive:
      return try decodeLegacyPrimitive(kind: .crystalEllipsoidPrimitive, shape: .ellipsoid, isPeriodic: true, expectedMagic: MagicNumber.crystalEllipsoidPrimitive, from: decoder)
      
    case .crystalCylinderPrimitive:
      return try decodeLegacyPrimitive(kind: .crystalCylinderPrimitive, shape: .cylinder, isPeriodic: true, expectedMagic: MagicNumber.crystalCylinderPrimitive, from: decoder)
      
    case .crystalPolygonalPrismPrimitive:
      return try decodeLegacyPrimitive(kind: .crystalPolygonalPrismPrimitive, shape: .polygonalPrism, isPeriodic: true, expectedMagic: MagicNumber.crystalPolygonalPrismPrimitive, from: decoder)
      
    case .ellipsoidPrimitive:
      return try decodeLegacyPrimitive(kind: .ellipsoidPrimitive, shape: .ellipsoid, isPeriodic: false, expectedMagic: MagicNumber.ellipsoidPrimitive, from: decoder)
      
    case .cylinderPrimitive:
      return try decodeLegacyPrimitive(kind: .cylinderPrimitive, shape: .cylinder, isPeriodic: false, expectedMagic: MagicNumber.cylinderPrimitive, from: decoder)
      
    case .polygonalPrismPrimitive:
      return try decodeLegacyPrimitive(kind: .polygonalPrismPrimitive, shape: .polygonalPrism, isPeriodic: false, expectedMagic: MagicNumber.polygonalPrismPrimitive, from: decoder)
      
    case .RASPADensityVolume:
      return try decodeLegacyVolumetricData(kind: .RASPADensityVolume,
                                            expectedMagic: MagicNumber.raspaVolumetricData,
                                            from: decoder)
      
    case .VTKDensityVolume:
      return try decodeLegacyVolumetricData(kind: .VTKDensityVolume,
                                            expectedMagic: MagicNumber.vtkVolumetricData,
                                            from: decoder)
      
    case .VASPDensityVolume:
      return try decodeLegacyVolumetricStructure(kind: .VASPDensityVolume,
                                                 expectedMagic: MagicNumber.vaspVolumetricData,
                                                 from: decoder)
      
    case .GaussianCubeVolume:
      return try decodeLegacyVolumetricStructure(kind: .GaussianCubeVolume,
                                                 expectedMagic: MagicNumber.gaussianCubeVolumetricData,
                                                 from: decoder)
      
    default:
      throw BinaryDecodableError.invalidArchiveVersion
    }
  }
  
  // MARK: - Legacy Atomic Structure Decoders
  
  private static func decodeLegacyPeriodicStructure(kind: SKStructure.Kind,
                                                    coordinateRepresentation: CoordinateRepresentation,
                                                    periodicFollowsDrawUnitCell: Bool,
                                                    hasExternalPeriodicBonds: Bool,
                                                    maxVersion: Int,
                                                    expectedMagic: Int,
                                                    from decoder: BinaryDecoder) throws -> Structure
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    guard readVersionNumber <= maxVersion else
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    var headerSpaceGroup: SKSpacegroup? = nil
    if readVersionNumber >= 2
    {
      let hallNumber: Int = try decoder.decode(Int.self)
      headerSpaceGroup = SKSpacegroup(HallNumber: hallNumber)
      let magicNumber: Int = try decoder.decode(Int.self)
      guard magicNumber == expectedMagic else
      {
        throw BinaryDecodableError.invalidMagicNumber
      }
    }
    
    let base: Structure = try Structure(fromBinary: decoder, deferFinalization: true)
    let resolvedSpaceGroup: SKSpacegroup = (readVersionNumber <= 1) ? base.legacySpaceGroup : (headerSpaceGroup ?? SKSpacegroup(HallNumber: 1))
    let domain: PeriodicDomain = PeriodicDomain(spaceGroup: resolvedSpaceGroup,
                                                coordinateRepresentation: coordinateRepresentation,
                                                periodicFollowsDrawUnitCell: periodicFollowsDrawUnitCell,
                                                hasExternalPeriodicBonds: hasExternalPeriodicBonds)
    return ComposedStructureArchive.hydrateStructure(for: kind,
                                                               fromBase: base,
                                                               periodicDomain: domain,
                                                               proteinRibbon: nil,
                                                               dnaRibbon: nil)
  }
  
  private static func decodeLegacyMolecule(from decoder: BinaryDecoder) throws -> Structure
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    guard readVersionNumber <= LegacyVersion.molecule else
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    if readVersionNumber >= 2
    {
      let magicNumber: Int = try decoder.decode(Int.self)
      guard magicNumber == MagicNumber.molecule else
      {
        throw BinaryDecodableError.invalidMagicNumber
      }
    }
    let base: Structure = try Structure(fromBinary: decoder, deferFinalization: true)
    return ComposedStructureArchive.hydrateStructure(for: .molecule,
                                                               fromBase: base,
                                                               periodicDomain: nil,
                                                               proteinRibbon: nil,
                                                               dnaRibbon: nil)
  }
  
  private static func decodeLegacyProtein(isPeriodic: Bool, expectedMagic: Int, from decoder: BinaryDecoder) throws -> Structure
  {
    let maxVersion: Int = isPeriodic ? LegacyVersion.proteinCrystal : LegacyVersion.protein
    let readVersionNumber: Int = try decoder.decode(Int.self)
    guard readVersionNumber <= maxVersion else
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    var headerSpaceGroup: SKSpacegroup? = nil
    if readVersionNumber >= 2
    {
      if isPeriodic
      {
        let hallNumber: Int = try decoder.decode(Int.self)
        headerSpaceGroup = SKSpacegroup(HallNumber: hallNumber)
      }
      let magicNumber: Int = try decoder.decode(Int.self)
      guard magicNumber == expectedMagic else
      {
        throw BinaryDecodableError.invalidMagicNumber
      }
    }
    
    let ribbon: ProteinRibbonComponent = try decodeLegacyProteinRibbonFields(from: decoder, version: readVersionNumber)
    let base: Structure = try Structure(fromBinary: decoder, deferFinalization: true)
    
    let domain: PeriodicDomain?
    if isPeriodic
    {
      let resolvedSpaceGroup: SKSpacegroup = (readVersionNumber <= 1) ? base.legacySpaceGroup : (headerSpaceGroup ?? SKSpacegroup(HallNumber: 1))
      domain = PeriodicDomain(spaceGroup: resolvedSpaceGroup,
                              coordinateRepresentation: .cartesian,
                              periodicFollowsDrawUnitCell: true,
                              hasExternalPeriodicBonds: false)
    }
    else
    {
      domain = nil
    }
    
    let kind: SKStructure.Kind = isPeriodic ? .proteinCrystal : .protein
    let result: Structure = ComposedStructureArchive.hydrateStructure(for: kind,
                                                                                fromBase: base,
                                                                                periodicDomain: domain,
                                                                                proteinRibbon: ribbon,
                                                                                dnaRibbon: nil)
    if readVersionNumber < 6, let editor: ProteinRibbonStructureEditor = result.proteinRibbonEditor
    {
      editor.recheckRibbonRepresentationStyle()
    }
    return result
  }
  
  private static func decodeLegacyDNA(isPeriodic: Bool, expectedMagic: Int, from decoder: BinaryDecoder) throws -> Structure
  {
    let maxVersion: Int = isPeriodic ? LegacyVersion.dnaCrystal : LegacyVersion.dna
    let readVersionNumber: Int = try decoder.decode(Int.self)
    guard readVersionNumber <= maxVersion else
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    var headerSpaceGroup: SKSpacegroup? = nil
    if isPeriodic
    {
      let hallNumber: Int = try decoder.decode(Int.self)
      headerSpaceGroup = SKSpacegroup(HallNumber: hallNumber)
    }
    let magicNumber: Int = try decoder.decode(Int.self)
    guard magicNumber == expectedMagic else
    {
      throw BinaryDecodableError.invalidMagicNumber
    }
    
    let ribbon: DNARibbonComponent = try decodeLegacyDNARibbonFields(from: decoder, version: readVersionNumber)
    let base: Structure = try Structure(fromBinary: decoder, deferFinalization: true)
    
    let domain: PeriodicDomain? = isPeriodic
      ? PeriodicDomain(spaceGroup: headerSpaceGroup ?? SKSpacegroup(HallNumber: 1),
                       coordinateRepresentation: .cartesian,
                       periodicFollowsDrawUnitCell: true,
                       hasExternalPeriodicBonds: false)
      : nil
    
    let kind: SKStructure.Kind = isPeriodic ? .dnaCrystal : .dna
    return ComposedStructureArchive.hydrateStructure(for: kind,
                                                               fromBase: base,
                                                               periodicDomain: domain,
                                                               proteinRibbon: nil,
                                                               dnaRibbon: ribbon)
  }
  
  // MARK: - Legacy Ribbon Field Decoders
  
  private static func decodeLegacyProteinRibbonFields(from decoder: BinaryDecoder, version: Int) throws -> ProteinRibbonComponent
  {
    let ribbon: ProteinRibbonComponent = ProteinRibbonComponent()
    
    if version >= 3
    {
      let colorSetIdentifier: String = try decoder.decode(String.self)
      ribbon.ribbonColorSet = ProteinRibbonColorSet(rawValue: colorSetIdentifier) ?? .standardAcademic
    }
    
    if version >= 4
    {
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
    }
    
    if version >= 5
    {
      let splineTypeIdentifier: String = try decoder.decode(String.self)
      ribbon.ribbonSplineType = ProteinRibbonSplineType(rawValue: splineTypeIdentifier) ?? .bSpline
      ribbon.ribbonSubdivisionsPerSegment = try decoder.decode(Int.self)
      ribbon.ribbonCrossSectionRingResolution = try decoder.decode(Int.self)
      ribbon.ribbonCoilRadiusScale = try decoder.decode(Double.self)
      ribbon.ribbonWidthClamp = try decoder.decode(Double.self)
      ribbon.ribbonSheetArrowLengthExtent = try decoder.decode(Double.self)
      ribbon.ribbonSheetArrowWingPosition = try decoder.decode(Double.self)
      ribbon.ribbonSheetArrowPeakWidthFactor = try decoder.decode(Double.self)
      ribbon.ribbonNormalSmoothingRadius = try decoder.decode(Int.self)
    }
    
    if version >= 6
    {
      let representationStyleIdentifier: String = try decoder.decode(String.self)
      ribbon.ribbonRepresentationStyle = ProteinRibbonRepresentationStyle(rawValue: representationStyleIdentifier) ?? .default
    }
    else if version >= 4
    {
      ribbon.ribbonRepresentationStyle = ribbon.ribbonAmbientOcclusion ? .fancy : .default
    }
    
    if version >= 7
    {
      let secondaryStructureMethodIdentifier: String = try decoder.decode(String.self)
      ribbon.ribbonSecondaryStructureMethod = ProteinRibbonSecondaryStructureMethod(rawValue: secondaryStructureMethodIdentifier) ?? .stride
    }
    
    if version >= 8
    {
      ribbon.ribbonEdgeCueing = RKEdgeCueing(rawValue: try decoder.decode(Int.self)) ?? .off
      if ribbon.ribbonRepresentationStyle == .fancy && ribbon.ribbonEdgeCueing == .contoursAndHalos
      {
        ribbon.ribbonRepresentationStyle = .illustrative
      }
    }
    else
    {
      ribbon.ribbonEdgeCueing = .off
    }
    
    if version >= 9
    {
      ribbon.drawRibbon = try decoder.decode(Bool.self)
    }
    
    return ribbon
  }
  
  private static func decodeLegacyDNARibbonFields(from decoder: BinaryDecoder, version: Int) throws -> DNARibbonComponent
  {
    let ribbon: DNARibbonComponent = DNARibbonComponent()
    ribbon.ribbonScaleFactor = try decoder.decode(Double.self)
    ribbon.ribbonSubdivisionsPerSegment = try decoder.decode(Int.self)
    ribbon.ribbonCrossSectionRingResolution = try decoder.decode(Int.self)
    ribbon.nucleicAcidBackboneStyle = NucleicAcidBackboneStyle(rawValue: try decoder.decode(Int.self)) ?? .oval
    ribbon.nucleicAcidTraceMode = NucleicAcidTraceMode(rawValue: try decoder.decode(Int.self)) ?? .phosphateMode4
    let legacyRingMode: NucleicAcidRingMode = NucleicAcidRingMode(rawValue: try decoder.decode(Int.self)) ?? .filledPlanes
    let legacyLadderMode: NucleicAcidLadderMode = NucleicAcidLadderMode(rawValue: try decoder.decode(Int.self)) ?? .rungs
    ribbon.nucleicAcidBaseStyle = NucleicAcidBaseStyle.fromLegacy(ringMode: legacyRingMode, ladderMode: legacyLadderMode)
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
    
    if version >= 2
    {
      ribbon.ribbonEdgeCueing = RKEdgeCueing(rawValue: try decoder.decode(Int.self)) ?? .off
    }
    if version >= 3
    {
      ribbon.drawRibbon = try decoder.decode(Bool.self)
    }
    ribbon.recheckRibbonRepresentationStyle()
    return ribbon
  }
  
  // MARK: - Legacy Primitive Decoders (v1 Structure-based & v2 Primitive-based)
  
  private static func decodeLegacyPrimitive(kind: SKStructure.Kind,
                                            shape: PrimitiveShape,
                                            isPeriodic: Bool,
                                            expectedMagic: Int,
                                            from decoder: BinaryDecoder) throws -> Primitive
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    guard readVersionNumber <= LegacyVersion.primitive else
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    let base: Primitive
    if readVersionNumber <= 1
    {
      base = Primitive()
      try decodeLegacyPrimitiveV1(from: decoder, into: base)
    }
    else
    {
      let magicNumber: Int = try decoder.decode(Int.self)
      guard magicNumber == expectedMagic else
      {
        throw BinaryDecodableError.invalidMagicNumber
      }
      base = try Primitive(fromBinary: decoder)
    }
    
    base.primitiveShape = shape
    base.isPeriodicPrimitive = isPeriodic
    return ComposedStructureArchive.hydratePrimitive(for: kind, fromBase: base)
  }
  
  private static func decodeLegacyPrimitiveV1(from decoder: BinaryDecoder, into primitive: Primitive) throws
  {
    let structure: Structure = try Structure(fromBinary: decoder, deferFinalization: true)
    
    primitive.displayName = structure.displayName
    primitive.isVisible = structure.isVisible
    
    primitive.cell = structure.cell
    primitive.periodic = structure.periodic
    primitive.origin = structure.origin
    primitive.scaling = structure.scaling
    primitive.orientation = structure.orientation
    primitive.rotationDelta = structure.rotationDelta
    
    primitive.drawUnitCell = structure.drawUnitCell
    primitive.unitCellScaleFactor = structure.unitCellScaleFactor
    primitive.unitCellDiffuseColor = structure.unitCellDiffuseColor
    primitive.unitCellDiffuseIntensity = structure.unitCellDiffuseIntensity
    primitive.renderLocalAxis = structure.renderLocalAxis

    primitive.authorFirstName = structure.authorFirstName
    primitive.authorMiddleName = structure.authorMiddleName
    primitive.authorLastName = structure.authorLastName
    primitive.authorOrchidID = structure.authorOrchidID
    primitive.authorResearcherID = structure.authorResearcherID
    primitive.authorAffiliationUniversityName = structure.authorAffiliationUniversityName
    primitive.authorAffiliationFacultyName = structure.authorAffiliationFacultyName
    primitive.authorAffiliationInstituteName = structure.authorAffiliationInstituteName
    primitive.authorAffiliationCityName = structure.authorAffiliationCityName
    primitive.authorAffiliationCountryName = structure.authorAffiliationCountryName
    primitive.creationDate = structure.creationDate
    
    primitive.drawAtoms = structure.drawAtoms
    primitive.atomTreeController = structure.atomTreeController
    
    if let legacy: Structure.LegacyPrimitivePayload = structure.legacyPrimitivePayload
    {
      primitive.primitiveTransformationMatrix = legacy.primitiveTransformationMatrix
      primitive.primitiveOrientation = legacy.primitiveOrientation
      primitive.primitiveRotationDelta = legacy.primitiveRotationDelta
      
      primitive.primitiveOpacity = legacy.primitiveOpacity
      primitive.primitiveIsCapped = legacy.primitiveIsCapped
      primitive.primitiveIsFractional = legacy.primitiveIsFractional
      primitive.primitiveNumberOfSides = legacy.primitiveNumberOfSides
      primitive.primitiveThickness = legacy.primitiveThickness
      
      primitive.primitiveHue = legacy.primitiveHue
      primitive.primitiveSaturation = legacy.primitiveSaturation
      primitive.primitiveValue = legacy.primitiveValue
      
      primitive.primitiveSelectionStyle = legacy.primitiveSelectionStyle
      primitive.primitiveSelectionStripesDensity = legacy.primitiveSelectionStripesDensity
      primitive.primitiveSelectionStripesFrequency = legacy.primitiveSelectionStripesFrequency
      primitive.primitiveSelectionWorleyNoise3DFrequency = legacy.primitiveSelectionWorleyNoise3DFrequency
      primitive.primitiveSelectionWorleyNoise3DJitter = legacy.primitiveSelectionWorleyNoise3DJitter
      primitive.primitiveSelectionScaling = legacy.primitiveSelectionScaling
      primitive.primitiveSelectionIntensity = legacy.primitiveSelectionIntensity
      
      primitive.primitiveFrontSideHDR = legacy.primitiveFrontSideHDR
      primitive.primitiveFrontSideHDRExposure = legacy.primitiveFrontSideHDRExposure
      primitive.primitiveFrontSideAmbientColor = legacy.primitiveFrontSideAmbientColor
      primitive.primitiveFrontSideDiffuseColor = legacy.primitiveFrontSideDiffuseColor
      primitive.primitiveFrontSideSpecularColor = legacy.primitiveFrontSideSpecularColor
      primitive.primitiveFrontSideDiffuseIntensity = legacy.primitiveFrontSideDiffuseIntensity
      primitive.primitiveFrontSideAmbientIntensity = legacy.primitiveFrontSideAmbientIntensity
      primitive.primitiveFrontSideSpecularIntensity = legacy.primitiveFrontSideSpecularIntensity
      primitive.primitiveFrontSideShininess = legacy.primitiveFrontSideShininess
      
      primitive.primitiveBackSideHDR = legacy.primitiveBackSideHDR
      primitive.primitiveBackSideHDRExposure = legacy.primitiveBackSideHDRExposure
      primitive.primitiveBackSideAmbientColor = legacy.primitiveBackSideAmbientColor
      primitive.primitiveBackSideDiffuseColor = legacy.primitiveBackSideDiffuseColor
      primitive.primitiveBackSideSpecularColor = legacy.primitiveBackSideSpecularColor
      primitive.primitiveBackSideDiffuseIntensity = legacy.primitiveBackSideDiffuseIntensity
      primitive.primitiveBackSideAmbientIntensity = legacy.primitiveBackSideAmbientIntensity
      primitive.primitiveBackSideSpecularIntensity = legacy.primitiveBackSideSpecularIntensity
      primitive.primitiveBackSideShininess = legacy.primitiveBackSideShininess
    }
  }
  
  // MARK: - Legacy Volumetric Decoders
  
  private static func decodeLegacyVolumetricData(kind: SKStructure.Kind,
                                                 expectedMagic: Int,
                                                 from decoder: BinaryDecoder) throws -> VolumetricData
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    guard readVersionNumber <= LegacyVersion.volumetricSubclass else
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    let magicNumber: Int = try decoder.decode(Int.self)
    guard magicNumber == expectedMagic else
    {
      throw BinaryDecodableError.invalidMagicNumber
    }
    let base: VolumetricData = try VolumetricData(fromBinary: decoder)
    return ComposedStructureArchive.hydrateVolumetricData(for: kind, fromBase: base)
  }
  
  private static func decodeLegacyVolumetricStructure(kind: SKStructure.Kind,
                                                      expectedMagic: Int,
                                                      from decoder: BinaryDecoder) throws -> Structure
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    guard readVersionNumber <= LegacyVersion.volumetricSubclass else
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
    
    let magicNumber: Int = try decoder.decode(Int.self)
    guard magicNumber == expectedMagic else
    {
      throw BinaryDecodableError.invalidMagicNumber
    }
    
    let base: Structure = try Structure(fromBinary: decoder, deferFinalization: true)
    let domain: PeriodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                                coordinateRepresentation: .fractional,
                                                periodicFollowsDrawUnitCell: false,
                                                hasExternalPeriodicBonds: true)
    let grid: VolumetricGridComponent = VolumetricGridComponent(dimensions: dimensions,
                                                                spacing: spacing,
                                                                range: (rangeLow, rangeHigh),
                                                                data: data,
                                                                average: average,
                                                                variance: variance)
    return ComposedStructureArchive.hydrateStructure(for: kind,
                                                               fromBase: base,
                                                               periodicDomain: domain,
                                                               proteinRibbon: nil,
                                                               dnaRibbon: nil,
                                                               volumetricGrid: grid)
  }
}
