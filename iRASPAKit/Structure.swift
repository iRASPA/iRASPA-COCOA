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
import Accelerate
import BinaryCodable
import RenderKit
import SymmetryKit
import SimulationKit
import MathKit
import OperationKit
import LogViewKit

infix operator ==~ : AssignmentPrecedence
fileprivate func ==~ (left: Double, right: Double) -> Bool
{
  return left == nextafter(right,Double.greatestFiniteMagnitude) || left == nextafter(right,-Double.greatestFiniteMagnitude) || left == right
}

public let NSPasteboardTypeStructure: String = "nl.iRASPA.Structure"

public class Structure: Object, AtomViewer, BondViewer, AtomEditor, BondEditor, SKRenderAdsorptionSurfaceStructure, RKRenderAtomSource, RKRenderBondSource, RKRenderUnitCellSource, RKRenderLocalAxesSource, RKRenderBlockingPocketsSource, RKRenderPolyhedraSource, AtomStructureEditor, BondStructureEditor, AnnotationEditor, InfoEditor, StructuralPropertyEditor, Cloning
{
  private static var classVersionNumber: Int = 22
  
  // MARK: - Composed Domain & Rendering Components
  
  /// Periodic boundary and crystallographic symmetry domain (`nil` for non-periodic structures like molecules, proteins, DNA).
  public var periodicDomain: PeriodicDomain? = nil
  {
    didSet { periodicDomain?.owner = self }
  }
  
  /// Protein cartoon/ribbon component (`nil` unless this structure represents a protein).
  public var proteinRibbon: ProteinRibbonComponent? = nil
  {
    didSet { proteinRibbon?.owner = self }
  }
  
  /// Nucleic-acid cartoon/ribbon component (`nil` unless this structure represents DNA/RNA).
  public var dnaRibbon: DNARibbonComponent? = nil
  {
    didSet { dnaRibbon?.owner = self }
  }
  
  /// Energy / adsorption volumetric grid state used by periodic structures conforming to `RKRenderVolumetricDataSource`.
  public var energyGrid: EnergyGridComponent = EnergyGridComponent()
  {
    didSet { energyGrid.owner = self }
  }
  
  /// Static volumetric scalar-field grid attached to atomic+volumetric structures (VASP CHGCAR/LOCPOT/ELFCAR, Gaussian Cube).
  public var volumetricGrid: VolumetricGridComponent? = nil
  {
    didSet { volumetricGrid?.owner = self }
  }
  
  /// Marks a non-periodic, non-ribbon structure as a standalone molecule (`.molecule` vs generic `.structure`).
  public var isMolecule: Bool = false
  
  /// Controls whether atom radii/diffuse tint scale with site occupancy (enabled for Cartesian molecular crystals).
  public var scaleAtomsByOccupancy: Bool
  {
    return (periodicDomain?.coordinateRepresentation == .cartesian) && proteinRibbon == nil && dnaRibbon == nil && volumetricGrid == nil
  }
  
  public override var materialType: Object.ObjectType
  {
    if let grid: VolumetricGridComponent = volumetricGrid
    {
      return grid.sourceKind
    }
    if proteinRibbon != nil
    {
      return (periodicDomain != nil) ? .proteinCrystal : .protein
    }
    if dnaRibbon != nil
    {
      return (periodicDomain != nil) ? .dnaCrystal : .dna
    }
    if let periodic: PeriodicDomain = periodicDomain
    {
      return periodic.isFractional ? .crystal : .molecularCrystal
    }
    return isMolecule ? .molecule : .structure
  }
  
  // MARK: - Dynamic Composition Capability Views (Backed Directly by Components)
  
  public override var spaceGroupEditor: SpaceGroupEditor?
  {
    guard volumetricGrid == nil, let domain: PeriodicDomain = periodicDomain else { return nil }
    domain.owner = self
    return domain
  }
  
  public override var unitCellEditor: UnitCellEditor?
  {
    guard volumetricGrid == nil, let domain: PeriodicDomain = periodicDomain else { return nil }
    domain.owner = self
    return domain
  }
  
  public override var unitCellViewer: UnitCellViewer?
  {
    guard let domain: PeriodicDomain = periodicDomain else { return nil }
    if let grid: VolumetricGridComponent = volumetricGrid, grid.sourceKind != .GaussianCubeVolumetricData
    {
      return nil
    }
    domain.owner = self
    return domain
  }
  
  public override var proteinRibbonEditor: ProteinRibbonStructureEditor?
  {
    guard let ribbon: ProteinRibbonComponent = proteinRibbon else { return nil }
    ribbon.owner = self
    return ribbon
  }
  
  public override var dnaRibbonEditor: DNARibbonStructureEditor?
  {
    guard let ribbon: DNARibbonComponent = dnaRibbon else { return nil }
    ribbon.owner = self
    return ribbon
  }
  
  public override var volumetricDataViewer: VolumetricDataViewer?
  {
    if let grid: VolumetricGridComponent = volumetricGrid
    {
      grid.owner = self
      return grid
    }
    if periodicDomain != nil
    {
      energyGrid.owner = self
      return energyGrid
    }
    return nil
  }
  
  public override var volumetricDataEditor: VolumetricDataEditor?
  {
    guard periodicDomain != nil, volumetricGrid == nil else { return nil }
    energyGrid.owner = self
    return energyGrid
  }
  
  public override var rkUnitCellSource: RKRenderUnitCellSource?
  {
    return self
  }
  
  public override var rkRibbonSource: RKRenderRibbonSource?
  {
    return (proteinRibbon != nil || dnaRibbon != nil) ? self : nil
  }
  
  public override var rkVolumetricDataSource: RKRenderVolumetricDataSource?
  {
    return (periodicDomain != nil || volumetricGrid != nil) ? self : nil
  }
  
  /// Material type resolved from `structureMaterialType`.
  public var chemicalMaterialType: SKStructure.MaterialType
  {
    return SKStructure.MaterialType.fromDisplayName(self.structureMaterialType) ?? .unspecified
  }
  
  public var atomTreeController: SKAtomTreeController = SKAtomTreeController()
  {
    didSet
    {
      // Undo paths swap in a whole tree, which changes visibility without touching a single node.
      skInvalidateAtomVisibilityGeneration()
    }
  }
  public var bondSetController: SKBondSetController = SKBondSetController()
  
  // MARK: protocol RKRenderAtomSource implementation
  // =====================================================================
  
  public var numberOfAtoms: Int
  {
    return self.atomTreeController.flattenedLeafNodes().count
  }
  public var drawAtoms: Bool =  true
  
  // material properties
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
  
  public var colorAtomsWithBondColor: Bool
  {
    return (self.atomRepresentationType == .unity && self.bondColorMode == .uniform)
  }
  public var atomScaleFactor: Double = 1.0
  public var atomAmbientOcclusion: Bool = true
  public var atomAmbientOcclusionPatchNumber: Int = 256
  public var atomAmbientOcclusionPatchSize: Int = 16
  public var atomAmbientOcclusionTextureSize: Int = 1024
  
  public var atomHDR: Bool = true
  public var atomHDRExposure: Double = 1.5
  public var clipAtomsAtUnitCell: Bool {return false}
  
  public func filterCartesianAtomPositions(_ filter: (SIMD3<Double>) -> Bool) -> IndexSet
  {
    return StructureRenderBuilder.filterCartesianAtomPositions(for: self, filter)
  }
  
  public func filterCartesianBondPositions(_ filter: (SIMD3<Double>) -> Bool) -> IndexSet
  {
    return StructureRenderBuilder.filterCartesianBondPositions(for: self, filter)
  }

  public var renderAtoms: [RKInPerInstanceAttributesAtoms]
  {
    return StructureRenderBuilder.renderAtoms(for: self, scaleByOccupancy: self.scaleAtomsByOccupancy)
  }
  
  public var atomTextData: [RKInPerInstanceAttributesText]
  {
    return StructureRenderBuilder.atomTextData(for: self)
  }
  
  public var atomTextType: RKTextType = RKTextType.none
  public var atomTextFont: String = "Helvetica"
  public var atomTextAlignment: RKTextAlignment = RKTextAlignment.center
  public var atomTextStyle: RKTextStyle = RKTextStyle.flatBillboard
  public var atomTextColor: NSColor = NSColor.black
  public var atomTextScaling: Double = 1.0
  public var atomTextOffset: SIMD3<Double> = SIMD3<Double>()
  public var atomTextGlowColor: NSColor = NSColor.blue
  public var atomTextEffect: RKTextEffect = RKTextEffect.none
  
  public var renderSelectedAtoms: [RKInPerInstanceAttributesAtoms]
  {
    return StructureRenderBuilder.renderSelectedAtoms(for: self, scaleByOccupancy: self.scaleAtomsByOccupancy)
  }
  
  public var atomSelectionStyle: RKSelectionStyle = .WorleyNoise3D
  public var atomSelectionScaling: Double = 1.2
  public var atomSelectionStripesDensity: Double = 0.25
  public var atomSelectionStripesFrequency: Double = 12.0
  public var atomSelectionWorleyNoise3DFrequency: Double = 2.0
  public var atomSelectionWorleyNoise3DJitter: Double = 1.0
  public var atomSelectionIntensity: Double = 0.5
  
  // MARK: protocol RKRenderBondSource implementation
  // =====================================================================
  
  public var numberOfInternalBonds: Int
  {
    return self.bondSetController.arrangedObjects.flatMap{$0.copies}.filter{$0.boundaryType == .internal}.count
  }
  
  public var numberOfExternalBonds: Int
  {
    return self.bondSetController.arrangedObjects.flatMap{$0.copies}.filter{$0.boundaryType == .external}.count
  }
  
  public var drawBonds: Bool = true
  
  public var bondAmbientColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var bondDiffuseColor: NSColor = NSColor(red: 0.8, green: 0.8, blue: 0.8, alpha: 1.0)
  public var bondSpecularColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var bondAmbientIntensity: Double = 0.1
  public var bondDiffuseIntensity: Double = 1.0
  public var bondSpecularIntensity: Double = 1.0
  public var bondShininess: Double = 4.0

  public var hasExternalBonds: Bool { return periodicDomain?.hasExternalPeriodicBonds ?? false }
  
  public var bondScaleFactor: Double = 1.0
  public var bondColorMode: RKBondColorMode = .split
  
  public var bondHDR: Bool = true
  public var bondHDRExposure: Double = 1.5
  
  public var clipBondsAtUnitCell: Bool { return periodicDomain?.hasExternalPeriodicBonds ?? false }
  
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
  
  
 
   
  // MARK: protocol RKRenderAdsorptionSurfaceSource implementation
  // =====================================================================
  
  public var adsorptionSurfaceProbeMolecule: ProbeMolecule = .helium
  public var adsorptionSurfaceProbeEpsilon: Double = 10.9
  public var adsorptionSurfaceProbeSigma: Double = 2.64
  
  public var potentialParameters: [SIMD2<Double>]
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    return atoms.map{$0.asymmetricParentAtom.potentialParameters}
  }
  
  public var drawAdsorptionSurface: Bool = false
  
  public var adsorptionSurfaceRenderingMethod: RKEnergySurfaceType = RKEnergySurfaceType.isoSurface // NEW
  public var adsorptionVolumeTransferFunction: RKPredefinedVolumeRenderingTransferFunction = RKPredefinedVolumeRenderingTransferFunction.RASPA_PES
  public var adsorptionVolumeStepLength: Double = 0.0005
  
  public var adsorptionSurfaceOpacity: Double = 1.0
  public var adsorptionTransparencyThreshold: Double = 0.0
  public var adsorptionSurfaceIsoValue: Double = 0.0
  public var encompassingPowerOfTwoCubicGridSize: Int = 7
  public var adsorptionSurfaceProbeParameters: SIMD2<Double>
  {
    return SIMD2<Double>(adsorptionSurfaceProbeEpsilon, adsorptionSurfaceProbeSigma)
  }
  
  public func applyAdsorptionSurfaceProbeMolecule(_ probe: ProbeMolecule)
  {
    adsorptionSurfaceProbeMolecule = probe
    if let parameters = probe.namedParameters
    {
      adsorptionSurfaceProbeEpsilon = parameters.x
      adsorptionSurfaceProbeSigma = parameters.y
    }
  }
  
  public func setAdsorptionSurfaceProbeEpsilon(_ value: Double)
  {
    adsorptionSurfaceProbeEpsilon = value
    adsorptionSurfaceProbeMolecule = ProbeMolecule.matching(SIMD2<Double>(adsorptionSurfaceProbeEpsilon, adsorptionSurfaceProbeSigma))
  }
  
  public func setAdsorptionSurfaceProbeSigma(_ value: Double)
  {
    adsorptionSurfaceProbeSigma = value
    adsorptionSurfaceProbeMolecule = ProbeMolecule.matching(SIMD2<Double>(adsorptionSurfaceProbeEpsilon, adsorptionSurfaceProbeSigma))
  }
  public var adsorptionSurfaceNumberOfTriangles: Int = 0
  
  public var adsorptionSurfaceHue: Double = 1.0;
  public var adsorptionSurfaceSaturation: Double = 1.0;
  public var adsorptionSurfaceValue: Double = 1.0;
  
  public var adsorptionSurfaceFrontSideHDR: Bool = true
  public var adsorptionSurfaceFrontSideHDRExposure: Double = 2.0
  public var adsorptionSurfaceFrontSideAmbientColor: NSColor = NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
  public var adsorptionSurfaceFrontSideDiffuseColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var adsorptionSurfaceFrontSideSpecularColor: NSColor = NSColor(red: 0.92, green: 0.92, blue: 0.92, alpha: 1.0)
  public var adsorptionSurfaceFrontSideDiffuseIntensity: Double = 1.0
  public var adsorptionSurfaceFrontSideAmbientIntensity: Double = 0.0
  public var adsorptionSurfaceFrontSideSpecularIntensity: Double = 0.5
  public var adsorptionSurfaceFrontSideShininess: Double = 4.0
  
  public var adsorptionSurfaceBackSideHDR: Bool = true
  public var adsorptionSurfaceBackSideHDRExposure: Double = 2.0
  public var adsorptionSurfaceBackSideAmbientColor: NSColor = NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
  public var adsorptionSurfaceBackSideDiffuseColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var adsorptionSurfaceBackSideSpecularColor: NSColor = NSColor(red: 0.92, green: 0.92, blue: 0.92, alpha: 1.0)
  public var adsorptionSurfaceBackSideDiffuseIntensity: Double = 1.0
  public var adsorptionSurfaceBackSideAmbientIntensity: Double = 0.0
  public var adsorptionSurfaceBackSideSpecularIntensity: Double = 0.5
  public var adsorptionSurfaceBackSideShininess: Double = 4.0
  
  public var atomUnitCellPositions: [SIMD3<Double>]
  {
    return periodicDomain?.atomUnitCellPositions(of: self) ?? []
  }
  public var atomUnitCellElementIdentifiers: [Int]
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    return asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}.map { $0.asymmetricParentAtom.elementIdentifier }
  }
  public var minimumGridEnergyValue: Float? = nil
  public var maximumGridEnergyValue: Float? = nil
  
  public var frameworkProbeParameters: SIMD2<Double>
  {
    return SIMD2<Double>(frameworkProbeEpsilon, frameworkProbeSigma)
  }
  
  public var structureNitrogenSurfaceArea: Double = 0.0
  {
    didSet
    {
      self.structureGravimetricNitrogenSurfaceArea = structureNitrogenSurfaceArea * SKConstant.AvogadroConstantPerAngstromSquared / self.structureMass
      self.structureVolumetricNitrogenSurfaceArea = structureNitrogenSurfaceArea * 1e4 / self.cell.volume
    }
  }
  
  public var structureWellSurfaceArea: Double = 0.0
  {
    didSet
    {
      self.structureGravimetricWellSurfaceArea = structureWellSurfaceArea * SKConstant.AvogadroConstantPerAngstromSquared / self.structureMass
      self.structureVolumetricWellSurfaceArea = structureWellSurfaceArea * 1e4 / self.cell.volume
    }
  }
  
  public var structureGeometricSurfaceArea: Double = 0.0
  {
    didSet
    {
      self.structureGravimetricGeometricSurfaceArea = structureGeometricSurfaceArea * SKConstant.AvogadroConstantPerAngstromSquared / self.structureMass
      self.structureVolumetricGeometricSurfaceArea = structureGeometricSurfaceArea * 1e4 / self.cell.volume
    }
  }
  
  public var structureVanDerWaalsGeometricSurfaceArea: Double = 0.0
  {
    didSet
    {
      self.structureGravimetricVanDerWaalsGeometricSurfaceArea = structureVanDerWaalsGeometricSurfaceArea * SKConstant.AvogadroConstantPerAngstromSquared / self.structureMass
      self.structureVolumetricVanDerWaalsGeometricSurfaceArea = structureVanDerWaalsGeometricSurfaceArea * 1e4 / self.cell.volume
    }
  }
  
  // MARK: protocol RKRenderObjectSource implementation
  // =====================================================================
  
  // Can be be removed in a future version, only here for legacy file-reading purposes
  
  public var primitiveTransformationMatrix: double3x3 = double3x3(1.0)
  public var primitiveOrientation: simd_quatd = simd_quatd(ix: 0.0, iy: 0.0, iz: 0.0, r: 1.0)
  public var primitiveRotationDelta: Double = 5.0
  
  public var primitiveOpacity: Double = 1.0
  public var primitiveIsCapped: Bool = false
  public var primitiveIsFractional: Bool = true
  public var primitiveNumberOfSides: Int = 6
  public var primitiveThickness: Double = 0.05
  
  public var primitiveHue: Double = 1.0
  public var primitiveSaturation: Double = 1.0
  public var primitiveValue: Double = 1.0
  
  public var primitiveSelectionStyle: RKSelectionStyle = .WorleyNoise3D
  public var primitiveSelectionScaling: Double = 1.0
  public var primitiveSelectionStripesDensity: Double = 0.25
  public var primitiveSelectionStripesFrequency: Double = 12.0
  public var primitiveSelectionWorleyNoise3DFrequency: Double = 2.0
  public var primitiveSelectionWorleyNoise3DJitter: Double = 1.0
  public var primitiveSelectionIntensity: Double = 1.0
  
  public var primitiveFrontSideHDR: Bool = true
  public var primitiveFrontSideHDRExposure: Double = 2.0
  public var primitiveFrontSideAmbientColor: NSColor = NSColor.white
  public var primitiveFrontSideDiffuseColor: NSColor = NSColor.yellow
  public var primitiveFrontSideSpecularColor: NSColor = NSColor.white
  public var primitiveFrontSideAmbientIntensity: Double = 0.1
  public var primitiveFrontSideDiffuseIntensity: Double = 1.0
  public var primitiveFrontSideSpecularIntensity: Double = 0.2
  public var primitiveFrontSideShininess: Double = 4.0
  
  public var primitiveBackSideHDR: Bool = true
  public var primitiveBackSideHDRExposure: Double = 2.0
  public var primitiveBackSideAmbientColor: NSColor = NSColor.white
  public var primitiveBackSideDiffuseColor: NSColor = NSColor(red: 0.0, green: 0.5490196, blue: 1.0, alpha: 1.0) // Aqua
  public var primitiveBackSideSpecularColor: NSColor = NSColor.white
  public var primitiveBackSideAmbientIntensity: Double = 0.1
  public var primitiveBackSideDiffuseIntensity: Double = 1.0
  public var primitiveBackSideSpecularIntensity: Double = 0.2
  public var primitiveBackSideShininess: Double = 4.0
  
  // MARK: other variables
  // =====================================================================
  
  public var isFractional: Bool
  {
    return periodicDomain?.isFractional ?? false
  }
  
  public override var periodic: Bool
  {
    get
    {
      guard let domain: PeriodicDomain = periodicDomain else { return super.periodic }
      return domain.periodicFollowsDrawUnitCell ? self.drawUnitCell : true
    }
    set(newValue)
    {
      super.periodic = newValue
    }
  }
  
  public override var unitCell: double3x3
  {
    return StructureRenderBuilder.effectiveCell(for: self).unitCell
  }
  
  public override var cellLengthA: Double?
  {
    get { return StructureRenderBuilder.effectiveCell(for: self).a }
    set(newValue) { self.cell.a = newValue ?? 20.0 }
  }
  
  public override var cellLengthB: Double { return StructureRenderBuilder.effectiveCell(for: self).b }
  public override var cellLengthC: Double { return StructureRenderBuilder.effectiveCell(for: self).c }
  public override var cellAngleAlpha: Double { return StructureRenderBuilder.effectiveCell(for: self).alpha }
  public override var cellAngleBeta: Double { return StructureRenderBuilder.effectiveCell(for: self).beta }
  public override var cellAngleGamma: Double { return StructureRenderBuilder.effectiveCell(for: self).gamma }
  public override var cellVolume: Double { return StructureRenderBuilder.effectiveCell(for: self).volume }
  public override var cellPerpendicularWidthsX: Double { return StructureRenderBuilder.effectiveCell(for: self).perpendicularWidths.x }
  public override var cellPerpendicularWidthsY: Double { return StructureRenderBuilder.effectiveCell(for: self).perpendicularWidths.y }
  public override var cellPerpendicularWidthsZ: Double { return StructureRenderBuilder.effectiveCell(for: self).perpendicularWidths.z }
  
  public override var boundingBox: SKBoundingBox
  {
    if let grid: VolumetricGridComponent = volumetricGrid
    {
      if grid.sourceKind == .GaussianCubeVolumetricData && !self.drawUnitCell
      {
        return VolumetricGridComponent.fractionalAtomBoundingBox(for: self)
      }
      return VolumetricGridComponent.cellCornerBoundingBox(for: self.cell)
    }
    return StructureRenderBuilder.boundingBox(for: self)
  }
  
  public override var renderUnitCellSpheres: [RKInPerInstanceAttributesAtoms]
  {
    guard periodicDomain != nil else { return super.renderUnitCellSpheres }
    return StructureRenderBuilder.renderUnitCellSpheres(for: self.cell)
  }
  
  public override var renderUnitCellCylinders: [RKInPerInstanceAttributesBonds]
  {
    guard periodicDomain != nil else { return super.renderUnitCellCylinders }
    return StructureRenderBuilder.renderUnitCellCylinders(for: self.cell)
  }
  
  public override func absoluteCartesianModelPosition(for position: SIMD3<Double>, replicaPosition: SIMD3<Int32>) -> SIMD3<Double>
  {
    return StructureRenderBuilder.absoluteCartesianModelPosition(for: self, position: position, replicaPosition: replicaPosition)
  }
  
  public override func absoluteCartesianScenePosition(for position: SIMD3<Double>, replicaPosition: SIMD3<Int32>) -> SIMD3<Double>
  {
    return StructureRenderBuilder.absoluteCartesianScenePosition(for: self, position: position, replicaPosition: replicaPosition)
  }
  
  public func transformToFractionalPosition()
  {
    periodicDomain?.transformToFractionalPosition(of: self)
  }
  
  public var legacySpaceGroup: SKSpacegroup = SKSpacegroup(HallNumber: 1)
  
  var canImportMaterialsTypes: Set<SKStructure.Kind>
  {
    return (materialType == .crystal) ? [.crystal, .molecularCrystal, .molecule, .protein, .proteinCrystal, .dna, .dnaCrystal] : []
  }
  
  public enum StructureType: Int
  {
    case framework = 0
    case adsorbate = 1
    case cation = 2
    case ionicLiquid = 3
    case solvent = 4
  }
  
  
  public var selectionCOMTranslation: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
  public var selectionRotationIndex: Int = 0
  public var selectionBodyFixedBasis: double3x3 = double3x3(diagonal: SIMD3<Double>(1.0, 1.0, 1.0))
  
  public var structureType: StructureType = .framework
  public var structureMaterialType: String = "Unspecified"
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
  public var structureLargestCavityDiameter : Double = 0.0
  public var structureRestrictingPoreLimitingDiameter: Double = 0.0
  public var structureLargestCavityDiameterAlongAViablePath : Double = 0.0
  public var structureRestrictingPoreLimitingDiameter2: Double = 0.0
  public var structureLargestCavityDiameterAlongAViablePath2: Double = 0.0
  public var structureWindow1Size: SIMD2<Double> = SIMD2<Double>()
  public var structureWindow2Size: SIMD2<Double> = SIMD2<Double>()
  public var structureWindow3Size: SIMD2<Double> = SIMD2<Double>()
  public var structureWindow1RingAtoms: Int = 0
  public var structureWindow2RingAtoms: Int = 0
  public var structureWindow3RingAtoms: Int = 0
  
  public func structureWindowSize(_ index: Int) -> SIMD2<Double>
  {
    switch index
    {
    case 0: return structureWindow1Size
    case 1: return structureWindow2Size
    default: return structureWindow3Size
    }
  }
  
  public func setStructureWindowSize(_ index: Int, _ value: SIMD2<Double>)
  {
    switch index
    {
    case 0: structureWindow1Size = value
    case 1: structureWindow2Size = value
    default: structureWindow3Size = value
    }
  }
  
  public func structureWindowRingAtoms(_ index: Int) -> Int
  {
    switch index
    {
    case 0: return structureWindow1RingAtoms
    case 1: return structureWindow2RingAtoms
    default: return structureWindow3RingAtoms
    }
  }
  
  public func setStructureWindowRingAtoms(_ index: Int, _ value: Int)
  {
    switch index
    {
    case 0: structureWindow1RingAtoms = value
    case 1: structureWindow2RingAtoms = value
    default: structureWindow3RingAtoms = value
    }
  }
  
  // the fractional position (x,y,z) and the radius in Angstrom (w) of the blocking pockets
  public var blockingPockets: [SIMD4<Double>] = []
  
  public var drawBlockingPockets: Bool = false
  
  // when set, grid positions inside a blocking pocket are treated as inaccessible
  public var applyBlockingPockets: Bool = false
  
  // What the energy grid has to leave out. Reading it through one property keeps the flag out of the four
  // crystal types that compute a grid, and out of SimulationKit, which is handed the pockets to apply and
  // nothing else.
  public var appliedBlockingPockets: [SIMD4<Double>]
  {
    return applyBlockingPockets ? blockingPockets : []
  }
  
  // The material of the pocket spheres. The diffuse colour defaults to a cyan that no element in the
  // CPK palette is drawn in, so that a pocket is not mistaken for a large atom.
  public var blockingPocketsFrontSideHDR: Bool = true
  public var blockingPocketsFrontSideHDRExposure: Double = 1.5
  public var blockingPocketsFrontSideAmbientColor: NSColor = NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
  public var blockingPocketsFrontSideDiffuseColor: NSColor = NSColor(red: 0.20, green: 0.65, blue: 0.85, alpha: 1.0)
  public var blockingPocketsFrontSideSpecularColor: NSColor = NSColor(red: 0.92, green: 0.92, blue: 0.92, alpha: 1.0)
  public var blockingPocketsFrontSideAmbientIntensity: Double = 0.2
  public var blockingPocketsFrontSideDiffuseIntensity: Double = 1.0
  public var blockingPocketsFrontSideSpecularIntensity: Double = 0.5
  public var blockingPocketsFrontSideShininess: Double = 4.0

  // MARK: protocol RKRenderPolyhedraSource implementation (transient display geometry)
  // =====================================================================

  public var drawPolyhedra: Bool = false
  public var polyhedraOpacity: Double = 0.35
  public var polyhedraClipToUnitCell: Bool = false
  public var polyhedraEdgeStrength: Double = 0.55
  public var polyhedraVertices: [RKPrimitiveVertex] = []
  public var polyhedraIndices: [UInt32] = []
  public var polyhedraDrawRanges: [RKPolyhedronDrawRange] = []
  private var polyhedraBuiltFlip: Bool3 = Bool3(false, false, false)
  private var polyhedraBuiltShift: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)

  public var polyhedraMatchesCurrentCellTransform: Bool
  {
    let flip: Bool3 = self.cell.contentFlip
    return polyhedraBuiltFlip.x == flip.x
      && polyhedraBuiltFlip.y == flip.y
      && polyhedraBuiltFlip.z == flip.z
      && simd_length_squared(polyhedraBuiltShift - self.cell.contentShift) < 1.0e-12
  }
  
  
  
  
  // MARK: enums
  // =====================================================================
  
  public enum TemperatureScale: Int
  {
    case Kelvin = 0
    case Celsius = 1
  }
  public enum PressureScale: Int
  {
    case Pascal = 0
    case bar = 1
  }
  
  public enum CreationMethod: Int
  {
    case unknown = 0
    case simulation = 1
    case experimental = 2
  }
  
  public enum UnitCellRelaxationMethod: Int
  {
    case unknown = 0
    case allFree = 1
    case fixedAnglesIsotropic = 2
    case fixedAnglesAnistropic = 3
    case betaAnglefixed = 4
    case fixedVolumeFreeAngles = 5
    case allFixed = 6
  }
  
  public enum IonsRelaxationAlgorithm: Int
  {
    case unknown = 0
    case none = 1
    case simplex = 2
    case simulatedAnnealing = 3
    case geneticAlgorithm = 4
    case steepestDescent = 5
    case conjugateGradient = 6
    case quasiNewton = 7
    case NewtonRaphson = 8
    case BakersMinimization = 9
  }
  
  public enum IonsRelaxationCheck: Int
  {
    case unknown = 0
    case none = 1
    case allPositiveEigenvalues = 2
    case someSmallNegativeEigenvalues = 3
    case someSignificantNegativeEigenvalues = 4
    case manyNegativeEigenvalues = 5
  }
  
  public var atomRepresentationType: RepresentationType = .sticks_and_balls
  public var atomRepresentationStyle: RepresentationStyle = .default

  /// Contour lines and halos drawn where the atoms of this structure meet something else.
  ///
  /// The bonds follow this setting too, there being no reading of a ball-and-stick model in which the
  /// sticks are outlined and the balls are not. Ribbons carry their own setting, since a protein is
  /// commonly shown with cued ribbons over plain atoms or the reverse.
  public var atomEdgeCueing: RKEdgeCueing = .off
  public var atomForceFieldIdentifier: String = "Default"
  public var atomForceFieldOrder: SKForceFieldSets.ForceFieldOrder = .forceFieldFirst
  public var atomColorSchemeIdentifier: String = SKColorSets.ColorScheme.jmol.rawValue
  public var atomColorSchemeOrder: SKColorSets.ColorOrder = .elementOnly
  
  public var atomCacheAmbientOcclusionTexture: [CUnsignedChar] = [CUnsignedChar]()
    
  public var bondAmbientOcclusion: Bool = false
  /// Layout of the bond occlusion atlas. Sized from the bond count when the bake runs rather than stored
  /// with the document, like the atom equivalents above.
  public var bondAmbientOcclusionPatchNumber: Int = 1
  public var bondAmbientOcclusionPatchSize: Int = 1
  public var bondAmbientOcclusionTextureSize: Int = 1
  public var externalBondAmbientOcclusionPatchBase: Int = 0
    
  public enum ProbeMolecule: Int
  {
    case helium = 0
    case methane = 1
    case nitrogen = 2
    case hydrogen = 3
    case water = 4
    case co2 = 5
    case xenon = 6
    case krypton = 7
    case argon = 8
    case custom = 9
    /// Vanishing probe (ε = 0, σ = 0). Appended so documents that stored Custom as 9 keep loading.
    case connolly = 10
    
    /// Probe particles offered in Volumetric Data and Cell → Probe Sphere, in menu order.
    /// Connolly sits after Argon without renumbering Custom.
    public static let selectableCases: [ProbeMolecule] = [
      .helium, .methane, .nitrogen, .hydrogen, .water, .co2, .xenon, .krypton, .argon, .connolly, .custom
    ]
    
    public var namedParameters: SIMD2<Double>?
    {
      switch self
      {
      case .helium:
        return SIMD2<Double>(10.9, 2.64)
      case .nitrogen:
        return SIMD2<Double>(36.0, 3.31)
      case .methane:
        return SIMD2<Double>(158.5, 3.72)
      case .hydrogen:
        return SIMD2<Double>(36.7, 2.958)
      case .water:
        return SIMD2<Double>(89.633, 3.097)
      case .co2:
        // Y. Iwai, H. Higashi, H. Uchida, Y. Arai, Fluid Phase Equilibria 127 (1997) 251-261.
        return SIMD2<Double>(236.1, 3.72)
      case .xenon:
        // Gábor Rutkai, Monika Thol, Roland Span & Jadran Vrabec (2017), Molecular Physics, 115:9-12, 1104-1121
        return SIMD2<Double>(226.14, 3.949)
      case .krypton:
        // Gábor Rutkai, Monika Thol, Roland Span & Jadran Vrabec (2017), Molecular Physics, 115:9-12, 1104-1121
        return SIMD2<Double>(162.58, 3.6274)
      case .argon:
        return SIMD2<Double>(119.8, 3.34)
      case .connolly:
        return SIMD2<Double>(0.0, 0.0)
      case .custom:
        return nil
      }
    }
    
    public static func matching(_ parameters: SIMD2<Double>, tolerance: Double = 1.0e-6) -> ProbeMolecule
    {
      let named: [ProbeMolecule] = [.helium, .methane, .nitrogen, .hydrogen, .water, .co2, .xenon, .krypton, .argon, .connolly]
      for probe in named
      {
        guard let candidate = probe.namedParameters else { continue }
        if abs(candidate.x - parameters.x) <= tolerance && abs(candidate.y - parameters.y) <= tolerance
        {
          return probe
        }
      }
      return .custom
    }
  }
  
  public var frameworkProbeMolecule: ProbeMolecule = .nitrogen
  public var frameworkProbeEpsilon: Double = 36.0
  public var frameworkProbeSigma: Double = 3.31
  
  /// Probe used to decide which cages are inaccessible pockets when blocking spheres are computed.
  public var blockingPocketProbeMolecule: ProbeMolecule = .helium
  public var blockingPocketProbeEpsilon: Double = 10.9
  public var blockingPocketProbeSigma: Double = 2.64
  
  public var blockingPocketProbeParameters: SIMD2<Double>
  {
    return SIMD2<Double>(blockingPocketProbeEpsilon, blockingPocketProbeSigma)
  }
  
  public func applyBlockingPocketProbeMolecule(_ probe: ProbeMolecule)
  {
    blockingPocketProbeMolecule = probe
    if let parameters = probe.namedParameters
    {
      blockingPocketProbeEpsilon = parameters.x
      blockingPocketProbeSigma = parameters.y
    }
  }
  
  public func setBlockingPocketProbeEpsilon(_ value: Double)
  {
    blockingPocketProbeEpsilon = value
    blockingPocketProbeMolecule = ProbeMolecule.matching(SIMD2<Double>(blockingPocketProbeEpsilon, blockingPocketProbeSigma))
  }
  
  public func setBlockingPocketProbeSigma(_ value: Double)
  {
    blockingPocketProbeSigma = value
    blockingPocketProbeMolecule = ProbeMolecule.matching(SIMD2<Double>(blockingPocketProbeEpsilon, blockingPocketProbeSigma))
  }

  public var canRemoveSymmetry: Bool
  {
    return periodicDomain?.canRemoveSymmetry ?? false
  }
  
  // StructureViewer protocol
  
  public enum RepresentationType: Int
  {
    case sticks_and_balls = 0
    case vdw = 1
    case unity = 2
    /// Atoms drawn at half the force-field Lennard-Jones sigma, the collision radius the
    /// geometric surface uses at vanishing probe size. Appended so documents that store the
    /// older raw values keep their meaning.
    case forcefield = 3
  }
  
  public enum RepresentationStyle: Int
  {
    case custom = -1
    case `default` = 0
    case fancy = 1
    case licorice = 2
    case objects = 3
    /// Fancy plus the edge cues of Tarini, Cignoni and Montani, whose viewer the pair of them is named
    /// after. Its raw value is appended rather than slotted next to Fancy's, that being what documents
    /// already store; `selectableCases` is what puts the two next to each other where they are offered.
    case quteMol = 4
    
    /// The styles a user picks from, in the order they are offered, Custom being what the settings are
    /// read back as rather than something to choose. Kept apart from the raw values so that the two
    /// occluded styles can sit together without renumbering what documents hold.
    public static let selectableCases: [RepresentationStyle] = [.default, .fancy, .quteMol, .licorice, .objects]
    
    public var displayName: String
    {
      switch self
      {
      case .custom: return "Custom"
      case .default: return "Default"
      case .fancy: return "Fancy"
      case .licorice: return "Licorice"
      case .objects: return "Objects"
      case .quteMol: return "QuteMol"
      }
    }
  }
  
  
  public var creationTemperature: String = ""
  public var creationTemperatureScale: TemperatureScale = .Kelvin
  public var creationPressure: String = ""
  public var creationPressureScale: PressureScale = .Pascal
  public var creationMethod: CreationMethod = .unknown
  public var creationUnitCellRelaxationMethod: UnitCellRelaxationMethod = .unknown
  public var creationAtomicPositionsSoftwarePackage: String = ""
  public var creationAtomicPositionsIonsRelaxationAlgorithm: IonsRelaxationAlgorithm = .unknown
  public var creationAtomicPositionsIonsRelaxationCheck: IonsRelaxationCheck = .unknown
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
  
  public var experimentalMeasurementRadiation: String = ""                               // _diffrn_radiation_type
  public var experimentalMeasurementWaveLength: String = ""                              // _diffrn_radiation_wavelength
  public var experimentalMeasurementThetaMin: String = ""                                // _cell_measurement_theta_min
  public var experimentalMeasurementThetaMax: String = ""                                // _cell_measurement_theta_max
  public var experimentalMeasurementIndexLimitsHmin: String = ""                         // _diffrn_reflns_limit_h_min
  public var experimentalMeasurementIndexLimitsHmax: String = ""                         // _diffrn_reflns_limit_h_max
  public var experimentalMeasurementIndexLimitsKmin: String = ""                         // _diffrn_reflns_limit_k_min
  public var experimentalMeasurementIndexLimitsKmax: String = ""                         // _diffrn_reflns_limit_k_max
  public var experimentalMeasurementIndexLimitsLmin: String = ""                         // _diffrn_reflns_limit_l_min
  public var experimentalMeasurementIndexLimitsLmax: String = ""                         // _diffrn_reflns_limit_l_max
  public var experimentalMeasurementNumberOfSymmetryIndependentReflections: String = ""  // _reflns_number_total
  public var experimentalMeasurementSoftware: String = ""
  public var experimentalMeasurementRefinementDetails: String = ""                       // _refine_special_details
  public var experimentalMeasurementGoodnessOfFit: String = ""                           // _refine_ls_goodness_of_fit_ref
  public var experimentalMeasurementRFactorGt: String = ""                               // _refine_ls_R_factor_gt
  public var experimentalMeasurementRFactorAll: String = ""                              // _refine_ls_R_factor_all
  
  public override init()
  {
    super.init()
  }
  
  public init(name: String)
  {
    super.init()
    self.displayName = name
  }
  
  public required init(copy: Structure)
  {
    super.init()
    
    self.displayName = copy.displayName
    
    self.origin = copy.origin
    self.scaling = copy.scaling
    self.orientation = copy.orientation
    self.rotationDelta = copy.rotationDelta
    self.periodic = copy.periodic
    self.isVisible = copy.isVisible
    self.cell = copy.cell
    self.minimumGridEnergyValue = copy.minimumGridEnergyValue
    self.periodicDomain = copy.periodicDomain?.copy()
    self.proteinRibbon = copy.proteinRibbon?.copy()
    self.dnaRibbon = copy.dnaRibbon?.copy()
    self.energyGrid = copy.energyGrid.copy()
    self.volumetricGrid = copy.volumetricGrid?.copy()
    self.isMolecule = copy.isMolecule
    
    self.selectionCOMTranslation = copy.selectionCOMTranslation
    self.selectionRotationIndex = copy.selectionRotationIndex
    self.selectionBodyFixedBasis = copy.selectionBodyFixedBasis
    
    self.structureType = copy.structureType
    self.structureMaterialType = copy.structureMaterialType
    self.structureMass = copy.structureMass
    self.structureDensity = copy.structureDensity
    self.structureHeliumVoidFraction = copy.structureHeliumVoidFraction
    self.structureSpecificVolume = copy.structureSpecificVolume
    self.structureAccessiblePoreVolume = copy.structureAccessiblePoreVolume
    self.structureVolumetricNitrogenSurfaceArea = copy.structureVolumetricNitrogenSurfaceArea
    self.structureGravimetricNitrogenSurfaceArea = copy.structureGravimetricNitrogenSurfaceArea
    self.structureVolumetricWellSurfaceArea = copy.structureVolumetricWellSurfaceArea
    self.structureGravimetricWellSurfaceArea = copy.structureGravimetricWellSurfaceArea
    self.structureVolumetricGeometricSurfaceArea = copy.structureVolumetricGeometricSurfaceArea
    self.structureGravimetricGeometricSurfaceArea = copy.structureGravimetricGeometricSurfaceArea
    self.structureVolumetricVanDerWaalsGeometricSurfaceArea = copy.structureVolumetricVanDerWaalsGeometricSurfaceArea
    self.structureGravimetricVanDerWaalsGeometricSurfaceArea = copy.structureGravimetricVanDerWaalsGeometricSurfaceArea
    self.structureNumberOfChannelSystems = copy.structureNumberOfChannelSystems
    self.structureNumberOfInaccessiblePockets = copy.structureNumberOfInaccessiblePockets
    self.structureDimensionalityOfPoreSystem = copy.structureDimensionalityOfPoreSystem
    self.structureLargestCavityDiameter = copy.structureLargestCavityDiameter
    self.structureRestrictingPoreLimitingDiameter = copy.structureRestrictingPoreLimitingDiameter
    self.structureLargestCavityDiameterAlongAViablePath = copy.structureLargestCavityDiameterAlongAViablePath
    self.structureRestrictingPoreLimitingDiameter2 = copy.structureRestrictingPoreLimitingDiameter2
    self.structureLargestCavityDiameterAlongAViablePath2 = copy.structureLargestCavityDiameterAlongAViablePath2
    self.structureWindow1Size = copy.structureWindow1Size
    self.structureWindow2Size = copy.structureWindow2Size
    self.structureWindow3Size = copy.structureWindow3Size
    self.structureWindow1RingAtoms = copy.structureWindow1RingAtoms
    self.structureWindow2RingAtoms = copy.structureWindow2RingAtoms
    self.structureWindow3RingAtoms = copy.structureWindow3RingAtoms
    
    self.blockingPockets = copy.blockingPockets
    self.blockingPocketProbeMolecule = copy.blockingPocketProbeMolecule
    self.blockingPocketProbeEpsilon = copy.blockingPocketProbeEpsilon
    self.blockingPocketProbeSigma = copy.blockingPocketProbeSigma
    self.drawBlockingPockets = copy.drawBlockingPockets
    self.applyBlockingPockets = copy.applyBlockingPockets
    
    self.blockingPocketsFrontSideHDR = copy.blockingPocketsFrontSideHDR
    self.blockingPocketsFrontSideHDRExposure = copy.blockingPocketsFrontSideHDRExposure
    self.blockingPocketsFrontSideAmbientColor = copy.blockingPocketsFrontSideAmbientColor
    self.blockingPocketsFrontSideDiffuseColor = copy.blockingPocketsFrontSideDiffuseColor
    self.blockingPocketsFrontSideSpecularColor = copy.blockingPocketsFrontSideSpecularColor
    self.blockingPocketsFrontSideAmbientIntensity = copy.blockingPocketsFrontSideAmbientIntensity
    self.blockingPocketsFrontSideDiffuseIntensity = copy.blockingPocketsFrontSideDiffuseIntensity
    self.blockingPocketsFrontSideSpecularIntensity = copy.blockingPocketsFrontSideSpecularIntensity
    self.blockingPocketsFrontSideShininess = copy.blockingPocketsFrontSideShininess
    
    
    self.authorFirstName = copy.authorFirstName
    self.authorMiddleName = copy.authorMiddleName
    self.authorLastName = copy.authorLastName
    self.authorOrchidID = copy.authorOrchidID
    self.authorResearcherID = copy.authorResearcherID
    self.authorAffiliationUniversityName = copy.authorAffiliationUniversityName
    self.authorAffiliationFacultyName = copy.authorAffiliationFacultyName
    self.authorAffiliationInstituteName = copy.authorAffiliationInstituteName
    self.authorAffiliationCityName = copy.authorAffiliationCityName
    self.authorAffiliationCountryName = copy.authorAffiliationCountryName
    
    // primitive properties
    self.primitiveTransformationMatrix = copy.primitiveTransformationMatrix
    self.primitiveOrientation = copy.primitiveOrientation
    self.primitiveRotationDelta = copy.primitiveRotationDelta
    
    self.primitiveOpacity = copy.primitiveOpacity
    self.primitiveIsCapped = copy.primitiveIsCapped
    self.primitiveIsFractional = copy.primitiveIsFractional
    self.primitiveNumberOfSides = copy.primitiveNumberOfSides
    self.primitiveThickness = copy.primitiveThickness
    
    self.primitiveHue = copy.primitiveHue
    self.primitiveSaturation = copy.primitiveSaturation
    self.primitiveValue = copy.primitiveValue
    
    self.primitiveSelectionStyle = copy.primitiveSelectionStyle
    self.primitiveSelectionScaling = copy.primitiveSelectionScaling
    self.primitiveSelectionStripesDensity = copy.primitiveSelectionStripesDensity
    self.primitiveSelectionStripesFrequency = copy.primitiveSelectionStripesFrequency
    self.primitiveSelectionWorleyNoise3DFrequency = copy.primitiveSelectionWorleyNoise3DFrequency
    self.primitiveSelectionWorleyNoise3DJitter = copy.primitiveSelectionWorleyNoise3DJitter
    self.primitiveSelectionIntensity = copy.primitiveSelectionIntensity
    
    self.primitiveFrontSideHDR = copy.primitiveFrontSideHDR
    self.primitiveFrontSideHDRExposure = copy.primitiveFrontSideHDRExposure
    self.primitiveFrontSideAmbientColor = copy.primitiveFrontSideAmbientColor
    self.primitiveFrontSideDiffuseColor = copy.primitiveFrontSideDiffuseColor
    self.primitiveFrontSideSpecularColor = copy.primitiveFrontSideSpecularColor
    self.primitiveFrontSideAmbientIntensity = copy.primitiveFrontSideAmbientIntensity
    self.primitiveFrontSideDiffuseIntensity = copy.primitiveFrontSideDiffuseIntensity
    self.primitiveFrontSideSpecularIntensity = copy.primitiveFrontSideSpecularIntensity
    self.primitiveFrontSideShininess = copy.primitiveFrontSideShininess
    
    self.primitiveBackSideHDR = copy.primitiveBackSideHDR
    self.primitiveBackSideHDRExposure = copy.primitiveBackSideHDRExposure
    self.primitiveBackSideAmbientColor = copy.primitiveBackSideAmbientColor
    self.primitiveBackSideDiffuseColor = copy.primitiveBackSideDiffuseColor
    self.primitiveBackSideSpecularColor = copy.primitiveBackSideSpecularColor
    self.primitiveBackSideAmbientIntensity = copy.primitiveBackSideAmbientIntensity
    self.primitiveBackSideDiffuseIntensity = copy.primitiveBackSideDiffuseIntensity
    self.primitiveBackSideSpecularIntensity = copy.primitiveBackSideSpecularIntensity
    self.primitiveBackSideShininess = copy.primitiveBackSideShininess
    
    
    // atoms
    self.atomTreeController = SKAtomTreeController()

    self.drawAtoms = copy.drawAtoms
    
    self.atomRepresentationType = copy.atomRepresentationType
    self.atomRepresentationStyle = copy.atomRepresentationStyle
    self.atomEdgeCueing = copy.atomEdgeCueing
    self.atomForceFieldIdentifier = copy.atomForceFieldIdentifier
    self.atomForceFieldOrder = copy.atomForceFieldOrder
    self.atomColorSchemeIdentifier = copy.atomColorSchemeIdentifier
    self.atomColorSchemeOrder = copy.atomColorSchemeOrder
    
    self.atomSelectionStyle = copy.atomSelectionStyle
    self.atomSelectionStripesDensity = copy.atomSelectionStripesDensity
    self.atomSelectionStripesFrequency = copy.atomSelectionStripesFrequency
    self.atomSelectionWorleyNoise3DFrequency = copy.atomSelectionWorleyNoise3DFrequency
    self.atomSelectionWorleyNoise3DJitter = copy.atomSelectionWorleyNoise3DJitter
    self.atomSelectionScaling = copy.atomSelectionScaling
    self.atomSelectionIntensity = copy.atomSelectionIntensity
    
    self.atomHue = copy.atomHue
    self.atomSaturation = copy.atomSaturation
    self.atomValue = copy.atomValue
    self.atomScaleFactor = copy.atomScaleFactor
    
    self.atomAmbientOcclusion = copy.atomAmbientOcclusion
    self.atomAmbientOcclusionPatchNumber = copy.atomAmbientOcclusionPatchNumber
    self.atomAmbientOcclusionTextureSize = copy.atomAmbientOcclusionTextureSize
    self.atomAmbientOcclusionPatchSize = copy.atomAmbientOcclusionPatchSize
    self.atomCacheAmbientOcclusionTexture = copy.atomCacheAmbientOcclusionTexture
    
    self.atomHDR = copy.atomHDR
    self.atomHDRExposure = copy.atomHDRExposure
    self.atomSelectionIntensity = copy.atomSelectionIntensity
    
    self.atomAmbientColor = copy.atomAmbientColor
    self.atomDiffuseColor = copy.atomDiffuseColor
    self.atomSpecularColor = copy.atomSpecularColor
    self.atomAmbientIntensity = copy.atomAmbientIntensity
    self.atomDiffuseIntensity = copy.atomDiffuseIntensity
    self.atomSpecularIntensity = copy.atomSpecularIntensity
    self.atomShininess = copy.atomShininess
    
    
    // bonds
    self.bondSetController = SKBondSetController()
    
    self.drawBonds = copy.drawBonds
    
    self.bondScaleFactor = copy.bondScaleFactor
    self.bondColorMode = copy.bondColorMode
    
    self.bondAmbientColor = copy.bondAmbientColor
    self.bondDiffuseColor = copy.bondDiffuseColor
    self.bondSpecularColor = copy.bondSpecularColor
    self.bondAmbientIntensity = copy.bondAmbientIntensity
    self.bondDiffuseIntensity = copy.bondDiffuseIntensity
    self.bondSpecularIntensity = copy.bondSpecularIntensity
    self.bondShininess = copy.bondShininess

    self.bondHDR = copy.bondHDR
    self.bondHDRExposure = copy.bondHDRExposure
    
    self.bondSelectionStyle = copy.bondSelectionStyle
    self.bondSelectionStripesDensity = copy.bondSelectionStripesDensity
    self.bondSelectionStripesFrequency = copy.bondSelectionStripesFrequency
    self.bondSelectionWorleyNoise3DFrequency = copy.bondSelectionWorleyNoise3DFrequency
    self.bondSelectionWorleyNoise3DJitter = copy.bondSelectionWorleyNoise3DJitter
    self.bondSelectionScaling = copy.bondSelectionScaling
    self.bondSelectionIntensity = copy.bondSelectionIntensity
    
    self.bondHue = copy.bondHue
    self.bondSaturation = copy.bondSaturation
    self.bondValue = copy.bondValue
    
    self.bondAmbientOcclusion = copy.bondAmbientOcclusion
    
    // text properties
    self.atomTextType = copy.atomTextType
    self.atomTextFont = copy.atomTextFont
    self.atomTextScaling = copy.atomTextScaling
    self.atomTextColor = copy.atomTextColor
    self.atomTextGlowColor = copy.atomTextGlowColor
    self.atomTextStyle = copy.atomTextStyle
    self.atomTextEffect = copy.atomTextEffect
    self.atomTextAlignment = copy.atomTextAlignment
    self.atomTextOffset = copy.atomTextOffset
    
    // unit cell
    self.drawUnitCell = copy.drawUnitCell
    self.unitCellScaleFactor = copy.unitCellScaleFactor
    self.unitCellDiffuseColor = copy.unitCellDiffuseColor
    self.unitCellDiffuseIntensity = copy.unitCellDiffuseIntensity
    
    self.renderLocalAxis = RKLocalAxes(axes: copy.renderLocalAxis)
    
    // adsorption surface
    self.frameworkProbeMolecule = copy.frameworkProbeMolecule
    self.frameworkProbeEpsilon = copy.frameworkProbeEpsilon
    self.frameworkProbeSigma = copy.frameworkProbeSigma

    self.drawAdsorptionSurface = copy.drawAdsorptionSurface
    self.adsorptionSurfaceRenderingMethod = copy.adsorptionSurfaceRenderingMethod
    self.adsorptionVolumeTransferFunction = copy.adsorptionVolumeTransferFunction
    self.adsorptionVolumeStepLength = copy.adsorptionVolumeStepLength
    self.adsorptionSurfaceOpacity = copy.adsorptionSurfaceOpacity
    self.adsorptionTransparencyThreshold = copy.adsorptionTransparencyThreshold
    self.adsorptionSurfaceIsoValue = copy.adsorptionSurfaceIsoValue
    
    self.encompassingPowerOfTwoCubicGridSize = copy.encompassingPowerOfTwoCubicGridSize
    self.adsorptionSurfaceNumberOfTriangles = copy.adsorptionSurfaceNumberOfTriangles
    
    self.adsorptionSurfaceProbeMolecule = copy.adsorptionSurfaceProbeMolecule
    self.adsorptionSurfaceProbeEpsilon = copy.adsorptionSurfaceProbeEpsilon
    self.adsorptionSurfaceProbeSigma = copy.adsorptionSurfaceProbeSigma
    
    self.adsorptionSurfaceHue = copy.adsorptionSurfaceHue
    self.adsorptionSurfaceSaturation = copy.adsorptionSurfaceSaturation
    self.adsorptionSurfaceValue = copy.adsorptionSurfaceValue
    
    self.adsorptionSurfaceFrontSideHDR = copy.adsorptionSurfaceFrontSideHDR
    self.adsorptionSurfaceFrontSideHDRExposure = copy.adsorptionSurfaceFrontSideHDRExposure
    self.adsorptionSurfaceFrontSideAmbientColor = copy.adsorptionSurfaceFrontSideAmbientColor
    self.adsorptionSurfaceFrontSideDiffuseColor = copy.adsorptionSurfaceFrontSideDiffuseColor
    self.adsorptionSurfaceFrontSideSpecularColor = copy.adsorptionSurfaceFrontSideSpecularColor
    self.adsorptionSurfaceFrontSideDiffuseIntensity = copy.adsorptionSurfaceFrontSideDiffuseIntensity
    self.adsorptionSurfaceFrontSideAmbientIntensity = copy.adsorptionSurfaceFrontSideAmbientIntensity
    self.adsorptionSurfaceFrontSideSpecularIntensity = copy.adsorptionSurfaceFrontSideSpecularIntensity
    self.adsorptionSurfaceFrontSideShininess = copy.adsorptionSurfaceFrontSideShininess
    
    self.adsorptionSurfaceBackSideHDR = copy.adsorptionSurfaceBackSideHDR
    self.adsorptionSurfaceBackSideHDRExposure = copy.adsorptionSurfaceBackSideHDRExposure
    self.adsorptionSurfaceBackSideAmbientColor = copy.adsorptionSurfaceBackSideAmbientColor
    self.adsorptionSurfaceBackSideDiffuseColor = copy.adsorptionSurfaceBackSideDiffuseColor
    self.adsorptionSurfaceBackSideSpecularColor = copy.adsorptionSurfaceBackSideSpecularColor
    self.adsorptionSurfaceBackSideDiffuseIntensity = copy.adsorptionSurfaceBackSideDiffuseIntensity
    self.adsorptionSurfaceBackSideAmbientIntensity = copy.adsorptionSurfaceBackSideAmbientIntensity
    self.adsorptionSurfaceBackSideSpecularIntensity = copy.adsorptionSurfaceBackSideSpecularIntensity
    self.adsorptionSurfaceBackSideShininess = copy.adsorptionSurfaceBackSideShininess
    

    self.creationDate = copy.creationDate
    self.creationTemperature = copy.creationTemperature
    self.creationTemperatureScale = copy.creationTemperatureScale
    self.creationPressure = copy.creationPressure
    self.creationPressureScale = copy.creationPressureScale
    self.creationMethod = copy.creationMethod
    self.creationUnitCellRelaxationMethod = copy.creationUnitCellRelaxationMethod
    self.creationAtomicPositionsSoftwarePackage = copy.creationAtomicPositionsSoftwarePackage
    self.creationAtomicPositionsIonsRelaxationAlgorithm = copy.creationAtomicPositionsIonsRelaxationAlgorithm
    self.creationAtomicPositionsIonsRelaxationCheck = copy.creationAtomicPositionsIonsRelaxationCheck
    self.creationAtomicPositionsForcefield = copy.creationAtomicPositionsForcefield
    self.creationAtomicPositionsForcefieldDetails = copy.creationAtomicPositionsForcefieldDetails
    self.creationAtomicChargesSoftwarePackage = copy.creationAtomicChargesSoftwarePackage
    self.creationAtomicChargesAlgorithms = copy.creationAtomicChargesAlgorithms
    self.creationAtomicChargesForcefield = copy.creationAtomicChargesForcefield
    self.creationAtomicChargesForcefieldDetails = copy.creationAtomicChargesForcefieldDetails
    
    self.chemicalFormulaMoiety = copy.chemicalFormulaMoiety
    self.chemicalFormulaSum = copy.chemicalFormulaSum
    self.chemicalNameSystematic = copy.chemicalNameSystematic
    self.cellFormulaUnitsZ = copy.cellFormulaUnitsZ
    
    
    self.citationArticleTitle = copy.citationArticleTitle
    self.citationJournalTitle = copy.citationJournalTitle
    self.citationAuthors = copy.citationAuthors
    self.citationJournalVolume = copy.citationJournalVolume
    self.citationJournalNumber = copy.citationJournalNumber
    self.citationJournalPageNumbers = copy.citationJournalPageNumbers
    self.citationDOI = copy.citationDOI
    self.citationPublicationDate = copy.citationPublicationDate
    self.citationDatebaseCodes = copy.citationDatebaseCodes
    
    self.experimentalMeasurementRadiation = copy.experimentalMeasurementRadiation
    self.experimentalMeasurementWaveLength = copy.experimentalMeasurementWaveLength
    self.experimentalMeasurementThetaMin = copy.experimentalMeasurementThetaMin
    self.experimentalMeasurementThetaMax = copy.experimentalMeasurementThetaMax
    self.experimentalMeasurementIndexLimitsHmin = copy.experimentalMeasurementIndexLimitsHmin
    self.experimentalMeasurementIndexLimitsHmax = copy.experimentalMeasurementIndexLimitsHmax
    self.experimentalMeasurementIndexLimitsKmin = copy.experimentalMeasurementIndexLimitsKmin
    self.experimentalMeasurementIndexLimitsKmax = copy.experimentalMeasurementIndexLimitsKmax
    self.experimentalMeasurementIndexLimitsLmin = copy.experimentalMeasurementIndexLimitsLmin
    self.experimentalMeasurementIndexLimitsLmax = copy.experimentalMeasurementIndexLimitsLmax
    self.experimentalMeasurementNumberOfSymmetryIndependentReflections = copy.experimentalMeasurementNumberOfSymmetryIndependentReflections
    self.experimentalMeasurementSoftware = copy.experimentalMeasurementSoftware
    self.experimentalMeasurementRefinementDetails = copy.experimentalMeasurementRefinementDetails
    self.experimentalMeasurementGoodnessOfFit = copy.experimentalMeasurementGoodnessOfFit
    self.experimentalMeasurementRFactorGt = copy.experimentalMeasurementRFactorGt
    self.experimentalMeasurementRFactorAll = copy.experimentalMeasurementRFactorAll
  }
  
  public required init(from object: Object)
  {
    super.init(from: object)
  
    if let atomViewer: AtomViewer = object as? AtomViewer
    {
      atomViewer.atomTreeController.tag()
      let binaryAtomEncoder: BinaryEncoder = BinaryEncoder()
      binaryAtomEncoder.encode(atomViewer.atomTreeController)
      let atomData: Data = Data(binaryAtomEncoder.data)
      
      do
      {
        self.atomTreeController = try BinaryDecoder(data: [UInt8](atomData)).decode(SKAtomTreeController.self)
      }
      catch
      {
        debugPrint("Error")
      }
    }
    
    if let atomAppearanceViewer: AtomStructureEditor = object as? AtomStructureEditor
    {
      if let representationType = atomAppearanceViewer.getRepresentationType()
      {
        self.atomRepresentationType = representationType
      }
      if let representationStyle = atomAppearanceViewer.getRepresentationStyle()
      {
        self.atomRepresentationStyle = representationStyle
      }
      self.atomHue = atomAppearanceViewer.atomHue
      self.atomSaturation = atomAppearanceViewer.atomSaturation
      self.atomValue = atomAppearanceViewer.atomValue
      self.atomScaleFactor = atomAppearanceViewer.atomScaleFactor
      
      self.drawAtoms = atomAppearanceViewer.drawAtoms
      
      self.atomAmbientOcclusion = atomAppearanceViewer.atomAmbientOcclusion
      
      self.atomHDR = atomAppearanceViewer.atomHDR
      self.atomHDRExposure = atomAppearanceViewer.atomHDRExposure
      
      self.atomAmbientColor = atomAppearanceViewer.atomAmbientColor
      self.atomDiffuseColor = atomAppearanceViewer.atomDiffuseColor
      self.atomSpecularColor = atomAppearanceViewer.atomSpecularColor
      self.atomAmbientIntensity = atomAppearanceViewer.atomAmbientIntensity
      self.atomDiffuseIntensity = atomAppearanceViewer.atomDiffuseIntensity
      self.atomSpecularIntensity = atomAppearanceViewer.atomSpecularIntensity
      self.atomShininess = atomAppearanceViewer.atomShininess
      
      self.atomSelectionStyle = atomAppearanceViewer.atomSelectionStyle
      self.atomSelectionIntensity = atomAppearanceViewer.atomSelectionIntensity
      self.atomSelectionScaling = atomAppearanceViewer.atomSelectionScaling
    }
    
    if let structure: Structure = object as? Structure
    {
      self.atomEdgeCueing = structure.atomEdgeCueing
      self.atomForceFieldIdentifier = structure.atomForceFieldIdentifier
      self.atomForceFieldOrder = structure.atomForceFieldOrder
      self.atomColorSchemeIdentifier = structure.atomColorSchemeIdentifier
      self.atomColorSchemeOrder = structure.atomColorSchemeOrder
      self.atomSelectionStripesDensity = structure.atomSelectionStripesDensity
      self.atomSelectionStripesFrequency = structure.atomSelectionStripesFrequency
      self.atomSelectionWorleyNoise3DFrequency = structure.atomSelectionWorleyNoise3DFrequency
      self.atomSelectionWorleyNoise3DJitter = structure.atomSelectionWorleyNoise3DJitter
      self.bondSelectionStripesDensity = structure.bondSelectionStripesDensity
      self.bondSelectionStripesFrequency = structure.bondSelectionStripesFrequency
      self.bondSelectionWorleyNoise3DFrequency = structure.bondSelectionWorleyNoise3DFrequency
      self.bondSelectionWorleyNoise3DJitter = structure.bondSelectionWorleyNoise3DJitter
    }
    
    if let bondAppearanceViewer: BondStructureEditor = object as? BondStructureEditor
    {
      self.drawBonds = bondAppearanceViewer.drawBonds
      self.bondScaleFactor = bondAppearanceViewer.bondScaleFactor
      self.bondColorMode = bondAppearanceViewer.bondColorMode
      
      self.bondAmbientOcclusion = bondAppearanceViewer.bondAmbientOcclusion
      
      self.bondHDR = bondAppearanceViewer.bondHDR
      self.bondHDRExposure = bondAppearanceViewer.bondHDRExposure
      
      self.bondHue = bondAppearanceViewer.bondHue
      self.bondSaturation = bondAppearanceViewer.bondSaturation
      self.bondValue = bondAppearanceViewer.bondValue
      
      self.bondAmbientColor = bondAppearanceViewer.bondAmbientColor
      self.bondDiffuseColor = bondAppearanceViewer.bondDiffuseColor
      self.bondSpecularColor = bondAppearanceViewer.bondSpecularColor
      self.bondAmbientIntensity = bondAppearanceViewer.bondAmbientIntensity
      self.bondDiffuseIntensity = bondAppearanceViewer.bondDiffuseIntensity
      self.bondSpecularIntensity = bondAppearanceViewer.bondSpecularIntensity
      self.bondShininess = bondAppearanceViewer.bondShininess
      
      self.bondSelectionStyle = bondAppearanceViewer.bondSelectionStyle
      self.bondSelectionIntensity = bondAppearanceViewer.bondSelectionIntensity
      self.bondSelectionScaling = bondAppearanceViewer.bondSelectionScaling
    }
    
    if let adsorptionViewer: VolumetricDataViewer = object.volumetricDataViewer
    {
      self.drawAdsorptionSurface = adsorptionViewer.drawAdsorptionSurface
      self.encompassingPowerOfTwoCubicGridSize = adsorptionViewer.encompassingPowerOfTwoCubicGridSize

      self.adsorptionSurfaceOpacity = adsorptionViewer.adsorptionSurfaceOpacity
      self.adsorptionTransparencyThreshold = adsorptionViewer.adsorptionTransparencyThreshold
      self.adsorptionSurfaceIsoValue = adsorptionViewer.adsorptionSurfaceIsoValue
      self.adsorptionSurfaceProbeMolecule = adsorptionViewer.adsorptionSurfaceProbeMolecule
      self.adsorptionSurfaceProbeEpsilon = adsorptionViewer.adsorptionSurfaceProbeEpsilon
      self.adsorptionSurfaceProbeSigma = adsorptionViewer.adsorptionSurfaceProbeSigma
      
      self.adsorptionSurfaceRenderingMethod = adsorptionViewer.adsorptionSurfaceRenderingMethod
      self.adsorptionVolumeTransferFunction = adsorptionViewer.adsorptionVolumeTransferFunction
      self.adsorptionVolumeStepLength = adsorptionViewer.adsorptionVolumeStepLength
      
      //self.minimumGridEnergyValue = adsorptionViewer.minimumGridEnergyValue
      
      self.adsorptionSurfaceHue = adsorptionViewer.adsorptionSurfaceHue
      self.adsorptionSurfaceSaturation = adsorptionViewer.adsorptionSurfaceSaturation
      self.adsorptionSurfaceValue = adsorptionViewer.adsorptionSurfaceValue
      
      self.adsorptionSurfaceFrontSideHDR = adsorptionViewer.adsorptionSurfaceFrontSideHDR
      self.adsorptionSurfaceFrontSideHDRExposure = adsorptionViewer.adsorptionSurfaceFrontSideHDRExposure
      self.adsorptionSurfaceFrontSideAmbientIntensity = adsorptionViewer.adsorptionSurfaceFrontSideAmbientIntensity
      self.adsorptionSurfaceFrontSideDiffuseIntensity = adsorptionViewer.adsorptionSurfaceFrontSideDiffuseIntensity
      self.adsorptionSurfaceFrontSideSpecularIntensity = adsorptionViewer.adsorptionSurfaceFrontSideSpecularIntensity
      self.adsorptionSurfaceFrontSideShininess = adsorptionViewer.adsorptionSurfaceFrontSideShininess
      self.adsorptionSurfaceFrontSideAmbientColor = adsorptionViewer.adsorptionSurfaceFrontSideAmbientColor
      self.adsorptionSurfaceFrontSideDiffuseColor = adsorptionViewer.adsorptionSurfaceFrontSideDiffuseColor
      self.adsorptionSurfaceFrontSideSpecularColor = adsorptionViewer.adsorptionSurfaceFrontSideSpecularColor
      
      self.adsorptionSurfaceBackSideHDR = adsorptionViewer.adsorptionSurfaceBackSideHDR
      self.adsorptionSurfaceBackSideHDRExposure = adsorptionViewer.adsorptionSurfaceBackSideHDRExposure
      self.adsorptionSurfaceBackSideAmbientIntensity = adsorptionViewer.adsorptionSurfaceBackSideAmbientIntensity
      self.adsorptionSurfaceBackSideDiffuseIntensity = adsorptionViewer.adsorptionSurfaceBackSideDiffuseIntensity
      self.adsorptionSurfaceBackSideSpecularIntensity = adsorptionViewer.adsorptionSurfaceBackSideSpecularIntensity
      self.adsorptionSurfaceBackSideShininess = adsorptionViewer.adsorptionSurfaceBackSideShininess
      self.adsorptionSurfaceBackSideAmbientColor = adsorptionViewer.adsorptionSurfaceBackSideAmbientColor
      self.adsorptionSurfaceBackSideDiffuseColor = adsorptionViewer.adsorptionSurfaceBackSideDiffuseColor
      self.adsorptionSurfaceBackSideSpecularColor = adsorptionViewer.adsorptionSurfaceBackSideSpecularColor
    }
    
    if let cellStructureViewer: StructuralPropertyEditor = object as? StructuralPropertyEditor
    {
      self.structureType = cellStructureViewer.structureType
      self.structureMaterialType = cellStructureViewer.structureMaterialType
      self.frameworkProbeMolecule = cellStructureViewer.frameworkProbeMolecule
      self.frameworkProbeEpsilon = cellStructureViewer.frameworkProbeEpsilon
      self.frameworkProbeSigma = cellStructureViewer.frameworkProbeSigma
      self.structureMass = cellStructureViewer.structureMass
      self.structureDensity = cellStructureViewer.structureDensity
      self.structureHeliumVoidFraction = cellStructureViewer.structureHeliumVoidFraction
      self.structureSpecificVolume = cellStructureViewer.structureSpecificVolume
      self.structureAccessiblePoreVolume = cellStructureViewer.structureAccessiblePoreVolume
      self.structureVolumetricNitrogenSurfaceArea = cellStructureViewer.structureVolumetricNitrogenSurfaceArea
      self.structureGravimetricNitrogenSurfaceArea = cellStructureViewer.structureGravimetricNitrogenSurfaceArea
      self.structureVolumetricWellSurfaceArea = cellStructureViewer.structureVolumetricWellSurfaceArea
      self.structureGravimetricWellSurfaceArea = cellStructureViewer.structureGravimetricWellSurfaceArea
      self.structureVolumetricGeometricSurfaceArea = cellStructureViewer.structureVolumetricGeometricSurfaceArea
      self.structureGravimetricGeometricSurfaceArea = cellStructureViewer.structureGravimetricGeometricSurfaceArea
      self.structureVolumetricVanDerWaalsGeometricSurfaceArea = cellStructureViewer.structureVolumetricVanDerWaalsGeometricSurfaceArea
      self.structureGravimetricVanDerWaalsGeometricSurfaceArea = cellStructureViewer.structureGravimetricVanDerWaalsGeometricSurfaceArea
      self.structureNumberOfChannelSystems = cellStructureViewer.structureNumberOfChannelSystems
      self.structureNumberOfInaccessiblePockets = cellStructureViewer.structureNumberOfInaccessiblePockets
      self.structureDimensionalityOfPoreSystem = cellStructureViewer.structureDimensionalityOfPoreSystem
      self.structureLargestCavityDiameter = cellStructureViewer.structureLargestCavityDiameter
      self.structureRestrictingPoreLimitingDiameter = cellStructureViewer.structureRestrictingPoreLimitingDiameter
      self.structureLargestCavityDiameterAlongAViablePath = cellStructureViewer.structureLargestCavityDiameterAlongAViablePath
      self.structureRestrictingPoreLimitingDiameter2 = cellStructureViewer.structureRestrictingPoreLimitingDiameter2
      self.structureLargestCavityDiameterAlongAViablePath2 = cellStructureViewer.structureLargestCavityDiameterAlongAViablePath2
      self.structureWindow1Size = cellStructureViewer.structureWindow1Size
      self.structureWindow2Size = cellStructureViewer.structureWindow2Size
      self.structureWindow3Size = cellStructureViewer.structureWindow3Size
      self.structureWindow1RingAtoms = cellStructureViewer.structureWindow1RingAtoms
      self.structureWindow2RingAtoms = cellStructureViewer.structureWindow2RingAtoms
      self.structureWindow3RingAtoms = cellStructureViewer.structureWindow3RingAtoms
    }
    
    if let annotationViewer: AnnotationEditor = object as? AnnotationEditor
    {
      self.atomTextType = annotationViewer.atomTextType
      self.atomTextFont = annotationViewer.atomTextFont
      self.atomTextAlignment = annotationViewer.atomTextAlignment
      self.atomTextStyle = annotationViewer.atomTextStyle
      self.atomTextColor = annotationViewer.atomTextColor
      self.atomTextScaling = annotationViewer.atomTextScaling
      self.atomTextOffset = annotationViewer.atomTextOffset
      self.atomTextGlowColor = annotationViewer.atomTextGlowColor
      self.atomTextEffect = annotationViewer.atomTextEffect
    }
    
    if let infoViewer: InfoEditor = object as? InfoEditor
    {
      self.authorFirstName = infoViewer.authorFirstName
      self.authorMiddleName = infoViewer.authorMiddleName
      self.authorLastName = infoViewer.authorLastName
      self.authorOrchidID = infoViewer.authorOrchidID
      self.authorResearcherID = infoViewer.authorResearcherID
      self.authorAffiliationUniversityName = infoViewer.authorAffiliationUniversityName
      self.authorAffiliationFacultyName = infoViewer.authorAffiliationFacultyName
      self.authorAffiliationInstituteName = infoViewer.authorAffiliationInstituteName
      self.authorAffiliationCityName = infoViewer.authorAffiliationCityName
      self.authorAffiliationCountryName = infoViewer.authorAffiliationCountryName
      
      self.creationDate = infoViewer.creationDate
      self.creationTemperature = infoViewer.creationTemperature
      self.creationTemperatureScale = infoViewer.creationTemperatureScale
      self.creationPressure = infoViewer.creationPressure
      self.creationPressureScale = infoViewer.creationPressureScale
      self.creationMethod = infoViewer.creationMethod
      self.creationUnitCellRelaxationMethod = infoViewer.creationUnitCellRelaxationMethod
      self.creationAtomicPositionsSoftwarePackage = infoViewer.creationAtomicPositionsSoftwarePackage
      self.creationAtomicPositionsIonsRelaxationAlgorithm = infoViewer.creationAtomicPositionsIonsRelaxationAlgorithm
      self.creationAtomicPositionsIonsRelaxationCheck = infoViewer.creationAtomicPositionsIonsRelaxationCheck
      self.creationAtomicPositionsForcefield = infoViewer.creationAtomicPositionsForcefield
      self.creationAtomicPositionsForcefieldDetails = infoViewer.creationAtomicPositionsForcefieldDetails
      self.creationAtomicChargesSoftwarePackage = infoViewer.creationAtomicChargesSoftwarePackage
      self.creationAtomicChargesAlgorithms = infoViewer.creationAtomicChargesAlgorithms
      self.creationAtomicChargesForcefield = infoViewer.creationAtomicChargesForcefield
      self.creationAtomicChargesForcefieldDetails = infoViewer.creationAtomicChargesForcefieldDetails
      
      self.experimentalMeasurementRadiation = infoViewer.experimentalMeasurementRadiation
      self.experimentalMeasurementWaveLength = infoViewer.experimentalMeasurementWaveLength
      self.experimentalMeasurementThetaMin = infoViewer.experimentalMeasurementThetaMin
      self.experimentalMeasurementThetaMax = infoViewer.experimentalMeasurementThetaMax
      self.experimentalMeasurementIndexLimitsHmin = infoViewer.experimentalMeasurementIndexLimitsHmin
      self.experimentalMeasurementIndexLimitsHmax = infoViewer.experimentalMeasurementIndexLimitsHmax
      self.experimentalMeasurementIndexLimitsKmin = infoViewer.experimentalMeasurementIndexLimitsKmin
      self.experimentalMeasurementIndexLimitsKmax = infoViewer.experimentalMeasurementIndexLimitsKmax
      self.experimentalMeasurementIndexLimitsLmin = infoViewer.experimentalMeasurementIndexLimitsLmin
      self.experimentalMeasurementIndexLimitsLmax = infoViewer.experimentalMeasurementIndexLimitsLmax
      self.experimentalMeasurementNumberOfSymmetryIndependentReflections = infoViewer.experimentalMeasurementNumberOfSymmetryIndependentReflections
      self.experimentalMeasurementSoftware = infoViewer.experimentalMeasurementSoftware
      self.experimentalMeasurementRefinementDetails = infoViewer.experimentalMeasurementRefinementDetails
      self.experimentalMeasurementGoodnessOfFit = infoViewer.experimentalMeasurementGoodnessOfFit
      self.experimentalMeasurementRFactorGt = infoViewer.experimentalMeasurementRFactorGt
      self.experimentalMeasurementRFactorAll = infoViewer.experimentalMeasurementRFactorAll
      
      self.chemicalFormulaMoiety = infoViewer.chemicalFormulaMoiety
      self.chemicalFormulaSum = infoViewer.chemicalFormulaSum
      self.chemicalNameSystematic = infoViewer.chemicalNameSystematic
      
      self.citationArticleTitle = infoViewer.citationArticleTitle
      self.citationAuthors = infoViewer.citationAuthors
      self.citationJournalTitle = infoViewer.citationJournalTitle
      self.citationJournalVolume = infoViewer.citationJournalVolume
      self.citationJournalNumber = infoViewer.citationJournalNumber
      self.citationDOI = infoViewer.citationDOI
      self.citationPublicationDate = infoViewer.citationPublicationDate
      self.citationDatebaseCodes = infoViewer.citationDatebaseCodes
    }
  }
  
  public required init(clone: Structure)
  {
    super.init()
    
    self.displayName = clone.displayName
    
    self.origin = clone.origin
    self.scaling = clone.scaling
    self.orientation = clone.orientation
    self.rotationDelta = clone.rotationDelta
    self.periodic = clone.periodic
    self.isVisible = clone.isVisible
    self.cell = clone.cell
    self.minimumGridEnergyValue = clone.minimumGridEnergyValue
    self.periodicDomain = clone.periodicDomain?.copy()
    self.proteinRibbon = clone.proteinRibbon?.copy()
    self.dnaRibbon = clone.dnaRibbon?.copy()
    self.energyGrid = clone.energyGrid.copy()
    self.volumetricGrid = clone.volumetricGrid?.copy()
    self.isMolecule = clone.isMolecule
    
    self.selectionCOMTranslation = clone.selectionCOMTranslation
    self.selectionRotationIndex = clone.selectionRotationIndex
    self.selectionBodyFixedBasis = clone.selectionBodyFixedBasis
    
    self.structureType = clone.structureType
    self.structureMaterialType = clone.structureMaterialType
    self.structureMass = clone.structureMass
    self.structureDensity = clone.structureDensity
    self.structureHeliumVoidFraction = clone.structureHeliumVoidFraction
    self.structureSpecificVolume = clone.structureSpecificVolume
    self.structureAccessiblePoreVolume = clone.structureAccessiblePoreVolume
    self.structureVolumetricNitrogenSurfaceArea = clone.structureVolumetricNitrogenSurfaceArea
    self.structureGravimetricNitrogenSurfaceArea = clone.structureGravimetricNitrogenSurfaceArea
    self.structureVolumetricWellSurfaceArea = clone.structureVolumetricWellSurfaceArea
    self.structureGravimetricWellSurfaceArea = clone.structureGravimetricWellSurfaceArea
    self.structureVolumetricGeometricSurfaceArea = clone.structureVolumetricGeometricSurfaceArea
    self.structureGravimetricGeometricSurfaceArea = clone.structureGravimetricGeometricSurfaceArea
    self.structureVolumetricVanDerWaalsGeometricSurfaceArea = clone.structureVolumetricVanDerWaalsGeometricSurfaceArea
    self.structureGravimetricVanDerWaalsGeometricSurfaceArea = clone.structureGravimetricVanDerWaalsGeometricSurfaceArea
    self.structureNumberOfChannelSystems = clone.structureNumberOfChannelSystems
    self.structureNumberOfInaccessiblePockets = clone.structureNumberOfInaccessiblePockets
    self.structureDimensionalityOfPoreSystem = clone.structureDimensionalityOfPoreSystem
    self.structureLargestCavityDiameter = clone.structureLargestCavityDiameter
    self.structureRestrictingPoreLimitingDiameter = clone.structureRestrictingPoreLimitingDiameter
    self.structureLargestCavityDiameterAlongAViablePath = clone.structureLargestCavityDiameterAlongAViablePath
    self.structureRestrictingPoreLimitingDiameter2 = clone.structureRestrictingPoreLimitingDiameter2
    self.structureLargestCavityDiameterAlongAViablePath2 = clone.structureLargestCavityDiameterAlongAViablePath2
    self.structureWindow1Size = clone.structureWindow1Size
    self.structureWindow2Size = clone.structureWindow2Size
    self.structureWindow3Size = clone.structureWindow3Size
    self.structureWindow1RingAtoms = clone.structureWindow1RingAtoms
    self.structureWindow2RingAtoms = clone.structureWindow2RingAtoms
    self.structureWindow3RingAtoms = clone.structureWindow3RingAtoms
    
    self.blockingPockets = clone.blockingPockets
    self.blockingPocketProbeMolecule = clone.blockingPocketProbeMolecule
    self.blockingPocketProbeEpsilon = clone.blockingPocketProbeEpsilon
    self.blockingPocketProbeSigma = clone.blockingPocketProbeSigma
    self.drawBlockingPockets = clone.drawBlockingPockets
    self.applyBlockingPockets = clone.applyBlockingPockets
    
    self.blockingPocketsFrontSideHDR = clone.blockingPocketsFrontSideHDR
    self.blockingPocketsFrontSideHDRExposure = clone.blockingPocketsFrontSideHDRExposure
    self.blockingPocketsFrontSideAmbientColor = clone.blockingPocketsFrontSideAmbientColor
    self.blockingPocketsFrontSideDiffuseColor = clone.blockingPocketsFrontSideDiffuseColor
    self.blockingPocketsFrontSideSpecularColor = clone.blockingPocketsFrontSideSpecularColor
    self.blockingPocketsFrontSideAmbientIntensity = clone.blockingPocketsFrontSideAmbientIntensity
    self.blockingPocketsFrontSideDiffuseIntensity = clone.blockingPocketsFrontSideDiffuseIntensity
    self.blockingPocketsFrontSideSpecularIntensity = clone.blockingPocketsFrontSideSpecularIntensity
    self.blockingPocketsFrontSideShininess = clone.blockingPocketsFrontSideShininess
    
    
    self.authorFirstName = clone.authorFirstName
    self.authorMiddleName = clone.authorMiddleName
    self.authorLastName = clone.authorLastName
    self.authorOrchidID = clone.authorOrchidID
    self.authorResearcherID = clone.authorResearcherID
    self.authorAffiliationUniversityName = clone.authorAffiliationUniversityName
    self.authorAffiliationFacultyName = clone.authorAffiliationFacultyName
    self.authorAffiliationInstituteName = clone.authorAffiliationInstituteName
    self.authorAffiliationCityName = clone.authorAffiliationCityName
    self.authorAffiliationCountryName = clone.authorAffiliationCountryName
    
    // primitive properties
    self.primitiveTransformationMatrix = clone.primitiveTransformationMatrix
    self.primitiveOrientation = clone.primitiveOrientation
    self.primitiveRotationDelta = clone.primitiveRotationDelta
    
    self.primitiveOpacity = clone.primitiveOpacity
    self.primitiveIsCapped = clone.primitiveIsCapped
    self.primitiveIsFractional = clone.primitiveIsFractional
    self.primitiveNumberOfSides = clone.primitiveNumberOfSides
    self.primitiveThickness = clone.primitiveThickness
    
    self.primitiveHue = clone.primitiveHue
    self.primitiveSaturation = clone.primitiveSaturation
    self.primitiveValue = clone.primitiveValue
    
    self.primitiveSelectionStyle = clone.primitiveSelectionStyle
    self.primitiveSelectionScaling = clone.primitiveSelectionScaling
    self.primitiveSelectionStripesDensity = clone.primitiveSelectionStripesDensity
    self.primitiveSelectionStripesFrequency = clone.primitiveSelectionStripesFrequency
    self.primitiveSelectionWorleyNoise3DFrequency = clone.primitiveSelectionWorleyNoise3DFrequency
    self.primitiveSelectionWorleyNoise3DJitter = clone.primitiveSelectionWorleyNoise3DJitter
    self.primitiveSelectionIntensity = clone.primitiveSelectionIntensity
    
    
    self.primitiveFrontSideHDR = clone.primitiveFrontSideHDR
    self.primitiveFrontSideHDRExposure = clone.primitiveFrontSideHDRExposure
    self.primitiveFrontSideAmbientColor = clone.primitiveFrontSideAmbientColor
    self.primitiveFrontSideDiffuseColor = clone.primitiveFrontSideDiffuseColor
    self.primitiveFrontSideSpecularColor = clone.primitiveFrontSideSpecularColor
    self.primitiveFrontSideAmbientIntensity = clone.primitiveFrontSideAmbientIntensity
    self.primitiveFrontSideDiffuseIntensity = clone.primitiveFrontSideDiffuseIntensity
    self.primitiveFrontSideSpecularIntensity = clone.primitiveFrontSideSpecularIntensity
    self.primitiveFrontSideShininess = clone.primitiveFrontSideShininess
    
    self.primitiveBackSideHDR = clone.primitiveBackSideHDR
    self.primitiveBackSideHDRExposure = clone.primitiveBackSideHDRExposure
    self.primitiveBackSideAmbientColor = clone.primitiveBackSideAmbientColor
    self.primitiveBackSideDiffuseColor = clone.primitiveBackSideDiffuseColor
    self.primitiveBackSideSpecularColor = clone.primitiveBackSideSpecularColor
    self.primitiveBackSideAmbientIntensity = clone.primitiveBackSideAmbientIntensity
    self.primitiveBackSideDiffuseIntensity = clone.primitiveBackSideDiffuseIntensity
    self.primitiveBackSideSpecularIntensity = clone.primitiveBackSideSpecularIntensity
    self.primitiveBackSideShininess = clone.primitiveBackSideShininess
    
    // atoms
    self.drawAtoms = clone.drawAtoms
    
    self.atomRepresentationType = clone.atomRepresentationType
    self.atomRepresentationStyle = clone.atomRepresentationStyle
    self.atomEdgeCueing = clone.atomEdgeCueing
    self.atomForceFieldIdentifier = clone.atomForceFieldIdentifier
    self.atomForceFieldOrder = clone.atomForceFieldOrder
    self.atomColorSchemeIdentifier = clone.atomColorSchemeIdentifier
    self.atomColorSchemeOrder = clone.atomColorSchemeOrder
    
    self.atomSelectionStyle = clone.atomSelectionStyle
    self.atomSelectionStripesDensity = clone.atomSelectionStripesDensity
    self.atomSelectionStripesFrequency = clone.atomSelectionStripesFrequency
    self.atomSelectionWorleyNoise3DFrequency = clone.atomSelectionWorleyNoise3DFrequency
    self.atomSelectionWorleyNoise3DJitter = clone.atomSelectionWorleyNoise3DJitter
    self.atomSelectionScaling = clone.atomSelectionScaling
    self.atomSelectionIntensity = clone.atomSelectionIntensity
    
    self.atomHue = clone.atomHue
    self.atomSaturation = clone.atomSaturation
    self.atomValue = clone.atomValue
    self.atomScaleFactor = clone.atomScaleFactor
    
    self.atomAmbientOcclusion = clone.atomAmbientOcclusion
    self.atomAmbientOcclusionPatchNumber = clone.atomAmbientOcclusionPatchNumber
    self.atomAmbientOcclusionTextureSize = clone.atomAmbientOcclusionTextureSize
    self.atomAmbientOcclusionPatchSize = clone.atomAmbientOcclusionPatchSize
    self.atomCacheAmbientOcclusionTexture = clone.atomCacheAmbientOcclusionTexture
    
    self.atomHDR = clone.atomHDR
    self.atomHDRExposure = clone.atomHDRExposure
    self.atomSelectionIntensity = clone.atomSelectionIntensity
    
    self.atomAmbientColor = clone.atomAmbientColor
    self.atomDiffuseColor = clone.atomDiffuseColor
    self.atomSpecularColor = clone.atomSpecularColor
    self.atomAmbientIntensity = clone.atomAmbientIntensity
    self.atomDiffuseIntensity = clone.atomDiffuseIntensity
    self.atomSpecularIntensity = clone.atomSpecularIntensity
    self.atomShininess = clone.atomShininess
    
    // bonds
    self.drawBonds = clone.drawBonds
    
    self.bondScaleFactor = clone.bondScaleFactor
    self.bondColorMode = clone.bondColorMode
    
    self.bondAmbientColor = clone.bondAmbientColor
    self.bondDiffuseColor = clone.bondDiffuseColor
    self.bondSpecularColor = clone.bondSpecularColor
    self.bondAmbientIntensity = clone.bondAmbientIntensity
    self.bondDiffuseIntensity = clone.bondDiffuseIntensity
    self.bondSpecularIntensity = clone.bondSpecularIntensity
    self.bondShininess = clone.bondShininess

    self.bondHDR = clone.bondHDR
    self.bondHDRExposure = clone.bondHDRExposure
    self.bondSelectionStyle = clone.bondSelectionStyle
    self.bondSelectionStripesDensity = clone.bondSelectionStripesDensity
    self.bondSelectionStripesFrequency = clone.bondSelectionStripesFrequency
    self.bondSelectionWorleyNoise3DFrequency = clone.bondSelectionWorleyNoise3DFrequency
    self.bondSelectionWorleyNoise3DJitter = clone.bondSelectionWorleyNoise3DJitter
    self.bondSelectionScaling = clone.bondSelectionScaling
    self.bondSelectionIntensity = clone.bondSelectionIntensity
    
    self.bondHue = clone.bondHue
    self.bondSaturation = clone.bondSaturation
    self.bondValue = clone.bondValue
    
    self.bondAmbientOcclusion = clone.bondAmbientOcclusion
    
    // text properties
    self.atomTextType = clone.atomTextType
    self.atomTextFont = clone.atomTextFont
    self.atomTextScaling = clone.atomTextScaling
    self.atomTextColor = clone.atomTextColor
    self.atomTextGlowColor = clone.atomTextGlowColor
    self.atomTextStyle = clone.atomTextStyle
    self.atomTextEffect = clone.atomTextEffect
    self.atomTextAlignment = clone.atomTextAlignment
    self.atomTextOffset = clone.atomTextOffset
    
    // unit cell
    self.drawUnitCell = clone.drawUnitCell
    self.unitCellScaleFactor = clone.unitCellScaleFactor
    self.unitCellDiffuseColor = clone.unitCellDiffuseColor
    self.unitCellDiffuseIntensity = clone.unitCellDiffuseIntensity
    
    self.renderLocalAxis = RKLocalAxes(axes: clone.renderLocalAxis)
    
    // adsorption surface
    self.frameworkProbeMolecule = clone.frameworkProbeMolecule
    self.frameworkProbeEpsilon = clone.frameworkProbeEpsilon
    self.frameworkProbeSigma = clone.frameworkProbeSigma

    self.drawAdsorptionSurface = clone.drawAdsorptionSurface
    self.adsorptionSurfaceRenderingMethod = clone.adsorptionSurfaceRenderingMethod
    self.adsorptionVolumeTransferFunction = clone.adsorptionVolumeTransferFunction
    self.adsorptionVolumeStepLength = clone.adsorptionVolumeStepLength
    self.adsorptionSurfaceOpacity = clone.adsorptionSurfaceOpacity
    self.adsorptionTransparencyThreshold = clone.adsorptionTransparencyThreshold
    self.adsorptionSurfaceIsoValue = clone.adsorptionSurfaceIsoValue
    
    self.encompassingPowerOfTwoCubicGridSize = clone.encompassingPowerOfTwoCubicGridSize
    self.adsorptionSurfaceNumberOfTriangles = clone.adsorptionSurfaceNumberOfTriangles
    
    self.adsorptionSurfaceProbeMolecule = clone.adsorptionSurfaceProbeMolecule
    self.adsorptionSurfaceProbeEpsilon = clone.adsorptionSurfaceProbeEpsilon
    self.adsorptionSurfaceProbeSigma = clone.adsorptionSurfaceProbeSigma
    
    self.adsorptionSurfaceHue = clone.adsorptionSurfaceHue
    self.adsorptionSurfaceSaturation = clone.adsorptionSurfaceSaturation
    self.adsorptionSurfaceValue = clone.adsorptionSurfaceValue
    
    self.adsorptionSurfaceFrontSideHDR = clone.adsorptionSurfaceFrontSideHDR
    self.adsorptionSurfaceFrontSideHDRExposure = clone.adsorptionSurfaceFrontSideHDRExposure
    self.adsorptionSurfaceFrontSideAmbientColor = clone.adsorptionSurfaceFrontSideAmbientColor
    self.adsorptionSurfaceFrontSideDiffuseColor = clone.adsorptionSurfaceFrontSideDiffuseColor
    self.adsorptionSurfaceFrontSideSpecularColor = clone.adsorptionSurfaceFrontSideSpecularColor
    self.adsorptionSurfaceFrontSideDiffuseIntensity = clone.adsorptionSurfaceFrontSideDiffuseIntensity
    self.adsorptionSurfaceFrontSideAmbientIntensity = clone.adsorptionSurfaceFrontSideAmbientIntensity
    self.adsorptionSurfaceFrontSideSpecularIntensity = clone.adsorptionSurfaceFrontSideSpecularIntensity
    self.adsorptionSurfaceFrontSideShininess = clone.adsorptionSurfaceFrontSideShininess
    
    self.adsorptionSurfaceBackSideHDR = clone.adsorptionSurfaceBackSideHDR
    self.adsorptionSurfaceBackSideHDRExposure = clone.adsorptionSurfaceBackSideHDRExposure
    self.adsorptionSurfaceBackSideAmbientColor = clone.adsorptionSurfaceBackSideAmbientColor
    self.adsorptionSurfaceBackSideDiffuseColor = clone.adsorptionSurfaceBackSideDiffuseColor
    self.adsorptionSurfaceBackSideSpecularColor = clone.adsorptionSurfaceBackSideSpecularColor
    self.adsorptionSurfaceBackSideDiffuseIntensity = clone.adsorptionSurfaceBackSideDiffuseIntensity
    self.adsorptionSurfaceBackSideAmbientIntensity = clone.adsorptionSurfaceBackSideAmbientIntensity
    self.adsorptionSurfaceBackSideSpecularIntensity = clone.adsorptionSurfaceBackSideSpecularIntensity
    self.adsorptionSurfaceBackSideShininess = clone.adsorptionSurfaceBackSideShininess
    

    self.creationDate = clone.creationDate
    self.creationTemperature = clone.creationTemperature
    self.creationTemperatureScale = clone.creationTemperatureScale
    self.creationPressure = clone.creationPressure
    self.creationPressureScale = clone.creationPressureScale
    self.creationMethod = clone.creationMethod
    self.creationUnitCellRelaxationMethod = clone.creationUnitCellRelaxationMethod
    self.creationAtomicPositionsSoftwarePackage = clone.creationAtomicPositionsSoftwarePackage
    self.creationAtomicPositionsIonsRelaxationAlgorithm = clone.creationAtomicPositionsIonsRelaxationAlgorithm
    self.creationAtomicPositionsIonsRelaxationCheck = clone.creationAtomicPositionsIonsRelaxationCheck
    self.creationAtomicPositionsForcefield = clone.creationAtomicPositionsForcefield
    self.creationAtomicPositionsForcefieldDetails = clone.creationAtomicPositionsForcefieldDetails
    self.creationAtomicChargesSoftwarePackage = clone.creationAtomicChargesSoftwarePackage
    self.creationAtomicChargesAlgorithms = clone.creationAtomicChargesAlgorithms
    self.creationAtomicChargesForcefield = clone.creationAtomicChargesForcefield
    self.creationAtomicChargesForcefieldDetails = clone.creationAtomicChargesForcefieldDetails
    
    self.chemicalFormulaMoiety = clone.chemicalFormulaMoiety
    self.chemicalFormulaSum = clone.chemicalFormulaSum
    self.chemicalNameSystematic = clone.chemicalNameSystematic
    self.cellFormulaUnitsZ = clone.cellFormulaUnitsZ
    
    
    self.citationArticleTitle = clone.citationArticleTitle
    self.citationJournalTitle = clone.citationJournalTitle
    self.citationAuthors = clone.citationAuthors
    self.citationJournalVolume = clone.citationJournalVolume
    self.citationJournalNumber = clone.citationJournalNumber
    self.citationJournalPageNumbers = clone.citationJournalPageNumbers
    self.citationDOI = clone.citationDOI
    self.citationPublicationDate = clone.citationPublicationDate
    self.citationDatebaseCodes = clone.citationDatebaseCodes
    
    self.experimentalMeasurementRadiation = clone.experimentalMeasurementRadiation
    self.experimentalMeasurementWaveLength = clone.experimentalMeasurementWaveLength
    self.experimentalMeasurementThetaMin = clone.experimentalMeasurementThetaMin
    self.experimentalMeasurementThetaMax = clone.experimentalMeasurementThetaMax
    self.experimentalMeasurementIndexLimitsHmin = clone.experimentalMeasurementIndexLimitsHmin
    self.experimentalMeasurementIndexLimitsHmax = clone.experimentalMeasurementIndexLimitsHmax
    self.experimentalMeasurementIndexLimitsKmin = clone.experimentalMeasurementIndexLimitsKmin
    self.experimentalMeasurementIndexLimitsKmax = clone.experimentalMeasurementIndexLimitsKmax
    self.experimentalMeasurementIndexLimitsLmin = clone.experimentalMeasurementIndexLimitsLmin
    self.experimentalMeasurementIndexLimitsLmax = clone.experimentalMeasurementIndexLimitsLmax
    self.experimentalMeasurementNumberOfSymmetryIndependentReflections = clone.experimentalMeasurementNumberOfSymmetryIndependentReflections
    self.experimentalMeasurementSoftware = clone.experimentalMeasurementSoftware
    self.experimentalMeasurementRefinementDetails = clone.experimentalMeasurementRefinementDetails
    self.experimentalMeasurementGoodnessOfFit = clone.experimentalMeasurementGoodnessOfFit
    self.experimentalMeasurementRFactorGt = clone.experimentalMeasurementRFactorGt
    self.experimentalMeasurementRFactorAll = clone.experimentalMeasurementRFactorAll
    
    // clone atoms and bonds
    clone.atomTreeController.tag()
    clone.bondSetController.tag()
    
    let binaryAtomEncoder: BinaryEncoder = BinaryEncoder()
    binaryAtomEncoder.encode(clone.atomTreeController)
    let atomData: Data = Data(binaryAtomEncoder.data)
    
    let binaryBondEncoder: BinaryEncoder = BinaryEncoder()
    binaryBondEncoder.encode(clone.bondSetController)
    let bondData: Data = Data(binaryBondEncoder.data)
    
    do
    {
      self.atomTreeController = try BinaryDecoder(data: [UInt8](atomData)).decode(SKAtomTreeController.self)
      self.bondSetController = try BinaryDecoder(data: [UInt8](bondData)).decode(SKBondSetController.self)
      
      self.bondSetController.restoreBonds(atomTreeController: self.atomTreeController)
    }
    catch
    {
      debugPrint("Error")
    }
    
    //restore selection
    let tags: Set<Int> = Set(clone.atomTreeController.selectedTreeNodes.map{$0.representedObject.tag})
    let atomTreeNodes: [SKAtomTreeNode] = self.atomTreeController.flattenedLeafNodes()
    self.atomTreeController.selectedTreeNodes = Set(atomTreeNodes.filter{tags.contains($0.representedObject.tag)})
    self.bondSetController.selectedObjects = clone.bondSetController.selectedObjects
    
    if self.proteinRibbon != nil || self.dnaRibbon != nil
    {
      self.rebuildBackbone()
    }
  }
  
  // MARK: - Composed Structure Factories
  
  public static func crystal(name: String = "", spaceGroupHallNumber: Int = 1) -> Structure
  {
    let structure: Structure = Structure(name: name)
    structure.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: spaceGroupHallNumber),
                                              coordinateRepresentation: .fractional,
                                              periodicFollowsDrawUnitCell: false,
                                              hasExternalPeriodicBonds: true)
    structure.drawUnitCell = true
    structure.reComputeBoundingBox()
    return structure
  }
  
  public static func crystal(from object: Object) -> Structure
  {
    let structure: Structure = Structure(from: object)
    let sourceSpaceGroup: SKSpacegroup = object.spaceGroupEditor?.spaceGroup ?? SKSpacegroup(HallNumber: 1)
    structure.periodicDomain = PeriodicDomain(spaceGroup: sourceSpaceGroup,
                                              coordinateRepresentation: .fractional,
                                              periodicFollowsDrawUnitCell: false,
                                              hasExternalPeriodicBonds: true)
    if let atomViewer: AtomViewer = object as? AtomViewer, !atomViewer.isFractional
    {
      structure.atomTreeController.flattenedLeafNodes().forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = fract(structure.cell.convertToFractional(pos))
      }
    }
    structure.drawUnitCell = true
    structure.expandSymmetry()
    structure.reComputeBoundingBox()
    structure.reComputeBonds()
    structure.atomTreeController.tag()
    structure.bondSetController.tag()
    return structure
  }
  
  public static func molecularCrystal(name: String = "", spaceGroupHallNumber: Int = 1) -> Structure
  {
    let structure: Structure = Structure(name: name)
    structure.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: spaceGroupHallNumber),
                                              coordinateRepresentation: .cartesian,
                                              periodicFollowsDrawUnitCell: true,
                                              hasExternalPeriodicBonds: false)
    structure.drawUnitCell = true
    structure.reComputeBoundingBox()
    return structure
  }
  
  public static func molecularCrystal(from object: Object) -> Structure
  {
    let structure: Structure = Structure(from: object)
    let sourceSpaceGroup: SKSpacegroup = object.spaceGroupEditor?.spaceGroup ?? SKSpacegroup(HallNumber: 1)
    structure.periodicDomain = PeriodicDomain(spaceGroup: sourceSpaceGroup,
                                              coordinateRepresentation: .cartesian,
                                              periodicFollowsDrawUnitCell: true,
                                              hasExternalPeriodicBonds: false)
    if let atomViewer: AtomViewer = object as? AtomViewer, atomViewer.isFractional
    {
      structure.atomTreeController.flattenedLeafNodes().forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = structure.cell.convertToCartesian(pos)
      }
    }
    structure.drawUnitCell = true
    structure.expandSymmetry()
    structure.reComputeBoundingBox()
    structure.reComputeBonds()
    structure.atomTreeController.tag()
    structure.bondSetController.tag()
    return structure
  }
  
  public static func molecule(name: String = "") -> Structure
  {
    let structure: Structure = Structure(name: name)
    structure.isMolecule = true
    structure.drawUnitCell = false
    structure.reComputeBoundingBox()
    return structure
  }
  
  public static func molecule(from object: Object) -> Structure
  {
    let structure: Structure = Structure(from: object)
    structure.isMolecule = true
    if let atomViewer: AtomViewer = object as? AtomViewer, atomViewer.isFractional
    {
      structure.atomTreeController.flattenedLeafNodes().forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = structure.cell.convertToCartesian(pos)
      }
    }
    structure.drawUnitCell = false
    structure.expandSymmetry()
    structure.reComputeBoundingBox()
    structure.reComputeBonds()
    structure.atomTreeController.tag()
    structure.bondSetController.tag()
    return structure
  }
  
  public static func protein(name: String = "") -> Structure
  {
    let structure: Structure = Structure(name: name)
    structure.proteinRibbon = ProteinRibbonComponent()
    structure.drawUnitCell = false
    structure.drawAtoms = false
    structure.drawBonds = false
    structure.reComputeBoundingBox()
    return structure
  }
  
  public static func protein(from object: Object) -> Structure
  {
    let structure: Structure = Structure(from: object)
    structure.proteinRibbon = (object as? Structure)?.proteinRibbon?.copy() ?? ProteinRibbonComponent()
    if let atomViewer: AtomViewer = object as? AtomViewer, atomViewer.isFractional
    {
      structure.atomTreeController.flattenedLeafNodes().forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = structure.cell.convertToCartesian(pos)
      }
    }
    structure.drawUnitCell = false
    structure.expandSymmetry()
    structure.reComputeBoundingBox()
    structure.reComputeBonds()
    structure.atomTreeController.tag()
    structure.bondSetController.tag()
    structure.rebuildBackbone()
    return structure
  }
  
  public static func proteinCrystal(name: String = "", spaceGroupHallNumber: Int = 1) -> Structure
  {
    let structure: Structure = Structure(name: name)
    structure.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: spaceGroupHallNumber),
                                              coordinateRepresentation: .cartesian,
                                              periodicFollowsDrawUnitCell: true,
                                              hasExternalPeriodicBonds: false)
    structure.proteinRibbon = ProteinRibbonComponent()
    structure.drawUnitCell = true
    structure.drawAtoms = false
    structure.drawBonds = false
    structure.reComputeBoundingBox()
    return structure
  }
  
  public static func proteinCrystal(from object: Object) -> Structure
  {
    let structure: Structure = Structure(from: object)
    let sourceSpaceGroup: SKSpacegroup = object.spaceGroupEditor?.spaceGroup ?? SKSpacegroup(HallNumber: 1)
    structure.periodicDomain = PeriodicDomain(spaceGroup: sourceSpaceGroup,
                                              coordinateRepresentation: .cartesian,
                                              periodicFollowsDrawUnitCell: true,
                                              hasExternalPeriodicBonds: false)
    structure.proteinRibbon = (object as? Structure)?.proteinRibbon?.copy() ?? ProteinRibbonComponent()
    if let atomViewer: AtomViewer = object as? AtomViewer, atomViewer.isFractional
    {
      structure.atomTreeController.flattenedLeafNodes().forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = structure.cell.convertToCartesian(pos)
      }
    }
    structure.drawUnitCell = true
    structure.expandSymmetry()
    structure.reComputeBoundingBox()
    structure.reComputeBonds()
    structure.atomTreeController.tag()
    structure.bondSetController.tag()
    structure.rebuildBackbone()
    return structure
  }
  
  public static func dna(name: String = "") -> Structure
  {
    let structure: Structure = Structure(name: name)
    structure.dnaRibbon = DNARibbonComponent()
    structure.drawUnitCell = false
    structure.drawAtoms = false
    structure.drawBonds = false
    structure.reComputeBoundingBox()
    return structure
  }
  
  public static func dna(from object: Object) -> Structure
  {
    let structure: Structure = Structure(from: object)
    structure.dnaRibbon = (object as? Structure)?.dnaRibbon?.copy() ?? DNARibbonComponent()
    if let atomViewer: AtomViewer = object as? AtomViewer, atomViewer.isFractional
    {
      structure.atomTreeController.flattenedLeafNodes().forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = structure.cell.convertToCartesian(pos)
      }
    }
    _ = DNAAtomTreeBuilder.applyHierarchyIfNeeded(to: structure.atomTreeController)
    structure.drawUnitCell = false
    structure.expandSymmetry()
    structure.reComputeBoundingBox()
    structure.reComputeBonds()
    structure.atomTreeController.tag()
    structure.bondSetController.tag()
    structure.rebuildBackbone()
    return structure
  }
  
  public static func dnaCrystal(name: String = "", spaceGroupHallNumber: Int = 1) -> Structure
  {
    let structure: Structure = Structure(name: name)
    structure.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: spaceGroupHallNumber),
                                              coordinateRepresentation: .cartesian,
                                              periodicFollowsDrawUnitCell: true,
                                              hasExternalPeriodicBonds: false)
    structure.dnaRibbon = DNARibbonComponent()
    structure.drawUnitCell = true
    structure.drawAtoms = false
    structure.drawBonds = false
    structure.reComputeBoundingBox()
    return structure
  }
  
  public static func dnaCrystal(from object: Object) -> Structure
  {
    let structure: Structure = Structure(from: object)
    let sourceSpaceGroup: SKSpacegroup = object.spaceGroupEditor?.spaceGroup ?? SKSpacegroup(HallNumber: 1)
    structure.periodicDomain = PeriodicDomain(spaceGroup: sourceSpaceGroup,
                                              coordinateRepresentation: .cartesian,
                                              periodicFollowsDrawUnitCell: true,
                                              hasExternalPeriodicBonds: false)
    structure.dnaRibbon = (object as? Structure)?.dnaRibbon?.copy() ?? DNARibbonComponent()
    if let atomViewer: AtomViewer = object as? AtomViewer, atomViewer.isFractional
    {
      structure.atomTreeController.flattenedLeafNodes().forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = structure.cell.convertToCartesian(pos)
      }
    }
    _ = DNAAtomTreeBuilder.applyHierarchyIfNeeded(to: structure.atomTreeController)
    structure.drawUnitCell = true
    structure.expandSymmetry()
    structure.reComputeBoundingBox()
    structure.reComputeBonds()
    structure.atomTreeController.tag()
    structure.bondSetController.tag()
    structure.rebuildBackbone()
    return structure
  }
  
  public static func vaspVolumetric(name: String,
                                    dimensions: SIMD3<Int32>,
                                    spacing: SIMD3<Double>,
                                    cell: SKCell,
                                    data: Data,
                                    range: (Double, Double),
                                    average: Double,
                                    variance: Double,
                                    VASPType: SKStructure.VASPType) -> Structure
  {
    let structure: Structure = Structure(name: name)
    structure.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                              coordinateRepresentation: .fractional,
                                              periodicFollowsDrawUnitCell: false,
                                              hasExternalPeriodicBonds: true)
    structure.cell = cell
    structure.volumetricGrid = VolumetricGridComponent(dimensions: dimensions,
                                                       spacing: spacing,
                                                       range: range,
                                                       data: data,
                                                       average: average,
                                                       variance: variance,
                                                       vaspType: VASPType,
                                                       sourceKind: .VASPVolumetricData)
    structure.minimumGridEnergyValue = Float(range.0)
    structure.maximumGridEnergyValue = Float(0.0)
    structure.adsorptionSurfaceIsoValue = average
    structure.adsorptionSurfaceRenderingMethod = .isoSurface
    structure.adsorptionVolumeTransferFunction = .CoolWarmDiverging
    structure.drawAdsorptionSurface = true
    let k: Int = VolumetricGridComponent.powerOfTwoCubicGridExponent(for: dimensions)
    structure.encompassingPowerOfTwoCubicGridSize = k
    structure.adsorptionVolumeStepLength = VolumetricGridComponent.defaultVolumeStepLength(forPowerOfTwoExponent: k)
    return structure
  }
  
  public static func vaspVolumetric(from object: Object) -> Structure
  {
    let structure: Structure = Structure(from: object)
    structure.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                              coordinateRepresentation: .fractional,
                                              periodicFollowsDrawUnitCell: false,
                                              hasExternalPeriodicBonds: true)
    if let viewer: VolumetricDataViewer = object.volumetricDataViewer
    {
      let grid: VolumetricGridComponent = VolumetricGridComponent(copying: viewer, sourceKind: .VASPVolumetricData)
      if let sourceStructure: Structure = object as? Structure
      {
        grid.vaspType = sourceStructure.VASPType
      }
      structure.volumetricGrid = grid
    }
    else
    {
      let grid: VolumetricGridComponent = VolumetricGridComponent()
      grid.sourceKind = .VASPVolumetricData
      structure.volumetricGrid = grid
    }
    return structure
  }
  
  public static func gaussianCubeVolumetric(name: String,
                                            dimensions: SIMD3<Int32>,
                                            spacing: SIMD3<Double>,
                                            cell: SKCell,
                                            data: Data,
                                            range: (Double, Double),
                                            average: Double,
                                            variance: Double) -> Structure
  {
    let structure: Structure = Structure(name: name)
    structure.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                              coordinateRepresentation: .fractional,
                                              periodicFollowsDrawUnitCell: false,
                                              hasExternalPeriodicBonds: true)
    structure.cell = cell
    structure.volumetricGrid = VolumetricGridComponent(dimensions: dimensions,
                                                       spacing: spacing,
                                                       range: range,
                                                       data: data,
                                                       average: average,
                                                       variance: variance,
                                                       sourceKind: .GaussianCubeVolumetricData)
    structure.minimumGridEnergyValue = Float(range.0)
    structure.maximumGridEnergyValue = Float(0.0)
    structure.adsorptionSurfaceIsoValue = average
    structure.adsorptionSurfaceRenderingMethod = .isoSurface
    structure.adsorptionVolumeTransferFunction = .CoolWarmDiverging
    structure.drawAdsorptionSurface = true
    let k: Int = VolumetricGridComponent.powerOfTwoCubicGridExponent(for: dimensions)
    structure.encompassingPowerOfTwoCubicGridSize = k
    structure.adsorptionVolumeStepLength = VolumetricGridComponent.defaultVolumeStepLength(forPowerOfTwoExponent: k)
    return structure
  }
  
  public static func gaussianCubeVolumetric(from object: Object) -> Structure
  {
    let structure: Structure = Structure(from: object)
    structure.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                              coordinateRepresentation: .fractional,
                                              periodicFollowsDrawUnitCell: false,
                                              hasExternalPeriodicBonds: true)
    if let viewer: VolumetricDataViewer = object.volumetricDataViewer
    {
      structure.volumetricGrid = VolumetricGridComponent(copying: viewer, sourceKind: .GaussianCubeVolumetricData)
    }
    else
    {
      let grid: VolumetricGridComponent = VolumetricGridComponent()
      grid.sourceKind = .GaussianCubeVolumetricData
      structure.volumetricGrid = grid
    }
    return structure
  }
  
  // MARK: -
  // MARK: AtomVisualAppearanceViewer protocol redirected functions
  
  public func getRepresentationColorScheme() -> String?
  {
    return self.atomColorSchemeIdentifier
  }
  
  public func setRepresentationColorScheme(colorSet: SKColorSet)
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    setRepresentationColorScheme(colorSet: colorSet, for: asymmetricAtoms)
  }

  public func setRepresentationColorScheme(colorSet: SKColorSet, for asymmetricAtoms: [SKAsymmetricAtom])
  {
    for asymmetricAtom in asymmetricAtoms
    {
      asymmetricAtom.color = resolvedColor(of: asymmetricAtom, colorSet: colorSet)
    }
  }
  
  // a user-set override takes precedence over the color set
  public func resolvedColor(of asymmetricAtom: SKAsymmetricAtom, colorSet: SKColorSet) -> NSColor
  {
    if let colorOverride: NSColor = asymmetricAtom.colorOverride
    {
      return colorOverride
    }
    
    let uniqueForceFieldName: String = asymmetricAtom.uniqueForceFieldName
    let chemicalElement: String = PredefinedElements.sharedInstance.elementSet[asymmetricAtom.elementIdentifier].chemicalSymbol
    
    switch(self.atomColorSchemeOrder)
    {
    case .elementOnly:
      return colorSet[chemicalElement] ?? NSColor.black
    case .forceFieldOnly:
      return colorSet[uniqueForceFieldName] ?? NSColor.black
    case .forceFieldFirst:
      return colorSet[uniqueForceFieldName] ?? colorSet[chemicalElement] ?? NSColor.black
    }
  }

  // sets the user color overrides (nil restores the color-set color) and re-resolves the colors of the atoms
  public func setColorOverrides(_ colorOverrides: [NSColor?], for asymmetricAtoms: [SKAsymmetricAtom], colorSets: SKColorSets)
  {
    for (asymmetricAtom, colorOverride) in zip(asymmetricAtoms, colorOverrides)
    {
      asymmetricAtom.colorOverride = colorOverride
    }
    setRepresentationColorScheme(colorSets: colorSets, for: asymmetricAtoms)
  }

  
  public func setRepresentationColorScheme(scheme: String?, colorSets: SKColorSets)
  {
    if let scheme = scheme
    {
      self.atomColorSchemeIdentifier = scheme
      
      if let colorSet: SKColorSet = colorSets[scheme]
      {
        setRepresentationColorScheme(colorSet: colorSet)
      }
    }
  }
  
  public func setRepresentationColorScheme(colorSets: SKColorSets, for asymmetricAtoms: [SKAsymmetricAtom])
  {
    if let colorSet: SKColorSet = colorSets[self.atomColorSchemeIdentifier]
    {
      setRepresentationColorScheme(colorSet: colorSet, for: asymmetricAtoms)
    }
  }
  
  public func getRepresentationColorOrder() -> SKColorSets.ColorOrder?
  {
      return self.atomColorSchemeOrder
  }
  
  public func setRepresentationColorOrder(order: SKColorSets.ColorOrder?, colorSets: SKColorSets)
  {
    if let order = order
    {
      self.atomColorSchemeOrder = order
      
      let asymmetricAtoms: [SKAsymmetricAtom] = atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
      for asymmetricAtom in asymmetricAtoms
      {
        if let colorSet: SKColorSet = colorSets[self.atomColorSchemeIdentifier]
        {
          asymmetricAtom.color = resolvedColor(of: asymmetricAtom, colorSet: colorSet)
        }
      }
    }
  }
  
  public func applyRepresentationColorOrder(colorSets: SKColorSets)
  {
    setRepresentationColorOrder(order: atomColorSchemeOrder, colorSets: colorSets)
  }
  
  
  
  public func unknownForceFieldNames(forceField: String, forceFieldSets: SKForceFieldSets) -> [String]
  {
    if let forceFieldSet: SKForceFieldSet = forceFieldSets[forceField]
    {
      let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    
      return asymmetricAtoms.map{$0.uniqueForceFieldName}.filter{
      forceFieldSet[$0] == nil}
    }
    return []
  }
  
  public func getRepresentationForceField() -> String?
  {
    return self.atomForceFieldIdentifier
  }
  
  public func setRepresentationForceField(forceField: String?, forceFieldSet: SKForceFieldSet)
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    
    self.setRepresentationForceField(forceField: forceField, forceFieldSet: forceFieldSet, for: asymmetricAtoms)
  }
  
  public func setRepresentationForceField(forceField: String?, forceFieldSet: SKForceFieldSet, for asymmetricAtoms: [SKAsymmetricAtom])
  {
    // Keep the inspector identifier in sync with the applied set. Scene(parser:)
    // uses this overload; without this, open-as-document leaves "Default" in the UI
    // even when TraPPE parameters were applied for zeolites.
    if let forceField = forceField
    {
      self.atomForceFieldIdentifier = forceField
    }
    
    if SKForceFieldSet.isAluminosilicateFamily(forceFieldSet.displayName)
    {
      assignAluminosilicateOxygenTypes(to: asymmetricAtoms)
    }
    else
    {
      for atom in asymmetricAtoms where atom.uniqueForceFieldName == SKForceFieldSet.bridgingAluminumOxygenIdentifier && forceFieldSet[SKForceFieldSet.bridgingAluminumOxygenIdentifier] == nil
      {
        atom.uniqueForceFieldName = "O"
      }
    }
    
    for atom in asymmetricAtoms
    {
      let type: SKForceFieldType? = resolvedForceFieldType(for: atom, in: forceFieldSet)
      atom.potentialParameters = type?.potentialParameters ?? SIMD2<Double>(0.0, 0.0)
      atom.bondDistanceCriteria = type?.userDefinedRadius ?? ((self.atomForceFieldOrder == .forceFieldOnly) ? 1.0 : 0.0)
      if SKForceFieldSet.isAluminosilicateFamily(forceFieldSet.displayName)
      {
        atom.charge = type?.charge ?? 0.0
      }
    }
    
    applyRepresentationDrawRadius(to: asymmetricAtoms)
  }
  
  private func resolvedForceFieldType(for atom: SKAsymmetricAtom, in forceFieldSet: SKForceFieldSet) -> SKForceFieldType?
  {
    let elementString: String = PredefinedElements.sharedInstance.elementSet[atom.elementIdentifier].chemicalSymbol
    switch(self.atomForceFieldOrder)
    {
    case .elementOnly:
      return forceFieldSet[atom.uniqueForceFieldName] ?? forceFieldSet[elementString] ?? SKForceFieldSet.defaultType(symbol: elementString)
    case .forceFieldOnly:
      return forceFieldSet[atom.uniqueForceFieldName] ?? SKForceFieldSet.defaultType(symbol: elementString)
    case .forceFieldFirst:
      return forceFieldSet[atom.uniqueForceFieldName] ?? forceFieldSet[elementString] ?? SKForceFieldSet.defaultType(symbol: elementString)
    }
  }
  
  private func assignAluminosilicateOxygenTypes(to asymmetricAtoms: [SKAsymmetricAtom])
  {
    func fractionalPositions(atomicNumbers: Set<Int>) -> [SIMD3<Double>]
    {
      var result: [SIMD3<Double>] = []
      for atom in asymmetricAtoms where atomicNumbers.contains(atom.elementIdentifier)
      {
        if atom.copies.isEmpty
        {
          result.append(atom.position)
        }
        else
        {
          result.append(contentsOf: atom.copies.map(\.position))
        }
      }
      return result
    }
    
    let tPositions: [SIMD3<Double>] = fractionalPositions(atomicNumbers: SKForceFieldSet.trivalentTAtomAtomicNumbers)
    let unitCell: double3x3 = cell.unitCell
    for atom in asymmetricAtoms where atom.elementIdentifier == 8
    {
      if atom.uniqueForceFieldName != "O" && atom.uniqueForceFieldName != SKForceFieldSet.bridgingAluminumOxygenIdentifier
      {
        continue
      }
      let oxygenPositions: [SIMD3<Double>] = atom.copies.isEmpty ? [atom.position] : atom.copies.map(\.position)
      let bridgesAluminum: Bool = oxygenPositions.contains {
        SKForceFieldSet.isBridgingAluminumOxygen(oxygenFractional: $0, tAtomFractionals: tPositions, unitCell: unitCell)
      }
      atom.uniqueForceFieldName = bridgesAluminum ? SKForceFieldSet.bridgingAluminumOxygenIdentifier : "O"
    }
  }
  
  
  public func setRepresentationForceField(forceField: String?, forceFieldSets: SKForceFieldSets)
  {
    if let forceField = forceField
    {
      self.atomForceFieldIdentifier = forceField
      setRepresentationForceField(forceField: forceField, forceFieldSet: forceFieldSets.resolvedSet(named: forceField))
    }
  }
  
  public func setRepresentationForceField(forceField: String?, forceFieldSets: SKForceFieldSets, for asymmetricAtoms: [SKAsymmetricAtom])
  {
    if let forceField = forceField
    {
      self.atomForceFieldIdentifier = forceField
      setRepresentationForceField(forceField: forceField, forceFieldSet: forceFieldSets.resolvedSet(named: forceField), for: asymmetricAtoms)
    }
  }
  
  public func getRepresentationForceFieldOrder() -> SKForceFieldSets.ForceFieldOrder?
  {
    return self.atomForceFieldOrder
  }
  
  public func setRepresentationForceFieldOrder(order: SKForceFieldSets.ForceFieldOrder?, forceFieldSet: SKForceFieldSet)
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
        
    switch(self.atomForceFieldOrder)
    {
      case .elementOnly:
        asymmetricAtoms.forEach{$0.potentialParameters = forceFieldSet[PredefinedElements.sharedInstance.elementSet[$0.elementIdentifier].chemicalSymbol]?.potentialParameters ?? SIMD2<Double>(0.0,0.0)}
      case .forceFieldOnly:
        asymmetricAtoms.forEach{$0.potentialParameters = forceFieldSet[$0.uniqueForceFieldName]?.potentialParameters ?? SIMD2<Double>(0.0,0.0)}
      case .forceFieldFirst:
        asymmetricAtoms.forEach{$0.potentialParameters = forceFieldSet[$0.uniqueForceFieldName]?.potentialParameters ?? forceFieldSet[PredefinedElements.sharedInstance.elementSet[$0.elementIdentifier].chemicalSymbol]?.potentialParameters ?? SIMD2<Double>(0.0,0.0)}
    }
    asymmetricAtoms.forEach { atom in
      if SKForceFieldSet.isAluminosilicateFamily(forceFieldSet.displayName),
         let type = resolvedForceFieldType(for: atom, in: forceFieldSet)
      {
        atom.charge = type.charge
      }
    }
    if atomRepresentationType == .forcefield
    {
      applyRepresentationDrawRadius(to: asymmetricAtoms)
    }
  }
  
  
  public func containsOnlySolventAtoms() -> Bool
  {
    var anyAtom: Bool = false
    for node in atomTreeController.flattenedLeafNodes()
    {
      if !node.representedObject.solvent {return false}
      anyAtom = true
    }
    return anyAtom
  }
  
  public func setBondScaleFactor(_ value: Double)
  {
    bondScaleFactor = value
    if atomRepresentationType == .unity
    {
      for node in atomTreeController.flattenedLeafNodes()
      {
        node.representedObject.drawRadius = value
      }
    }
  }
  
  public func setRepresentationForceFieldOrder(order: SKForceFieldSets.ForceFieldOrder?, forceFieldSets: SKForceFieldSets)
  {
    if let order = order
    {
      self.atomForceFieldOrder = order
      setRepresentationForceFieldOrder(order: order, forceFieldSet: forceFieldSets.resolvedSet(named: self.atomForceFieldIdentifier))
    }
  }
  
  
  public func applyRepresentationForceField(forceFieldSets: SKForceFieldSets)
  {
    setRepresentationForceField(forceField: atomForceFieldIdentifier, forceFieldSets: forceFieldSets)
  }
  
  public func getRepresentationStyle() -> Structure.RepresentationStyle?
  {
    return atomRepresentationStyle
  }
  
  public func setRepresentationStyle(style: Structure.RepresentationStyle?)
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    self.setRepresentationStyle(style: style, for: asymmetricAtoms)
  }
  
  public func applyRepresentationStyle()
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    self.setRepresentationStyle(style: atomRepresentationStyle, for: asymmetricAtoms)
  }
  
  /// Fancy-style lighting and AO settings used for VDW atoms, without changing draw flags or representation type.
  public func applyFancyAmbientOcclusionLighting()
  {
    atomRepresentationStyle = .fancy
    atomAmbientOcclusion = true
    atomHDR = false
    atomHue = 1.0
    atomSaturation = 0.5
    atomValue = 1.0
    atomAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    atomSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    atomAmbientIntensity = 1.0
    atomDiffuseIntensity = 0.0
    atomSpecularIntensity = 0.2
    atomShininess = 4.0
  }
  
  public func setRepresentationStyle(style: Structure.RepresentationStyle?, for asymmetricAtoms: [SKAsymmetricAtom])
  {
    if let style = style
    {
      atomRepresentationStyle = style
      let preserveAtomBondVisibility: Bool = (self.proteinRibbon != nil)

      // QuteMol is the style of Tarini, Cignoni and Montani, which pairs occlusion with both of their
      // cues; Fancy is the same material without them, and the remaining named styles are plainly lit
      // and take none either. A custom style is left alone, its cueing being whatever the user set by
      // hand. The recheck reads the cueing back, so switching the cues off by hand turns QuteMol into
      // Fancy, and switching them on turns Fancy into QuteMol.
      if style != .custom
      {
        self.atomEdgeCueing = (style == .quteMol) ? .contoursAndHalos : .off
      }
      
      switch(atomRepresentationStyle)
      {
      case .custom:
        break
      case .default:
        if !preserveAtomBondVisibility
        {
          self.drawAtoms = true
        }
        self.atomAmbientOcclusion = false
        self.atomScaleFactor = 0.7
        self.atomHue = 1.0
        self.atomSaturation = 1.0
        self.atomValue = 1.0
        self.atomAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.atomSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.atomHDR = true
        self.atomHDRExposure = 1.5
        self.atomAmbientIntensity = 0.2
        self.atomDiffuseIntensity = 1.0
        self.atomSpecularIntensity = 1.0
        self.atomShininess = 6.0
        self.atomColorSchemeIdentifier = SKColorSets.ColorScheme.jmol.rawValue
        self.atomColorSchemeOrder = .elementOnly
        
        if !preserveAtomBondVisibility
        {
          self.drawBonds = true
        }
        self.bondAmbientOcclusion = false
        self.bondColorMode = .uniform
        self.bondScaleFactor = 0.15
        self.bondAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.bondDiffuseColor = NSColor(red: 0.8, green: 0.8, blue: 0.8, alpha: 1.0)
        self.bondSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.bondAmbientIntensity = 0.35
        self.bondDiffuseIntensity = 1.0
        self.bondSpecularIntensity = 1.0
        self.bondShininess = 4.0
        self.bondHDR = true
        self.bondHDRExposure = 1.5
        self.bondHue = 1.0
        self.bondSaturation = 1.0
        self.bondValue = 1.0
        
        self.atomSelectionStyle = .WorleyNoise3D
        self.atomSelectionScaling = 1.0
        self.atomSelectionIntensity = 0.7
        self.atomSelectionStripesDensity = 0.25
        self.atomSelectionStripesFrequency = 12.0
        
        self.bondSelectionStyle = .WorleyNoise3D
        self.bondSelectionScaling = 1.0
        self.bondSelectionIntensity = 0.7
        self.bondSelectionStripesDensity = 0.25
        self.bondSelectionStripesFrequency = 12.0
        
        self.setRepresentationType(type: .sticks_and_balls)
      case .fancy, .quteMol:
        if !preserveAtomBondVisibility
        {
          self.drawAtoms = true
        }
        self.atomAmbientOcclusion = true
        self.atomHue = 1.0
        self.atomScaleFactor = 1.0
        self.atomSaturation = 0.5
        self.atomValue = 1.0
        self.atomAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.atomSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.atomHDR = false
        self.atomAmbientIntensity = 1.0
        self.atomDiffuseIntensity = 0.0
        self.atomSpecularIntensity = 0.2
        self.atomShininess = 4.0
        self.atomScaleFactor = 1.0
        self.atomColorSchemeIdentifier = SKColorSets.ColorScheme.rasmol.rawValue
        self.atomColorSchemeOrder = .elementOnly
        
        if !preserveAtomBondVisibility
        {
          self.drawBonds = false
        }
        // the style asks for occlusion on the atoms, so the bonds get it as well for the times the bonds
        // are kept visible; it is the only style that occludes anything
        self.bondAmbientOcclusion = true
        
        self.atomSelectionStyle = .WorleyNoise3D
        self.atomSelectionScaling = 1.0
        self.atomSelectionIntensity = 0.4
        self.atomSelectionStripesDensity = 0.25
        self.atomSelectionStripesFrequency = 12.0
        
        self.bondSelectionStyle = .WorleyNoise3D
        self.bondSelectionScaling = 1.0
        self.bondSelectionIntensity = 0.4
        self.bondSelectionStripesDensity = 0.25
        self.bondSelectionStripesFrequency = 12.0
        
        self.setRepresentationType(type: .vdw)
      case .licorice:
        if !preserveAtomBondVisibility
        {
          self.drawAtoms = true
        }
        self.atomAmbientOcclusion = false
        self.atomHue = 1.0
        self.atomSaturation = 1.0
        self.atomValue = 1.0
        self.atomAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.atomSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.atomAmbientIntensity = 0.1
        self.atomDiffuseIntensity = 1.0
        self.atomSpecularIntensity = 1.0
        self.atomShininess = 4.0
        self.atomHDR = true
        self.atomHDRExposure = 1.5
        self.atomScaleFactor = 1.0
        self.atomColorSchemeIdentifier = SKColorSets.ColorScheme.jmol.rawValue
        self.atomColorSchemeOrder = .elementOnly
        
        if !preserveAtomBondVisibility
        {
          self.drawBonds = true
        }
        self.bondAmbientOcclusion = false
        self.bondColorMode = .split
        self.bondScaleFactor = 0.25
        self.bondAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.bondDiffuseColor = NSColor(red: 0.8, green: 0.8, blue: 0.8, alpha: 1.0)
        self.bondSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.bondAmbientIntensity = 0.1
        self.bondDiffuseIntensity = 1.0
        self.bondSpecularIntensity = 1.0
        self.bondShininess = 4.0
        self.bondHDR = true
        self.bondHDRExposure = 1.5
        self.bondSelectionIntensity = 0.5
        self.bondHue = 1.0
        self.bondSaturation = 1.0
        self.bondValue = 1.0
        
        self.atomSelectionStyle = .WorleyNoise3D
        self.atomSelectionScaling = 1.0
        self.atomSelectionIntensity = 0.8
        self.atomSelectionStripesDensity = 0.25
        self.atomSelectionStripesFrequency = 12.0
        
        self.bondSelectionStyle = .WorleyNoise3D
        self.bondSelectionScaling = 1.0
        self.bondSelectionIntensity = 0.8
        self.bondSelectionStripesDensity = 0.25
        self.bondSelectionStripesFrequency = 12.0
        
        self.setRepresentationType(type: .unity)
      case .objects:
        atomAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        atomSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        atomAmbientIntensity = 0.1
        atomDiffuseIntensity = 0.6
        atomSpecularIntensity = 0.1
        atomShininess = 4.0
        if !preserveAtomBondVisibility
        {
          drawAtoms = true
        }
        atomScaleFactor = 1.0
        atomColorSchemeIdentifier = SKColorSets.ColorScheme.jmol.rawValue
        atomColorSchemeOrder = .elementOnly
        atomAmbientOcclusion = false
        
        self.setRepresentationType(type: .unity)
      }
    }
    
    
    applyRepresentationDrawRadius(to: asymmetricAtoms)
  }
  
  public func setRepresentationStyle(style: Structure.RepresentationStyle?, colorSets: SKColorSets)
  {
    setRepresentationStyle(style: style)
    if let style = style
    {
      switch(style)
      {
      case .custom:
        break
      case .default:
        self.setRepresentationColorScheme(scheme: SKColorSets.ColorScheme.jmol.rawValue, colorSets: colorSets)
      case .fancy, .quteMol:
        self.setRepresentationColorScheme(scheme: SKColorSets.ColorScheme.rasmol.rawValue, colorSets: colorSets)
      case .licorice:
        self.setRepresentationColorScheme(scheme: SKColorSets.ColorScheme.jmol.rawValue, colorSets: colorSets)
      case .objects:
        self.setRepresentationColorScheme(scheme: SKColorSets.ColorScheme.jmol.rawValue, colorSets: colorSets)
      }
    }
  }
  
  public func recheckRepresentationStyle()
  {
    // every branch of the setter leaves atom and bond visibility alone for proteins, which are
    // normally shown as ribbons rather than as atoms, so the check must not insist on it either
    let preserveAtomBondVisibility: Bool = (self.proteinRibbon != nil)
    let atomsDrawn: Bool = preserveAtomBondVisibility || self.drawAtoms == true
    let bondsDrawn: Bool = preserveAtomBondVisibility || self.drawBonds == true
    let bondsHidden: Bool = preserveAtomBondVisibility || self.drawBonds == false

    if atomsDrawn &&
       (self.atomHue ==~ 1.0) &&
       (self.atomSaturation ==~ 1.0) &&
       (self.atomValue ==~ 1.0) &&
       (abs(self.atomAmbientColor.redComponent - 1.0) < 1e-3) &&
       (abs(self.atomAmbientColor.greenComponent - 1.0) < 1e-3) &&
       (abs(self.atomAmbientColor.blueComponent - 1.0) < 1e-3) &&
       (abs(self.atomAmbientColor.alphaComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.redComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.greenComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.blueComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.alphaComponent - 1.0) < 1e-3) &&
       self.atomHDR == true &&
       (self.atomHDRExposure ==~ 1.5) &&
       self.atomAmbientOcclusion == false &&
       (self.atomAmbientIntensity ==~ 0.2) &&
       (self.atomDiffuseIntensity ==~ 1.0) &&
       (self.atomSpecularIntensity ==~ 1.0) &&
       (self.atomShininess ==~ 6.0) &&
       (self.atomScaleFactor ==~ 0.7) &&
       self.atomRepresentationType == .sticks_and_balls &&
       self.atomColorSchemeIdentifier == SKColorSets.ColorScheme.jmol.rawValue &&
       self.atomColorSchemeOrder == .elementOnly &&
       bondsDrawn &&
       self.bondColorMode == .uniform &&
       (self.bondScaleFactor ==~ 0.15) &&
       self.bondAmbientOcclusion == false &&
       self.bondHDR == true &&
       (self.bondHDRExposure ==~ 1.5) &&
      (abs(self.bondAmbientColor.redComponent - 1.0) < 1e-3) &&
      (abs(self.bondAmbientColor.greenComponent - 1.0) < 1e-3) &&
      (abs(self.bondAmbientColor.blueComponent - 1.0) < 1e-3) &&
      (abs(self.bondAmbientColor.alphaComponent - 1.0) < 1e-3) &&
      (abs(self.bondDiffuseColor.redComponent - 0.8) < 1e-3) &&
      (abs(self.bondDiffuseColor.greenComponent - 0.8) < 1e-3) &&
      (abs(self.bondDiffuseColor.blueComponent - 0.8) < 1e-3) &&
      (abs(self.bondDiffuseColor.alphaComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.redComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.greenComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.blueComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.alphaComponent - 1.0) < 1e-3) &&
       (self.bondAmbientIntensity ==~  0.35) &&
       (self.bondDiffuseIntensity ==~  1.0) &&
       (self.bondSpecularIntensity ==~  1.0) &&
       (self.bondShininess ==~  4.0) &&
       (self.bondHue ==~  1.0) &&
       (self.bondSaturation ==~  1.0) &&
       (self.bondValue ==~  1.0)  &&
      self.atomSelectionStyle == .WorleyNoise3D &&
      (self.atomSelectionScaling ==~ 1.0)  &&
      (self.atomSelectionIntensity ==~ 0.7)  &&
      (self.atomSelectionStripesDensity ==~ 0.25) &&
      (self.atomSelectionStripesFrequency ==~ 12.0) &&
      self.bondSelectionStyle == .WorleyNoise3D &&
      (self.bondSelectionScaling ==~ 1.0) &&
      (self.bondSelectionIntensity ==~ 0.7) &&
      (self.bondSelectionStripesDensity ==~ 0.25) &&
      (self.bondSelectionStripesFrequency ==~ 12.0) &&
      self.atomEdgeCueing == .off
    {
      self.atomRepresentationStyle = .default
    }
    else if (self.atomHue ==~ 1.0) &&
       (self.atomSaturation ==~ 0.5) &&
       (self.atomValue ==~ 1.0) &&
       (abs(self.atomAmbientColor.redComponent - 1.0) < 1e-3) &&
       (abs(self.atomAmbientColor.greenComponent - 1.0) < 1e-3) &&
       (abs(self.atomAmbientColor.blueComponent - 1.0) < 1e-3) &&
       (abs(self.atomAmbientColor.alphaComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.redComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.greenComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.blueComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.alphaComponent - 1.0) < 1e-3) &&
       atomsDrawn &&
       bondsHidden &&
       self.atomHDR == false &&
       self.atomAmbientOcclusion == true &&
       self.bondAmbientOcclusion == true &&
       (self.atomAmbientIntensity ==~ 1.0) &&
       (self.atomDiffuseIntensity ==~ 0.0) &&
       (self.atomSpecularIntensity ==~ 0.2) &&
       (self.atomShininess ==~ 4.0) &&
       (self.atomScaleFactor ==~ 1.0) &&
       self.atomRepresentationType == .vdw &&
       self.atomColorSchemeIdentifier == SKColorSets.ColorScheme.rasmol.rawValue &&
       self.atomColorSchemeOrder == .elementOnly &&
      self.atomSelectionStyle == .WorleyNoise3D &&
      (self.atomSelectionScaling ==~ 1.0)  &&
      (self.atomSelectionIntensity ==~ 0.4)  &&
      (self.atomSelectionStripesDensity ==~ 0.25) &&
      (self.atomSelectionStripesFrequency ==~ 12.0) &&
      self.bondSelectionStyle == .WorleyNoise3D &&
      (self.bondSelectionScaling ==~ 1.0) &&
      (self.bondSelectionIntensity ==~ 0.4) &&
      (self.bondSelectionStripesDensity ==~ 0.25) &&
      (self.bondSelectionStripesFrequency ==~ 12.0) &&
      (self.atomEdgeCueing == .off || self.atomEdgeCueing == .contoursAndHalos)
    {
      // Fancy and QuteMol share their material and differ only in the cues, so the cueing is what
      // names them; either cue on its own is a hand-made setting and so stays Custom
      self.atomRepresentationStyle = (self.atomEdgeCueing == .contoursAndHalos) ? .quteMol : .fancy
    }
    else if atomsDrawn &&
      (self.atomHue ==~ 1.0) &&
      (self.atomSaturation ==~ 1.0) &&
      (self.atomValue ==~ 1.0) &&
      self.atomRepresentationType == .unity &&
      self.atomColorSchemeIdentifier == SKColorSets.ColorScheme.jmol.rawValue &&
      self.atomColorSchemeOrder == .elementOnly &&
      (self.atomScaleFactor ==~ 1.0) &&
      self.atomHDR == true &&
      (self.atomHDRExposure ==~ 1.5) &&
      self.atomAmbientOcclusion == false &&
      (self.atomAmbientIntensity ==~ 0.1) &&
      (self.atomDiffuseIntensity ==~ 1.0) &&
      (self.atomSpecularIntensity ==~ 1.0) &&
      (self.atomShininess ==~ 4.0) &&
      bondsDrawn &&
      self.bondColorMode == .split &&
      (self.bondScaleFactor ==~ 0.25) &&
      self.bondAmbientOcclusion == false &&
      self.bondHDR == true &&
      (self.bondHDRExposure ==~ 1.5) &&
      (abs(self.bondAmbientColor.redComponent - 1.0) < 1e-3) &&
      (abs(self.bondAmbientColor.greenComponent - 1.0) < 1e-3) &&
      (abs(self.bondAmbientColor.blueComponent - 1.0) < 1e-3) &&
      (abs(self.bondAmbientColor.alphaComponent - 1.0) < 1e-3) &&
      (abs(self.bondDiffuseColor.redComponent - 0.8) < 1e-3) &&
      (abs(self.bondDiffuseColor.greenComponent - 0.8) < 1e-3) &&
      (abs(self.bondDiffuseColor.blueComponent - 0.8) < 1e-3) &&
      (abs(self.bondDiffuseColor.alphaComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.redComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.greenComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.blueComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.alphaComponent - 1.0) < 1e-3) &&
      (self.bondAmbientIntensity ==~  0.1) &&
      (self.bondDiffuseIntensity ==~  1.0) &&
      (self.bondSpecularIntensity ==~  1.0) &&
      (self.bondShininess ==~  4.0) &&
      (self.bondHue ==~  1.0) &&
      (self.bondSaturation ==~  1.0) &&
      (self.bondValue ==~  1.0) &&
      self.atomSelectionStyle == .WorleyNoise3D &&
      (self.atomSelectionScaling ==~ 1.0)  &&
      (self.atomSelectionIntensity ==~ 0.8)  &&
      (self.atomSelectionStripesDensity ==~ 0.25) &&
      (self.atomSelectionStripesFrequency ==~ 12.0) &&
      self.bondSelectionStyle == .WorleyNoise3D &&
      (self.bondSelectionScaling ==~ 1.0) &&
      (self.bondSelectionIntensity ==~ 0.8) &&
      (self.bondSelectionStripesDensity ==~ 0.25) &&
      (self.bondSelectionStripesFrequency ==~ 12.0) &&
      self.atomEdgeCueing == .off
    {
      self.atomRepresentationStyle = .licorice
    }
    else if atomsDrawn &&
      self.atomRepresentationType == .unity &&
      self.atomColorSchemeIdentifier == SKColorSets.ColorScheme.jmol.rawValue &&
      self.atomColorSchemeOrder == .elementOnly &&
      (self.atomScaleFactor ==~ 1.0) &&
      self.atomAmbientOcclusion == false &&
      (self.atomAmbientIntensity ==~ 0.1) &&
      (self.atomDiffuseIntensity ==~ 0.6) &&
      (self.atomSpecularIntensity ==~ 0.1) &&
      (self.atomShininess ==~ 4.0) &&
      self.atomEdgeCueing == .off
    {
      self.atomRepresentationStyle = .objects
    }
    else
    {
      self.atomRepresentationStyle = .custom
    }
  }
  
  
  public func getRepresentationType() -> Structure.RepresentationType?
  {
    return self.atomRepresentationType
  }
  
  public func setRepresentationType(type: Structure.RepresentationType?)
  {
    if let type = type
    {
      self.atomRepresentationType = type
      
      let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
      applyRepresentationType(type, to: asymmetricAtoms)
    }
  }
  
  public func setRepresentationType(type: Structure.RepresentationType?, for asymmetricAtoms: [SKAsymmetricAtom])
  {
    if let type = type
    {
      self.atomRepresentationType = type
      applyRepresentationType(type, to: asymmetricAtoms)
    }
  }
  
  public var isUnity: Bool
  {
    return self.atomRepresentationType == .unity
  }
  
  public func drawRadius(elementId: Int) -> Double
  {
    switch(self.atomRepresentationType)
    {
    case .vdw:
      return PredefinedElements.sharedInstance.elementSet[elementId].VDWRadius
    case .sticks_and_balls:
      return PredefinedElements.sharedInstance.elementSet[elementId].covalentRadius
    case .unity:
      return bondScaleFactor
    case .forcefield:
      let symbol: String = PredefinedElements.sharedInstance.elementSet[elementId].chemicalSymbol
      let sigma: Double = SKForceFieldSet.defaultType(symbol: symbol)?.potentialParameters.y ?? 0.0
      return SKGeometricSurface.inflatedRadius(atomSigma: sigma, probeSigma: 0.0)
    }
  }
  
  /// Space-filling force-field atoms use the same bond thickness as van der Waals; Unity is the licorice stick.
  private func applyRepresentationType(_ type: RepresentationType, to atoms: [SKAsymmetricAtom])
  {
    switch type
    {
    case .sticks_and_balls, .vdw, .forcefield:
      bondScaleFactor = 0.15
    case .unity:
      bondScaleFactor = 0.25
    }
    applyRepresentationDrawRadius(to: atoms)
  }
  
  /// Writes each atom's draw radius from the current representation. Forcefield uses half the
  /// atom's Lennard-Jones sigma, matching the geometric surface at vanishing probe size.
  private func applyRepresentationDrawRadius(to atoms: [SKAsymmetricAtom])
  {
    switch atomRepresentationType
    {
    case .vdw:
      atoms.forEach { $0.drawRadius = PredefinedElements.sharedInstance.elementSet[$0.elementIdentifier].VDWRadius }
    case .sticks_and_balls:
      atoms.forEach { $0.drawRadius = PredefinedElements.sharedInstance.elementSet[$0.elementIdentifier].covalentRadius }
    case .unity:
      atoms.forEach { $0.drawRadius = bondScaleFactor }
    case .forcefield:
      atoms.forEach { $0.drawRadius = SKGeometricSurface.inflatedRadius(atomSigma: $0.potentialParameters.y, probeSigma: 0.0) }
    }
  }
  
  // MARK: Measuring distance, angle, and dihedral-angles
  // =====================================================================
  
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
  
  public func bendAngle(_ atomA: SKAtomCopy, _ atomB: SKAtomCopy, _ atomC:SKAtomCopy) -> Double
   {
     let posA: SIMD3<Double> = atomA.position
     let posB: SIMD3<Double> = atomB.position
     let posC: SIMD3<Double> = atomC.position
     
     let dr1: SIMD3<Double> = posA - posB
     let dr2: SIMD3<Double> = posC - posB
     
     let vectorAB: SIMD3<Double> = normalize(dr1)
     let vectorBC: SIMD3<Double> = normalize(dr2)
     
     return acos(dot(vectorAB, vectorBC))
   }
  
  public static func distance(_ atom1: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>), _ atom2: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>)) -> (Double, Double?)
  {
    var periodicLength: Double? = nil
    if(atom1.structure === atom2.structure && atom1.structure.periodic)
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
    if((atomA.structure === atomB.structure) && (atomB.structure === atomC.structure) && atomA.structure.periodic)
    {
      // Don't rotate, because for distances in the same structure we need to apply the periodic boundary conditions.
      // The rotation would be the same anyway, but applyFullCellBoundaryCondition can only be applied in the unrotated frame.
      let cartesianPositionA: SIMD3<Double> = atomA.structure.absoluteCartesianModelPosition(for: atomA.copy.position, replicaPosition: atomA.replicaPosition)
      let cartesianPositionB: SIMD3<Double> = atomB.structure.absoluteCartesianModelPosition(for: atomB.copy.position, replicaPosition: atomB.replicaPosition)
      let cartesianPositionC: SIMD3<Double> = atomC.structure.absoluteCartesianModelPosition(for: atomC.copy.position, replicaPosition: atomC.replicaPosition)
      let dr1: SIMD3<Double> = atomA.structure.cell.applyFullCellBoundaryCondition(cartesianPositionA - cartesianPositionB)
      let dr2: SIMD3<Double> = atomA.structure.cell.applyFullCellBoundaryCondition(cartesianPositionC - cartesianPositionB)
      
      let vectorAB: SIMD3<Double> = normalize(dr1)
      let vectorBC: SIMD3<Double> = normalize(dr2)
      
      periodicAngle =  acos(dot(vectorAB, vectorBC))
    }

    let cartesianPositionA: SIMD3<Double> = atomA.structure.absoluteCartesianScenePosition(for: atomA.copy.position, replicaPosition: atomA.replicaPosition)
    let cartesianPositionB: SIMD3<Double> = atomB.structure.absoluteCartesianScenePosition(for: atomB.copy.position, replicaPosition: atomB.replicaPosition)
    let cartesianPositionC: SIMD3<Double> = atomC.structure.absoluteCartesianScenePosition(for: atomC.copy.position, replicaPosition: atomC.replicaPosition)
    let dr1: SIMD3<Double> = cartesianPositionA - cartesianPositionB
    let dr2: SIMD3<Double> = cartesianPositionC - cartesianPositionB
    
    let vectorAB: SIMD3<Double> = normalize(dr1)
    let vectorBC: SIMD3<Double> = normalize(dr2)
    
    return (acos(dot(vectorAB, vectorBC)), periodicAngle)
  }
  
  public static func dihedralAngle(_ atomA: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>), _ atomB: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>), _ atomC: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>), _ atomD: (structure: RKRenderObject, copy: SKAtomCopy, replicaPosition: SIMD3<Int32>)) -> (Double, Double?)
  {
    var periodicAngle: Double? = nil
    if((atomA.structure === atomB.structure) && (atomB.structure === atomC.structure) && (atomC.structure === atomD.structure) && atomA.structure.periodic)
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
      
      let dotAB = dot(Dab,Dbc)
      let dotCD = dot(Dcd,Dbc)
      
      let dr = normalize(Dab - dotAB * Dbc)
      let ds = normalize(Dcd - dotCD * Dbc)
      
      // compute Cos(Phi)
      // Phi is defined in protein convention Phi(trans)=Pi
      let cosPhi: Double = max(-1.0, min(1.0, dot(dr,ds)))
      
      let Pb: SIMD3<Double> = cross(Dbc, Dab)
      let Pc: SIMD3<Double> = cross(Dbc, Dcd)
      
      let sign: Double = dot(Dbc, cross(Pb, Pc))
      
      let Phi: Double = sign > 0.0 ? fabs(acos(cosPhi)) : -fabs(acos(cosPhi))
      
      if(Phi<0.0)
      {
        periodicAngle = Phi + 2.0*Double.pi
      }
      else
      {
        periodicAngle = Phi
      }
    }
    
    // Don't rotate, because for distances in the same structure we need to apply the periodic boundary conditions.
    // The rotation would be the same anyway, but applyFullCellBoundaryCondition can only be applied in the unrotated frame.
    let cartesianPositionA: SIMD3<Double> = atomA.structure.absoluteCartesianScenePosition(for: atomA.copy.position, replicaPosition: atomA.replicaPosition)
    let cartesianPositionB: SIMD3<Double> = atomB.structure.absoluteCartesianScenePosition(for: atomB.copy.position, replicaPosition: atomB.replicaPosition)
    let cartesianPositionC: SIMD3<Double> = atomC.structure.absoluteCartesianScenePosition(for: atomC.copy.position, replicaPosition: atomC.replicaPosition)
    let cartesianPositionD: SIMD3<Double> = atomD.structure.absoluteCartesianScenePosition(for: atomD.copy.position, replicaPosition: atomD.replicaPosition)
    
    let Dab: SIMD3<Double> = cartesianPositionA - cartesianPositionB
    let Dbc: SIMD3<Double> = normalize(cartesianPositionC - cartesianPositionB)
    let Dcd: SIMD3<Double> = cartesianPositionD - cartesianPositionC
    
    let dotAB = dot(Dab,Dbc)
    let dotCD = dot(Dcd,Dbc)
    
    let dr = normalize(Dab - dotAB * Dbc)
    let ds = normalize(Dcd - dotCD * Dbc)
    
    // compute Cos(Phi)
    // Phi is defined in protein convention Phi(trans)=Pi
    let cosPhi: Double = max(-1.0, min(1.0, dot(dr,ds)))
    
    let Pb: SIMD3<Double> = cross(Dbc, Dab)
    let Pc: SIMD3<Double> = cross(Dbc, Dcd)
    
    let sign: Double = dot(Dbc, cross(Pb, Pc))
    
    let Phi: Double = sign > 0.0 ? fabs(acos(cosPhi)) : -fabs(acos(cosPhi))
    
    if(Phi<0.0)
    {
      return (Phi + 2.0*Double.pi, periodicAngle)
    }
    
    return (Phi, periodicAngle)
  }
  
  
  public func computeBondsOperation(structure: Structure, windowController: NSWindowController?) -> FKOperation?
  {
    return Structure.RecomputeBondsOperation(structure: structure, windowController: windowController)
  }
  
  public class RecomputeBondsOperation: FKOperation, @unchecked Sendable
  {
    let structure: Structure
    weak var windowController: NSWindowController? = nil
    
    public init(structure: Structure, windowController: NSWindowController?)
    {
      self.windowController = windowController
      self.structure = structure
      super.init()
      progress = Progress.discreteProgress(totalUnitCount: 10)
      progress.completedUnitCount = 0
    }
    
    public override func execute()
    {
      LogQueue.shared.verbose(destination: windowController, message: "start computing bonds: \(structure.displayName)")
      let atoms: [SKAtomCopy] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}.flatMap{$0.copies}
      let computedBonds: [SKBondNode] = structure.computeBonds(cell: structure.cell, atomList: atoms)
      
      if structure.periodicDomain?.isFractional == true
      {
        structure.bondSetController.bonds = Array(computedBonds)
      }
      structure.recomputeDensityProperties()
      
      let numberOfComputedBonds: Int = computedBonds.filter{$0.atom1.type == .copy && $0.atom2.type == .copy}.count
      LogQueue.shared.info(destination: windowController, message: "number of bonds: \(structure.displayName) = \(numberOfComputedBonds)")
      
      self.progress.totalUnitCount = 10
      finishWithError(nil)
    }
  }
 
  
  // MARK: -
  // MARK: general structure operations
  
  public var superCell: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)
  {
    if let periodic: PeriodicDomain = periodicDomain
    {
      return periodic.superCell(of: self)
    }
    return PeriodicDomain(coordinateRepresentation: .cartesian).superCell(of: self)
  }
  
  public func convertToNativePositions(newAtoms: [SKAtomTreeNode])
  {
    let isFractional: Bool = periodicDomain?.isFractional == true
    for node in newAtoms
    {
      if isFractional
      {
        node.representedObject.position = fract(self.cell.convertToFractional(node.representedObject.position))
      }
      expandSymmetry(asymmetricAtom: node.representedObject)
    }
  }
  
  public func readySelectedAtomsForCopyAndPaste() -> [SKAtomTreeNode]
  {
    if periodicDomain?.isFractional == true
    {
      let selectedNodes: [SKAtomTreeNode] = self.atomTreeController.selectedNodes.copy()
      selectedNodes.forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = self.cell.convertToCartesian(pos)
      }
      return selectedNodes
    }
    return self.atomTreeController.selectedNodes
  }
  
  public func bonds(newAtoms: [SKAtomTreeNode]) -> [SKBondNode]
  {
    return StructureRenderBuilder.bonds(for: self, newAtoms: newAtoms)
  }
  
  // MARK: -
  // MARK: Blocking pockets
  
  /// Reads blocking pockets from the contents of a RASPA '.block'-file.
  ///
  /// The first line holds the number of pockets, every following line holds a fractional position and
  /// a radius in Angstrom. Lines that do not hold four numbers (like the count on the first line) are
  /// skipped, so that files without a count and files with comments are read as well.
  ///
  /// - parameter contents: the complete contents of the '.block'-file.
  /// - returns: the fractional positions (x,y,z) and radii (w) of the blocking pockets.
  public static func parseBlockingPockets(contents: String) -> [SIMD4<Double>]
  {
    var blockingPockets: [SIMD4<Double>] = []
    
    for line in contents.components(separatedBy: .newlines)
    {
      var strippedLine: String = line
      for commentMarker in ["#", "//", "!", ";"]
      {
        if let range: Range<String.Index> = strippedLine.range(of: commentMarker)
        {
          strippedLine = String(strippedLine[strippedLine.startIndex..<range.lowerBound])
        }
      }
      
      let words: [String] = strippedLine.components(separatedBy: CharacterSet(charactersIn: " \t,")).filter{!$0.isEmpty}
      if words.count < 4
      {
        continue
      }
      
      guard let x: Double = Double(words[0]),
            let y: Double = Double(words[1]),
            let z: Double = Double(words[2]),
            let radius: Double = Double(words[3]) else {continue}
      
      blockingPockets.append(SIMD4<Double>(x, y, z, radius))
    }
    
    return blockingPockets
  }
  
  /// The blocking pockets as translucent spheres, one instance per pocket per cell replica.
  ///
  /// The pockets are stored as fractional positions, so they follow the content shift and flip of the
  /// cell just like the atoms do, and the radius is used unchanged as the sphere radius in Angstrom.
  /// Every sphere shares one material, which travels in the uniforms, so an instance carries only its
  /// placement.
  ///
  /// A sphere that sits near a face, edge or corner of a periodic cell sticks out of that cell. The
  /// protruding cap is drawn again on the opposite side, as many lattice images as the radius needs,
  /// so a pocket at the origin fills all eight corners and a sphere larger than the cell wraps more
  /// than once.
  public var renderBlockingPockets: [RKInPerInstanceAttributesAtoms]
  {
    guard !blockingPockets.isEmpty else {return []}
    
    var data: [RKInPerInstanceAttributesAtoms] = []
    
    let minimumReplicaX: Int = Int(self.cell.minimumReplica.x)
    let minimumReplicaY: Int = Int(self.cell.minimumReplica.y)
    let minimumReplicaZ: Int = Int(self.cell.minimumReplica.z)
    let maximumReplicaX: Int = Int(self.cell.maximumReplica.x)
    let maximumReplicaY: Int = Int(self.cell.maximumReplica.y)
    let maximumReplicaZ: Int = Int(self.cell.maximumReplica.z)
    
    func wrapRange(center: Double, radius: Double, width: Double, replicaMin: Int, replicaMax: Int) -> ClosedRange<Int>
    {
      guard self.periodic, width > 1.0e-12, radius > 0.0 else {return replicaMin...replicaMax}
      let fractionalRadius: Double = radius / width
      let boxMin: Double = Double(replicaMin)
      let boxMax: Double = Double(replicaMax) + 1.0
      let wrappedMin: Int = Int(ceil(boxMin - center - fractionalRadius + 1.0e-12))
      let wrappedMax: Int = Int(floor(boxMax - center + fractionalRadius - 1.0e-12))
      let lower: Int = min(replicaMin, wrappedMin)
      let upper: Int = max(replicaMax, wrappedMax)
      return lower...max(lower, upper)
    }
    
    let widths: SIMD3<Double> = self.cell.perpendicularWidths
    
    for blockingPocket in blockingPockets
    {
      let position: SIMD3<Double> = SIMD3<Double>.flip(v: SIMD3<Double>(blockingPocket.x, blockingPocket.y, blockingPocket.z), flip: cell.contentFlip, boundary: SIMD3<Double>(1.0,1.0,1.0))
      let base: SIMD3<Double> = position + cell.contentShift
      let radius: Double = blockingPocket.w
      
      let rangeX: ClosedRange<Int> = wrapRange(center: base.x, radius: radius, width: widths.x, replicaMin: minimumReplicaX, replicaMax: maximumReplicaX)
      let rangeY: ClosedRange<Int> = wrapRange(center: base.y, radius: radius, width: widths.y, replicaMin: minimumReplicaY, replicaMax: maximumReplicaY)
      let rangeZ: ClosedRange<Int> = wrapRange(center: base.z, radius: radius, width: widths.z, replicaMin: minimumReplicaZ, replicaMax: maximumReplicaZ)
      
      for k1 in rangeX
      {
        for k2 in rangeY
        {
          for k3 in rangeZ
          {
            let fractionalPosition: SIMD3<Double> = SIMD3<Double>(x: position.x + Double(k1), y: position.y + Double(k2), z: position.z + Double(k3)) + cell.contentShift
            let cartesianPosition: SIMD3<Double> = cell.convertToCartesian(fractionalPosition)
            
            var instance: RKInPerInstanceAttributesAtoms = RKInPerInstanceAttributesAtoms()
            instance.position = SIMD4<Float>(x: Float(cartesianPosition.x), y: Float(cartesianPosition.y), z: Float(cartesianPosition.z), w: 1.0)
            instance.scale = SIMD4<Float>(repeating: Float(blockingPocket.w))
            instance.tag = UInt32(data.count)
            data.append(instance)
          }
        }
      }
    }
    
    return data
  }

  /// Periodic lattice translation vectors for replicating object-space polyhedra across supercells.
  /// When clipping to the unit cell is enabled on a periodic structure, includes a +-1 cell margin
  /// so cages straddling cell boundaries still contribute their interior portions cleanly.
  public var polyhedraReplicaShifts: [SIMD4<Float>]
  {
    guard self.periodic else
    {
      return [SIMD4<Float>(0.0, 0.0, 0.0, 0.0)]
    }

    let margin: Int = self.polyhedraClipToUnitCell ? 1 : 0
    let minX: Int = Int(self.cell.minimumReplica.x) - margin
    let maxX: Int = Int(self.cell.maximumReplica.x) + margin
    let minY: Int = Int(self.cell.minimumReplica.y) - margin
    let maxY: Int = Int(self.cell.maximumReplica.y) + margin
    let minZ: Int = Int(self.cell.minimumReplica.z) - margin
    let maxZ: Int = Int(self.cell.maximumReplica.z) + margin

    var shifts: [SIMD4<Float>] = []
    shifts.reserveCapacity((maxX - minX + 1) * (maxY - minY + 1) * (maxZ - minZ + 1))
    for k1 in minX...maxX
    {
      for k2 in minY...maxY
      {
        for k3 in minZ...maxZ
        {
          let cart: SIMD3<Double> = self.cell.convertToCartesian(SIMD3<Double>(Double(k1), Double(k2), Double(k3)))
          shifts.append(SIMD4<Float>(Float(cart.x), Float(cart.y), Float(cart.z), 0.0))
        }
      }
    }
    return shifts
  }

  /// Clears any attached translucent polyhedra mesh and disables polyhedra rendering.
  public func clearPolyhedra()
  {
    self.drawPolyhedra = false
    self.polyhedraVertices = []
    self.polyhedraIndices = []
    self.polyhedraDrawRanges = []
  }

  /// Curated color palette for distinguishing natural-tiling cage types in both the strip and 3D view.
  public static let defaultTilePolyhedraColors: [NSColor] = [
    NSColor(calibratedRed: 0.22, green: 0.62, blue: 0.86, alpha: 1.0), // sky blue
    NSColor(calibratedRed: 0.90, green: 0.56, blue: 0.18, alpha: 1.0), // warm amber
    NSColor(calibratedRed: 0.25, green: 0.72, blue: 0.52, alpha: 1.0), // teal green
    NSColor(calibratedRed: 0.84, green: 0.34, blue: 0.44, alpha: 1.0), // coral rose
    NSColor(calibratedRed: 0.56, green: 0.44, blue: 0.84, alpha: 1.0), // lavender
    NSColor(calibratedRed: 0.78, green: 0.70, blue: 0.22, alpha: 1.0), // ochre gold
    NSColor(calibratedRed: 0.28, green: 0.76, blue: 0.82, alpha: 1.0), // cyan
    NSColor(calibratedRed: 0.82, green: 0.46, blue: 0.70, alpha: 1.0)  // orchid
  ]

  public static func defaultTilePolyhedronColor(at index: Int) -> NSColor
  {
    let palette: [NSColor] = Structure.defaultTilePolyhedraColors
    return palette[abs(index) % palette.count]
  }

  /// Builds flat-shaded fan-triangulated polyhedra buffers from a zeolite natural tiling, grouping
  /// triangles into one `RKPolyhedronDrawRange` per tile type so each cage class can be toggled or
  /// recolored without rebuilding GPU buffers.
  public func setNaturalTilingPolyhedra(
    _ mapped: SKNaturalTilingAssigner.MappedTiling?,
    colors: [NSColor]? = nil,
    visibleTypeIndices: Set<Int>? = nil,
    shrinkFactor: Double = 0.96)
  {
    guard let mapped: SKNaturalTilingAssigner.MappedTiling = mapped,
          !mapped.tiling.tiles.isEmpty,
          !mapped.fractionalPositions.isEmpty
    else
    {
      self.polyhedraVertices = []
      self.polyhedraIndices = []
      self.polyhedraDrawRanges = []
      return
    }

    let tiling: SKNaturalTilingAssigner.NaturalTiling = mapped.tiling
    let fracPositions: [SIMD3<Double>] = mapped.fractionalPositions
    let flip: Bool3 = self.cell.contentFlip
    let oddFlip: Bool = ((flip.x ? 1 : 0) + (flip.y ? 1 : 0) + (flip.z ? 1 : 0)) % 2 == 1
    let shift: SIMD3<Double> = self.cell.contentShift
    let boundary: SIMD3<Double> = SIMD3<Double>(1.0, 1.0, 1.0)
    let clampedShrink: Double = max(0.5, min(1.0, shrinkFactor))

    func objectSpacePosition(for site: SKNaturalTilingAssigner.Site) -> SIMD3<Double>
    {
      let rawFrac: SIMD3<Double> = fracPositions[site.vertex]
        + SIMD3<Double>(Double(site.cell.x), Double(site.cell.y), Double(site.cell.z))
      let flipped: SIMD3<Double> = SIMD3<Double>.flip(v: rawFrac, flip: flip, boundary: boundary)
      return self.cell.convertToCartesian(flipped + shift)
    }

    var vertices: [RKPrimitiveVertex] = []
    var indices: [UInt32] = []
    var ranges: [RKPolyhedronDrawRange] = []
    ranges.reserveCapacity(tiling.tileTypes.count)

    for (typeIdx, tileType) in tiling.tileTypes.enumerated()
    {
      let nsColor: NSColor
      if let colors: [NSColor] = colors, typeIdx < colors.count
      {
        nsColor = colors[typeIdx]
      }
      else
      {
        nsColor = Structure.defaultTilePolyhedronColor(at: typeIdx)
      }
      let color4: SIMD4<Float> = SIMD4<Float>(color: nsColor)
      let rangeStart: Int = indices.count

      for tileIdx in tileType.tileIndices
      {
        guard tileIdx >= 0 && tileIdx < tiling.tiles.count else { continue }
        let tile: SKNaturalTilingAssigner.Tile = tiling.tiles[tileIdx]

        let flippedCenterFrac: SIMD3<Double> = SIMD3<Double>.flip(v: tile.centerFractional, flip: flip, boundary: boundary)
        let tileCenter: SIMD3<Double> = self.cell.convertToCartesian(flippedCenterFrac + shift)

        for face in tile.faces
        {
          let count: Int = face.sites.count
          guard count >= 3 else { continue }

          var pts: [SIMD3<Double>] = []
          pts.reserveCapacity(count)
          var faceSum: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
          for site in face.sites
          {
            let pRaw: SIMD3<Double> = objectSpacePosition(for: site)
            let p: SIMD3<Double> = tileCenter + clampedShrink * (pRaw - tileCenter)
            pts.append(p)
            faceSum += p
          }
          let faceCenter: SIMD3<Double> = faceSum / Double(count)

          for k in 0..<count
          {
            let p0: SIMD3<Double> = pts[k]
            let p1: SIMD3<Double> = pts[(k + 1) % count]
            var normalD: SIMD3<Double> = simd_cross(p0 - faceCenter, p1 - faceCenter)
            if oddFlip
            {
              normalD = -normalD
            }
            let len: Double = simd_length(normalD)
            guard len > 1.0e-12 else { continue }
            normalD /= len

            let n4: SIMD4<Float> = SIMD4<Float>(Float(normalD.x), Float(normalD.y), Float(normalD.z), 0.0)
            let vCenter: RKPrimitiveVertex = RKPrimitiveVertex(
              position: SIMD4<Float>(Float(faceCenter.x), Float(faceCenter.y), Float(faceCenter.z), 1.0),
              normal: n4,
              color: color4,
              st: SIMD2<Float>(0.0, 0.0))
            let v0: RKPrimitiveVertex = RKPrimitiveVertex(
              position: SIMD4<Float>(Float(p0.x), Float(p0.y), Float(p0.z), 1.0),
              normal: n4,
              color: color4,
              st: SIMD2<Float>(1.0, 0.0))
            let v1: RKPrimitiveVertex = RKPrimitiveVertex(
              position: SIMD4<Float>(Float(p1.x), Float(p1.y), Float(p1.z), 1.0),
              normal: n4,
              color: color4,
              st: SIMD2<Float>(1.0, 0.0))

            let base: UInt32 = UInt32(vertices.count)
            // MetalRenderer sets MTLWinding.clockwise for front faces:
            // When !oddFlip, (faceCenter, p0, p1) is CCW from outside, so (faceCenter, p1, p0) is CW.
            // When oddFlip, (faceCenter, p0, p1) is already CW from outside.
            if oddFlip
            {
              vertices.append(vCenter)
              vertices.append(v0)
              vertices.append(v1)
            }
            else
            {
              vertices.append(vCenter)
              vertices.append(v1)
              vertices.append(v0)
            }
            indices.append(base)
            indices.append(base + 1)
            indices.append(base + 2)
          }
        }
      }

      let isVisible: Bool = visibleTypeIndices?.contains(typeIdx) ?? true
      ranges.append(RKPolyhedronDrawRange(
        indexOffset: rangeStart,
        indexCount: indices.count - rangeStart,
        color: color4,
        isVisible: isVisible))
    }

    self.polyhedraVertices = vertices
    self.polyhedraIndices = indices
    self.polyhedraDrawRanges = ranges
    self.polyhedraBuiltFlip = flip
    self.polyhedraBuiltShift = shift
  }

  /// Builds flat-shaded fan-triangulated polyhedra buffers from local coordination polyhedra
  /// (such as perovskite BX6 octahedra), grouping triangles into one `RKPolyhedronDrawRange` per
  /// coordination type so each class can be toggled or recolored without rebuilding GPU buffers.
  public func setCoordinationPolyhedra(
    _ mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra?,
    colors: [NSColor]? = nil,
    visibleTypeIndices: Set<Int>? = nil,
    shrinkFactor: Double = 0.99)
  {
    guard let mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra = mapped,
          !mapped.polyhedra.isEmpty
    else
    {
      self.polyhedraVertices = []
      self.polyhedraIndices = []
      self.polyhedraDrawRanges = []
      return
    }

    let flip: Bool3 = self.cell.contentFlip
    let oddFlip: Bool = ((flip.x ? 1 : 0) + (flip.y ? 1 : 0) + (flip.z ? 1 : 0)) % 2 == 1
    let shift: SIMD3<Double> = self.cell.contentShift
    let boundary: SIMD3<Double> = SIMD3<Double>(1.0, 1.0, 1.0)
    let clampedShrink: Double = max(0.5, min(1.0, shrinkFactor))

    func objectSpacePosition(for rawFrac: SIMD3<Double>) -> SIMD3<Double>
    {
      let flipped: SIMD3<Double> = SIMD3<Double>.flip(v: rawFrac, flip: flip, boundary: boundary)
      return self.cell.convertToCartesian(flipped + shift)
    }

    var vertices: [RKPrimitiveVertex] = []
    var indices: [UInt32] = []
    var ranges: [RKPolyhedronDrawRange] = []
    ranges.reserveCapacity(mapped.polyhedronTypes.count)

    for (typeIdx, polyType) in mapped.polyhedronTypes.enumerated()
    {
      let nsColor: NSColor
      if let colors: [NSColor] = colors, typeIdx < colors.count
      {
        nsColor = colors[typeIdx]
      }
      else
      {
        nsColor = Structure.defaultTilePolyhedronColor(at: typeIdx)
      }
      let color4: SIMD4<Float> = SIMD4<Float>(color: nsColor)
      let rangeStart: Int = indices.count

      for polyIdx in polyType.polyhedronIndices
      {
        guard polyIdx >= 0 && polyIdx < mapped.polyhedra.count else { continue }
        let poly: SKCoordinationPolyhedraAssigner.Polyhedron = mapped.polyhedra[polyIdx]
        let polyCenter: SIMD3<Double> = objectSpacePosition(for: poly.centerFractional)

        for face in poly.faces
        {
          let count: Int = face.fractionalVertices.count
          guard count >= 3 else { continue }

          var pts: [SIMD3<Double>] = []
          pts.reserveCapacity(count)
          var faceSum: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
          for frac in face.fractionalVertices
          {
            let pRaw: SIMD3<Double> = objectSpacePosition(for: frac)
            let p: SIMD3<Double> = polyCenter + clampedShrink * (pRaw - polyCenter)
            pts.append(p)
            faceSum += p
          }
          let faceCenter: SIMD3<Double> = faceSum / Double(count)

          for k in 0..<count
          {
            let p0: SIMD3<Double> = pts[k]
            let p1: SIMD3<Double> = pts[(k + 1) % count]
            var normalD: SIMD3<Double> = simd_cross(p0 - faceCenter, p1 - faceCenter)
            if oddFlip
            {
              normalD = -normalD
            }
            let len: Double = simd_length(normalD)
            guard len > 1.0e-12 else { continue }
            normalD /= len

            let n4: SIMD4<Float> = SIMD4<Float>(Float(normalD.x), Float(normalD.y), Float(normalD.z), 0.0)
            let vCenter: RKPrimitiveVertex = RKPrimitiveVertex(
              position: SIMD4<Float>(Float(faceCenter.x), Float(faceCenter.y), Float(faceCenter.z), 1.0),
              normal: n4,
              color: color4,
              st: SIMD2<Float>(0.0, 0.0))
            let v0: RKPrimitiveVertex = RKPrimitiveVertex(
              position: SIMD4<Float>(Float(p0.x), Float(p0.y), Float(p0.z), 1.0),
              normal: n4,
              color: color4,
              st: SIMD2<Float>(1.0, 0.0))
            let v1: RKPrimitiveVertex = RKPrimitiveVertex(
              position: SIMD4<Float>(Float(p1.x), Float(p1.y), Float(p1.z), 1.0),
              normal: n4,
              color: color4,
              st: SIMD2<Float>(1.0, 0.0))

            let base: UInt32 = UInt32(vertices.count)
            if oddFlip
            {
              vertices.append(vCenter)
              vertices.append(v0)
              vertices.append(v1)
            }
            else
            {
              vertices.append(vCenter)
              vertices.append(v1)
              vertices.append(v0)
            }
            indices.append(base)
            indices.append(base + 1)
            indices.append(base + 2)
          }
        }
      }

      let isVisible: Bool = visibleTypeIndices?.contains(typeIdx) ?? true
      ranges.append(RKPolyhedronDrawRange(
        indexOffset: rangeStart,
        indexCount: indices.count - rangeStart,
        color: color4,
        isVisible: isVisible))
    }

    self.polyhedraVertices = vertices
    self.polyhedraIndices = indices
    self.polyhedraDrawRanges = ranges
    self.polyhedraBuiltFlip = flip
    self.polyhedraBuiltShift = shift
  }
  
  // MARK: -
  // MARK: Building blocks

  /// Where the positions of the atoms are for the sorting of the atoms into building blocks, or nil for a structure
  /// that is not laid out in building blocks (a protein or DNA has its chains and residues, a volumetric data set
  /// has no atom list to lay out).
  public var buildingBlockCoordinates: SKBuildingBlockAssigner.Coordinates?
  {
    switch materialType
    {
    case .crystal:
      return .fractional
    case .molecularCrystal:
      return .cartesian(self.cell)
    case .molecule:
      return .nonPeriodic
    default:
      return nil
    }
  }

  /// Whether the atoms can be sorted into building blocks: the kind of structure and its material type allow it
  public var canAssignBuildingBlocks: Bool
  {
    return buildingBlockCoordinates != nil && !SKBuildingBlockAssigner.schemes(for: self.chemicalMaterialType).isEmpty
  }

  // MARK: -
  // MARK: Compute bonds
  
  public func computeBonds(cancelHandler: (()-> Bool) = {return false}, updateHandler: (() -> ()) = {}) -> [SKBondNode]
  {
    let atomList: [SKAtomCopy] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}.flatMap{$0.copies}
    return self.computeBonds(cell: self.cell, atomList: atomList, cancelHandler: cancelHandler, updateHandler: updateHandler)
  }
  
  public func computeBonds(cell structureCell: SKCell, atomList atoms: [SKAtomCopy], cancelHandler: (()-> Bool) = {return false}, updateHandler: (() -> ()) = {}) -> [SKBondNode]
  {
    return StructureRenderBuilder.computeBonds(for: self, cell: structureCell, atomList: atoms, cancelHandler: cancelHandler, updateHandler: updateHandler)
  }
  
  public func reComputeBonds()
  {
    let atomList: [SKAtomCopy] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}.flatMap{$0.copies}
    self.bondSetController.bonds = self.computeBonds(cell: self.cell, atomList: atomList, cancelHandler: {return false}, updateHandler: {})
  }
  
  
  public func reComputeBonds(_ node: ProjectTreeNode, cancelHandler: (()-> Bool), updateHandler: (() -> ()))
  {
    let atomList: [SKAtomCopy] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}.flatMap{$0.copies}
    self.bondSetController.bonds = self.computeBonds(cell: self.cell, atomList: atomList, cancelHandler: cancelHandler, updateHandler: updateHandler)
  }

  
  // MARK: -
  // MARK: RKRenderStructure protocol
  
  public var hasSelectedObjects: Bool
  {
    return self.atomTreeController.selectedTreeNodes.count > 0 || self.atomTreeController.selectedTreeNode != nil
  }

  public var renderBoundingBox: SKBoundingBox
  {
    return self.transformedBoundingBox
  }
  
  public var clipBonds: Bool
  {
    return periodicDomain?.hasExternalPeriodicBonds ?? false
  }
  
  public func numberOfReplicas() -> Int
  {
    guard periodicDomain != nil else { return 1 }
    return self.cell.totalNumberOfReplicas
  }
  
  public var renderAtomSelectionFrequency: Double
  {
    get
    {
      switch(self.atomSelectionStyle)
      {
      case .none, .glow:
        return 0.0
      case .striped:
        return self.atomSelectionStripesFrequency
      case .WorleyNoise3D:
        return self.atomSelectionWorleyNoise3DFrequency
      }
    }
    set(newValue)
    {
      switch(self.atomSelectionStyle)
      {
      case .none, .glow:
        break
      case .striped:
        self.atomSelectionStripesFrequency = newValue
      case .WorleyNoise3D:
        self.atomSelectionWorleyNoise3DFrequency = newValue
      }
    }
  }
  
  public var renderAtomSelectionDensity: Double
  {
    get
    {
      switch(self.atomSelectionStyle)
      {
      case .none, .glow:
          return 0.0
        case .striped:
          return self.atomSelectionStripesDensity
        case .WorleyNoise3D:
          return self.atomSelectionWorleyNoise3DJitter
      }
    }
    set(newValue)
    {
      switch(self.atomSelectionStyle)
      {
      case .none, .glow:
        break
      case .striped:
        self.atomSelectionStripesDensity = newValue
      case .WorleyNoise3D:
        self.atomSelectionWorleyNoise3DJitter = newValue
      }
    }
  }
  
  public var renderBondSelectionFrequency: Double
  {
    get
    {
      switch(self.bondSelectionStyle)
      {
      case .none, .glow:
        return 0.0
      case .striped:
        return self.bondSelectionStripesFrequency
      case .WorleyNoise3D:
        return self.bondSelectionWorleyNoise3DFrequency
      }
    }
    set(newValue)
    {
      switch(self.bondSelectionStyle)
      {
      case .none, .glow:
        break
      case .striped:
        self.bondSelectionStripesFrequency = newValue
      case .WorleyNoise3D:
        self.bondSelectionWorleyNoise3DFrequency = newValue
      }
    }
  }
  
  public var renderBondSelectionDensity: Double
  {
    get
    {
      switch(self.bondSelectionStyle)
      {
      case .none, .glow:
          return 0.0
        case .striped:
          return self.bondSelectionStripesDensity
        case .WorleyNoise3D:
          return self.bondSelectionWorleyNoise3DJitter
      }
    }
    set(newValue)
    {
      switch(self.bondSelectionStyle)
      {
      case .none, .glow:
        break
      case .striped:
        self.bondSelectionStripesDensity = newValue
      case .WorleyNoise3D:
        self.bondSelectionWorleyNoise3DJitter = newValue
      }
    }
  }
  
  public var renderPrimitiveSelectionFrequency: Double
  {
    get
    {
      switch(self.primitiveSelectionStyle)
      {
      case .none, .glow:
        return 0.0
      case .striped:
        return self.primitiveSelectionStripesFrequency
      case .WorleyNoise3D:
        return self.primitiveSelectionWorleyNoise3DFrequency
      }
    }
    set(newValue)
    {
      switch(self.primitiveSelectionStyle)
      {
      case .none, .glow:
        break
      case .striped:
        self.primitiveSelectionStripesFrequency = newValue
      case .WorleyNoise3D:
        self.primitiveSelectionWorleyNoise3DFrequency = newValue
      }
    }
  }
  
  public var renderPrimitiveSelectionDensity: Double
  {
    get
    {
      switch(self.primitiveSelectionStyle)
      {
      case .none, .glow:
          return 0.0
        case .striped:
          return self.primitiveSelectionStripesDensity
        case .WorleyNoise3D:
          return self.primitiveSelectionWorleyNoise3DJitter
      }
    }
    set(newValue)
    {
      switch(self.primitiveSelectionStyle)
      {
      case .none, .glow:
        break
      case .striped:
        self.primitiveSelectionStripesDensity = newValue
      case .WorleyNoise3D:
        self.primitiveSelectionWorleyNoise3DJitter = newValue
      }
    }
  }
  
  
  public var renderInternalBonds: [RKInPerInstanceAttributesBonds]
  {
    return StructureRenderBuilder.renderInternalBonds(for: self)
  }
  
  public var renderSelectedInternalBonds: [RKInPerInstanceAttributesBonds]
  {
    return StructureRenderBuilder.renderSelectedInternalBonds(for: self)
  }
  
  public var renderExternalBonds: [RKInPerInstanceAttributesBonds]
  {
    return StructureRenderBuilder.renderExternalBonds(for: self)
  }
  
  public var renderSelectedExternalBonds: [RKInPerInstanceAttributesBonds]
  {
    return StructureRenderBuilder.renderSelectedExternalBonds(for: self)
  }
  
  public func recomputeDensityProperties()
  {
    // only use leaf-nodes
    let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    
    self.structureMass = 0.0
    for atom in atoms
    {
      let elementId: Int = atom.asymmetricParentAtom.elementIdentifier
      self.structureMass += PredefinedElements.sharedInstance.elementSet[elementId].mass
    }
    
    self.structureDensity = 1.0e-3 * self.structureMass / (SKConstant.AvogadroConstantPerAngstromCubed * self.cell.volume)
    self.structureSpecificVolume = 1.0e3 / self.structureDensity
    self.structureAccessiblePoreVolume = self.structureHeliumVoidFraction * self.structureSpecificVolume
  }
  
  public func expandSymmetry()
  {
    if let periodic: PeriodicDomain = periodicDomain
    {
      periodic.expandSymmetry(on: self)
      return
    }
    let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    for asymmetricAtom in asymmetricAtoms
    {
      let newAtom: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: asymmetricAtom, position: asymmetricAtom.position)
      newAtom.type = .copy
      asymmetricAtom.copies = [newAtom]
    }
  }
  
  public func expandSymmetry(asymmetricAtom: SKAsymmetricAtom)
  {
    if let periodic: PeriodicDomain = periodicDomain
    {
      periodic.expandSymmetry(asymmetricAtom: asymmetricAtom, cell: self.cell)
      return
    }
    if asymmetricAtom.copies.isEmpty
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
  
  public var crystallographicPositions: [(SIMD3<Double>, Int, Double)]
  {
    return periodicDomain?.crystallographicPositions(of: self) ?? []
  }
  
  public func removeSymmetry()
  {
    
  }
  
  public var spaceGroupHallNumber: Int?
  {
    get
    {
      if let periodic: PeriodicDomain = periodicDomain
      {
        return periodic.spaceGroup.spaceGroupSetting.number
      }
      return (type(of: self) == Structure.self) ? nil : 1
    }
    set(newValue)
    {
      guard let newValue: Int = newValue, let periodic: PeriodicDomain = periodicDomain else { return }
      periodic.spaceGroup = SKSpacegroup(HallNumber: newValue)
      self.expandSymmetry()
      self.reComputeBoundingBox()
      self.reComputeBonds()
      self.atomTreeController.tag()
      self.bondSetController.tag()
    }
  }
  
  public func translateSelection(by shift: SIMD3<Double>)
  {
    for node in self.atomTreeController.selectedTreeNodes
    {
      node.representedObject.displacement = shift
    }
  }
  
  public func centerOfMassOfSelection(atoms: [SKAtomCopy]) -> SIMD3<Double>
  {
    return StructureRenderBuilder.centerOfMassOfSelection(for: self, atoms: atoms)
  }
  
  public func matrixOfInertia(atoms: [SKAtomCopy]) -> double3x3
  {
    return StructureRenderBuilder.matrixOfInertia(for: self, atoms: atoms)
  }
  
  
  public func recomputeSelectionBodyFixedBasis(atoms: [SKAtomCopy]) -> double3x3
  {
    let intertiaMatrix: double3x3 = matrixOfInertia(atoms: atoms)

    var eigenvectors: double3x3 = double3x3()
    var eigenvalues: SIMD3<Double> = SIMD3<Double>()
    intertiaMatrix.EigenSystemSymmetric3x3(Q: &eigenvectors, w: &eigenvalues)
    return eigenvectors
  }
  
  // -1: always update
  // 0: x
  // 1: y
  // 2: z
  // update when index changes, so when a new direction of rotation has been chosen
  public func recomputeSelectionBodyFixedBasis(index: Int)
  {
    let atoms: [SKAtomCopy] = self.atomTreeController.selectedTreeNodes.flatMap{$0.representedObject.copies}.filter{$0.type == .copy}
    if index < 0 || self.selectionRotationIndex != index
    {
      self.selectionRotationIndex = index
      self.selectionCOMTranslation = centerOfMassOfSelection(atoms: atoms)
      let intertiaMatrix: double3x3 = matrixOfInertia(atoms: atoms)

      var eigenvectors: double3x3 = double3x3()
      var eigenvalues: SIMD3<Double> = SIMD3<Double>()
      intertiaMatrix.EigenSystemSymmetric3x3(Q: &eigenvectors, w: &eigenvalues)
      self.selectionBodyFixedBasis = eigenvectors
    }
  }
  
  public func bonds(subset: [SKAsymmetricAtom]) -> [SKBondNode]
  {
    return StructureRenderBuilder.bonds(for: self, subset: subset)
  }
  
  public func translatedPositionsSelectionCartesian(atoms: [SKAsymmetricAtom], by translation: SIMD3<Double>) -> [SIMD3<Double>]
  {
    return StructureRenderBuilder.translatedPositionsSelectionCartesian(for: self, atoms: atoms, by: translation)
  }
  
  public func translatedBodyFramePositionsSelectionCartesian(atoms: [SKAsymmetricAtom], by shift: SIMD3<Double>) -> [SIMD3<Double>]
  {
    return StructureRenderBuilder.translatedBodyFramePositionsSelectionCartesian(for: self, atoms: atoms, by: shift)
  }
  
  public func rotatedPositionsSelectionCartesian(atoms: [SKAsymmetricAtom], by rotation: simd_quatd) -> [SIMD3<Double>]
  {
    return StructureRenderBuilder.rotatedPositionsSelectionCartesian(for: self, atoms: atoms, by: rotation)
  }
  
  public func rotatedBodyFramePositionsSelectionCartesian(atoms: [SKAsymmetricAtom], by rotation: simd_quatd) -> [SIMD3<Double>]
  {
    return StructureRenderBuilder.rotatedBodyFramePositionsSelectionCartesian(for: self, atoms: atoms, by: rotation)
  }
  
  public func computeChangedBondLength(asymmetricBond bond: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>, to bondLength: Double) -> (SIMD3<Double>, SIMD3<Double>)
  {
    return StructureRenderBuilder.computeChangedBondLength(for: self, pos1: bond.atom1.position, pos2: bond.atom2.position, isFixed1: bond.atom1.isFixed, isFixed2: bond.atom2.isFixed, to: bondLength)
  }
  
  public func computeChangedBondLength(bond: SKBondNode, to bondLength: Double) -> (SIMD3<Double>, SIMD3<Double>)
  {
    return StructureRenderBuilder.computeChangedBondLength(for: self, pos1: bond.atom1.position, pos2: bond.atom2.position, isFixed1: bond.atom1.asymmetricParentAtom.isFixed, isFixed2: bond.atom2.asymmetricParentAtom.isFixed, to: bondLength)
  }
    
  public func setSpaceGroup(number: Int) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)?
  {
    return periodicDomain?.setSpaceGroup(number: number, on: self)
  }
  
  public func applyCellContentShift() -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)?
  {
    if let periodic: PeriodicDomain = periodicDomain
    {
      return periodic.applyCellContentShift(of: self)
    }
    return PeriodicDomain(coordinateRepresentation: .cartesian).applyCellContentShift(of: self)
  }
  
  public func removeOverConnections(_ bonds: [SKBondNode]) -> [SKBondNode]
  {
    let groupByFirstAtom = Dictionary(grouping: bonds, by: { $0.atom1 })
    let groupBySecondAtom = Dictionary(grouping: bonds, by: { $0.atom2 })
    var groupByAtom = groupByFirstAtom.merging(groupBySecondAtom, uniquingKeysWith: +)
        
    for atom in groupByAtom
    {
      let atomI: SKAtomCopy = atom.key
      
      // check for atom type C, N, P, or S
      if Set<Int>([6, 7, 15, 16]).contains(atomI.asymmetricParentAtom.elementIdentifier)
      {
        let connectivity: Int = atom.value.count
        let maximumConnectivity: Int = PredefinedElements.sharedInstance.elementSet[atom.key.asymmetricParentAtom.elementIdentifier].maximumUFFCoordination
      
        if connectivity > maximumConnectivity
        {
          let sorted: [SKBondNode] = atom.value.sorted(by: {self.bondLength($0) < self.bondLength($1)})
          for bond in sorted[maximumConnectivity..<sorted.count]
          {
            groupByAtom[bond.atom1]?.removeObject(bond)
            groupByAtom[bond.atom2]?.removeObject(bond)
          }
        }
      }
    }
        
    return Array(Set(groupByAtom.flatMap{$0.value}))
  }
  
  public func typeBonds()
  {
    let allBonds: [SKBondNode] = removeOverConnections(self.bondSetController.bonds)
    
    allBonds.forEach { $0.bondOrder = 0 }
    
    let groupByFirstAtom = Dictionary(grouping: allBonds, by: { $0.atom1 })
    let groupBySecondAtom = Dictionary(grouping: allBonds, by: { $0.atom2 })
    let groupByAtom = groupByFirstAtom.merging(groupBySecondAtom, uniquingKeysWith: +)
    groupByAtom.forEach{$0.key.valence = 0}
    
    self.typeBondsHardRules(groupByAtom)
  }

  
  public func typeBondsHardRules(_ groupByAtom: Dictionary<SKAtomCopy,[SKBondNode]>)
  {
    for atom in groupByAtom
    {
      debugPrint("atom: \(atom.key.asymmetricParentAtom.displayName)")
      for bond in atom.value
      {
        debugPrint("bond: \(bond.atom1.asymmetricParentAtom.displayName) - \(bond.atom2.asymmetricParentAtom.displayName)")
      }
    }
    
    // loop over atoms when the connectivity is 1
    for atom in groupByAtom
    {
      if atom.value.count == 1
      {
        // rule: If the atom is hydrogen or halogen (F, Cl, Br, I, At, Ts), Oij is set to 1
        if Set<Int>([1,9,17,35,53,85,117]).contains(atom.key.asymmetricParentAtom.elementIdentifier)
        {
          atom.value.first?.bondOrder = 1
        }
        
        // If the atom is sulfur and it connects to phosphorus, Oij is set to 2.
        if Set<Int>([16]).contains(atom.key.asymmetricParentAtom.elementIdentifier),
           Set<Int>([15]).contains(atom.value[0].otherAtom(atom.key).asymmetricParentAtom.elementIdentifier)
        {
          atom.value[0].bondOrder = 2
        }
        
        // If the atom is nitrogen and it connects to sulfur, Oij is set to 2.
        if Set<Int>([7]).contains(atom.key.asymmetricParentAtom.elementIdentifier),
           Set<Int>([16]).contains(atom.value[0].otherAtom(atom.key).asymmetricParentAtom.elementIdentifier)
        {
          atom.value.first?.bondOrder = 2
        }
      }
    }
    
    // loop over atoms when the connectivity is 2
    for atom in groupByAtom
    {
      let atomI: SKAtomCopy = atom.key
      if atom.value.count == 2
      {
        if atom.key.asymmetricParentAtom.elementIdentifier == 6
        {
          atom.key.valence = 1
        }
        
        if atom.key.asymmetricParentAtom.elementIdentifier == 16
        {
          atom.key.valence = 2
        }
        
        // loop over all bonds that start with this atom-type
        for (j, firstBond) in atom.value.enumerated()
        {
          for (k, secondBond) in atom.value.enumerated()
          {
            if (j<k)
            {
              let atomJ = firstBond.otherAtom(atomI)
              let atomK = secondBond.otherAtom(atomI)
              let Cj: Int = max(groupByAtom[atomJ]?.count ?? 0, groupByAtom[atomK]?.count ?? 0)
              
              if Cj != 1
              {
                let angle = (180.0/Double.pi) * self.bendAngle(atomJ, atomI, atomK)
                if (Cj == 2) && (angle > 175.0) && (angle < 185.0)
                {
                  firstBond.bondOrder = 3
                  secondBond.bondOrder = 1
                }
                else if Set<Int>([6,7]).contains(atomK.asymmetricParentAtom.elementIdentifier) // atom is C or N
                {
                  firstBond.bondOrder = 1
                  secondBond.bondOrder = 2
                }
                else
                {
                  firstBond.bondOrder = 2
                  secondBond.bondOrder = 2
                }
              }
            }
          }
        }
        
      }
    }
    
    // loop over atoms when the connectivity is 3
    for atom in groupByAtom
    {
      let atomI: SKAtomCopy = atom.key
      if atom.value.count == 3
      {
        if Set<Int>([7,15]).contains(atomI.asymmetricParentAtom.elementIdentifier)
        {
          if atom.value[0].otherAtom(atomI).asymmetricParentAtom.elementIdentifier == 8,
             let atomIconnectivity = groupByAtom[atom.value[0].otherAtom(atomI)]?.count , atomIconnectivity == 1
          {
            // fix to acid model
           
          }
          else if atom.value[1].otherAtom(atomI).asymmetricParentAtom.elementIdentifier == 8,
                  let atomKconnectivity = groupByAtom[atom.value[1].otherAtom(atomI)]?.count , atomKconnectivity == 1
          {
            // fix to acid model
           
          }
          else if atom.value[2].otherAtom(atomI).asymmetricParentAtom.elementIdentifier == 8,
                  let atomLconnectivity = groupByAtom[atom.value[2].otherAtom(atomI)]?.count , atomLconnectivity == 1
          {
            // fix to acid model
           
          }
          else
          {
            // Otherwise, set all bond orders to 1
            for bond in atom.value
            {
              bond.bondOrder = 1
            }
          }
          
        }
        
        // if the atom is S, Cl, Br, or I
        if Set<Int>([16,17,35,53]).contains(atomI.asymmetricParentAtom.elementIdentifier)
        {
          for bond in atom.value
          {
            if bond.otherAtom(atomI).asymmetricParentAtom.elementIdentifier == 8,
               let atomJconnectivity = groupByAtom[bond.otherAtom(atomI)]?.count , atomJconnectivity == 1
            {
              // fix to acid model
            }
          }
        }
        
        // if the atom is C
        if Set<Int>([6]).contains(atomI.asymmetricParentAtom.elementIdentifier)
        {
        }
        
      }
    }
    
    // loop over atoms when the connectivity is 4
    for atom in groupByAtom
    {
      let atomI: SKAtomCopy = atom.key
      if atom.value.count == 4
      {
        // if the atom is C or N
        if Set<Int>([6, 7]).contains(atomI.asymmetricParentAtom.elementIdentifier)
        {
          // maximum connections is 4, and when they are connected with 4 atoms, all the bonds should be single
          for bond in atom.value
          {
            bond.bondOrder = 1
          }
        }  // if atom is P, S, Cl, Br, I
        else if Set<Int>([15,16,17,35,53]).contains(atomI.asymmetricParentAtom.elementIdentifier)
        {
          // fix to acid model
        }
      }
    }
  }
    
  
  // MARK: -
  // MARK: Binary Encodable support
  
  public override func binaryEncode(to encoder: BinaryEncoder)
  {
    encodeBaseStructure(to: encoder)
  }
  
  internal func encodeBaseStructure(to encoder: BinaryEncoder)
  {
    let calendar = Calendar.current
    
    encoder.encode(Structure.classVersionNumber)
    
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
    
    // unit cell
    //encoder.encode(self.drawUnitCell)
    //encoder.encode(self.unitCellScaleFactor)
    //encoder.encode(self.unitCellDiffuseColor)
    //encoder.encode(self.unitCellDiffuseIntensity)
    
    // local axes
    //encoder.encode(self.renderLocalAxis)
    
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
    
    /*
    // Info
    encoder.encode(self.authorFirstName)
    encoder.encode(self.authorMiddleName)
    encoder.encode(self.authorLastName)
    encoder.encode(self.authorOrchidID)
    encoder.encode(self.authorResearcherID)
    encoder.encode(self.authorAffiliationUniversityName)
    encoder.encode(self.authorAffiliationFacultyName)
    encoder.encode(self.authorAffiliationInstituteName)
    encoder.encode(self.authorAffiliationCityName)
    encoder.encode(self.authorAffiliationCountryName)
    
    // Creation
    encoder.encode(UInt16(calendar.component(.day, from: self.creationDate)))
    encoder.encode(UInt16(calendar.component(.month, from: self.creationDate)))
    encoder.encode(UInt32(calendar.component(.year, from: self.creationDate)))
    */
    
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
    encoder.encode(UInt16(calendar.component(.day, from: self.self.citationPublicationDate)))
    encoder.encode(UInt16(calendar.component(.month, from: self.self.citationPublicationDate)))
    encoder.encode(UInt32(calendar.component(.year, from: self.self.citationPublicationDate)))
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
    
    super.binaryEncode(to: encoder)
  }
  
  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    let calendar = Calendar.current
    var components = DateComponents()
    components.era = 1
    components.quarter = 0
    components.hour = 0
    components.minute = 0
    components.second = 0
    
    var legacyDisplayName: String = ""
    var legacyIsVisible: Bool = false
        
    var legacyCell: SKCell = SKCell()
    var legacyPeriodic: Bool = false
    var legacyOrigin: SIMD3<Double> = SIMD3<Double>()
    var legacyScaling: SIMD3<Double> = SIMD3<Double>()
    var legacyOrientation: simd_quatd = simd_quatd()
    var legacyRotationDelta: Double = 0.0
    
    var legacyDrawUnitCell: Bool = false
    var legacyUnitCellScaleFactor: Double = 0.0
    var legacyUnitCellDiffuseColor: NSColor = NSColor()
    var legacyUnitCellDiffuseIntensity: Double = 0.0
  
    var legacyRenderLocalAxis: RKLocalAxes = RKLocalAxes()
    
    var legacyAuthorFirstName: String = ""
    var legacyAuthorMiddleName: String = ""
    var legacyAuthorLastName: String = ""
    var legacyAuthorOrchidID: String = ""
    var legacyAuthorResearcherID: String = ""
    var legacyAuthorAffiliationUniversityName: String = ""
    var legacyAuthorAffiliationFacultyName: String = ""
    var legacyAuthorAffiliationInstituteName: String = ""
    var legacyAuthorAffiliationCityName: String = ""
    var legacyAuthorAffiliationCountryName: String = ""
    
    // Creation
    var legacyCreationDate = Date()
    
    let readVersionNumber: Int = try decoder.decode(Int.self)
    if readVersionNumber > Structure.classVersionNumber
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
  
    if readVersionNumber < 9
    {
      legacyDisplayName = try decoder.decode(String.self)
      legacyIsVisible = try decoder.decode(Bool.self)
  
      let number = try decoder.decode(Int.self)
      self.legacySpaceGroup = SKSpacegroup(HallNumber: number)
    
      legacyCell = try decoder.decode(SKCell.self)
      legacyPeriodic = try decoder.decode(Bool.self)
      legacyOrigin = try decoder.decode(SIMD3<Double>.self)
      legacyScaling = try decoder.decode(SIMD3<Double>.self)
      legacyOrientation = try decoder.decode(simd_quatd.self)
      legacyRotationDelta = try decoder.decode(Double.self)
    }
    
    if(readVersionNumber < 9)
    {
      if readVersionNumber >= 2 // introduced in version 2
      {
        self.primitiveTransformationMatrix = try decoder.decode(double3x3.self)
        self.primitiveOrientation = try decoder.decode(simd_quatd.self)
        self.primitiveRotationDelta = try decoder.decode(Double.self)
  
        self.primitiveOpacity = try decoder.decode(Double.self)
        self.primitiveIsCapped = try decoder.decode(Bool.self)
        self.primitiveIsFractional = try decoder.decode(Bool.self)
        self.primitiveNumberOfSides = try decoder.decode(Int.self)
        self.primitiveThickness = try decoder.decode(Double.self)
      
        if readVersionNumber >= 6 // introduced in version 6
        {
          self.primitiveHue = try decoder.decode(Double.self)
          self.primitiveSaturation = try decoder.decode(Double.self)
          self.primitiveValue = try decoder.decode(Double.self)
      
          guard let primitiveSelectionStyle = RKSelectionStyle(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
          self.primitiveSelectionStyle = primitiveSelectionStyle
          self.primitiveSelectionStripesDensity = try decoder.decode(Double.self)
          self.primitiveSelectionStripesFrequency = try decoder.decode(Double.self)
          self.primitiveSelectionWorleyNoise3DFrequency = try decoder.decode(Double.self)
          self.primitiveSelectionWorleyNoise3DJitter = try decoder.decode(Double.self)
          self.primitiveSelectionScaling = try decoder.decode(Double.self)
          self.primitiveSelectionIntensity = try decoder.decode(Double.self)
        }
      
        self.primitiveFrontSideHDR = try decoder.decode(Bool.self)
        self.primitiveFrontSideHDRExposure = try decoder.decode(Double.self)
        self.primitiveFrontSideAmbientColor = try decoder.decode(NSColor.self)
        self.primitiveFrontSideDiffuseColor = try decoder.decode(NSColor.self)
        self.primitiveFrontSideSpecularColor = try decoder.decode(NSColor.self)
        self.primitiveFrontSideDiffuseIntensity = try decoder.decode(Double.self)
        self.primitiveFrontSideAmbientIntensity = try decoder.decode(Double.self)
        self.primitiveFrontSideSpecularIntensity = try decoder.decode(Double.self)
        self.primitiveFrontSideShininess = try decoder.decode(Double.self)
  
        self.primitiveBackSideHDR = try decoder.decode(Bool.self)
        self.primitiveBackSideHDRExposure = try decoder.decode(Double.self)
        self.primitiveBackSideAmbientColor = try decoder.decode(NSColor.self)
        self.primitiveBackSideDiffuseColor = try decoder.decode(NSColor.self)
        self.primitiveBackSideSpecularColor = try decoder.decode(NSColor.self)
        self.primitiveBackSideDiffuseIntensity = try decoder.decode(Double.self)
        self.primitiveBackSideAmbientIntensity = try decoder.decode(Double.self)
        self.primitiveBackSideSpecularIntensity = try decoder.decode(Double.self)
        self.primitiveBackSideShininess = try decoder.decode(Double.self)
      }
    }
    
    if readVersionNumber >= 3 // introduced in version 3
    {
      guard let frameworkProbeMolecule = Structure.ProbeMolecule(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
      self.frameworkProbeMolecule = frameworkProbeMolecule
    }
    
    self.minimumGridEnergyValue = Float(try decoder.decode(Double.self))
    
    self.atomTreeController = try decoder.decode(SKAtomTreeController.self)
    self.atomTreeController.tag()
    
    self.drawAtoms = try decoder.decode(Bool.self)
    
    guard let atomRepresentationType = RepresentationType(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.atomRepresentationType = atomRepresentationType
    guard let atomRepresentationStyle = RepresentationStyle(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.atomRepresentationStyle = atomRepresentationStyle
    self.atomForceFieldIdentifier = try decoder.decode(String.self)
    guard let atomForceFieldOrder = SKForceFieldSets.ForceFieldOrder(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.atomForceFieldOrder = atomForceFieldOrder
    self.atomColorSchemeIdentifier = try decoder.decode(String.self)
    guard let atomColorOrder = SKColorSets.ColorOrder(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.atomColorSchemeOrder = atomColorOrder
    
    guard let atomSelectionStyle = RKSelectionStyle(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.atomSelectionStyle = atomSelectionStyle
    self.atomSelectionStripesDensity = try decoder.decode(Double.self)
    self.atomSelectionStripesFrequency = try decoder.decode(Double.self)
    self.atomSelectionWorleyNoise3DFrequency = try decoder.decode(Double.self)
    self.atomSelectionWorleyNoise3DJitter = try decoder.decode(Double.self)
    self.atomSelectionScaling = try decoder.decode(Double.self)
    self.atomSelectionIntensity = try decoder.decode(Double.self)
    
    self.atomHue = try decoder.decode(Double.self)
    self.atomSaturation = try decoder.decode(Double.self)
    self.atomValue = try decoder.decode(Double.self)
    self.atomScaleFactor = try decoder.decode(Double.self)
    
    self.atomAmbientOcclusion = try decoder.decode(Bool.self)
    self.atomAmbientOcclusionPatchNumber = try decoder.decode(Int.self)
    self.atomAmbientOcclusionTextureSize = try decoder.decode(Int.self)
    self.atomAmbientOcclusionPatchSize = try decoder.decode(Int.self)
    
    self.atomHDR = try decoder.decode(Bool.self)
    self.atomHDRExposure = try decoder.decode(Double.self)
    let _ = try decoder.decode(Double.self)
    
    self.atomAmbientColor = try decoder.decode(NSColor.self)
    self.atomDiffuseColor = try decoder.decode(NSColor.self)
    self.atomSpecularColor = try decoder.decode(NSColor.self)
    self.atomAmbientIntensity = try decoder.decode(Double.self)
    self.atomDiffuseIntensity = try decoder.decode(Double.self)
    self.atomSpecularIntensity = try decoder.decode(Double.self)
    self.atomShininess = try decoder.decode(Double.self)
    
    guard let atomTextType = RKTextType(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.atomTextType = atomTextType
    self.atomTextFont = try decoder.decode(String.self)
    if readVersionNumber >= 7 // introduced in version 7
    {
      let fontFamilyName: String = try decoder.decode(String.self)
      let fontMemberName: String = try decoder.decode(String.self)
      self.atomTextFont = NSFontManager.shared.font(familyName: fontFamilyName, memberName: fontMemberName) ?? "Helvetica"
    }
    self.atomTextScaling = try decoder.decode(Double.self)
    self.atomTextColor = try decoder.decode(NSColor.self)
    self.atomTextGlowColor = try decoder.decode(NSColor.self)
    guard let atomTextStyle = RKTextStyle(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.atomTextStyle = atomTextStyle
    guard let atomTextEffect = RKTextEffect(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.atomTextEffect = atomTextEffect
    guard let atomTextAlignment = RKTextAlignment(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.atomTextAlignment = atomTextAlignment
    self.atomTextOffset = try decoder.decode(SIMD3<Double>.self)
    
    self.bondSetController = try decoder.decode(SKBondSetController.self)
    
    self.bondSetController.restoreBonds(atomTreeController: self.atomTreeController)
    
    self.bondSetController.tag()
    
    self.drawBonds = try decoder.decode(Bool.self)
    self.bondScaleFactor = try decoder.decode(Double.self)
    guard let bondColorMode = RKBondColorMode(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.bondColorMode = bondColorMode
    
    self.bondAmbientColor = try decoder.decode(NSColor.self)
    self.bondDiffuseColor = try decoder.decode(NSColor.self)
    self.bondSpecularColor = try decoder.decode(NSColor.self)
    self.bondAmbientIntensity = try decoder.decode(Double.self)
    self.bondDiffuseIntensity = try decoder.decode(Double.self)
    self.bondSpecularIntensity = try decoder.decode(Double.self)
    self.bondShininess = try decoder.decode(Double.self)
    
    self.bondHDR = try decoder.decode(Bool.self)
    self.bondHDRExposure = try decoder.decode(Double.self)
    
    if readVersionNumber >= 5 // introduced in version 5
    {
      guard let bondSelectionStyle = RKSelectionStyle(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
      self.bondSelectionStyle = bondSelectionStyle
      self.bondSelectionStripesDensity = try decoder.decode(Double.self)
      self.bondSelectionStripesFrequency = try decoder.decode(Double.self)
      self.bondSelectionWorleyNoise3DFrequency = try decoder.decode(Double.self)
      self.bondSelectionWorleyNoise3DJitter = try decoder.decode(Double.self)
      self.bondSelectionScaling = try decoder.decode(Double.self)
    }
    self.bondSelectionIntensity = try decoder.decode(Double.self)
    
    self.bondHue = try decoder.decode(Double.self)
    self.bondSaturation = try decoder.decode(Double.self)
    self.bondValue = try decoder.decode(Double.self)
    
    self.bondAmbientOcclusion = try decoder.decode(Bool.self)
    
    // unit cell
    if readVersionNumber <= 8
    {
      legacyDrawUnitCell = try decoder.decode(Bool.self)
      legacyUnitCellScaleFactor = try decoder.decode(Double.self)
      legacyUnitCellDiffuseColor = try decoder.decode(NSColor.self)
      legacyUnitCellDiffuseIntensity = try decoder.decode(Double.self)
    }
    
    // local axes
    if readVersionNumber >= 8 // introduced in version 8
    {
      if readVersionNumber <= 8
      {
        legacyRenderLocalAxis = try decoder.decode(RKLocalAxes.self)
      }
    }
    
    // adsorption surface
    self.drawAdsorptionSurface = try decoder.decode(Bool.self)
    self.adsorptionSurfaceOpacity = try decoder.decode(Double.self)
    
    if readVersionNumber >= 10 // introduced in version 10
    {
      self.adsorptionTransparencyThreshold = try decoder.decode(Double.self)
    }
    
    self.adsorptionSurfaceIsoValue = try decoder.decode(Double.self)
    self.minimumGridEnergyValue = Float(try decoder.decode(Double.self))
    
    if readVersionNumber >= 9 // introduced in version 9
    {
      guard let adsorptionSurfaceRenderingMethod = RKEnergySurfaceType(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
      self.adsorptionSurfaceRenderingMethod = adsorptionSurfaceRenderingMethod
      guard let adsorptionVolumeTransferFunction = RKPredefinedVolumeRenderingTransferFunction(rawValue: try decoder.decode(Int.self)) else {throw   BinaryCodableError.invalidArchiveData}
      self.adsorptionVolumeTransferFunction = adsorptionVolumeTransferFunction
      self.adsorptionVolumeStepLength = try decoder.decode(Double.self)
    }
    
    if readVersionNumber <= 9
    {
      let _: Int = try decoder.decode(Int.self) // adsorptionSurfaceSize
    }
    else
    {
      self.encompassingPowerOfTwoCubicGridSize = try decoder.decode(Int.self)
    }
    let _: Int = try decoder.decode(Int.self)  // numberOfTriangles
    
    guard let probeMolecule = Structure.ProbeMolecule(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.adsorptionSurfaceProbeMolecule = probeMolecule
    
    if readVersionNumber >= 6 // introduced in version 6
    {
      self.adsorptionSurfaceHue = try decoder.decode(Double.self)
      self.adsorptionSurfaceSaturation = try decoder.decode(Double.self)
      self.adsorptionSurfaceValue = try decoder.decode(Double.self)
    }
    
    self.adsorptionSurfaceFrontSideHDR = try decoder.decode(Bool.self)
    self.adsorptionSurfaceFrontSideHDRExposure = try decoder.decode(Double.self)
    self.adsorptionSurfaceFrontSideAmbientColor = try decoder.decode(NSColor.self)
    self.adsorptionSurfaceFrontSideDiffuseColor = try decoder.decode(NSColor.self)
    self.adsorptionSurfaceFrontSideSpecularColor = try decoder.decode(NSColor.self)
    self.adsorptionSurfaceFrontSideAmbientIntensity = try decoder.decode(Double.self)
    self.adsorptionSurfaceFrontSideDiffuseIntensity = try decoder.decode(Double.self)
    self.adsorptionSurfaceFrontSideSpecularIntensity = try decoder.decode(Double.self)
    self.adsorptionSurfaceFrontSideShininess = try decoder.decode(Double.self)
    
    self.adsorptionSurfaceBackSideHDR = try decoder.decode(Bool.self)
    self.adsorptionSurfaceBackSideHDRExposure = try decoder.decode(Double.self)
    self.adsorptionSurfaceBackSideAmbientColor = try decoder.decode(NSColor.self)
    self.adsorptionSurfaceBackSideDiffuseColor = try decoder.decode(NSColor.self)
    self.adsorptionSurfaceBackSideSpecularColor = try decoder.decode(NSColor.self)
    self.adsorptionSurfaceBackSideAmbientIntensity = try decoder.decode(Double.self)
    self.adsorptionSurfaceBackSideDiffuseIntensity = try decoder.decode(Double.self)
    self.adsorptionSurfaceBackSideSpecularIntensity = try decoder.decode(Double.self)
    self.adsorptionSurfaceBackSideShininess = try decoder.decode(Double.self)
    
    /* Used for making the IZA Database
    self.adsorptionSurfaceProbeMolecule = ProbeMolecule.argon
    self.adsorptionSurfaceOpacity = 0.66666
    self.adsorptionSurfaceFrontSideAmbientColor = NSColor(red: 0.502, green: 0.855, blue: 0.922, alpha: 1.0)
    self.adsorptionSurfaceFrontSideDiffuseColor = NSColor(red: 0.502, green: 0.855, blue: 0.922, alpha: 1.0)
    self.adsorptionSurfaceBackSideAmbientColor = NSColor(red: 0.502, green: 0.855, blue: 0.922, alpha: 1.0)
    self.adsorptionSurfaceBackSideDiffuseColor = NSColor(red: 0.502, green: 0.855, blue: 0.922, alpha: 1.0)
    */
    
    // Structure properties
    guard let structureType = StructureType(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.structureType = structureType
    let decodedMaterialType: String = try decoder.decode(String.self)
    self.structureMaterialType = SKStructure.MaterialType.fromDisplayName(decodedMaterialType)?.displayName ?? decodedMaterialType
    self.structureMass = try decoder.decode(Double.self)
    self.structureDensity = try decoder.decode(Double.self)
    self.structureHeliumVoidFraction = try decoder.decode(Double.self)
    self.structureSpecificVolume = try decoder.decode(Double.self)
    self.structureAccessiblePoreVolume = try decoder.decode(Double.self)
    self.structureVolumetricNitrogenSurfaceArea = try decoder.decode(Double.self)
    self.structureGravimetricNitrogenSurfaceArea = try decoder.decode(Double.self)
    self.structureNumberOfChannelSystems = try decoder.decode(Int.self)
    self.structureNumberOfInaccessiblePockets = try decoder.decode(Int.self)
    self.structureDimensionalityOfPoreSystem = try decoder.decode(Int.self)
    self.structureLargestCavityDiameter = try decoder.decode(Double.self)
    self.structureRestrictingPoreLimitingDiameter = try decoder.decode(Double.self)
    self.structureLargestCavityDiameterAlongAViablePath = try decoder.decode(Double.self)
    
    if(readVersionNumber < 9)
    {
      // Info
      legacyAuthorFirstName = try decoder.decode(String.self)
      legacyAuthorMiddleName = try decoder.decode(String.self)
      legacyAuthorLastName = try decoder.decode(String.self)
      legacyAuthorOrchidID = try decoder.decode(String.self)
      legacyAuthorResearcherID = try decoder.decode(String.self)
      legacyAuthorAffiliationUniversityName = try decoder.decode(String.self)
      legacyAuthorAffiliationFacultyName = try decoder.decode(String.self)
      legacyAuthorAffiliationInstituteName = try decoder.decode(String.self)
      legacyAuthorAffiliationCityName = try decoder.decode(String.self)
      legacyAuthorAffiliationCountryName = try decoder.decode(String.self)
      
      // Creation
      components.day = Int(try decoder.decode(UInt16.self))
      components.month = Int(try decoder.decode(UInt16.self))
      components.year = Int(try decoder.decode(UInt32.self))
      legacyCreationDate = calendar.date(from: components) ?? Date()
    }
    self.creationTemperature = try decoder.decode(String.self)
    guard let creationTemperatureScale = TemperatureScale(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.creationTemperatureScale = creationTemperatureScale
    self.creationPressure = try decoder.decode(String.self)
    guard let creationPressureScale = PressureScale(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.creationPressureScale = creationPressureScale
    guard let creationMethod = CreationMethod(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.creationMethod = creationMethod
    
    guard let creationUnitCellRelaxationMethod = UnitCellRelaxationMethod(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.creationUnitCellRelaxationMethod = creationUnitCellRelaxationMethod
    self.creationAtomicPositionsSoftwarePackage = try decoder.decode(String.self)
    guard let creationAtomicPositionsIonsRelaxationAlgorithm = IonsRelaxationAlgorithm(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.creationAtomicPositionsIonsRelaxationAlgorithm = creationAtomicPositionsIonsRelaxationAlgorithm
    guard let creationAtomicPositionsIonsRelaxationCheck = IonsRelaxationCheck(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.creationAtomicPositionsIonsRelaxationCheck = creationAtomicPositionsIonsRelaxationCheck
    self.creationAtomicPositionsForcefield = try decoder.decode(String.self)
    self.creationAtomicPositionsForcefieldDetails = try decoder.decode(String.self)
    
    self.creationAtomicChargesSoftwarePackage = try decoder.decode(String.self)
    self.creationAtomicChargesAlgorithms = try decoder.decode(String.self)
    self.creationAtomicChargesForcefield = try decoder.decode(String.self)
    self.creationAtomicChargesForcefieldDetails = try decoder.decode(String.self)
    
    // Experimental
    self.experimentalMeasurementRadiation = try decoder.decode(String.self)
    self.experimentalMeasurementWaveLength = try decoder.decode(String.self)
    self.experimentalMeasurementThetaMin = try decoder.decode(String.self)
    self.experimentalMeasurementThetaMax = try decoder.decode(String.self)
    self.experimentalMeasurementIndexLimitsHmin = try decoder.decode(String.self)
    self.experimentalMeasurementIndexLimitsHmax = try decoder.decode(String.self)
    self.experimentalMeasurementIndexLimitsKmin = try decoder.decode(String.self)
    self.experimentalMeasurementIndexLimitsKmax = try decoder.decode(String.self)
    self.experimentalMeasurementIndexLimitsLmin = try decoder.decode(String.self)
    self.experimentalMeasurementIndexLimitsLmax = try decoder.decode(String.self)
    self.experimentalMeasurementNumberOfSymmetryIndependentReflections = try decoder.decode(String.self)
    self.experimentalMeasurementSoftware = try decoder.decode(String.self)
    self.experimentalMeasurementRefinementDetails = try decoder.decode(String.self)
    self.experimentalMeasurementGoodnessOfFit = try decoder.decode(String.self)
    self.experimentalMeasurementRFactorGt = try decoder.decode(String.self)
    self.experimentalMeasurementRFactorAll = try decoder.decode(String.self)
    
    // Chemical
    self.chemicalFormulaMoiety = try decoder.decode(String.self)
    self.chemicalFormulaSum = try decoder.decode(String.self)
    self.chemicalNameSystematic = try decoder.decode(String.self)
    self.cellFormulaUnitsZ = try decoder.decode(Int.self)
    
    
    // Citation
    self.citationArticleTitle = try decoder.decode(String.self)
    self.citationJournalTitle = try decoder.decode(String.self)
    self.citationAuthors = try decoder.decode(String.self)
    self.citationJournalVolume = try decoder.decode(String.self)
    self.citationJournalNumber = try decoder.decode(String.self)
    self.citationJournalPageNumbers = try decoder.decode(String.self)
    self.citationDOI = try decoder.decode(String.self)
    components.day = Int(try decoder.decode(UInt16.self))
    components.month = Int(try decoder.decode(UInt16.self))
    components.year = Int(try decoder.decode(UInt32.self))
    self.citationPublicationDate = calendar.date(from: components) ?? Date()
    self.citationDatebaseCodes = try decoder.decode(String.self)
    
    
    if readVersionNumber >= 9
    {
      let magicNumber = try decoder.decode(Int.self)
      if magicNumber != Int(0x6f6b6182)
      {
        throw BinaryDecodableError.invalidMagicNumber
      }

      if readVersionNumber >= 11 // introduced in version 11
      {
        self.atomEdgeCueing = RKEdgeCueing(rawValue: try decoder.decode(Int.self)) ?? .off
      }
      
      if readVersionNumber >= 12 // introduced in version 12
      {
        let numberOfBlockingPockets: Int = try decoder.decode(Int.self)
        self.blockingPockets = []
        self.blockingPockets.reserveCapacity(max(0, numberOfBlockingPockets))
        for _ in 0..<max(0, numberOfBlockingPockets)
        {
          self.blockingPockets.append(try decoder.decode(SIMD4<Double>.self))
        }
        self.drawBlockingPockets = try decoder.decode(Bool.self)
        self.applyBlockingPockets = try decoder.decode(Bool.self)
        
        self.blockingPocketsFrontSideHDR = try decoder.decode(Bool.self)
        self.blockingPocketsFrontSideHDRExposure = try decoder.decode(Double.self)
        self.blockingPocketsFrontSideAmbientColor = try decoder.decode(NSColor.self)
        self.blockingPocketsFrontSideDiffuseColor = try decoder.decode(NSColor.self)
        self.blockingPocketsFrontSideSpecularColor = try decoder.decode(NSColor.self)
        self.blockingPocketsFrontSideAmbientIntensity = try decoder.decode(Double.self)
        self.blockingPocketsFrontSideDiffuseIntensity = try decoder.decode(Double.self)
        self.blockingPocketsFrontSideSpecularIntensity = try decoder.decode(Double.self)
        self.blockingPocketsFrontSideShininess = try decoder.decode(Double.self)
      }
      
      if readVersionNumber >= 13 // introduced in version 13
      {
        self.structureVolumetricWellSurfaceArea = try decoder.decode(Double.self)
        self.structureGravimetricWellSurfaceArea = try decoder.decode(Double.self)
      }
      
      if readVersionNumber >= 14 // introduced in version 14
      {
        self.structureVolumetricGeometricSurfaceArea = try decoder.decode(Double.self)
        self.structureGravimetricGeometricSurfaceArea = try decoder.decode(Double.self)
      }
      
      if readVersionNumber >= 15 // introduced in version 15
      {
        self.frameworkProbeEpsilon = try decoder.decode(Double.self)
        self.frameworkProbeSigma = try decoder.decode(Double.self)
      }
      
      if readVersionNumber >= 16 // introduced in version 16
      {
        self.adsorptionSurfaceProbeEpsilon = try decoder.decode(Double.self)
        self.adsorptionSurfaceProbeSigma = try decoder.decode(Double.self)
      }
      
      if readVersionNumber >= 17 // introduced in version 17
      {
        self.structureVolumetricVanDerWaalsGeometricSurfaceArea = try decoder.decode(Double.self)
        self.structureGravimetricVanDerWaalsGeometricSurfaceArea = try decoder.decode(Double.self)
      }
      
      if readVersionNumber >= 18 // introduced in version 18
      {
        self.structureWindow1Size = try decoder.decode(SIMD2<Double>.self)
        self.structureWindow2Size = try decoder.decode(SIMD2<Double>.self)
        self.structureWindow3Size = try decoder.decode(SIMD2<Double>.self)
      }
      
      if readVersionNumber >= 19 // introduced in version 19
      {
        self.structureWindow1RingAtoms = try decoder.decode(Int.self)
        self.structureWindow2RingAtoms = try decoder.decode(Int.self)
        self.structureWindow3RingAtoms = try decoder.decode(Int.self)
      }
      
      if readVersionNumber >= 20 // introduced in version 20
      {
        self.blockingPocketProbeMolecule = ProbeMolecule(rawValue: try decoder.decode(Int.self)) ?? .helium
      }
      
      if readVersionNumber >= 21 // introduced in version 21
      {
        self.blockingPocketProbeEpsilon = try decoder.decode(Double.self)
        self.blockingPocketProbeSigma = try decoder.decode(Double.self)
      }
      
      if readVersionNumber >= 22 // introduced in version 22
      {
        self.structureRestrictingPoreLimitingDiameter2 = try decoder.decode(Double.self)
        self.structureLargestCavityDiameterAlongAViablePath2 = try decoder.decode(Double.self)
      }
      
      try super.init(fromBinary: decoder)
    }
    else
    {
      super.init()
      
      self.displayName = legacyDisplayName
      self.isVisible = legacyIsVisible
      
      self.cell = legacyCell
      self.periodic = legacyPeriodic
      self.origin = legacyOrigin
      self.scaling = legacyScaling
      self.orientation = legacyOrientation
      self.rotationDelta = legacyRotationDelta
      
      self.drawUnitCell = legacyDrawUnitCell
      self.unitCellScaleFactor = legacyUnitCellScaleFactor
      self.unitCellDiffuseColor = legacyUnitCellDiffuseColor
      self.unitCellDiffuseIntensity = legacyUnitCellDiffuseIntensity
    
      self.renderLocalAxis = legacyRenderLocalAxis
      
      self.authorFirstName = legacyAuthorFirstName
      self.authorMiddleName = legacyAuthorMiddleName
      self.authorLastName = legacyAuthorLastName
      self.authorOrchidID = legacyAuthorOrchidID
      self.authorResearcherID = legacyAuthorResearcherID
      self.authorAffiliationUniversityName = legacyAuthorAffiliationUniversityName
      self.authorAffiliationFacultyName = legacyAuthorAffiliationFacultyName
      self.authorAffiliationInstituteName = legacyAuthorAffiliationInstituteName
      self.authorAffiliationCityName = legacyAuthorAffiliationCityName
      self.authorAffiliationCountryName = legacyAuthorAffiliationCountryName
      
      self.creationDate = legacyCreationDate
    }
    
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
    
    // Reapplying the style resets the cueing along with the rest of the material, the style owning it
    // at the moment it is chosen but not afterwards, so what the document recorded is put back. A
    // document from before it was recorded keeps what the style derives, which leaves an old Fancy
    // structure without cues, the way it was drawn when it was written.
    let archivedAtomEdgeCueing: RKEdgeCueing = self.atomEdgeCueing
    self.setRepresentationStyle(style: self.atomRepresentationStyle)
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

