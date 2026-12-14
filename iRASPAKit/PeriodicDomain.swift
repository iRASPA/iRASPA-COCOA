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
import Metal
import simd
import MathKit
import RenderKit
import SymmetryKit
import SimulationKit
import BinaryCodable

/// Coordinate representation used by a periodic structure.
public enum CoordinateRepresentation: Int, Sendable
{
  /// Positions are stored in fractional cell coordinates `[0, 1)^3` (used by `Crystal`).
  case fractional = 0
  /// Positions are stored in Cartesian Angstrom coordinates (used by `MolecularCrystal`, `ProteinCrystal`, `DNACrystal`).
  case cartesian = 1
}

/// Composed periodic-boundary and crystallographic symmetry domain attached to periodic structures and primitives.
///
/// Replaces duplicated symmetry expansion, cell transformation, and space-group algorithms previously
/// copy-pasted across `Crystal`, `MolecularCrystal`, `ProteinCrystal`, and `DNACrystal`.
public final class PeriodicDomain
{
  /// Owning structure; wired automatically when assigned to `Structure.periodicDomain`.
  public weak var owner: Structure? = nil
  
  public var spaceGroup: SKSpacegroup
  public var coordinateRepresentation: CoordinateRepresentation
  /// When true (e.g. `MolecularCrystal`, `ProteinCrystal`, `DNACrystal`), `periodic` follows `drawUnitCell`.
  /// When false (e.g. `Crystal`, `Crystal*Primitive`), the object is always periodic.
  public var periodicFollowsDrawUnitCell: Bool
  /// When true (e.g. `Crystal`), partial-occupancy atoms are rendered with occupancy-aware scaling/tint if enabled
  /// and external periodic bonds across cell boundaries are generated and clipped at the unit cell.
  public var hasExternalPeriodicBonds: Bool
  
  public var isFractional: Bool
  {
    return coordinateRepresentation == .fractional
  }
  
  public var canRemoveSymmetry: Bool
  {
    return spaceGroup.spaceGroupSetting.number > 1
  }
  
  public init(spaceGroup: SKSpacegroup = SKSpacegroup(HallNumber: 1),
              coordinateRepresentation: CoordinateRepresentation = .fractional,
              periodicFollowsDrawUnitCell: Bool = false,
              hasExternalPeriodicBonds: Bool = true)
  {
    self.spaceGroup = spaceGroup
    self.coordinateRepresentation = coordinateRepresentation
    self.periodicFollowsDrawUnitCell = periodicFollowsDrawUnitCell
    self.hasExternalPeriodicBonds = hasExternalPeriodicBonds
  }
  
  public func copy() -> PeriodicDomain
  {
    return PeriodicDomain(spaceGroup: self.spaceGroup,
                          coordinateRepresentation: self.coordinateRepresentation,
                          periodicFollowsDrawUnitCell: self.periodicFollowsDrawUnitCell,
                          hasExternalPeriodicBonds: self.hasExternalPeriodicBonds)
  }
  
  // MARK: - Symmetry expansion
  
  public func expandSymmetry(on structure: Structure)
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    switch coordinateRepresentation
    {
    case .fractional:
      for asymmetricAtom in asymmetricAtoms
      {
        asymmetricAtom.copies = []
        let images: [SIMD3<Double>] = spaceGroup.listOfSymmetricPositions(asymmetricAtom.position)
        for image in images
        {
          let newAtom: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: asymmetricAtom, position: fract(image))
          newAtom.type = .copy
          asymmetricAtom.copies.append(newAtom)
        }
      }
    case .cartesian:
      let unitCell: double3x3 = structure.cell.unitCell
      let inverseCell: double3x3 = structure.cell.inverseUnitCell
      for asymmetricAtom in asymmetricAtoms
      {
        asymmetricAtom.copies = []
        let fractionalPosition: SIMD3<Double> = inverseCell * asymmetricAtom.position
        let images: [SIMD3<Double>] = spaceGroup.listOfSymmetricPositions(fractionalPosition)
        for image in images
        {
          let cartesianPosition: SIMD3<Double> = unitCell * fract(image)
          let newAtom: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: asymmetricAtom, position: cartesianPosition)
          newAtom.type = .copy
          asymmetricAtom.copies.append(newAtom)
        }
      }
    }
  }
  
  public func expandSymmetry(asymmetricAtom: SKAsymmetricAtom, cell: SKCell)
  {
    switch coordinateRepresentation
    {
    case .fractional:
      let images: [SIMD3<Double>] = spaceGroup.listOfSymmetricPositions(asymmetricAtom.position)
      if asymmetricAtom.copies.count != images.count
      {
        asymmetricAtom.copies = images.map { image in
          let newAtom: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: asymmetricAtom, position: fract(image))
          newAtom.type = .copy
          return newAtom
        }
      }
      else
      {
        for (i, image) in images.enumerated()
        {
          asymmetricAtom.copies[i].type = .copy
          asymmetricAtom.copies[i].position = fract(image)
        }
      }
    case .cartesian:
      let unitCell: double3x3 = cell.unitCell
      let inverseCell: double3x3 = cell.inverseUnitCell
      let fractionalPosition: SIMD3<Double> = fract(inverseCell * asymmetricAtom.position)
      let images: [SIMD3<Double>] = spaceGroup.listOfSymmetricPositions(fractionalPosition)
      if asymmetricAtom.copies.count != images.count
      {
        asymmetricAtom.copies = images.map { image in
          let cartesianPosition: SIMD3<Double> = unitCell * fract(image)
          let newAtom: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: asymmetricAtom, position: cartesianPosition)
          newAtom.type = .copy
          return newAtom
        }
      }
      else
      {
        for (i, image) in images.enumerated()
        {
          asymmetricAtom.copies[i].type = .copy
          asymmetricAtom.copies[i].position = unitCell * fract(image)
        }
      }
    }
  }
  
  // MARK: - Fractional / crystallographic positions
  
  public func crystallographicPositions(of structure: Structure) -> [(SIMD3<Double>, Int, Double)]
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    
    var data: [(SIMD3<Double>, Int, Double)] = [(SIMD3<Double>, Int, Double)](repeating: (SIMD3<Double>(), 0, 0), count: atoms.count)
    switch coordinateRepresentation
    {
    case .fractional:
      for (index, atom) in atoms.enumerated()
      {
        data[index] = (fract(atom.position), atom.asymmetricParentAtom.elementIdentifier, atom.asymmetricParentAtom.occupancy)
      }
    case .cartesian:
      let inverseUnitCell: double3x3 = structure.cell.inverseUnitCell
      for (index, atom) in atoms.enumerated()
      {
        data[index] = (fract(inverseUnitCell * atom.position), atom.asymmetricParentAtom.elementIdentifier, atom.asymmetricParentAtom.occupancy)
      }
    }
    return data
  }
  
  public func atomUnitCellPositions(of structure: Structure) -> [SIMD3<Double>]
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    
    var data: [SIMD3<Double>] = [SIMD3<Double>](repeating: SIMD3<Double>(), count: atoms.count)
    switch coordinateRepresentation
    {
    case .fractional:
      for (index, atom) in atoms.enumerated()
      {
        data[index] = fract(atom.position)
      }
    case .cartesian:
      let inverseUnitCell: double3x3 = structure.cell.inverseUnitCell
      for (index, atom) in atoms.enumerated()
      {
        data[index] = fract(inverseUnitCell * atom.position)
      }
    }
    return data
  }
  
  public func transformToFractionalPosition(of structure: Structure)
  {
    let atoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    for atom in atoms
    {
      atom.position = structure.cell.convertToFractional(atom.position)
      for copy in atom.copies
      {
        copy.position = structure.cell.convertToFractional(copy.position)
      }
    }
  }
  
  // MARK: - Crystallographic transformations
  
  public func flattenedHierarchy(of structure: Structure) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)
  {
    // Clone first so the original tree nodes and their parent/child links stay intact for Undo.
    let cloned: Structure = Structure(clone: structure)
    let atomNodes: [SKAtomTreeNode] = cloned.atomTreeController.flattenedLeafNodes().filter{$0.representedObject.symmetryType == .asymmetric}
    for node in atomNodes
    {
      node.childNodes = []
    }
    let atomTreeController: SKAtomTreeController = SKAtomTreeController(nodes: atomNodes)
    atomTreeController.selectedTreeNodes = []
    atomTreeController.tag()
    let atomBonds: SKBondSetController = cloned.bondSetController
    atomBonds.selectedObjects = []
    atomBonds.tag()
    return (cell: cloned.cell, spaceGroup: self.spaceGroup, atoms: atomTreeController, bonds: atomBonds)
  }
  
  public func removedSymmetry(of structure: Structure) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)
  {
    let cloned: Structure = Structure(clone: structure)
    let atomsWithRemovedSymmetry: SKAtomTreeController = cloned.atomTreeController
    atomsWithRemovedSymmetry.selectedTreeNodes = []
    
    let bonds: [SKBondNode] = cloned.bondSetController.bonds
    
    let atomNodes: [SKAtomTreeNode] = atomsWithRemovedSymmetry.flattenedLeafNodes()
    for atomNode in atomNodes
    {
      atomNode.groupKind = .custom
      let atom: SKAsymmetricAtom = atomNode.representedObject
      
      let copies: [SKAtomCopy] = atom.copies.filter{$0.type == .copy}
      for copy in copies
      {
        let newAtom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: atom.displayName,
                                                         elementId: atom.elementIdentifier,
                                                         uniqueForceFieldName: atom.uniqueForceFieldName,
                                                         position: copy.position,
                                                         charge: atom.charge,
                                                         color: atom.color,
                                                         drawRadius: atom.drawRadius,
                                                         bondDistanceCriteria: atom.bondDistanceCriteria,
                                                         occupancy: atom.occupancy)
        newAtom.colorOverride = atom.colorOverride
        newAtom.symmetryType = .asymmetric
        copy.asymmetricParentAtom = newAtom
        newAtom.copies = [copy]
        
        let child: SKAtomTreeNode = SKAtomTreeNode(representedObject: newAtom)
        child.append(inParent: atomNode)
      }
      atom.copies = []
      atom.symmetryType = .container
    }
    
    // Build SKBondSetController AFTER reassigning copy.asymmetricParentAtom to the new leaf atoms
    let atomBonds: SKBondSetController = SKBondSetController(arrangedObjects: bonds)
    atomBonds.selectedObjects = []
    atomsWithRemovedSymmetry.tag()
    atomBonds.tag()
    
    if SKBuildingBlockAssigner.hasBuildingBlocks(structure.atomTreeController)
    {
      switch coordinateRepresentation
      {
      case .fractional:
        SKBuildingBlockAssigner.assignBuildingBlocks(in: atomsWithRemovedSymmetry, bondSetController: atomBonds, materialType: structure.chemicalMaterialType)
      case .cartesian:
        SKBuildingBlockAssigner.assignBuildingBlocks(in: atomsWithRemovedSymmetry, bondSetController: atomBonds, materialType: structure.chemicalMaterialType, coordinates: .cartesian(structure.cell))
      }
    }
    
    return (cell: cloned.cell, spaceGroup: SKSpacegroup(HallNumber: 1), atoms: atomsWithRemovedSymmetry, bonds: atomBonds)
  }
  
  public func wrapAtomsToCell(of structure: Structure) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)
  {
    let cloned: Structure = Structure(clone: structure)
    cloned.atomTreeController.selectedTreeNodes = []
    cloned.bondSetController.selectedObjects = []
    
    let asymmetricAtoms: [SKAsymmetricAtom] = cloned.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    switch coordinateRepresentation
    {
    case .fractional:
      for asymmetricAtom in asymmetricAtoms
      {
        asymmetricAtom.position = fract(asymmetricAtom.position)
        for copy in asymmetricAtom.copies where copy.type == .copy
        {
          copy.position = fract(copy.position)
        }
      }
    case .cartesian:
      let unitCell: double3x3 = cloned.cell.unitCell
      let inverseUnitCell: double3x3 = cloned.cell.inverseUnitCell
      for asymmetricAtom in asymmetricAtoms
      {
        asymmetricAtom.position = unitCell * fract(inverseUnitCell * asymmetricAtom.position)
        for copy in asymmetricAtom.copies where copy.type == .copy
        {
          copy.position = unitCell * fract(inverseUnitCell * copy.position)
        }
      }
    }
    
    cloned.reComputeBoundingBox()
    cloned.reComputeBonds()
    cloned.atomTreeController.tag()
    cloned.bondSetController.tag()
    
    return (cell: cloned.cell, spaceGroup: cloned.periodicDomain?.spaceGroup ?? self.spaceGroup, atoms: cloned.atomTreeController, bonds: cloned.bondSetController)
  }
  
  public func setSpaceGroup(number: Int, on structure: Structure) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)
  {
    let cloned: Structure = Structure(clone: structure)
    cloned.atomTreeController.selectedTreeNodes = []
    cloned.bondSetController.selectedObjects = []

    let targetSpaceGroup: SKSpacegroup = SKSpacegroup(HallNumber: number)
    let currentSpaceGroup: SKSpacegroup = self.spaceGroup
    let hasAtoms: Bool = !structure.atomTreeController.flattenedLeafNodes().isEmpty

    // When lowering symmetry to an exact subgroup H <= G on a populated crystal, decompose each
    // G-orbit into H-orbits so the unit cell keeps the exact same physical atomic positions.
    if hasAtoms && targetSpaceGroup.isSubgroup(of: currentSpaceGroup)
    {
      let unitCell: double3x3 = cloned.cell.unitCell
      let inverseCell: double3x3 = cloned.cell.inverseUnitCell
      let fractionalMode: Bool = (self.coordinateRepresentation == .fractional)

      let newAtomController: SKAtomTreeController = SKAtomTreeController()
      newAtomController.selectedTreeNodes = []

      func fracEqualsModZ(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Bool
      {
        var d: SIMD3<Double> = a - b
        d -= round(d)
        return max(abs(d.x), max(abs(d.y), abs(d.z))) < 1e-3
      }

      func rebuildNode(_ sourceNode: SKAtomTreeNode, into parentGroup: SKAtomTreeNode?)
      {
        if sourceNode.isGroup
        {
          let groupAtom: SKAsymmetricAtom = SKAsymmetricAtom(atom: sourceNode.representedObject)
          groupAtom.isVisible = sourceNode.representedObject.isVisible
          groupAtom.isVisibleEnabled = sourceNode.representedObject.isVisibleEnabled
          groupAtom.copies = []
          let newGroup: SKAtomTreeNode = SKAtomTreeNode(name: sourceNode.displayName, representedObject: groupAtom, isGroup: true, groupKind: sourceNode.groupKind)
          if let parent: SKAtomTreeNode = parentGroup
          {
            newGroup.append(inParent: parent)
          }
          else
          {
            newAtomController.appendNode(newGroup, atArrangedObjectIndexPath: [])
          }
          for child in sourceNode.childNodes
          {
            rebuildNode(child, into: newGroup)
          }
          return
        }

        let atom: SKAsymmetricAtom = sourceNode.representedObject
        let asymFrac: SIMD3<Double> = fract(fractionalMode ? atom.position : (inverseCell * atom.position))

        // Gather all unique physical positions of this asymmetric atom in [0, 1)^3 (starting with asymFrac)
        var uniqueFracs: [SIMD3<Double>] = [asymFrac]
        let images: [SIMD3<Double>] = currentSpaceGroup.listOfSymmetricPositions(asymFrac)
        for image in images
        {
          let f: SIMD3<Double> = fract(image)
          if !uniqueFracs.contains(where: { fracEqualsModZ($0, f) })
          {
            uniqueFracs.append(f)
          }
        }

        // Partition uniqueFracs into orbits under the target subgroup H
        var remaining: [SIMD3<Double>] = uniqueFracs
        while !remaining.isEmpty
        {
          let seed: SIMD3<Double> = remaining.removeFirst()
          let newAtom: SKAsymmetricAtom = SKAsymmetricAtom(atom: atom)
          newAtom.position = fractionalMode ? seed : (unitCell * seed)
          newAtom.isVisible = atom.isVisible
          newAtom.isVisibleEnabled = atom.isVisibleEnabled
          newAtom.symmetryType = .asymmetric
          newAtom.copies = []

          let orbitH: [SIMD3<Double>] = targetSpaceGroup.listOfSymmetricPositions(seed).map { fract($0) }
          remaining.removeAll { candidate in
            orbitH.contains(where: { fracEqualsModZ($0, candidate) })
          }

          let newNode: SKAtomTreeNode = SKAtomTreeNode(name: sourceNode.displayName, representedObject: newAtom, isGroup: false)
          if let parent: SKAtomTreeNode = parentGroup
          {
            newNode.append(inParent: parent)
          }
          else
          {
            newAtomController.appendNode(newNode, atArrangedObjectIndexPath: [])
          }
        }
      }

      for rootNode in structure.atomTreeController.rootNodes
      {
        rebuildNode(rootNode, into: nil)
      }

      cloned.atomTreeController = newAtomController
      cloned.periodicDomain?.spaceGroup = targetSpaceGroup
      cloned.expandSymmetry()
      cloned.reComputeBoundingBox()
      cloned.reComputeBonds()
      cloned.atomTreeController.tag()
      cloned.bondSetController.tag()
      cloned.invalidatePolyhedraCache()
      return (cell: cloned.cell, spaceGroup: targetSpaceGroup, atoms: cloned.atomTreeController, bonds: cloned.bondSetController)
    }

    cloned.spaceGroupHallNumber = number
    return (cell: cloned.cell, spaceGroup: cloned.periodicDomain?.spaceGroup ?? targetSpaceGroup, atoms: cloned.atomTreeController, bonds: cloned.bondSetController)
  }
  
  public func primitive(of structure: Structure, colorSets: SKColorSets, forceFieldSets: SKForceFieldSets) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)?
  {
    let precision: Double = isFractional ? structure.cell.precision : 1e-2
    guard let primitiveResult: (cell: SKSymmetryCell, primitiveAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)]) = SKSpacegroup.SKFindPrimitive(unitCell: structure.cell.unitCell, atoms: self.crystallographicPositions(of: structure), allowPartialOccupancies: false, symmetryPrecision: precision) else
    {
      return nil
    }
    
    let primitiveCell: SKCell = SKCell(a: primitiveResult.cell.a, b: primitiveResult.cell.b, c: primitiveResult.cell.c, alpha: primitiveResult.cell.alpha, beta: primitiveResult.cell.beta, gamma: primitiveResult.cell.gamma)
    let primitiveSpaceGroup: SKSpacegroup = SKSpacegroup(HallNumber: 1)
    let primitiveAtoms: SKAtomTreeController = SKAtomTreeController()
    primitiveAtoms.selectedTreeNodes = []
    
    let unitCell: double3x3 = primitiveCell.unitCell
    for asymmetricAtom in primitiveResult.primitiveAtoms
    {
      let displayName: String = PredefinedElements.sharedInstance.elementSet[asymmetricAtom.type].chemicalSymbol
      let color: NSColor = colorSets[structure.atomColorSchemeIdentifier]?[displayName] ?? NSColor.black
      let drawRadius: Double = structure.drawRadius(elementId: asymmetricAtom.type)
      let bondDistanceCriteria: Double = forceFieldSets[structure.atomForceFieldIdentifier]?[displayName]?.userDefinedRadius ?? 1.0
      
      let position: SIMD3<Double>
      let copyPosition: SIMD3<Double>
      switch coordinateRepresentation
      {
      case .fractional:
        position = asymmetricAtom.fractionalPosition
        copyPosition = fract(position)
      case .cartesian:
        position = unitCell * asymmetricAtom.fractionalPosition
        copyPosition = position
      }
      
      let atom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: displayName, elementId: asymmetricAtom.type, uniqueForceFieldName: displayName, position: position, charge: 0.0, color: color, drawRadius: drawRadius, bondDistanceCriteria: bondDistanceCriteria, occupancy: asymmetricAtom.occupancy)
      atom.symmetryType = .asymmetric
      let node: SKAtomTreeNode = SKAtomTreeNode(representedObject: atom)
      
      let newAtom: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: atom, position: copyPosition)
      newAtom.type = .copy
      atom.copies.append(newAtom)
      
      primitiveAtoms.appendNode(node, atArrangedObjectIndexPath: [])
    }
    
    let atomList: [SKAtomCopy] = primitiveAtoms.flattenedLeafNodes().compactMap{$0.representedObject}.flatMap{$0.copies}
    let bonds: [SKBondNode] = structure.computeBonds(cell: primitiveCell, atomList: atomList)
    let primitiveBonds: SKBondSetController = SKBondSetController(arrangedObjects: bonds)
    
    primitiveAtoms.tag()
    primitiveBonds.tag()
    
    if SKBuildingBlockAssigner.hasBuildingBlocks(structure.atomTreeController)
    {
      switch coordinateRepresentation
      {
      case .fractional:
        SKBuildingBlockAssigner.assignBuildingBlocks(in: primitiveAtoms, bondSetController: primitiveBonds, materialType: structure.chemicalMaterialType)
      case .cartesian:
        SKBuildingBlockAssigner.assignBuildingBlocks(in: primitiveAtoms, bondSetController: primitiveBonds, materialType: structure.chemicalMaterialType, coordinates: .cartesian(primitiveCell))
      }
    }
    
    return (cell: primitiveCell, spaceGroup: primitiveSpaceGroup, atoms: primitiveAtoms, bonds: primitiveBonds)
  }
  
  public func niggli(of structure: Structure, colorSets: SKColorSets, forceFieldSets: SKForceFieldSets) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)?
  {
    let atomNodes: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes().filter{$0.representedObject.symmetryType == .asymmetric}
    let allowPartialOccupancies: Bool = isFractional ? false : !atomNodes.filter{$0.representedObject.occupancy < 1.0}.isEmpty
    let precision: Double = isFractional ? structure.cell.precision : 1e-2
    
    guard let symmetry: (HallNumber: Int, cell: SKSymmetryCell, asymmetricAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)]) = SKSpacegroup.SKFindNiggli(unitCell: structure.cell.unitCell, atoms: self.crystallographicPositions(of: structure), allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: precision) else
    {
      return nil
    }
    
    let reducedCell: SKCell = SKCell(a: symmetry.cell.a, b: symmetry.cell.b, c: symmetry.cell.c, alpha: symmetry.cell.alpha, beta: symmetry.cell.beta, gamma: symmetry.cell.gamma)
    let reducedSpaceGroup: SKSpacegroup = SKSpacegroup(HallNumber: symmetry.HallNumber)
    let reducedAtoms: SKAtomTreeController = SKAtomTreeController()
    reducedAtoms.selectedTreeNodes = []
    
    for asymmetricAtom in symmetry.asymmetricAtoms
    {
      let displayName: String = PredefinedElements.sharedInstance.elementSet[asymmetricAtom.type].chemicalSymbol
      let color: NSColor = colorSets[structure.atomColorSchemeIdentifier]?[displayName] ?? NSColor.black
      let drawRadius: Double = structure.drawRadius(elementId: asymmetricAtom.type)
      let bondDistanceCriteria: Double = forceFieldSets[structure.atomForceFieldIdentifier]?[displayName]?.userDefinedRadius ?? 1.0
      
      let atom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: displayName, elementId: asymmetricAtom.type, uniqueForceFieldName: displayName, position: asymmetricAtom.fractionalPosition, charge: 0.0, color: color, drawRadius: drawRadius, bondDistanceCriteria: bondDistanceCriteria, occupancy: asymmetricAtom.occupancy)
      atom.symmetryType = .asymmetric
      let node: SKAtomTreeNode = SKAtomTreeNode(representedObject: atom)
      
      let images: [SIMD3<Double>] = reducedSpaceGroup.listOfSymmetricPositions(atom.position)
      for image in images
      {
        let copyPos: SIMD3<Double> = isFractional ? fract(image) : reducedCell.unitCell * fract(image)
        let newAtom: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: atom, position: copyPos)
        newAtom.type = .copy
        atom.copies.append(newAtom)
      }
      
      if !isFractional
      {
        atom.position = reducedCell.unitCell * atom.position
      }
      
      reducedAtoms.appendNode(node, atArrangedObjectIndexPath: [])
    }
    
    if !isFractional
    {
      reducedAtoms.flattenedLeafNodes().compactMap{$0.representedObject}.forEach { atom in
        atom.bondDistanceCriteria = PredefinedElements.sharedInstance.elementSet[atom.elementIdentifier].covalentRadius
      }
    }
    
    let atomList: [SKAtomCopy] = reducedAtoms.flattenedLeafNodes().compactMap{$0.representedObject}.flatMap{$0.copies}
    let reducedBonds: SKBondSetController = SKBondSetController(arrangedObjects: structure.computeBonds(cell: reducedCell, atomList: atomList))
    
    reducedAtoms.tag()
    reducedBonds.tag()
    
    if isFractional && SKBuildingBlockAssigner.hasBuildingBlocks(structure.atomTreeController)
    {
      SKBuildingBlockAssigner.assignBuildingBlocks(in: reducedAtoms, bondSetController: reducedBonds, materialType: structure.chemicalMaterialType)
    }
    
    return (cell: reducedCell, spaceGroup: reducedSpaceGroup, atoms: reducedAtoms, bonds: reducedBonds)
  }
  
  public func imposedSymmetry(of structure: Structure, colorSets: SKColorSets, forceFieldSets: SKForceFieldSets) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)?
  {
    let atomNodes: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes().filter{$0.representedObject.symmetryType == .asymmetric}
    let allowPartialOccupancies: Bool = !atomNodes.filter{$0.representedObject.occupancy < 1.0}.isEmpty
    let precision: Double = isFractional ? structure.cell.precision : 1e-2
    
    guard let symmetry: (hall: Int, origin: SIMD3<Double>, cell: SKSymmetryCell, changeOfBasis: SKRotationalChangeOfBasis, transformationMatrix: simd_double3x3, rotationMatrix: simd_double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], asymmetricAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)]) = SKSpacegroup.SKFindSpaceGroup(unitCell: structure.cell.unitCell, atoms: self.crystallographicPositions(of: structure), allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: precision) else
    {
      return nil
    }
    
    let cellWithSymmetry: SKCell = SKCell(a: symmetry.cell.a, b: symmetry.cell.b, c: symmetry.cell.c, alpha: symmetry.cell.alpha, beta: symmetry.cell.beta, gamma: symmetry.cell.gamma)
    let spaceGroupWithSymmetry: SKSpacegroup = SKSpacegroup(HallNumber: symmetry.hall)
    let atomsWithSymmetry: SKAtomTreeController = SKAtomTreeController()
    
    for asymmetricAtom in symmetry.asymmetricAtoms
    {
      let displayName: String = PredefinedElements.sharedInstance.elementSet[asymmetricAtom.type].chemicalSymbol
      let color: NSColor = colorSets[structure.atomColorSchemeIdentifier]?[displayName] ?? NSColor.black
      let drawRadius: Double = structure.drawRadius(elementId: asymmetricAtom.type)
      let bondDistanceCriteria: Double = forceFieldSets[structure.atomForceFieldIdentifier]?[displayName]?.userDefinedRadius ?? 1.0
      
      let atom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: displayName, elementId: asymmetricAtom.type, uniqueForceFieldName: displayName, position: asymmetricAtom.fractionalPosition, charge: 0.0, color: color, drawRadius: drawRadius, bondDistanceCriteria: bondDistanceCriteria, occupancy: asymmetricAtom.occupancy)
      atom.symmetryType = .asymmetric
      let node: SKAtomTreeNode = SKAtomTreeNode(representedObject: atom)
      
      let images: [SIMD3<Double>] = spaceGroupWithSymmetry.listOfSymmetricPositions(atom.position)
      for image in images
      {
        let copyPos: SIMD3<Double> = isFractional ? fract(image) : cellWithSymmetry.unitCell * fract(image)
        let newAtom: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: atom, position: copyPos)
        newAtom.type = .copy
        atom.copies.append(newAtom)
      }
      
      if !isFractional
      {
        atom.position = cellWithSymmetry.unitCell * atom.position
      }
      
      atomsWithSymmetry.appendNode(node, atArrangedObjectIndexPath: [])
    }
    
    atomsWithSymmetry.flattenedLeafNodes().compactMap{$0.representedObject}.forEach { atom in
      atom.bondDistanceCriteria = PredefinedElements.sharedInstance.elementSet[atom.elementIdentifier].covalentRadius
    }
    
    let atomList: [SKAtomCopy] = atomsWithSymmetry.flattenedLeafNodes().compactMap{$0.representedObject}.flatMap{$0.copies}
    let bondsWithSymmetry: SKBondSetController = SKBondSetController(arrangedObjects: structure.computeBonds(cell: cellWithSymmetry, atomList: atomList))
    
    atomsWithSymmetry.tag()
    bondsWithSymmetry.tag()
    
    if isFractional && SKBuildingBlockAssigner.hasBuildingBlocks(structure.atomTreeController)
    {
      SKBuildingBlockAssigner.assignBuildingBlocks(in: atomsWithSymmetry, bondSetController: bondsWithSymmetry, materialType: structure.chemicalMaterialType)
    }
    
    return (cell: cellWithSymmetry, spaceGroup: spaceGroupWithSymmetry, atoms: atomsWithSymmetry, bonds: bondsWithSymmetry)
  }
  
  public func superCell(of structure: Structure) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)
  {
    let minimumReplicaX: Int = Int(structure.cell.minimumReplica.x)
    let minimumReplicaY: Int = Int(structure.cell.minimumReplica.y)
    let minimumReplicaZ: Int = Int(structure.cell.minimumReplica.z)
    
    let maximumReplicaX: Int = Int(structure.cell.maximumReplica.x)
    let maximumReplicaY: Int = Int(structure.cell.maximumReplica.y)
    let maximumReplicaZ: Int = Int(structure.cell.maximumReplica.z)
    
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    let atomCopies: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    
    let spaceGroup: SKSpacegroup = SKSpacegroup(HallNumber: 1)
    let newCell: SKCell = SKCell(superCell: structure.cell)
    
    let dx: Int = maximumReplicaX - minimumReplicaX
    let dy: Int = maximumReplicaY - minimumReplicaY
    let dz: Int = maximumReplicaZ - minimumReplicaZ
    
    let superCellAtoms: SKAtomTreeController = SKAtomTreeController()
    superCellAtoms.selectedTreeNodes = []
    
    for k1 in 0...dx
    {
      for k2 in 0...dy
      {
        for k3 in 0...dz
        {
          for atom in atomCopies
          {
            let baseFrac: SIMD3<Double> = isFractional ? atom.position : structure.cell.inverseUnitCell * atom.position
            let fractionalPosition: SIMD3<Double> = SIMD3<Double>(x: (baseFrac.x + Double(k1)) / Double(dx + 1),
                                                                  y: (baseFrac.y + Double(k2)) / Double(dy + 1),
                                                                  z: (baseFrac.z + Double(k3)) / Double(dz + 1))
            let storedPosition: SIMD3<Double> = isFractional ? fractionalPosition : newCell.unitCell * fractionalPosition
            let newAtom: SKAsymmetricAtom = SKAsymmetricAtom(atom: atom.asymmetricParentAtom)
            newAtom.position = storedPosition
            
            let copy: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: newAtom, position: storedPosition)
            copy.type = .copy
            newAtom.copies.append(copy)
            
            let node: SKAtomTreeNode = SKAtomTreeNode(representedObject: newAtom)
            superCellAtoms.appendNode(node, atArrangedObjectIndexPath: [])
          }
        }
      }
    }
    
    let atomList: [SKAtomCopy] = superCellAtoms.flattenedLeafNodes().compactMap{$0.representedObject}.flatMap{$0.copies}
    superCellAtoms.tag()
    
    let bonds: SKBondSetController = SKBondSetController(arrangedObjects: structure.computeBonds(cell: newCell, atomList: atomList))
    bonds.tag()
    
    if SKBuildingBlockAssigner.hasBuildingBlocks(structure.atomTreeController)
    {
      switch coordinateRepresentation
      {
      case .fractional:
        SKBuildingBlockAssigner.assignBuildingBlocks(in: superCellAtoms, bondSetController: bonds, materialType: structure.chemicalMaterialType)
      case .cartesian:
        SKBuildingBlockAssigner.assignBuildingBlocks(in: superCellAtoms, bondSetController: bonds, materialType: structure.chemicalMaterialType, coordinates: .cartesian(newCell))
      }
    }
    
    return (cell: newCell, spaceGroup: spaceGroup, atoms: superCellAtoms, bonds: bonds)
  }
  
  public func applyCellContentShift(of structure: Structure) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)
  {
    let minimumReplicaX: Int = Int(structure.cell.minimumReplica.x)
    let minimumReplicaY: Int = Int(structure.cell.minimumReplica.y)
    let minimumReplicaZ: Int = Int(structure.cell.minimumReplica.z)
    
    let maximumReplicaX: Int = Int(structure.cell.maximumReplica.x)
    let maximumReplicaY: Int = Int(structure.cell.maximumReplica.y)
    let maximumReplicaZ: Int = Int(structure.cell.maximumReplica.z)
    
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
    let atomCopies: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    
    let spaceGroup: SKSpacegroup = SKSpacegroup(HallNumber: 1)
    var newCell: SKCell = SKCell(superCell: structure.cell)
    newCell.contentShift = SIMD3<Double>(0.0, 0.0, 0.0)
    newCell.contentFlip = Bool3(false, false, false)
    
    let dx: Int = maximumReplicaX - minimumReplicaX
    let dy: Int = maximumReplicaY - minimumReplicaY
    let dz: Int = maximumReplicaZ - minimumReplicaZ
    
    let superCellAtoms: SKAtomTreeController = SKAtomTreeController()
    superCellAtoms.selectedTreeNodes = []
    
    for k1 in 0...dx
    {
      for k2 in 0...dy
      {
        for k3 in 0...dz
        {
          for atom in atomCopies
          {
            let pos: SIMD3<Double>
            if isFractional
            {
              let flippedPosition: SIMD3<Double> = SIMD3<Double>.flip(v: atom.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
              pos = fract(flippedPosition + structure.cell.contentShift)
            }
            else
            {
              let fractionalAtom: SIMD3<Double> = structure.cell.inverseUnitCell * (atom.position + structure.cell.contentShift)
              let flippedPosition: SIMD3<Double> = SIMD3<Double>.flip(v: fract(fractionalAtom), flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
              pos = fract(flippedPosition)
            }
            let fractionalPosition: SIMD3<Double> = SIMD3<Double>(x: (pos.x + Double(k1)) / Double(dx + 1),
                                                                  y: (pos.y + Double(k2)) / Double(dy + 1),
                                                                  z: (pos.z + Double(k3)) / Double(dz + 1))
            let storedPosition: SIMD3<Double> = isFractional ? fractionalPosition : newCell.unitCell * fractionalPosition
            let newAtom: SKAsymmetricAtom = SKAsymmetricAtom(atom: atom.asymmetricParentAtom)
            newAtom.position = storedPosition
            
            let copy: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: newAtom, position: storedPosition)
            copy.type = .copy
            newAtom.copies.append(copy)
            
            let node: SKAtomTreeNode = SKAtomTreeNode(representedObject: newAtom)
            superCellAtoms.appendNode(node, atArrangedObjectIndexPath: [])
          }
        }
      }
    }
    
    let atomList: [SKAtomCopy] = superCellAtoms.flattenedLeafNodes().compactMap{$0.representedObject}.flatMap{$0.copies}
    superCellAtoms.tag()
    
    let bonds: SKBondSetController = SKBondSetController(arrangedObjects: structure.computeBonds(cell: newCell, atomList: atomList))
    bonds.tag()
    
    if SKBuildingBlockAssigner.hasBuildingBlocks(structure.atomTreeController)
    {
      switch coordinateRepresentation
      {
      case .fractional:
        SKBuildingBlockAssigner.assignBuildingBlocks(in: superCellAtoms, bondSetController: bonds, materialType: structure.chemicalMaterialType)
      case .cartesian:
        SKBuildingBlockAssigner.assignBuildingBlocks(in: superCellAtoms, bondSetController: bonds, materialType: structure.chemicalMaterialType, coordinates: .cartesian(newCell))
      }
    }
    
    return (cell: newCell, spaceGroup: spaceGroup, atoms: superCellAtoms, bonds: bonds)
  }
}

/// Composed energy/adsorption volumetric grid state for periodic structures that conform to `RKRenderVolumetricDataSource`.
public final class EnergyGridComponent
{
  /// Owning structure; wired automatically by `Structure`.
  public weak var owner: Structure? = nil
  
  public var range: (Double, Double) = (0.0, 0.0)
  public var spacing: SIMD3<Double> = SIMD3<Double>(0.1, 0.1, 0.1)
  public var data: Data = Data()
  public var average: Double = 0.0
  public var variance: Double = 0.0
  
  public init() {}
  
  public func copy() -> EnergyGridComponent
  {
    let copy: EnergyGridComponent = EnergyGridComponent()
    copy.range = self.range
    copy.spacing = self.spacing
    copy.data = self.data
    copy.average = self.average
    copy.variance = self.variance
    return copy
  }
  
  public func dimensions(for structure: Structure) -> SIMD3<Int32>
  {
    let size: Int32 = Int32(pow(2.0, Double(structure.encompassingPowerOfTwoCubicGridSize)))
    return SIMD3<Int32>(size, size, size)
  }
  
  private func makeMetalFramework(for structure: Structure) -> (framework: SKMetalFramework, size: Int, probeParameters: SIMD2<Double>)?
  {
    guard let device: MTLDevice = MTLCreateSystemDefaultDevice(),
          let commandQueue: MTLCommandQueue = device.makeCommandQueue() else
    {
      return nil
    }
    let cell: SKCell = structure.cell
    let size: Int = Int(pow(2.0, Double(structure.encompassingPowerOfTwoCubicGridSize)))
    let numberOfReplicas: SIMD3<Int32> = cell.numberOfReplicas(forCutoff: 12.0)
    let framework: SKMetalFramework = SKMetalFramework(
      device: device,
      commandQueue: commandQueue,
      positions: structure.atomUnitCellPositions,
      potentialParameters: structure.potentialParameters,
      unitCell: cell.unitCell,
      numberOfReplicas: numberOfReplicas,
      blockingPockets: structure.appliedBlockingPockets
    )
    return (framework, size, structure.adsorptionSurfaceProbeParameters)
  }

  public func gridData(for structure: Structure) -> [Float]
  {
    guard let context = makeMetalFramework(for: structure) else { return [] }
    let gridValues: [Float] = context.framework.ComputeEnergyGrid(
      context.size,
      sizeY: context.size,
      sizeZ: context.size,
      probeParameter: context.probeParameters
    )
    if let minValue: Float = gridValues.min(), let maxValue: Float = gridValues.max()
    {
      structure.minimumGridEnergyValue = minValue
      structure.maximumGridEnergyValue = maxValue
      self.range = (Double(minValue), Double(maxValue))
    }
    structure.adsorptionVolumeStepLength = 0.25 / Double(context.size)
    return gridValues
  }
  
  public func wellFieldData(for structure: Structure) -> [Float]
  {
    guard let context = makeMetalFramework(for: structure) else { return [] }
    return context.framework.ComputeWellFieldGrid(
      context.size,
      sizeY: context.size,
      sizeZ: context.size,
      probeParameter: context.probeParameters
    )
  }
  
  public func gridValueAndGradientData(for structure: Structure) -> [SIMD4<Float>]
  {
    var copiedData: [Float] = gridData(for: structure)
    
    for i in 0..<copiedData.count
    {
      let temp: Float = 1000.0 * (1.0 / 300.0) * (copiedData[i] - Float(range.0))
      let value: Float = (temp > 54000) ? 1.0 : (temp / 65535.0)
      copiedData[i] = value
    }
    
    let dims: SIMD3<Int32> = dimensions(for: structure)
    let dimX: Int = Int(dims.x)
    let dimY: Int = Int(dims.y)
    let dimZ: Int = Int(dims.z)
    guard structure.encompassingPowerOfTwoCubicGridSize >= 0 else { return [] }
    let encompassingCubicGridSize: Int = 1 << structure.encompassingPowerOfTwoCubicGridSize
    let numberOfValues: Int = encompassingCubicGridSize * encompassingCubicGridSize * encompassingCubicGridSize
    var newdata: [SIMD4<Float>] = Array<SIMD4<Float>>(repeating: SIMD4<Float>(0.0, 0.0, 0.0, 0.0), count: numberOfValues)
    
    guard dimX > 0, dimY > 0, dimZ > 0,
          dimX <= encompassingCubicGridSize,
          dimY <= encompassingCubicGridSize,
          dimZ <= encompassingCubicGridSize,
          copiedData.count >= dimX * dimY * dimZ else { return newdata }
    
    let dstPlaneStride: Int = encompassingCubicGridSize * encompassingCubicGridSize
    let srcPlaneStride: Int = dimX * dimY
    for x in 0..<dimX
    {
      for y in 0..<dimY
      {
        for z in 0..<dimZ
        {
          let index: Int = x + encompassingCubicGridSize * y + z * dstPlaneStride
          let value: Float = copiedData[x + dimX * y + z * srcPlaneStride]
          
          let xi: Int = Int(Float(x) + 0.5)
          let xf: Float = Float(x) + 0.5 - Float(xi)
          let xd0: Float = copiedData[((xi - 1 + dimX) % dimX) + y * dimX + z * srcPlaneStride]
          let xd1: Float = copiedData[xi + y * dimX + z * srcPlaneStride]
          let xd2: Float = copiedData[((xi + 1 + dimX) % dimX) + y * dimX + z * srcPlaneStride]
          let gx: Float = (xd1 - xd0) * (1.0 - xf) + (xd2 - xd1) * xf
          
          let yi: Int = Int(Float(y) + 0.5)
          let yf: Float = Float(y) + 0.5 - Float(yi)
          let yd0: Float = copiedData[x + ((yi - 1 + dimY) % dimY) * dimX + z * srcPlaneStride]
          let yd1: Float = copiedData[x + yi * dimX + z * srcPlaneStride]
          let yd2: Float = copiedData[x + ((yi + 1 + dimY) % dimY) * dimX + z * srcPlaneStride]
          let gy: Float = (yd1 - yd0) * (1.0 - yf) + (yd2 - yd1) * yf
          
          let zi: Int = Int(Float(z) + 0.5)
          let zf: Float = Float(z) + 0.5 - Float(zi)
          let zd0: Float = copiedData[x + y * dimX + ((zi - 1 + dimZ) % dimZ) * srcPlaneStride]
          let zd1: Float = copiedData[x + y * dimX + zi * srcPlaneStride]
          let zd2: Float = copiedData[x + y * dimX + ((zi + 1 + dimZ) % dimZ) * srcPlaneStride]
          let gz: Float = (zd1 - zd0) * (1.0 - zf) + (zd2 - zd1) * zf
          
          newdata[index] = SIMD4<Float>(value, gx, gy, gz)
        }
      }
    }
    return newdata
  }
}

// MARK: - Component-Owned Editor Conformances

/// `PeriodicDomain` directly conforms to `SpaceGroupEditor` and `UnitCellEditor` so `Structure`
/// itself never statically conforms to periodic editor protocols (preventing accidental `as?` casts
/// on non-periodic molecules).
extension PeriodicDomain: SpaceGroupEditor, UnitCellEditor
{
  public var spaceGroupHallNumber: Int?
  {
    get { return spaceGroup.spaceGroupSetting.number }
    set
    {
      guard let newValue: Int = newValue else { return }
      spaceGroup = SKSpacegroup(HallNumber: newValue)
      if let structure: Structure = owner
      {
        structure.expandSymmetry()
        structure.reComputeBoundingBox()
        structure.reComputeBonds()
        structure.atomTreeController.tag()
        structure.bondSetController.tag()
        structure.invalidatePolyhedraCache()
      }
    }
  }
  
  public var flattenedHierarchy: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)
  {
    guard let structure: Structure = owner else
    {
      return (SKCell(), spaceGroup, SKAtomTreeController(), SKBondSetController())
    }
    return flattenedHierarchy(of: structure)
  }
  
  public func primitive(colorSets: SKColorSets, forceFieldSets: SKForceFieldSets) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)?
  {
    guard let structure: Structure = owner else { return nil }
    return primitive(of: structure, colorSets: colorSets, forceFieldSets: forceFieldSets)
  }
  
  public func Niggli(colorSets: SKColorSets, forceFieldSets: SKForceFieldSets) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)?
  {
    guard let structure: Structure = owner else { return nil }
    return niggli(of: structure, colorSets: colorSets, forceFieldSets: forceFieldSets)
  }
  
  public func imposedSymmetry(colorSets: SKColorSets, forceFieldSets: SKForceFieldSets) -> (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)?
  {
    guard let structure: Structure = owner else { return nil }
    return imposedSymmetry(of: structure, colorSets: colorSets, forceFieldSets: forceFieldSets)
  }
  
  public var superCell: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)
  {
    guard let structure: Structure = owner else
    {
      return (SKCell(), spaceGroup, SKAtomTreeController(), SKBondSetController())
    }
    return superCell(of: structure)
  }
  
  public var removedSymmetry: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)
  {
    guard let structure: Structure = owner else
    {
      return (SKCell(), spaceGroup, SKAtomTreeController(), SKBondSetController())
    }
    return removedSymmetry(of: structure)
  }
  
  public var wrapAtomsToCell: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController)
  {
    guard let structure: Structure = owner else
    {
      return (SKCell(), spaceGroup, SKAtomTreeController(), SKBondSetController())
    }
    return wrapAtomsToCell(of: structure)
  }
  
  // MARK: UnitCellEditor / UnitCellViewer
  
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

/// `EnergyGridComponent` directly conforms to `VolumetricDataEditor` and `RKRenderVolumetricDataSource`.
extension EnergyGridComponent: AdsorptionSurfaceAppearanceBacked, VolumetricDataEditor, RKRenderVolumetricDataSource
{
  public var adsorptionSurfaceAppearance: AdsorptionSurfaceAppearance
  {
    return owner?.adsorptionSurfaceAppearance ?? AdsorptionSurfaceAppearance()
  }
  
  public var isVisible: Bool
  {
    return owner?.isVisible ?? true
  }
  
  public var isImmutable: Bool
  {
    return false
  }
  
  public var dimensions: SIMD3<Int32>
  {
    guard let structure: Structure = owner else { return SIMD3<Int32>() }
    return dimensions(for: structure)
  }
  
  public var gridData: [Float]
  {
    guard let structure: Structure = owner else { return [] }
    return gridData(for: structure)
  }
  
  public var wellFieldData: [Float]
  {
    guard let structure: Structure = owner else { return [] }
    return wellFieldData(for: structure)
  }
  
  public var gridValueAndGradientData: [SIMD4<Float>]
  {
    guard let structure: Structure = owner else { return [] }
    return gridValueAndGradientData(for: structure)
  }
}

extension Structure
{
  public var spaceGroup: SKSpacegroup
  {
    get { return periodicDomain?.spaceGroup ?? SKSpacegroup(HallNumber: 1) }
    set
    {
      if let domain: PeriodicDomain = periodicDomain
      {
        domain.spaceGroup = newValue
      }
      else
      {
        periodicDomain = PeriodicDomain(spaceGroup: newValue)
      }
    }
  }
}
