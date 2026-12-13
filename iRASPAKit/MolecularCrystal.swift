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

/// Periodic molecular-crystal facade composed from `Structure` + Cartesian `PeriodicDomain` + `EnergyGridComponent`.
public final class MolecularCrystal: Structure, AtomEditor, BondEditor, PeriodicCrystalBacked, RKRenderAtomSource, RKRenderBondSource, RKRenderUnitCellSource, RKRenderLocalAxesSource, Cloning
{
  public override var materialType: Object.ObjectType
  {
    return .molecularCrystal
  }
  
  public override var scaleAtomsByOccupancy: Bool
  {
    return true
  }
  
  public override var buildingBlockCoordinates: SKBuildingBlockAssigner.Coordinates?
  {
    return .cartesian(self.cell)
  }
  
  public override init()
  {
    super.init()
    self.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                         coordinateRepresentation: .cartesian,
                                         periodicFollowsDrawUnitCell: true,
                                         hasExternalPeriodicBonds: false)
    self.drawUnitCell = true
    reComputeBoundingBox()
  }
  
  public override init(name: String)
  {
    super.init(name: name)
    self.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                         coordinateRepresentation: .cartesian,
                                         periodicFollowsDrawUnitCell: true,
                                         hasExternalPeriodicBonds: false)
    self.drawUnitCell = true
    reComputeBoundingBox()
  }
  
  public required init(copy molecularCrystal: MolecularCrystal)
  {
    super.init(copy: molecularCrystal)
    if self.periodicDomain == nil
    {
      self.periodicDomain = PeriodicDomain(spaceGroup: molecularCrystal.spaceGroup,
                                           coordinateRepresentation: .cartesian,
                                           periodicFollowsDrawUnitCell: true,
                                           hasExternalPeriodicBonds: false)
    }
  }
  
  public required init(clone molecularCrystal: MolecularCrystal)
  {
    super.init(clone: molecularCrystal)
    if self.periodicDomain == nil
    {
      self.periodicDomain = PeriodicDomain(spaceGroup: molecularCrystal.spaceGroup,
                                           coordinateRepresentation: .cartesian,
                                           periodicFollowsDrawUnitCell: true,
                                           hasExternalPeriodicBonds: false)
    }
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
  }
  
  public required init(from object: Object)
  {
    super.init(from: object)
    
    let sourceSpaceGroup: SKSpacegroup = (object as? SpaceGroupEditor)?.spaceGroup ?? SKSpacegroup(HallNumber: 1)
    self.periodicDomain = PeriodicDomain(spaceGroup: sourceSpaceGroup,
                                         coordinateRepresentation: .cartesian,
                                         periodicFollowsDrawUnitCell: true,
                                         hasExternalPeriodicBonds: false)
    
    if let atomViewer: AtomViewer = object as? AtomViewer, atomViewer.isFractional
    {
      self.atomTreeController.flattenedLeafNodes().forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = self.cell.convertToCartesian(pos)
      }
    }
    
    self.drawUnitCell = true
    self.expandSymmetry()
    self.reComputeBoundingBox()
    self.reComputeBonds()
    self.atomTreeController.tag()
    self.bondSetController.tag()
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
  }
}
