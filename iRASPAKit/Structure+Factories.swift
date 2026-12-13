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
import SymmetryKit
import MathKit

// MARK: - Composed Structure Factories

extension Structure
{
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
    structure.maximumGridEnergyValue = Float(range.1)
    structure.adsorptionSurfaceIsoValue = average
    structure.adsorptionSurfaceRenderingMethod = .isoSurface
    structure.adsorptionVolumeTransferFunction = .CoolWarmDiverging
    structure.drawAdsorptionSurface = true
    let k: Int = VolumetricGridComponent.powerOfTwoCubicGridExponent(for: dimensions)
    structure.encompassingPowerOfTwoCubicGridSize = k
    structure.adsorptionVolumeStepLength = VolumetricGridComponent.defaultVolumeStepLength(forPowerOfTwoExponent: k)
    structure.reComputeBoundingBox()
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
      structure.minimumGridEnergyValue = Float(grid.range.0)
      structure.maximumGridEnergyValue = Float(grid.range.1)
    }
    else
    {
      let grid: VolumetricGridComponent = VolumetricGridComponent()
      grid.sourceKind = .VASPVolumetricData
      structure.volumetricGrid = grid
    }
    if let atomViewer: AtomViewer = object as? AtomViewer, !atomViewer.isFractional
    {
      structure.atomTreeController.flattenedLeafNodes().forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = fract(structure.cell.convertToFractional(pos))
      }
    }
    structure.expandSymmetry()
    structure.reComputeBoundingBox()
    structure.reComputeBonds()
    structure.atomTreeController.tag()
    structure.bondSetController.tag()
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
    structure.maximumGridEnergyValue = Float(range.1)
    structure.adsorptionSurfaceIsoValue = average
    structure.adsorptionSurfaceRenderingMethod = .isoSurface
    structure.adsorptionVolumeTransferFunction = .CoolWarmDiverging
    structure.drawAdsorptionSurface = true
    let k: Int = VolumetricGridComponent.powerOfTwoCubicGridExponent(for: dimensions)
    structure.encompassingPowerOfTwoCubicGridSize = k
    structure.adsorptionVolumeStepLength = VolumetricGridComponent.defaultVolumeStepLength(forPowerOfTwoExponent: k)
    structure.reComputeBoundingBox()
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
      let grid: VolumetricGridComponent = VolumetricGridComponent(copying: viewer, sourceKind: .GaussianCubeVolumetricData)
      structure.volumetricGrid = grid
      structure.minimumGridEnergyValue = Float(grid.range.0)
      structure.maximumGridEnergyValue = Float(grid.range.1)
    }
    else
    {
      let grid: VolumetricGridComponent = VolumetricGridComponent()
      grid.sourceKind = .GaussianCubeVolumetricData
      structure.volumetricGrid = grid
    }
    if let atomViewer: AtomViewer = object as? AtomViewer, !atomViewer.isFractional
    {
      structure.atomTreeController.flattenedLeafNodes().forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = fract(structure.cell.convertToFractional(pos))
      }
    }
    structure.expandSymmetry()
    structure.reComputeBoundingBox()
    structure.reComputeBonds()
    structure.atomTreeController.tag()
    structure.bondSetController.tag()
    return structure
  }
}
