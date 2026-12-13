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
import simd
import RenderKit

/// Shared adsorption-surface and volume-rendering appearance settings owned by both `Structure`
/// and `VolumetricData` (and forwarded by `EnergyGridComponent` / `VolumetricGridComponent`).
public final class AdsorptionSurfaceAppearance
{
  public var drawAdsorptionSurface: Bool = false
  
  public var adsorptionSurfaceRenderingMethod: RKEnergySurfaceType = .isoSurface
  public var adsorptionVolumeTransferFunction: RKPredefinedVolumeRenderingTransferFunction
  public var adsorptionVolumeStepLength: Double = 0.0005
  
  public var adsorptionSurfaceOpacity: Double = 1.0
  public var adsorptionTransparencyThreshold: Double = 0.0
  public var adsorptionSurfaceIsoValue: Double = 0.0
  public var encompassingPowerOfTwoCubicGridSize: Int = 7
  
  public var adsorptionSurfaceProbeMolecule: Structure.ProbeMolecule = .helium
  public var adsorptionSurfaceProbeEpsilon: Double = 10.9
  public var adsorptionSurfaceProbeSigma: Double = 2.64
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
  
  public init(defaultTransferFunction: RKPredefinedVolumeRenderingTransferFunction = .RASPA_PES)
  {
    self.adsorptionVolumeTransferFunction = defaultTransferFunction
  }
  
  public func copy() -> AdsorptionSurfaceAppearance
  {
    let clone: AdsorptionSurfaceAppearance = AdsorptionSurfaceAppearance(defaultTransferFunction: adsorptionVolumeTransferFunction)
    clone.drawAdsorptionSurface = drawAdsorptionSurface
    clone.adsorptionSurfaceRenderingMethod = adsorptionSurfaceRenderingMethod
    clone.adsorptionVolumeTransferFunction = adsorptionVolumeTransferFunction
    clone.adsorptionVolumeStepLength = adsorptionVolumeStepLength
    clone.adsorptionSurfaceOpacity = adsorptionSurfaceOpacity
    clone.adsorptionTransparencyThreshold = adsorptionTransparencyThreshold
    clone.adsorptionSurfaceIsoValue = adsorptionSurfaceIsoValue
    clone.encompassingPowerOfTwoCubicGridSize = encompassingPowerOfTwoCubicGridSize
    clone.adsorptionSurfaceProbeMolecule = adsorptionSurfaceProbeMolecule
    clone.adsorptionSurfaceProbeEpsilon = adsorptionSurfaceProbeEpsilon
    clone.adsorptionSurfaceProbeSigma = adsorptionSurfaceProbeSigma
    clone.adsorptionSurfaceNumberOfTriangles = adsorptionSurfaceNumberOfTriangles
    clone.adsorptionSurfaceHue = adsorptionSurfaceHue
    clone.adsorptionSurfaceSaturation = adsorptionSurfaceSaturation
    clone.adsorptionSurfaceValue = adsorptionSurfaceValue
    clone.adsorptionSurfaceFrontSideHDR = adsorptionSurfaceFrontSideHDR
    clone.adsorptionSurfaceFrontSideHDRExposure = adsorptionSurfaceFrontSideHDRExposure
    clone.adsorptionSurfaceFrontSideAmbientColor = adsorptionSurfaceFrontSideAmbientColor
    clone.adsorptionSurfaceFrontSideDiffuseColor = adsorptionSurfaceFrontSideDiffuseColor
    clone.adsorptionSurfaceFrontSideSpecularColor = adsorptionSurfaceFrontSideSpecularColor
    clone.adsorptionSurfaceFrontSideDiffuseIntensity = adsorptionSurfaceFrontSideDiffuseIntensity
    clone.adsorptionSurfaceFrontSideAmbientIntensity = adsorptionSurfaceFrontSideAmbientIntensity
    clone.adsorptionSurfaceFrontSideSpecularIntensity = adsorptionSurfaceFrontSideSpecularIntensity
    clone.adsorptionSurfaceFrontSideShininess = adsorptionSurfaceFrontSideShininess
    clone.adsorptionSurfaceBackSideHDR = adsorptionSurfaceBackSideHDR
    clone.adsorptionSurfaceBackSideHDRExposure = adsorptionSurfaceBackSideHDRExposure
    clone.adsorptionSurfaceBackSideAmbientColor = adsorptionSurfaceBackSideAmbientColor
    clone.adsorptionSurfaceBackSideDiffuseColor = adsorptionSurfaceBackSideDiffuseColor
    clone.adsorptionSurfaceBackSideSpecularColor = adsorptionSurfaceBackSideSpecularColor
    clone.adsorptionSurfaceBackSideDiffuseIntensity = adsorptionSurfaceBackSideDiffuseIntensity
    clone.adsorptionSurfaceBackSideAmbientIntensity = adsorptionSurfaceBackSideAmbientIntensity
    clone.adsorptionSurfaceBackSideSpecularIntensity = adsorptionSurfaceBackSideSpecularIntensity
    clone.adsorptionSurfaceBackSideShininess = adsorptionSurfaceBackSideShininess
    return clone
  }
  
  public func copySettings(from viewer: VolumetricDataViewer)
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
}

/// Forwarding mixin for types backed by a shared `AdsorptionSurfaceAppearance`.
public protocol AdsorptionSurfaceAppearanceBacked: AnyObject
{
  var adsorptionSurfaceAppearance: AdsorptionSurfaceAppearance { get }
}

extension AdsorptionSurfaceAppearanceBacked
{
  public var drawAdsorptionSurface: Bool
  {
    get { return adsorptionSurfaceAppearance.drawAdsorptionSurface }
    set { adsorptionSurfaceAppearance.drawAdsorptionSurface = newValue }
  }
  public var adsorptionSurfaceRenderingMethod: RKEnergySurfaceType
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceRenderingMethod }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceRenderingMethod = newValue }
  }
  public var adsorptionVolumeTransferFunction: RKPredefinedVolumeRenderingTransferFunction
  {
    get { return adsorptionSurfaceAppearance.adsorptionVolumeTransferFunction }
    set { adsorptionSurfaceAppearance.adsorptionVolumeTransferFunction = newValue }
  }
  public var adsorptionVolumeStepLength: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionVolumeStepLength }
    set { adsorptionSurfaceAppearance.adsorptionVolumeStepLength = newValue }
  }
  public var adsorptionSurfaceOpacity: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceOpacity }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceOpacity = newValue }
  }
  public var adsorptionTransparencyThreshold: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionTransparencyThreshold }
    set { adsorptionSurfaceAppearance.adsorptionTransparencyThreshold = newValue }
  }
  public var adsorptionSurfaceIsoValue: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceIsoValue }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceIsoValue = newValue }
  }
  public var encompassingPowerOfTwoCubicGridSize: Int
  {
    get { return adsorptionSurfaceAppearance.encompassingPowerOfTwoCubicGridSize }
    set { adsorptionSurfaceAppearance.encompassingPowerOfTwoCubicGridSize = newValue }
  }
  public var adsorptionSurfaceProbeMolecule: Structure.ProbeMolecule
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceProbeMolecule }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceProbeMolecule = newValue }
  }
  public var adsorptionSurfaceProbeEpsilon: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceProbeEpsilon }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceProbeEpsilon = newValue }
  }
  public var adsorptionSurfaceProbeSigma: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceProbeSigma }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceProbeSigma = newValue }
  }
  public var adsorptionSurfaceProbeParameters: SIMD2<Double>
  {
    return SIMD2<Double>(adsorptionSurfaceProbeEpsilon, adsorptionSurfaceProbeSigma)
  }
  public var adsorptionSurfaceNumberOfTriangles: Int
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceNumberOfTriangles }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceNumberOfTriangles = newValue }
  }
  public var adsorptionSurfaceHue: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceHue }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceHue = newValue }
  }
  public var adsorptionSurfaceSaturation: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceSaturation }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceSaturation = newValue }
  }
  public var adsorptionSurfaceValue: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceValue }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceValue = newValue }
  }
  public var adsorptionSurfaceFrontSideHDR: Bool
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideHDR }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideHDR = newValue }
  }
  public var adsorptionSurfaceFrontSideHDRExposure: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideHDRExposure }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideHDRExposure = newValue }
  }
  public var adsorptionSurfaceFrontSideAmbientColor: NSColor
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideAmbientColor }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideAmbientColor = newValue }
  }
  public var adsorptionSurfaceFrontSideDiffuseColor: NSColor
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideDiffuseColor }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideDiffuseColor = newValue }
  }
  public var adsorptionSurfaceFrontSideSpecularColor: NSColor
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideSpecularColor }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideSpecularColor = newValue }
  }
  public var adsorptionSurfaceFrontSideDiffuseIntensity: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideDiffuseIntensity }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideDiffuseIntensity = newValue }
  }
  public var adsorptionSurfaceFrontSideAmbientIntensity: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideAmbientIntensity }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideAmbientIntensity = newValue }
  }
  public var adsorptionSurfaceFrontSideSpecularIntensity: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideSpecularIntensity }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideSpecularIntensity = newValue }
  }
  public var adsorptionSurfaceFrontSideShininess: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideShininess }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceFrontSideShininess = newValue }
  }
  public var adsorptionSurfaceBackSideHDR: Bool
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceBackSideHDR }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceBackSideHDR = newValue }
  }
  public var adsorptionSurfaceBackSideHDRExposure: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceBackSideHDRExposure }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceBackSideHDRExposure = newValue }
  }
  public var adsorptionSurfaceBackSideAmbientColor: NSColor
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceBackSideAmbientColor }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceBackSideAmbientColor = newValue }
  }
  public var adsorptionSurfaceBackSideDiffuseColor: NSColor
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceBackSideDiffuseColor }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceBackSideDiffuseColor = newValue }
  }
  public var adsorptionSurfaceBackSideSpecularColor: NSColor
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceBackSideSpecularColor }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceBackSideSpecularColor = newValue }
  }
  public var adsorptionSurfaceBackSideDiffuseIntensity: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceBackSideDiffuseIntensity }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceBackSideDiffuseIntensity = newValue }
  }
  public var adsorptionSurfaceBackSideAmbientIntensity: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceBackSideAmbientIntensity }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceBackSideAmbientIntensity = newValue }
  }
  public var adsorptionSurfaceBackSideSpecularIntensity: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceBackSideSpecularIntensity }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceBackSideSpecularIntensity = newValue }
  }
  public var adsorptionSurfaceBackSideShininess: Double
  {
    get { return adsorptionSurfaceAppearance.adsorptionSurfaceBackSideShininess }
    set { adsorptionSurfaceAppearance.adsorptionSurfaceBackSideShininess = newValue }
  }
  
  public func applyAdsorptionSurfaceProbeMolecule(_ probe: Structure.ProbeMolecule)
  {
    adsorptionSurfaceProbeMolecule = probe
    if let parameters = probe.namedParameters
    {
      adsorptionSurfaceProbeEpsilon = parameters.x
      adsorptionSurfaceProbeSigma = parameters.y
    }
  }
  
  public func setAdsorptionSurfaceProbeEpsilon(_ value: Double)
  {
    adsorptionSurfaceProbeEpsilon = value
    adsorptionSurfaceProbeMolecule = Structure.ProbeMolecule.matching(SIMD2<Double>(adsorptionSurfaceProbeEpsilon, adsorptionSurfaceProbeSigma))
  }
  
  public func setAdsorptionSurfaceProbeSigma(_ value: Double)
  {
    adsorptionSurfaceProbeSigma = value
    adsorptionSurfaceProbeMolecule = Structure.ProbeMolecule.matching(SIMD2<Double>(adsorptionSurfaceProbeEpsilon, adsorptionSurfaceProbeSigma))
  }
}
