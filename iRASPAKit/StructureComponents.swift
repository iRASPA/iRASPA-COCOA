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
import SimulationKit

// MARK: - AtomAppearance

/// Atom rendering, representation style, color/force-field scheme, ambient occlusion, and selection state.
public struct AtomAppearance
{
  public var drawAtoms: Bool = true
  
  public var atomRepresentationType: Structure.RepresentationType = .sticks_and_balls
  public var atomRepresentationStyle: Structure.RepresentationStyle = .default
  public var atomEdgeCueing: RKEdgeCueing = .off
  public var atomForceFieldIdentifier: String = "Default"
  public var atomForceFieldOrder: SKForceFieldSets.ForceFieldOrder = .forceFieldFirst
  public var atomColorSchemeIdentifier: String = SKColorSets.ColorScheme.jmol.rawValue
  public var atomColorSchemeOrder: SKColorSets.ColorOrder = .elementOnly
  
  public var atomAmbientColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var atomDiffuseColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var atomSpecularColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var atomAmbientIntensity: Double = 0.2
  public var atomDiffuseIntensity: Double = 1.0
  public var atomSpecularIntensity: Double = 1.0
  public var atomShininess: Double = 4.0
  
  public var atomHue: Double = 1.0
  public var atomSaturation: Double = 1.0
  public var atomValue: Double = 1.0
  public var atomScaleFactor: Double = 1.0
  
  public var atomAmbientOcclusion: Bool = true
  public var atomAmbientOcclusionPatchNumber: Int = 256
  public var atomAmbientOcclusionPatchSize: Int = 16
  public var atomAmbientOcclusionTextureSize: Int = 1024
  public var atomCacheAmbientOcclusionTexture: [CUnsignedChar] = []
  
  public var atomHDR: Bool = true
  public var atomHDRExposure: Double = 1.5
  
  public var atomSelectionStyle: RKSelectionStyle = .WorleyNoise3D
  public var atomSelectionScaling: Double = 1.2
  public var atomSelectionStripesDensity: Double = 0.25
  public var atomSelectionStripesFrequency: Double = 12.0
  public var atomSelectionWorleyNoise3DFrequency: Double = 2.0
  public var atomSelectionWorleyNoise3DJitter: Double = 1.0
  public var atomSelectionIntensity: Double = 0.5
  
  public init() {}
}

// MARK: - BondAppearance

/// Bond rendering, material, ambient occlusion, and selection state.
public struct BondAppearance
{
  public var drawBonds: Bool = true
  
  public var bondAmbientColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var bondDiffuseColor: NSColor = NSColor(red: 0.8, green: 0.8, blue: 0.8, alpha: 1.0)
  public var bondSpecularColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var bondAmbientIntensity: Double = 0.1
  public var bondDiffuseIntensity: Double = 1.0
  public var bondSpecularIntensity: Double = 1.0
  public var bondShininess: Double = 4.0
  
  public var bondScaleFactor: Double = 1.0
  public var bondColorMode: RKBondColorMode = .split
  
  public var bondHDR: Bool = true
  public var bondHDRExposure: Double = 1.5
  
  public var bondHue: Double = 1.0
  public var bondSaturation: Double = 1.0
  public var bondValue: Double = 1.0
  
  public var bondSelectionStyle: RKSelectionStyle = .WorleyNoise3D
  public var bondSelectionScaling: Double = 1.2
  public var bondSelectionStripesDensity: Double = 0.25
  public var bondSelectionStripesFrequency: Double = 12.0
  public var bondSelectionWorleyNoise3DFrequency: Double = 2.0
  public var bondSelectionWorleyNoise3DJitter: Double = 1.0
  public var bondSelectionIntensity: Double = 0.5
  
  public var bondAmbientOcclusion: Bool = false
  public var bondAmbientOcclusionPatchNumber: Int = 1
  public var bondAmbientOcclusionPatchSize: Int = 1
  public var bondAmbientOcclusionTextureSize: Int = 1
  public var externalBondAmbientOcclusionPatchBase: Int = 0
  
  public init() {}
}

// MARK: - AtomAnnotationStyle

/// Atom label text styling and placement settings.
public struct AtomAnnotationStyle
{
  public var atomTextType: RKTextType = .none
  public var atomTextFont: String = "Helvetica"
  public var atomTextAlignment: RKTextAlignment = .center
  public var atomTextStyle: RKTextStyle = .flatBillboard
  public var atomTextColor: NSColor = NSColor.black
  public var atomTextScaling: Double = 1.0
  public var atomTextOffset: SIMD3<Double> = SIMD3<Double>()
  public var atomTextGlowColor: NSColor = NSColor.blue
  public var atomTextEffect: RKTextEffect = .none
  
  public init() {}
}

// MARK: - BlockingPocketsState

/// Blocking pocket spheres, probe parameters, and sphere material settings.
public struct BlockingPocketsState
{
  public var blockingPockets: [SIMD4<Double>] = []
  public var drawBlockingPockets: Bool = false
  public var applyBlockingPockets: Bool = false
  
  public var blockingPocketProbeMolecule: Structure.ProbeMolecule = .helium
  public var blockingPocketProbeEpsilon: Double = 10.9
  public var blockingPocketProbeSigma: Double = 2.64
  
  public var blockingPocketsFrontSideHDR: Bool = true
  public var blockingPocketsFrontSideHDRExposure: Double = 1.5
  public var blockingPocketsFrontSideAmbientColor: NSColor = NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
  public var blockingPocketsFrontSideDiffuseColor: NSColor = NSColor(red: 0.20, green: 0.65, blue: 0.85, alpha: 1.0)
  public var blockingPocketsFrontSideSpecularColor: NSColor = NSColor(red: 0.92, green: 0.92, blue: 0.92, alpha: 1.0)
  public var blockingPocketsFrontSideAmbientIntensity: Double = 0.2
  public var blockingPocketsFrontSideDiffuseIntensity: Double = 1.0
  public var blockingPocketsFrontSideSpecularIntensity: Double = 0.5
  public var blockingPocketsFrontSideShininess: Double = 4.0
  
  public init() {}
}

// MARK: - StructurePorosity

/// Structural classification, framework probe parameters, surface area, porosity, and window metrics.
public struct StructurePorosity
{
  public var structureType: Structure.StructureType = .framework
  public var structureMaterialType: String = "Unspecified"
  
  public var frameworkProbeMolecule: Structure.ProbeMolecule = .nitrogen
  public var frameworkProbeEpsilon: Double = 36.0
  public var frameworkProbeSigma: Double = 3.31
  
  public var structureMass: Double = 0.0
  public var structureDensity: Double = 0.0
  public var structureHeliumVoidFraction: Double = 0.0
  public var structureSpecificVolume: Double = 0.0
  public var structureAccessiblePoreVolume: Double = 0.0
  public var structureVolumetricNitrogenSurfaceArea: Double = 0.0
  public var structureGravimetricNitrogenSurfaceArea: Double = 0.0
  public var structureVolumetricWellSurfaceArea: Double = 0.0
  public var structureGravimetricWellSurfaceArea: Double = 0.0
  public var structureVolumetricGeometricSurfaceArea: Double = 0.0
  public var structureGravimetricGeometricSurfaceArea: Double = 0.0
  public var structureVolumetricVanDerWaalsGeometricSurfaceArea: Double = 0.0
  public var structureGravimetricVanDerWaalsGeometricSurfaceArea: Double = 0.0
  public var structureNumberOfChannelSystems: Int = 0
  public var structureNumberOfInaccessiblePockets: Int = 0
  public var structureDimensionalityOfPoreSystem: Int = 0
  public var structureLargestCavityDiameter: Double = 0.0
  public var structureRestrictingPoreLimitingDiameter: Double = 0.0
  public var structureLargestCavityDiameterAlongAViablePath: Double = 0.0
  public var structureRestrictingPoreLimitingDiameter2: Double = 0.0
  public var structureLargestCavityDiameterAlongAViablePath2: Double = 0.0
  public var structureWindow1Size: SIMD2<Double> = SIMD2<Double>()
  public var structureWindow2Size: SIMD2<Double> = SIMD2<Double>()
  public var structureWindow3Size: SIMD2<Double> = SIMD2<Double>()
  public var structureWindow1RingAtoms: Int = 0
  public var structureWindow2RingAtoms: Int = 0
  public var structureWindow3RingAtoms: Int = 0
  
  public init() {}
}

// MARK: - StructureMetadata

/// Creation provenance, chemical formula, citation, and crystallographic measurement metadata.
public struct StructureMetadata
{
  public var creationTemperature: String = ""
  public var creationTemperatureScale: Structure.TemperatureScale = .Kelvin
  public var creationPressure: String = ""
  public var creationPressureScale: Structure.PressureScale = .Pascal
  public var creationMethod: Structure.CreationMethod = .unknown
  public var creationUnitCellRelaxationMethod: Structure.UnitCellRelaxationMethod = .unknown
  public var creationAtomicPositionsSoftwarePackage: String = ""
  public var creationAtomicPositionsIonsRelaxationAlgorithm: Structure.IonsRelaxationAlgorithm = .unknown
  public var creationAtomicPositionsIonsRelaxationCheck: Structure.IonsRelaxationCheck = .unknown
  public var creationAtomicPositionsForcefield: String = ""
  public var creationAtomicPositionsForcefieldDetails: String = ""
  public var creationAtomicChargesSoftwarePackage: String = ""
  public var creationAtomicChargesAlgorithms: String = ""
  public var creationAtomicChargesForcefield: String = ""
  public var creationAtomicChargesForcefieldDetails: String = ""
  
  public var chemicalFormulaMoiety: String = ""
  public var chemicalFormulaSum: String = ""
  public var chemicalNameSystematic: String = ""
  public var cellFormulaUnitsZ: Int = 0
  
  public var citationArticleTitle: String = ""
  public var citationJournalTitle: String = ""
  public var citationAuthors: String = ""
  public var citationJournalVolume: String = ""
  public var citationJournalNumber: String = ""
  public var citationJournalPageNumbers: String = ""
  public var citationDOI: String = ""
  public var citationPublicationDate: Date = Date()
  public var citationDatebaseCodes: String = ""
  
  public var experimentalMeasurementRadiation: String = ""
  public var experimentalMeasurementWaveLength: String = ""
  public var experimentalMeasurementThetaMin: String = ""
  public var experimentalMeasurementThetaMax: String = ""
  public var experimentalMeasurementIndexLimitsHmin: String = ""
  public var experimentalMeasurementIndexLimitsHmax: String = ""
  public var experimentalMeasurementIndexLimitsKmin: String = ""
  public var experimentalMeasurementIndexLimitsKmax: String = ""
  public var experimentalMeasurementIndexLimitsLmin: String = ""
  public var experimentalMeasurementIndexLimitsLmax: String = ""
  public var experimentalMeasurementNumberOfSymmetryIndependentReflections: String = ""
  public var experimentalMeasurementSoftware: String = ""
  public var experimentalMeasurementRefinementDetails: String = ""
  public var experimentalMeasurementGoodnessOfFit: String = ""
  public var experimentalMeasurementRFactorGt: String = ""
  public var experimentalMeasurementRFactorAll: String = ""
  
  public init() {}
}

// MARK: - Structure Sub-Model Property Forwarding

extension Structure
{
  // MARK: AtomAppearance Forwarding
  public var drawAtoms: Bool { get { atomAppearance.drawAtoms } set { atomAppearance.drawAtoms = newValue } }
  public var atomRepresentationType: RepresentationType { get { atomAppearance.atomRepresentationType } set { atomAppearance.atomRepresentationType = newValue } }
  public var atomRepresentationStyle: RepresentationStyle { get { atomAppearance.atomRepresentationStyle } set { atomAppearance.atomRepresentationStyle = newValue } }
  public var atomEdgeCueing: RKEdgeCueing { get { atomAppearance.atomEdgeCueing } set { atomAppearance.atomEdgeCueing = newValue } }
  public var atomForceFieldIdentifier: String { get { atomAppearance.atomForceFieldIdentifier } set { atomAppearance.atomForceFieldIdentifier = newValue } }
  public var atomForceFieldOrder: SKForceFieldSets.ForceFieldOrder { get { atomAppearance.atomForceFieldOrder } set { atomAppearance.atomForceFieldOrder = newValue } }
  public var atomColorSchemeIdentifier: String { get { atomAppearance.atomColorSchemeIdentifier } set { atomAppearance.atomColorSchemeIdentifier = newValue } }
  public var atomColorSchemeOrder: SKColorSets.ColorOrder { get { atomAppearance.atomColorSchemeOrder } set { atomAppearance.atomColorSchemeOrder = newValue } }
  public var atomAmbientColor: NSColor { get { atomAppearance.atomAmbientColor } set { atomAppearance.atomAmbientColor = newValue } }
  public var atomDiffuseColor: NSColor { get { atomAppearance.atomDiffuseColor } set { atomAppearance.atomDiffuseColor = newValue } }
  public var atomSpecularColor: NSColor { get { atomAppearance.atomSpecularColor } set { atomAppearance.atomSpecularColor = newValue } }
  public var atomAmbientIntensity: Double { get { atomAppearance.atomAmbientIntensity } set { atomAppearance.atomAmbientIntensity = newValue } }
  public var atomDiffuseIntensity: Double { get { atomAppearance.atomDiffuseIntensity } set { atomAppearance.atomDiffuseIntensity = newValue } }
  public var atomSpecularIntensity: Double { get { atomAppearance.atomSpecularIntensity } set { atomAppearance.atomSpecularIntensity = newValue } }
  public var atomShininess: Double { get { atomAppearance.atomShininess } set { atomAppearance.atomShininess = newValue } }
  public var atomHue: Double { get { atomAppearance.atomHue } set { atomAppearance.atomHue = newValue } }
  public var atomSaturation: Double { get { atomAppearance.atomSaturation } set { atomAppearance.atomSaturation = newValue } }
  public var atomValue: Double { get { atomAppearance.atomValue } set { atomAppearance.atomValue = newValue } }
  public var atomScaleFactor: Double { get { atomAppearance.atomScaleFactor } set { atomAppearance.atomScaleFactor = newValue } }
  public var atomAmbientOcclusion: Bool { get { atomAppearance.atomAmbientOcclusion } set { atomAppearance.atomAmbientOcclusion = newValue } }
  public var atomAmbientOcclusionPatchNumber: Int { get { atomAppearance.atomAmbientOcclusionPatchNumber } set { atomAppearance.atomAmbientOcclusionPatchNumber = newValue } }
  public var atomAmbientOcclusionPatchSize: Int { get { atomAppearance.atomAmbientOcclusionPatchSize } set { atomAppearance.atomAmbientOcclusionPatchSize = newValue } }
  public var atomAmbientOcclusionTextureSize: Int { get { atomAppearance.atomAmbientOcclusionTextureSize } set { atomAppearance.atomAmbientOcclusionTextureSize = newValue } }
  public var atomCacheAmbientOcclusionTexture: [CUnsignedChar] { get { atomAppearance.atomCacheAmbientOcclusionTexture } set { atomAppearance.atomCacheAmbientOcclusionTexture = newValue } }
  public var atomHDR: Bool { get { atomAppearance.atomHDR } set { atomAppearance.atomHDR = newValue } }
  public var atomHDRExposure: Double { get { atomAppearance.atomHDRExposure } set { atomAppearance.atomHDRExposure = newValue } }
  public var atomSelectionStyle: RKSelectionStyle { get { atomAppearance.atomSelectionStyle } set { atomAppearance.atomSelectionStyle = newValue } }
  public var atomSelectionScaling: Double { get { atomAppearance.atomSelectionScaling } set { atomAppearance.atomSelectionScaling = newValue } }
  public var atomSelectionStripesDensity: Double { get { atomAppearance.atomSelectionStripesDensity } set { atomAppearance.atomSelectionStripesDensity = newValue } }
  public var atomSelectionStripesFrequency: Double { get { atomAppearance.atomSelectionStripesFrequency } set { atomAppearance.atomSelectionStripesFrequency = newValue } }
  public var atomSelectionWorleyNoise3DFrequency: Double { get { atomAppearance.atomSelectionWorleyNoise3DFrequency } set { atomAppearance.atomSelectionWorleyNoise3DFrequency = newValue } }
  public var atomSelectionWorleyNoise3DJitter: Double { get { atomAppearance.atomSelectionWorleyNoise3DJitter } set { atomAppearance.atomSelectionWorleyNoise3DJitter = newValue } }
  public var atomSelectionIntensity: Double { get { atomAppearance.atomSelectionIntensity } set { atomAppearance.atomSelectionIntensity = newValue } }
  
  // MARK: BondAppearance Forwarding
  public var drawBonds: Bool { get { bondAppearance.drawBonds } set { bondAppearance.drawBonds = newValue } }
  public var bondAmbientColor: NSColor { get { bondAppearance.bondAmbientColor } set { bondAppearance.bondAmbientColor = newValue } }
  public var bondDiffuseColor: NSColor { get { bondAppearance.bondDiffuseColor } set { bondAppearance.bondDiffuseColor = newValue } }
  public var bondSpecularColor: NSColor { get { bondAppearance.bondSpecularColor } set { bondAppearance.bondSpecularColor = newValue } }
  public var bondAmbientIntensity: Double { get { bondAppearance.bondAmbientIntensity } set { bondAppearance.bondAmbientIntensity = newValue } }
  public var bondDiffuseIntensity: Double { get { bondAppearance.bondDiffuseIntensity } set { bondAppearance.bondDiffuseIntensity = newValue } }
  public var bondSpecularIntensity: Double { get { bondAppearance.bondSpecularIntensity } set { bondAppearance.bondSpecularIntensity = newValue } }
  public var bondShininess: Double { get { bondAppearance.bondShininess } set { bondAppearance.bondShininess = newValue } }
  public var bondScaleFactor: Double { get { bondAppearance.bondScaleFactor } set { bondAppearance.bondScaleFactor = newValue } }
  public var bondColorMode: RKBondColorMode { get { bondAppearance.bondColorMode } set { bondAppearance.bondColorMode = newValue } }
  public var bondHDR: Bool { get { bondAppearance.bondHDR } set { bondAppearance.bondHDR = newValue } }
  public var bondHDRExposure: Double { get { bondAppearance.bondHDRExposure } set { bondAppearance.bondHDRExposure = newValue } }
  public var bondHue: Double { get { bondAppearance.bondHue } set { bondAppearance.bondHue = newValue } }
  public var bondSaturation: Double { get { bondAppearance.bondSaturation } set { bondAppearance.bondSaturation = newValue } }
  public var bondValue: Double { get { bondAppearance.bondValue } set { bondAppearance.bondValue = newValue } }
  public var bondSelectionStyle: RKSelectionStyle { get { bondAppearance.bondSelectionStyle } set { bondAppearance.bondSelectionStyle = newValue } }
  public var bondSelectionScaling: Double { get { bondAppearance.bondSelectionScaling } set { bondAppearance.bondSelectionScaling = newValue } }
  public var bondSelectionStripesDensity: Double { get { bondAppearance.bondSelectionStripesDensity } set { bondAppearance.bondSelectionStripesDensity = newValue } }
  public var bondSelectionStripesFrequency: Double { get { bondAppearance.bondSelectionStripesFrequency } set { bondAppearance.bondSelectionStripesFrequency = newValue } }
  public var bondSelectionWorleyNoise3DFrequency: Double { get { bondAppearance.bondSelectionWorleyNoise3DFrequency } set { bondAppearance.bondSelectionWorleyNoise3DFrequency = newValue } }
  public var bondSelectionWorleyNoise3DJitter: Double { get { bondAppearance.bondSelectionWorleyNoise3DJitter } set { bondAppearance.bondSelectionWorleyNoise3DJitter = newValue } }
  public var bondSelectionIntensity: Double { get { bondAppearance.bondSelectionIntensity } set { bondAppearance.bondSelectionIntensity = newValue } }
  public var bondAmbientOcclusion: Bool { get { bondAppearance.bondAmbientOcclusion } set { bondAppearance.bondAmbientOcclusion = newValue } }
  public var bondAmbientOcclusionPatchNumber: Int { get { bondAppearance.bondAmbientOcclusionPatchNumber } set { bondAppearance.bondAmbientOcclusionPatchNumber = newValue } }
  public var bondAmbientOcclusionPatchSize: Int { get { bondAppearance.bondAmbientOcclusionPatchSize } set { bondAppearance.bondAmbientOcclusionPatchSize = newValue } }
  public var bondAmbientOcclusionTextureSize: Int { get { bondAppearance.bondAmbientOcclusionTextureSize } set { bondAppearance.bondAmbientOcclusionTextureSize = newValue } }
  public var externalBondAmbientOcclusionPatchBase: Int { get { bondAppearance.externalBondAmbientOcclusionPatchBase } set { bondAppearance.externalBondAmbientOcclusionPatchBase = newValue } }
  
  // MARK: AtomAnnotationStyle Forwarding
  public var atomTextType: RKTextType { get { atomAnnotation.atomTextType } set { atomAnnotation.atomTextType = newValue } }
  public var atomTextFont: String { get { atomAnnotation.atomTextFont } set { atomAnnotation.atomTextFont = newValue } }
  public var atomTextAlignment: RKTextAlignment { get { atomAnnotation.atomTextAlignment } set { atomAnnotation.atomTextAlignment = newValue } }
  public var atomTextStyle: RKTextStyle { get { atomAnnotation.atomTextStyle } set { atomAnnotation.atomTextStyle = newValue } }
  public var atomTextColor: NSColor { get { atomAnnotation.atomTextColor } set { atomAnnotation.atomTextColor = newValue } }
  public var atomTextScaling: Double { get { atomAnnotation.atomTextScaling } set { atomAnnotation.atomTextScaling = newValue } }
  public var atomTextOffset: SIMD3<Double> { get { atomAnnotation.atomTextOffset } set { atomAnnotation.atomTextOffset = newValue } }
  public var atomTextGlowColor: NSColor { get { atomAnnotation.atomTextGlowColor } set { atomAnnotation.atomTextGlowColor = newValue } }
  public var atomTextEffect: RKTextEffect { get { atomAnnotation.atomTextEffect } set { atomAnnotation.atomTextEffect = newValue } }
  
  // MARK: BlockingPocketsState Forwarding
  public var blockingPockets: [SIMD4<Double>] { get { blockingPocketsState.blockingPockets } set { blockingPocketsState.blockingPockets = newValue } }
  public var drawBlockingPockets: Bool { get { blockingPocketsState.drawBlockingPockets } set { blockingPocketsState.drawBlockingPockets = newValue } }
  public var applyBlockingPockets: Bool { get { blockingPocketsState.applyBlockingPockets } set { blockingPocketsState.applyBlockingPockets = newValue } }
  public var blockingPocketProbeMolecule: ProbeMolecule { get { blockingPocketsState.blockingPocketProbeMolecule } set { blockingPocketsState.blockingPocketProbeMolecule = newValue } }
  public var blockingPocketProbeEpsilon: Double { get { blockingPocketsState.blockingPocketProbeEpsilon } set { blockingPocketsState.blockingPocketProbeEpsilon = newValue } }
  public var blockingPocketProbeSigma: Double { get { blockingPocketsState.blockingPocketProbeSigma } set { blockingPocketsState.blockingPocketProbeSigma = newValue } }
  public var blockingPocketsFrontSideHDR: Bool { get { blockingPocketsState.blockingPocketsFrontSideHDR } set { blockingPocketsState.blockingPocketsFrontSideHDR = newValue } }
  public var blockingPocketsFrontSideHDRExposure: Double { get { blockingPocketsState.blockingPocketsFrontSideHDRExposure } set { blockingPocketsState.blockingPocketsFrontSideHDRExposure = newValue } }
  public var blockingPocketsFrontSideAmbientColor: NSColor { get { blockingPocketsState.blockingPocketsFrontSideAmbientColor } set { blockingPocketsState.blockingPocketsFrontSideAmbientColor = newValue } }
  public var blockingPocketsFrontSideDiffuseColor: NSColor { get { blockingPocketsState.blockingPocketsFrontSideDiffuseColor } set { blockingPocketsState.blockingPocketsFrontSideDiffuseColor = newValue } }
  public var blockingPocketsFrontSideSpecularColor: NSColor { get { blockingPocketsState.blockingPocketsFrontSideSpecularColor } set { blockingPocketsState.blockingPocketsFrontSideSpecularColor = newValue } }
  public var blockingPocketsFrontSideAmbientIntensity: Double { get { blockingPocketsState.blockingPocketsFrontSideAmbientIntensity } set { blockingPocketsState.blockingPocketsFrontSideAmbientIntensity = newValue } }
  public var blockingPocketsFrontSideDiffuseIntensity: Double { get { blockingPocketsState.blockingPocketsFrontSideDiffuseIntensity } set { blockingPocketsState.blockingPocketsFrontSideDiffuseIntensity = newValue } }
  public var blockingPocketsFrontSideSpecularIntensity: Double { get { blockingPocketsState.blockingPocketsFrontSideSpecularIntensity } set { blockingPocketsState.blockingPocketsFrontSideSpecularIntensity = newValue } }
  public var blockingPocketsFrontSideShininess: Double { get { blockingPocketsState.blockingPocketsFrontSideShininess } set { blockingPocketsState.blockingPocketsFrontSideShininess = newValue } }
  
  // MARK: StructurePorosity Forwarding
  public var structureType: StructureType { get { porosity.structureType } set { porosity.structureType = newValue } }
  public var structureMaterialType: String { get { porosity.structureMaterialType } set { porosity.structureMaterialType = newValue } }
  public var frameworkProbeMolecule: ProbeMolecule { get { porosity.frameworkProbeMolecule } set { porosity.frameworkProbeMolecule = newValue } }
  public var frameworkProbeEpsilon: Double { get { porosity.frameworkProbeEpsilon } set { porosity.frameworkProbeEpsilon = newValue } }
  public var frameworkProbeSigma: Double { get { porosity.frameworkProbeSigma } set { porosity.frameworkProbeSigma = newValue } }
  public var structureMass: Double { get { porosity.structureMass } set { porosity.structureMass = newValue } }
  public var structureDensity: Double { get { porosity.structureDensity } set { porosity.structureDensity = newValue } }
  public var structureHeliumVoidFraction: Double { get { porosity.structureHeliumVoidFraction } set { porosity.structureHeliumVoidFraction = newValue } }
  public var structureSpecificVolume: Double { get { porosity.structureSpecificVolume } set { porosity.structureSpecificVolume = newValue } }
  public var structureAccessiblePoreVolume: Double { get { porosity.structureAccessiblePoreVolume } set { porosity.structureAccessiblePoreVolume = newValue } }
  public var structureVolumetricNitrogenSurfaceArea: Double { get { porosity.structureVolumetricNitrogenSurfaceArea } set { porosity.structureVolumetricNitrogenSurfaceArea = newValue } }
  public var structureGravimetricNitrogenSurfaceArea: Double { get { porosity.structureGravimetricNitrogenSurfaceArea } set { porosity.structureGravimetricNitrogenSurfaceArea = newValue } }
  public var structureVolumetricWellSurfaceArea: Double { get { porosity.structureVolumetricWellSurfaceArea } set { porosity.structureVolumetricWellSurfaceArea = newValue } }
  public var structureGravimetricWellSurfaceArea: Double { get { porosity.structureGravimetricWellSurfaceArea } set { porosity.structureGravimetricWellSurfaceArea = newValue } }
  public var structureVolumetricGeometricSurfaceArea: Double { get { porosity.structureVolumetricGeometricSurfaceArea } set { porosity.structureVolumetricGeometricSurfaceArea = newValue } }
  public var structureGravimetricGeometricSurfaceArea: Double { get { porosity.structureGravimetricGeometricSurfaceArea } set { porosity.structureGravimetricGeometricSurfaceArea = newValue } }
  public var structureVolumetricVanDerWaalsGeometricSurfaceArea: Double { get { porosity.structureVolumetricVanDerWaalsGeometricSurfaceArea } set { porosity.structureVolumetricVanDerWaalsGeometricSurfaceArea = newValue } }
  public var structureGravimetricVanDerWaalsGeometricSurfaceArea: Double { get { porosity.structureGravimetricVanDerWaalsGeometricSurfaceArea } set { porosity.structureGravimetricVanDerWaalsGeometricSurfaceArea = newValue } }
  public var structureNumberOfChannelSystems: Int { get { porosity.structureNumberOfChannelSystems } set { porosity.structureNumberOfChannelSystems = newValue } }
  public var structureNumberOfInaccessiblePockets: Int { get { porosity.structureNumberOfInaccessiblePockets } set { porosity.structureNumberOfInaccessiblePockets = newValue } }
  public var structureDimensionalityOfPoreSystem: Int { get { porosity.structureDimensionalityOfPoreSystem } set { porosity.structureDimensionalityOfPoreSystem = newValue } }
  public var structureLargestCavityDiameter: Double { get { porosity.structureLargestCavityDiameter } set { porosity.structureLargestCavityDiameter = newValue } }
  public var structureRestrictingPoreLimitingDiameter: Double { get { porosity.structureRestrictingPoreLimitingDiameter } set { porosity.structureRestrictingPoreLimitingDiameter = newValue } }
  public var structureLargestCavityDiameterAlongAViablePath: Double { get { porosity.structureLargestCavityDiameterAlongAViablePath } set { porosity.structureLargestCavityDiameterAlongAViablePath = newValue } }
  public var structureRestrictingPoreLimitingDiameter2: Double { get { porosity.structureRestrictingPoreLimitingDiameter2 } set { porosity.structureRestrictingPoreLimitingDiameter2 = newValue } }
  public var structureLargestCavityDiameterAlongAViablePath2: Double { get { porosity.structureLargestCavityDiameterAlongAViablePath2 } set { porosity.structureLargestCavityDiameterAlongAViablePath2 = newValue } }
  public var structureWindow1Size: SIMD2<Double> { get { porosity.structureWindow1Size } set { porosity.structureWindow1Size = newValue } }
  public var structureWindow2Size: SIMD2<Double> { get { porosity.structureWindow2Size } set { porosity.structureWindow2Size = newValue } }
  public var structureWindow3Size: SIMD2<Double> { get { porosity.structureWindow3Size } set { porosity.structureWindow3Size = newValue } }
  public var structureWindow1RingAtoms: Int { get { porosity.structureWindow1RingAtoms } set { porosity.structureWindow1RingAtoms = newValue } }
  public var structureWindow2RingAtoms: Int { get { porosity.structureWindow2RingAtoms } set { porosity.structureWindow2RingAtoms = newValue } }
  public var structureWindow3RingAtoms: Int { get { porosity.structureWindow3RingAtoms } set { porosity.structureWindow3RingAtoms = newValue } }
  
  // MARK: StructureMetadata Forwarding
  public var creationTemperature: String { get { metadata.creationTemperature } set { metadata.creationTemperature = newValue } }
  public var creationTemperatureScale: TemperatureScale { get { metadata.creationTemperatureScale } set { metadata.creationTemperatureScale = newValue } }
  public var creationPressure: String { get { metadata.creationPressure } set { metadata.creationPressure = newValue } }
  public var creationPressureScale: PressureScale { get { metadata.creationPressureScale } set { metadata.creationPressureScale = newValue } }
  public var creationMethod: CreationMethod { get { metadata.creationMethod } set { metadata.creationMethod = newValue } }
  public var creationUnitCellRelaxationMethod: UnitCellRelaxationMethod { get { metadata.creationUnitCellRelaxationMethod } set { metadata.creationUnitCellRelaxationMethod = newValue } }
  public var creationAtomicPositionsSoftwarePackage: String { get { metadata.creationAtomicPositionsSoftwarePackage } set { metadata.creationAtomicPositionsSoftwarePackage = newValue } }
  public var creationAtomicPositionsIonsRelaxationAlgorithm: IonsRelaxationAlgorithm { get { metadata.creationAtomicPositionsIonsRelaxationAlgorithm } set { metadata.creationAtomicPositionsIonsRelaxationAlgorithm = newValue } }
  public var creationAtomicPositionsIonsRelaxationCheck: IonsRelaxationCheck { get { metadata.creationAtomicPositionsIonsRelaxationCheck } set { metadata.creationAtomicPositionsIonsRelaxationCheck = newValue } }
  public var creationAtomicPositionsForcefield: String { get { metadata.creationAtomicPositionsForcefield } set { metadata.creationAtomicPositionsForcefield = newValue } }
  public var creationAtomicPositionsForcefieldDetails: String { get { metadata.creationAtomicPositionsForcefieldDetails } set { metadata.creationAtomicPositionsForcefieldDetails = newValue } }
  public var creationAtomicChargesSoftwarePackage: String { get { metadata.creationAtomicChargesSoftwarePackage } set { metadata.creationAtomicChargesSoftwarePackage = newValue } }
  public var creationAtomicChargesAlgorithms: String { get { metadata.creationAtomicChargesAlgorithms } set { metadata.creationAtomicChargesAlgorithms = newValue } }
  public var creationAtomicChargesForcefield: String { get { metadata.creationAtomicChargesForcefield } set { metadata.creationAtomicChargesForcefield = newValue } }
  public var creationAtomicChargesForcefieldDetails: String { get { metadata.creationAtomicChargesForcefieldDetails } set { metadata.creationAtomicChargesForcefieldDetails = newValue } }
  public var chemicalFormulaMoiety: String { get { metadata.chemicalFormulaMoiety } set { metadata.chemicalFormulaMoiety = newValue } }
  public var chemicalFormulaSum: String { get { metadata.chemicalFormulaSum } set { metadata.chemicalFormulaSum = newValue } }
  public var chemicalNameSystematic: String { get { metadata.chemicalNameSystematic } set { metadata.chemicalNameSystematic = newValue } }
  public var cellFormulaUnitsZ: Int { get { metadata.cellFormulaUnitsZ } set { metadata.cellFormulaUnitsZ = newValue } }
  public var citationArticleTitle: String { get { metadata.citationArticleTitle } set { metadata.citationArticleTitle = newValue } }
  public var citationJournalTitle: String { get { metadata.citationJournalTitle } set { metadata.citationJournalTitle = newValue } }
  public var citationAuthors: String { get { metadata.citationAuthors } set { metadata.citationAuthors = newValue } }
  public var citationJournalVolume: String { get { metadata.citationJournalVolume } set { metadata.citationJournalVolume = newValue } }
  public var citationJournalNumber: String { get { metadata.citationJournalNumber } set { metadata.citationJournalNumber = newValue } }
  public var citationJournalPageNumbers: String { get { metadata.citationJournalPageNumbers } set { metadata.citationJournalPageNumbers = newValue } }
  public var citationDOI: String { get { metadata.citationDOI } set { metadata.citationDOI = newValue } }
  public var citationPublicationDate: Date { get { metadata.citationPublicationDate } set { metadata.citationPublicationDate = newValue } }
  public var citationDatebaseCodes: String { get { metadata.citationDatebaseCodes } set { metadata.citationDatebaseCodes = newValue } }
  public var experimentalMeasurementRadiation: String { get { metadata.experimentalMeasurementRadiation } set { metadata.experimentalMeasurementRadiation = newValue } }
  public var experimentalMeasurementWaveLength: String { get { metadata.experimentalMeasurementWaveLength } set { metadata.experimentalMeasurementWaveLength = newValue } }
  public var experimentalMeasurementThetaMin: String { get { metadata.experimentalMeasurementThetaMin } set { metadata.experimentalMeasurementThetaMin = newValue } }
  public var experimentalMeasurementThetaMax: String { get { metadata.experimentalMeasurementThetaMax } set { metadata.experimentalMeasurementThetaMax = newValue } }
  public var experimentalMeasurementIndexLimitsHmin: String { get { metadata.experimentalMeasurementIndexLimitsHmin } set { metadata.experimentalMeasurementIndexLimitsHmin = newValue } }
  public var experimentalMeasurementIndexLimitsHmax: String { get { metadata.experimentalMeasurementIndexLimitsHmax } set { metadata.experimentalMeasurementIndexLimitsHmax = newValue } }
  public var experimentalMeasurementIndexLimitsKmin: String { get { metadata.experimentalMeasurementIndexLimitsKmin } set { metadata.experimentalMeasurementIndexLimitsKmin = newValue } }
  public var experimentalMeasurementIndexLimitsKmax: String { get { metadata.experimentalMeasurementIndexLimitsKmax } set { metadata.experimentalMeasurementIndexLimitsKmax = newValue } }
  public var experimentalMeasurementIndexLimitsLmin: String { get { metadata.experimentalMeasurementIndexLimitsLmin } set { metadata.experimentalMeasurementIndexLimitsLmin = newValue } }
  public var experimentalMeasurementIndexLimitsLmax: String { get { metadata.experimentalMeasurementIndexLimitsLmax } set { metadata.experimentalMeasurementIndexLimitsLmax = newValue } }
  public var experimentalMeasurementNumberOfSymmetryIndependentReflections: String { get { metadata.experimentalMeasurementNumberOfSymmetryIndependentReflections } set { metadata.experimentalMeasurementNumberOfSymmetryIndependentReflections = newValue } }
  public var experimentalMeasurementSoftware: String { get { metadata.experimentalMeasurementSoftware } set { metadata.experimentalMeasurementSoftware = newValue } }
  public var experimentalMeasurementRefinementDetails: String { get { metadata.experimentalMeasurementRefinementDetails } set { metadata.experimentalMeasurementRefinementDetails = newValue } }
  public var experimentalMeasurementGoodnessOfFit: String { get { metadata.experimentalMeasurementGoodnessOfFit } set { metadata.experimentalMeasurementGoodnessOfFit = newValue } }
  public var experimentalMeasurementRFactorGt: String { get { metadata.experimentalMeasurementRFactorGt } set { metadata.experimentalMeasurementRFactorGt = newValue } }
  public var experimentalMeasurementRFactorAll: String { get { metadata.experimentalMeasurementRFactorAll } set { metadata.experimentalMeasurementRFactorAll = newValue } }
}
