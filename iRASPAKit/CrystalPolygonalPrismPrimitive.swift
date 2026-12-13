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
import RenderKit
import SymmetryKit
import BinaryCodable

/// Periodic crystal polygonal-prism primitive facade composed on `Primitive` + `PrimitiveRenderBuilder`.
public final class CrystalPolygonalPrismPrimitive: Primitive, UnitCellEditor, RKRenderCrystalPolygonalPrismObjectsSource, RKRenderUnitCellSource, Cloning
{
  public override var materialType: Object.ObjectType { return .crystalPolygonalPrismPrimitive }
  
  public var renderCrystalPolygonalPrismObjects: [RKInPerInstanceAttributesAtoms]
  {
    return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: false)
  }
  
  public var renderSelectedCrystalPolygonalPrismObjects: [RKInPerInstanceAttributesAtoms]
  {
    return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: true)
  }
  
  public override init(name: String)
  {
    super.init(name: name)
    self.primitiveShape = .polygonalPrism
    self.isPeriodicPrimitive = true
    PrimitiveRenderBuilder.initializeDefaultCenterAtom(on: self, isPeriodic: true)
  }
  
  public required init(copy crystalPolygonalPrismPrimitive: CrystalPolygonalPrismPrimitive)
  {
    super.init(copy: crystalPolygonalPrismPrimitive)
    self.primitiveShape = .polygonalPrism
    self.isPeriodicPrimitive = true
  }
  
  public required init(clone crystalPolygonalPrismPrimitive: CrystalPolygonalPrismPrimitive)
  {
    super.init(clone: crystalPolygonalPrismPrimitive)
    self.primitiveShape = .polygonalPrism
    self.isPeriodicPrimitive = true
  }
  
  internal init(composedBase base: Primitive)
  {
    super.init(clone: base)
    self.primitiveShape = .polygonalPrism
    self.isPeriodicPrimitive = true
  }
  
  public required init(from object: Object)
  {
    super.init(from: object)
    self.primitiveShape = .polygonalPrism
    self.isPeriodicPrimitive = true
  }
  
  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    try super.init(fromBinary: decoder)
    self.primitiveShape = .polygonalPrism
    self.isPeriodicPrimitive = true
  }
}
