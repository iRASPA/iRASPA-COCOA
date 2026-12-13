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
import RenderKit
import SymmetryKit
import BinaryCodable
import simd

/// RASPA volumetric grid facade composed on `VolumetricData` + `VolumetricGridComponent`.
public final class RASPAVolumetricData: VolumetricData, RKRenderVolumetricDataSource, UnitCellEditor, Cloning
{
  public override var materialType: Object.ObjectType
  {
    return .RASPAVolumetricData
  }
  
  public required init(copy RASPADensityVolume: RASPAVolumetricData)
  {
    super.init(copy: RASPADensityVolume)
  }
  
  public required init(clone RASPADensityVolume: RASPAVolumetricData)
  {
    super.init(clone: RASPADensityVolume)
  }
  
  internal init(composedBase base: VolumetricData)
  {
    super.init(copy: base)
  }
  
  public required init(from object: Object)
  {
    super.init(from: object)
  }
  
  public override init(name: String, dimensions: SIMD3<Int32>, spacing: SIMD3<Double>, cell: SKCell, data: Data, dataType: SKStructure.DataType)
  {
    super.init(name: name, dimensions: dimensions, spacing: spacing, cell: cell, data: data, dataType: dataType)
  }
  
  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    try super.init(fromBinary: decoder)
  }
}
