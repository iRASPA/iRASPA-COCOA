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
import BinaryCodable
import RenderKit
import SymmetryKit
import SimulationKit
import MathKit

// MARK: - Binary Encodable & Decodable Support

extension Structure
{
  internal struct LegacyObjectFields
  {
    var displayName: String = ""
    var isVisible: Bool = false

    var cell: SKCell = SKCell()
    var periodic: Bool = false
    var origin: SIMD3<Double> = SIMD3<Double>()
    var scaling: SIMD3<Double> = SIMD3<Double>()
    var orientation: simd_quatd = simd_quatd()
    var rotationDelta: Double = 0.0

    var drawUnitCell: Bool = false
    var unitCellScaleFactor: Double = 0.0
    var unitCellDiffuseColor: NSColor = NSColor()
    var unitCellDiffuseIntensity: Double = 0.0

    var renderLocalAxis: RKLocalAxes = RKLocalAxes()

    var authorFirstName: String = ""
    var authorMiddleName: String = ""
    var authorLastName: String = ""
    var authorOrchidID: String = ""
    var authorResearcherID: String = ""
    var authorAffiliationUniversityName: String = ""
    var authorAffiliationFacultyName: String = ""
    var authorAffiliationInstituteName: String = ""
    var authorAffiliationCityName: String = ""
    var authorAffiliationCountryName: String = ""

    var creationDate: Date = Date()
  }

  internal struct DecodedBinaryStructure
  {
    let versionNumber: Int
    let builderData: String
    let builderSelectionIndices: [String: [Int]]
    let legacySpaceGroup: SKSpacegroup?
    let legacyPrimitivePayload: LegacyPrimitivePayload?
    let legacyObjectFields: LegacyObjectFields
    let minimumGridEnergyValue: Float
    let atomTreeController: SKAtomTreeController
    let bondSetController: SKBondSetController
    let adsorptionSurfaceAppearance: AdsorptionSurfaceAppearance
    let atomAppearance: AtomAppearance
    let bondAppearance: BondAppearance
    let atomAnnotation: AtomAnnotationStyle
    let blockingPocketsState: BlockingPocketsState
    let porosity: StructurePorosity
    let metadata: StructureMetadata
  }

  internal func encodeBaseStructure(to encoder: BinaryEncoder)
  {
    let calendar = Calendar.current

    let hasBuilderData = !builderData.isEmpty || !builderSelections.isEmpty
    encoder.encode(hasBuilderData ? Structure.classVersionNumber : 22)

    encoder.encode(frameworkProbeMolecule.rawValue)

    encoder.encode(Double(minimumGridEnergyValue ?? 0.0))

    self.atomTreeController.tag()
    encoder.encode(atomTreeController)

    encoder.encode(drawAtoms)

    encoder.encode(atomRepresentationType.rawValue)
    encoder.encode(atomRepresentationStyle.rawValue)
    encoder.encode(atomForceFieldIdentifier)
    encoder.encode(atomForceFieldOrder.rawValue)
    encoder.encode(atomColorSchemeIdentifier)
    encoder.encode(atomColorSchemeOrder.rawValue)

    encoder.encode(atomSelectionStyle.rawValue)
    encoder.encode(atomSelectionStripesDensity)
    encoder.encode(atomSelectionStripesFrequency)
    encoder.encode(atomSelectionWorleyNoise3DFrequency)
    encoder.encode(atomSelectionWorleyNoise3DJitter)
    encoder.encode(atomSelectionScaling)
    encoder.encode(atomSelectionIntensity)

    encoder.encode(atomHue)
    encoder.encode(atomSaturation)
    encoder.encode(atomValue)
    encoder.encode(atomScaleFactor)

    encoder.encode(atomAmbientOcclusion)
    encoder.encode(atomAmbientOcclusionPatchNumber)
    encoder.encode(atomAmbientOcclusionTextureSize)
    encoder.encode(atomAmbientOcclusionPatchSize)
    encoder.encode(atomHDR)
    encoder.encode(atomHDRExposure)
    encoder.encode(1.0)

    encoder.encode(atomAmbientColor)
    encoder.encode(atomDiffuseColor)
    encoder.encode(atomSpecularColor)
    encoder.encode(atomAmbientIntensity)
    encoder.encode(atomDiffuseIntensity)
    encoder.encode(atomSpecularIntensity)
    encoder.encode(atomShininess)

    encoder.encode(self.atomTextType.rawValue)
    encoder.encode(self.atomTextFont)
    let font: NSFont = NSFont(name: self.atomTextFont, size: 32) ?? NSFont.systemFont(ofSize: 32)
    let fontFamilyName: String = font.familyName ?? "Helvetica"
    let fontMemberName: String = NSFontManager.shared.memberName(of: font) ?? "Regular"
    encoder.encode(fontFamilyName)
    encoder.encode(fontMemberName)
    encoder.encode(self.atomTextScaling)
    encoder.encode(self.atomTextColor)
    encoder.encode(self.atomTextGlowColor)
    encoder.encode(self.atomTextStyle.rawValue)
    encoder.encode(self.atomTextEffect.rawValue)
    encoder.encode(self.atomTextAlignment.rawValue)
    encoder.encode(self.atomTextOffset)

    // encode bonds using tags
    self.bondSetController.tag()
    encoder.encode(self.bondSetController)

    encoder.encode(drawBonds)
    encoder.encode(bondScaleFactor)
    encoder.encode(bondColorMode.rawValue)

    encoder.encode(bondAmbientColor)
    encoder.encode(bondDiffuseColor)
    encoder.encode(bondSpecularColor)
    encoder.encode(bondAmbientIntensity)
    encoder.encode(bondDiffuseIntensity)
    encoder.encode(bondSpecularIntensity)
    encoder.encode(bondShininess)

    encoder.encode(bondHDR)
    encoder.encode(bondHDRExposure)

    encoder.encode(bondSelectionStyle.rawValue)
    encoder.encode(bondSelectionStripesDensity)
    encoder.encode(bondSelectionStripesFrequency)
    encoder.encode(bondSelectionWorleyNoise3DFrequency)
    encoder.encode(bondSelectionWorleyNoise3DJitter)
    encoder.encode(bondSelectionScaling)
    encoder.encode(bondSelectionIntensity)

    encoder.encode(bondHue)
    encoder.encode(bondSaturation)
    encoder.encode(bondValue)

    encoder.encode(bondAmbientOcclusion)

    // adsorption surface
    encoder.encode(self.drawAdsorptionSurface)
    encoder.encode(self.adsorptionSurfaceOpacity)
    encoder.encode(self.adsorptionTransparencyThreshold)
    encoder.encode(self.adsorptionSurfaceIsoValue)
    encoder.encode(Double(self.minimumGridEnergyValue ?? 0.0))

    encoder.encode(self.adsorptionSurfaceRenderingMethod.rawValue)
    encoder.encode(self.adsorptionVolumeTransferFunction.rawValue)
    encoder.encode(self.adsorptionVolumeStepLength)

    encoder.encode(self.encompassingPowerOfTwoCubicGridSize)
    encoder.encode(Int(0))

    encoder.encode(self.adsorptionSurfaceProbeMolecule.rawValue)

    encoder.encode(self.adsorptionSurfaceHue)
    encoder.encode(self.adsorptionSurfaceSaturation)
    encoder.encode(self.adsorptionSurfaceValue)

    encoder.encode(self.adsorptionSurfaceFrontSideHDR)
    encoder.encode(self.adsorptionSurfaceFrontSideHDRExposure)
    encoder.encode(self.adsorptionSurfaceFrontSideAmbientColor)
    encoder.encode(self.adsorptionSurfaceFrontSideDiffuseColor)
    encoder.encode(self.adsorptionSurfaceFrontSideSpecularColor)
    encoder.encode(self.adsorptionSurfaceFrontSideAmbientIntensity)
    encoder.encode(self.adsorptionSurfaceFrontSideDiffuseIntensity)
    encoder.encode(self.adsorptionSurfaceFrontSideSpecularIntensity)
    encoder.encode(self.adsorptionSurfaceFrontSideShininess)

    encoder.encode(self.adsorptionSurfaceBackSideHDR)
    encoder.encode(self.adsorptionSurfaceBackSideHDRExposure)
    encoder.encode(self.adsorptionSurfaceBackSideAmbientColor)
    encoder.encode(self.adsorptionSurfaceBackSideDiffuseColor)
    encoder.encode(self.adsorptionSurfaceBackSideSpecularColor)
    encoder.encode(self.adsorptionSurfaceBackSideAmbientIntensity)
    encoder.encode(self.adsorptionSurfaceBackSideDiffuseIntensity)
    encoder.encode(self.adsorptionSurfaceBackSideSpecularIntensity)
    encoder.encode(self.adsorptionSurfaceBackSideShininess)

    // Structure properties
    encoder.encode(self.structureType.rawValue)
    encoder.encode(self.structureMaterialType)
    encoder.encode(self.structureMass)
    encoder.encode(self.structureDensity)
    encoder.encode(self.structureHeliumVoidFraction)
    encoder.encode(self.structureSpecificVolume)
    encoder.encode(self.structureAccessiblePoreVolume)
    encoder.encode(self.structureVolumetricNitrogenSurfaceArea)
    encoder.encode(self.structureGravimetricNitrogenSurfaceArea)
    encoder.encode(self.structureNumberOfChannelSystems)
    encoder.encode(self.structureNumberOfInaccessiblePockets)
    encoder.encode(self.structureDimensionalityOfPoreSystem)
    encoder.encode(self.structureLargestCavityDiameter)
    encoder.encode(self.structureRestrictingPoreLimitingDiameter)
    encoder.encode(self.structureLargestCavityDiameterAlongAViablePath)

    // Creation
    encoder.encode(self.creationTemperature)
    encoder.encode(self.creationTemperatureScale.rawValue)
    encoder.encode(self.creationPressure)
    encoder.encode(self.creationPressureScale.rawValue)
    encoder.encode(self.creationMethod.rawValue)

    encoder.encode(self.creationUnitCellRelaxationMethod.rawValue)
    encoder.encode(self.creationAtomicPositionsSoftwarePackage)
    encoder.encode(self.creationAtomicPositionsIonsRelaxationAlgorithm.rawValue)
    encoder.encode(self.creationAtomicPositionsIonsRelaxationCheck.rawValue)
    encoder.encode(self.creationAtomicPositionsForcefield)
    encoder.encode(self.creationAtomicPositionsForcefieldDetails)

    encoder.encode(self.creationAtomicChargesSoftwarePackage)
    encoder.encode(self.creationAtomicChargesAlgorithms)
    encoder.encode(self.creationAtomicChargesForcefield)
    encoder.encode(self.creationAtomicChargesForcefieldDetails)

    // Experimental
    encoder.encode(self.experimentalMeasurementRadiation)
    encoder.encode(self.experimentalMeasurementWaveLength)
    encoder.encode(self.experimentalMeasurementThetaMin)
    encoder.encode(self.experimentalMeasurementThetaMax)
    encoder.encode(self.experimentalMeasurementIndexLimitsHmin)
    encoder.encode(self.experimentalMeasurementIndexLimitsHmax)
    encoder.encode(self.experimentalMeasurementIndexLimitsKmin)
    encoder.encode(self.experimentalMeasurementIndexLimitsKmax)
    encoder.encode(self.experimentalMeasurementIndexLimitsLmin)
    encoder.encode(self.experimentalMeasurementIndexLimitsLmax)
    encoder.encode(self.experimentalMeasurementNumberOfSymmetryIndependentReflections)
    encoder.encode(self.experimentalMeasurementSoftware)
    encoder.encode(self.experimentalMeasurementRefinementDetails)
    encoder.encode(self.experimentalMeasurementGoodnessOfFit)
    encoder.encode(self.experimentalMeasurementRFactorGt)
    encoder.encode(self.experimentalMeasurementRFactorAll)

    // Chemical
    encoder.encode(self.chemicalFormulaMoiety)
    encoder.encode(self.chemicalFormulaSum)
    encoder.encode(self.chemicalNameSystematic)
    encoder.encode(self.cellFormulaUnitsZ)

    // Citation
    encoder.encode(self.citationArticleTitle)
    encoder.encode(self.citationJournalTitle)
    encoder.encode(self.citationAuthors)
    encoder.encode(self.citationJournalVolume)
    encoder.encode(self.citationJournalNumber)
    encoder.encode(self.citationJournalPageNumbers)
    encoder.encode(self.citationDOI)
    encoder.encode(UInt16(calendar.component(.day, from: self.citationPublicationDate)))
    encoder.encode(UInt16(calendar.component(.month, from: self.citationPublicationDate)))
    encoder.encode(UInt32(calendar.component(.year, from: self.citationPublicationDate)))
    encoder.encode(self.citationDatebaseCodes)

    encoder.encode(Int(0x6f6b6182))

    encoder.encode(self.atomEdgeCueing.rawValue)

    encoder.encode(self.blockingPockets.count)
    for blockingPocket in self.blockingPockets
    {
      encoder.encode(blockingPocket)
    }
    encoder.encode(self.drawBlockingPockets)
    encoder.encode(self.applyBlockingPockets)

    encoder.encode(self.blockingPocketsFrontSideHDR)
    encoder.encode(self.blockingPocketsFrontSideHDRExposure)
    encoder.encode(self.blockingPocketsFrontSideAmbientColor)
    encoder.encode(self.blockingPocketsFrontSideDiffuseColor)
    encoder.encode(self.blockingPocketsFrontSideSpecularColor)
    encoder.encode(self.blockingPocketsFrontSideAmbientIntensity)
    encoder.encode(self.blockingPocketsFrontSideDiffuseIntensity)
    encoder.encode(self.blockingPocketsFrontSideSpecularIntensity)
    encoder.encode(self.blockingPocketsFrontSideShininess)

    encoder.encode(self.structureVolumetricWellSurfaceArea)
    encoder.encode(self.structureGravimetricWellSurfaceArea)

    encoder.encode(self.structureVolumetricGeometricSurfaceArea)
    encoder.encode(self.structureGravimetricGeometricSurfaceArea)

    encoder.encode(self.frameworkProbeEpsilon)
    encoder.encode(self.frameworkProbeSigma)

    encoder.encode(self.adsorptionSurfaceProbeEpsilon)
    encoder.encode(self.adsorptionSurfaceProbeSigma)

    encoder.encode(self.structureVolumetricVanDerWaalsGeometricSurfaceArea)
    encoder.encode(self.structureGravimetricVanDerWaalsGeometricSurfaceArea)

    encoder.encode(self.structureWindow1Size)
    encoder.encode(self.structureWindow2Size)
    encoder.encode(self.structureWindow3Size)
    encoder.encode(self.structureWindow1RingAtoms)
    encoder.encode(self.structureWindow2RingAtoms)
    encoder.encode(self.structureWindow3RingAtoms)

    encoder.encode(self.blockingPocketProbeMolecule.rawValue)
    encoder.encode(self.blockingPocketProbeEpsilon)
    encoder.encode(self.blockingPocketProbeSigma)

    encoder.encode(self.structureRestrictingPoreLimitingDiameter2)
    encoder.encode(self.structureLargestCavityDiameterAlongAViablePath2)

    if hasBuilderData
    {
      encoder.encode(builderData)
      let indices = (try? JSONEncoder().encode(builderSelectionIndices)) ?? Data()
      encoder.encode(String(decoding: indices, as: UTF8.self))
    }
    super.binaryEncode(to: encoder)
  }

  internal static func decodeBinaryStructure(from decoder: BinaryDecoder) throws -> DecodedBinaryStructure
  {
    let calendar = Calendar.current
    var components = DateComponents()
    components.era = 1
    components.quarter = 0
    components.hour = 0
    components.minute = 0
    components.second = 0

    var legacyFields = LegacyObjectFields()
    var decodedLegacySpaceGroup: SKSpacegroup? = nil
    var decodedLegacyPrimitivePayload: LegacyPrimitivePayload? = nil

    let readVersionNumber: Int = try decoder.decode(Int.self)
    if readVersionNumber > Structure.classVersionNumber
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }

    if readVersionNumber < 9
    {
      legacyFields.displayName = try decoder.decode(String.self)
      legacyFields.isVisible = try decoder.decode(Bool.self)

      let number = try decoder.decode(Int.self)
      decodedLegacySpaceGroup = SKSpacegroup(HallNumber: number)

      legacyFields.cell = try decoder.decode(SKCell.self)
      legacyFields.periodic = try decoder.decode(Bool.self)
      legacyFields.origin = try decoder.decode(SIMD3<Double>.self)
      legacyFields.scaling = try decoder.decode(SIMD3<Double>.self)
      legacyFields.orientation = try decoder.decode(simd_quatd.self)
      legacyFields.rotationDelta = try decoder.decode(Double.self)

      if readVersionNumber >= 2 // introduced in version 2
      {
        var legacyPrimitive: LegacyPrimitivePayload = LegacyPrimitivePayload()
        legacyPrimitive.primitiveTransformationMatrix = try decoder.decode(double3x3.self)
        legacyPrimitive.primitiveOrientation = try decoder.decode(simd_quatd.self)
        legacyPrimitive.primitiveRotationDelta = try decoder.decode(Double.self)

        legacyPrimitive.primitiveOpacity = try decoder.decode(Double.self)
        legacyPrimitive.primitiveIsCapped = try decoder.decode(Bool.self)
        legacyPrimitive.primitiveIsFractional = try decoder.decode(Bool.self)
        legacyPrimitive.primitiveNumberOfSides = try decoder.decode(Int.self)
        legacyPrimitive.primitiveThickness = try decoder.decode(Double.self)

        if readVersionNumber >= 6 // introduced in version 6
        {
          legacyPrimitive.primitiveHue = try decoder.decode(Double.self)
          legacyPrimitive.primitiveSaturation = try decoder.decode(Double.self)
          legacyPrimitive.primitiveValue = try decoder.decode(Double.self)

          guard let primitiveSelectionStyle = RKSelectionStyle(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
          legacyPrimitive.primitiveSelectionStyle = primitiveSelectionStyle
          legacyPrimitive.primitiveSelectionStripesDensity = try decoder.decode(Double.self)
          legacyPrimitive.primitiveSelectionStripesFrequency = try decoder.decode(Double.self)
          legacyPrimitive.primitiveSelectionWorleyNoise3DFrequency = try decoder.decode(Double.self)
          legacyPrimitive.primitiveSelectionWorleyNoise3DJitter = try decoder.decode(Double.self)
          legacyPrimitive.primitiveSelectionScaling = try decoder.decode(Double.self)
          legacyPrimitive.primitiveSelectionIntensity = try decoder.decode(Double.self)
        }

        legacyPrimitive.primitiveFrontSideHDR = try decoder.decode(Bool.self)
        legacyPrimitive.primitiveFrontSideHDRExposure = try decoder.decode(Double.self)
        legacyPrimitive.primitiveFrontSideAmbientColor = try decoder.decode(NSColor.self)
        legacyPrimitive.primitiveFrontSideDiffuseColor = try decoder.decode(NSColor.self)
        legacyPrimitive.primitiveFrontSideSpecularColor = try decoder.decode(NSColor.self)
        legacyPrimitive.primitiveFrontSideDiffuseIntensity = try decoder.decode(Double.self)
        legacyPrimitive.primitiveFrontSideAmbientIntensity = try decoder.decode(Double.self)
        legacyPrimitive.primitiveFrontSideSpecularIntensity = try decoder.decode(Double.self)
        legacyPrimitive.primitiveFrontSideShininess = try decoder.decode(Double.self)

        legacyPrimitive.primitiveBackSideHDR = try decoder.decode(Bool.self)
        legacyPrimitive.primitiveBackSideHDRExposure = try decoder.decode(Double.self)
        legacyPrimitive.primitiveBackSideAmbientColor = try decoder.decode(NSColor.self)
        legacyPrimitive.primitiveBackSideDiffuseColor = try decoder.decode(NSColor.self)
        legacyPrimitive.primitiveBackSideSpecularColor = try decoder.decode(NSColor.self)
        legacyPrimitive.primitiveBackSideDiffuseIntensity = try decoder.decode(Double.self)
        legacyPrimitive.primitiveBackSideAmbientIntensity = try decoder.decode(Double.self)
        legacyPrimitive.primitiveBackSideSpecularIntensity = try decoder.decode(Double.self)
        legacyPrimitive.primitiveBackSideShininess = try decoder.decode(Double.self)
        decodedLegacyPrimitivePayload = legacyPrimitive
      }
    }

    var decodedAtomAppearance: AtomAppearance = AtomAppearance()
    var decodedBondAppearance: BondAppearance = BondAppearance()
    var decodedAtomAnnotation: AtomAnnotationStyle = AtomAnnotationStyle()
    var decodedBlockingPockets: BlockingPocketsState = BlockingPocketsState()
    var decodedPorosity: StructurePorosity = StructurePorosity()
    var decodedMetadata: StructureMetadata = StructureMetadata()

    if readVersionNumber >= 3 // introduced in version 3
    {
      guard let frameworkProbeMolecule = Structure.ProbeMolecule(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
      decodedPorosity.frameworkProbeMolecule = frameworkProbeMolecule
    }

    var decodedMinimumGridEnergyValue: Float = Float(try decoder.decode(Double.self))

    let decodedAtomTreeController: SKAtomTreeController = try decoder.decode(SKAtomTreeController.self)
    decodedAtomTreeController.tag()

    decodedAtomAppearance.drawAtoms = try decoder.decode(Bool.self)

    guard let atomRepresentationType = RepresentationType(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedAtomAppearance.atomRepresentationType = atomRepresentationType
    guard let atomRepresentationStyle = RepresentationStyle(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedAtomAppearance.atomRepresentationStyle = atomRepresentationStyle
    decodedAtomAppearance.atomForceFieldIdentifier = try decoder.decode(String.self)
    guard let atomForceFieldOrder = SKForceFieldSets.ForceFieldOrder(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedAtomAppearance.atomForceFieldOrder = atomForceFieldOrder
    decodedAtomAppearance.atomColorSchemeIdentifier = try decoder.decode(String.self)
    guard let atomColorOrder = SKColorSets.ColorOrder(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedAtomAppearance.atomColorSchemeOrder = atomColorOrder

    guard let atomSelectionStyle = RKSelectionStyle(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedAtomAppearance.atomSelectionStyle = atomSelectionStyle
    decodedAtomAppearance.atomSelectionStripesDensity = try decoder.decode(Double.self)
    decodedAtomAppearance.atomSelectionStripesFrequency = try decoder.decode(Double.self)
    decodedAtomAppearance.atomSelectionWorleyNoise3DFrequency = try decoder.decode(Double.self)
    decodedAtomAppearance.atomSelectionWorleyNoise3DJitter = try decoder.decode(Double.self)
    decodedAtomAppearance.atomSelectionScaling = try decoder.decode(Double.self)
    decodedAtomAppearance.atomSelectionIntensity = try decoder.decode(Double.self)

    decodedAtomAppearance.atomHue = try decoder.decode(Double.self)
    decodedAtomAppearance.atomSaturation = try decoder.decode(Double.self)
    decodedAtomAppearance.atomValue = try decoder.decode(Double.self)
    decodedAtomAppearance.atomScaleFactor = try decoder.decode(Double.self)

    decodedAtomAppearance.atomAmbientOcclusion = try decoder.decode(Bool.self)
    decodedAtomAppearance.atomAmbientOcclusionPatchNumber = try decoder.decode(Int.self)
    decodedAtomAppearance.atomAmbientOcclusionTextureSize = try decoder.decode(Int.self)
    decodedAtomAppearance.atomAmbientOcclusionPatchSize = try decoder.decode(Int.self)

    decodedAtomAppearance.atomHDR = try decoder.decode(Bool.self)
    decodedAtomAppearance.atomHDRExposure = try decoder.decode(Double.self)
    let _ = try decoder.decode(Double.self)

    decodedAtomAppearance.atomAmbientColor = try decoder.decode(NSColor.self)
    decodedAtomAppearance.atomDiffuseColor = try decoder.decode(NSColor.self)
    decodedAtomAppearance.atomSpecularColor = try decoder.decode(NSColor.self)
    decodedAtomAppearance.atomAmbientIntensity = try decoder.decode(Double.self)
    decodedAtomAppearance.atomDiffuseIntensity = try decoder.decode(Double.self)
    decodedAtomAppearance.atomSpecularIntensity = try decoder.decode(Double.self)
    decodedAtomAppearance.atomShininess = try decoder.decode(Double.self)

    guard let atomTextType = RKTextType(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedAtomAnnotation.atomTextType = atomTextType
    decodedAtomAnnotation.atomTextFont = try decoder.decode(String.self)
    if readVersionNumber >= 7 // introduced in version 7
    {
      let fontFamilyName: String = try decoder.decode(String.self)
      let fontMemberName: String = try decoder.decode(String.self)
      decodedAtomAnnotation.atomTextFont = NSFontManager.shared.font(familyName: fontFamilyName, memberName: fontMemberName) ?? "Helvetica"
    }
    decodedAtomAnnotation.atomTextScaling = try decoder.decode(Double.self)
    decodedAtomAnnotation.atomTextColor = try decoder.decode(NSColor.self)
    decodedAtomAnnotation.atomTextGlowColor = try decoder.decode(NSColor.self)
    guard let atomTextStyle = RKTextStyle(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedAtomAnnotation.atomTextStyle = atomTextStyle
    guard let atomTextEffect = RKTextEffect(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedAtomAnnotation.atomTextEffect = atomTextEffect
    guard let atomTextAlignment = RKTextAlignment(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedAtomAnnotation.atomTextAlignment = atomTextAlignment
    decodedAtomAnnotation.atomTextOffset = try decoder.decode(SIMD3<Double>.self)

    let decodedBondSetController: SKBondSetController = try decoder.decode(SKBondSetController.self)
    decodedBondSetController.restoreBonds(atomTreeController: decodedAtomTreeController)
    decodedBondSetController.tag()

    decodedBondAppearance.drawBonds = try decoder.decode(Bool.self)
    decodedBondAppearance.bondScaleFactor = try decoder.decode(Double.self)
    guard let bondColorMode = RKBondColorMode(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedBondAppearance.bondColorMode = bondColorMode

    decodedBondAppearance.bondAmbientColor = try decoder.decode(NSColor.self)
    decodedBondAppearance.bondDiffuseColor = try decoder.decode(NSColor.self)
    decodedBondAppearance.bondSpecularColor = try decoder.decode(NSColor.self)
    decodedBondAppearance.bondAmbientIntensity = try decoder.decode(Double.self)
    decodedBondAppearance.bondDiffuseIntensity = try decoder.decode(Double.self)
    decodedBondAppearance.bondSpecularIntensity = try decoder.decode(Double.self)
    decodedBondAppearance.bondShininess = try decoder.decode(Double.self)

    decodedBondAppearance.bondHDR = try decoder.decode(Bool.self)
    decodedBondAppearance.bondHDRExposure = try decoder.decode(Double.self)

    if readVersionNumber >= 5 // introduced in version 5
    {
      guard let bondSelectionStyle = RKSelectionStyle(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
      decodedBondAppearance.bondSelectionStyle = bondSelectionStyle
      decodedBondAppearance.bondSelectionStripesDensity = try decoder.decode(Double.self)
      decodedBondAppearance.bondSelectionStripesFrequency = try decoder.decode(Double.self)
      decodedBondAppearance.bondSelectionWorleyNoise3DFrequency = try decoder.decode(Double.self)
      decodedBondAppearance.bondSelectionWorleyNoise3DJitter = try decoder.decode(Double.self)
      decodedBondAppearance.bondSelectionScaling = try decoder.decode(Double.self)
    }
    decodedBondAppearance.bondSelectionIntensity = try decoder.decode(Double.self)

    decodedBondAppearance.bondHue = try decoder.decode(Double.self)
    decodedBondAppearance.bondSaturation = try decoder.decode(Double.self)
    decodedBondAppearance.bondValue = try decoder.decode(Double.self)

    decodedBondAppearance.bondAmbientOcclusion = try decoder.decode(Bool.self)

    // unit cell
    if readVersionNumber <= 8
    {
      legacyFields.drawUnitCell = try decoder.decode(Bool.self)
      legacyFields.unitCellScaleFactor = try decoder.decode(Double.self)
      legacyFields.unitCellDiffuseColor = try decoder.decode(NSColor.self)
      legacyFields.unitCellDiffuseIntensity = try decoder.decode(Double.self)
    }

    // local axes
    if readVersionNumber == 8
    {
      legacyFields.renderLocalAxis = try decoder.decode(RKLocalAxes.self)
    }

    // adsorption surface
    let appearance: AdsorptionSurfaceAppearance = AdsorptionSurfaceAppearance(defaultTransferFunction: .RASPA_PES)
    appearance.drawAdsorptionSurface = try decoder.decode(Bool.self)
    appearance.adsorptionSurfaceOpacity = try decoder.decode(Double.self)

    if readVersionNumber >= 10 // introduced in version 10
    {
      appearance.adsorptionTransparencyThreshold = try decoder.decode(Double.self)
    }

    appearance.adsorptionSurfaceIsoValue = try decoder.decode(Double.self)
    decodedMinimumGridEnergyValue = Float(try decoder.decode(Double.self))

    if readVersionNumber >= 9 // introduced in version 9
    {
      guard let adsorptionSurfaceRenderingMethod = RKEnergySurfaceType(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
      appearance.adsorptionSurfaceRenderingMethod = adsorptionSurfaceRenderingMethod
      guard let adsorptionVolumeTransferFunction = RKPredefinedVolumeRenderingTransferFunction(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
      appearance.adsorptionVolumeTransferFunction = adsorptionVolumeTransferFunction
      appearance.adsorptionVolumeStepLength = try decoder.decode(Double.self)
    }

    if readVersionNumber <= 9
    {
      let _: Int = try decoder.decode(Int.self) // adsorptionSurfaceSize
    }
    else
    {
      appearance.encompassingPowerOfTwoCubicGridSize = try decoder.decode(Int.self)
    }
    let _: Int = try decoder.decode(Int.self) // numberOfTriangles

    guard let probeMolecule = Structure.ProbeMolecule(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    appearance.adsorptionSurfaceProbeMolecule = probeMolecule

    if readVersionNumber >= 6 // introduced in version 6
    {
      appearance.adsorptionSurfaceHue = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceSaturation = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceValue = try decoder.decode(Double.self)
    }

    appearance.adsorptionSurfaceFrontSideHDR = try decoder.decode(Bool.self)
    appearance.adsorptionSurfaceFrontSideHDRExposure = try decoder.decode(Double.self)
    appearance.adsorptionSurfaceFrontSideAmbientColor = try decoder.decode(NSColor.self)
    appearance.adsorptionSurfaceFrontSideDiffuseColor = try decoder.decode(NSColor.self)
    appearance.adsorptionSurfaceFrontSideSpecularColor = try decoder.decode(NSColor.self)
    appearance.adsorptionSurfaceFrontSideAmbientIntensity = try decoder.decode(Double.self)
    appearance.adsorptionSurfaceFrontSideDiffuseIntensity = try decoder.decode(Double.self)
    appearance.adsorptionSurfaceFrontSideSpecularIntensity = try decoder.decode(Double.self)
    appearance.adsorptionSurfaceFrontSideShininess = try decoder.decode(Double.self)

    appearance.adsorptionSurfaceBackSideHDR = try decoder.decode(Bool.self)
    appearance.adsorptionSurfaceBackSideHDRExposure = try decoder.decode(Double.self)
    appearance.adsorptionSurfaceBackSideAmbientColor = try decoder.decode(NSColor.self)
    appearance.adsorptionSurfaceBackSideDiffuseColor = try decoder.decode(NSColor.self)
    appearance.adsorptionSurfaceBackSideSpecularColor = try decoder.decode(NSColor.self)
    appearance.adsorptionSurfaceBackSideAmbientIntensity = try decoder.decode(Double.self)
    appearance.adsorptionSurfaceBackSideDiffuseIntensity = try decoder.decode(Double.self)
    appearance.adsorptionSurfaceBackSideSpecularIntensity = try decoder.decode(Double.self)
    appearance.adsorptionSurfaceBackSideShininess = try decoder.decode(Double.self)

    // Structure properties
    guard let structureType = StructureType(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedPorosity.structureType = structureType
    let decodedMaterialType: String = try decoder.decode(String.self)
    decodedPorosity.structureMaterialType = SKStructure.MaterialType.fromDisplayName(decodedMaterialType)?.displayName ?? decodedMaterialType
    decodedPorosity.structureMass = try decoder.decode(Double.self)
    decodedPorosity.structureDensity = try decoder.decode(Double.self)
    decodedPorosity.structureHeliumVoidFraction = try decoder.decode(Double.self)
    decodedPorosity.structureSpecificVolume = try decoder.decode(Double.self)
    decodedPorosity.structureAccessiblePoreVolume = try decoder.decode(Double.self)
    decodedPorosity.structureVolumetricNitrogenSurfaceArea = try decoder.decode(Double.self)
    decodedPorosity.structureGravimetricNitrogenSurfaceArea = try decoder.decode(Double.self)
    decodedPorosity.structureNumberOfChannelSystems = try decoder.decode(Int.self)
    decodedPorosity.structureNumberOfInaccessiblePockets = try decoder.decode(Int.self)
    decodedPorosity.structureDimensionalityOfPoreSystem = try decoder.decode(Int.self)
    decodedPorosity.structureLargestCavityDiameter = try decoder.decode(Double.self)
    decodedPorosity.structureRestrictingPoreLimitingDiameter = try decoder.decode(Double.self)
    decodedPorosity.structureLargestCavityDiameterAlongAViablePath = try decoder.decode(Double.self)

    if readVersionNumber < 9
    {
      // Info
      legacyFields.authorFirstName = try decoder.decode(String.self)
      legacyFields.authorMiddleName = try decoder.decode(String.self)
      legacyFields.authorLastName = try decoder.decode(String.self)
      legacyFields.authorOrchidID = try decoder.decode(String.self)
      legacyFields.authorResearcherID = try decoder.decode(String.self)
      legacyFields.authorAffiliationUniversityName = try decoder.decode(String.self)
      legacyFields.authorAffiliationFacultyName = try decoder.decode(String.self)
      legacyFields.authorAffiliationInstituteName = try decoder.decode(String.self)
      legacyFields.authorAffiliationCityName = try decoder.decode(String.self)
      legacyFields.authorAffiliationCountryName = try decoder.decode(String.self)

      // Creation
      components.day = Int(try decoder.decode(UInt16.self))
      components.month = Int(try decoder.decode(UInt16.self))
      components.year = Int(try decoder.decode(UInt32.self))
      legacyFields.creationDate = calendar.date(from: components) ?? Date()
    }
    decodedMetadata.creationTemperature = try decoder.decode(String.self)
    guard let creationTemperatureScale = TemperatureScale(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedMetadata.creationTemperatureScale = creationTemperatureScale
    decodedMetadata.creationPressure = try decoder.decode(String.self)
    guard let creationPressureScale = PressureScale(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedMetadata.creationPressureScale = creationPressureScale
    guard let creationMethod = CreationMethod(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedMetadata.creationMethod = creationMethod

    guard let creationUnitCellRelaxationMethod = UnitCellRelaxationMethod(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedMetadata.creationUnitCellRelaxationMethod = creationUnitCellRelaxationMethod
    decodedMetadata.creationAtomicPositionsSoftwarePackage = try decoder.decode(String.self)
    guard let creationAtomicPositionsIonsRelaxationAlgorithm = IonsRelaxationAlgorithm(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedMetadata.creationAtomicPositionsIonsRelaxationAlgorithm = creationAtomicPositionsIonsRelaxationAlgorithm
    guard let creationAtomicPositionsIonsRelaxationCheck = IonsRelaxationCheck(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
    decodedMetadata.creationAtomicPositionsIonsRelaxationCheck = creationAtomicPositionsIonsRelaxationCheck
    decodedMetadata.creationAtomicPositionsForcefield = try decoder.decode(String.self)
    decodedMetadata.creationAtomicPositionsForcefieldDetails = try decoder.decode(String.self)

    decodedMetadata.creationAtomicChargesSoftwarePackage = try decoder.decode(String.self)
    decodedMetadata.creationAtomicChargesAlgorithms = try decoder.decode(String.self)
    decodedMetadata.creationAtomicChargesForcefield = try decoder.decode(String.self)
    decodedMetadata.creationAtomicChargesForcefieldDetails = try decoder.decode(String.self)

    // Experimental
    decodedMetadata.experimentalMeasurementRadiation = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementWaveLength = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementThetaMin = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementThetaMax = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementIndexLimitsHmin = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementIndexLimitsHmax = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementIndexLimitsKmin = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementIndexLimitsKmax = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementIndexLimitsLmin = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementIndexLimitsLmax = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementNumberOfSymmetryIndependentReflections = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementSoftware = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementRefinementDetails = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementGoodnessOfFit = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementRFactorGt = try decoder.decode(String.self)
    decodedMetadata.experimentalMeasurementRFactorAll = try decoder.decode(String.self)

    // Chemical
    decodedMetadata.chemicalFormulaMoiety = try decoder.decode(String.self)
    decodedMetadata.chemicalFormulaSum = try decoder.decode(String.self)
    decodedMetadata.chemicalNameSystematic = try decoder.decode(String.self)
    decodedMetadata.cellFormulaUnitsZ = try decoder.decode(Int.self)

    // Citation
    decodedMetadata.citationArticleTitle = try decoder.decode(String.self)
    decodedMetadata.citationJournalTitle = try decoder.decode(String.self)
    decodedMetadata.citationAuthors = try decoder.decode(String.self)
    decodedMetadata.citationJournalVolume = try decoder.decode(String.self)
    decodedMetadata.citationJournalNumber = try decoder.decode(String.self)
    decodedMetadata.citationJournalPageNumbers = try decoder.decode(String.self)
    decodedMetadata.citationDOI = try decoder.decode(String.self)
    components.day = Int(try decoder.decode(UInt16.self))
    components.month = Int(try decoder.decode(UInt16.self))
    components.year = Int(try decoder.decode(UInt32.self))
    decodedMetadata.citationPublicationDate = calendar.date(from: components) ?? Date()
    decodedMetadata.citationDatebaseCodes = try decoder.decode(String.self)

    if readVersionNumber >= 9
    {
      let magicNumber = try decoder.decode(Int.self)
      if magicNumber != Int(0x6f6b6182)
      {
        throw BinaryDecodableError.invalidMagicNumber
      }

      if readVersionNumber >= 11 // introduced in version 11
      {
        decodedAtomAppearance.atomEdgeCueing = RKEdgeCueing(rawValue: try decoder.decode(Int.self)) ?? .off
      }

      if readVersionNumber >= 12 // introduced in version 12
      {
        let numberOfBlockingPockets: Int = try decoder.decode(Int.self)
        decodedBlockingPockets.blockingPockets = []
        decodedBlockingPockets.blockingPockets.reserveCapacity(max(0, numberOfBlockingPockets))
        for _ in 0..<max(0, numberOfBlockingPockets)
        {
          decodedBlockingPockets.blockingPockets.append(try decoder.decode(SIMD4<Double>.self))
        }
        decodedBlockingPockets.drawBlockingPockets = try decoder.decode(Bool.self)
        decodedBlockingPockets.applyBlockingPockets = try decoder.decode(Bool.self)

        decodedBlockingPockets.blockingPocketsFrontSideHDR = try decoder.decode(Bool.self)
        decodedBlockingPockets.blockingPocketsFrontSideHDRExposure = try decoder.decode(Double.self)
        decodedBlockingPockets.blockingPocketsFrontSideAmbientColor = try decoder.decode(NSColor.self)
        decodedBlockingPockets.blockingPocketsFrontSideDiffuseColor = try decoder.decode(NSColor.self)
        decodedBlockingPockets.blockingPocketsFrontSideSpecularColor = try decoder.decode(NSColor.self)
        decodedBlockingPockets.blockingPocketsFrontSideAmbientIntensity = try decoder.decode(Double.self)
        decodedBlockingPockets.blockingPocketsFrontSideDiffuseIntensity = try decoder.decode(Double.self)
        decodedBlockingPockets.blockingPocketsFrontSideSpecularIntensity = try decoder.decode(Double.self)
        decodedBlockingPockets.blockingPocketsFrontSideShininess = try decoder.decode(Double.self)
      }

      if readVersionNumber >= 13 // introduced in version 13
      {
        decodedPorosity.structureVolumetricWellSurfaceArea = try decoder.decode(Double.self)
        decodedPorosity.structureGravimetricWellSurfaceArea = try decoder.decode(Double.self)
      }

      if readVersionNumber >= 14 // introduced in version 14
      {
        decodedPorosity.structureVolumetricGeometricSurfaceArea = try decoder.decode(Double.self)
        decodedPorosity.structureGravimetricGeometricSurfaceArea = try decoder.decode(Double.self)
      }

      if readVersionNumber >= 15 // introduced in version 15
      {
        decodedPorosity.frameworkProbeEpsilon = try decoder.decode(Double.self)
        decodedPorosity.frameworkProbeSigma = try decoder.decode(Double.self)
      }

      if readVersionNumber >= 16 // introduced in version 16
      {
        appearance.adsorptionSurfaceProbeEpsilon = try decoder.decode(Double.self)
        appearance.adsorptionSurfaceProbeSigma = try decoder.decode(Double.self)
      }

      if readVersionNumber >= 17 // introduced in version 17
      {
        decodedPorosity.structureVolumetricVanDerWaalsGeometricSurfaceArea = try decoder.decode(Double.self)
        decodedPorosity.structureGravimetricVanDerWaalsGeometricSurfaceArea = try decoder.decode(Double.self)
      }

      if readVersionNumber >= 18 // introduced in version 18
      {
        decodedPorosity.structureWindow1Size = try decoder.decode(SIMD2<Double>.self)
        decodedPorosity.structureWindow2Size = try decoder.decode(SIMD2<Double>.self)
        decodedPorosity.structureWindow3Size = try decoder.decode(SIMD2<Double>.self)
      }

      if readVersionNumber >= 19 // introduced in version 19
      {
        decodedPorosity.structureWindow1RingAtoms = try decoder.decode(Int.self)
        decodedPorosity.structureWindow2RingAtoms = try decoder.decode(Int.self)
        decodedPorosity.structureWindow3RingAtoms = try decoder.decode(Int.self)
      }

      if readVersionNumber >= 20 // introduced in version 20
      {
        decodedBlockingPockets.blockingPocketProbeMolecule = ProbeMolecule(rawValue: try decoder.decode(Int.self)) ?? .helium
      }

      if readVersionNumber >= 21 // introduced in version 21
      {
        decodedBlockingPockets.blockingPocketProbeEpsilon = try decoder.decode(Double.self)
        decodedBlockingPockets.blockingPocketProbeSigma = try decoder.decode(Double.self)
      }

      if readVersionNumber >= 22 // introduced in version 22
      {
        decodedPorosity.structureRestrictingPoreLimitingDiameter2 = try decoder.decode(Double.self)
        decodedPorosity.structureLargestCavityDiameterAlongAViablePath2 = try decoder.decode(Double.self)
      }
    }

    var builderData = ""
    var indices: [String: [Int]] = [:]
    if readVersionNumber >= 23
    {
      builderData = try decoder.decode(String.self)
      let json = try decoder.decode(String.self)
      indices = try JSONDecoder().decode([String: [Int]].self, from: Data(json.utf8))
    }
    return DecodedBinaryStructure(
      versionNumber: readVersionNumber,
      builderData: builderData,
      builderSelectionIndices: indices,
      legacySpaceGroup: decodedLegacySpaceGroup,
      legacyPrimitivePayload: decodedLegacyPrimitivePayload,
      legacyObjectFields: legacyFields,
      minimumGridEnergyValue: decodedMinimumGridEnergyValue,
      atomTreeController: decodedAtomTreeController,
      bondSetController: decodedBondSetController,
      adsorptionSurfaceAppearance: appearance,
      atomAppearance: decodedAtomAppearance,
      bondAppearance: decodedBondAppearance,
      atomAnnotation: decodedAtomAnnotation,
      blockingPocketsState: decodedBlockingPockets,
      porosity: decodedPorosity,
      metadata: decodedMetadata
    )
  }

  internal func applyLegacyObjectFields(_ fields: LegacyObjectFields)
  {
    self.displayName = fields.displayName
    self.isVisible = fields.isVisible

    self.cell = fields.cell
    self.periodic = fields.periodic
    self.origin = fields.origin
    self.scaling = fields.scaling
    self.orientation = fields.orientation
    self.rotationDelta = fields.rotationDelta

    self.drawUnitCell = fields.drawUnitCell
    self.unitCellScaleFactor = fields.unitCellScaleFactor
    self.unitCellDiffuseColor = fields.unitCellDiffuseColor
    self.unitCellDiffuseIntensity = fields.unitCellDiffuseIntensity

    self.renderLocalAxis = fields.renderLocalAxis

    self.authorFirstName = fields.authorFirstName
    self.authorMiddleName = fields.authorMiddleName
    self.authorLastName = fields.authorLastName
    self.authorOrchidID = fields.authorOrchidID
    self.authorResearcherID = fields.authorResearcherID
    self.authorAffiliationUniversityName = fields.authorAffiliationUniversityName
    self.authorAffiliationFacultyName = fields.authorAffiliationFacultyName
    self.authorAffiliationInstituteName = fields.authorAffiliationInstituteName
    self.authorAffiliationCityName = fields.authorAffiliationCityName
    self.authorAffiliationCountryName = fields.authorAffiliationCountryName

    self.creationDate = fields.creationDate
  }

  internal func finalizeBinaryDecode(versionNumber readVersionNumber: Int)
  {
    if readVersionNumber < 15, let parameters = frameworkProbeMolecule.namedParameters
    {
      self.frameworkProbeEpsilon = parameters.x
      self.frameworkProbeSigma = parameters.y
    }

    if readVersionNumber < 16, let parameters = adsorptionSurfaceProbeMolecule.namedParameters
    {
      self.adsorptionSurfaceProbeEpsilon = parameters.x
      self.adsorptionSurfaceProbeSigma = parameters.y
    }

    if readVersionNumber < 21, let parameters = blockingPocketProbeMolecule.namedParameters
    {
      self.blockingPocketProbeEpsilon = parameters.x
      self.blockingPocketProbeSigma = parameters.y
    }

    // Reapplying the style resets the cueing and visibility toggles along with the rest of the material,
    // so what the document explicitly recorded is put back. A document from before cueing was recorded
    // keeps what the style derives, which leaves an old Fancy structure without cues.
    let archivedDrawAtoms: Bool = self.drawAtoms
    let archivedDrawBonds: Bool = self.drawBonds
    let archivedAtomEdgeCueing: RKEdgeCueing = self.atomEdgeCueing
    self.setRepresentationStyle(style: self.atomRepresentationStyle)
    self.drawAtoms = archivedDrawAtoms
    self.drawBonds = archivedDrawBonds
    if readVersionNumber >= 11
    {
      self.atomEdgeCueing = archivedAtomEdgeCueing
      // Fancy carried the cues before QuteMol was split off from it, so the two recorded together name
      // what is now QuteMol
      if self.atomRepresentationStyle == .fancy && archivedAtomEdgeCueing == .contoursAndHalos
      {
        self.atomRepresentationStyle = .quteMol
      }
    }

    if readVersionNumber <= 4
    {
      self.expandSymmetry()
      self.reComputeBonds()
    }
  }
}
