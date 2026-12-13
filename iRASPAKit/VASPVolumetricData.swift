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

/// VASP density volume (CHGCAR/LOCPOT/ELFCAR) facade composed on `Structure` + fractional `PeriodicDomain` + `VolumetricGridComponent`.
public final class VASPVolumetricData: Structure, VolumetricStructureBacked, RKRenderAtomSource, RKRenderBondSource, RKRenderUnitCellSource, RKRenderLocalAxesSource
{
  private static func makeDefaultPeriodicDomain() -> PeriodicDomain
  {
    return PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                          coordinateRepresentation: .fractional,
                          periodicFollowsDrawUnitCell: false,
                          hasExternalPeriodicBonds: true)
  }
  
  public var VASPType: SKStructure.VASPType
  {
    get { return self.volumetricGrid?.vaspType ?? .CHGCAR }
    set
    {
      if self.volumetricGrid == nil
      {
        self.volumetricGrid = VolumetricGridComponent()
      }
      self.volumetricGrid?.vaspType = newValue
    }
  }
  
  public override var materialType: Object.ObjectType
  {
    return .VASPVolumetricData
  }
  
  public override var boundingBox: SKBoundingBox
  {
    return VolumetricGridComponent.cellCornerBoundingBox(for: self.cell)
  }
  
  public required init(copy VASPDensityVolume: VASPVolumetricData)
  {
    super.init(copy: VASPDensityVolume)
    self.periodicDomain = VASPDensityVolume.periodicDomain?.copy() ?? Self.makeDefaultPeriodicDomain()
    self.volumetricGrid = VASPDensityVolume.volumetricGrid?.copy() ?? VolumetricGridComponent()
  }
  
  public required init(clone VASPDensityVolume: VASPVolumetricData)
  {
    super.init(clone: VASPDensityVolume)
    self.periodicDomain = VASPDensityVolume.periodicDomain?.copy() ?? Self.makeDefaultPeriodicDomain()
    self.volumetricGrid = VASPDensityVolume.volumetricGrid?.copy() ?? VolumetricGridComponent()
  }
  
  internal init(composedBase base: Structure)
  {
    super.init(clone: base)
    self.periodicDomain = base.periodicDomain?.copy() ?? Self.makeDefaultPeriodicDomain()
    self.volumetricGrid = base.volumetricGrid?.copy() ?? VolumetricGridComponent()
  }
  
  public required init(from object: Object)
  {
    super.init(from: object)
    self.periodicDomain = Self.makeDefaultPeriodicDomain()
    if let isosurfaceViewer: VolumetricDataViewer = object as? VolumetricDataViewer
    {
      let grid: VolumetricGridComponent = VolumetricGridComponent(copying: isosurfaceViewer)
      if let vaspSource: VASPVolumetricData = object as? VASPVolumetricData
      {
        grid.vaspType = vaspSource.VASPType
      }
      self.volumetricGrid = grid
    }
    else
    {
      self.volumetricGrid = VolumetricGridComponent()
    }
  }
  
  public init(name: String, dimensions: SIMD3<Int32>, spacing: SIMD3<Double>, cell: SKCell, data: Data, range: (Double, Double), average: Double, variance: Double, VASPType: SKStructure.VASPType)
  {
    super.init()
    self.periodicDomain = Self.makeDefaultPeriodicDomain()
    self.displayName = name
    self.cell = cell
    self.volumetricGrid = VolumetricGridComponent(dimensions: dimensions,
                                                  spacing: spacing,
                                                  range: range,
                                                  data: data,
                                                  average: average,
                                                  variance: variance,
                                                  vaspType: VASPType)
    self.minimumGridEnergyValue = Float(range.0)
    self.maximumGridEnergyValue = Float(0.0)
    self.adsorptionSurfaceIsoValue = average
    self.adsorptionSurfaceRenderingMethod = .isoSurface
    self.adsorptionVolumeTransferFunction = .CoolWarmDiverging
    self.drawAdsorptionSurface = true
    
    let k: Int = VolumetricGridComponent.powerOfTwoCubicGridExponent(for: dimensions)
    self.encompassingPowerOfTwoCubicGridSize = k
    self.adsorptionVolumeStepLength = VolumetricGridComponent.defaultVolumeStepLength(forPowerOfTwoExponent: k)
  }
  
  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    try super.init(fromBinary: decoder)
    if self.periodicDomain == nil
    {
      self.periodicDomain = Self.makeDefaultPeriodicDomain()
    }
    if self.volumetricGrid == nil
    {
      self.volumetricGrid = VolumetricGridComponent()
    }
  }
}
