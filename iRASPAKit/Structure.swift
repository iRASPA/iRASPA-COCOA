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


public let NSPasteboardTypeStructure: String = "nl.iRASPA.Structure"

public class Structure: Object, AdsorptionSurfaceAppearanceBacked, AtomViewer, BondViewer, AtomEditor, BondEditor, SKRenderAdsorptionSurfaceStructure, RKRenderAtomSource, RKRenderBondSource, RKRenderUnitCellSource, RKRenderLocalAxesSource, RKRenderBlockingPocketsSource, RKRenderPolyhedraSource, AtomStructureEditor, BondStructureEditor, AnnotationEditor, InfoEditor, StructuralPropertyEditor, Cloning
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
    if let dna: DNARibbonComponent = dnaRibbon
    {
      dna.owner = self
      return dna
    }
    if let protein: ProteinRibbonComponent = proteinRibbon
    {
      protein.owner = self
      return protein
    }
    return nil
  }
  
  public override var rkVolumetricDataSource: RKRenderVolumetricDataSource?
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
  
  // MARK: - Structured Value Sub-Models (Forwarded via StructureComponents.swift)
  
  public var atomAppearance: AtomAppearance = AtomAppearance()
  public var bondAppearance: BondAppearance = BondAppearance()
  public var atomAnnotation: AtomAnnotationStyle = AtomAnnotationStyle()
  public var blockingPocketsState: BlockingPocketsState = BlockingPocketsState()
  public var porosity: StructurePorosity = StructurePorosity()
  public var metadata: StructureMetadata = StructureMetadata()
  
  // MARK: protocol RKRenderAtomSource implementation
  // =====================================================================
  
  public var numberOfAtoms: Int
  {
    return self.atomTreeController.flattenedLeafNodes().count
  }
  
  public var colorAtomsWithBondColor: Bool
  {
    return (self.atomRepresentationType == .unity && self.bondColorMode == .uniform)
  }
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
  
  public var renderSelectedAtoms: [RKInPerInstanceAttributesAtoms]
  {
    return StructureRenderBuilder.renderSelectedAtoms(for: self, scaleByOccupancy: self.scaleAtomsByOccupancy)
  }
  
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
  
  public var hasExternalBonds: Bool { return periodicDomain?.hasExternalPeriodicBonds ?? false }
  
  public var clipBondsAtUnitCell: Bool { return periodicDomain?.hasExternalPeriodicBonds ?? false }
  
  
 
   
  // MARK: protocol RKRenderAdsorptionSurfaceSource implementation
  // =====================================================================
  
  /// Shared adsorption-surface and volume-rendering appearance settings (forwarded via `AdsorptionSurfaceAppearanceBacked`).
  public var adsorptionSurfaceAppearance: AdsorptionSurfaceAppearance = AdsorptionSurfaceAppearance(defaultTransferFunction: .RASPA_PES)
  
  public var potentialParameters: [SIMD2<Double>]
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    return atoms.map{$0.asymmetricParentAtom.potentialParameters}
  }
  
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
  
  // MARK: Legacy v1 primitive migration payload (nil for all modern archives)
  // =====================================================================
  
  internal struct LegacyPrimitivePayload
  {
    var primitiveTransformationMatrix: double3x3 = double3x3(1.0)
    var primitiveOrientation: simd_quatd = simd_quatd(ix: 0.0, iy: 0.0, iz: 0.0, r: 1.0)
    var primitiveRotationDelta: Double = 5.0
    var primitiveOpacity: Double = 1.0
    var primitiveIsCapped: Bool = false
    var primitiveIsFractional: Bool = true
    var primitiveNumberOfSides: Int = 6
    var primitiveThickness: Double = 0.05
    var primitiveHue: Double = 1.0
    var primitiveSaturation: Double = 1.0
    var primitiveValue: Double = 1.0
    var primitiveSelectionStyle: RKSelectionStyle = .WorleyNoise3D
    var primitiveSelectionScaling: Double = 1.0
    var primitiveSelectionStripesDensity: Double = 0.25
    var primitiveSelectionStripesFrequency: Double = 12.0
    var primitiveSelectionWorleyNoise3DFrequency: Double = 2.0
    var primitiveSelectionWorleyNoise3DJitter: Double = 1.0
    var primitiveSelectionIntensity: Double = 1.0
    var primitiveFrontSideHDR: Bool = true
    var primitiveFrontSideHDRExposure: Double = 2.0
    var primitiveFrontSideAmbientColor: NSColor = NSColor.white
    var primitiveFrontSideDiffuseColor: NSColor = NSColor.yellow
    var primitiveFrontSideSpecularColor: NSColor = NSColor.white
    var primitiveFrontSideAmbientIntensity: Double = 0.1
    var primitiveFrontSideDiffuseIntensity: Double = 1.0
    var primitiveFrontSideSpecularIntensity: Double = 0.2
    var primitiveFrontSideShininess: Double = 4.0
    var primitiveBackSideHDR: Bool = true
    var primitiveBackSideHDRExposure: Double = 2.0
    var primitiveBackSideAmbientColor: NSColor = NSColor.white
    var primitiveBackSideDiffuseColor: NSColor = NSColor(red: 0.0, green: 0.5490196, blue: 1.0, alpha: 1.0)
    var primitiveBackSideSpecularColor: NSColor = NSColor.white
    var primitiveBackSideAmbientIntensity: Double = 0.1
    var primitiveBackSideDiffuseIntensity: Double = 1.0
    var primitiveBackSideSpecularIntensity: Double = 0.2
    var primitiveBackSideShininess: Double = 4.0
  }
  
  internal var legacyPrimitivePayload: LegacyPrimitivePayload? = nil
  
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
  
  // What the energy grid has to leave out. Reading it through one property keeps the flag out of the four
  // crystal types that compute a grid, and out of SimulationKit, which is handed the pockets to apply and
  // nothing else.
  public var appliedBlockingPockets: [SIMD4<Double>]
  {
    return applyBlockingPockets ? blockingPockets : []
  }

  // MARK: protocol RKRenderPolyhedraSource implementation (transient display geometry)
  // =====================================================================

  public var drawPolyhedra: Bool = false
  public var polyhedraOpacity: Double = 0.35
  public var polyhedraClipToUnitCell: Bool = false
  public var polyhedraEdgeStrength: Double = 0.55
  public var polyhedraVertices: [RKPrimitiveVertex] = []
  public var polyhedraIndices: [UInt32] = []
  public var polyhedraDrawRanges: [RKPolyhedronDrawRange] = []
  internal var polyhedraBuiltFlip: Bool3 = Bool3(false, false, false)
  internal var polyhedraBuiltShift: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)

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
  
  
  public override init()
  {
    super.init()
  }
  
  public init(name: String)
  {
    super.init()
    self.displayName = name
  }
  
  private func copyProperties(from other: Structure)
  {
    self.displayName = other.displayName
    
    self.origin = other.origin
    self.scaling = other.scaling
    self.orientation = other.orientation
    self.rotationDelta = other.rotationDelta
    self.periodic = other.periodic
    self.isVisible = other.isVisible
    self.cell = other.cell
    self.minimumGridEnergyValue = other.minimumGridEnergyValue
    self.periodicDomain = other.periodicDomain?.copy()
    self.proteinRibbon = other.proteinRibbon?.copy()
    self.dnaRibbon = other.dnaRibbon?.copy()
    self.energyGrid = other.energyGrid.copy()
    self.volumetricGrid = other.volumetricGrid?.copy()
    self.isMolecule = other.isMolecule
    
    self.selectionCOMTranslation = other.selectionCOMTranslation
    self.selectionRotationIndex = other.selectionRotationIndex
    self.selectionBodyFixedBasis = other.selectionBodyFixedBasis
    
    self.atomAppearance = other.atomAppearance
    self.bondAppearance = other.bondAppearance
    self.atomAnnotation = other.atomAnnotation
    self.blockingPocketsState = other.blockingPocketsState
    self.porosity = other.porosity
    self.metadata = other.metadata
    self.adsorptionSurfaceAppearance = other.adsorptionSurfaceAppearance.copy()
    
    self.authorFirstName = other.authorFirstName
    self.authorMiddleName = other.authorMiddleName
    self.authorLastName = other.authorLastName
    self.authorOrchidID = other.authorOrchidID
    self.authorResearcherID = other.authorResearcherID
    self.authorAffiliationUniversityName = other.authorAffiliationUniversityName
    self.authorAffiliationFacultyName = other.authorAffiliationFacultyName
    self.authorAffiliationInstituteName = other.authorAffiliationInstituteName
    self.authorAffiliationCityName = other.authorAffiliationCityName
    self.authorAffiliationCountryName = other.authorAffiliationCountryName
    self.creationDate = other.creationDate
    
    self.drawUnitCell = other.drawUnitCell
    self.unitCellScaleFactor = other.unitCellScaleFactor
    self.unitCellDiffuseColor = other.unitCellDiffuseColor
    self.unitCellDiffuseIntensity = other.unitCellDiffuseIntensity
    self.renderLocalAxis = RKLocalAxes(axes: other.renderLocalAxis)
  }
  
  public required init(copy: Structure)
  {
    super.init()
    self.copyProperties(from: copy)
    self.atomTreeController = SKAtomTreeController()
    self.bondSetController = SKBondSetController()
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
      self.adsorptionSurfaceAppearance.copySettings(from: adsorptionViewer)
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
    self.copyProperties(from: clone)
    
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
        grid.vaspType = sourceStructure.volumetricGrid?.vaspType ?? .CHGCAR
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
      
          guard let primitiveSelectionStyle = RKSelectionStyle(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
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
        self.legacyPrimitivePayload = legacyPrimitive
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
      guard let frameworkProbeMolecule = Structure.ProbeMolecule(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
      decodedPorosity.frameworkProbeMolecule = frameworkProbeMolecule
    }
    
    self.minimumGridEnergyValue = Float(try decoder.decode(Double.self))
    
    self.atomTreeController = try decoder.decode(SKAtomTreeController.self)
    self.atomTreeController.tag()
    
    decodedAtomAppearance.drawAtoms = try decoder.decode(Bool.self)
    
    guard let atomRepresentationType = RepresentationType(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    decodedAtomAppearance.atomRepresentationType = atomRepresentationType
    guard let atomRepresentationStyle = RepresentationStyle(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    decodedAtomAppearance.atomRepresentationStyle = atomRepresentationStyle
    decodedAtomAppearance.atomForceFieldIdentifier = try decoder.decode(String.self)
    guard let atomForceFieldOrder = SKForceFieldSets.ForceFieldOrder(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    decodedAtomAppearance.atomForceFieldOrder = atomForceFieldOrder
    decodedAtomAppearance.atomColorSchemeIdentifier = try decoder.decode(String.self)
    guard let atomColorOrder = SKColorSets.ColorOrder(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    decodedAtomAppearance.atomColorSchemeOrder = atomColorOrder
    
    guard let atomSelectionStyle = RKSelectionStyle(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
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
    
    guard let atomTextType = RKTextType(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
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
    guard let atomTextStyle = RKTextStyle(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    decodedAtomAnnotation.atomTextStyle = atomTextStyle
    guard let atomTextEffect = RKTextEffect(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    decodedAtomAnnotation.atomTextEffect = atomTextEffect
    guard let atomTextAlignment = RKTextAlignment(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    decodedAtomAnnotation.atomTextAlignment = atomTextAlignment
    decodedAtomAnnotation.atomTextOffset = try decoder.decode(SIMD3<Double>.self)
    
    self.bondSetController = try decoder.decode(SKBondSetController.self)
    
    self.bondSetController.restoreBonds(atomTreeController: self.atomTreeController)
    
    self.bondSetController.tag()
    
    decodedBondAppearance.drawBonds = try decoder.decode(Bool.self)
    decodedBondAppearance.bondScaleFactor = try decoder.decode(Double.self)
    guard let bondColorMode = RKBondColorMode(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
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
      guard let bondSelectionStyle = RKSelectionStyle(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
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
    let appearance: AdsorptionSurfaceAppearance = AdsorptionSurfaceAppearance(defaultTransferFunction: .RASPA_PES)
    appearance.drawAdsorptionSurface = try decoder.decode(Bool.self)
    appearance.adsorptionSurfaceOpacity = try decoder.decode(Double.self)
    
    if readVersionNumber >= 10 // introduced in version 10
    {
      appearance.adsorptionTransparencyThreshold = try decoder.decode(Double.self)
    }
    
    appearance.adsorptionSurfaceIsoValue = try decoder.decode(Double.self)
    self.minimumGridEnergyValue = Float(try decoder.decode(Double.self))
    
    if readVersionNumber >= 9 // introduced in version 9
    {
      guard let adsorptionSurfaceRenderingMethod = RKEnergySurfaceType(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
      appearance.adsorptionSurfaceRenderingMethod = adsorptionSurfaceRenderingMethod
      guard let adsorptionVolumeTransferFunction = RKPredefinedVolumeRenderingTransferFunction(rawValue: try decoder.decode(Int.self)) else {throw   BinaryCodableError.invalidArchiveData}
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
    let _: Int = try decoder.decode(Int.self)  // numberOfTriangles
    
    guard let probeMolecule = Structure.ProbeMolecule(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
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
    self.adsorptionSurfaceAppearance = appearance
    
    // Structure properties
    guard let structureType = StructureType(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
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
    decodedMetadata.creationTemperature = try decoder.decode(String.self)
    guard let creationTemperatureScale = TemperatureScale(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    decodedMetadata.creationTemperatureScale = creationTemperatureScale
    decodedMetadata.creationPressure = try decoder.decode(String.self)
    guard let creationPressureScale = PressureScale(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    decodedMetadata.creationPressureScale = creationPressureScale
    guard let creationMethod = CreationMethod(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    decodedMetadata.creationMethod = creationMethod
    
    guard let creationUnitCellRelaxationMethod = UnitCellRelaxationMethod(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    decodedMetadata.creationUnitCellRelaxationMethod = creationUnitCellRelaxationMethod
    decodedMetadata.creationAtomicPositionsSoftwarePackage = try decoder.decode(String.self)
    guard let creationAtomicPositionsIonsRelaxationAlgorithm = IonsRelaxationAlgorithm(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    decodedMetadata.creationAtomicPositionsIonsRelaxationAlgorithm = creationAtomicPositionsIonsRelaxationAlgorithm
    guard let creationAtomicPositionsIonsRelaxationCheck = IonsRelaxationCheck(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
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
      
      self.atomAppearance = decodedAtomAppearance
      self.bondAppearance = decodedBondAppearance
      self.atomAnnotation = decodedAtomAnnotation
      self.blockingPocketsState = decodedBlockingPockets
      self.porosity = decodedPorosity
      self.metadata = decodedMetadata
      
      try super.init(fromBinary: decoder)
    }
    else
    {
      self.atomAppearance = decodedAtomAppearance
      self.bondAppearance = decodedBondAppearance
      self.atomAnnotation = decodedAtomAnnotation
      self.blockingPocketsState = decodedBlockingPockets
      self.porosity = decodedPorosity
      self.metadata = decodedMetadata
      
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

