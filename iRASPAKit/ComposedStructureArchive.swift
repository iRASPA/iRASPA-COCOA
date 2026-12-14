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
import BinaryCodable
import RenderKit
import SymmetryKit

/// Permanent component-based binary archive codec (`"iRC2"`) for all `iRASPAObject` payloads.
///
/// Serializes `Structure`, `Primitive`, and `VolumetricData` objects in a single self-describing
/// composed envelope rather than per-subclass ad-hoc binary versions. Has zero dependency on
/// `LegacyStructureArchiveAdapter`.
public enum ComposedStructureArchive
{
  /// Leading sentinel written by `iRASPAObject.binaryEncode(to:)` and recognized by `iRASPAObject.init(fromBinary:)`.
  public static let envelopeMarker: Int = 0x69524332 // "iRC2"
  public static let formatVersion: Int = 1
  
  private enum PayloadCategory: UInt8
  {
    case structure = 0
    case primitive = 1
    case volumetric = 2
    case object = 3
  }
  
  public struct ComponentFlags: OptionSet, Sendable
  {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    
    public static let periodicDomain: ComponentFlags = ComponentFlags(rawValue: 1 << 0)
    public static let proteinRibbon: ComponentFlags = ComponentFlags(rawValue: 1 << 1)
    public static let dnaRibbon: ComponentFlags = ComponentFlags(rawValue: 1 << 2)
    public static let volumetricGrid: ComponentFlags = ComponentFlags(rawValue: 1 << 3)
    public static let polymerRibbon: ComponentFlags = ComponentFlags(rawValue: 1 << 4)
  }
  
  // MARK: - Encoding
  
  /// Encodes any `iRASPAObject` payload (`Structure`, `Primitive`, or `VolumetricData`) in the `"iRC2"` format.
  public static func encode(object: Object, kind: SKStructure.Kind, to encoder: BinaryEncoder)
  {
    encoder.encode(ComposedStructureArchive.envelopeMarker)
    encoder.encode(ComposedStructureArchive.formatVersion)
    encoder.encode(kind.rawValue)
    
    if let structure: Structure = object as? Structure
    {
      encoder.encode(PayloadCategory.structure.rawValue)
      encodeStructurePayload(structure, to: encoder)
    }
    else if let primitive: Primitive = object as? Primitive
    {
      encoder.encode(PayloadCategory.primitive.rawValue)
      encodePrimitivePayload(primitive, to: encoder)
    }
    else if let volumetric: VolumetricData = object as? VolumetricData
    {
      encoder.encode(PayloadCategory.volumetric.rawValue)
      volumetric.encodeBaseVolumetricData(to: encoder)
    }
    else
    {
      encoder.encode(PayloadCategory.object.rawValue)
      encoder.encode(object)
    }
  }
  
  /// Convenience overload for encoding a `Structure` directly.
  public static func encode(_ structure: Structure, kind: SKStructure.Kind, to encoder: BinaryEncoder)
  {
    encode(object: structure, kind: kind, to: encoder)
  }
  
  private static func encodeStructurePayload(_ structure: Structure, to encoder: BinaryEncoder)
  {
    var flags: ComponentFlags = []
    if structure.periodicDomain != nil { flags.insert(.periodicDomain) }
    if structure.proteinRibbon != nil { flags.insert(.proteinRibbon) }
    if structure.dnaRibbon != nil { flags.insert(.dnaRibbon) }
    if structure.volumetricGrid != nil { flags.insert(.volumetricGrid) }
    if structure.polymerRibbon != nil { flags.insert(.polymerRibbon) }
    encoder.encode(flags.rawValue)
    
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      encoder.encode(periodic.spaceGroup.spaceGroupSetting.number)
      encoder.encode(periodic.coordinateRepresentation.rawValue)
      encoder.encode(periodic.periodicFollowsDrawUnitCell)
      encoder.encode(periodic.hasExternalPeriodicBonds)
    }
    
    if let proteinRibbon: ProteinRibbonComponent = structure.proteinRibbon
    {
      proteinRibbon.encode(to: encoder)
    }
    
    if let dnaRibbon: DNARibbonComponent = structure.dnaRibbon
    {
      dnaRibbon.encode(to: encoder)
    }
    
    if let volumetricGrid: VolumetricGridComponent = structure.volumetricGrid
    {
      volumetricGrid.encode(to: encoder)
    }
    
    if let polymerRibbon: PolymerRibbonComponent = structure.polymerRibbon
    {
      polymerRibbon.encode(to: encoder)
    }
    
    structure.encodeBaseStructure(to: encoder)
  }
  
  private static func encodePrimitivePayload(_ primitive: Primitive, to encoder: BinaryEncoder)
  {
    encoder.encode(primitive.primitiveShape.rawValue)
    encoder.encode(primitive.isPeriodicPrimitive)
    primitive.encodeBasePrimitive(to: encoder)
  }
  
  // MARK: - Decoding
  
  /// Decodes a standalone `"iRC2"` composed archive (including its leading `envelopeMarker`).
  public static func decode(from decoder: BinaryDecoder) throws -> (kind: SKStructure.Kind, object: Object)
  {
    let marker: Int = try decoder.decode(Int.self)
    guard marker == ComposedStructureArchive.envelopeMarker else
    {
      throw BinaryDecodableError.invalidMagicNumber
    }
    return try decodePayload(from: decoder)
  }
  
  /// Decodes an `"iRC2"` composed archive after `envelopeMarker` has already been consumed.
  public static func decodePayload(from decoder: BinaryDecoder) throws -> (kind: SKStructure.Kind, object: Object)
  {
    let version: Int = try decoder.decode(Int.self)
    guard version <= ComposedStructureArchive.formatVersion else
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    let kind: SKStructure.Kind = SKStructure.Kind(rawValue: try decoder.decode(Int.self)) ?? .structure
    let rawCategory: UInt8 = try decoder.decode(UInt8.self)
    guard let category: PayloadCategory = PayloadCategory(rawValue: rawCategory) else
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    switch category
    {
    case .structure:
      let structure: Structure = try decodeStructurePayload(kind: kind, from: decoder)
      return (kind: kind, object: structure)
    case .primitive:
      let primitive: Primitive = try decodePrimitivePayload(kind: kind, from: decoder)
      return (kind: kind, object: primitive)
    case .volumetric:
      let volumetric: Object = try decodeVolumetricPayload(kind: kind, from: decoder)
      return (kind: kind, object: volumetric)
    case .object:
      let plainObject: Object = try Object(fromBinary: decoder)
      return (kind: kind, object: plainObject)
    }
  }
  
  private static func decodeStructurePayload(kind: SKStructure.Kind, from decoder: BinaryDecoder) throws -> Structure
  {
    let flags: ComponentFlags = ComponentFlags(rawValue: try decoder.decode(UInt32.self))
    
    var periodicDomain: PeriodicDomain? = nil
    if flags.contains(.periodicDomain)
    {
      let hallNumber: Int = try decoder.decode(Int.self)
      let coordRep: CoordinateRepresentation = CoordinateRepresentation(rawValue: try decoder.decode(Int.self)) ?? .fractional
      let followsDrawUnitCell: Bool = try decoder.decode(Bool.self)
      let hasExternalBonds: Bool = try decoder.decode(Bool.self)
      periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: hallNumber),
                                      coordinateRepresentation: coordRep,
                                      periodicFollowsDrawUnitCell: followsDrawUnitCell,
                                      hasExternalPeriodicBonds: hasExternalBonds)
    }
    
    var proteinRibbon: ProteinRibbonComponent? = nil
    if flags.contains(.proteinRibbon)
    {
      proteinRibbon = try ProteinRibbonComponent.decode(from: decoder)
    }
    
    var dnaRibbon: DNARibbonComponent? = nil
    if flags.contains(.dnaRibbon)
    {
      dnaRibbon = try DNARibbonComponent.decode(from: decoder)
    }
    
    var volumetricGrid: VolumetricGridComponent? = nil
    if flags.contains(.volumetricGrid)
    {
      volumetricGrid = try VolumetricGridComponent.decode(from: decoder)
    }
    
    var polymerRibbon: PolymerRibbonComponent? = nil
    if flags.contains(.polymerRibbon)
    {
      polymerRibbon = try PolymerRibbonComponent.decode(from: decoder)
    }
    
    let base: Structure = try Structure(fromBinary: decoder, deferFinalization: true)
    return hydrateStructure(for: kind,
                            fromBase: base,
                            periodicDomain: periodicDomain,
                            proteinRibbon: proteinRibbon,
                            dnaRibbon: dnaRibbon,
                            volumetricGrid: volumetricGrid,
                            polymerRibbon: polymerRibbon)
  }
  
  private static func decodePrimitivePayload(kind: SKStructure.Kind, from decoder: BinaryDecoder) throws -> Primitive
  {
    let shape: PrimitiveShape = PrimitiveShape(rawValue: try decoder.decode(Int.self)) ?? .ellipsoid
    let isPeriodic: Bool = try decoder.decode(Bool.self)
    let base: Primitive = try Primitive(fromBinary: decoder)
    base.primitiveShape = shape
    base.isPeriodicPrimitive = isPeriodic
    return hydratePrimitive(for: kind, fromBase: base)
  }
  
  private static func decodeVolumetricPayload(kind: SKStructure.Kind, from decoder: BinaryDecoder) throws -> Object
  {
    let base: VolumetricData = try VolumetricData(fromBinary: decoder)
    return hydrateVolumetricData(for: kind, fromBase: base)
  }
  
  // MARK: - Composed Hydration Helpers
  
  internal static func hydrateStructure(for kind: SKStructure.Kind,
                                                  fromBase base: Structure,
                                                  periodicDomain: PeriodicDomain?,
                                                  proteinRibbon: ProteinRibbonComponent?,
                                                  dnaRibbon: DNARibbonComponent?,
                                                  volumetricGrid: VolumetricGridComponent? = nil,
                                                  polymerRibbon: PolymerRibbonComponent? = nil) -> Structure
  {
    base.periodicDomain = periodicDomain
    base.proteinRibbon = proteinRibbon
    base.dnaRibbon = dnaRibbon
    base.volumetricGrid = volumetricGrid
    base.polymerRibbon = polymerRibbon
    base.isMolecule = (kind == .molecule)
    
    switch kind
    {
    case .crystal:
      if base.periodicDomain == nil
      {
        base.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                             coordinateRepresentation: .fractional,
                                             periodicFollowsDrawUnitCell: false,
                                             hasExternalPeriodicBonds: true)
      }
    case .molecularCrystal:
      if base.periodicDomain == nil
      {
        base.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                             coordinateRepresentation: .cartesian,
                                             periodicFollowsDrawUnitCell: true,
                                             hasExternalPeriodicBonds: false)
      }
    case .protein:
      if base.proteinRibbon == nil { base.proteinRibbon = ProteinRibbonComponent() }
      base.finalizeBinaryDecode(versionNumber: base.decodedArchiveVersionNumber)
      base.deferBackboneAndRibbonMeshBuild()
      return base
    case .proteinCrystal:
      if base.periodicDomain == nil
      {
        base.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                             coordinateRepresentation: .cartesian,
                                             periodicFollowsDrawUnitCell: true,
                                             hasExternalPeriodicBonds: false)
      }
      if base.proteinRibbon == nil { base.proteinRibbon = ProteinRibbonComponent() }
      base.finalizeBinaryDecode(versionNumber: base.decodedArchiveVersionNumber)
      base.deferBackboneAndRibbonMeshBuild()
      return base
    case .dna:
      if base.dnaRibbon == nil { base.dnaRibbon = DNARibbonComponent() }
      base.finalizeBinaryDecode(versionNumber: base.decodedArchiveVersionNumber)
      _ = DNAAtomTreeBuilder.applyHierarchyIfNeeded(to: base.atomTreeController)
      base.deferBackboneAndRibbonMeshBuild()
      return base
    case .dnaCrystal:
      if base.periodicDomain == nil
      {
        base.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                             coordinateRepresentation: .cartesian,
                                             periodicFollowsDrawUnitCell: true,
                                             hasExternalPeriodicBonds: false)
      }
      if base.dnaRibbon == nil { base.dnaRibbon = DNARibbonComponent() }
      base.finalizeBinaryDecode(versionNumber: base.decodedArchiveVersionNumber)
      _ = DNAAtomTreeBuilder.applyHierarchyIfNeeded(to: base.atomTreeController)
      base.deferBackboneAndRibbonMeshBuild()
      return base
    case .VASPDensityVolume:
      if base.periodicDomain == nil
      {
        base.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                             coordinateRepresentation: .fractional,
                                             periodicFollowsDrawUnitCell: false,
                                             hasExternalPeriodicBonds: true)
      }
      let grid: VolumetricGridComponent = base.volumetricGrid ?? VolumetricGridComponent()
      grid.sourceKind = .VASPVolumetricData
      base.volumetricGrid = grid
    case .GaussianCubeVolume:
      if base.periodicDomain == nil
      {
        base.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 1),
                                             coordinateRepresentation: .fractional,
                                             periodicFollowsDrawUnitCell: false,
                                             hasExternalPeriodicBonds: true)
      }
      let grid: VolumetricGridComponent = base.volumetricGrid ?? VolumetricGridComponent()
      grid.sourceKind = .GaussianCubeVolumetricData
      base.volumetricGrid = grid
    default:
      break
    }
    
    base.finalizeBinaryDecode(versionNumber: base.decodedArchiveVersionNumber)
    if base.polymerRibbon != nil
    {
      let isPeriodic: Bool = base.periodicDomain != nil
      let isFractional: Bool = base.periodicDomain?.isFractional ?? false
      _ = PolymerAtomTreeBuilder.applyHierarchyIfNeeded(to: base.atomTreeController,
                                                        cell: base.cell,
                                                        isPeriodic: isPeriodic,
                                                        isFractional: isFractional)
      base.deferBackboneAndRibbonMeshBuild()
    }
    return base
  }
  
  internal static func hydrateVolumetricData(for kind: SKStructure.Kind, fromBase base: VolumetricData) -> VolumetricData
  {
    switch kind
    {
    case .RASPADensityVolume:
      base.volumetricGrid.sourceKind = .RASPAVolumetricData
    case .VTKDensityVolume:
      base.volumetricGrid.sourceKind = .VTKVolumetricData
    default:
      base.volumetricGrid.sourceKind = .volumetricData
    }
    return base
  }
  
  internal static func hydratePrimitive(for kind: SKStructure.Kind, fromBase base: Primitive) -> Primitive
  {
    switch kind
    {
    case .ellipsoidPrimitive:
      base.primitiveShape = .ellipsoid
      base.isPeriodicPrimitive = false
    case .cylinderPrimitive:
      base.primitiveShape = .cylinder
      base.isPeriodicPrimitive = false
    case .polygonalPrismPrimitive:
      base.primitiveShape = .polygonalPrism
      base.isPeriodicPrimitive = false
    case .crystalEllipsoidPrimitive:
      base.primitiveShape = .ellipsoid
      base.isPeriodicPrimitive = true
    case .crystalCylinderPrimitive:
      base.primitiveShape = .cylinder
      base.isPeriodicPrimitive = true
    case .crystalPolygonalPrismPrimitive:
      base.primitiveShape = .polygonalPrism
      base.isPeriodicPrimitive = true
    default:
      break
    }
    return base
  }
}
