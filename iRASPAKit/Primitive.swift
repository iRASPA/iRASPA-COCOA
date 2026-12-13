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

/// Component-owned `UnitCellEditor` conformance for periodic `Primitive` instances so `Primitive`
/// itself never statically conforms to `UnitCellEditor` (preventing accidental `as?` casts on
/// non-periodic primitives).
public final class PrimitiveUnitCellComponent: UnitCellEditor
{
  public weak var owner: Primitive? = nil
  
  public init(owner: Primitive? = nil)
  {
    self.owner = owner
  }
  
  public var drawUnitCell: Bool
  {
    get { return owner?.drawUnitCell ?? false }
    set { owner?.drawUnitCell = newValue }
  }
  
  public var unitCellScaleFactor: Double
  {
    get { return owner?.unitCellScaleFactor ?? 1.0 }
    set { owner?.unitCellScaleFactor = newValue }
  }
  
  public var unitCellDiffuseColor: NSColor
  {
    get { return owner?.unitCellDiffuseColor ?? NSColor.white }
    set { owner?.unitCellDiffuseColor = newValue }
  }
  
  public var unitCellDiffuseIntensity: Double
  {
    get { return owner?.unitCellDiffuseIntensity ?? 1.0 }
    set { owner?.unitCellDiffuseIntensity = newValue }
  }
}

public class Primitive: Object, AtomEditor, PrimitiveEditor, RKRenderUnitCellSource, RKRenderEllipsoidObjectsSource, RKRenderCylinderObjectsSource, RKRenderPolygonalPrismObjectsSource, RKRenderCrystalEllipsoidObjectsSource, RKRenderCrystalCylinderObjectsSource, RKRenderCrystalPolygonalPrismObjectsSource, Cloning
{
  private static var classVersionNumber: Int = 2
  
  public var primitiveShape: PrimitiveShape = .ellipsoid
  public var isPeriodicPrimitive: Bool = false
  private lazy var unitCellComponent: PrimitiveUnitCellComponent = PrimitiveUnitCellComponent(owner: self)
  
  public override var materialType: Object.ObjectType
  {
    switch (isPeriodicPrimitive, primitiveShape)
    {
    case (false, .ellipsoid):
      return .ellipsoidPrimitive
    case (false, .cylinder):
      return .cylinderPrimitive
    case (false, .polygonalPrism):
      return .polygonalPrismPrimitive
    case (true, .ellipsoid):
      return .crystalEllipsoidPrimitive
    case (true, .cylinder):
      return .crystalCylinderPrimitive
    case (true, .polygonalPrism):
      return .crystalPolygonalPrismPrimitive
    }
  }
  
  // MARK: - Dynamic Composition Capability Views
  
  public override var unitCellViewer: UnitCellViewer? { return isPeriodicPrimitive ? unitCellComponent : nil }
  public override var unitCellEditor: UnitCellEditor? { return isPeriodicPrimitive ? unitCellComponent : nil }
  public override var rkUnitCellSource: RKRenderUnitCellSource? { return isPeriodicPrimitive ? self : nil }
  
  public override var rkEllipsoidObjectsSource: RKRenderEllipsoidObjectsSource?
  {
    return (!isPeriodicPrimitive && primitiveShape == .ellipsoid) ? self : nil
  }
  public override var rkCylinderObjectsSource: RKRenderCylinderObjectsSource?
  {
    return (!isPeriodicPrimitive && primitiveShape == .cylinder) ? self : nil
  }
  public override var rkPolygonalPrismObjectsSource: RKRenderPolygonalPrismObjectsSource?
  {
    return (!isPeriodicPrimitive && primitiveShape == .polygonalPrism) ? self : nil
  }
  public override var rkCrystalEllipsoidObjectsSource: RKRenderCrystalEllipsoidObjectsSource?
  {
    return (isPeriodicPrimitive && primitiveShape == .ellipsoid) ? self : nil
  }
  public override var rkCrystalCylinderObjectsSource: RKRenderCrystalCylinderObjectsSource?
  {
    return (isPeriodicPrimitive && primitiveShape == .cylinder) ? self : nil
  }
  public override var rkCrystalPolygonalPrismObjectsSource: RKRenderCrystalPolygonalPrismObjectsSource?
  {
    return (isPeriodicPrimitive && primitiveShape == .polygonalPrism) ? self : nil
  }
  
  // MARK: - Shape Render Source Forwarding
  
  public var renderEllipsoidObjects: [RKInPerInstanceAttributesAtoms] { return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: false) }
  public var renderSelectedEllipsoidObjects: [RKInPerInstanceAttributesAtoms] { return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: true) }
  public var renderCylinderObjects: [RKInPerInstanceAttributesAtoms] { return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: false) }
  public var renderSelectedCylinderObjects: [RKInPerInstanceAttributesAtoms] { return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: true) }
  public var renderPolygonalPrismObjects: [RKInPerInstanceAttributesAtoms] { return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: false) }
  public var renderSelectedPolygonalPrismObjects: [RKInPerInstanceAttributesAtoms] { return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: true) }
  public var renderCrystalEllipsoidObjects: [RKInPerInstanceAttributesAtoms] { return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: false) }
  public var renderSelectedCrystalEllipsoidObjects: [RKInPerInstanceAttributesAtoms] { return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: true) }
  public var renderCrystalCylinderObjects: [RKInPerInstanceAttributesAtoms] { return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: false) }
  public var renderSelectedCrystalCylinderObjects: [RKInPerInstanceAttributesAtoms] { return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: true) }
  public var renderCrystalPolygonalPrismObjects: [RKInPerInstanceAttributesAtoms] { return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: false) }
  public var renderSelectedCrystalPolygonalPrismObjects: [RKInPerInstanceAttributesAtoms] { return PrimitiveRenderBuilder.renderObjects(for: self, selectedOnly: true) }
  
  public func readySelectedAtomsForCopyAndPaste() -> [SKAtomTreeNode] {
    return []
  }
  
  public func expandSymmetry(asymmetricAtom: SKAsymmetricAtom) {
    PrimitiveRenderBuilder.expandSymmetry(asymmetricAtom: asymmetricAtom)
  }
  
  public override var periodic: Bool
  {
    get { return isPeriodicPrimitive ? true : super.periodic }
    set(newValue) { super.periodic = newValue }
  }
  
  public override var unitCell: double3x3 { return PrimitiveRenderBuilder.effectiveCell(for: self).unitCell }
  public override var cellLengthA: Double?
  {
    get { return PrimitiveRenderBuilder.effectiveCell(for: self).a }
    set(newValue) { self.cell.a = newValue ?? 20.0 }
  }
  public override var cellLengthB: Double { return PrimitiveRenderBuilder.effectiveCell(for: self).b }
  public override var cellLengthC: Double { return PrimitiveRenderBuilder.effectiveCell(for: self).c }
  public override var cellAngleAlpha: Double { return PrimitiveRenderBuilder.effectiveCell(for: self).alpha }
  public override var cellAngleBeta: Double { return PrimitiveRenderBuilder.effectiveCell(for: self).beta }
  public override var cellAngleGamma: Double { return PrimitiveRenderBuilder.effectiveCell(for: self).gamma }
  public override var cellVolume: Double { return PrimitiveRenderBuilder.effectiveCell(for: self).volume }
  public override var cellPerpendicularWidthsX: Double { return PrimitiveRenderBuilder.effectiveCell(for: self).perpendicularWidths.x }
  public override var cellPerpendicularWidthsY: Double { return PrimitiveRenderBuilder.effectiveCell(for: self).perpendicularWidths.y }
  public override var cellPerpendicularWidthsZ: Double { return PrimitiveRenderBuilder.effectiveCell(for: self).perpendicularWidths.z }
  
  public override var boundingBox: SKBoundingBox
  {
    return PrimitiveRenderBuilder.boundingBox(for: self)
  }
  
  public override var renderUnitCellSpheres: [RKInPerInstanceAttributesAtoms]
  {
    guard isPeriodicPrimitive else { return super.renderUnitCellSpheres }
    return StructureRenderBuilder.renderUnitCellSpheres(for: self.cell)
  }
  
  public override var renderUnitCellCylinders: [RKInPerInstanceAttributesBonds]
  {
    guard isPeriodicPrimitive else { return super.renderUnitCellCylinders }
    return StructureRenderBuilder.renderUnitCellCylinders(for: self.cell)
  }
  
  public override func absoluteCartesianModelPosition(for position: SIMD3<Double>, replicaPosition: SIMD3<Int32>) -> SIMD3<Double>
  {
    return PrimitiveRenderBuilder.absoluteCartesianModelPosition(for: self, position: position, replicaPosition: replicaPosition)
  }
  
  public override func absoluteCartesianScenePosition(for position: SIMD3<Double>, replicaPosition: SIMD3<Int32>) -> SIMD3<Double>
  {
    return PrimitiveRenderBuilder.absoluteCartesianScenePosition(for: self, position: position, replicaPosition: replicaPosition)
  }
  
  public var atomColorSchemeIdentifier: String
  {
    return "Default"
  }
  
  public var atomForceFieldIdentifier: String
  {
    return "Default"
  }
  
  public var isFractional: Bool = true
  
  public required init(from object: Object)
  {
    super.init(from: object)
    
    if let atomViewer: AtomViewer = object as? AtomViewer
    {
      atomViewer.atomTreeController.tag()
      let binaryAtomEncoder: BinaryEncoder = BinaryEncoder()
      binaryAtomEncoder.encode(atomViewer.atomTreeController)
      let atomData: Data = Data(binaryAtomEncoder.data)
      
      do
      {
        self.atomTreeController = try BinaryDecoder(data: [UInt8](atomData)).decode(SKAtomTreeController.self)
        self.atomTreeController.tag()
      }
      catch
      {
        debugPrint("Error")
      }
    }
    
    if let atomAppearanceViewer: AtomStructureEditor = object as? AtomStructureEditor
    {
      self.drawAtoms = atomAppearanceViewer.drawAtoms
      self.atomSelectionStyle = atomAppearanceViewer.atomSelectionStyle
      self.atomSelectionIntensity = atomAppearanceViewer.atomSelectionIntensity
      self.atomSelectionScaling = atomAppearanceViewer.atomSelectionScaling
    }
    
    if let primitiveViewer: PrimitiveEditor = object as? PrimitiveEditor
    {
      self.primitiveTransformationMatrix = primitiveViewer.primitiveTransformationMatrix
      self.primitiveOrientation = primitiveViewer.primitiveOrientation
      self.primitiveRotationDelta = primitiveViewer.primitiveRotationDelta
      
      self.primitiveOpacity = primitiveViewer.primitiveOpacity
      self.primitiveIsCapped = primitiveViewer.primitiveIsCapped
      self.primitiveIsFractional = primitiveViewer.primitiveIsFractional
      self.primitiveNumberOfSides = primitiveViewer.primitiveNumberOfSides
      self.primitiveThickness = primitiveViewer.primitiveThickness
      
      self.primitiveHue = primitiveViewer.primitiveHue
      self.primitiveSaturation = primitiveViewer.primitiveSaturation
      self.primitiveValue = primitiveViewer.primitiveValue
      
      self.primitiveSelectionStyle = primitiveViewer.primitiveSelectionStyle
      self.primitiveSelectionScaling = primitiveViewer.primitiveSelectionScaling
      self.primitiveSelectionStripesDensity = primitiveViewer.primitiveSelectionStripesDensity
      self.primitiveSelectionStripesFrequency = primitiveViewer.primitiveSelectionStripesFrequency
      self.primitiveSelectionWorleyNoise3DFrequency = primitiveViewer.primitiveSelectionWorleyNoise3DFrequency
      self.primitiveSelectionWorleyNoise3DJitter = primitiveViewer.primitiveSelectionWorleyNoise3DJitter
      self.primitiveSelectionIntensity = primitiveViewer.primitiveSelectionIntensity
      
      self.primitiveFrontSideHDR = primitiveViewer.primitiveFrontSideHDR
      self.primitiveFrontSideHDRExposure = primitiveViewer.primitiveFrontSideHDRExposure
      self.primitiveFrontSideAmbientColor = primitiveViewer.primitiveFrontSideAmbientColor
      self.primitiveFrontSideDiffuseColor = primitiveViewer.primitiveFrontSideDiffuseColor
      self.primitiveFrontSideSpecularColor = primitiveViewer.primitiveFrontSideSpecularColor
      self.primitiveFrontSideAmbientIntensity = primitiveViewer.primitiveFrontSideAmbientIntensity
      self.primitiveFrontSideDiffuseIntensity = primitiveViewer.primitiveFrontSideDiffuseIntensity
      self.primitiveFrontSideSpecularIntensity = primitiveViewer.primitiveFrontSideSpecularIntensity
      self.primitiveFrontSideShininess = primitiveViewer.primitiveFrontSideShininess
      
      self.primitiveBackSideHDR = primitiveViewer.primitiveBackSideHDR
      self.primitiveBackSideHDRExposure = primitiveViewer.primitiveBackSideHDRExposure
      self.primitiveBackSideAmbientColor = primitiveViewer.primitiveBackSideAmbientColor
      self.primitiveBackSideDiffuseColor = primitiveViewer.primitiveBackSideDiffuseColor
      self.primitiveBackSideSpecularColor = primitiveViewer.primitiveBackSideSpecularColor
      self.primitiveBackSideAmbientIntensity = primitiveViewer.primitiveBackSideAmbientIntensity
      self.primitiveBackSideDiffuseIntensity = primitiveViewer.primitiveBackSideDiffuseIntensity
      self.primitiveBackSideSpecularIntensity = primitiveViewer.primitiveBackSideSpecularIntensity
      self.primitiveBackSideShininess = primitiveViewer.primitiveBackSideShininess
    }
  }
  
  public init(name: String, shape: PrimitiveShape, isPeriodic: Bool)
  {
    super.init()
    self.displayName = name
    self.primitiveShape = shape
    self.isPeriodicPrimitive = isPeriodic
    PrimitiveRenderBuilder.initializeDefaultCenterAtom(on: self, isPeriodic: isPeriodic)
  }
  
  public convenience init(from object: Object, shape: PrimitiveShape, isPeriodic: Bool)
  {
    self.init(from: object)
    self.primitiveShape = shape
    self.isPeriodicPrimitive = isPeriodic
  }
  
  public required init(clone: Primitive)
  {
    super.init(clone: clone)
    
    self.drawAtoms = clone.drawAtoms
    self.primitiveShape = clone.primitiveShape
    self.isPeriodicPrimitive = clone.isPeriodicPrimitive
    clone.atomTreeController.tag()
    let binaryAtomEncoder: BinaryEncoder = BinaryEncoder()
    binaryAtomEncoder.encode(clone.atomTreeController)
    let atomData: Data = Data(binaryAtomEncoder.data)
    do
    {
      self.atomTreeController = try BinaryDecoder(data: [UInt8](atomData)).decode(SKAtomTreeController.self)
      self.atomTreeController.tag()
      let tags: Set<Int> = Set(clone.atomTreeController.selectedTreeNodes.map{$0.representedObject.tag})
      let atomTreeNodes: [SKAtomTreeNode] = self.atomTreeController.flattenedLeafNodes()
      self.atomTreeController.selectedTreeNodes = Set(atomTreeNodes.filter{tags.contains($0.representedObject.tag)})
    }
    catch
    {
      debugPrint("Error")
    }
    
    self.primitiveTransformationMatrix = clone.primitiveTransformationMatrix
    self.primitiveOrientation = clone.primitiveOrientation
    self.primitiveRotationDelta = clone.primitiveRotationDelta
    
    self.primitiveOpacity = clone.primitiveOpacity
    self.primitiveIsCapped = clone.primitiveIsCapped
    self.primitiveIsFractional = clone.primitiveIsFractional
    self.primitiveNumberOfSides = clone.primitiveNumberOfSides
    self.primitiveThickness = clone.primitiveThickness
    
    self.primitiveHue = clone.primitiveHue
    self.primitiveSaturation = clone.primitiveSaturation
    self.primitiveValue = clone.primitiveValue
    
    self.primitiveSelectionStyle = clone.primitiveSelectionStyle
    self.primitiveSelectionScaling = clone.primitiveSelectionScaling
    self.primitiveSelectionStripesDensity = clone.primitiveSelectionStripesDensity
    self.primitiveSelectionStripesFrequency = clone.primitiveSelectionStripesFrequency
    self.primitiveSelectionWorleyNoise3DFrequency = clone.primitiveSelectionWorleyNoise3DFrequency
    self.primitiveSelectionWorleyNoise3DJitter = clone.primitiveSelectionWorleyNoise3DJitter
    self.primitiveSelectionIntensity = clone.primitiveSelectionIntensity
    
    self.primitiveFrontSideHDR = clone.primitiveFrontSideHDR
    self.primitiveFrontSideHDRExposure = clone.primitiveFrontSideHDRExposure
    self.primitiveFrontSideAmbientColor = clone.primitiveFrontSideAmbientColor
    self.primitiveFrontSideDiffuseColor = clone.primitiveFrontSideDiffuseColor
    self.primitiveFrontSideSpecularColor = clone.primitiveFrontSideSpecularColor
    self.primitiveFrontSideAmbientIntensity = clone.primitiveFrontSideAmbientIntensity
    self.primitiveFrontSideDiffuseIntensity = clone.primitiveFrontSideDiffuseIntensity
    self.primitiveFrontSideSpecularIntensity = clone.primitiveFrontSideSpecularIntensity
    self.primitiveFrontSideShininess = clone.primitiveFrontSideShininess
    
    self.primitiveBackSideHDR = clone.primitiveBackSideHDR
    self.primitiveBackSideHDRExposure = clone.primitiveBackSideHDRExposure
    self.primitiveBackSideAmbientColor = clone.primitiveBackSideAmbientColor
    self.primitiveBackSideDiffuseColor = clone.primitiveBackSideDiffuseColor
    self.primitiveBackSideSpecularColor = clone.primitiveBackSideSpecularColor
    self.primitiveBackSideAmbientIntensity = clone.primitiveBackSideAmbientIntensity
    self.primitiveBackSideDiffuseIntensity = clone.primitiveBackSideDiffuseIntensity
    self.primitiveBackSideSpecularIntensity = clone.primitiveBackSideSpecularIntensity
    self.primitiveBackSideShininess = clone.primitiveBackSideShininess
  }
  
  public required init(copy: Primitive)
  {
    super.init(copy: copy)
    
    self.drawAtoms = copy.drawAtoms
    self.primitiveShape = copy.primitiveShape
    self.isPeriodicPrimitive = copy.isPeriodicPrimitive
    copy.atomTreeController.tag()
    let binaryAtomEncoder: BinaryEncoder = BinaryEncoder()
    binaryAtomEncoder.encode(copy.atomTreeController)
    let atomData: Data = Data(binaryAtomEncoder.data)
    do
    {
      self.atomTreeController = try BinaryDecoder(data: [UInt8](atomData)).decode(SKAtomTreeController.self)
      self.atomTreeController.tag()
    }
    catch
    {
      debugPrint("Error")
    }
    
    self.primitiveTransformationMatrix = copy.primitiveTransformationMatrix
    self.primitiveOrientation = copy.primitiveOrientation
    self.primitiveRotationDelta = copy.primitiveRotationDelta
    
    self.primitiveOpacity = copy.primitiveOpacity
    self.primitiveIsCapped = copy.primitiveIsCapped
    self.primitiveIsFractional = copy.primitiveIsFractional
    self.primitiveNumberOfSides = copy.primitiveNumberOfSides
    self.primitiveThickness = copy.primitiveThickness
    
    self.primitiveHue = copy.primitiveHue
    self.primitiveSaturation = copy.primitiveSaturation
    self.primitiveValue = copy.primitiveValue
    
    self.primitiveSelectionStyle = copy.primitiveSelectionStyle
    self.primitiveSelectionScaling = copy.primitiveSelectionScaling
    self.primitiveSelectionStripesDensity = copy.primitiveSelectionStripesDensity
    self.primitiveSelectionStripesFrequency = copy.primitiveSelectionStripesFrequency
    self.primitiveSelectionWorleyNoise3DFrequency = copy.primitiveSelectionWorleyNoise3DFrequency
    self.primitiveSelectionWorleyNoise3DJitter = copy.primitiveSelectionWorleyNoise3DJitter
    self.primitiveSelectionIntensity = copy.primitiveSelectionIntensity
    
    self.primitiveFrontSideHDR = copy.primitiveFrontSideHDR
    self.primitiveFrontSideHDRExposure = copy.primitiveFrontSideHDRExposure
    self.primitiveFrontSideAmbientColor = copy.primitiveFrontSideAmbientColor
    self.primitiveFrontSideDiffuseColor = copy.primitiveFrontSideDiffuseColor
    self.primitiveFrontSideSpecularColor = copy.primitiveFrontSideSpecularColor
    self.primitiveFrontSideAmbientIntensity = copy.primitiveFrontSideAmbientIntensity
    self.primitiveFrontSideDiffuseIntensity = copy.primitiveFrontSideDiffuseIntensity
    self.primitiveFrontSideSpecularIntensity = copy.primitiveFrontSideSpecularIntensity
    self.primitiveFrontSideShininess = copy.primitiveFrontSideShininess
    
    self.primitiveBackSideHDR = copy.primitiveBackSideHDR
    self.primitiveBackSideHDRExposure = copy.primitiveBackSideHDRExposure
    self.primitiveBackSideAmbientColor = copy.primitiveBackSideAmbientColor
    self.primitiveBackSideDiffuseColor = copy.primitiveBackSideDiffuseColor
    self.primitiveBackSideSpecularColor = copy.primitiveBackSideSpecularColor
    self.primitiveBackSideAmbientIntensity = copy.primitiveBackSideAmbientIntensity
    self.primitiveBackSideDiffuseIntensity = copy.primitiveBackSideDiffuseIntensity
    self.primitiveBackSideSpecularIntensity = copy.primitiveBackSideSpecularIntensity
    self.primitiveBackSideShininess = copy.primitiveBackSideShininess
  }
  
  public var selectionCOMTranslation: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
  public var selectionRotationIndex: Int = 0
  public var selectionBodyFixedBasis: double3x3 = double3x3(diagonal: SIMD3<Double>(1.0, 1.0, 1.0))
  
  public var renderDrawAtoms: Bool?
  
  public var numberOfAtoms: Int = 0
  public var atomSelectionStyle: RKSelectionStyle = .WorleyNoise3D
  public var atomSelectionScaling: Double = 1.2
  public var atomSelectionStripesDensity: Double = 0.25
  public var atomSelectionStripesFrequency: Double = 12.0
  public var atomSelectionWorleyNoise3DFrequency: Double = 2.0
  public var atomSelectionWorleyNoise3DJitter: Double = 1.0
  public var atomSelectionIntensity: Double = 0.5
  
  public var drawAtoms: Bool =  true
  public var atomTreeController: SKAtomTreeController = SKAtomTreeController()
  
  public var primitiveTransformationMatrix: double3x3 = double3x3(1.0)
  public var primitiveOrientation: simd_quatd = simd_quatd(ix: 0.0, iy: 0.0, iz: 0.0, r: 1.0)
  public var primitiveRotationDelta: Double = 5.0
  
  public var primitiveOpacity: Double = 1.0
  public var primitiveIsCapped: Bool = false
  public var primitiveIsFractional: Bool = true
  public var primitiveNumberOfSides: Int = 6
  public var primitiveThickness: Double = 0.05
  
  public var primitiveHue: Double = 1.0
  public var primitiveSaturation: Double = 1.0
  public var primitiveValue: Double = 1.0
  
  public var primitiveSelectionStyle: RKSelectionStyle = .WorleyNoise3D
  public var primitiveSelectionScaling: Double = 1.0
  public var primitiveSelectionStripesDensity: Double = 0.25
  public var primitiveSelectionStripesFrequency: Double = 12.0
  public var primitiveSelectionWorleyNoise3DFrequency: Double = 2.0
  public var primitiveSelectionWorleyNoise3DJitter: Double = 1.0
  public var primitiveSelectionIntensity: Double = 1.0
  
  public var primitiveFrontSideHDR: Bool = true
  public var primitiveFrontSideHDRExposure: Double = 2.0
  public var primitiveFrontSideAmbientColor: NSColor = NSColor.white
  public var primitiveFrontSideDiffuseColor: NSColor = NSColor.yellow
  public var primitiveFrontSideSpecularColor: NSColor = NSColor.white
  public var primitiveFrontSideAmbientIntensity: Double = 0.1
  public var primitiveFrontSideDiffuseIntensity: Double = 1.0
  public var primitiveFrontSideSpecularIntensity: Double = 0.2
  public var primitiveFrontSideShininess: Double = 4.0
  
  public var primitiveBackSideHDR: Bool = true
  public var primitiveBackSideHDRExposure: Double = 2.0
  public var primitiveBackSideAmbientColor: NSColor = NSColor.white
  public var primitiveBackSideDiffuseColor: NSColor = NSColor(red: 0.0, green: 0.5490196, blue: 1.0, alpha: 1.0) // Aqua
  public var primitiveBackSideSpecularColor: NSColor = NSColor.white
  public var primitiveBackSideAmbientIntensity: Double = 0.1
  public var primitiveBackSideDiffuseIntensity: Double = 1.0
  public var primitiveBackSideSpecularIntensity: Double = 0.2
  public var primitiveBackSideShininess: Double = 4.0
  
  override init()
  {
    super.init()
  }
  
  public init(name: String)
  {
    super.init()
    self.displayName = name
  }
  
  public var renderPrimitiveSelectionFrequency: Double
  {
    get
    {
      switch(self.primitiveSelectionStyle)
      {
      case .none, .glow:
        return 0.0
      case .striped:
        return self.primitiveSelectionStripesFrequency
      case .WorleyNoise3D:
        return self.primitiveSelectionWorleyNoise3DFrequency
      }
    }
    set(newValue)
    {
      switch(self.primitiveSelectionStyle)
      {
      case .none, .glow:
        break
      case .striped:
        self.primitiveSelectionStripesFrequency = newValue
      case .WorleyNoise3D:
        self.primitiveSelectionWorleyNoise3DFrequency = newValue
      }
    }
  }
  
  public var renderPrimitiveSelectionDensity: Double
  {
    get
    {
      switch(self.primitiveSelectionStyle)
      {
      case .none, .glow:
          return 0.0
        case .striped:
          return self.primitiveSelectionStripesDensity
        case .WorleyNoise3D:
          return self.primitiveSelectionWorleyNoise3DJitter
      }
    }
    set(newValue)
    {
      switch(self.primitiveSelectionStyle)
      {
      case .none, .glow:
        break
      case .striped:
        self.primitiveSelectionStripesDensity = newValue
      case .WorleyNoise3D:
        self.primitiveSelectionWorleyNoise3DJitter = newValue
      }
    }
  }
  
  public func filterCartesianAtomPositions(_ filter: (SIMD3<Double>) -> Bool) -> IndexSet
  {
    return PrimitiveRenderBuilder.filterCartesianAtomPositions(for: self, filter)
  }
  
  public func centerOfMassOfSelection(atoms: [SKAtomCopy]) -> SIMD3<Double>
  {
    return PrimitiveRenderBuilder.centerOfMassOfSelection(for: self, atoms: atoms)
  }
  
  public func matrixOfInertia(atoms: [SKAtomCopy]) -> double3x3
  {
    return PrimitiveRenderBuilder.matrixOfInertia(for: self, atoms: atoms)
  }
  
  
  public func recomputeSelectionBodyFixedBasis(atoms: [SKAtomCopy]) -> double3x3
  {
    let intertiaMatrix: double3x3 = matrixOfInertia(atoms: atoms)

    var eigenvectors: double3x3 = double3x3()
    var eigenvalues: SIMD3<Double> = SIMD3<Double>()
    intertiaMatrix.EigenSystemSymmetric3x3(Q: &eigenvectors, w: &eigenvalues)
    return eigenvectors
  }
  
  // -1: always update
  // 0: x
  // 1: y
  // 2: z
  // update when index changes, so when a new direction of rotation has been chosen
  public func recomputeSelectionBodyFixedBasis(index: Int)
  {
    let atoms: [SKAtomCopy] = self.atomTreeController.selectedTreeNodes.flatMap{$0.representedObject.copies}.filter{$0.type == .copy}
    if index < 0 || self.selectionRotationIndex != index
    {
      self.selectionRotationIndex = index
      self.selectionCOMTranslation = centerOfMassOfSelection(atoms: atoms)
      let intertiaMatrix: double3x3 = matrixOfInertia(atoms: atoms)

      var eigenvectors: double3x3 = double3x3()
      var eigenvalues: SIMD3<Double> = SIMD3<Double>()
      intertiaMatrix.EigenSystemSymmetric3x3(Q: &eigenvectors, w: &eigenvalues)
      self.selectionBodyFixedBasis = eigenvectors
    }
  }
  
  public func translatedPositionsSelectionCartesian(atoms: [SKAsymmetricAtom], by translation: SIMD3<Double>) -> [SIMD3<Double>]
  {
    return PrimitiveRenderBuilder.translatedPositionsSelectionCartesian(for: self, atoms: atoms, by: translation)
  }
  
  public func translatedBodyFramePositionsSelectionCartesian(atoms: [SKAsymmetricAtom], by translation: SIMD3<Double>) -> [SIMD3<Double>]
  {
    return PrimitiveRenderBuilder.translatedBodyFramePositionsSelectionCartesian(for: self, atoms: atoms, by: translation)
  }
  
  public func rotatedPositionsSelectionCartesian(atoms: [SKAsymmetricAtom], by rotation: simd_quatd) -> [SIMD3<Double>]
  {
    return PrimitiveRenderBuilder.rotatedPositionsSelectionCartesian(for: self, atoms: atoms, by: rotation)
  }
  
  public func rotatedBodyFramePositionsSelectionCartesian(atoms: [SKAsymmetricAtom], by rotation: simd_quatd) -> [SIMD3<Double>]
  {
    return PrimitiveRenderBuilder.rotatedBodyFramePositionsSelectionCartesian(for: self, atoms: atoms, by: rotation)
  }
  
  
  // MARK: -
  // MARK: Binary Encodable support
  
  public override func binaryEncode(to encoder: BinaryEncoder)
  {
    encodeBasePrimitive(to: encoder)
  }
  
  internal func encodeBasePrimitive(to encoder: BinaryEncoder)
  {
    encoder.encode(Primitive.classVersionNumber)
    
    encoder.encode(drawAtoms)
    self.atomTreeController.tag()
    encoder.encode(atomTreeController)
    
    encoder.encode(primitiveTransformationMatrix)
    encoder.encode(primitiveOrientation)
    encoder.encode(primitiveRotationDelta)
    
    encoder.encode(primitiveOpacity)
    encoder.encode(primitiveIsCapped)
    encoder.encode(primitiveIsFractional)
    encoder.encode(primitiveNumberOfSides)
    encoder.encode(primitiveThickness)
    
    encoder.encode(primitiveHue)
    encoder.encode(primitiveSaturation)
    encoder.encode(primitiveValue)
    
    encoder.encode(primitiveSelectionStyle.rawValue)
    encoder.encode(primitiveSelectionStripesDensity)
    encoder.encode(primitiveSelectionStripesFrequency)
    encoder.encode(primitiveSelectionWorleyNoise3DFrequency)
    encoder.encode(primitiveSelectionWorleyNoise3DJitter)
    encoder.encode(primitiveSelectionScaling)
    encoder.encode(primitiveSelectionIntensity)
    
    encoder.encode(primitiveFrontSideHDR)
    encoder.encode(primitiveFrontSideHDRExposure)
    encoder.encode(primitiveFrontSideAmbientColor)
    encoder.encode(primitiveFrontSideDiffuseColor)
    encoder.encode(primitiveFrontSideSpecularColor)
    encoder.encode(primitiveFrontSideDiffuseIntensity)
    encoder.encode(primitiveFrontSideAmbientIntensity)
    encoder.encode(primitiveFrontSideSpecularIntensity)
    encoder.encode(primitiveFrontSideShininess)
    
    encoder.encode(primitiveBackSideHDR)
    encoder.encode(primitiveBackSideHDRExposure)
    encoder.encode(primitiveBackSideAmbientColor)
    encoder.encode(primitiveBackSideDiffuseColor)
    encoder.encode(primitiveBackSideSpecularColor)
    encoder.encode(primitiveBackSideDiffuseIntensity)
    encoder.encode(primitiveBackSideAmbientIntensity)
    encoder.encode(primitiveBackSideSpecularIntensity)
    encoder.encode(primitiveBackSideShininess)
    
    encoder.encode(Int(0x6f6b6188))
    
    super.binaryEncode(to: encoder)
  }
  
  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    if readVersionNumber > Primitive.classVersionNumber
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    self.drawAtoms = try decoder.decode(Bool.self)
    self.atomTreeController = try decoder.decode(SKAtomTreeController.self)
    self.atomTreeController.tag()
    
    self.primitiveTransformationMatrix = try decoder.decode(double3x3.self)
    self.primitiveOrientation = try decoder.decode(simd_quatd.self)
    self.primitiveRotationDelta = try decoder.decode(Double.self)

    self.primitiveOpacity = try decoder.decode(Double.self)
    self.primitiveIsCapped = try decoder.decode(Bool.self)
    self.primitiveIsFractional = try decoder.decode(Bool.self)
    self.primitiveNumberOfSides = try decoder.decode(Int.self)
    self.primitiveThickness = try decoder.decode(Double.self)
    
    self.primitiveHue = try decoder.decode(Double.self)
    self.primitiveSaturation = try decoder.decode(Double.self)
    self.primitiveValue = try decoder.decode(Double.self)
    
    guard let primitiveSelectionStyle = RKSelectionStyle(rawValue: try decoder.decode(Int.self)) else {throw BinaryCodableError.invalidArchiveData}
    self.primitiveSelectionStyle = primitiveSelectionStyle
    self.primitiveSelectionStripesDensity = try decoder.decode(Double.self)
    self.primitiveSelectionStripesFrequency = try decoder.decode(Double.self)
    self.primitiveSelectionWorleyNoise3DFrequency = try decoder.decode(Double.self)
    self.primitiveSelectionWorleyNoise3DJitter = try decoder.decode(Double.self)
    self.primitiveSelectionScaling = try decoder.decode(Double.self)
    self.primitiveSelectionIntensity = try decoder.decode(Double.self)
    
    self.primitiveFrontSideHDR = try decoder.decode(Bool.self)
    self.primitiveFrontSideHDRExposure = try decoder.decode(Double.self)
    self.primitiveFrontSideAmbientColor = try decoder.decode(NSColor.self)
    self.primitiveFrontSideDiffuseColor = try decoder.decode(NSColor.self)
    self.primitiveFrontSideSpecularColor = try decoder.decode(NSColor.self)
    self.primitiveFrontSideDiffuseIntensity = try decoder.decode(Double.self)
    self.primitiveFrontSideAmbientIntensity = try decoder.decode(Double.self)
    self.primitiveFrontSideSpecularIntensity = try decoder.decode(Double.self)
    self.primitiveFrontSideShininess = try decoder.decode(Double.self)

    self.primitiveBackSideHDR = try decoder.decode(Bool.self)
    self.primitiveBackSideHDRExposure = try decoder.decode(Double.self)
    self.primitiveBackSideAmbientColor = try decoder.decode(NSColor.self)
    self.primitiveBackSideDiffuseColor = try decoder.decode(NSColor.self)
    self.primitiveBackSideSpecularColor = try decoder.decode(NSColor.self)
    self.primitiveBackSideDiffuseIntensity = try decoder.decode(Double.self)
    self.primitiveBackSideAmbientIntensity = try decoder.decode(Double.self)
    self.primitiveBackSideSpecularIntensity = try decoder.decode(Double.self)
    self.primitiveBackSideShininess = try decoder.decode(Double.self)
    
    if readVersionNumber >= 2
    {
      let magicNumber = try decoder.decode(Int.self)
      if magicNumber != Int(0x6f6b6188)
      {
        throw BinaryDecodableError.invalidMagicNumber
      }
    }
    
    try super.init(fromBinary: decoder)
  }
}
