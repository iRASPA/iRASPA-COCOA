/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.

 Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
 documentation files (the "Software"), to deal in the Software without restriction, including without limitation
 the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,
 and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all copies or substantial portions
 of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED
 TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL
 THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
 CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
 DEALINGS IN THE SOFTWARE.
 *************************************************************************************************************/

import Cocoa
import simd
import MathKit
import SymmetryKit
import RenderKit
import iRASPAKit

extension RenderTabViewController
{
  static func builderCanEdit(_ structure: Structure) -> Bool
  {
    // Synthetic polymers share the material type of their underlying molecule or crystal.
    guard structure.polymerRibbon == nil else { return false }
    switch structure.materialType
    {
    case .crystal, .molecularCrystal, .molecule: return true
    default: return false
    }
  }

  @discardableResult
  func applyBuilderEdit(to structure: Structure, removing: [SKAtomTreeNode],
                        inserting: [(name: String, atoms: [BuilderAtom])], actionName: String) -> Bool
  {
    guard Self.builderCanEdit(structure), !removing.isEmpty || !inserting.isEmpty,
          let project = proxyProject?.representedObject.loadedProjectStructureNode,
          let document = windowController?.currentDocument else { return false }

    let tree = structure.atomTreeController
    let requested = Set(removing)
    guard requested.isEmpty || requested.isSubset(of: tree.flattenedNodes()) else { return false }
    // Keep subtrees intact, even when the caller also supplied some of a group's children.
    let removed = requested.filter { requested.isDisjoint(with: $0.ancestors()) }
    let elements = PredefinedElements.sharedInstance.elementSet
    var groups: [SKAtomTreeNode] = []
    for fragment in inserting
    {
      guard !fragment.atoms.isEmpty, !fragment.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
      let container = SKAsymmetricAtom(displayName: fragment.name, elementId: 6, uniqueForceFieldName: "C",
                                       position: .zero, charge: 0, color: .black, drawRadius: 0,
                                       bondDistanceCriteria: 0, occupancy: 1)
      container.symmetryType = .container
      let group = SKAtomTreeNode(representedObject: container, groupKind: .custom)
      for site in fragment.atoms
      {
        guard site.element > 0, elements.indices.contains(site.element),
              site.position.x.isFinite, site.position.y.isFinite, site.position.z.isFinite else { return false }
        let element = elements[site.element]
        let atom = SKAsymmetricAtom(displayName: element.chemicalSymbol, elementId: site.element,
                                    uniqueForceFieldName: element.chemicalSymbol, position: site.position,
                                    charge: 0, color: .black, drawRadius: structure.drawRadius(elementId: site.element),
                                    bondDistanceCriteria: element.covalentRadius, occupancy: 1)
        atom.fractional = structure.isFractional
        SKAtomTreeNode(representedObject: atom).append(inParent: group)
      }
      groups.append(group)
    }

    // Converts local Cartesian coordinates to the storage convention and expands only the new sites.
    structure.convertToNativePositions(newAtoms: groups)
    for group in groups
    {
      for child in group.childNodes
      {
        let images = child.representedObject.copies
        guard !images.isEmpty, images.allSatisfy({ $0.position.x.isFinite && $0.position.y.isFinite && $0.position.z.isFinite })
        else { return false }
      }
    }
    let firstIndex = tree.rootNodes.count - removed.filter { tree.isRootNode($0) }.count
    let additions = groups.enumerated().map { (node: $0.element, path: IndexPath(index: firstIndex + $0.offset)) }
    exchangeBuilderNodes(in: structure, removing: Array(removed), inserting: additions, restoring: nil,
                         project: project, document: document, actionName: actionName)
    return true
  }

  // A single asymmetric site can be inserted or replaced inside an existing group.
  func editCrystalSite(_ structure: Structure, replacing node: SKAtomTreeNode?, with atom: SKAsymmetricAtom?,
                       name: String, nonbonded: Bool = false) -> Bool
  {
    guard canOpenBuilder, Self.builderCanEdit(structure), structure.periodicDomain != nil,
          let project = proxyProject?.representedObject.loadedProjectStructureNode,
          let document = windowController?.currentDocument else { return false }
    let tree = structure.atomTreeController
    if let node, node.isGroup || !tree.flattenedLeafNodes().contains(node) { return false }
    var additions: [(node: SKAtomTreeNode, path: IndexPath)] = []
    if let atom
    {
      structure.expandSymmetry(asymmetricAtom: atom)
      additions.append((SKAtomTreeNode(representedObject: atom), node?.indexPath ?? IndexPath(index: tree.rootNodes.count)))
    }
    else if node == nil { return false }
    exchangeBuilderNodes(in: structure, removing: node.map { [$0] } ?? [], inserting: additions,
                         restoring: nil, project: project, document: document, actionName: name, nonbonded: nonbonded)
    return true
  }

  // Keep the actual asymmetric bonds and their copies, including manual types and visibility.
  // Unaffected bonds stay in place; undo storage scales with the edit, not the entire framework.
  private struct BuilderRestoration
  {
    let bonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>]
    let indices: IndexSet
    let selectedBonds: IndexSet
    let selectedNodes: Set<SKAtomTreeNode>
    let selectedNode: SKAtomTreeNode?
  }

  private func exchangeBuilderNodes(in structure: Structure, removing: [SKAtomTreeNode],
                                    inserting: [(node: SKAtomTreeNode, path: IndexPath)],
                                    restoring: BuilderRestoration?, project: ProjectStructureNode,
                                    document: iRASPADocument, actionName: String, nonbonded: Bool = false)
  {
    let tree = structure.atomTreeController
    let bonds = structure.bondSetController
    let removed = removing.map { (node: $0, path: $0.indexPath) }.sorted { $0.path < $1.path }
    let removedAtoms = Set(removing.flatMap { $0.flattenedLeafNodes() }.map { $0.representedObject })
    var indices = IndexSet()
    if !removedAtoms.isEmpty
    {
      for (index, bond) in bonds.arrangedObjects.enumerated() where removedAtoms.contains(bond.atom1) || removedAtoms.contains(bond.atom2)
      {
        indices.insert(index)
      }
    }
    let reverse = BuilderRestoration(bonds: bonds.arrangedObjects[indices], indices: indices,
                                     selectedBonds: bonds.selectedObjects, selectedNodes: tree.selectedTreeNodes,
                                     selectedNode: tree.selectedTreeNode)
    let insertedNodes = inserting.map { $0.node }
    project.undoManager.registerUndo(withTarget: self) { [weak project, weak document] controller in
      guard let project = project, let document = document else { return }
      controller.exchangeBuilderNodes(in: structure, removing: insertedNodes, inserting: removed, restoring: reverse,
                                      project: project, document: document, actionName: actionName)
    }
    if !project.undoManager.isUndoing { project.undoManager.setActionName(actionName) }

    bonds.arrangedObjects.remove(at: indices)
    for entry in removed.reversed() { tree.removeNode(entry.node) }
    for entry in inserting { tree.insertNode(entry.node, atArrangedObjectIndexPath: entry.path) }
    if let restored = restoring
    {
      bonds.arrangedObjects.insertItems(restored.bonds, atIndexes: restored.indices)
      bonds.selectedObjects = restored.selectedBonds
      tree.selectedTreeNodes = restored.selectedNodes
      tree.selectedTreeNode = restored.selectedNode
    }
    else
    {
      tree.selectedTreeNodes = Set(insertedNodes)
      tree.selectedTreeNode = nil
      let firstBond = bonds.arrangedObjects.count
      if !insertedNodes.isEmpty
      {
        // Tag before searching so symmetry copies have distinct parent indices. Resolve only
        // the inserted atoms' radii and colors; reapplying the global style resets custom settings.
        tree.tag()
        let atoms = insertedNodes.flatMap { $0.flattenedLeafNodes() }.map { $0.representedObject }
        structure.setRepresentationForceField(forceField: structure.atomForceFieldIdentifier,
                                              forceFieldSets: document.forceFieldSets, for: atoms)
        structure.setRepresentationColorScheme(colorSets: document.colorSets, for: atoms)
        if !nonbonded
        {
          let newBonds = builderBonds(for: atoms, in: structure)
          bonds.arrangedObjects.append(contentsOf: SKBondSetController(arrangedObjects: newBonds).arrangedObjects)
        }
      }
      bonds.selectedObjects = IndexSet(integersIn: firstBond..<bonds.arrangedObjects.count)
    }

    tree.tag()
    tree.updateFilteredNodes()
    bonds.tag()
    if project.measurementTreeNodes.contains(where: { point in
      guard let atom = point.copy.asymmetricParentAtom else { return true }
      return removedAtoms.contains(atom)
    })
    {
      project.measurementTreeNodes = []
    }
    finishBuilderEdit(structure, project: project, document: document)
  }

  func finishBuilderEdit(_ structure: Structure, project: ProjectStructureNode, document: iRASPADocument)
  {
    structure.reComputeBoundingBox()
    structure.recomputeDensityProperties()
    structure.recomputeSelectionBodyFixedBasis(index: -1)
    structure.invalidatePolyhedraCache()
    project.renderCamera?.boundingBox = project.renderBoundingBox
    invalidateIsosurface(cachedIsosurfaces: [structure])
    invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
    project.isEdited = true
    document.recordProjectChange(undoManager: project.undoManager)
    syncTransformationPanelToSelection()
    reloadData()
    redraw()
    (view as? RenderTabView)?.evaluateSelectionAnimation()
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: structure)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: windowController)
  }

  private func builderBonds(for atoms: [SKAsymmetricAtom], in structure: Structure) -> [SKBondNode]
  {
    // Includes bonds between fragments and to surviving atoms without rebuilding user-edited bonds.
    let bonds = structure.bonds(subset: atoms)
    guard structure.isFractional, atoms.contains(where: { $0.copies.count > 1 }) else { return bonds }
    // The incremental search skips coincident images of the same fractional site. Match
    // SKBondSearch's 0.1 Å duplicate rule at special positions, keeping the last image.
    let cell = structure.cell
    for atom in atoms where atom.copies.count > 1
    {
      for (index, copy) in atom.copies.enumerated() where copy.type == .copy
      {
        if atom.copies.dropFirst(index + 1).contains(where: { other in
          let delta = cell.convertToCartesian(copy.position - other.position)
          return length(cell.applyUnitCellBoundaryCondition(delta)) < 0.1
        })
        {
          copy.type = .duplicate
        }
      }
    }
    return bonds.filter { $0.atom1.type == .copy && $0.atom2.type == .copy }
  }
}
