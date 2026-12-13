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
import simd
import MathKit


public class VolumetricData: Object, AdsorptionSurfaceAppearanceBacked, VolumetricDataViewer, RKRenderVolumetricDataSource, RKRenderUnitCellSource, UnitCellEditor, Cloning
{
  private static var classVersionNumber: Int = 3
  
  public override var materialType: Object.ObjectType
  {
    return volumetricGrid.sourceKind
  }
  
  // MARK: - Dynamic Composition Capability Views
  
  public override var unitCellViewer: UnitCellViewer? { return self }
  public override var unitCellEditor: UnitCellEditor? { return self }
  public override var volumetricDataViewer: VolumetricDataViewer? { return self }
  public override var rkUnitCellSource: RKRenderUnitCellSource? { return self }
  public override var rkVolumetricDataSource: RKRenderVolumetricDataSource? { return self }
  
  /// Composed scalar-field grid state and texture/gradient builders.
  public var volumetricGrid: VolumetricGridComponent = VolumetricGridComponent()
  
  /// Shared adsorption-surface & volume-rendering appearance settings.
  public var adsorptionSurfaceAppearance: AdsorptionSurfaceAppearance = AdsorptionSurfaceAppearance(defaultTransferFunction: .CoolWarmDiverging)
  
  public var dimensions: SIMD3<Int32>
  {
    get { return volumetricGrid.dimensions }
    set { volumetricGrid.dimensions = newValue }
  }
  public var spacing: SIMD3<Double>
  {
    get { return volumetricGrid.spacing }
    set { volumetricGrid.spacing = newValue }
  }
  public var range: (Double, Double)
  {
    get { return volumetricGrid.range }
    set { volumetricGrid.range = newValue }
  }
  public var data: Data
  {
    get { return volumetricGrid.data }
    set { volumetricGrid.data = newValue }
  }
  public var average: Double
  {
    get { return volumetricGrid.average }
    set { volumetricGrid.average = newValue }
  }
  public var variance: Double
  {
    get { return volumetricGrid.variance }
    set { volumetricGrid.variance = newValue }
  }
  
  public override init()
  {
    super.init()
  }
  
  public init(name: String, dimensions: SIMD3<Int32>, spacing: SIMD3<Double>, cell: SKCell, data: Data, dataType: SKStructure.DataType, sourceKind: Object.ObjectType = .volumetricData)
  {
    super.init()
    self.drawUnitCell = true
    self.displayName = name
    self.cell = cell
    self.volumetricGrid = VolumetricGridComponent.fromRawData(data, dimensions: dimensions, spacing: spacing, dataType: dataType, sourceKind: sourceKind)
    
    let k: Int = VolumetricGridComponent.powerOfTwoCubicGridExponent(for: dimensions)
    self.encompassingPowerOfTwoCubicGridSize = k
    self.adsorptionVolumeStepLength = VolumetricGridComponent.defaultVolumeStepLength(forPowerOfTwoExponent: k)
    self.adsorptionSurfaceIsoValue = self.volumetricGrid.average
    self.adsorptionSurfaceRenderingMethod = .volumeRendering
    self.adsorptionVolumeTransferFunction = .CoolWarmDiverging
    self.drawAdsorptionSurface = true
    self.reComputeBoundingBox()
  }

  public override var unitCell: double3x3 { return self.cell.unitCell }
  public override var cellLengthA: Double?
  {
    get { return self.cell.a }
    set(newValue) { self.cell.a = newValue ?? 0.0 }
  }
  public override var cellLengthB: Double { return self.cell.b }
  public override var cellLengthC: Double { return self.cell.c }
  public override var cellAngleAlpha: Double { return self.cell.alpha }
  public override var cellAngleBeta: Double { return self.cell.beta }
  public override var cellAngleGamma: Double { return self.cell.gamma }
  public override var cellVolume: Double { return self.cell.volume }
  public override var cellPerpendicularWidthsX: Double { return self.cell.perpendicularWidths.x }
  public override var cellPerpendicularWidthsY: Double { return self.cell.perpendicularWidths.y }
  public override var cellPerpendicularWidthsZ: Double { return self.cell.perpendicularWidths.z }
  
  public required init(copy gridVolume: VolumetricData)
  {
    super.init(copy: gridVolume)
    self.volumetricGrid = gridVolume.volumetricGrid.copy()
    self.adsorptionSurfaceAppearance = gridVolume.adsorptionSurfaceAppearance.copy()
  }
  
  public required init(clone gridVolume: VolumetricData)
  {
    super.init(clone: gridVolume)
    self.volumetricGrid = gridVolume.volumetricGrid.copy()
    self.adsorptionSurfaceAppearance = gridVolume.adsorptionSurfaceAppearance.copy()
  }
  
  public required init(from object: Object)
  {
    super.init(from: object)
    if let isosurfaceViewer: VolumetricDataViewer = object.volumetricDataViewer
    {
      self.volumetricGrid = VolumetricGridComponent(copying: isosurfaceViewer)
      self.adsorptionSurfaceAppearance.copySettings(from: isosurfaceViewer)
    }
  }
  
  public convenience init(from object: Object, sourceKind: Object.ObjectType)
  {
    self.init(from: object)
    self.volumetricGrid.sourceKind = sourceKind
  }
  
  public var isImmutable: Bool
  {
    return true
  }
  
  public var gridData: [Float]
  {
    return volumetricGrid.gridData(encompassingPowerOfTwoCubicGridSize: self.encompassingPowerOfTwoCubicGridSize)
  }
  
  public var gridValueAndGradientData: [SIMD4<Float>]
  {
    return volumetricGrid.gridValueAndGradientData(encompassingPowerOfTwoCubicGridSize: self.encompassingPowerOfTwoCubicGridSize)
  }
  
  public override var boundingBox: SKBoundingBox
  {
    return VolumetricGridComponent.cellCornerBoundingBox(for: self.cell)
  }
  
  // MARK: protocol RKRenderUnitCellSource implementation
  // =====================================================================
  
  public override var renderUnitCellSpheres: [RKInPerInstanceAttributesAtoms]
  {
    return StructureRenderBuilder.renderUnitCellSpheres(for: self.cell)
  }
  
  public override var renderUnitCellCylinders: [RKInPerInstanceAttributesBonds]
  {
    return StructureRenderBuilder.renderUnitCellCylinders(for: self.cell)
  }
  
  // MARK: -
  // MARK: Binary Encodable support
  
  public override func binaryEncode(to encoder: BinaryEncoder)
  {
    encodeBaseVolumetricData(to: encoder)
  }
  
  internal func encodeBaseVolumetricData(to encoder: BinaryEncoder)
  {
    encoder.encode(VolumetricData.classVersionNumber)
    
    encoder.encode(self.dimensions)
    encoder.encode(self.spacing)
    encoder.encode(self.range.0)
    encoder.encode(self.range.1)
    encoder.encode(self.data)
    encoder.encode(self.average)
    encoder.encode(self.variance)
    
    encoder.encode(self.drawAdsorptionSurface)
    
    encoder.encode(self.adsorptionSurfaceOpacity)
    encoder.encode(self.adsorptionTransparencyThreshold)
    encoder.encode(self.adsorptionSurfaceIsoValue)
    encoder.encode(self.encompassingPowerOfTwoCubicGridSize)
    
    encoder.encode(self.adsorptionSurfaceProbeMolecule.rawValue)
    encoder.encode(self.adsorptionSurfaceRenderingMethod.rawValue)
    encoder.encode(self.adsorptionVolumeTransferFunction.rawValue)
    encoder.encode(self.adsorptionVolumeStepLength)
    
    encoder.encode(self.adsorptionSurfaceHue)
    encoder.encode(self.adsorptionSurfaceSaturation)
    encoder.encode(self.adsorptionSurfaceValue)
    
    encoder.encode(self.adsorptionSurfaceFrontSideHDR)
    encoder.encode(self.adsorptionSurfaceFrontSideHDRExposure)
    encoder.encode(self.adsorptionSurfaceFrontSideAmbientColor)
    encoder.encode(self.adsorptionSurfaceFrontSideDiffuseColor)
    encoder.encode(self.adsorptionSurfaceFrontSideSpecularColor)
    encoder.encode(self.adsorptionSurfaceFrontSideAmbientIntensity)
    encoder.encode(self.adsorptionSurfaceFrontSideDiffuseIntensity)
    encoder.encode(self.adsorptionSurfaceFrontSideSpecularIntensity)
    encoder.encode(self.adsorptionSurfaceFrontSideShininess)
    
    encoder.encode(self.adsorptionSurfaceBackSideHDR)
    encoder.encode(self.adsorptionSurfaceBackSideHDRExposure)
    encoder.encode(self.adsorptionSurfaceBackSideAmbientColor)
    encoder.encode(self.adsorptionSurfaceBackSideDiffuseColor)
    encoder.encode(self.adsorptionSurfaceBackSideSpecularColor)
    encoder.encode(self.adsorptionSurfaceBackSideAmbientIntensity)
    encoder.encode(self.adsorptionSurfaceBackSideDiffuseIntensity)
    encoder.encode(self.adsorptionSurfaceBackSideSpecularIntensity)
    encoder.encode(self.adsorptionSurfaceBackSideShininess)
    
    encoder.encode(self.adsorptionSurfaceProbeEpsilon)
    encoder.encode(self.adsorptionSurfaceProbeSigma)
    
    encoder.encode(Int(0x6f6b6195))
    
    super.binaryEncode(to: encoder)
  }
  
  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    if readVersionNumber > VolumetricData.classVersionNumber
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    let dimensions: SIMD3<Int32> = try decoder.decode(SIMD3<Int32>.self)
    let spacing: SIMD3<Double> = try decoder.decode(SIMD3<Double>.self)
    let rangeLow: Double = try decoder.decode(Double.self)
    let rangeHigh: Double = try decoder.decode(Double.self)
    let data: Data = try decoder.decode(Data.self)
    var average: Double = 0.0
    var variance: Double = 0.0
    
    let appearance: AdsorptionSurfaceAppearance = AdsorptionSurfaceAppearance(defaultTransferFunction: .CoolWarmDiverging)
    if readVersionNumber >= 2 // introduced in version 2
    {
      average = try decoder.decode(Double.self)
      variance = try decoder.decode(Double.self)
      
      appearance.drawAdsorptionSurface = try decoder.decode(Bool.self)
      
      appearance.adsorptionSurfaceOpacity = try decoder.decode(Double.self)
      appearance.adsorptionTransparencyThreshold = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceIsoValue = try decoder.decode(Double.self)
      appearance.encompassingPowerOfTwoCubicGridSize = try decoder.decode(Int.self)
      
      guard let probeMolecule = Structure.ProbeMolecule(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
      appearance.adsorptionSurfaceProbeMolecule = probeMolecule
      guard let adsorptionSurfaceRenderingMethod = RKEnergySurfaceType(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
      appearance.adsorptionSurfaceRenderingMethod = adsorptionSurfaceRenderingMethod
      guard let adsorptionVolumeTransferFunction = RKPredefinedVolumeRenderingTransferFunction(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
      appearance.adsorptionVolumeTransferFunction = adsorptionVolumeTransferFunction
      appearance.adsorptionVolumeStepLength = try decoder.decode(Double.self)
      
      appearance.adsorptionSurfaceHue = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceSaturation = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceValue = try decoder.decode(Double.self)
      
      appearance.adsorptionSurfaceFrontSideHDR = try decoder.decode(Bool.self)
      appearance.adsorptionSurfaceFrontSideHDRExposure = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceFrontSideAmbientColor = try decoder.decode(NSColor.self)
      appearance.adsorptionSurfaceFrontSideDiffuseColor = try decoder.decode(NSColor.self)
      appearance.adsorptionSurfaceFrontSideSpecularColor = try decoder.decode(NSColor.self)
      appearance.adsorptionSurfaceFrontSideAmbientIntensity = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceFrontSideDiffuseIntensity = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceFrontSideSpecularIntensity = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceFrontSideShininess = try decoder.decode(Double.self)
      
      appearance.adsorptionSurfaceBackSideHDR = try decoder.decode(Bool.self)
      appearance.adsorptionSurfaceBackSideHDRExposure = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceBackSideAmbientColor = try decoder.decode(NSColor.self)
      appearance.adsorptionSurfaceBackSideDiffuseColor = try decoder.decode(NSColor.self)
      appearance.adsorptionSurfaceBackSideSpecularColor = try decoder.decode(NSColor.self)
      appearance.adsorptionSurfaceBackSideAmbientIntensity = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceBackSideDiffuseIntensity = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceBackSideSpecularIntensity = try decoder.decode(Double.self)
      appearance.adsorptionSurfaceBackSideShininess = try decoder.decode(Double.self)
      
      if readVersionNumber >= 3 // introduced in version 3
      {
        appearance.adsorptionSurfaceProbeEpsilon = try decoder.decode(Double.self)
        appearance.adsorptionSurfaceProbeSigma = try decoder.decode(Double.self)
      }
      else if let parameters = appearance.adsorptionSurfaceProbeMolecule.namedParameters
      {
        appearance.adsorptionSurfaceProbeEpsilon = parameters.x
        appearance.adsorptionSurfaceProbeSigma = parameters.y
      }
    }
    self.adsorptionSurfaceAppearance = appearance
    
    self.volumetricGrid = VolumetricGridComponent(dimensions: dimensions,
                                                  spacing: spacing,
                                                  range: (rangeLow, rangeHigh),
                                                  data: data,
                                                  average: average,
                                                  variance: variance)
    
    let magicNumber: Int = try decoder.decode(Int.self)
    if magicNumber != Int(0x6f6b6195)
    {
      throw BinaryDecodableError.invalidMagicNumber
    }
    
    try super.init(fromBinary: decoder)
  }
}
