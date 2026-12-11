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

public struct RKVertex: CustomStringConvertible
{
  public var position:  SIMD4<Float>
  public var normal:  SIMD4<Float>
  public var st: SIMD2<Float>
  public var pad: SIMD2<Float> = SIMD2<Float>()
  /// Residue-local stripe coordinates: x = along residue (0–1), y = around cross-section (0–1).
  public var stripeST: SIMD2<Float> = SIMD2<Float>()
  /// Ribbon only: x = user-set color of the residue packed as 1 + (r << 16 | g << 8 | b), 0 when the color of the
  /// secondary-structure type is used. Fills the struct up to its stride of 64 bytes.
  public var colorOverride: SIMD2<Float> = SIMD2<Float>()
  
  public static func packedColorOverride(red: Double, green: Double, blue: Double) -> Float
  {
    func byte(_ value: Double) -> UInt32 {return UInt32(max(0.0, min(255.0, (value * 255.0).rounded())))}
    return Float(1 + (byte(red) << 16 | byte(green) << 8 | byte(blue)))
  }
  
  public init()
  {
    self.position =  SIMD4<Float>(x: 0.0, y: 0.0, z: 0.0, w:1.0)
    self.normal =  SIMD4<Float>(x: 0.0, y: 0.0, z: 0.0, w:0.0)
    self.st = SIMD2<Float>(x: 0.0, y: 0.0)
  }
  
  public init(position:  SIMD4<Float>, normal:  SIMD4<Float>, st: SIMD2<Float>)
  {
    self.position = position
    self.normal =  normal
    self.st = st
  }
  
  public var description: String
  {
    return "{position: \(position), normal: \(normal)}"
  }
}
