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
import MathKit
import RenderKit
import SymmetryKit
import SimulationKit

/// Unified stateless geometry, render-attribute, filtering, mechanics, and bond-search builder for all `Structure`
/// configurations (periodic fractional, periodic Cartesian, and non-periodic Cartesian).
///
/// Replaces 7 copy-pasted implementations previously duplicated across `Crystal`, `MolecularCrystal`,
/// `Molecule`, `Protein`, `ProteinCrystal`, `DNA`, and `DNACrystal`.
public enum StructureRenderBuilder
{
  // MARK: - Group Style Override Resolution
  
  private static func resolvedAtomStyleMetrics(
    for atom: SKAsymmetricAtom,
    override: (style: SKAtomGroupStyleOverride, scale: Double)?,
    structure: Structure,
    hasOverrides: Bool,
    scaleByOccupancy: Bool) -> (visibleByStyle: Bool, instanceRadius: Double, worldRadius: Double)
  {
    let safeAtomScale: Double = hasOverrides ? max(structure.atomScaleFactor, 1.0e-4) : structure.atomScaleFactor
    if let ov = override, ov.style != .inherit
    {
      let element: SKElement = PredefinedElements.sharedInstance.elementSet[atom.elementIdentifier]
      let baseWorldRadius: Double
      switch ov.style
      {
      case .ballAndStick, .ballsOnly:
        baseWorldRadius = element.covalentRadius * 0.7
      case .licorice:
        baseWorldRadius = 0.25
      case .spaceFilling:
        baseWorldRadius = element.VDWRadius
      case .wireframe:
        baseWorldRadius = 0.06
      case .forceField:
        let sigma: Double = atom.potentialParameters.y > 0.0
          ? atom.potentialParameters.y
          : (SKForceFieldSet.defaultType(symbol: element.chemicalSymbol)?.potentialParameters.y ?? 0.0)
        let r: Double = SKGeometricSurface.inflatedRadius(atomSigma: sigma, probeSigma: 0.0)
        baseWorldRadius = r > 0.0 ? r : element.VDWRadius
      case .inherit:
        baseWorldRadius = atom.drawRadius * safeAtomScale
      }
      let occupancyFactor: Double = (scaleByOccupancy && !ov.style.isUnityStyle) ? atom.occupancy : 1.0
      let worldRadius: Double = baseWorldRadius * ov.scale * occupancyFactor
      // When `hasOverrides == true`, `RKStructureUniforms.isUnity` is false so shaders multiply `atomScaleFactor * instanceRadius`.
      return (true, worldRadius / safeAtomScale, worldRadius)
    }
    else
    {
      let visibleByStyle: Bool = structure.drawAtoms
      let scaleMultiplier: Double = override?.scale ?? 1.0
      if hasOverrides
      {
        // `effectiveIsUnity` is false when overrides exist, so inherited unity atoms encode `bondScaleFactor` directly.
        let baseRadius: Double = structure.isUnity
          ? structure.bondScaleFactor
          : (scaleByOccupancy ? atom.drawRadius * atom.occupancy : atom.drawRadius)
        let radius: Double = baseRadius * scaleMultiplier
        return (visibleByStyle, radius, radius * safeAtomScale)
      }
      else
      {
        let radius: Double = structure.isUnity
          ? 1.0
          : (scaleByOccupancy ? atom.drawRadius * atom.occupancy : atom.drawRadius)
        let worldRadius: Double = (structure.isUnity ? structure.bondScaleFactor : radius) * structure.atomScaleFactor
        return (visibleByStyle, radius, worldRadius)
      }
    }
  }
  
  private static func resolvedBondStyleMetrics(
    atom1: SKAsymmetricAtom,
    atom2: SKAsymmetricAtom,
    override1: (style: SKAtomGroupStyleOverride, scale: Double)?,
    override2: (style: SKAtomGroupStyleOverride, scale: Double)?,
    asymmetricBondType: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>.SKBondType,
    structure: Structure,
    hasOverrides: Bool) -> (visibleByStyle: Bool, bondScaleMultiplier: Double, drawRadius1: Double, drawRadius2: Double, bondTypeRaw: UInt32)
  {
    if !hasOverrides
    {
      return (true, 1.0, atom1.drawRadius, atom2.drawRadius, UInt32(asymmetricBondType.rawValue))
    }
    
    let drawsBonds1: Bool = (override1 != nil && override1!.style != .inherit) ? override1!.style.drawsBonds : structure.drawBonds
    let drawsBonds2: Bool = (override2 != nil && override2!.style != .inherit) ? override2!.style.drawsBonds : structure.drawBonds
    let visibleByStyle: Bool = drawsBonds1 && drawsBonds2
    
    func endpointBondWorldRadius(_ ov: (style: SKAtomGroupStyleOverride, scale: Double)?) -> Double
    {
      if let ov = ov
      {
        if ov.style != .inherit
        {
          switch ov.style
          {
          case .ballAndStick:
            return 0.15 * ov.scale
          case .licorice:
            return 0.25 * ov.scale
          case .wireframe:
            return 0.06 * ov.scale
          case .inherit, .spaceFilling, .ballsOnly, .forceField:
            return structure.bondScaleFactor * ov.scale
          }
        }
        return structure.bondScaleFactor * ov.scale
      }
      return structure.bondScaleFactor
    }
    
    let targetBondRadius: Double = min(endpointBondWorldRadius(override1), endpointBondWorldRadius(override2))
    let safeStructBondScale: Double = max(structure.bondScaleFactor, 1.0e-4)
    let bondScaleMultiplier: Double = targetBondRadius / safeStructBondScale
    
    let unity1: Bool = (override1 != nil && override1!.style != .inherit) ? override1!.style.isUnityStyle : structure.isUnity
    let unity2: Bool = (override2 != nil && override2!.style != .inherit) ? override2!.style.isUnityStyle : structure.isUnity
    let bondTypeRaw: UInt32 = (unity1 || unity2) ? UInt32(SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>.SKBondType.single.rawValue) : UInt32(asymmetricBondType.rawValue)
    
    let metrics1 = resolvedAtomStyleMetrics(for: atom1, override: override1, structure: structure, hasOverrides: true, scaleByOccupancy: false)
    let metrics2 = resolvedAtomStyleMetrics(for: atom2, override: override2, structure: structure, hasOverrides: true, scaleByOccupancy: false)
    return (visibleByStyle, bondScaleMultiplier, metrics1.instanceRadius, metrics2.instanceRadius, bondTypeRaw)
  }
  
  // MARK: - Atom & Bond Render Buffers
  
  public static func renderAtoms(for structure: Structure,
                                 scaleByOccupancy: Bool = false) -> [RKInPerInstanceAttributesAtoms]
  {
    let forceFieldSets: SKForceFieldSets? = DocumentContext.forceFieldSets
    let forceFieldSet: SKForceFieldSet? = forceFieldSets?[structure.atomForceFieldIdentifier]
    
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    let styleOverrides: [ObjectIdentifier: (style: SKAtomGroupStyleOverride, scale: Double)] = structure.atomTreeController.effectiveStyleOverridesByAtom()
    let hasOverrides: Bool = !styleOverrides.isEmpty
    
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      let numberOfReplicas: Int = structure.cell.totalNumberOfReplicas
      let minR: SIMD3<Int32> = structure.cell.minimumReplica
      let maxR: SIMD3<Int32> = structure.cell.maximumReplica
      
      var data: [RKInPerInstanceAttributesAtoms] = [RKInPerInstanceAttributesAtoms](repeating: RKInPerInstanceAttributesAtoms(), count: numberOfReplicas * atoms.count)
      var index: Int = 0
      
      for asymmetricAtom in asymmetricAtoms
      {
        let atomType: SKForceFieldType? = forceFieldSet?[asymmetricAtom.uniqueForceFieldName]
        let typeIsVisible: Bool = atomType?.isVisible ?? true
        let atomOverride: (style: SKAtomGroupStyleOverride, scale: Double)? = hasOverrides ? styleOverrides[ObjectIdentifier(asymmetricAtom)] : nil
        let metrics = resolvedAtomStyleMetrics(for: asymmetricAtom, override: atomOverride, structure: structure, hasOverrides: hasOverrides, scaleByOccupancy: scaleByOccupancy)
        let copies: [SKAtomCopy] = asymmetricAtom.copies.filter{$0.type == .copy}
        
        for copy in copies
        {
          let basePos: SIMD3<Double> = periodic.isFractional
            ? SIMD3<Double>.flip(v: copy.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
            : copy.position
          
          for k1 in Int(minR.x)...Int(maxR.x)
          {
            for k2 in Int(minR.y)...Int(maxR.y)
            {
              for k3 in Int(minR.z)...Int(maxR.z)
              {
                let replica: SIMD3<Double> = SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3))
                let cartesianPosition: SIMD3<Double>
                if periodic.isFractional
                {
                  cartesianPosition = structure.cell.convertToCartesian(basePos + replica + structure.cell.contentShift)
                }
                else
                {
                  cartesianPosition = basePos + structure.cell.unitCell * replica + structure.cell.contentShift
                }
                
                let parent: SKAsymmetricAtom = copy.asymmetricParentAtom
                let w: Double = (metrics.visibleByStyle && typeIsVisible && parent.isVisible && parent.isVisibleEnabled && asymmetricAtom.symmetryType != .container) ? 1.0 : -1.0
                let atomPosition: SIMD4<Float> = SIMD4<Float>(x: Float(cartesianPosition.x), y: Float(cartesianPosition.y), z: Float(cartesianPosition.z), w: Float(w))
                
                let radius: Double = metrics.instanceRadius
                let ambient: NSColor = parent.color
                var diffuse: NSColor = parent.color
                if scaleByOccupancy && parent.occupancy < 1.0
                {
                  diffuse = NSColor.white
                }
                let specular: NSColor = structure.atomSpecularColor
                
                data[index] = RKInPerInstanceAttributesAtoms(position: atomPosition, ambient: SIMD4<Float>(color: ambient), diffuse: SIMD4<Float>(color: diffuse), specular: SIMD4<Float>(color: specular), scale: Float(radius), tag: UInt32(index))
                index += 1
              }
            }
          }
        }
      }
      return data
    }
    else
    {
      var data: [RKInPerInstanceAttributesAtoms] = [RKInPerInstanceAttributesAtoms](repeating: RKInPerInstanceAttributesAtoms(), count: atoms.count)
      var index: Int = 0
      
      for asymmetricAtom in asymmetricAtoms
      {
        let atomType: SKForceFieldType? = forceFieldSet?[asymmetricAtom.uniqueForceFieldName]
        let typeIsVisible: Bool = atomType?.isVisible ?? true
        let atomOverride: (style: SKAtomGroupStyleOverride, scale: Double)? = hasOverrides ? styleOverrides[ObjectIdentifier(asymmetricAtom)] : nil
        let metrics = resolvedAtomStyleMetrics(for: asymmetricAtom, override: atomOverride, structure: structure, hasOverrides: hasOverrides, scaleByOccupancy: false)
        let copies: [SKAtomCopy] = asymmetricAtom.copies.filter{$0.type == .copy}
        
        for copy in copies
        {
          let cartesianPosition: SIMD3<Double> = copy.position + structure.cell.contentShift
          let parent: SKAsymmetricAtom = copy.asymmetricParentAtom
          let w: Double = (metrics.visibleByStyle && typeIsVisible && parent.isVisible && parent.isVisibleEnabled && asymmetricAtom.symmetryType != .container) ? 1.0 : -1.0
          let atomPosition: SIMD4<Float> = SIMD4<Float>(x: Float(cartesianPosition.x), y: Float(cartesianPosition.y), z: Float(cartesianPosition.z), w: Float(w))
          
          let radius: Double = metrics.instanceRadius
          let ambient: NSColor = parent.color
          let diffuse: NSColor = parent.color
          let specular: NSColor = structure.atomSpecularColor
          
          data[index] = RKInPerInstanceAttributesAtoms(position: atomPosition, ambient: SIMD4<Float>(color: ambient), diffuse: SIMD4<Float>(color: diffuse), specular: SIMD4<Float>(color: specular), scale: Float(radius), tag: UInt32(index))
          index += 1
        }
      }
      return data
    }
  }
  
  public static func renderInternalBonds(for structure: Structure) -> [RKInPerInstanceAttributesBonds]
  {
    return buildInternalBonds(for: structure,
                              enumeratedBonds: Array(structure.bondSetController.arrangedObjects.enumerated()))
  }
  
  public static func renderSelectedInternalBonds(for structure: Structure) -> [RKInPerInstanceAttributesBonds]
  {
    let selectedAsymmetricBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = structure.bondSetController.arrangedObjects[structure.bondSetController.selectedObjects]
    return buildInternalBonds(for: structure,
                              enumeratedBonds: Array(selectedAsymmetricBonds.enumerated()))
  }
  
  private static func buildInternalBonds(for structure: Structure,
                                         enumeratedBonds: [(offset: Int, element: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>)]) -> [RKInPerInstanceAttributesBonds]
  {
    var data: [RKInPerInstanceAttributesBonds] = []
    data.reserveCapacity(enumeratedBonds.count * max(1, structure.numberOfReplicas()))
    
    let forceFieldSets: SKForceFieldSets? = DocumentContext.forceFieldSets
    let forceFieldSet: SKForceFieldSet? = forceFieldSets?[structure.atomForceFieldIdentifier]
    let periodic: PeriodicDomain? = structure.periodicDomain
    let styleOverrides: [ObjectIdentifier: (style: SKAtomGroupStyleOverride, scale: Double)] = structure.atomTreeController.effectiveStyleOverridesByAtom()
    let hasOverrides: Bool = !styleOverrides.isEmpty
    
    let minR: SIMD3<Int32> = periodic != nil ? structure.cell.minimumReplica : SIMD3<Int32>(0, 0, 0)
    let maxR: SIMD3<Int32> = periodic != nil ? structure.cell.maximumReplica : SIMD3<Int32>(0, 0, 0)
    
    for (asymmetricBondIndex, asymmetricBond) in enumeratedBonds
    {
      for bond in asymmetricBond.copies where bond.boundaryType == .internal
      {
        let atom1: SKAtomCopy = bond.atom1
        let atom2: SKAtomCopy = bond.atom2
        let asymmetricAtom1: SKAsymmetricAtom = atom1.asymmetricParentAtom
        let asymmetricAtom2: SKAsymmetricAtom = atom2.asymmetricParentAtom
        
        let color1: NSColor = asymmetricAtom1.color
        let color2: NSColor = asymmetricAtom2.color
        
        let typeIsVisible1: Bool = forceFieldSet?[asymmetricAtom1.uniqueForceFieldName]?.isVisible ?? true
        let typeIsVisible2: Bool = forceFieldSet?[asymmetricAtom2.uniqueForceFieldName]?.isVisible ?? true
        
        let ov1 = hasOverrides ? styleOverrides[ObjectIdentifier(asymmetricAtom1)] : nil
        let ov2 = hasOverrides ? styleOverrides[ObjectIdentifier(asymmetricAtom2)] : nil
        let bondMetrics = resolvedBondStyleMetrics(atom1: asymmetricAtom1,
                                                   atom2: asymmetricAtom2,
                                                   override1: ov1,
                                                   override2: ov2,
                                                   asymmetricBondType: asymmetricBond.bondType,
                                                   structure: structure,
                                                   hasOverrides: hasOverrides)
        
        let w: Double = (bondMetrics.visibleByStyle && asymmetricBond.isVisible && typeIsVisible1 && typeIsVisible2 &&
                         asymmetricAtom1.isVisible && asymmetricAtom2.isVisible &&
                         asymmetricAtom1.isVisibleEnabled && asymmetricAtom2.isVisibleEnabled) ? 1.0 : -1.0
        
        if let periodic: PeriodicDomain = periodic
        {
          let atomPos1: SIMD3<Double> = periodic.isFractional
            ? SIMD3<Double>.flip(v: atom1.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
            : atom1.position
          let atomPos2: SIMD3<Double> = periodic.isFractional
            ? SIMD3<Double>.flip(v: atom2.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
            : atom2.position
          
          for k1 in Int(minR.x)...Int(maxR.x)
          {
            for k2 in Int(minR.y)...Int(maxR.y)
            {
              for k3 in Int(minR.z)...Int(maxR.z)
              {
                let replica: SIMD3<Double> = SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3))
                let pos1: SIMD3<Double>
                let pos2: SIMD3<Double>
                if periodic.isFractional
                {
                  pos1 = structure.cell.convertToCartesian(atomPos1 + replica + structure.cell.contentShift) + asymmetricAtom1.displacement
                  pos2 = structure.cell.convertToCartesian(atomPos2 + replica + structure.cell.contentShift) + asymmetricAtom2.displacement
                }
                else
                {
                  let cellOffset: SIMD3<Double> = structure.cell.unitCell * replica + structure.cell.contentShift
                  pos1 = atomPos1 + cellOffset + asymmetricAtom1.displacement
                  pos2 = atomPos2 + cellOffset + asymmetricAtom2.displacement
                }
                let bondLength: Double = length(pos2 - pos1)
                let drawRadius1: Double = bondLength > 1.0e-12 ? (bondMetrics.drawRadius1 / bondLength) : 0.0
                let drawRadius2: Double = bondLength > 1.0e-12 ? (bondMetrics.drawRadius2 / bondLength) : 0.0
                let radiusRatio: Double = drawRadius2 > 1.0e-12 ? (drawRadius1 / drawRadius2) : 1.0
                
                data.append(RKInPerInstanceAttributesBonds(position1: SIMD4<Float>(xyz: pos1, w: w),
                                                           position2: SIMD4<Float>(x: pos2.x, y: pos2.y, z: pos2.z, w: w),
                                                           color1: SIMD4<Float>(color: color1),
                                                           color2: SIMD4<Float>(color: color2),
                                                           scale: SIMD4<Float>(x: drawRadius1, y: bondMetrics.bondScaleMultiplier, z: drawRadius2, w: radiusRatio),
                                                           tag: UInt32(asymmetricBondIndex),
                                                           type: bondMetrics.bondTypeRaw))
              }
            }
          }
        }
        else
        {
          let pos1: SIMD3<Double> = atom1.position + structure.cell.contentShift + asymmetricAtom1.displacement
          let pos2: SIMD3<Double> = atom2.position + structure.cell.contentShift + asymmetricAtom2.displacement
          let bondLength: Double = length(pos2 - pos1)
          let drawRadius1: Double = bondLength > 1.0e-12 ? (bondMetrics.drawRadius1 / bondLength) : 0.0
          let drawRadius2: Double = bondLength > 1.0e-12 ? (bondMetrics.drawRadius2 / bondLength) : 0.0
          let radiusRatio: Double = drawRadius2 > 1.0e-12 ? (drawRadius1 / drawRadius2) : 1.0
          
          data.append(RKInPerInstanceAttributesBonds(position1: SIMD4<Float>(x: pos1.x, y: pos1.y, z: pos1.z, w: w),
                                                     position2: SIMD4<Float>(x: pos2.x, y: pos2.y, z: pos2.z, w: w),
                                                     color1: SIMD4<Float>(color: color1),
                                                     color2: SIMD4<Float>(color: color2),
                                                     scale: SIMD4<Float>(x: drawRadius1, y: bondMetrics.bondScaleMultiplier, z: drawRadius2, w: radiusRatio),
                                                     tag: UInt32(asymmetricBondIndex),
                                                     type: bondMetrics.bondTypeRaw))
        }
      }
    }
    return data
  }
  
  public static func renderExternalBonds(for structure: Structure) -> [RKInPerInstanceAttributesBonds]
  {
    guard let periodic: PeriodicDomain = structure.periodicDomain, periodic.hasExternalPeriodicBonds else { return [] }
    return buildExternalBonds(for: structure,
                              enumeratedBonds: Array(structure.bondSetController.arrangedObjects.enumerated()))
  }
  
  public static func renderSelectedExternalBonds(for structure: Structure) -> [RKInPerInstanceAttributesBonds]
  {
    guard let periodic: PeriodicDomain = structure.periodicDomain, periodic.hasExternalPeriodicBonds else { return [] }
    let indexed: [(offset: Int, element: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>)] = structure.bondSetController.selectedObjects.map { idx in
      (offset: idx, element: structure.bondSetController.arrangedObjects[idx])
    }
    return buildExternalBonds(for: structure, enumeratedBonds: indexed)
  }
  
  private static func buildExternalBonds(for structure: Structure,
                                         enumeratedBonds: [(offset: Int, element: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>)]) -> [RKInPerInstanceAttributesBonds]
  {
    var data: [RKInPerInstanceAttributesBonds] = []
    let forceFieldSets: SKForceFieldSets? = DocumentContext.forceFieldSets
    let forceFieldSet: SKForceFieldSet? = forceFieldSets?[structure.atomForceFieldIdentifier]
    let styleOverrides: [ObjectIdentifier: (style: SKAtomGroupStyleOverride, scale: Double)] = structure.atomTreeController.effectiveStyleOverridesByAtom()
    let hasOverrides: Bool = !styleOverrides.isEmpty
    
    let minR: SIMD3<Int32> = structure.cell.minimumReplica
    let maxR: SIMD3<Int32> = structure.cell.maximumReplica
    
    for (asymmetricBondIndex, asymmetricBond) in enumeratedBonds
    {
      for bond in asymmetricBond.copies where bond.boundaryType == .external
      {
        let atom1: SKAtomCopy = bond.atom1
        let atom2: SKAtomCopy = bond.atom2
        let asymmetricAtom1: SKAsymmetricAtom = atom1.asymmetricParentAtom
        let asymmetricAtom2: SKAsymmetricAtom = atom2.asymmetricParentAtom
        
        let atomPos1: SIMD3<Double> = SIMD3<Double>.flip(v: atom1.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
        let atomPos2: SIMD3<Double> = SIMD3<Double>.flip(v: atom2.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
        
        let color1: NSColor = asymmetricAtom1.color
        let color2: NSColor = asymmetricAtom2.color
        
        let typeIsVisible1: Bool = forceFieldSet?[asymmetricAtom1.uniqueForceFieldName]?.isVisible ?? true
        let typeIsVisible2: Bool = forceFieldSet?[asymmetricAtom2.uniqueForceFieldName]?.isVisible ?? true
        let ov1 = hasOverrides ? styleOverrides[ObjectIdentifier(asymmetricAtom1)] : nil
        let ov2 = hasOverrides ? styleOverrides[ObjectIdentifier(asymmetricAtom2)] : nil
        let bondMetrics = resolvedBondStyleMetrics(atom1: asymmetricAtom1,
                                                   atom2: asymmetricAtom2,
                                                   override1: ov1,
                                                   override2: ov2,
                                                   asymmetricBondType: asymmetricBond.bondType,
                                                   structure: structure,
                                                   hasOverrides: hasOverrides)
        let w: Double = (bondMetrics.visibleByStyle && asymmetricBond.isVisible && typeIsVisible1 && typeIsVisible2 &&
                         asymmetricAtom1.isVisible && asymmetricAtom2.isVisible &&
                         asymmetricAtom1.isVisibleEnabled && asymmetricAtom2.isVisibleEnabled) ? 1.0 : -1.0
        
        for k1 in Int(minR.x)...Int(maxR.x)
        {
          for k2 in Int(minR.y)...Int(maxR.y)
          {
            for k3 in Int(minR.z)...Int(maxR.z)
            {
              let replica: SIMD3<Double> = SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3))
              let fracPos1: SIMD3<Double> = atomPos1 + replica + structure.cell.contentShift
              let fracPos2: SIMD3<Double> = atomPos2 + replica + structure.cell.contentShift
              var dr: SIMD3<Double> = fracPos2 - fracPos1
              
              dr.x -= rint(dr.x)
              dr.y -= rint(dr.y)
              dr.z -= rint(dr.z)
              
              let pos1: SIMD3<Double> = structure.cell.convertToCartesian(fracPos1) + asymmetricAtom1.displacement
              let pos2: SIMD3<Double> = structure.cell.convertToCartesian(fracPos2) + asymmetricAtom2.displacement
              
              dr = structure.cell.convertToCartesian(dr)
              let bondLength: Double = length(dr)
              let drawRadius1: Double = bondLength > 1.0e-12 ? (bondMetrics.drawRadius1 / bondLength) : 0.0
              let drawRadius2: Double = bondLength > 1.0e-12 ? (bondMetrics.drawRadius2 / bondLength) : 0.0
              let ratio12: Double = drawRadius2 > 1.0e-12 ? (drawRadius1 / drawRadius2) : 1.0
              let ratio21: Double = drawRadius1 > 1.0e-12 ? (drawRadius2 / drawRadius1) : 1.0
              
              data.append(RKInPerInstanceAttributesBonds(position1: SIMD4<Float>(xyz: pos1, w: w),
                                                         position2: SIMD4<Float>(x: pos1.x + dr.x, y: pos1.y + dr.y, z: pos1.z + dr.z, w: w),
                                                         color1: SIMD4<Float>(color: color1),
                                                         color2: SIMD4<Float>(color: color2),
                                                         scale: SIMD4<Float>(x: drawRadius1, y: bondMetrics.bondScaleMultiplier, z: drawRadius2, w: ratio12),
                                                         tag: UInt32(asymmetricBondIndex),
                                                         type: bondMetrics.bondTypeRaw))
              data.append(RKInPerInstanceAttributesBonds(position1: SIMD4<Float>(xyz: pos2, w: w),
                                                         position2: SIMD4<Float>(x: pos2.x - dr.x, y: pos2.y - dr.y, z: pos2.z - dr.z, w: w),
                                                         color1: SIMD4<Float>(color: color2),
                                                         color2: SIMD4<Float>(color: color1),
                                                         scale: SIMD4<Float>(x: drawRadius2, y: bondMetrics.bondScaleMultiplier, z: drawRadius1, w: ratio21),
                                                         tag: UInt32(asymmetricBondIndex),
                                                         type: bondMetrics.bondTypeRaw))
            }
          }
        }
      }
    }
    return data
  }
  
  public static func renderSelectedAtoms(for structure: Structure,
                                         scaleByOccupancy: Bool = false) -> [RKInPerInstanceAttributesAtoms]
  {
    let forceFieldSets: SKForceFieldSets? = DocumentContext.forceFieldSets
    let forceFieldSet: SKForceFieldSet? = forceFieldSets?[structure.atomForceFieldIdentifier]
    let styleOverrides: [ObjectIdentifier: (style: SKAtomGroupStyleOverride, scale: Double)] = structure.atomTreeController.effectiveStyleOverridesByAtom()
    let hasOverrides: Bool = !styleOverrides.isEmpty
    
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.allSelectedNodes.compactMap{$0.representedObject}
    
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      let numberOfReplicas: Int = structure.cell.totalNumberOfReplicas
      let minR: SIMD3<Int32> = structure.cell.minimumReplica
      let maxR: SIMD3<Int32> = structure.cell.maximumReplica
      
      if periodic.isFractional
      {
        let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}
        var data: [RKInPerInstanceAttributesAtoms] = []
        data.reserveCapacity(numberOfReplicas * atoms.count)
        
        for (asymmetricIndex, asymmetricAtom) in asymmetricAtoms.enumerated()
        {
          let typeIsVisible: Bool = forceFieldSet?[asymmetricAtom.uniqueForceFieldName]?.isVisible ?? true
          let atomOverride = hasOverrides ? styleOverrides[ObjectIdentifier(asymmetricAtom)] : nil
          let metrics = resolvedAtomStyleMetrics(for: asymmetricAtom, override: atomOverride, structure: structure, hasOverrides: hasOverrides, scaleByOccupancy: false)
          let displacement: SIMD3<Double> = structure.cell.convertToFractional(asymmetricAtom.displacement)
          let images: [SIMD3<Double>] = periodic.spaceGroup.listOfSymmetricPositions(asymmetricAtom.position + displacement)
          
          for image in images
          {
            let pos: SIMD3<Double> = SIMD3<Double>.flip(v: fract(image), flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
            for k1 in Int(minR.x)...Int(maxR.x)
            {
              for k2 in Int(minR.y)...Int(maxR.y)
              {
                for k3 in Int(minR.z)...Int(maxR.z)
                {
                  let fractionalPosition: SIMD3<Double> = SIMD3<Double>(x: pos.x + Double(k1), y: pos.y + Double(k2), z: pos.z + Double(k3)) + structure.cell.contentShift
                  let cartesianPosition: SIMD3<Double> = structure.cell.convertToCartesian(fractionalPosition)
                  
                  let w: Double = (metrics.visibleByStyle && typeIsVisible && asymmetricAtom.isVisible && asymmetricAtom.isVisibleEnabled && asymmetricAtom.symmetryType != .container) ? 1.0 : -1.0
                  let atomPosition: SIMD4<Float> = SIMD4<Float>(x: Float(cartesianPosition.x), y: Float(cartesianPosition.y), z: Float(cartesianPosition.z), w: Float(w))
                  let radius: Double = metrics.instanceRadius
                  let color: SIMD4<Float> = SIMD4<Float>(color: asymmetricAtom.color)
                  
                  data.append(RKInPerInstanceAttributesAtoms(position: atomPosition, ambient: color, diffuse: color, specular: SIMD4<Float>(color: structure.atomSpecularColor), scale: Float(radius), tag: UInt32(asymmetricIndex)))
                }
              }
            }
          }
        }
        return data
      }
      else
      {
        let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
        var data: [RKInPerInstanceAttributesAtoms] = [RKInPerInstanceAttributesAtoms](repeating: RKInPerInstanceAttributesAtoms(), count: numberOfReplicas * atoms.count)
        var index: Int = 0
        
        for (asymmetricIndex, asymmetricAtom) in asymmetricAtoms.enumerated()
        {
          let typeIsVisible: Bool = forceFieldSet?[asymmetricAtom.uniqueForceFieldName]?.isVisible ?? true
          let atomOverride = hasOverrides ? styleOverrides[ObjectIdentifier(asymmetricAtom)] : nil
          let metrics = resolvedAtomStyleMetrics(for: asymmetricAtom, override: atomOverride, structure: structure, hasOverrides: hasOverrides, scaleByOccupancy: scaleByOccupancy)
          let copies: [SKAtomCopy] = asymmetricAtom.copies.filter{$0.type == .copy}
          for copy in copies
          {
            let pos: SIMD3<Double> = copy.position + asymmetricAtom.displacement + structure.cell.contentShift
            for k1 in Int(minR.x)...Int(maxR.x)
            {
              for k2 in Int(minR.y)...Int(maxR.y)
              {
                for k3 in Int(minR.z)...Int(maxR.z)
                {
                  let cartesianPosition: SIMD3<Double> = pos + structure.cell.unitCell * SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3))
                  let parent: SKAsymmetricAtom = copy.asymmetricParentAtom
                  let w: Double = (metrics.visibleByStyle && typeIsVisible && parent.isVisible && parent.isVisibleEnabled && asymmetricAtom.symmetryType != .container) ? 1.0 : -1.0
                  let atomPosition: SIMD4<Float> = SIMD4<Float>(x: Float(cartesianPosition.x), y: Float(cartesianPosition.y), z: Float(cartesianPosition.z), w: Float(w))
                  let radius: Double = metrics.instanceRadius
                  let color: SIMD4<Float> = SIMD4<Float>(color: parent.color)
                  
                  data[index] = RKInPerInstanceAttributesAtoms(position: atomPosition, ambient: color, diffuse: color, specular: SIMD4<Float>(color: structure.atomSpecularColor), scale: Float(radius), tag: UInt32(asymmetricIndex))
                  index += 1
                }
              }
            }
          }
        }
        return data
      }
    }
    else
    {
      let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
      var data: [RKInPerInstanceAttributesAtoms] = [RKInPerInstanceAttributesAtoms](repeating: RKInPerInstanceAttributesAtoms(), count: atoms.count)
      var index: Int = 0
      
      for (asymmetricIndex, asymmetricAtom) in asymmetricAtoms.enumerated()
      {
        let typeIsVisible: Bool = forceFieldSet?[asymmetricAtom.uniqueForceFieldName]?.isVisible ?? true
        let atomOverride = hasOverrides ? styleOverrides[ObjectIdentifier(asymmetricAtom)] : nil
        let metrics = resolvedAtomStyleMetrics(for: asymmetricAtom, override: atomOverride, structure: structure, hasOverrides: hasOverrides, scaleByOccupancy: false)
        let copies: [SKAtomCopy] = asymmetricAtom.copies.filter{$0.type == .copy}
        for copy in copies
        {
          let cartesianPosition: SIMD3<Double> = copy.position + asymmetricAtom.displacement + structure.cell.contentShift
          let parent: SKAsymmetricAtom = copy.asymmetricParentAtom
          let w: Double = (metrics.visibleByStyle && typeIsVisible && parent.isVisible && parent.isVisibleEnabled && asymmetricAtom.symmetryType != .container) ? 1.0 : -1.0
          let atomPosition: SIMD4<Float> = SIMD4<Float>(x: Float(cartesianPosition.x), y: Float(cartesianPosition.y), z: Float(cartesianPosition.z), w: Float(w))
          let radius: Double = metrics.instanceRadius
          let color: SIMD4<Float> = SIMD4<Float>(color: parent.color)
          
          data[index] = RKInPerInstanceAttributesAtoms(position: atomPosition, ambient: color, diffuse: color, specular: SIMD4<Float>(color: structure.atomSpecularColor), scale: Float(radius), tag: UInt32(asymmetricIndex))
          index += 1
        }
      }
      return data
    }
  }
  
  // MARK: - Unit Cell Wireframe Render Buffers
  
  public static func renderUnitCellSpheres(for cell: SKCell) -> [RKInPerInstanceAttributesAtoms]
  {
    var data: [RKInPerInstanceAttributesAtoms] = []
    let boundingBoxWidths: SIMD3<Double> = cell.boundingBox.widths
    let scale: Double = 0.0025 * max(boundingBoxWidths.x, boundingBoxWidths.y, boundingBoxWidths.z)
    let white: SIMD4<Float> = SIMD4<Float>(1.0, 1.0, 1.0, 1.0)
    
    for k1 in cell.minimumReplica.x...(cell.maximumReplica.x + 1)
    {
      for k2 in cell.minimumReplica.y...(cell.maximumReplica.y + 1)
      {
        for k3 in cell.minimumReplica.z...(cell.maximumReplica.z + 1)
        {
          let cartesianPosition: SIMD3<Double> = cell.convertToCartesian(SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3)))
          let spherePosition: SIMD4<Float> = SIMD4<Float>(x: Float(cartesianPosition.x), y: Float(cartesianPosition.y), z: Float(cartesianPosition.z), w: 1.0)
          data.append(RKInPerInstanceAttributesAtoms(position: spherePosition, ambient: white, diffuse: white, specular: white, scale: Float(scale), tag: 0))
        }
      }
    }
    return data
  }
  
  public static func renderUnitCellCylinders(for cell: SKCell) -> [RKInPerInstanceAttributesBonds]
  {
    var data: [RKInPerInstanceAttributesBonds] = []
    let white: SIMD4<Float> = SIMD4<Float>(1.0, 1.0, 1.0, 1.0)
    let boundingBoxWidths: SIMD3<Double> = cell.boundingBox.widths
    let scale: Float = Float(0.0025 * max(boundingBoxWidths.x, boundingBoxWidths.y, boundingBoxWidths.z))
    let scaleVec: SIMD4<Float> = SIMD4<Float>(x: scale, y: 1.0, z: scale, w: 1.0)
    
    for k1 in cell.minimumReplica.x...(cell.maximumReplica.x + 1)
    {
      for k2 in cell.minimumReplica.y...(cell.maximumReplica.y + 1)
      {
        for k3 in cell.minimumReplica.z...(cell.maximumReplica.z + 1)
        {
          let pos1: SIMD3<Double> = cell.convertToCartesian(SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3)))
          let p1: SIMD4<Float> = SIMD4<Float>(x: Float(pos1.x), y: Float(pos1.y), z: Float(pos1.z), w: 1.0)
          
          if k1 <= cell.maximumReplica[0]
          {
            let pos2: SIMD3<Double> = cell.convertToCartesian(SIMD3<Double>(x: Double(k1 + 1), y: Double(k2), z: Double(k3)))
            data.append(RKInPerInstanceAttributesBonds(position1: p1, position2: SIMD4<Float>(x: pos2.x, y: pos2.y, z: pos2.z, w: 1.0), color1: white, color2: white, scale: scaleVec, tag: 0, type: 0))
          }
          if k2 <= cell.maximumReplica[1]
          {
            let pos2: SIMD3<Double> = cell.convertToCartesian(SIMD3<Double>(x: Double(k1), y: Double(k2 + 1), z: Double(k3)))
            data.append(RKInPerInstanceAttributesBonds(position1: p1, position2: SIMD4<Float>(x: pos2.x, y: pos2.y, z: pos2.z, w: 1.0), color1: white, color2: white, scale: scaleVec, tag: 0, type: 0))
          }
          if k3 <= cell.maximumReplica[2]
          {
            let pos2: SIMD3<Double> = cell.convertToCartesian(SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3 + 1)))
            data.append(RKInPerInstanceAttributesBonds(position1: p1, position2: SIMD4<Float>(x: pos2.x, y: pos2.y, z: pos2.z, w: 1.0), color1: white, color2: white, scale: scaleVec, tag: 0, type: 0))
          }
        }
      }
    }
    return data
  }
  
  // MARK: - Atom Text Annotations
  
  public static func atomTextData(for structure: Structure) -> [RKInPerInstanceAttributesText]
  {
    var data: [RKInPerInstanceAttributesText] = []
    let fontAtlas: RKFontAtlas = RKCachedFontAtlas.shared.fontAtlas(for: structure.atomTextFont)
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    
    func labelText(for copy: SKAtomCopy) -> String
    {
      switch structure.atomTextType
      {
      case .none:
        return ""
      case .displayName:
        return String(copy.asymmetricParentAtom.displayName)
      case .identifier:
        return String(copy.tag)
      case .chemicalElement:
        return PredefinedElements.sharedInstance.elementSet[copy.asymmetricParentAtom.elementIdentifier].chemicalSymbol
      case .forceFieldType:
        return copy.asymmetricParentAtom.uniqueForceFieldName
      case .position:
        return "(\(copy.position.x),\(copy.position.y),\(copy.position.z))"
      case .charge:
        return String(copy.asymmetricParentAtom.charge)
      }
    }
    
    let forceFieldSets: SKForceFieldSets? = DocumentContext.forceFieldSets
    let forceFieldSet: SKForceFieldSet? = forceFieldSets?[structure.atomForceFieldIdentifier]
    
    let styleOverrides: [ObjectIdentifier: (style: SKAtomGroupStyleOverride, scale: Double)] = structure.atomTreeController.effectiveStyleOverridesByAtom()
    let hasOverrides: Bool = !styleOverrides.isEmpty
    
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      let minR: SIMD3<Int32> = structure.cell.minimumReplica
      let maxR: SIMD3<Int32> = structure.cell.maximumReplica
      
      for asymmetricAtom in asymmetricAtoms
      {
        let typeIsVisible: Bool = forceFieldSet?[asymmetricAtom.uniqueForceFieldName]?.isVisible ?? true
        let atomOverride = hasOverrides ? styleOverrides[ObjectIdentifier(asymmetricAtom)] : nil
        let metrics = resolvedAtomStyleMetrics(for: asymmetricAtom, override: atomOverride, structure: structure, hasOverrides: hasOverrides, scaleByOccupancy: false)
        for copy in asymmetricAtom.copies where copy.type == .copy
        {
          let pos: SIMD3<Double> = periodic.isFractional
            ? SIMD3<Double>.flip(v: copy.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
            : copy.position
          let w: Float = (metrics.visibleByStyle && typeIsVisible && asymmetricAtom.isVisible && asymmetricAtom.isVisibleEnabled && asymmetricAtom.symmetryType != .container) ? 1.0 : -1.0
          let radius: Float = Float(metrics.instanceRadius)
          let text: String = labelText(for: copy)
          
          for k1 in Int(minR.x)...Int(maxR.x)
          {
            for k2 in Int(minR.y)...Int(maxR.y)
            {
              for k3 in Int(minR.z)...Int(maxR.z)
              {
                let replica: SIMD3<Double> = SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3))
                let cartesianPosition: SIMD3<Double> = periodic.isFractional
                  ? structure.cell.convertToCartesian(pos + replica + structure.cell.contentShift)
                  : pos + structure.cell.unitCell * replica + structure.cell.contentShift
                let atomPosition: SIMD4<Float> = SIMD4<Float>(x: Float(cartesianPosition.x), y: Float(cartesianPosition.y), z: Float(cartesianPosition.z), w: w)
                data += fontAtlas.buildMeshWithString(position: atomPosition, scale: SIMD4<Float>(radius, radius, radius, 1.0), text: text, alignment: structure.atomTextAlignment)
              }
            }
          }
        }
      }
    }
    else
    {
      for asymmetricAtom in asymmetricAtoms
      {
        let typeIsVisible: Bool = forceFieldSet?[asymmetricAtom.uniqueForceFieldName]?.isVisible ?? true
        let atomOverride = hasOverrides ? styleOverrides[ObjectIdentifier(asymmetricAtom)] : nil
        let metrics = resolvedAtomStyleMetrics(for: asymmetricAtom, override: atomOverride, structure: structure, hasOverrides: hasOverrides, scaleByOccupancy: false)
        for copy in asymmetricAtom.copies where copy.type == .copy
        {
          let pos: SIMD3<Double> = copy.position + structure.cell.contentShift
          let w: Float = (metrics.visibleByStyle && typeIsVisible && asymmetricAtom.isVisible && asymmetricAtom.isVisibleEnabled && asymmetricAtom.symmetryType != .container) ? 1.0 : -1.0
          let atomPosition: SIMD4<Float> = SIMD4<Float>(x: Float(pos.x), y: Float(pos.y), z: Float(pos.z), w: w)
          let radius: Float = Float(metrics.instanceRadius)
          let text: String = labelText(for: copy)
          data += fontAtlas.buildMeshWithString(position: atomPosition, scale: SIMD4<Float>(radius, radius, radius, 1.0), text: text, alignment: structure.atomTextAlignment)
        }
      }
    }
    return data
  }
  
  // MARK: - Spatial Filtering (Marquee / Selection)
  
  public static func filterCartesianAtomPositions(for structure: Structure, _ filter: (SIMD3<Double>) -> Bool) -> IndexSet
  {
    let forceFieldSets: SKForceFieldSets? = DocumentContext.forceFieldSets
    let forceFieldSet: SKForceFieldSet? = forceFieldSets?[structure.atomForceFieldIdentifier]
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    let rotationMatrix: double4x4 = double4x4(transformation: double4x4(simd_quatd: structure.orientation), aroundPoint: structure.cell.boundingBox.center)
    
    var data: IndexSet = IndexSet()
    
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      let minR: SIMD3<Int32> = structure.cell.minimumReplica
      let maxR: SIMD3<Int32> = structure.cell.maximumReplica
      
      for (asymmetricIndex, asymmetricAtom) in asymmetricAtoms.enumerated()
      {
        let typeIsVisible: Bool = forceFieldSet?[asymmetricAtom.uniqueForceFieldName]?.isVisible ?? true
        guard typeIsVisible && asymmetricAtom.isVisible && asymmetricAtom.isVisibleEnabled else { continue }
        
        for copy in asymmetricAtom.copies where copy.type == .copy
        {
          let basePos: SIMD3<Double> = periodic.isFractional
            ? SIMD3<Double>.flip(v: copy.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
            : copy.position
          
          for k1 in Int(minR.x)...Int(maxR.x)
          {
            for k2 in Int(minR.y)...Int(maxR.y)
            {
              for k3 in Int(minR.z)...Int(maxR.z)
              {
                let replica: SIMD3<Double> = SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3))
                let cartesianPosition: SIMD3<Double> = periodic.isFractional
                  ? structure.cell.convertToCartesian(basePos + replica + structure.cell.contentShift)
                  : basePos + structure.cell.unitCell * replica + structure.cell.contentShift
                let rotated: SIMD4<Double> = rotationMatrix * SIMD4<Double>(x: cartesianPosition.x, y: cartesianPosition.y, z: cartesianPosition.z, w: 1.0)
                let absoluteCartesianPosition: SIMD3<Double> = SIMD3<Double>(rotated.x, rotated.y, rotated.z) + structure.origin
                
                if filter(absoluteCartesianPosition)
                {
                  data.insert(asymmetricIndex)
                }
              }
            }
          }
        }
      }
    }
    else
    {
      for (asymmetricIndex, asymmetricAtom) in asymmetricAtoms.enumerated()
      {
        let typeIsVisible: Bool = forceFieldSet?[asymmetricAtom.uniqueForceFieldName]?.isVisible ?? true
        guard typeIsVisible && asymmetricAtom.isVisible && asymmetricAtom.isVisibleEnabled else { continue }
        
        for copy in asymmetricAtom.copies where copy.type == .copy
        {
          let pos: SIMD3<Double> = copy.position + structure.cell.contentShift
          let rotated: SIMD4<Double> = rotationMatrix * SIMD4<Double>(x: pos.x, y: pos.y, z: pos.z, w: 1.0)
          let absoluteCartesianPosition: SIMD3<Double> = SIMD3<Double>(rotated.x, rotated.y, rotated.z) + structure.origin
          
          if filter(absoluteCartesianPosition)
          {
            data.insert(asymmetricIndex)
          }
        }
      }
    }
    return data
  }
  
  public static func filterCartesianBondPositions(for structure: Structure, _ filter: (SIMD3<Double>) -> Bool) -> IndexSet
  {
    let forceFieldSets: SKForceFieldSets? = DocumentContext.forceFieldSets
    let forceFieldSet: SKForceFieldSet? = forceFieldSets?[structure.atomForceFieldIdentifier]
    let rotationMatrix: double4x4 = double4x4(transformation: double4x4(simd_quatd: structure.orientation), aroundPoint: structure.cell.boundingBox.center)
    var data: IndexSet = IndexSet()
    
    func testCartesianPoint(_ cartesianPosition: SIMD3<Double>) -> Bool
    {
      let rotated: SIMD4<Double> = rotationMatrix * SIMD4<Double>(x: cartesianPosition.x, y: cartesianPosition.y, z: cartesianPosition.z, w: 1.0)
      let absoluteCartesianPosition: SIMD3<Double> = SIMD3<Double>(rotated.x, rotated.y, rotated.z) + structure.origin
      return filter(absoluteCartesianPosition)
    }
    
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      let minR: SIMD3<Int32> = structure.cell.minimumReplica
      let maxR: SIMD3<Int32> = structure.cell.maximumReplica
      
      for (asymmetricBondIndex, asymmetricBond) in structure.bondSetController.arrangedObjects.enumerated()
      {
        let a1: SKAsymmetricAtom = asymmetricBond.atom1
        let a2: SKAsymmetricAtom = asymmetricBond.atom2
        let typeIsVisible1: Bool = forceFieldSet?[a1.uniqueForceFieldName]?.isVisible ?? true
        let typeIsVisible2: Bool = forceFieldSet?[a2.uniqueForceFieldName]?.isVisible ?? true
        guard asymmetricBond.isVisible && typeIsVisible1 && typeIsVisible2 && a1.isVisible && a1.isVisibleEnabled && a2.isVisible && a2.isVisibleEnabled else { continue }
        
        for bond in asymmetricBond.copies
        {
          if periodic.isFractional && bond.boundaryType == .external
          {
            let p1: SIMD3<Double> = SIMD3<Double>.flip(v: bond.atom1.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
            let p2: SIMD3<Double> = SIMD3<Double>.flip(v: bond.atom2.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
            var dr: SIMD3<Double> = p2 - p1
            dr.x -= rint(dr.x)
            dr.y -= rint(dr.y)
            dr.z -= rint(dr.z)
            let mid1: SIMD3<Double> = p1 + 0.5 * dr
            let mid2: SIMD3<Double> = p2 - 0.5 * dr
            
            for k1 in Int(minR.x)...Int(maxR.x)
            {
              for k2 in Int(minR.y)...Int(maxR.y)
              {
                for k3 in Int(minR.z)...Int(maxR.z)
                {
                  let replica: SIMD3<Double> = SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3))
                  let c1: SIMD3<Double> = structure.cell.convertToCartesian(mid1 + replica + structure.cell.contentShift)
                  let c2: SIMD3<Double> = structure.cell.convertToCartesian(mid2 + replica + structure.cell.contentShift)
                  if testCartesianPoint(c1) || testCartesianPoint(c2)
                  {
                    data.insert(asymmetricBondIndex)
                  }
                }
              }
            }
          }
          else
          {
            let pos: SIMD3<Double>
            if periodic.isFractional
            {
              let p1: SIMD3<Double> = SIMD3<Double>.flip(v: bond.atom1.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
              let p2: SIMD3<Double> = SIMD3<Double>.flip(v: bond.atom2.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
              pos = 0.5 * (p1 + p2)
            }
            else
            {
              pos = 0.5 * (bond.atom1.position + bond.atom2.position)
            }
            
            for k1 in Int(minR.x)...Int(maxR.x)
            {
              for k2 in Int(minR.y)...Int(maxR.y)
              {
                for k3 in Int(minR.z)...Int(maxR.z)
                {
                  let replica: SIMD3<Double> = SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3))
                  let cartesianPosition: SIMD3<Double> = periodic.isFractional
                    ? structure.cell.convertToCartesian(pos + replica + structure.cell.contentShift)
                    : pos + structure.cell.unitCell * replica + structure.cell.contentShift
                  if testCartesianPoint(cartesianPosition)
                  {
                    data.insert(asymmetricBondIndex)
                  }
                }
              }
            }
          }
        }
      }
    }
    else
    {
      for (asymmetricBondIndex, asymmetricBond) in structure.bondSetController.arrangedObjects.enumerated()
      {
        let a1: SKAsymmetricAtom = asymmetricBond.atom1
        let a2: SKAsymmetricAtom = asymmetricBond.atom2
        let typeIsVisible1: Bool = forceFieldSet?[a1.uniqueForceFieldName]?.isVisible ?? true
        let typeIsVisible2: Bool = forceFieldSet?[a2.uniqueForceFieldName]?.isVisible ?? true
        guard asymmetricBond.isVisible && typeIsVisible1 && typeIsVisible2 && a1.isVisible && a1.isVisibleEnabled && a2.isVisible && a2.isVisibleEnabled else { continue }
        
        for bond in asymmetricBond.copies
        {
          let pos: SIMD3<Double> = 0.5 * (bond.atom1.position + bond.atom2.position) + structure.cell.contentShift
          if testCartesianPoint(pos)
          {
            data.insert(asymmetricBondIndex)
          }
        }
      }
    }
    return data
  }
  
  // MARK: - Bounding Box & Cell Wrapper
  
  /// Returns the asymmetric atoms that contribute to visible geometry (visible atoms plus atoms of
  /// visible polymer ribbon residues, excluding invisible HETATM/solvent atoms), falling back to all
  /// atoms if nothing is currently visible.
  private static func boundingBoxAsymmetricAtoms(for structure: Structure, leafNodes: [SKAtomTreeNode]) -> [SKAsymmetricAtom]
  {
    let drawsRibbon: Bool = structure.rkRibbonSource?.drawRibbon == true
    let drawsAtoms: Bool = structure.drawAtoms
    let polymerAtomIDs: Set<ObjectIdentifier> = (drawsRibbon ? structure.polymerRibbon?.backbone.chainAtomIDs : nil) ?? []

    var visible: [SKAsymmetricAtom] = []
    visible.reserveCapacity(leafNodes.count)

    for leaf in leafNodes
    {
      if drawsAtoms && leaf.representedObject.isVisible && leaf.areAllAncestorsVisible
      {
        visible.append(leaf.representedObject)
        continue
      }
      if drawsRibbon && !polymerAtomIDs.isEmpty && polymerAtomIDs.contains(ObjectIdentifier(leaf.representedObject))
      {
        visible.append(leaf.representedObject)
        continue
      }
      if drawsRibbon,
         let residueNode: SKAtomTreeNode = ProteinRibbonSegmentSupport.enclosingResidueGroupNode(for: leaf),
         ProteinRibbonSegmentSupport.enclosingSecondaryStructureSegmentNode(for: residueNode) != nil,
         ProteinRibbonSegmentSupport.isRibbonResidueVisible(residueNode)
      {
        visible.append(leaf.representedObject)
      }
    }

    if !visible.isEmpty
    {
      return visible
    }
    return leafNodes.map { $0.representedObject }
  }

  public static func boundingBox(for structure: Structure) -> SKBoundingBox
  {
    let leafNodes: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    let asymmetricAtoms: [SKAsymmetricAtom] = boundingBoxAsymmetricAtoms(for: structure, leafNodes: leafNodes)
    let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      let minR: SIMD3<Int32> = structure.cell.minimumReplica
      let maxR: SIMD3<Int32> = structure.cell.maximumReplica
      
      if periodic.isFractional
      {
        var minimum: SIMD3<Double> = structure.cell.enclosingBoundingBox.minimum
        var maximum: SIMD3<Double> = structure.cell.enclosingBoundingBox.maximum
        
        for atom in atoms
        {
          let pos: SIMD3<Double> = SIMD3<Double>.flip(v: atom.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
          let radius: Double = (atom.asymmetricParentAtom?.drawRadius ?? 0.0) * structure.atomScaleFactor
          
          for k1 in Int(minR.x)...Int(maxR.x)
          {
            for k2 in Int(minR.y)...Int(maxR.y)
            {
              for k3 in Int(minR.z)...Int(maxR.z)
              {
                let fractionalPosition: SIMD3<Double> = SIMD3<Double>(x: pos.x + Double(k1), y: pos.y + Double(k2), z: pos.z + Double(k3)) + structure.cell.contentShift
                let cartesianPosition: SIMD3<Double> = structure.cell.convertToCartesian(fractionalPosition)
                minimum = min(minimum, cartesianPosition - SIMD3<Double>(repeating: radius))
                maximum = max(maximum, cartesianPosition + SIMD3<Double>(repeating: radius))
              }
            }
          }
        }
        return SKBoundingBox(minimum: minimum, maximum: maximum)
      }
      else
      {
        // When a protein/DNA crystal hides its unit cell and draws its ribbon, the ribbon is built from
        // unwrapped asymmetric-unit coordinates (not unit-cell-wrapped copies), so bound those positions
        // to keep the camera and rotation center aligned with the visible ribbon.
        if !structure.drawUnitCell,
           let ribbonSource: RKRenderRibbonSource = structure.rkRibbonSource,
           ribbonSource.drawRibbon
        {
          if asymmetricAtoms.isEmpty
          {
            return SKBoundingBox(minimum: SIMD3<Double>(0.0, 0.0, 0.0), maximum: SIMD3<Double>(0.0, 0.0, 0.0))
          }
          var minimum: SIMD3<Double> = SIMD3<Double>(repeating: Double.greatestFiniteMagnitude)
          var maximum: SIMD3<Double> = SIMD3<Double>(repeating: -Double.greatestFiniteMagnitude)
          for atom in asymmetricAtoms
          {
            let radius: Double = atom.drawRadius * structure.atomScaleFactor
            let shiftedPosition: SIMD3<Double> = atom.position + structure.cell.contentShift
            minimum = min(minimum, shiftedPosition - SIMD3<Double>(repeating: radius))
            maximum = max(maximum, shiftedPosition + SIMD3<Double>(repeating: radius))
          }
          return SKBoundingBox(minimum: minimum, maximum: maximum)
        }
        
        var minimum: SIMD3<Double> = SIMD3<Double>(repeating: Double.greatestFiniteMagnitude)
        var maximum: SIMD3<Double> = SIMD3<Double>(repeating: -Double.greatestFiniteMagnitude)
        
        for atom in atoms
        {
          let pos: SIMD3<Double> = atom.position
          let radius: Double = (atom.asymmetricParentAtom?.drawRadius ?? 0.0) * structure.atomScaleFactor
          
          for k1 in Int(minR.x)...Int(maxR.x)
          {
            for k2 in Int(minR.y)...Int(maxR.y)
            {
              for k3 in Int(minR.z)...Int(maxR.z)
              {
                let cartesianPosition: SIMD3<Double> = pos + structure.cell.unitCell * SIMD3<Double>(x: Double(k1), y: Double(k2), z: Double(k3)) + structure.cell.contentShift
                minimum = min(minimum, cartesianPosition - SIMD3<Double>(repeating: radius))
                maximum = max(maximum, cartesianPosition + SIMD3<Double>(repeating: radius))
              }
            }
          }
        }
        
        if structure.drawUnitCell
        {
          let cellBoundingBox: SKBoundingBox = structure.cell.enclosingBoundingBox
          minimum = min(minimum, cellBoundingBox.minimum)
          maximum = max(maximum, cellBoundingBox.maximum)
        }
        else if atoms.isEmpty
        {
          return SKBoundingBox(minimum: SIMD3<Double>(0.0, 0.0, 0.0), maximum: SIMD3<Double>(0.0, 0.0, 0.0))
        }
        
        return SKBoundingBox(minimum: minimum, maximum: maximum)
      }
    }
    else
    {
      if atoms.isEmpty
      {
        return SKBoundingBox(minimum: SIMD3<Double>(0.0, 0.0, 0.0), maximum: SIMD3<Double>(0.0, 0.0, 0.0))
      }
      
      var minimum: SIMD3<Double> = SIMD3<Double>(repeating: Double.greatestFiniteMagnitude)
      var maximum: SIMD3<Double> = SIMD3<Double>(repeating: -Double.greatestFiniteMagnitude)
      
      for atom in atoms
      {
        let radius: Double = (atom.asymmetricParentAtom?.drawRadius ?? 0.0) * structure.atomScaleFactor
        let shiftedPosition: SIMD3<Double> = atom.position + structure.cell.contentShift
        minimum = min(minimum, shiftedPosition - SIMD3<Double>(repeating: radius))
        maximum = max(maximum, shiftedPosition + SIMD3<Double>(repeating: radius))
      }
      return SKBoundingBox(minimum: minimum, maximum: maximum)
    }
  }
  
  public static func effectiveCell(for structure: Structure) -> SKCell
  {
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      if !periodic.periodicFollowsDrawUnitCell || structure.drawUnitCell
      {
        return structure.cell
      }
    }
    return SKCell(boundingBox: structure.cell.boundingBox)
  }
  
  // MARK: - Measurements & Coordinates
  
  public static func bondVector(for structure: Structure, pos1: SIMD3<Double>, pos2: SIMD3<Double>) -> SIMD3<Double>
  {
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      if periodic.isFractional
      {
        var ds: SIMD3<Double> = pos2 - pos1
        ds -= floor(ds + SIMD3<Double>(0.5, 0.5, 0.5))
        return structure.cell.unitCell * ds
      }
      else
      {
        return structure.cell.applyUnitCellBoundaryCondition(pos2 - pos1)
      }
    }
    return pos2 - pos1
  }
  
  public static func computeChangedBondLength(for structure: Structure,
                                              pos1: SIMD3<Double>,
                                              pos2: SIMD3<Double>,
                                              isFixed1: Bool3,
                                              isFixed2: Bool3,
                                              to targetLength: Double) -> (SIMD3<Double>, SIMD3<Double>)
  {
    let rawVector: SIMD3<Double> = bondVector(for: structure, pos1: pos1, pos2: pos2)
    let oldBondLength: Double = length(rawVector)
    guard oldBondLength > 1.0e-12 else { return (pos1, pos2) }
    let unitBondVector: SIMD3<Double> = rawVector / oldBondLength
    
    let isAllFixed1: Bool = isFixed1.x && isFixed1.y && isFixed1.z
    let isAllFixed2: Bool = isFixed2.x && isFixed2.y && isFixed2.z
    let isFractional: Bool = structure.periodicDomain?.isFractional ?? false
    
    switch (isAllFixed1, isAllFixed2)
    {
    case (false, false):
      if isFractional
      {
        let newPos1: SIMD3<Double> = structure.cell.convertToFractional(structure.cell.convertToCartesian(pos1) - 0.5 * (targetLength - oldBondLength) * unitBondVector)
        let newPos2: SIMD3<Double> = structure.cell.convertToFractional(structure.cell.convertToCartesian(pos2) + 0.5 * (targetLength - oldBondLength) * unitBondVector)
        return (newPos1, newPos2)
      }
      else
      {
        let newPos1: SIMD3<Double> = pos1 - 0.5 * (targetLength - oldBondLength) * unitBondVector
        let newPos2: SIMD3<Double> = pos2 + 0.5 * (targetLength - oldBondLength) * unitBondVector
        return (newPos1, newPos2)
      }
    case (true, false):
      if isFractional
      {
        let newPos2: SIMD3<Double> = structure.cell.convertToFractional(structure.cell.convertToCartesian(pos1) + targetLength * unitBondVector)
        return (pos1, newPos2)
      }
      else
      {
        return (pos1, pos1 + targetLength * unitBondVector)
      }
    case (false, true):
      if isFractional
      {
        let newPos1: SIMD3<Double> = structure.cell.convertToFractional(structure.cell.convertToCartesian(pos2) - targetLength * unitBondVector)
        return (newPos1, pos2)
      }
      else
      {
        return (pos2 - targetLength * unitBondVector, pos2)
      }
    case (true, true):
      return (pos1, pos2)
    }
  }
  
  public static func absoluteCartesianModelPosition(for structure: Structure, position: SIMD3<Double>, replicaPosition: SIMD3<Int32>) -> SIMD3<Double>
  {
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      let replica: SIMD3<Double> = SIMD3<Double>(x: Double(replicaPosition.x), y: Double(replicaPosition.y), z: Double(replicaPosition.z))
      if periodic.isFractional
      {
        let pos: SIMD3<Double> = SIMD3<Double>.flip(v: position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
        return structure.cell.convertToCartesian(pos + replica + structure.cell.contentShift)
      }
      else
      {
        return position + structure.cell.unitCell * replica + structure.cell.contentShift
      }
    }
    return position + structure.cell.contentShift
  }
  
  public static func absoluteCartesianScenePosition(for structure: Structure, position: SIMD3<Double>, replicaPosition: SIMD3<Int32>) -> SIMD3<Double>
  {
    let rotationMatrix: double4x4 = double4x4(transformation: double4x4(simd_quatd: structure.orientation), aroundPoint: structure.cell.boundingBox.center)
    let modelPosition: SIMD3<Double> = absoluteCartesianModelPosition(for: structure, position: position, replicaPosition: replicaPosition)
    let rotated: SIMD4<Double> = rotationMatrix * SIMD4<Double>(x: modelPosition.x, y: modelPosition.y, z: modelPosition.z, w: 1.0)
    return SIMD3<Double>(rotated.x, rotated.y, rotated.z) + structure.origin
  }
  
  // MARK: - Mechanics (Center of Mass, Inertia Tensor, Translation, Rotation)
  
  public static func centerOfMassOfSelection(for structure: Structure, atoms: [SKAtomCopy]) -> SIMD3<Double>
  {
    guard !atoms.isEmpty else { return SIMD3<Double>(0.0, 0.0, 0.0) }
    
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      var centerOfMassCosTheta: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
      var centerOfMassSinTheta: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
      var centerOfMass: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
      var totalMass: Double = 0.0
      
      for atom in atoms
      {
        let elementIdentifier: Int = atom.asymmetricParentAtom.elementIdentifier
        let mass: Double = PredefinedElements.sharedInstance.elementSet[elementIdentifier].mass
        let fracPos: SIMD3<Double> = periodic.isFractional ? atom.position : structure.cell.convertToFractional(atom.position)
        let angle: SIMD3<Double> = fracPos * 2.0 * Double.pi
        centerOfMassCosTheta += mass * SIMD3<Double>(cos(angle.x), cos(angle.y), cos(angle.z))
        centerOfMassSinTheta += mass * SIMD3<Double>(sin(angle.x), sin(angle.y), sin(angle.z))
        centerOfMass += mass * atom.position
        totalMass += mass
      }
      guard totalMass > 0.0 else { return SIMD3<Double>(0.0, 0.0, 0.0) }
      centerOfMassCosTheta /= totalMass
      centerOfMassSinTheta /= totalMass
      centerOfMass /= totalMass
      
      let comFrac: SIMD3<Double> = SIMD3<Double>((atan2(-centerOfMassSinTheta.x, -centerOfMassCosTheta.x) + Double.pi) / (2.0 * Double.pi),
                                                 (atan2(-centerOfMassSinTheta.y, -centerOfMassCosTheta.y) + Double.pi) / (2.0 * Double.pi),
                                                 (atan2(-centerOfMassSinTheta.z, -centerOfMassCosTheta.z) + Double.pi) / (2.0 * Double.pi))
      let periodicCOM: SIMD3<Double> = structure.cell.convertToCartesian(comFrac)
      if !periodic.isFractional && length_squared(structure.cell.applyFullCellBoundaryCondition(periodicCOM - centerOfMass)) < 1e-6
      {
        return centerOfMass
      }
      return periodicCOM
    }
    else
    {
      var com: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
      var totalMass: Double = 0.0
      for atom in atoms
      {
        let mass: Double = PredefinedElements.sharedInstance.elementSet[atom.asymmetricParentAtom.elementIdentifier].mass
        com += mass * atom.position
        totalMass += mass
      }
      guard totalMass > 0.0 else { return SIMD3<Double>(0.0, 0.0, 0.0) }
      return com / totalMass
    }
  }
  
  public static func matrixOfInertia(for structure: Structure, atoms: [SKAtomCopy]) -> double3x3
  {
    var inertiaMatrix: double3x3 = double3x3()
    let com: SIMD3<Double> = centerOfMassOfSelection(for: structure, atoms: atoms)
    
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      let fracCom: SIMD3<Double> = structure.cell.convertToFractional(com)
      
      for atom in atoms
      {
        let mass: Double = PredefinedElements.sharedInstance.elementSet[atom.asymmetricParentAtom.elementIdentifier].mass
        let fracPos: SIMD3<Double> = periodic.isFractional ? atom.position : structure.cell.convertToFractional(atom.position)
        var ds: SIMD3<Double> = fracPos - fracCom
        ds -= floor(ds + SIMD3<Double>(0.5, 0.5, 0.5))
        let dr: SIMD3<Double> = structure.cell.convertToCartesian(ds)
        accumulateInertia(&inertiaMatrix, mass: mass, dr: dr)
      }
    }
    else
    {
      for atom in atoms
      {
        let mass: Double = PredefinedElements.sharedInstance.elementSet[atom.asymmetricParentAtom.elementIdentifier].mass
        let dr: SIMD3<Double> = atom.position - com
        accumulateInertia(&inertiaMatrix, mass: mass, dr: dr)
      }
    }
    return inertiaMatrix
  }
  
  private static func accumulateInertia(_ m: inout double3x3, mass: Double, dr: SIMD3<Double>)
  {
    m[0][0] += mass * (dr.y * dr.y + dr.z * dr.z)
    m[0][1] -= mass * dr.x * dr.y
    m[0][2] -= mass * dr.x * dr.z
    m[1][0] -= mass * dr.y * dr.x
    m[1][1] += mass * (dr.x * dr.x + dr.z * dr.z)
    m[1][2] -= mass * dr.y * dr.z
    m[2][0] -= mass * dr.z * dr.x
    m[2][1] -= mass * dr.z * dr.y
    m[2][2] += mass * (dr.x * dr.x + dr.y * dr.y)
  }
  
  public static func translatedPositionsSelectionCartesian(for structure: Structure, atoms: [SKAsymmetricAtom], by translation: SIMD3<Double>) -> [SIMD3<Double>]
  {
    if structure.periodicDomain?.isFractional == true
    {
      let fractionalTranslation: SIMD3<Double> = structure.cell.convertToFractional(translation)
      return atoms.map{$0.position + fractionalTranslation}
    }
    return atoms.map{$0.position + translation}
  }
  
  public static func translatedBodyFramePositionsSelectionCartesian(for structure: Structure, atoms: [SKAsymmetricAtom], by shift: SIMD3<Double>) -> [SIMD3<Double>]
  {
    let basis: double3x3 = structure.selectionBodyFixedBasis
    let translation: SIMD3<Double> = basis * shift
    return translatedPositionsSelectionCartesian(for: structure, atoms: atoms, by: translation)
  }
  
  public static func rotatedPositionsSelectionCartesian(for structure: Structure, atoms: [SKAsymmetricAtom], by quaternion: simd_quatd) -> [SIMD3<Double>]
  {
    let rotationMatrix: double3x3 = double3x3(quaternion)
    return rotatedPositions(for: structure, atoms: atoms, rotationMatrix: rotationMatrix)
  }
  
  public static func rotatedBodyFramePositionsSelectionCartesian(for structure: Structure, atoms: [SKAsymmetricAtom], by quaternion: simd_quatd) -> [SIMD3<Double>]
  {
    let basis: double3x3 = structure.selectionBodyFixedBasis
    let rotationMatrix: double3x3 = basis * double3x3(quaternion) * basis.inverse
    return rotatedPositions(for: structure, atoms: atoms, rotationMatrix: rotationMatrix)
  }
  
  private static func rotatedPositions(for structure: Structure, atoms: [SKAsymmetricAtom], rotationMatrix: double3x3) -> [SIMD3<Double>]
  {
    let copies: [SKAtomCopy] = atoms.flatMap{$0.copies}.filter{$0.type == .copy}
    let com: SIMD3<Double> = centerOfMassOfSelection(for: structure, atoms: copies)
    
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      let comFrac: SIMD3<Double> = structure.cell.convertToFractional(com)
      if periodic.isFractional
      {
        return atoms.map { atom in
          var ds: SIMD3<Double> = fract(atom.position) - comFrac
          ds -= floor(ds + SIMD3<Double>(0.5, 0.5, 0.5))
          let rotated: SIMD3<Double> = rotationMatrix * structure.cell.convertToCartesian(ds)
          return fract(structure.cell.convertToFractional(rotated) + comFrac)
        }
      }
      else
      {
        return atoms.map { atom in
          var ds: SIMD3<Double> = structure.cell.convertToFractional(atom.position) - comFrac
          ds -= floor(ds + SIMD3<Double>(0.5, 0.5, 0.5))
          let rotated: SIMD3<Double> = rotationMatrix * structure.cell.convertToCartesian(ds)
          return rotated + com
        }
      }
    }
    else
    {
      return atoms.map { atom in
        return rotationMatrix * (atom.position - com) + com
      }
    }
  }
  
  // MARK: - Bond Search & Paste
  
  public static func computeBonds(for structure: Structure,
                                  cell structureCell: SKCell,
                                  atomList atoms: [SKAtomCopy],
                                  cancelHandler: (() -> Bool) = { return false },
                                  updateHandler: (() -> ()) = {}) -> [SKBondNode]
  {
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      if periodic.isFractional
      {
        return SKBondSearch.bonds(cell: structureCell, atoms: atoms, cancelHandler: cancelHandler, updateHandler: updateHandler)
      }
      else
      {
        return SKBondSearch.bonds(cell: structureCell, cartesianAtoms: atoms, cancelHandler: cancelHandler, updateHandler: updateHandler)
      }
    }
    else
    {
      for atom in atoms
      {
        atom.type = .copy
      }
      return SKBondSearch.bonds(boundingBox: structureCell.boundingBox, atoms: atoms, cancelHandler: cancelHandler, updateHandler: updateHandler)
    }
  }
  
  public static func bonds(for structure: Structure, subset: [SKAsymmetricAtom]) -> [SKBondNode]
  {
    let subsetAtoms: [SKAtomCopy] = subset.flatMap{$0.copies}
    let allAsymmetricAtoms: Set<SKAsymmetricAtom> = Set(structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject})
    let otherAtoms: [SKAtomCopy] = allAsymmetricAtoms.subtracting(subset).flatMap{$0.copies}
    return computeIncrementalBonds(for: structure, primaryAtoms: subsetAtoms, existingAtoms: otherAtoms, resetPrimaryCopyType: true, checkPartialOccupancyOnDuplicate: false)
  }
  
  public static func bonds(for structure: Structure, newAtoms: [SKAtomTreeNode]) -> [SKBondNode]
  {
    let primaryAtoms: [SKAtomCopy] = newAtoms.flatMap { $0.flattenedLeafNodes() }.compactMap { $0.representedObject }.flatMap { $0.copies }
    let existingAtoms: [SKAtomCopy] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}.flatMap{$0.copies}
    let isFractional: Bool = structure.periodicDomain?.isFractional == true
    return computeIncrementalBonds(for: structure, primaryAtoms: primaryAtoms, existingAtoms: existingAtoms, resetPrimaryCopyType: isFractional, checkPartialOccupancyOnDuplicate: isFractional)
  }
  
  private static func computeIncrementalBonds(for structure: Structure,
                                              primaryAtoms: [SKAtomCopy],
                                              existingAtoms: [SKAtomCopy],
                                              resetPrimaryCopyType: Bool,
                                              checkPartialOccupancyOnDuplicate: Bool) -> [SKBondNode]
  {
    var computedBonds: [SKBondNode] = []
    let periodic: PeriodicDomain? = structure.periodicDomain
    let isFractional: Bool = periodic?.isFractional == true
    let cell: SKCell = structure.cell
    
    func cartesianPos(_ copy: SKAtomCopy) -> SIMD3<Double>
    {
      return isFractional ? cell.convertToCartesian(copy.position) : copy.position
    }
    
    for i in 0..<primaryAtoms.count
    {
      if resetPrimaryCopyType
      {
        primaryAtoms[i].type = .copy
      }
      let posA: SIMD3<Double> = cartesianPos(primaryAtoms[i])
      
      for j in (i + 1)..<primaryAtoms.count
      {
        let posB: SIMD3<Double> = cartesianPos(primaryAtoms[j])
        let separationVector: SIMD3<Double> = posA - posB
        let effectiveVector: SIMD3<Double> = periodic != nil ? cell.applyUnitCellBoundaryCondition(separationVector) : separationVector
        let bondCriteria: Double = primaryAtoms[i].asymmetricParentAtom.bondDistanceCriteria + primaryAtoms[j].asymmetricParentAtom.bondDistanceCriteria + 0.4
        let bondLength: Double = length(effectiveVector)
        
        if bondLength < bondCriteria
        {
          if bondLength < 0.1
          {
            if isFractional
            {
              let partialOccupancy: Bool = primaryAtoms[i].asymmetricParentAtom.occupancy < 1.0 || primaryAtoms[j].asymmetricParentAtom.occupancy < 1.0
              if !partialOccupancy &&
                 (primaryAtoms[i].asymmetricIndex != primaryAtoms[j].asymmetricIndex ||
                  primaryAtoms[i].asymmetricParentAtom.elementIdentifier != primaryAtoms[j].asymmetricParentAtom.elementIdentifier)
              {
                primaryAtoms[i].type = .duplicate
              }
            }
            else
            {
              primaryAtoms[i].type = .duplicate
            }
          }
          else if bondLength < 0.8
          {
            // discard as being a bond
          }
          else if periodic?.hasExternalPeriodicBonds == true && length(separationVector) > bondCriteria
          {
            computedBonds.append(SKBondNode(atom1: primaryAtoms[i], atom2: primaryAtoms[j], boundaryType: .external))
          }
          else
          {
            computedBonds.append(SKBondNode(atom1: primaryAtoms[i], atom2: primaryAtoms[j], boundaryType: .internal))
          }
        }
      }
      
      for j in 0..<existingAtoms.count
      {
        let posB: SIMD3<Double> = cartesianPos(existingAtoms[j])
        let separationVector: SIMD3<Double> = posA - posB
        let effectiveVector: SIMD3<Double> = periodic != nil ? cell.applyUnitCellBoundaryCondition(separationVector) : separationVector
        let bondCriteria: Double = primaryAtoms[i].asymmetricParentAtom.bondDistanceCriteria + existingAtoms[j].asymmetricParentAtom.bondDistanceCriteria + 0.4
        let bondLength: Double = length(effectiveVector)
        
        if bondLength < bondCriteria
        {
          if bondLength < 0.1
          {
            if checkPartialOccupancyOnDuplicate
            {
              if !(primaryAtoms[i].asymmetricParentAtom.occupancy < 1.0 || existingAtoms[j].asymmetricParentAtom.occupancy < 1.0) ||
                 (primaryAtoms[i].asymmetricIndex == existingAtoms[j].asymmetricIndex)
              {
                primaryAtoms[i].type = .duplicate
              }
            }
            else
            {
              primaryAtoms[i].type = .duplicate
            }
          }
          else if bondLength < 0.8
          {
            // discard as being a bond
          }
          else if periodic?.hasExternalPeriodicBonds == true && length(separationVector) > bondCriteria
          {
            computedBonds.append(SKBondNode(atom1: primaryAtoms[i], atom2: existingAtoms[j], boundaryType: .external))
          }
          else
          {
            computedBonds.append(SKBondNode(atom1: primaryAtoms[i], atom2: existingAtoms[j], boundaryType: .internal))
          }
        }
      }
    }
    return computedBonds.filter{$0.atom1.type == .copy && $0.atom2.type == .copy}
  }
}
