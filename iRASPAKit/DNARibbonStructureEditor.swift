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

public protocol DNARibbonStructureEditor: RibbonAppearanceEditor
{
  var ribbonColorSet: DNARibbonColorSet {get set}
  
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
}

// MARK: - Polymer Ribbon Editor

public enum PolymerRibbonStyle: Int, CaseIterable, Sendable
{
  case tubeAndRings = 0
  case tube = 1
  case tape = 2
  case beadSpring = 3
  case tacticity = 4

  public var displayName: String
  {
    switch self
    {
    case .tubeAndRings: return "Tube & Pendant Rings"
    case .tube: return "Smooth Tube"
    case .tape: return "Flat Ribbon / Tape"
    case .beadSpring: return "Bead-Spring"
    case .tacticity: return "Tacticity (Stereochemistry)"
    }
  }
}

public enum PolymerRibbonColorScheme: Int, CaseIterable, Sendable
{
  case byChain = 0
  case rainbow = 1
  case backboneAndSideGroups = 2
  case byResidue = 3
  case monochrome = 4
  case byTacticity = 5

  public var displayName: String
  {
    switch self
    {
    case .byChain: return "By Chain"
    case .rainbow: return "Rainbow (End → End)"
    case .backboneAndSideGroups: return "Backbone / Side Groups"
    case .byResidue: return "By Monomer / Block"
    case .monochrome: return "Monochrome"
    case .byTacticity: return "By Tacticity (D/L, m/r)"
    }
  }
}

public protocol PolymerRibbonStructureEditor: RibbonAppearanceEditor
{
  var polymerRibbonStyle: PolymerRibbonStyle {get set}
  var polymerColorScheme: PolymerRibbonColorScheme {get set}
}
