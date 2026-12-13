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

public enum ProteinRibbonColorSet: String, CaseIterable, Sendable
{
  case standardAcademic = "Standard Academic"
  case modernUI = "Modern UI"
  case biophysicalProperties = "Biophysical Properties"
  case infographic = "Infographic"
  case rasMol = "RasMol"
  case pymol = "PyMOL"
  case vmd = "VMD"
  case jmolShapely = "Jmol Shapely"
  case chimera = "Chimera"
  
  public var displayName: String
  {
    return self.rawValue
  }
  
  public var coilColor: SIMD3<Float>
  {
    switch self
    {
    case .standardAcademic: return SIMD3<Float>(0.0, 1.0, 0.0)
    case .modernUI: return SIMD3<Float>(0.25, 0.27, 0.30)
    case .biophysicalProperties: return SIMD3<Float>(1.0, 0.2, 0.6)
    case .infographic: return SIMD3<Float>(0.85, 0.75, 0.60)
    case .rasMol: return SIMD3<Float>(1.0, 1.0, 1.0)
    case .pymol: return SIMD3<Float>(0.0, 1.0, 0.0)
    case .vmd: return SIMD3<Float>(1.0, 1.0, 1.0)
    case .jmolShapely: return SIMD3<Float>(1.0, 1.0, 1.0)
    case .chimera: return SIMD3<Float>(190.0/255.0, 190.0/255.0, 190.0/255.0)
    }
  }
  
  public var helixColor: SIMD3<Float>
  {
    switch self
    {
    case .standardAcademic: return SIMD3<Float>(1.0, 0.0, 1.0)
    case .modernUI: return SIMD3<Float>(0.0, 0.55, 0.65)
    case .biophysicalProperties: return SIMD3<Float>(0.05, 0.25, 0.65)
    case .infographic: return SIMD3<Float>(0.75, 0.65, 0.90)
    case .rasMol: return SIMD3<Float>(240.0/255.0, 0.0, 128.0/255.0)
    case .pymol: return SIMD3<Float>(1.0, 0.0, 0.0)
    case .vmd: return SIMD3<Float>(0.65, 0.0, 0.65)
    case .jmolShapely: return SIMD3<Float>(1.0, 0.0, 128.0/255.0)
    case .chimera: return SIMD3<Float>(1.0, 69.0/255.0, 0.0)
    }
  }
  
  public var sheetColor: SIMD3<Float>
  {
    switch self
    {
    case .standardAcademic: return SIMD3<Float>(1.0, 1.0, 0.0)
    case .modernUI: return SIMD3<Float>(0.95, 0.60, 0.15)
    case .biophysicalProperties: return SIMD3<Float>(0.40, 0.75, 1.0)
    case .infographic: return SIMD3<Float>(0.60, 0.90, 0.75)
    case .rasMol: return SIMD3<Float>(1.0, 1.0, 0.0)
    case .pymol: return SIMD3<Float>(1.0, 1.0, 0.0)
    case .vmd: return SIMD3<Float>(1.0, 1.0, 0.0)
    case .jmolShapely: return SIMD3<Float>(1.0, 200.0/255.0, 0.0)
    case .chimera: return SIMD3<Float>(160.0/255.0, 32.0/255.0, 240.0/255.0)
    }
  }
  
  public func color(for structure: ProteinRibbonSecondaryStructure) -> SIMD3<Float>
  {
    switch structure
    {
    case .coil: return coilColor
    case .helix: return helixColor
    case .sheet: return sheetColor
    }
  }
}

/// Standard scientific color palettes for DNA/RNA ribbons and nucleobases.
public enum DNARibbonColorSet: String, CaseIterable, Sendable
{
  case ndbStandard = "NDB Standard"
  case pymol = "PyMOL"
  case rasMol = "RasMol"
  case chimeraX = "ChimeraX"
  case purinePyrimidine = "Purine / Pyrimidine"
  case colorblindSafe = "Colorblind Safe"
  case modernUI = "Modern UI"
  case infographic = "Infographic"
  case monochrome = "Monochrome"

  public var displayName: String
  {
    return self.rawValue
  }

  public var backboneColor: SIMD3<Float>
  {
    switch self
    {
    case .ndbStandard:      return SIMD3<Float>(0.76, 0.74, 0.70)
    case .pymol:            return SIMD3<Float>(0.95, 0.72, 0.20)
    case .rasMol:           return SIMD3<Float>(0.72, 0.72, 0.75)
    case .chimeraX:         return SIMD3<Float>(0.60, 0.68, 0.78)
    case .purinePyrimidine: return SIMD3<Float>(0.78, 0.78, 0.80)
    case .colorblindSafe:   return SIMD3<Float>(0.68, 0.70, 0.73)
    case .modernUI:         return SIMD3<Float>(0.28, 0.32, 0.38)
    case .infographic:      return SIMD3<Float>(0.85, 0.78, 0.68)
    case .monochrome:       return SIMD3<Float>(0.32, 0.62, 0.86)
    }
  }

  public var adenineColor: SIMD3<Float>
  {
    switch self
    {
    case .ndbStandard:      return SIMD3<Float>(0.86, 0.22, 0.22)
    case .pymol:            return SIMD3<Float>(0.88, 0.24, 0.24)
    case .rasMol:           return SIMD3<Float>(160.0 / 255.0, 160.0 / 255.0, 1.0)
    case .chimeraX:         return SIMD3<Float>(0.28, 0.52, 0.86)
    case .purinePyrimidine: return SIMD3<Float>(0.16, 0.52, 0.78)
    case .colorblindSafe:   return SIMD3<Float>(213.0 / 255.0, 94.0 / 255.0, 0.0)
    case .modernUI:         return SIMD3<Float>(0.00, 0.55, 0.65)
    case .infographic:      return SIMD3<Float>(0.88, 0.52, 0.52)
    case .monochrome:       return SIMD3<Float>(0.48, 0.72, 0.92)
    }
  }

  public var cytosineColor: SIMD3<Float>
  {
    switch self
    {
    case .ndbStandard:      return SIMD3<Float>(0.95, 0.78, 0.16)
    case .pymol:            return SIMD3<Float>(0.95, 0.85, 0.22)
    case .rasMol:           return SIMD3<Float>(1.0, 140.0 / 255.0, 75.0 / 255.0)
    case .chimeraX:         return SIMD3<Float>(0.94, 0.76, 0.22)
    case .purinePyrimidine: return SIMD3<Float>(0.92, 0.48, 0.16)
    case .colorblindSafe:   return SIMD3<Float>(240.0 / 255.0, 228.0 / 255.0, 66.0 / 255.0)
    case .modernUI:         return SIMD3<Float>(0.95, 0.60, 0.15)
    case .infographic:      return SIMD3<Float>(0.94, 0.84, 0.50)
    case .monochrome:       return SIMD3<Float>(0.42, 0.68, 0.89)
    }
  }

  public var guanineColor: SIMD3<Float>
  {
    switch self
    {
    case .ndbStandard:      return SIMD3<Float>(0.18, 0.68, 0.30)
    case .pymol:            return SIMD3<Float>(0.20, 0.72, 0.28)
    case .rasMol:           return SIMD3<Float>(1.0, 112.0 / 255.0, 112.0 / 255.0)
    case .chimeraX:         return SIMD3<Float>(0.24, 0.70, 0.44)
    case .purinePyrimidine: return SIMD3<Float>(0.22, 0.68, 0.88)
    case .colorblindSafe:   return SIMD3<Float>(0.0, 158.0 / 255.0, 115.0 / 255.0)
    case .modernUI:         return SIMD3<Float>(0.20, 0.72, 0.52)
    case .infographic:      return SIMD3<Float>(0.55, 0.82, 0.68)
    case .monochrome:       return SIMD3<Float>(0.52, 0.75, 0.94)
    }
  }

  public var thymineColor: SIMD3<Float>
  {
    switch self
    {
    case .ndbStandard:      return SIMD3<Float>(0.22, 0.48, 0.88)
    case .pymol:            return SIMD3<Float>(0.25, 0.50, 0.92)
    case .rasMol:           return SIMD3<Float>(160.0 / 255.0, 1.0, 160.0 / 255.0)
    case .chimeraX:         return SIMD3<Float>(0.86, 0.28, 0.28)
    case .purinePyrimidine: return SIMD3<Float>(0.88, 0.30, 0.24)
    case .colorblindSafe:   return SIMD3<Float>(86.0 / 255.0, 180.0 / 255.0, 233.0 / 255.0)
    case .modernUI:         return SIMD3<Float>(0.85, 0.32, 0.42)
    case .infographic:      return SIMD3<Float>(0.56, 0.72, 0.92)
    case .monochrome:       return SIMD3<Float>(0.38, 0.65, 0.88)
    }
  }

  public var uracilColor: SIMD3<Float>
  {
    switch self
    {
    case .ndbStandard:      return SIMD3<Float>(0.16, 0.76, 0.84)
    case .pymol:            return SIMD3<Float>(0.25, 0.50, 0.92)
    case .rasMol:           return SIMD3<Float>(1.0, 128.0 / 255.0, 128.0 / 255.0)
    case .chimeraX:         return SIMD3<Float>(0.18, 0.74, 0.78)
    case .purinePyrimidine: return SIMD3<Float>(0.95, 0.65, 0.20)
    case .colorblindSafe:   return SIMD3<Float>(204.0 / 255.0, 121.0 / 255.0, 167.0 / 255.0)
    case .modernUI:         return SIMD3<Float>(0.58, 0.42, 0.84)
    case .infographic:      return SIMD3<Float>(0.76, 0.64, 0.88)
    case .monochrome:       return SIMD3<Float>(0.45, 0.70, 0.90)
    }
  }

  public func color(for baseKind: SKNucleotideBaseKind) -> SIMD3<Float>
  {
    switch baseKind
    {
    case .adenine: return adenineColor
    case .cytosine: return cytosineColor
    case .guanine: return guanineColor
    case .thymine: return thymineColor
    case .uracil: return uracilColor
    case .unknown: return backboneColor
    }
  }
}
