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
import MathKit

/// Periodic protein-crystal facade composed from `Structure` + Cartesian `PeriodicDomain` + `ProteinRibbonComponent` + `EnergyGridComponent`.
public final class ProteinCrystal: Structure, AtomEditor, BondEditor, PeriodicCrystalBacked, ProteinRibbonBacked, RKRenderAtomSource, RKRenderBondSource, RKRenderUnitCellSource, RKRenderLocalAxesSource, Cloning
{
  public override var materialType: Object.ObjectType
  {
    return .proteinCrystal
  }
  
  public override init()
  {
    super.init()
    self.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                         coordinateRepresentation: .cartesian,
                                         periodicFollowsDrawUnitCell: true,
                                         hasExternalPeriodicBonds: false)
    self.proteinRibbon = ProteinRibbonComponent()
    self.drawUnitCell = true
    self.drawAtoms = false
    self.drawBonds = false
  }
  
  public override init(name: String)
  {
    super.init(name: name)
    self.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                         coordinateRepresentation: .cartesian,
                                         periodicFollowsDrawUnitCell: true,
                                         hasExternalPeriodicBonds: false)
    self.proteinRibbon = ProteinRibbonComponent()
    self.drawUnitCell = true
    self.drawAtoms = false
    self.drawBonds = false
    reComputeBoundingBox()
  }
  
  public required init(copy proteinCrystal: ProteinCrystal)
  {
    super.init(copy: proteinCrystal)
    if self.periodicDomain == nil
    {
      self.periodicDomain = PeriodicDomain(spaceGroup: proteinCrystal.spaceGroup,
                                           coordinateRepresentation: .cartesian,
                                           periodicFollowsDrawUnitCell: true,
                                           hasExternalPeriodicBonds: false)
    }
    if self.proteinRibbon == nil
    {
      self.proteinRibbon = proteinCrystal.proteinRibbon?.copy() ?? ProteinRibbonComponent()
    }
  }
  
  public required init(clone proteinCrystal: ProteinCrystal)
  {
    super.init(clone: proteinCrystal)
    if self.periodicDomain == nil
    {
      self.periodicDomain = PeriodicDomain(spaceGroup: proteinCrystal.spaceGroup,
                                           coordinateRepresentation: .cartesian,
                                           periodicFollowsDrawUnitCell: true,
                                           hasExternalPeriodicBonds: false)
    }
    if self.proteinRibbon == nil
    {
      self.proteinRibbon = proteinCrystal.proteinRibbon?.copy() ?? ProteinRibbonComponent()
    }
    rebuildBackbone()
  }
  
  internal init(composedBase base: Structure)
  {
    super.init(clone: base)
    if self.periodicDomain == nil
    {
      self.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                           coordinateRepresentation: .cartesian,
                                           periodicFollowsDrawUnitCell: true,
                                           hasExternalPeriodicBonds: false)
    }
    if self.proteinRibbon == nil
    {
      self.proteinRibbon = ProteinRibbonComponent()
    }
    _ = ProteinAtomTreeBuilder.applyHierarchyIfNeeded(to: self.atomTreeController,
                                                      secondaryStructureMethod: self.ribbonSecondaryStructureMethod)
    rebuildBackbone()
  }
  
  public required init(from object: Object)
  {
    super.init(from: object)
    let sourceSpaceGroup: SKSpacegroup = (object as? SpaceGroupEditor)?.spaceGroup ?? SKSpacegroup(HallNumber: 1)
    self.periodicDomain = PeriodicDomain(spaceGroup: sourceSpaceGroup,
                                         coordinateRepresentation: .cartesian,
                                         periodicFollowsDrawUnitCell: true,
                                         hasExternalPeriodicBonds: false)
    self.proteinRibbon = (object as? Structure)?.proteinRibbon?.copy() ?? ProteinRibbonComponent()
    
    if let atomViewer: AtomViewer = object as? AtomViewer, atomViewer.isFractional
    {
      self.atomTreeController.flattenedLeafNodes().forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = self.cell.convertToCartesian(pos)
      }
    }
    
    _ = ProteinAtomTreeBuilder.applyHierarchyIfNeeded(to: self.atomTreeController,
                                                      secondaryStructureMethod: self.ribbonSecondaryStructureMethod)
    
    self.drawUnitCell = true
    self.expandSymmetry()
    self.reComputeBoundingBox()
    self.reComputeBonds()
    self.atomTreeController.tag()
    self.bondSetController.tag()
    rebuildBackbone()
  }
  
  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    try super.init(fromBinary: decoder)
    if self.periodicDomain == nil
    {
      self.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                           coordinateRepresentation: .cartesian,
                                           periodicFollowsDrawUnitCell: true,
                                           hasExternalPeriodicBonds: false)
    }
    if self.proteinRibbon == nil
    {
      self.proteinRibbon = ProteinRibbonComponent()
    }
    _ = ProteinAtomTreeBuilder.applyHierarchyIfNeeded(to: self.atomTreeController,
                                                      secondaryStructureMethod: self.ribbonSecondaryStructureMethod)
    rebuildBackbone()
  }
}
