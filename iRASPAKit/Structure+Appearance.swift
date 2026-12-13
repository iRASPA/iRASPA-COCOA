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

infix operator ==~ : AssignmentPrecedence
fileprivate func ==~ (left: Double, right: Double) -> Bool
{
  return left == nextafter(right, Double.greatestFiniteMagnitude) || left == nextafter(right, -Double.greatestFiniteMagnitude) || left == right
}

extension Structure
{
  // MARK: -
  // MARK: AtomVisualAppearanceViewer protocol redirected functions
  
  public func getRepresentationColorScheme() -> String?
  {
    return self.atomColorSchemeIdentifier
  }
  
  public func setRepresentationColorScheme(colorSet: SKColorSet)
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    setRepresentationColorScheme(colorSet: colorSet, for: asymmetricAtoms)
  }

  public func setRepresentationColorScheme(colorSet: SKColorSet, for asymmetricAtoms: [SKAsymmetricAtom])
  {
    for asymmetricAtom in asymmetricAtoms
    {
      asymmetricAtom.color = resolvedColor(of: asymmetricAtom, colorSet: colorSet)
    }
  }
  
  // a user-set override takes precedence over the color set
  public func resolvedColor(of asymmetricAtom: SKAsymmetricAtom, colorSet: SKColorSet) -> NSColor
  {
    if let colorOverride: NSColor = asymmetricAtom.colorOverride
    {
      return colorOverride
    }
    
    let uniqueForceFieldName: String = asymmetricAtom.uniqueForceFieldName
    let chemicalElement: String = PredefinedElements.sharedInstance.elementSet[asymmetricAtom.elementIdentifier].chemicalSymbol
    
    switch(self.atomColorSchemeOrder)
    {
    case .elementOnly:
      return colorSet[chemicalElement] ?? NSColor.black
    case .forceFieldOnly:
      return colorSet[uniqueForceFieldName] ?? NSColor.black
    case .forceFieldFirst:
      return colorSet[uniqueForceFieldName] ?? colorSet[chemicalElement] ?? NSColor.black
    }
  }

  // sets the user color overrides (nil restores the color-set color) and re-resolves the colors of the atoms
  public func setColorOverrides(_ colorOverrides: [NSColor?], for asymmetricAtoms: [SKAsymmetricAtom], colorSets: SKColorSets)
  {
    for (asymmetricAtom, colorOverride) in zip(asymmetricAtoms, colorOverrides)
    {
      asymmetricAtom.colorOverride = colorOverride
    }
    setRepresentationColorScheme(colorSets: colorSets, for: asymmetricAtoms)
  }

  
  public func setRepresentationColorScheme(scheme: String?, colorSets: SKColorSets)
  {
    if let scheme = scheme
    {
      self.atomColorSchemeIdentifier = scheme
      
      if let colorSet: SKColorSet = colorSets[scheme]
      {
        setRepresentationColorScheme(colorSet: colorSet)
      }
    }
  }
  
  public func setRepresentationColorScheme(colorSets: SKColorSets, for asymmetricAtoms: [SKAsymmetricAtom])
  {
    if let colorSet: SKColorSet = colorSets[self.atomColorSchemeIdentifier]
    {
      setRepresentationColorScheme(colorSet: colorSet, for: asymmetricAtoms)
    }
  }
  
  public func getRepresentationColorOrder() -> SKColorSets.ColorOrder?
  {
      return self.atomColorSchemeOrder
  }
  
  public func setRepresentationColorOrder(order: SKColorSets.ColorOrder?, colorSets: SKColorSets)
  {
    if let order = order
    {
      self.atomColorSchemeOrder = order
      
      let asymmetricAtoms: [SKAsymmetricAtom] = atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
      for asymmetricAtom in asymmetricAtoms
      {
        if let colorSet: SKColorSet = colorSets[self.atomColorSchemeIdentifier]
        {
          asymmetricAtom.color = resolvedColor(of: asymmetricAtom, colorSet: colorSet)
        }
      }
    }
  }
  
  public func applyRepresentationColorOrder(colorSets: SKColorSets)
  {
    setRepresentationColorOrder(order: atomColorSchemeOrder, colorSets: colorSets)
  }
  
  
  
  public func unknownForceFieldNames(forceField: String, forceFieldSets: SKForceFieldSets) -> [String]
  {
    if let forceFieldSet: SKForceFieldSet = forceFieldSets[forceField]
    {
      let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    
      return asymmetricAtoms.map{$0.uniqueForceFieldName}.filter{
      forceFieldSet[$0] == nil}
    }
    return []
  }
  
  public func getRepresentationForceField() -> String?
  {
    return self.atomForceFieldIdentifier
  }
  
  public func setRepresentationForceField(forceField: String?, forceFieldSet: SKForceFieldSet)
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    
    self.setRepresentationForceField(forceField: forceField, forceFieldSet: forceFieldSet, for: asymmetricAtoms)
  }
  
  public func setRepresentationForceField(forceField: String?, forceFieldSet: SKForceFieldSet, for asymmetricAtoms: [SKAsymmetricAtom])
  {
    // Keep the inspector identifier in sync with the applied set. Scene(parser:)
    // uses this overload; without this, open-as-document leaves "Default" in the UI
    // even when TraPPE parameters were applied for zeolites.
    if let forceField = forceField
    {
      self.atomForceFieldIdentifier = forceField
    }
    
    if SKForceFieldSet.isAluminosilicateFamily(forceFieldSet.displayName)
    {
      assignAluminosilicateOxygenTypes(to: asymmetricAtoms)
    }
    else
    {
      for atom in asymmetricAtoms where atom.uniqueForceFieldName == SKForceFieldSet.bridgingAluminumOxygenIdentifier && forceFieldSet[SKForceFieldSet.bridgingAluminumOxygenIdentifier] == nil
      {
        atom.uniqueForceFieldName = "O"
      }
    }
    
    for atom in asymmetricAtoms
    {
      let type: SKForceFieldType? = resolvedForceFieldType(for: atom, in: forceFieldSet)
      atom.potentialParameters = type?.potentialParameters ?? SIMD2<Double>(0.0, 0.0)
      atom.bondDistanceCriteria = type?.userDefinedRadius ?? ((self.atomForceFieldOrder == .forceFieldOnly) ? 1.0 : 0.0)
      if SKForceFieldSet.isAluminosilicateFamily(forceFieldSet.displayName)
      {
        atom.charge = type?.charge ?? 0.0
      }
    }
    
    applyRepresentationDrawRadius(to: asymmetricAtoms)
  }
  
  private func resolvedForceFieldType(for atom: SKAsymmetricAtom, in forceFieldSet: SKForceFieldSet) -> SKForceFieldType?
  {
    let elementString: String = PredefinedElements.sharedInstance.elementSet[atom.elementIdentifier].chemicalSymbol
    switch(self.atomForceFieldOrder)
    {
    case .elementOnly:
      return forceFieldSet[atom.uniqueForceFieldName] ?? forceFieldSet[elementString] ?? SKForceFieldSet.defaultType(symbol: elementString)
    case .forceFieldOnly:
      return forceFieldSet[atom.uniqueForceFieldName] ?? SKForceFieldSet.defaultType(symbol: elementString)
    case .forceFieldFirst:
      return forceFieldSet[atom.uniqueForceFieldName] ?? forceFieldSet[elementString] ?? SKForceFieldSet.defaultType(symbol: elementString)
    }
  }
  
  private func assignAluminosilicateOxygenTypes(to asymmetricAtoms: [SKAsymmetricAtom])
  {
    func fractionalPositions(atomicNumbers: Set<Int>) -> [SIMD3<Double>]
    {
      var result: [SIMD3<Double>] = []
      for atom in asymmetricAtoms where atomicNumbers.contains(atom.elementIdentifier)
      {
        if atom.copies.isEmpty
        {
          result.append(atom.position)
        }
        else
        {
          result.append(contentsOf: atom.copies.map(\.position))
        }
      }
      return result
    }
    
    let tPositions: [SIMD3<Double>] = fractionalPositions(atomicNumbers: SKForceFieldSet.trivalentTAtomAtomicNumbers)
    let unitCell: double3x3 = cell.unitCell
    for atom in asymmetricAtoms where atom.elementIdentifier == 8
    {
      if atom.uniqueForceFieldName != "O" && atom.uniqueForceFieldName != SKForceFieldSet.bridgingAluminumOxygenIdentifier
      {
        continue
      }
      let oxygenPositions: [SIMD3<Double>] = atom.copies.isEmpty ? [atom.position] : atom.copies.map(\.position)
      let bridgesAluminum: Bool = oxygenPositions.contains {
        SKForceFieldSet.isBridgingAluminumOxygen(oxygenFractional: $0, tAtomFractionals: tPositions, unitCell: unitCell)
      }
      atom.uniqueForceFieldName = bridgesAluminum ? SKForceFieldSet.bridgingAluminumOxygenIdentifier : "O"
    }
  }
  
  
  public func setRepresentationForceField(forceField: String?, forceFieldSets: SKForceFieldSets)
  {
    if let forceField = forceField
    {
      self.atomForceFieldIdentifier = forceField
      setRepresentationForceField(forceField: forceField, forceFieldSet: forceFieldSets.resolvedSet(named: forceField))
    }
  }
  
  public func setRepresentationForceField(forceField: String?, forceFieldSets: SKForceFieldSets, for asymmetricAtoms: [SKAsymmetricAtom])
  {
    if let forceField = forceField
    {
      self.atomForceFieldIdentifier = forceField
      setRepresentationForceField(forceField: forceField, forceFieldSet: forceFieldSets.resolvedSet(named: forceField), for: asymmetricAtoms)
    }
  }
  
  public func getRepresentationForceFieldOrder() -> SKForceFieldSets.ForceFieldOrder?
  {
    return self.atomForceFieldOrder
  }
  
  public func setRepresentationForceFieldOrder(order: SKForceFieldSets.ForceFieldOrder?, forceFieldSet: SKForceFieldSet)
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
        
    switch(self.atomForceFieldOrder)
    {
      case .elementOnly:
        asymmetricAtoms.forEach{$0.potentialParameters = forceFieldSet[PredefinedElements.sharedInstance.elementSet[$0.elementIdentifier].chemicalSymbol]?.potentialParameters ?? SIMD2<Double>(0.0,0.0)}
      case .forceFieldOnly:
        asymmetricAtoms.forEach{$0.potentialParameters = forceFieldSet[$0.uniqueForceFieldName]?.potentialParameters ?? SIMD2<Double>(0.0,0.0)}
      case .forceFieldFirst:
        asymmetricAtoms.forEach{$0.potentialParameters = forceFieldSet[$0.uniqueForceFieldName]?.potentialParameters ?? forceFieldSet[PredefinedElements.sharedInstance.elementSet[$0.elementIdentifier].chemicalSymbol]?.potentialParameters ?? SIMD2<Double>(0.0,0.0)}
    }
    asymmetricAtoms.forEach { atom in
      if SKForceFieldSet.isAluminosilicateFamily(forceFieldSet.displayName),
         let type = resolvedForceFieldType(for: atom, in: forceFieldSet)
      {
        atom.charge = type.charge
      }
    }
    if atomRepresentationType == .forcefield
    {
      applyRepresentationDrawRadius(to: asymmetricAtoms)
    }
  }
  
  
  public func containsOnlySolventAtoms() -> Bool
  {
    var anyAtom: Bool = false
    for node in atomTreeController.flattenedLeafNodes()
    {
      if !node.representedObject.solvent {return false}
      anyAtom = true
    }
    return anyAtom
  }
  
  public func setBondScaleFactor(_ value: Double)
  {
    bondScaleFactor = value
    if atomRepresentationType == .unity
    {
      for node in atomTreeController.flattenedLeafNodes()
      {
        node.representedObject.drawRadius = value
      }
    }
  }
  
  public func setRepresentationForceFieldOrder(order: SKForceFieldSets.ForceFieldOrder?, forceFieldSets: SKForceFieldSets)
  {
    if let order = order
    {
      self.atomForceFieldOrder = order
      setRepresentationForceFieldOrder(order: order, forceFieldSet: forceFieldSets.resolvedSet(named: self.atomForceFieldIdentifier))
    }
  }
  
  
  public func applyRepresentationForceField(forceFieldSets: SKForceFieldSets)
  {
    setRepresentationForceField(forceField: atomForceFieldIdentifier, forceFieldSets: forceFieldSets)
  }
  
  public func getRepresentationStyle() -> Structure.RepresentationStyle?
  {
    return atomRepresentationStyle
  }
  
  public func setRepresentationStyle(style: Structure.RepresentationStyle?)
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    self.setRepresentationStyle(style: style, for: asymmetricAtoms)
  }
  
  public func applyRepresentationStyle()
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    self.setRepresentationStyle(style: atomRepresentationStyle, for: asymmetricAtoms)
  }
  
  /// Fancy-style lighting and AO settings used for VDW atoms, without changing draw flags or representation type.
  public func applyFancyAmbientOcclusionLighting()
  {
    atomRepresentationStyle = .fancy
    atomAmbientOcclusion = true
    atomHDR = false
    atomHue = 1.0
    atomSaturation = 0.5
    atomValue = 1.0
    atomAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    atomSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    atomAmbientIntensity = 1.0
    atomDiffuseIntensity = 0.0
    atomSpecularIntensity = 0.2
    atomShininess = 4.0
  }
  
  public func setRepresentationStyle(style: Structure.RepresentationStyle?, for asymmetricAtoms: [SKAsymmetricAtom])
  {
    if let style = style
    {
      atomRepresentationStyle = style
      let preserveAtomBondVisibility: Bool = (self.proteinRibbon != nil)

      // QuteMol is the style of Tarini, Cignoni and Montani, which pairs occlusion with both of their
      // cues; Fancy is the same material without them, and the remaining named styles are plainly lit
      // and take none either. A custom style is left alone, its cueing being whatever the user set by
      // hand. The recheck reads the cueing back, so switching the cues off by hand turns QuteMol into
      // Fancy, and switching them on turns Fancy into QuteMol.
      if style != .custom
      {
        self.atomEdgeCueing = (style == .quteMol) ? .contoursAndHalos : .off
      }
      
      switch(atomRepresentationStyle)
      {
      case .custom:
        break
      case .default:
        if !preserveAtomBondVisibility
        {
          self.drawAtoms = true
        }
        self.atomAmbientOcclusion = false
        self.atomScaleFactor = 0.7
        self.atomHue = 1.0
        self.atomSaturation = 1.0
        self.atomValue = 1.0
        self.atomAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.atomSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.atomHDR = true
        self.atomHDRExposure = 1.5
        self.atomAmbientIntensity = 0.2
        self.atomDiffuseIntensity = 1.0
        self.atomSpecularIntensity = 1.0
        self.atomShininess = 6.0
        self.atomColorSchemeIdentifier = SKColorSets.ColorScheme.jmol.rawValue
        self.atomColorSchemeOrder = .elementOnly
        
        if !preserveAtomBondVisibility
        {
          self.drawBonds = true
        }
        self.bondAmbientOcclusion = false
        self.bondColorMode = .uniform
        self.bondScaleFactor = 0.15
        self.bondAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.bondDiffuseColor = NSColor(red: 0.8, green: 0.8, blue: 0.8, alpha: 1.0)
        self.bondSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.bondAmbientIntensity = 0.35
        self.bondDiffuseIntensity = 1.0
        self.bondSpecularIntensity = 1.0
        self.bondShininess = 4.0
        self.bondHDR = true
        self.bondHDRExposure = 1.5
        self.bondHue = 1.0
        self.bondSaturation = 1.0
        self.bondValue = 1.0
        
        self.atomSelectionStyle = .WorleyNoise3D
        self.atomSelectionScaling = 1.0
        self.atomSelectionIntensity = 0.7
        self.atomSelectionStripesDensity = 0.25
        self.atomSelectionStripesFrequency = 12.0
        
        self.bondSelectionStyle = .WorleyNoise3D
        self.bondSelectionScaling = 1.0
        self.bondSelectionIntensity = 0.7
        self.bondSelectionStripesDensity = 0.25
        self.bondSelectionStripesFrequency = 12.0
        
        self.setRepresentationType(type: .sticks_and_balls)
      case .fancy, .quteMol:
        if !preserveAtomBondVisibility
        {
          self.drawAtoms = true
        }
        self.atomAmbientOcclusion = true
        self.atomHue = 1.0
        self.atomScaleFactor = 1.0
        self.atomSaturation = 0.5
        self.atomValue = 1.0
        self.atomAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.atomSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.atomHDR = false
        self.atomAmbientIntensity = 1.0
        self.atomDiffuseIntensity = 0.0
        self.atomSpecularIntensity = 0.2
        self.atomShininess = 4.0
        self.atomScaleFactor = 1.0
        self.atomColorSchemeIdentifier = SKColorSets.ColorScheme.rasmol.rawValue
        self.atomColorSchemeOrder = .elementOnly
        
        if !preserveAtomBondVisibility
        {
          self.drawBonds = false
        }
        // the style asks for occlusion on the atoms, so the bonds get it as well for the times the bonds
        // are kept visible; it is the only style that occludes anything
        self.bondAmbientOcclusion = true
        
        self.atomSelectionStyle = .WorleyNoise3D
        self.atomSelectionScaling = 1.0
        self.atomSelectionIntensity = 0.4
        self.atomSelectionStripesDensity = 0.25
        self.atomSelectionStripesFrequency = 12.0
        
        self.bondSelectionStyle = .WorleyNoise3D
        self.bondSelectionScaling = 1.0
        self.bondSelectionIntensity = 0.4
        self.bondSelectionStripesDensity = 0.25
        self.bondSelectionStripesFrequency = 12.0
        
        self.setRepresentationType(type: .vdw)
      case .licorice:
        if !preserveAtomBondVisibility
        {
          self.drawAtoms = true
        }
        self.atomAmbientOcclusion = false
        self.atomHue = 1.0
        self.atomSaturation = 1.0
        self.atomValue = 1.0
        self.atomAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.atomSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.atomAmbientIntensity = 0.1
        self.atomDiffuseIntensity = 1.0
        self.atomSpecularIntensity = 1.0
        self.atomShininess = 4.0
        self.atomHDR = true
        self.atomHDRExposure = 1.5
        self.atomScaleFactor = 1.0
        self.atomColorSchemeIdentifier = SKColorSets.ColorScheme.jmol.rawValue
        self.atomColorSchemeOrder = .elementOnly
        
        if !preserveAtomBondVisibility
        {
          self.drawBonds = true
        }
        self.bondAmbientOcclusion = false
        self.bondColorMode = .split
        self.bondScaleFactor = 0.25
        self.bondAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.bondDiffuseColor = NSColor(red: 0.8, green: 0.8, blue: 0.8, alpha: 1.0)
        self.bondSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        self.bondAmbientIntensity = 0.1
        self.bondDiffuseIntensity = 1.0
        self.bondSpecularIntensity = 1.0
        self.bondShininess = 4.0
        self.bondHDR = true
        self.bondHDRExposure = 1.5
        self.bondSelectionIntensity = 0.5
        self.bondHue = 1.0
        self.bondSaturation = 1.0
        self.bondValue = 1.0
        
        self.atomSelectionStyle = .WorleyNoise3D
        self.atomSelectionScaling = 1.0
        self.atomSelectionIntensity = 0.8
        self.atomSelectionStripesDensity = 0.25
        self.atomSelectionStripesFrequency = 12.0
        
        self.bondSelectionStyle = .WorleyNoise3D
        self.bondSelectionScaling = 1.0
        self.bondSelectionIntensity = 0.8
        self.bondSelectionStripesDensity = 0.25
        self.bondSelectionStripesFrequency = 12.0
        
        self.setRepresentationType(type: .unity)
      case .objects:
        atomAmbientColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        atomSpecularColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        atomAmbientIntensity = 0.1
        atomDiffuseIntensity = 0.6
        atomSpecularIntensity = 0.1
        atomShininess = 4.0
        if !preserveAtomBondVisibility
        {
          drawAtoms = true
        }
        atomScaleFactor = 1.0
        atomColorSchemeIdentifier = SKColorSets.ColorScheme.jmol.rawValue
        atomColorSchemeOrder = .elementOnly
        atomAmbientOcclusion = false
        
        self.setRepresentationType(type: .unity)
      }
    }
    
    
    applyRepresentationDrawRadius(to: asymmetricAtoms)
  }
  
  public func setRepresentationStyle(style: Structure.RepresentationStyle?, colorSets: SKColorSets)
  {
    setRepresentationStyle(style: style)
    if let style = style
    {
      switch(style)
      {
      case .custom:
        break
      case .default:
        self.setRepresentationColorScheme(scheme: SKColorSets.ColorScheme.jmol.rawValue, colorSets: colorSets)
      case .fancy, .quteMol:
        self.setRepresentationColorScheme(scheme: SKColorSets.ColorScheme.rasmol.rawValue, colorSets: colorSets)
      case .licorice:
        self.setRepresentationColorScheme(scheme: SKColorSets.ColorScheme.jmol.rawValue, colorSets: colorSets)
      case .objects:
        self.setRepresentationColorScheme(scheme: SKColorSets.ColorScheme.jmol.rawValue, colorSets: colorSets)
      }
    }
  }
  
  public func recheckRepresentationStyle()
  {
    // every branch of the setter leaves atom and bond visibility alone for proteins, which are
    // normally shown as ribbons rather than as atoms, so the check must not insist on it either
    let preserveAtomBondVisibility: Bool = (self.proteinRibbon != nil)
    let atomsDrawn: Bool = preserveAtomBondVisibility || self.drawAtoms == true
    let bondsDrawn: Bool = preserveAtomBondVisibility || self.drawBonds == true
    let bondsHidden: Bool = preserveAtomBondVisibility || self.drawBonds == false

    if atomsDrawn &&
       (self.atomHue ==~ 1.0) &&
       (self.atomSaturation ==~ 1.0) &&
       (self.atomValue ==~ 1.0) &&
       (abs(self.atomAmbientColor.redComponent - 1.0) < 1e-3) &&
       (abs(self.atomAmbientColor.greenComponent - 1.0) < 1e-3) &&
       (abs(self.atomAmbientColor.blueComponent - 1.0) < 1e-3) &&
       (abs(self.atomAmbientColor.alphaComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.redComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.greenComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.blueComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.alphaComponent - 1.0) < 1e-3) &&
       self.atomHDR == true &&
       (self.atomHDRExposure ==~ 1.5) &&
       self.atomAmbientOcclusion == false &&
       (self.atomAmbientIntensity ==~ 0.2) &&
       (self.atomDiffuseIntensity ==~ 1.0) &&
       (self.atomSpecularIntensity ==~ 1.0) &&
       (self.atomShininess ==~ 6.0) &&
       (self.atomScaleFactor ==~ 0.7) &&
       self.atomRepresentationType == .sticks_and_balls &&
       self.atomColorSchemeIdentifier == SKColorSets.ColorScheme.jmol.rawValue &&
       self.atomColorSchemeOrder == .elementOnly &&
       bondsDrawn &&
       self.bondColorMode == .uniform &&
       (self.bondScaleFactor ==~ 0.15) &&
       self.bondAmbientOcclusion == false &&
       self.bondHDR == true &&
       (self.bondHDRExposure ==~ 1.5) &&
      (abs(self.bondAmbientColor.redComponent - 1.0) < 1e-3) &&
      (abs(self.bondAmbientColor.greenComponent - 1.0) < 1e-3) &&
      (abs(self.bondAmbientColor.blueComponent - 1.0) < 1e-3) &&
      (abs(self.bondAmbientColor.alphaComponent - 1.0) < 1e-3) &&
      (abs(self.bondDiffuseColor.redComponent - 0.8) < 1e-3) &&
      (abs(self.bondDiffuseColor.greenComponent - 0.8) < 1e-3) &&
      (abs(self.bondDiffuseColor.blueComponent - 0.8) < 1e-3) &&
      (abs(self.bondDiffuseColor.alphaComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.redComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.greenComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.blueComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.alphaComponent - 1.0) < 1e-3) &&
       (self.bondAmbientIntensity ==~  0.35) &&
       (self.bondDiffuseIntensity ==~  1.0) &&
       (self.bondSpecularIntensity ==~  1.0) &&
       (self.bondShininess ==~  4.0) &&
       (self.bondHue ==~  1.0) &&
       (self.bondSaturation ==~  1.0) &&
       (self.bondValue ==~  1.0)  &&
      self.atomSelectionStyle == .WorleyNoise3D &&
      (self.atomSelectionScaling ==~ 1.0)  &&
      (self.atomSelectionIntensity ==~ 0.7)  &&
      (self.atomSelectionStripesDensity ==~ 0.25) &&
      (self.atomSelectionStripesFrequency ==~ 12.0) &&
      self.bondSelectionStyle == .WorleyNoise3D &&
      (self.bondSelectionScaling ==~ 1.0) &&
      (self.bondSelectionIntensity ==~ 0.7) &&
      (self.bondSelectionStripesDensity ==~ 0.25) &&
      (self.bondSelectionStripesFrequency ==~ 12.0) &&
      self.atomEdgeCueing == .off
    {
      self.atomRepresentationStyle = .default
    }
    else if (self.atomHue ==~ 1.0) &&
       (self.atomSaturation ==~ 0.5) &&
       (self.atomValue ==~ 1.0) &&
       (abs(self.atomAmbientColor.redComponent - 1.0) < 1e-3) &&
       (abs(self.atomAmbientColor.greenComponent - 1.0) < 1e-3) &&
       (abs(self.atomAmbientColor.blueComponent - 1.0) < 1e-3) &&
       (abs(self.atomAmbientColor.alphaComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.redComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.greenComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.blueComponent - 1.0) < 1e-3) &&
       (abs(self.atomSpecularColor.alphaComponent - 1.0) < 1e-3) &&
       atomsDrawn &&
       bondsHidden &&
       self.atomHDR == false &&
       self.atomAmbientOcclusion == true &&
       self.bondAmbientOcclusion == true &&
       (self.atomAmbientIntensity ==~ 1.0) &&
       (self.atomDiffuseIntensity ==~ 0.0) &&
       (self.atomSpecularIntensity ==~ 0.2) &&
       (self.atomShininess ==~ 4.0) &&
       (self.atomScaleFactor ==~ 1.0) &&
       self.atomRepresentationType == .vdw &&
       self.atomColorSchemeIdentifier == SKColorSets.ColorScheme.rasmol.rawValue &&
       self.atomColorSchemeOrder == .elementOnly &&
      self.atomSelectionStyle == .WorleyNoise3D &&
      (self.atomSelectionScaling ==~ 1.0)  &&
      (self.atomSelectionIntensity ==~ 0.4)  &&
      (self.atomSelectionStripesDensity ==~ 0.25) &&
      (self.atomSelectionStripesFrequency ==~ 12.0) &&
      self.bondSelectionStyle == .WorleyNoise3D &&
      (self.bondSelectionScaling ==~ 1.0) &&
      (self.bondSelectionIntensity ==~ 0.4) &&
      (self.bondSelectionStripesDensity ==~ 0.25) &&
      (self.bondSelectionStripesFrequency ==~ 12.0) &&
      (self.atomEdgeCueing == .off || self.atomEdgeCueing == .contoursAndHalos)
    {
      // Fancy and QuteMol share their material and differ only in the cues, so the cueing is what
      // names them; either cue on its own is a hand-made setting and so stays Custom
      self.atomRepresentationStyle = (self.atomEdgeCueing == .contoursAndHalos) ? .quteMol : .fancy
    }
    else if atomsDrawn &&
      (self.atomHue ==~ 1.0) &&
      (self.atomSaturation ==~ 1.0) &&
      (self.atomValue ==~ 1.0) &&
      self.atomRepresentationType == .unity &&
      self.atomColorSchemeIdentifier == SKColorSets.ColorScheme.jmol.rawValue &&
      self.atomColorSchemeOrder == .elementOnly &&
      (self.atomScaleFactor ==~ 1.0) &&
      self.atomHDR == true &&
      (self.atomHDRExposure ==~ 1.5) &&
      self.atomAmbientOcclusion == false &&
      (self.atomAmbientIntensity ==~ 0.1) &&
      (self.atomDiffuseIntensity ==~ 1.0) &&
      (self.atomSpecularIntensity ==~ 1.0) &&
      (self.atomShininess ==~ 4.0) &&
      bondsDrawn &&
      self.bondColorMode == .split &&
      (self.bondScaleFactor ==~ 0.25) &&
      self.bondAmbientOcclusion == false &&
      self.bondHDR == true &&
      (self.bondHDRExposure ==~ 1.5) &&
      (abs(self.bondAmbientColor.redComponent - 1.0) < 1e-3) &&
      (abs(self.bondAmbientColor.greenComponent - 1.0) < 1e-3) &&
      (abs(self.bondAmbientColor.blueComponent - 1.0) < 1e-3) &&
      (abs(self.bondAmbientColor.alphaComponent - 1.0) < 1e-3) &&
      (abs(self.bondDiffuseColor.redComponent - 0.8) < 1e-3) &&
      (abs(self.bondDiffuseColor.greenComponent - 0.8) < 1e-3) &&
      (abs(self.bondDiffuseColor.blueComponent - 0.8) < 1e-3) &&
      (abs(self.bondDiffuseColor.alphaComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.redComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.greenComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.blueComponent - 1.0) < 1e-3) &&
      (abs(self.bondSpecularColor.alphaComponent - 1.0) < 1e-3) &&
      (self.bondAmbientIntensity ==~  0.1) &&
      (self.bondDiffuseIntensity ==~  1.0) &&
      (self.bondSpecularIntensity ==~  1.0) &&
      (self.bondShininess ==~  4.0) &&
      (self.bondHue ==~  1.0) &&
      (self.bondSaturation ==~  1.0) &&
      (self.bondValue ==~  1.0) &&
      self.atomSelectionStyle == .WorleyNoise3D &&
      (self.atomSelectionScaling ==~ 1.0)  &&
      (self.atomSelectionIntensity ==~ 0.8)  &&
      (self.atomSelectionStripesDensity ==~ 0.25) &&
      (self.atomSelectionStripesFrequency ==~ 12.0) &&
      self.bondSelectionStyle == .WorleyNoise3D &&
      (self.bondSelectionScaling ==~ 1.0) &&
      (self.bondSelectionIntensity ==~ 0.8) &&
      (self.bondSelectionStripesDensity ==~ 0.25) &&
      (self.bondSelectionStripesFrequency ==~ 12.0) &&
      self.atomEdgeCueing == .off
    {
      self.atomRepresentationStyle = .licorice
    }
    else if atomsDrawn &&
      self.atomRepresentationType == .unity &&
      self.atomColorSchemeIdentifier == SKColorSets.ColorScheme.jmol.rawValue &&
      self.atomColorSchemeOrder == .elementOnly &&
      (self.atomScaleFactor ==~ 1.0) &&
      self.atomAmbientOcclusion == false &&
      (self.atomAmbientIntensity ==~ 0.1) &&
      (self.atomDiffuseIntensity ==~ 0.6) &&
      (self.atomSpecularIntensity ==~ 0.1) &&
      (self.atomShininess ==~ 4.0) &&
      self.atomEdgeCueing == .off
    {
      self.atomRepresentationStyle = .objects
    }
    else
    {
      self.atomRepresentationStyle = .custom
    }
  }
  
  
  public func getRepresentationType() -> Structure.RepresentationType?
  {
    return self.atomRepresentationType
  }
  
  public func setRepresentationType(type: Structure.RepresentationType?)
  {
    if let type = type
    {
      self.atomRepresentationType = type
      
      let asymmetricAtoms: [SKAsymmetricAtom] = self.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
      applyRepresentationType(type, to: asymmetricAtoms)
    }
  }
  
  public func setRepresentationType(type: Structure.RepresentationType?, for asymmetricAtoms: [SKAsymmetricAtom])
  {
    if let type = type
    {
      self.atomRepresentationType = type
      applyRepresentationType(type, to: asymmetricAtoms)
    }
  }
  
  public var isUnity: Bool
  {
    return self.atomRepresentationType == .unity
  }
  
  public func drawRadius(elementId: Int) -> Double
  {
    switch(self.atomRepresentationType)
    {
    case .vdw:
      return PredefinedElements.sharedInstance.elementSet[elementId].VDWRadius
    case .sticks_and_balls:
      return PredefinedElements.sharedInstance.elementSet[elementId].covalentRadius
    case .unity:
      return bondScaleFactor
    case .forcefield:
      let symbol: String = PredefinedElements.sharedInstance.elementSet[elementId].chemicalSymbol
      let sigma: Double = SKForceFieldSet.defaultType(symbol: symbol)?.potentialParameters.y ?? 0.0
      return SKGeometricSurface.inflatedRadius(atomSigma: sigma, probeSigma: 0.0)
    }
  }
  
  /// Space-filling force-field atoms use the same bond thickness as van der Waals; Unity is the licorice stick.
  private func applyRepresentationType(_ type: RepresentationType, to atoms: [SKAsymmetricAtom])
  {
    switch type
    {
    case .sticks_and_balls, .vdw, .forcefield:
      bondScaleFactor = 0.15
    case .unity:
      bondScaleFactor = 0.25
    }
    applyRepresentationDrawRadius(to: atoms)
  }
  
  /// Writes each atom's draw radius from the current representation. Forcefield uses half the
  /// atom's Lennard-Jones sigma, matching the geometric surface at vanishing probe size.
  private func applyRepresentationDrawRadius(to atoms: [SKAsymmetricAtom])
  {
    switch atomRepresentationType
    {
    case .vdw:
      atoms.forEach { $0.drawRadius = PredefinedElements.sharedInstance.elementSet[$0.elementIdentifier].VDWRadius }
    case .sticks_and_balls:
      atoms.forEach { $0.drawRadius = PredefinedElements.sharedInstance.elementSet[$0.elementIdentifier].covalentRadius }
    case .unity:
      atoms.forEach { $0.drawRadius = bondScaleFactor }
    case .forcefield:
      atoms.forEach { $0.drawRadius = SKGeometricSurface.inflatedRadius(atomSigma: $0.potentialParameters.y, probeSigma: 0.0) }
    }
  }
  
}
