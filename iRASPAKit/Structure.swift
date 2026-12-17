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
  internal static var classVersionNumber: Int = 23

  public var builderData = ""
  // Keep static membership attached to atoms through moves and tree reordering.
  public var builderSelections: [String: Set<SKAsymmetricAtom>] = [:]

  internal var builderSelectionIndices: [String: [Int]]
  {
    get
    {
      guard !builderSelections.isEmpty else { return [:] }
      let nodes = atomTreeController.flattenedLeafNodes()
      return builderSelections.mapValues { members in nodes.indices.filter { members.contains(nodes[$0].representedObject) } }
    }
    set
    {
      guard !newValue.isEmpty else { builderSelections = [:]; return }
      let nodes = atomTreeController.flattenedLeafNodes()
      builderSelections = newValue.mapValues { indices in
        Set(indices.compactMap { nodes.indices.contains($0) ? nodes[$0].representedObject : nil })
      }
    }
  }
  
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
  
  /// Synthetic-polymer backbone/ribbon component (`nil` unless this structure represents a synthetic polymer).
  public var polymerRibbon: PolymerRibbonComponent? = nil
  {
    didSet { polymerRibbon?.owner = self }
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
    return (periodicDomain?.coordinateRepresentation == .cartesian) && proteinRibbon == nil && dnaRibbon == nil && polymerRibbon == nil && volumetricGrid == nil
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
  
  public override var polymerRibbonEditor: PolymerRibbonStructureEditor?
  {
    guard let ribbon: PolymerRibbonComponent = polymerRibbon else { return nil }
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
    if let polymer: PolymerRibbonComponent = polymerRibbon
    {
      polymer.owner = self
      return polymer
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
  
  /// Atom copies participating in adsorption/VDW surface generation (omits any group/node marked `excludeFromSurface`).
  public var surfaceAtomCopies: [SKAtomCopy]
  {
    let excluded: Set<ObjectIdentifier> = self.atomTreeController.excludedFromSurfaceAtomIDs()
    let leafNodes: [SKAtomTreeNode] = self.atomTreeController.flattenedLeafNodes()
    let asymmetricAtoms: [SKAsymmetricAtom] = excluded.isEmpty
      ? leafNodes.compactMap { $0.representedObject }
      : leafNodes.compactMap { node -> SKAsymmetricAtom? in
          let atom: SKAsymmetricAtom = node.representedObject
          return excluded.contains(ObjectIdentifier(atom)) ? nil : atom
        }
    return asymmetricAtoms.flatMap { $0.copies }.filter { $0.type == .copy }
  }
  
  public var potentialParameters: [SIMD2<Double>]
  {
    return surfaceAtomCopies.map { $0.asymmetricParentAtom.potentialParameters }
  }
  
  public var atomUnitCellPositions: [SIMD3<Double>]
  {
    return periodicDomain?.atomUnitCellPositions(of: self) ?? []
  }
  public var atomUnitCellElementIdentifiers: [Int]
  {
    return surfaceAtomCopies.map { $0.asymmetricParentAtom.elementIdentifier }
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
      self.structureGravimetricNitrogenSurfaceArea = self.structureMass > 0.0 ? (structureNitrogenSurfaceArea * SKConstant.AvogadroConstantPerAngstromSquared / self.structureMass) : 0.0
      self.structureVolumetricNitrogenSurfaceArea = self.cell.volume > 0.0 ? (structureNitrogenSurfaceArea * 1e4 / self.cell.volume) : 0.0
    }
  }
  
  public var structureWellSurfaceArea: Double = 0.0
  {
    didSet
    {
      self.structureGravimetricWellSurfaceArea = self.structureMass > 0.0 ? (structureWellSurfaceArea * SKConstant.AvogadroConstantPerAngstromSquared / self.structureMass) : 0.0
      self.structureVolumetricWellSurfaceArea = self.cell.volume > 0.0 ? (structureWellSurfaceArea * 1e4 / self.cell.volume) : 0.0
    }
  }
  
  public var structureGeometricSurfaceArea: Double = 0.0
  {
    didSet
    {
      self.structureGravimetricGeometricSurfaceArea = self.structureMass > 0.0 ? (structureGeometricSurfaceArea * SKConstant.AvogadroConstantPerAngstromSquared / self.structureMass) : 0.0
      self.structureVolumetricGeometricSurfaceArea = self.cell.volume > 0.0 ? (structureGeometricSurfaceArea * 1e4 / self.cell.volume) : 0.0
    }
  }
  
  public var structureVanDerWaalsGeometricSurfaceArea: Double = 0.0
  {
    didSet
    {
      self.structureGravimetricVanDerWaalsGeometricSurfaceArea = self.structureMass > 0.0 ? (structureVanDerWaalsGeometricSurfaceArea * SKConstant.AvogadroConstantPerAngstromSquared / self.structureMass) : 0.0
      self.structureVolumetricVanDerWaalsGeometricSurfaceArea = self.cell.volume > 0.0 ? (structureVanDerWaalsGeometricSurfaceArea * 1e4 / self.cell.volume) : 0.0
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
      guard let domain: PeriodicDomain = periodicDomain else { return false }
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
  public var polyhedraCacheVersion: UInt64 = 0
  public var polyhedraSavedColors: [NSColor]? = nil
  public var polyhedraSavedVisibleIndices: Set<Int>? = nil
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
    self.maximumGridEnergyValue = other.maximumGridEnergyValue
    self.periodicDomain = other.periodicDomain?.copy()
    self.proteinRibbon = other.proteinRibbon?.copy()
    self.dnaRibbon = other.dnaRibbon?.copy()
    self.polymerRibbon = other.polymerRibbon?.copy()
    self.energyGrid = other.energyGrid.copy()
    self.volumetricGrid = other.volumetricGrid?.copy()
    self.isMolecule = other.isMolecule
    self.drawPolyhedra = other.drawPolyhedra
    self.polyhedraOpacity = other.polyhedraOpacity
    self.polyhedraClipToUnitCell = other.polyhedraClipToUnitCell
    self.polyhedraEdgeStrength = other.polyhedraEdgeStrength
    self.polyhedraSavedColors = other.polyhedraSavedColors
    self.polyhedraSavedVisibleIndices = other.polyhedraSavedVisibleIndices
    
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
      self.blockingPocketsState = structure.blockingPocketsState
      self.citationJournalPageNumbers = structure.citationJournalPageNumbers
      self.cellFormulaUnitsZ = structure.cellFormulaUnitsZ
      self.minimumGridEnergyValue = structure.minimumGridEnergyValue
      self.maximumGridEnergyValue = structure.maximumGridEnergyValue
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
    
    builderData = clone.builderData
    builderSelectionIndices = clone.builderSelectionIndices
    // restore selection by indexPath so both group and leaf selections map accurately
    let selectedPaths: [IndexPath] = clone.atomTreeController.selectedTreeNodes.map { $0.indexPath }
    self.atomTreeController.selectedTreeNodes = Set(selectedPaths.compactMap { self.atomTreeController.nodeAtIndexPath($0) })
    if let selectedPath: IndexPath = clone.atomTreeController.selectedTreeNode?.indexPath
    {
      self.atomTreeController.selectedTreeNode = self.atomTreeController.nodeAtIndexPath(selectedPath)
    }
    self.bondSetController.selectedObjects = clone.bondSetController.selectedObjects
    
    if self.proteinRibbon != nil || self.dnaRibbon != nil || self.polymerRibbon != nil
    {
      self.rebuildBackbone()
    }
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
      
      structure.bondSetController.bonds = Array(computedBonds)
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
    for root in newAtoms
    {
      for node in root.flattenedNodes()
      {
        if isFractional
        {
          node.representedObject.position = fract(self.cell.convertToFractional(node.representedObject.position))
        }
        if !node.isGroup
        {
          expandSymmetry(asymmetricAtom: node.representedObject)
        }
      }
    }
  }
  
  private func deepCopyAtomTreeNode(_ node: SKAtomTreeNode, convertToCartesian: Bool) -> SKAtomTreeNode
  {
    let copiedNode: SKAtomTreeNode = SKAtomTreeNode(copy: node)
    copiedNode.groupKind = node.groupKind
    if convertToCartesian
    {
      copiedNode.representedObject.position = self.cell.convertToCartesian(copiedNode.representedObject.position)
    }
    for child in node.childNodes
    {
      let copiedChild: SKAtomTreeNode = deepCopyAtomTreeNode(child, convertToCartesian: convertToCartesian)
      copiedChild.append(inParent: copiedNode)
    }
    return copiedNode
  }

  public func readySelectedAtomsForCopyAndPaste() -> [SKAtomTreeNode]
  {
    let isFractional: Bool = periodicDomain?.isFractional == true
    return self.atomTreeController.selectedNodes.map { deepCopyAtomTreeNode($0, convertToCartesian: isFractional) }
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
    
    let volume: Double = self.cell.volume
    self.structureDensity = (volume > 0.0) ? (1.0e-3 * self.structureMass / (SKConstant.AvogadroConstantPerAngstromCubed * volume)) : 0.0
    self.structureSpecificVolume = (self.structureDensity > 0.0) ? (1.0e3 / self.structureDensity) : 0.0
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
    if asymmetricAtom.copies.count != 1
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
      self.invalidatePolyhedraCache()
    }
  }
  
  public func translateSelection(by shift: SIMD3<Double>)
  {
    for node in self.atomTreeController.selectedTreeNodes
    {
      for leaf in node.flattenedLeafNodes()
      {
        leaf.representedObject.displacement = shift
      }
    }
  }

  public func clearSelectionDisplacement()
  {
    for node in self.atomTreeController.flattenedNodes()
    {
      node.representedObject.displacement = SIMD3<Double>(0.0, 0.0, 0.0)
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
    let atoms: [SKAtomCopy] = self.atomTreeController.selectedTreeNodes.flatMap { $0.flattenedLeafNodes() }.flatMap { $0.representedObject.copies }.filter { $0.type == .copy }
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
  
  // MARK: -
  // MARK: Binary Encodable & Decodable support

  internal var decodedArchiveVersionNumber: Int = Structure.classVersionNumber
  
  public override func binaryEncode(to encoder: BinaryEncoder)
  {
    encodeBaseStructure(to: encoder)
  }
  
  public required convenience init(fromBinary decoder: BinaryDecoder) throws
  {
    try self.init(fromBinary: decoder, deferFinalization: false)
  }

  internal init(fromBinary decoder: BinaryDecoder, deferFinalization: Bool) throws
  {
    let decoded: DecodedBinaryStructure = try Structure.decodeBinaryStructure(from: decoder)
    self.decodedArchiveVersionNumber = decoded.versionNumber
    
    if let legacySpaceGroup = decoded.legacySpaceGroup
    {
      self.legacySpaceGroup = legacySpaceGroup
    }
    self.legacyPrimitivePayload = decoded.legacyPrimitivePayload
    self.minimumGridEnergyValue = decoded.minimumGridEnergyValue
    self.atomTreeController = decoded.atomTreeController
    self.bondSetController = decoded.bondSetController
    self.adsorptionSurfaceAppearance = decoded.adsorptionSurfaceAppearance
    self.atomAppearance = decoded.atomAppearance
    self.bondAppearance = decoded.bondAppearance
    self.atomAnnotation = decoded.atomAnnotation
    self.blockingPocketsState = decoded.blockingPocketsState
    self.porosity = decoded.porosity
    self.metadata = decoded.metadata
    
    if decoded.versionNumber >= 9
    {
      try super.init(fromBinary: decoder)
    }
    else
    {
      super.init()
      self.applyLegacyObjectFields(decoded.legacyObjectFields)
    }
    
    builderData = decoded.builderData
    builderSelectionIndices = decoded.builderSelectionIndices
    if !deferFinalization
    {
      self.finalizeBinaryDecode(versionNumber: decoded.versionNumber)
    }
  }
  
}

