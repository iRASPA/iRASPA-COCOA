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


public class VolumetricData: Object, VolumetricDataViewer, RKRenderVolumetricDataSource, RKRenderUnitCellSource, UnitCellEditor, Cloning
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
  
  public var drawAdsorptionSurface: Bool = false
  
  public var adsorptionSurfaceRenderingMethod: RKEnergySurfaceType = RKEnergySurfaceType.isoSurface
  public var adsorptionVolumeTransferFunction: RKPredefinedVolumeRenderingTransferFunction = RKPredefinedVolumeRenderingTransferFunction.CoolWarmDiverging
  public var adsorptionVolumeStepLength: Double = 0.0005
  
  public var adsorptionSurfaceOpacity: Double = 1.0
  public var adsorptionTransparencyThreshold: Double = 0.0
  public var adsorptionSurfaceIsoValue: Double = 0.0
  public var encompassingPowerOfTwoCubicGridSize: Int = 7
  
  public var adsorptionSurfaceProbeMolecule: Structure.ProbeMolecule = .helium
  public var adsorptionSurfaceProbeEpsilon: Double = 10.9
  public var adsorptionSurfaceProbeSigma: Double = 2.64
  public var adsorptionSurfaceProbeParameters: SIMD2<Double>
  {
    return SIMD2<Double>(adsorptionSurfaceProbeEpsilon, adsorptionSurfaceProbeSigma)
  }
  public var adsorptionSurfaceNumberOfTriangles: Int = 0
  
  public var adsorptionSurfaceHue: Double = 1.0
  public var adsorptionSurfaceSaturation: Double = 1.0
  public var adsorptionSurfaceValue: Double = 1.0
  
  public var adsorptionSurfaceFrontSideHDR: Bool = true
  public var adsorptionSurfaceFrontSideHDRExposure: Double = 2.0
  public var adsorptionSurfaceFrontSideAmbientColor: NSColor = NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
  public var adsorptionSurfaceFrontSideDiffuseColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var adsorptionSurfaceFrontSideSpecularColor: NSColor = NSColor(red: 0.92, green: 0.92, blue: 0.92, alpha: 1.0)
  public var adsorptionSurfaceFrontSideDiffuseIntensity: Double = 1.0
  public var adsorptionSurfaceFrontSideAmbientIntensity: Double = 0.0
  public var adsorptionSurfaceFrontSideSpecularIntensity: Double = 0.5
  public var adsorptionSurfaceFrontSideShininess: Double = 4.0
  
  public var adsorptionSurfaceBackSideHDR: Bool = true
  public var adsorptionSurfaceBackSideHDRExposure: Double = 2.0
  public var adsorptionSurfaceBackSideAmbientColor: NSColor = NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
  public var adsorptionSurfaceBackSideDiffuseColor: NSColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
  public var adsorptionSurfaceBackSideSpecularColor: NSColor = NSColor(red: 0.92, green: 0.92, blue: 0.92, alpha: 1.0)
  public var adsorptionSurfaceBackSideDiffuseIntensity: Double = 1.0
  public var adsorptionSurfaceBackSideAmbientIntensity: Double = 0.0
  public var adsorptionSurfaceBackSideSpecularIntensity: Double = 0.5
  public var adsorptionSurfaceBackSideShininess: Double = 4.0
  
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
  }
  
  public required init(copy gridVolume: VolumetricData)
  {
    super.init(copy: gridVolume)
    self.volumetricGrid = gridVolume.volumetricGrid.copy()
    copyVolumetricAppearance(from: gridVolume)
    self.adsorptionSurfaceNumberOfTriangles = gridVolume.adsorptionSurfaceNumberOfTriangles
  }
  
  public required init(clone gridVolume: VolumetricData)
  {
    super.init(clone: gridVolume)
    self.volumetricGrid = gridVolume.volumetricGrid.copy()
    copyVolumetricAppearance(from: gridVolume)
    self.adsorptionSurfaceNumberOfTriangles = gridVolume.adsorptionSurfaceNumberOfTriangles
  }
  
  public required init(from object: Object)
  {
    super.init(from: object)
    if let isosurfaceViewer: VolumetricDataViewer = object.volumetricDataViewer
    {
      self.volumetricGrid = VolumetricGridComponent(copying: isosurfaceViewer)
      copyVolumetricAppearance(from: isosurfaceViewer)
    }
  }
  
  public convenience init(from object: Object, sourceKind: Object.ObjectType)
  {
    self.init(from: object)
    self.volumetricGrid.sourceKind = sourceKind
  }
  
  private func copyVolumetricAppearance(from viewer: VolumetricDataViewer)
  {
    self.drawAdsorptionSurface = viewer.drawAdsorptionSurface
    self.encompassingPowerOfTwoCubicGridSize = viewer.encompassingPowerOfTwoCubicGridSize
    
    self.adsorptionSurfaceOpacity = viewer.adsorptionSurfaceOpacity
    self.adsorptionTransparencyThreshold = viewer.adsorptionTransparencyThreshold
    self.adsorptionSurfaceIsoValue = viewer.adsorptionSurfaceIsoValue
    self.adsorptionSurfaceProbeMolecule = viewer.adsorptionSurfaceProbeMolecule
    self.adsorptionSurfaceProbeEpsilon = viewer.adsorptionSurfaceProbeEpsilon
    self.adsorptionSurfaceProbeSigma = viewer.adsorptionSurfaceProbeSigma
    
    self.adsorptionSurfaceRenderingMethod = viewer.adsorptionSurfaceRenderingMethod
    self.adsorptionVolumeTransferFunction = viewer.adsorptionVolumeTransferFunction
    self.adsorptionVolumeStepLength = viewer.adsorptionVolumeStepLength
    
    self.adsorptionSurfaceHue = viewer.adsorptionSurfaceHue
    self.adsorptionSurfaceSaturation = viewer.adsorptionSurfaceSaturation
    self.adsorptionSurfaceValue = viewer.adsorptionSurfaceValue
    
    self.adsorptionSurfaceFrontSideHDR = viewer.adsorptionSurfaceFrontSideHDR
    self.adsorptionSurfaceFrontSideHDRExposure = viewer.adsorptionSurfaceFrontSideHDRExposure
    self.adsorptionSurfaceFrontSideAmbientIntensity = viewer.adsorptionSurfaceFrontSideAmbientIntensity
    self.adsorptionSurfaceFrontSideDiffuseIntensity = viewer.adsorptionSurfaceFrontSideDiffuseIntensity
    self.adsorptionSurfaceFrontSideSpecularIntensity = viewer.adsorptionSurfaceFrontSideSpecularIntensity
    self.adsorptionSurfaceFrontSideShininess = viewer.adsorptionSurfaceFrontSideShininess
    self.adsorptionSurfaceFrontSideAmbientColor = viewer.adsorptionSurfaceFrontSideAmbientColor
    self.adsorptionSurfaceFrontSideDiffuseColor = viewer.adsorptionSurfaceFrontSideDiffuseColor
    self.adsorptionSurfaceFrontSideSpecularColor = viewer.adsorptionSurfaceFrontSideSpecularColor
    
    self.adsorptionSurfaceBackSideHDR = viewer.adsorptionSurfaceBackSideHDR
    self.adsorptionSurfaceBackSideHDRExposure = viewer.adsorptionSurfaceBackSideHDRExposure
    self.adsorptionSurfaceBackSideAmbientIntensity = viewer.adsorptionSurfaceBackSideAmbientIntensity
    self.adsorptionSurfaceBackSideDiffuseIntensity = viewer.adsorptionSurfaceBackSideDiffuseIntensity
    self.adsorptionSurfaceBackSideSpecularIntensity = viewer.adsorptionSurfaceBackSideSpecularIntensity
    self.adsorptionSurfaceBackSideShininess = viewer.adsorptionSurfaceBackSideShininess
    self.adsorptionSurfaceBackSideAmbientColor = viewer.adsorptionSurfaceBackSideAmbientColor
    self.adsorptionSurfaceBackSideDiffuseColor = viewer.adsorptionSurfaceBackSideDiffuseColor
    self.adsorptionSurfaceBackSideSpecularColor = viewer.adsorptionSurfaceBackSideSpecularColor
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
    
    if readVersionNumber >= 2 // introduced in version 2
    {
      average = try decoder.decode(Double.self)
      variance = try decoder.decode(Double.self)
      
      self.drawAdsorptionSurface = try decoder.decode(Bool.self)
      
      self.adsorptionSurfaceOpacity = try decoder.decode(Double.self)
      self.adsorptionTransparencyThreshold = try decoder.decode(Double.self)
      self.adsorptionSurfaceIsoValue = try decoder.decode(Double.self)
      self.encompassingPowerOfTwoCubicGridSize = try decoder.decode(Int.self)
      
      guard let probeMolecule = Structure.ProbeMolecule(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
      self.adsorptionSurfaceProbeMolecule = probeMolecule
      guard let adsorptionSurfaceRenderingMethod = RKEnergySurfaceType(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
      self.adsorptionSurfaceRenderingMethod = adsorptionSurfaceRenderingMethod
      guard let adsorptionVolumeTransferFunction = RKPredefinedVolumeRenderingTransferFunction(rawValue: try decoder.decode(Int.self)) else { throw BinaryCodableError.invalidArchiveData }
      self.adsorptionVolumeTransferFunction = adsorptionVolumeTransferFunction
      self.adsorptionVolumeStepLength = try decoder.decode(Double.self)
      
      self.adsorptionSurfaceHue = try decoder.decode(Double.self)
      self.adsorptionSurfaceSaturation = try decoder.decode(Double.self)
      self.adsorptionSurfaceValue = try decoder.decode(Double.self)
      
      self.adsorptionSurfaceFrontSideHDR = try decoder.decode(Bool.self)
      self.adsorptionSurfaceFrontSideHDRExposure = try decoder.decode(Double.self)
      self.adsorptionSurfaceFrontSideAmbientColor = try decoder.decode(NSColor.self)
      self.adsorptionSurfaceFrontSideDiffuseColor = try decoder.decode(NSColor.self)
      self.adsorptionSurfaceFrontSideSpecularColor = try decoder.decode(NSColor.self)
      self.adsorptionSurfaceFrontSideAmbientIntensity = try decoder.decode(Double.self)
      self.adsorptionSurfaceFrontSideDiffuseIntensity = try decoder.decode(Double.self)
      self.adsorptionSurfaceFrontSideSpecularIntensity = try decoder.decode(Double.self)
      self.adsorptionSurfaceFrontSideShininess = try decoder.decode(Double.self)
      
      self.adsorptionSurfaceBackSideHDR = try decoder.decode(Bool.self)
      self.adsorptionSurfaceBackSideHDRExposure = try decoder.decode(Double.self)
      self.adsorptionSurfaceBackSideAmbientColor = try decoder.decode(NSColor.self)
      self.adsorptionSurfaceBackSideDiffuseColor = try decoder.decode(NSColor.self)
      self.adsorptionSurfaceBackSideSpecularColor = try decoder.decode(NSColor.self)
      self.adsorptionSurfaceBackSideAmbientIntensity = try decoder.decode(Double.self)
      self.adsorptionSurfaceBackSideDiffuseIntensity = try decoder.decode(Double.self)
      self.adsorptionSurfaceBackSideSpecularIntensity = try decoder.decode(Double.self)
      self.adsorptionSurfaceBackSideShininess = try decoder.decode(Double.self)
      
      if readVersionNumber >= 3 // introduced in version 3
      {
        self.adsorptionSurfaceProbeEpsilon = try decoder.decode(Double.self)
        self.adsorptionSurfaceProbeSigma = try decoder.decode(Double.self)
      }
      else if let parameters = adsorptionSurfaceProbeMolecule.namedParameters
      {
        self.adsorptionSurfaceProbeEpsilon = parameters.x
        self.adsorptionSurfaceProbeSigma = parameters.y
      }
    }
    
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
