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

/// Non-periodic isolated molecule facade composed directly on `Structure`.
public final class Molecule: Structure, AtomEditor, BondEditor, RKRenderAtomSource, RKRenderBondSource, RKRenderUnitCellSource, RKRenderLocalAxesSource, Cloning
{
  public override var materialType: Object.ObjectType
  {
    return .molecule
  }
  
  public override var buildingBlockCoordinates: SKBuildingBlockAssigner.Coordinates?
  {
    return .nonPeriodic
  }
  
  public override init()
  {
    super.init()
    self.drawUnitCell = false
    reComputeBoundingBox()
  }
  
  public override init(name: String)
  {
    super.init(name: name)
    self.drawUnitCell = false
    reComputeBoundingBox()
  }
  
  public required init(copy molecule: Molecule)
  {
    super.init(copy: molecule)
  }
  
  public required init(clone molecule: Molecule)
  {
    super.init(clone: molecule)
  }
  
  internal init(composedBase base: Structure)
  {
    super.init(clone: base)
    self.periodicDomain = nil
  }
  
  public required init(from object: Object)
  {
    super.init(from: object)
    
    if let atomViewer: AtomViewer = object as? AtomViewer, atomViewer.isFractional
    {
      self.atomTreeController.flattenedLeafNodes().forEach {
        let pos: SIMD3<Double> = $0.representedObject.position
        $0.representedObject.position = self.cell.convertToCartesian(pos)
      }
    }
    
    self.expandSymmetry()
    self.reComputeBoundingBox()
    self.reComputeBonds()
    self.atomTreeController.tag()
    self.bondSetController.tag()
  }
  
  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    try super.init(fromBinary: decoder)
  }
}
