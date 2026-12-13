/*************************************************************************************************************
 The MIT License
 
 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.

 PyMOL nucleic-acid cartoon settings (cartoon_nucleic_acid_mode, cCartoon_* cross-sections).
 *************************************************************************************************************/

import Foundation
import SymmetryKit
import MathKit
import RenderKit

public enum NucleicAcidBackboneStyle: Int, Sendable
{
  case oval = 0
  case tube
  case dumbbell
  case rect
}

public enum NucleicAcidTraceMode: Int, Sendable
{
  case phosphateMode4 = 4
  case c3PrimeMode1 = 1
}

public enum NucleicAcidRingMode: Int, Sendable
{
  case off = 0
  case filledPlanes = 1
}

public enum NucleicAcidLadderMode: Int, Sendable
{
  case off = 0
  case rungs = 1
}

public enum NucleicAcidBaseStyle: Int, CaseIterable, Sendable
{
  case slabs = 0
  case ladder = 1
  case filledRingsAndLadder = 2
  case filledRings = 3
  case ringOutlines = 4
  case stubs = 5
  case none = 6

  public var displayName: String
  {
    switch self
    {
    case .slabs: return "Slabs / Bricks"
    case .ladder: return "Ladder (Rungs)"
    case .filledRingsAndLadder: return "Filled Rings & Ladder"
    case .filledRings: return "Filled Rings"
    case .ringOutlines: return "Ring Outlines"
    case .stubs: return "Stubs"
    case .none: return "Backbone Only"
    }
  }

  public var legacyRingMode: NucleicAcidRingMode
  {
    switch self
    {
    case .filledRingsAndLadder, .filledRings, .ringOutlines: return .filledPlanes
    case .slabs, .ladder, .stubs, .none: return .off
    }
  }

  public var legacyLadderMode: NucleicAcidLadderMode
  {
    switch self
    {
    case .ladder, .filledRingsAndLadder, .stubs: return .rungs
    case .slabs, .filledRings, .ringOutlines, .none: return .off
    }
  }

  public static func fromLegacy(ringMode: NucleicAcidRingMode, ladderMode: NucleicAcidLadderMode) -> NucleicAcidBaseStyle
  {
    switch (ringMode, ladderMode)
    {
    case (.filledPlanes, .rungs): return .filledRingsAndLadder
    case (.filledPlanes, .off): return .filledRings
    case (.off, .rungs): return .ladder
    case (.off, .off): return .none
    }
  }
}

public protocol DNARibbonStructureEditor: AnyObject
{
  var drawRibbon: Bool {get set}
  var ribbonMesh: RKRibbonMesh {get}
  var ribbonScaleFactor: Double {get set}
  var ribbonColorSet: DNARibbonColorSet {get set}
  var ribbonRepresentationStyle: ProteinRibbonRepresentationStyle {get set}
  var ribbonSubdivisionsPerSegment: Int {get set}
  var ribbonCrossSectionRingResolution: Int {get set}
  
  var nucleicAcidBackboneStyle: NucleicAcidBackboneStyle {get set}
  var nucleicAcidTraceMode: NucleicAcidTraceMode {get set}
  var nucleicAcidBaseStyle: NucleicAcidBaseStyle {get set}
  var nucleicAcidShow3PrimeArrow: Bool {get set}
  var nucleicAcidRingMode: NucleicAcidRingMode {get set}
  var nucleicAcidLadderMode: NucleicAcidLadderMode {get set}
  var nucleicAcidOvalLength: Double {get set}
  var nucleicAcidOvalWidth: Double {get set}
  var nucleicAcidRingWidth: Double {get set}
  var nucleicAcidLadderRadius: Double {get set}
  
  func rebuildRibbonMesh()
  func rebuildBackbone()
  func rebuildBackboneStructure()
  
  var ribbonHDR: Bool {get set}
  var ribbonHDRExposure: Double {get set}
  var ribbonHue: Double {get set}
  var ribbonSaturation: Double {get set}
  var ribbonValue: Double {get set}
  
  var ribbonAmbientOcclusion: Bool {get set}
  var ribbonAmbientColor: NSColor {get set}
  var ribbonDiffuseColor: NSColor {get set}
  var ribbonSpecularColor: NSColor {get set}
  var ribbonAmbientIntensity: Double {get set}
  var ribbonDiffuseIntensity: Double {get set}
  var ribbonSpecularIntensity: Double {get set}
  var ribbonShininess: Double {get set}
  var ribbonEdgeCueing: RKEdgeCueing {get set}
  
  func applyDefaultRibbonAppearance()
  func applyFancyRibbonAppearance()
  func applyIllustrativeRibbonAppearance()
  func recheckRibbonRepresentationStyle()
}

fileprivate func dnaRibbonFloatEqual(_ left: Double, _ right: Double) -> Bool
{
  return (left - right).magnitude < 1e-3
}

fileprivate func dnaRibbonColorIsWhite(_ color: NSColor) -> Bool
{
  guard let rgb: NSColor = color.usingColorSpace(.sRGB) ?? color.usingColorSpace(.deviceRGB) else {return false}
  return ((rgb.redComponent - 1.0).magnitude < 1e-3) &&
         ((rgb.greenComponent - 1.0).magnitude < 1e-3) &&
         ((rgb.blueComponent - 1.0).magnitude < 1e-3) &&
         ((rgb.alphaComponent - 1.0).magnitude < 1e-3)
}

extension DNARibbonStructureEditor
{
  public var dnaRibbonMeshParameters: ProteinRibbonMeshParameters
  {
    get
    {
      return ProteinRibbonMeshParameters(splineType: .bSpline,
                                       subdivisionsPerSegment: ribbonSubdivisionsPerSegment,
                                       crossSectionRingResolution: ribbonCrossSectionRingResolution,
                                       coilRadiusScale: 0.35,
                                       ribbonWidthClamp: 0.125,
                                       sheetArrowLengthExtent: 1.5,
                                       sheetArrowWingPosition: 1.0,
                                       sheetArrowPeakWidthFactor: 2.5,
                                       normalSmoothingRadius: 4,
                                       nucleicAcidRendering: true,
                                       nucleicAcidBackboneStyle: nucleicAcidBackboneStyle,
                                       nucleicAcidTraceMode: nucleicAcidTraceMode,
                                       nucleicAcidRingMode: nucleicAcidRingMode,
                                       nucleicAcidLadderMode: nucleicAcidLadderMode,
                                       nucleicAcidBaseStyle: nucleicAcidBaseStyle,
                                       nucleicAcidShow3PrimeArrow: nucleicAcidShow3PrimeArrow,
                                       nucleicAcidOvalLength: nucleicAcidOvalLength,
                                       nucleicAcidOvalWidth: nucleicAcidOvalWidth,
                                       nucleicAcidRingWidth: nucleicAcidRingWidth,
                                       nucleicAcidLadderRadius: nucleicAcidLadderRadius)
    }
    set
    {
      ribbonSubdivisionsPerSegment = newValue.subdivisionsPerSegment
      ribbonCrossSectionRingResolution = newValue.crossSectionRingResolution
      nucleicAcidBackboneStyle = newValue.nucleicAcidBackboneStyle
      nucleicAcidTraceMode = newValue.nucleicAcidTraceMode
      nucleicAcidBaseStyle = newValue.nucleicAcidBaseStyle
      nucleicAcidShow3PrimeArrow = newValue.nucleicAcidShow3PrimeArrow
      nucleicAcidOvalLength = newValue.nucleicAcidOvalLength
      nucleicAcidOvalWidth = newValue.nucleicAcidOvalWidth
      nucleicAcidRingWidth = newValue.nucleicAcidRingWidth
      nucleicAcidLadderRadius = newValue.nucleicAcidLadderRadius
    }
  }
  
  public func applyDefaultDnaRibbonAppearance()
  {
    ribbonHDR = true
    ribbonHDRExposure = 1.5
    ribbonHue = 1.0
    ribbonSaturation = 1.0
    ribbonValue = 1.0
    ribbonAmbientOcclusion = false
    ribbonAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    ribbonDiffuseColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    ribbonSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    ribbonAmbientIntensity = 0.2
    ribbonDiffuseIntensity = 1.0
    ribbonSpecularIntensity = 1.0
    ribbonShininess = 6.0
    ribbonEdgeCueing = .off
    ribbonRepresentationStyle = .default
  }
  
  public func applyFancyDnaRibbonAppearanceDefault()
  {
    applyOccludedDnaRibbonAppearance(edgeCueing: .off)
    ribbonRepresentationStyle = .fancy
  }
  
  public func applyIllustrativeDnaRibbonAppearanceDefault()
  {
    applyOccludedDnaRibbonAppearance(edgeCueing: .contoursAndHalos)
    ribbonRepresentationStyle = .illustrative
  }
  
  private func applyOccludedDnaRibbonAppearance(edgeCueing: RKEdgeCueing)
  {
    ribbonHDR = true
    ribbonHDRExposure = 2.5
    ribbonHue = 1.0
    ribbonSaturation = 1.0
    ribbonValue = 1.0
    ribbonAmbientOcclusion = true
    ribbonAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    ribbonDiffuseColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    ribbonSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    ribbonAmbientIntensity = 0.2
    ribbonDiffuseIntensity = 1.0
    ribbonSpecularIntensity = 1.0
    ribbonShininess = 4.0
    ribbonEdgeCueing = edgeCueing
  }
  
  public func applyDefaultRibbonAppearance()
  {
    applyDefaultDnaRibbonAppearance()
  }

  public func applyFancyRibbonAppearance()
  {
    applyFancyDnaRibbonAppearanceDefault()
  }
  
  public func applyIllustrativeRibbonAppearance()
  {
    applyIllustrativeDnaRibbonAppearanceDefault()
  }

  public func applyRibbonRepresentationStyle(_ style: ProteinRibbonRepresentationStyle)
  {
    ribbonRepresentationStyle = style
    switch style
    {
    case .default:
      applyDefaultRibbonAppearance()
    case .fancy:
      applyFancyRibbonAppearance()
    case .illustrative:
      applyIllustrativeRibbonAppearance()
    case .custom:
      break
    }
  }

  public func matchesDefaultRibbonAppearance() -> Bool
  {
    return ribbonHDR == true &&
           dnaRibbonFloatEqual(ribbonHDRExposure, 1.5) &&
           dnaRibbonFloatEqual(ribbonHue, 1.0) &&
           dnaRibbonFloatEqual(ribbonSaturation, 1.0) &&
           dnaRibbonFloatEqual(ribbonValue, 1.0) &&
           ribbonAmbientOcclusion == false &&
           dnaRibbonColorIsWhite(ribbonAmbientColor) &&
           dnaRibbonColorIsWhite(ribbonDiffuseColor) &&
           dnaRibbonColorIsWhite(ribbonSpecularColor) &&
           dnaRibbonFloatEqual(ribbonAmbientIntensity, 0.2) &&
           dnaRibbonFloatEqual(ribbonDiffuseIntensity, 1.0) &&
           dnaRibbonFloatEqual(ribbonSpecularIntensity, 1.0) &&
           dnaRibbonFloatEqual(ribbonShininess, 6.0) &&
           ribbonEdgeCueing == .off
  }

  private func matchesOccludedRibbonMaterial() -> Bool
  {
    return ribbonHDR == true &&
           dnaRibbonFloatEqual(ribbonHDRExposure, 2.5) &&
           dnaRibbonFloatEqual(ribbonHue, 1.0) &&
           dnaRibbonFloatEqual(ribbonSaturation, 1.0) &&
           dnaRibbonFloatEqual(ribbonValue, 1.0) &&
           ribbonAmbientOcclusion == true &&
           dnaRibbonColorIsWhite(ribbonAmbientColor) &&
           dnaRibbonColorIsWhite(ribbonDiffuseColor) &&
           dnaRibbonColorIsWhite(ribbonSpecularColor) &&
           dnaRibbonFloatEqual(ribbonAmbientIntensity, 0.2) &&
           dnaRibbonFloatEqual(ribbonDiffuseIntensity, 1.0) &&
           dnaRibbonFloatEqual(ribbonSpecularIntensity, 1.0) &&
           dnaRibbonFloatEqual(ribbonShininess, 4.0)
  }

  public func recheckRibbonRepresentationStyle()
  {
    if matchesDefaultRibbonAppearance()
    {
      ribbonRepresentationStyle = .default
    }
    else if matchesOccludedRibbonMaterial() && ribbonEdgeCueing == .off
    {
      ribbonRepresentationStyle = .fancy
    }
    else if matchesOccludedRibbonMaterial() && ribbonEdgeCueing == .contoursAndHalos
    {
      ribbonRepresentationStyle = .illustrative
    }
    else
    {
      ribbonRepresentationStyle = .custom
    }
  }
}
