/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Sofia Calero, Thijs J.H. Vlugt.

 D.Dubbeldam@uva.nl            http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 scaldia@upo.es                http://www.upo.es/raspa/sofiacalero.php
 t.j.h.vlugt@tudelft.nl        http://homepage.tudelft.nl/v9k6y

 Permission is hereby granted, free of charge, to any person obtaining a copy
 of this software and associated documentation files (the "Software"), to deal
 in the Software without restriction, including without limitation the rights
 to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the Software is
 furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in
 all copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 THE SOFTWARE.
 *************************************************************************************************************/

import Cocoa
import simd
import iRASPAKit
import SymmetryKit
import RenderKit
import MathKit

// MARK: - The sequence strip in the 3D view
// =====================================================================

extension RenderTabViewController: SequenceStripViewDelegate, SequenceStripTilesViewDelegate, SequenceStripEntityBarViewDelegate, SequenceStripLaneLabelDelegate, SequenceStripSearchDelegate
{
  static let showSequenceStripDefaultsKey: String = "showSequenceStrip"
  static let showAtomStripDefaultsKey: String = "showAtomStrip"

  /// The strip of a protein or DNA and the strip of atoms of any other structure each have their own setting.
  /// Until it is set, the strip of a polymer is shown, and the strip of atoms is shown for a structure whose atom list is
  /// laid out in groups (the building blocks of its material) and hidden for a plain list of atoms.
  private func showsStrip(for content: SequenceStripContent) -> Bool
  {
    switch content
    {
    case .polymer:
      return UserDefaults.standard.object(forKey: RenderTabViewController.showSequenceStripDefaultsKey) as? Bool ?? true
    case .atoms:
      return UserDefaults.standard.object(forKey: RenderTabViewController.showAtomStripDefaultsKey) as? Bool
        ?? (currentStripStructure?.atomTreeController.rootNodes.contains(where: {$0.isGroup}) ?? false)
    }
  }

  /// The strip is a detail view of the selected frame of the selected movie, like the panels on the right
  private var currentStripStructure: Structure?
  {
    return self.proxyProject?.representedObject.loadedProjectStructureNode?.sceneList.selectedScene?.selectedMovie?.selectedFrame?.object as? Structure
  }

  /// The kind of strip of the current structure
  private var currentStripContent: SequenceStripContent
  {
    guard let structure: Structure = currentStripStructure else {return .polymer}
    return SequenceStripModel.residues(of: structure.atomTreeController).isEmpty ? .atoms : .polymer
  }

  var showsSequenceStrip: Bool
  {
    return showsStrip(for: currentStripContent)
  }

  var sequenceStripMenuTitle: String
  {
    return currentStripContent == .polymer ? NSLocalizedString("Show Sequence Strip", comment: "") : NSLocalizedString("Show Atom Strip", comment: "")
  }

  @objc func toggleSequenceStrip(_ sender: NSMenuItem)
  {
    let content: SequenceStripContent = currentStripContent
    UserDefaults.standard.set(!showsStrip(for: content), forKey: content == .polymer ? RenderTabViewController.showSequenceStripDefaultsKey : RenderTabViewController.showAtomStripDefaultsKey)
    reloadSequenceStripNow()
  }

  func installSequenceStripIfNeeded()
  {
    guard sequenceStripPanel == nil else {return}

    let panel: SequenceStripPanel = SequenceStripPanel(frame: NSRect(x: 0, y: 0, width: 400, height: SequenceStripPanel.panelHeight(.polymer)))
    panel.translatesAutoresizingMaskIntoConstraints = false
    panel.isHidden = true
    panel.stripView.delegate = self
    panel.tilesView.delegate = self
    panel.entityBarView.delegate = self
    panel.laneLabelDelegate = self
    panel.searchDelegate = self
    self.view.addSubview(panel)
    NSLayoutConstraint.activate([
      panel.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 8.0),
      panel.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -8.0),
      panel.bottomAnchor.constraint(equalTo: self.view.bottomAnchor, constant: -8.0)])
    sequenceStripPanel = panel

    NotificationCenter.default.addObserver(self, selector: #selector(reloadSequenceStrip), name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(reloadSequenceStrip), name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: nil)

    reloadSequenceStripNow()
  }

  /// Coalesces the reloads asked for by one user action into one
  @objc func reloadSequenceStrip()
  {
    guard sequenceStripPanel != nil else {return}
    NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(reloadSequenceStripNow), object: nil)
    self.perform(#selector(reloadSequenceStripNow), with: nil, afterDelay: 0.0)
  }

  func refreshSequenceStripFromInspector()
  {
    guard let panel: SequenceStripPanel = sequenceStripPanel,
          let structure: Structure = sequenceStripStructure else {return}
    panel.stripView.dnaColorSet = structure.dnaRibbonEditor?.ribbonColorSet ?? .ndbStandard
    panel.stripView.needsDisplay = true
  }

  private func sequenceStripCandidate() -> (structure: Structure, content: SequenceStripContent, residues: [SequenceStripResidue])?
  {
    guard let structure: Structure = currentStripStructure else {return nil}

    let residues: [SequenceStripResidue] = SequenceStripModel.residues(of: structure.atomTreeController, structure: structure)
    if !residues.isEmpty
    {
      return showsStrip(for: .polymer) ? (structure, .polymer, residues) : nil
    }
    guard showsStrip(for: .atoms) else {return nil}
    let atoms: [SequenceStripResidue] = SequenceStripModel.atoms(of: structure.atomTreeController)
    return atoms.isEmpty ? nil : (structure, .atoms, atoms)
  }

  /// "scene › movie › frame", leaving out the levels that have only one item
  func currentStructureCaption() -> String
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
          let scene: Scene = project.sceneList.selectedScene,
          let movie: Movie = scene.selectedMovie else {return ""}

    var components: [String] = []
    if project.sceneList.scenes.count > 1
    {
      components.append(scene.displayName)
    }
    components.append(movie.displayName)
    if movie.frames.count > 1, let frame: iRASPAObject = movie.selectedFrame, let index: Int = movie.frames.firstIndex(of: frame)
    {
      let numberOfSelectedFrames: Int = movie.selectedFrames.count
      components.append(numberOfSelectedFrames > 1 ? String(format: NSLocalizedString("%d frames", comment: ""), numberOfSelectedFrames)
                                                   : String(format: NSLocalizedString("frame %d of %d", comment: ""), index + 1, movie.frames.count))
    }
    return components.joined(separator: " › ")
  }

  /// The structure of the strip first, then the structures of the other selected frames of the movie that have the
  /// same sequence: painting, visibility actions, and coloring apply to all of them so a trajectory behaves as one structure.
  private func sequenceStripTargets() -> [(structure: Structure, residues: [SequenceStripResidue])]
  {
    guard let structure: Structure = sequenceStripStructure, let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return []}
    let residues: [SequenceStripResidue] = stripView.residues

    var targets: [(structure: Structure, residues: [SequenceStripResidue])] = [(structure, residues)]
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let movie: Movie = project.sceneList.selectedScene?.selectedMovie
    {
      let letters: [String] = residues.map{$0.letter}
      for frame in movie.selectedFrames
      {
        if let otherStructure: Structure = frame.object as? Structure, otherStructure !== structure
        {
          let other: (content: SequenceStripContent, cells: [SequenceStripResidue]) = SequenceStripModel.cells(of: otherStructure.atomTreeController)
          if other.content == stripView.content && other.cells.map({$0.letter}) == letters
          {
            targets.append((otherStructure, other.cells))
          }
        }
      }
    }
    return targets
  }

  /// The given cells of the strip, and the same cells in the other selected frames
  private func sequenceStripTargetNodes(for nodes: [SKAtomTreeNode]) -> [(structure: Structure, nodes: [SKAtomTreeNode])]
  {
    let targets: [(structure: Structure, residues: [SequenceStripResidue])] = sequenceStripTargets()
    guard let primary: [SequenceStripResidue] = targets.first?.residues else {return []}

    let wanted: Set<SKAtomTreeNode> = Set(nodes)
    let indices: [Int] = primary.indices.filter{wanted.contains(primary[$0].node)}
    return targets.map{target in (target.structure, indices.map{target.residues[$0].node})}
  }

  @objc func reloadSequenceStripNow()
  {
    guard let panel: SequenceStripPanel = sequenceStripPanel, !panel.stripView.isDragging else {return}

    guard let candidate: (structure: Structure, content: SequenceStripContent, residues: [SequenceStripResidue]) = sequenceStripCandidate() else
    {
      if let hiddenStructure: Structure = currentStripStructure,
         hiddenStructure.drawPolyhedra && !hiddenStructure.polyhedraMatchesCurrentCellTransform && polyhedraMode(for: hiddenStructure) != nil
      {
        updateSequenceStripTiles(for: hiddenStructure, content: .atoms, selection: [], panel: panel)
      }
      sequenceStripStructure = nil
      sequenceStripSelection = []
      panel.stripView.setResidues([], content: .polymer, selectedNodes: [])
      panel.setTiles([], signature: "", transitivity: nil, selectedNodes: [])
      panel.setEntityPills([], rowTitle: "", toolTip: nil, selectedNodes: [])
      panel.clearSearch(collapse: true)
      panel.isHidden = true
      self.view.window?.subtitle = currentStructureCaption()
      return
    }

    let selection: Set<SKAtomTreeNode> = candidate.structure.atomTreeController.selectedTreeNodes
    let structureChanged: Bool = sequenceStripStructure !== candidate.structure
    let selectionChanged: Bool = structureChanged || selection != sequenceStripSelection
    sequenceStripStructure = candidate.structure
    sequenceStripSelection = selection

    if structureChanged
    {
      panel.clearSearch(collapse: true)
      panel.stripView.setSearchMatchIndices([])
      panel.searchMatches = []
      panel.searchCursor = 0
    }

    let isEnabled: Bool = self.proxyProject?.isEnabled ?? false
    panel.stripView.isEnabled = isEnabled
    panel.stripView.drawsRibbonGlobally = drawsRibbon(for: candidate.structure)
    panel.stripView.drawsAtomsGlobally = candidate.structure.drawAtoms
    panel.stripView.dnaColorSet = candidate.structure.dnaRibbonEditor?.ribbonColorSet ?? .ndbStandard
    panel.tilesView.isEnabled = isEnabled
    panel.entityBarView.isEnabled = isEnabled
    panel.setContent(candidate.content)
    panel.stripView.setResidues(candidate.residues, content: candidate.content, selectedNodes: selection)

    if !structureChanged && !panel.currentSearchQuery.isEmpty
    {
      let descriptors: [ProteinStripSupport.ResidueDescriptor] = candidate.residues.map {
        ProteinStripSupport.ResidueDescriptor(
          chainIndex: $0.chainIndex,
          chainLabel: $0.chainLabel,
          residueName: $0.residueName,
          letter: $0.letter,
          displayName: $0.name,
          residueSequenceNumber: $0.residueSequenceNumber)
      }
      let matches: [Int] = ProteinStripSupport.searchResidues(query: panel.currentSearchQuery, in: descriptors)
      panel.searchMatches = matches
      panel.searchCursor = matches.isEmpty ? 0 : min(panel.searchCursor, matches.count - 1)
      panel.stripView.setSearchMatchIndices(Set(matches))
    }

    if candidate.content == .polymer
    {
      updateSequenceStripProteinBar(for: candidate.structure, residues: candidate.residues, selection: selection, panel: panel)
    }
    else if polyhedraMode(for: candidate.structure) != nil
    {
      panel.setEntityPills([], rowTitle: "", toolTip: nil, selectedNodes: selection)
      updateSequenceStripTiles(for: candidate.structure, content: candidate.content, selection: selection, panel: panel)
    }
    else
    {
      panel.setTiles([], signature: "", transitivity: nil, selectedNodes: selection)
      updateSequenceStripBuildingBlockBar(for: candidate.structure, selection: selection, panel: panel)
    }
    panel.isHidden = false

    let caption: String = currentStructureCaption()
    panel.setCaption(caption)
    self.view.window?.subtitle = caption

    if selectionChanged, let rect: NSRect = panel.stripView.firstSelectedResidueRect()
    {
      panel.reveal(rect)
    }
  }

  // MARK: The current structure
  // =====================================================================

  func makeStructureCurrent(_ object: Object)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    for scene in project.sceneList.scenes
    {
      for movie in scene.movies
      {
        guard let matchingFrame: iRASPAObject = movie.frames.first(where: {$0.object === object}) else {continue}

        if project.sceneList.selectedScene === scene && scene.selectedMovie === movie && movie.selectedFrame === matchingFrame
        {
          return
        }

        for otherScene in project.sceneList.scenes
        {
          otherScene.selectedMovies = []
        }
        project.sceneList.selectedScene = scene
        scene.selectedMovie = movie
        scene.selectedMovies = [movie]
        movie.selectedFrame = matchingFrame
        movie.selectedFrames = [matchingFrame]

        if let masterViewController: NSViewController = self.windowController?.masterTabViewController?.masterViewController as? NSViewController,
           let tabViewController: NSTabViewController = masterViewController.children.first as? NSTabViewController
        {
          let selectedIndex: Int = tabViewController.selectedTabViewItemIndex
          if selectedIndex >= 0 && selectedIndex < tabViewController.tabViewItems.count
          {
            let viewController: NSViewController? = tabViewController.tabViewItems[selectedIndex].viewController
            switch viewController
            {
            case let movieListViewController as MovieListViewController:
              movieListViewController.reloadData()
            case let frameListViewController as FrameListViewController:
              frameListViewController.reloadData()
            case let projectViewController as ProjectViewController:
              projectViewController.setDetailViewController()
            default:
              break
            }
          }
        }
        reloadSequenceStrip()
        return
      }
    }
  }

  // MARK: Camera focus
  // =====================================================================

  private func focusCameraOnNodes(_ nodes: [SKAtomTreeNode], in structure: Structure)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
          let camera: RKCamera = project.renderCamera else {return}

    let leaves: [SKAtomTreeNode] = nodes.flatMap{$0.flattenedLeafNodes()}
    guard !leaves.isEmpty else {return}

    let center: SIMD3<Double> = structure.boundingBox.center
    let rotation: double4x4 = double4x4(transformation: double4x4(structure.orientation), aroundPoint: center)
    let rawShift: SIMD3<Double> = structure.cell.contentShift
    let shift: SIMD3<Double> = structure.periodicDomain != nil ? structure.cell.convertToCartesian(rawShift) : rawShift

    var minP: SIMD3<Double> = SIMD3<Double>(repeating: Double.greatestFiniteMagnitude)
    var maxP: SIMD3<Double> = SIMD3<Double>(repeating: -Double.greatestFiniteMagnitude)
    var seen: Set<ObjectIdentifier> = []

    for leaf in leaves where seen.insert(ObjectIdentifier(leaf)).inserted
    {
      let atom: SKAsymmetricAtom = leaf.representedObject
      let local: SIMD3<Double> = ProteinStripSupport.cartesianPosition(of: atom, in: structure) + shift
      let rotated: SIMD4<Double> = rotation * SIMD4<Double>(local.x, local.y, local.z, 1.0)
      let world: SIMD3<Double> = SIMD3<Double>(rotated.x, rotated.y, rotated.z) + structure.origin
      minP = SIMD3<Double>(min(minP.x, world.x), min(minP.y, world.y), min(minP.z, world.z))
      maxP = SIMD3<Double>(max(maxP.x, world.x), max(maxP.y, world.y), max(maxP.z, world.z))
    }

    let pad: Double = 3.5
    let box: SKBoundingBox = SKBoundingBox(minimum: minP - SIMD3<Double>(repeating: pad), maximum: maxP + SIMD3<Double>(repeating: pad))
    camera.boundingBox = box
    camera.resetCameraDistance()
    self.redraw()
    self.cameraDidChange()
  }

  // MARK: SequenceStripViewDelegate
  // =====================================================================

  func sequenceStrip(_ strip: SequenceStripView, select nodes: Set<SKAtomTreeNode>)
  {
    guard let structure: Structure = sequenceStripStructure else {return}

    let previousAtomSelection: Set<SKAtomTreeNode> = structure.atomTreeController.selectedTreeNodes
    let previousBondSelection: IndexSet = structure.bondSetController.selectedObjects

    let selectedAtoms: Set<SKAsymmetricAtom> = Set(nodes.flatMap{$0.flattenedLeafNodes()}.map{$0.representedObject})
    var incidentBonds: IndexSet = []
    for (index, bond) in structure.bondSetController.arrangedObjects.enumerated()
    {
      if selectedAtoms.contains(bond.atom1) || selectedAtoms.contains(bond.atom2)
      {
        incidentBonds.insert(index)
      }
    }
    guard nodes != previousAtomSelection || incidentBonds != previousBondSelection else {return}

    sequenceStripSelection = nodes
    strip.setSelectedNodes(nodes)
    sequenceStripPanel?.tilesView.setSelectedNodes(nodes)
    sequenceStripPanel?.entityBarView.setSelectedNodes(nodes)
    self.setCurrentSelection(object: structure, atomSelection: nodes, previousAtomSelection: previousAtomSelection, bondSelection: incidentBonds, previousBondSelection: previousBondSelection)
    (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    self.redraw()
  }

  private func recordPaintVisibilitySnapshot(for atom: SKAsymmetricAtom, in structure: Structure)
  {
    let structureID: ObjectIdentifier = ObjectIdentifier(structure)
    let atomID: ObjectIdentifier = ObjectIdentifier(atom)
    var entry = sequenceStripPaintUndoSnapshots[structureID] ?? (structure: structure, atoms: [], seenAtoms: [], ribbonAtoms: [], seenRibbonAtoms: [])
    if entry.seenAtoms.insert(atomID).inserted
    {
      entry.atoms.append((atom: atom, wasVisible: atom.isVisible))
      sequenceStripPaintUndoSnapshots[structureID] = entry
    }
  }

  private func recordPaintRibbonVisibilitySnapshot(for atom: SKAsymmetricAtom, in structure: Structure)
  {
    let structureID: ObjectIdentifier = ObjectIdentifier(structure)
    let atomID: ObjectIdentifier = ObjectIdentifier(atom)
    var entry = sequenceStripPaintUndoSnapshots[structureID] ?? (structure: structure, atoms: [], seenAtoms: [], ribbonAtoms: [], seenRibbonAtoms: [])
    if entry.seenRibbonAtoms.insert(atomID).inserted
    {
      entry.ribbonAtoms.append((atom: atom, wasRibbonVisible: atom.isRibbonVisible))
      sequenceStripPaintUndoSnapshots[structureID] = entry
    }
  }

  private func applyPaintedAtomVisibilities(_ changes: [(structure: Structure, atoms: [(atom: SKAsymmetricAtom, isVisible: Bool)], ribbonAtoms: [(atom: SKAsymmetricAtom, isRibbonVisible: Bool)])], actionName: String)
  {
    guard !changes.isEmpty,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else { return }

    let reverseChanges: [(structure: Structure, atoms: [(atom: SKAsymmetricAtom, isVisible: Bool)], ribbonAtoms: [(atom: SKAsymmetricAtom, isRibbonVisible: Bool)])] = changes.map { entry in
      (
        structure: entry.structure,
        atoms: entry.atoms.map { ($0.atom, $0.atom.isVisible) },
        ribbonAtoms: entry.ribbonAtoms.map { ($0.atom, $0.atom.isRibbonVisible) }
      )
    }
    project.undoManager.registerUndo(withTarget: self, handler: { target in
      target.applyPaintedAtomVisibilities(reverseChanges, actionName: actionName)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    for entry in changes
    {
      for item in entry.atoms
      {
        item.atom.isVisible = item.isVisible
      }
      for item in entry.ribbonAtoms
      {
        item.atom.isRibbonVisible = item.isRibbonVisible
      }
      entry.structure.atomTreeController.tag()
    }

    self.reloadData()
    self.reloadVisibility()
    self.redraw()

    for entry in changes
    {
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: entry.structure)
    }
    self.reloadSequenceStripNow()

    project.isEdited = true
    self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }

  func sequenceStrip(_ strip: SequenceStripView, paint lane: SequenceStripLane, nodes: [SKAtomTreeNode], on: Bool)
  {
    for target in sequenceStripTargetNodes(for: nodes)
    {
      for node in target.nodes
      {
        switch lane
        {
        case .ribbon:
          for affected in node.flattenedNodes() where affected.isGroup
          {
            recordPaintRibbonVisibilitySnapshot(for: affected.representedObject, in: target.structure)
          }
          recordPaintRibbonVisibilitySnapshot(for: node.representedObject, in: target.structure)
          ProteinRibbonSegmentSupport.setGroupRibbonVisibility(node, isVisible: on)
        case .atoms:
          if on
          {
            var current: SKAtomTreeNode? = node.isGroup ? node : node.parentNode
            while let group: SKAtomTreeNode = current, group.parentNode != nil
            {
              if !group.representedObject.isVisible
              {
                recordPaintVisibilitySnapshot(for: group.representedObject, in: target.structure)
                group.representedObject.isVisible = true
              }
              current = group.parentNode
            }
          }
          for leafNode in node.flattenedLeafNodes()
          {
            recordPaintVisibilitySnapshot(for: leafNode.representedObject, in: target.structure)
            leafNode.representedObject.isVisible = on
          }
        case .ribbonColor, .atomColor:
          break
        }
      }
    }
  }

  func sequenceStrip(_ strip: SequenceStripView, restoreOriginal lane: SequenceStripLane, nodes: [SKAtomTreeNode])
  {
    for target in sequenceStripTargetNodes(for: nodes)
    {
      guard let entry = sequenceStripPaintUndoSnapshots[ObjectIdentifier(target.structure)] else {continue}
      var originalVisibility: [ObjectIdentifier: Bool] = [:]
      originalVisibility.reserveCapacity(entry.atoms.count)
      for item in entry.atoms
      {
        originalVisibility[ObjectIdentifier(item.atom)] = item.wasVisible
      }
      var originalRibbonVisibility: [ObjectIdentifier: Bool] = [:]
      originalRibbonVisibility.reserveCapacity(entry.ribbonAtoms.count)
      for item in entry.ribbonAtoms
      {
        originalRibbonVisibility[ObjectIdentifier(item.atom)] = item.wasRibbonVisible
      }

      for node in target.nodes
      {
        switch lane
        {
        case .ribbon:
          for affected in node.flattenedNodes() where affected.isGroup
          {
            if let wasVisible: Bool = originalRibbonVisibility[ObjectIdentifier(affected.representedObject)]
            {
              affected.representedObject.isRibbonVisible = wasVisible
            }
          }
          if let wasVisible: Bool = originalRibbonVisibility[ObjectIdentifier(node.representedObject)]
          {
            node.representedObject.isRibbonVisible = wasVisible
          }
        case .atoms:
          if node.isGroup, let wasVisible: Bool = originalVisibility[ObjectIdentifier(node.representedObject)]
          {
            node.representedObject.isVisible = wasVisible
          }
          for leafNode in node.flattenedLeafNodes()
          {
            if let wasVisible: Bool = originalVisibility[ObjectIdentifier(leafNode.representedObject)]
            {
              leafNode.representedObject.isVisible = wasVisible
            }
          }
        case .ribbonColor, .atomColor:
          break
        }
      }
    }
  }

  func sequenceStripDidEndPainting(_ strip: SequenceStripView)
  {
    let snapshots = sequenceStripPaintUndoSnapshots
    sequenceStripPaintUndoSnapshots.removeAll()
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else { return }

    var undoChanges: [(structure: Structure, atoms: [(atom: SKAsymmetricAtom, isVisible: Bool)], ribbonAtoms: [(atom: SKAsymmetricAtom, isRibbonVisible: Bool)])] = []
    var modifiedStructures: [Structure] = []
    for (_, entry) in snapshots
    {
      let changedAtoms: [(atom: SKAsymmetricAtom, isVisible: Bool)] = entry.atoms.compactMap { item in
        item.atom.isVisible == item.wasVisible ? nil : (atom: item.atom, isVisible: item.wasVisible)
      }
      let changedRibbonAtoms: [(atom: SKAsymmetricAtom, isRibbonVisible: Bool)] = entry.ribbonAtoms.compactMap { item in
        item.atom.isRibbonVisible == item.wasRibbonVisible ? nil : (atom: item.atom, isRibbonVisible: item.wasRibbonVisible)
      }
      if !changedAtoms.isEmpty || !changedRibbonAtoms.isEmpty
      {
        undoChanges.append((structure: entry.structure, atoms: changedAtoms, ribbonAtoms: changedRibbonAtoms))
        modifiedStructures.append(entry.structure)
      }
    }

    if !undoChanges.isEmpty
    {
      let actionName: String = NSLocalizedString("Paint Visibility", comment: "")
      project.undoManager.registerUndo(withTarget: self, handler: { target in
        target.applyPaintedAtomVisibilities(undoChanges, actionName: actionName)
      })
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(actionName)
      }
    }

    for target in sequenceStripTargets()
    {
      target.structure.atomTreeController.tag()
    }
    self.reloadData()
    self.reloadVisibility()
    self.redraw()

    if !modifiedStructures.isEmpty
    {
      for modified in modifiedStructures
      {
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: modified)
      }
      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
    }
    else if let structure: Structure = sequenceStripStructure
    {
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
    }
  }

  private func leafAtoms(of nodes: [SKAtomTreeNode]) -> [SKAsymmetricAtom]
  {
    var seen: Set<ObjectIdentifier> = []
    return nodes.flatMap{$0.flattenedLeafNodes()}.map{$0.representedObject}.filter{seen.insert(ObjectIdentifier($0)).inserted}
  }

  func sequenceStrip(_ strip: SequenceStripView, pickColor lane: SequenceStripLane, for nodes: [SKAtomTreeNode])
  {
    guard let structure: Structure = sequenceStripStructure, let firstNode: SKAtomTreeNode = nodes.first else {return}
    let mappedTargets: [(structure: Structure, nodes: [SKAtomTreeNode])] = sequenceStripTargetNodes(for: nodes)
    let targets: [(structure: Structure, nodes: [SKAtomTreeNode])] = mappedTargets.contains(where: {!$0.nodes.isEmpty}) ? mappedTargets : [(structure, nodes)]

    let isStillValid: () -> Bool = { [weak self, weak structure] in
      guard let self: RenderTabViewController = self,
            let structure: Structure = structure,
            self.sequenceStripStructure === structure else {return false}
      let liveNodeIDs: Set<ObjectIdentifier> = Set(structure.atomTreeController.flattenedNodes().map{ObjectIdentifier($0)})
      return nodes.allSatisfy{liveNodeIDs.contains(ObjectIdentifier($0))}
    }

    if lane == .ribbonColor
    {
      var initialColor: NSColor = firstNode.representedObject.colorOverride ?? NSColor.white
      if firstNode.representedObject.colorOverride == nil, let ribbonSource: RKRenderRibbonSource = structure.rkRibbonSource
      {
        let color: SIMD3<Float>
        if let dnaEditor: DNARibbonStructureEditor = structure.dnaRibbonEditor
        {
          let resName: String = firstNode.descendantLeafNodes().first?.representedObject.residueName ?? ""
          color = dnaEditor.ribbonColorSet.color(for: SKNucleotideBase.baseKindFromResidueName(resName))
        }
        else
        {
          let name: String = ProteinRibbonSegmentSupport.enclosingSecondaryStructureSegmentNode(for: firstNode)?.displayName ?? ""
          color = name.hasPrefix("Alpha-helix") ? ribbonSource.ribbonHelixColor : (name.hasPrefix("Beta-sheet") ? ribbonSource.ribbonSheetColor : ribbonSource.ribbonCoilColor)
        }
        initialColor = NSColor(deviceRed: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: 1.0)
      }
      AtomColorPicker.run(in: self.view, initialColor: initialColor, isStillValid: isStillValid,
        apply: { [weak self] color, isFirstChange in
          for target in targets
          {
            self?.setRibbonColorOverrides(Array(repeating: color, count: target.nodes.count), of: target.nodes, in: target.structure, registerUndo: isFirstChange)
          }
        })
      return
    }

    let atomTargets: [(structure: Structure, atoms: [SKAsymmetricAtom])] = targets.map{($0.structure, leafAtoms(of: $0.nodes))}
    guard let firstAtom: SKAsymmetricAtom = atomTargets.first?.atoms.first else {return}
    AtomColorPicker.run(in: self.view, initialColor: firstAtom.colorOverride ?? firstAtom.color, isStillValid: isStillValid,
      apply: { [weak self] color, isFirstChange in
        for target in atomTargets
        {
          self?.setColorOverrides(Array(repeating: color, count: target.atoms.count), of: target.atoms, in: target.structure, registerUndo: isFirstChange)
        }
      })
  }

  func sequenceStrip(_ strip: SequenceStripView, resetColor lane: SequenceStripLane, for nodes: [SKAtomTreeNode])
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    let mappedTargets: [(structure: Structure, nodes: [SKAtomTreeNode])] = sequenceStripTargetNodes(for: nodes)
    let targets: [(structure: Structure, nodes: [SKAtomTreeNode])] = mappedTargets.contains(where: {!$0.nodes.isEmpty}) ? mappedTargets : [(structure, nodes)]
    for target in targets
    {
      if lane == .ribbonColor
      {
        self.setRibbonColorOverrides(Array(repeating: nil, count: target.nodes.count), of: target.nodes, in: target.structure)
      }
      else
      {
        let asymmetricAtoms: [SKAsymmetricAtom] = leafAtoms(of: target.nodes)
        if !asymmetricAtoms.isEmpty
        {
          self.setColorOverrides(Array(repeating: nil, count: asymmetricAtoms.count), of: asymmetricAtoms, in: target.structure)
        }
      }
    }
  }

  func setRibbonColorOverrides(_ colorOverrides: [NSColor?], of residueNodes: [SKAtomTreeNode], in structure: Structure, registerUndo: Bool = true)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    if registerUndo
    {
      let oldColorOverrides: [NSColor?] = residueNodes.map{$0.representedObject.colorOverride}
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setRibbonColorOverrides(oldColorOverrides, of: residueNodes, in: structure)})
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Ribbon Color", comment: ""))
      }
    }

    for (residueNode, colorOverride) in zip(residueNodes, colorOverrides)
    {
      residueNode.representedObject.colorOverride = colorOverride
    }

    self.reloadData()
    self.redraw()

    self.proxyProject?.representedObject.isEdited = true
    if registerUndo || project.undoManager.isUndoing || project.undoManager.isRedoing
    {
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
    }
  }

  func sequenceStrip(_ strip: SequenceStripView, hover residue: SequenceStripResidue?)
  {
    sequenceStripPanel?.setHoverText(residue?.hoverDescription ?? "")
  }

  func sequenceStrip(_ strip: SequenceStripView, hoverText text: String)
  {
    sequenceStripPanel?.setHoverText(text)
  }

  func sequenceStrip(_ strip: SequenceStripView, focusCameraOn nodes: [SKAtomTreeNode])
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    focusCameraOnNodes(nodes, in: structure)
  }

  // MARK: Trajectory-aware protein visibility actions
  // =====================================================================

  private struct StructureVisibilityBatch
  {
    let structure: Structure
    let groupVisibilities: [(node: SKAtomTreeNode, isVisible: Bool)]
    let ribbonVisibilities: [(node: SKAtomTreeNode, isRibbonVisible: Bool)]
    let leafVisibilities: [(node: SKAtomTreeNode, isVisible: Bool)]
    let drawRibbon: Bool?
    let drawAtoms: Bool?
    let drawBonds: Bool?

    init(structure: Structure,
         groupVisibilities: [(node: SKAtomTreeNode, isVisible: Bool)] = [],
         ribbonVisibilities: [(node: SKAtomTreeNode, isRibbonVisible: Bool)] = [],
         leafVisibilities: [(node: SKAtomTreeNode, isVisible: Bool)] = [],
         drawRibbon: Bool? = nil,
         drawAtoms: Bool? = nil,
         drawBonds: Bool? = nil)
    {
      self.structure = structure
      self.groupVisibilities = groupVisibilities
      self.ribbonVisibilities = ribbonVisibilities
      self.leafVisibilities = leafVisibilities
      self.drawRibbon = drawRibbon
      self.drawAtoms = drawAtoms
      self.drawBonds = drawBonds
    }
  }

  private func drawsRibbon(for structure: Structure) -> Bool
  {
    if let editor: RibbonAppearanceEditor = structure.ribbonAppearanceEditor {return editor.drawRibbon}
    return true
  }

  private func setDrawsRibbon(_ visible: Bool, for structure: Structure)
  {
    structure.ribbonAppearanceEditor?.drawRibbon = visible
  }

  private func applyVisibilityBatches(_ batches: [StructureVisibilityBatch], actionName: String)
  {
    guard !batches.isEmpty,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    let hasAnyChange: Bool = batches.contains { batch in
      batch.groupVisibilities.contains { $0.node.representedObject.isVisible != $0.isVisible } ||
      batch.ribbonVisibilities.contains { $0.node.representedObject.isRibbonVisible != $0.isRibbonVisible } ||
      batch.leafVisibilities.contains { $0.node.representedObject.isVisible != $0.isVisible } ||
      (batch.drawRibbon != nil && batch.drawRibbon != drawsRibbon(for: batch.structure)) ||
      (batch.drawAtoms != nil && batch.drawAtoms != batch.structure.drawAtoms) ||
      (batch.drawBonds != nil && batch.drawBonds != batch.structure.drawBonds)
    }
    guard hasAnyChange || project.undoManager.isUndoing || project.undoManager.isRedoing else {return}

    let undoBatches: [StructureVisibilityBatch] = batches.map { batch in
      StructureVisibilityBatch(
        structure: batch.structure,
        groupVisibilities: batch.groupVisibilities.map{($0.node, $0.node.representedObject.isVisible)},
        ribbonVisibilities: batch.ribbonVisibilities.map{($0.node, $0.node.representedObject.isRibbonVisible)},
        leafVisibilities: batch.leafVisibilities.map{($0.node, $0.node.representedObject.isVisible)},
        drawRibbon: batch.drawRibbon != nil ? drawsRibbon(for: batch.structure) : nil,
        drawAtoms: batch.drawAtoms != nil ? batch.structure.drawAtoms : nil,
        drawBonds: batch.drawBonds != nil ? batch.structure.drawBonds : nil)
    }

    project.undoManager.registerUndo(withTarget: self, handler: { target in
      target.applyVisibilityBatches(undoBatches, actionName: actionName)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    var appearanceChanged: Bool = false
    for batch in batches
    {
      for (node, visible) in batch.groupVisibilities {node.representedObject.isVisible = visible}
      for (node, visible) in batch.ribbonVisibilities {node.representedObject.isRibbonVisible = visible}
      for (node, visible) in batch.leafVisibilities {node.representedObject.isVisible = visible}
      if let ribbonFlag: Bool = batch.drawRibbon
      {
        setDrawsRibbon(ribbonFlag, for: batch.structure)
        appearanceChanged = true
      }
      if let atomsFlag: Bool = batch.drawAtoms
      {
        batch.structure.drawAtoms = atomsFlag
        appearanceChanged = true
      }
      if let bondsFlag: Bool = batch.drawBonds
      {
        batch.structure.drawBonds = bondsFlag
        appearanceChanged = true
      }
      batch.structure.atomTreeController.tag()
    }

    self.reloadData()
    self.reloadVisibility()
    self.redraw()

    var notifiedStructures: Set<ObjectIdentifier> = []
    for batch in batches
    {
      if notifiedStructures.insert(ObjectIdentifier(batch.structure)).inserted
      {
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: batch.structure)
      }
    }
    if appearanceChanged
    {
      self.windowController?.detailTabViewController?.structureDetailTabViewController?.reloadData()
    }
    self.reloadSequenceStripNow()

    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }

  private func ancestorGroupsToUnhide(for nodes: [SKAtomTreeNode]) -> [(node: SKAtomTreeNode, isVisible: Bool)]
  {
    var seen: Set<ObjectIdentifier> = []
    var result: [(node: SKAtomTreeNode, isVisible: Bool)] = []
    for node in nodes
    {
      var current: SKAtomTreeNode? = node.parentNode
      while let c: SKAtomTreeNode = current, c.parentNode != nil
      {
        if !c.representedObject.isVisible && seen.insert(ObjectIdentifier(c)).inserted
        {
          result.append((c, true))
        }
        current = c.parentNode
      }
    }
    return result
  }

  func sequenceStrip(_ strip: SequenceStripView, showSidechainsFor nodes: [SKAtomTreeNode])
  {
    guard let primaryStructure: Structure = sequenceStripStructure, !nodes.isEmpty else {return}
    let mappedTargets: [(structure: Structure, nodes: [SKAtomTreeNode])] = sequenceStripTargetNodes(for: nodes)
    let targets: [(structure: Structure, nodes: [SKAtomTreeNode])] = mappedTargets.contains(where: {!$0.nodes.isEmpty}) ? mappedTargets : [(primaryStructure, nodes)]

    var batches: [StructureVisibilityBatch] = []
    for target in targets where !target.nodes.isEmpty
    {
      let structure: Structure = target.structure
      var groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = ancestorGroupsToUnhide(for: target.nodes)
      var seenGroups: Set<ObjectIdentifier> = Set(groupChanges.map{ObjectIdentifier($0.node)})
      for node in target.nodes where node.isGroup && !node.representedObject.isVisible
      {
        if seenGroups.insert(ObjectIdentifier(node)).inserted {groupChanges.append((node, true))}
      }
      var leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = []
      var seenLeaf: Set<ObjectIdentifier> = []

      let activatingAtoms: Bool = !structure.drawAtoms
      if activatingAtoms
      {
        var targetMap: [ObjectIdentifier: Bool] = [:]
        for resNode in target.nodes
        {
          let resName: String = resNode.descendantLeafNodes().first?.representedObject.residueName ?? ""
          for leaf in resNode.flattenedLeafNodes()
          {
            targetMap[ObjectIdentifier(leaf)] = !ProteinStripSupport.isBackboneOnlyAtom(leaf.representedObject, residueName: resName)
          }
        }
        for leaf in structure.atomTreeController.flattenedLeafNodes() where seenLeaf.insert(ObjectIdentifier(leaf)).inserted
        {
          leafChanges.append((leaf, targetMap[ObjectIdentifier(leaf)] ?? false))
        }
      }
      else
      {
        for resNode in target.nodes
        {
          let resName: String = resNode.descendantLeafNodes().first?.representedObject.residueName ?? ""
          for leaf in resNode.flattenedLeafNodes() where seenLeaf.insert(ObjectIdentifier(leaf)).inserted
          {
            leafChanges.append((leaf, !ProteinStripSupport.isBackboneOnlyAtom(leaf.representedObject, residueName: resName)))
          }
        }
      }

      batches.append(StructureVisibilityBatch(
        structure: structure,
        groupVisibilities: groupChanges,
        leafVisibilities: leafChanges,
        drawRibbon: nil,
        drawAtoms: activatingAtoms ? true : nil,
        drawBonds: activatingAtoms ? true : nil))
    }

    let isDNA: Bool = primaryStructure.dnaRibbonEditor != nil
    applyVisibilityBatches(batches, actionName: isDNA ? NSLocalizedString("Show Nucleobase Atoms", comment: "") : NSLocalizedString("Show Sidechain Atoms", comment: ""))
  }

  func sequenceStrip(_ strip: SequenceStripView, setAtomsVisible visible: Bool, for nodes: [SKAtomTreeNode])
  {
    guard let primaryStructure: Structure = sequenceStripStructure, !nodes.isEmpty else {return}
    let mappedTargets: [(structure: Structure, nodes: [SKAtomTreeNode])] = sequenceStripTargetNodes(for: nodes)
    let targets: [(structure: Structure, nodes: [SKAtomTreeNode])] = mappedTargets.contains(where: {!$0.nodes.isEmpty}) ? mappedTargets : [(primaryStructure, nodes)]

    var batches: [StructureVisibilityBatch] = []
    for target in targets where !target.nodes.isEmpty
    {
      let structure: Structure = target.structure
      let activatingAtoms: Bool = visible && !structure.drawAtoms
      var groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = visible ? ancestorGroupsToUnhide(for: target.nodes) : []
      var seenGroups: Set<ObjectIdentifier> = Set(groupChanges.map{ObjectIdentifier($0.node)})
      if visible
      {
        for node in target.nodes where node.isGroup && !node.representedObject.isVisible
        {
          if seenGroups.insert(ObjectIdentifier(node)).inserted {groupChanges.append((node, true))}
        }
      }

      let targetLeaves: Set<ObjectIdentifier> = Set(target.nodes.flatMap{$0.flattenedLeafNodes()}.map{ObjectIdentifier($0)})
      let leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)]
      if activatingAtoms
      {
        leafChanges = structure.atomTreeController.flattenedLeafNodes().map{($0, targetLeaves.contains(ObjectIdentifier($0)))}
      }
      else
      {
        var seen: Set<ObjectIdentifier> = []
        leafChanges = target.nodes.flatMap{$0.flattenedLeafNodes()}.filter{seen.insert(ObjectIdentifier($0)).inserted}.map{($0, visible)}
      }

      batches.append(StructureVisibilityBatch(
        structure: structure,
        groupVisibilities: groupChanges,
        leafVisibilities: leafChanges,
        drawRibbon: nil,
        drawAtoms: activatingAtoms ? true : nil,
        drawBonds: activatingAtoms ? true : nil))
    }

    applyVisibilityBatches(batches, actionName: visible ? NSLocalizedString("Show Atoms", comment: "") : NSLocalizedString("Hide Atoms", comment: ""))
  }

  func sequenceStrip(_ strip: SequenceStripView, setRibbonVisible visible: Bool, for nodes: [SKAtomTreeNode])
  {
    guard !nodes.isEmpty else {return}
    let targets: [(structure: Structure, residues: [SequenceStripResidue])] = sequenceStripTargets()
    guard let primary: [SequenceStripResidue] = targets.first?.residues else {return}
    let wantedPrimary: Set<SKAtomTreeNode> = Set(nodes)
    let indices: Set<Int> = Set(primary.indices.filter{wantedPrimary.contains(primary[$0].node)})
    guard !indices.isEmpty else {return}

    var batches: [StructureVisibilityBatch] = []
    for target in targets
    {
      let structure: Structure = target.structure
      let targetNodes: [SKAtomTreeNode] = indices.sorted().map{target.residues[$0].node}
      let activatingRibbon: Bool = visible && !drawsRibbon(for: structure)
      var ribbonChanges: [(node: SKAtomTreeNode, isRibbonVisible: Bool)] = []
      var seen: Set<ObjectIdentifier> = []

      if activatingRibbon
      {
        let wantedSet: Set<SKAtomTreeNode> = Set(targetNodes)
        for r in target.residues where seen.insert(ObjectIdentifier(r.node)).inserted
        {
          ribbonChanges.append((r.node, wantedSet.contains(r.node)))
        }
      }
      else
      {
        for node in targetNodes where seen.insert(ObjectIdentifier(node)).inserted
        {
          ribbonChanges.append((node, visible))
        }
      }

      batches.append(StructureVisibilityBatch(
        structure: structure,
        ribbonVisibilities: ribbonChanges,
        drawRibbon: activatingRibbon ? true : nil))
    }

    applyVisibilityBatches(batches, actionName: visible ? NSLocalizedString("Show Ribbon", comment: "") : NSLocalizedString("Hide Ribbon", comment: ""))
  }

  func sequenceStrip(_ strip: SequenceStripView, isolateRibbon nodes: Set<SKAtomTreeNode>, actionTitle: String)
  {
    let targets: [(structure: Structure, residues: [SequenceStripResidue])] = sequenceStripTargets()
    guard let primary: [SequenceStripResidue] = targets.first?.residues else {return}
    let indices: Set<Int> = Set(primary.indices.filter{nodes.contains(primary[$0].node)})
    guard !indices.isEmpty else {return}

    var batches: [StructureVisibilityBatch] = []
    for target in targets
    {
      let structure: Structure = target.structure
      let targetNodes: [SKAtomTreeNode] = indices.sorted().map{target.residues[$0].node}
      let targetSet: Set<SKAtomTreeNode> = Set(targetNodes)
      var ribbonChanges: [(node: SKAtomTreeNode, isRibbonVisible: Bool)] = []
      var seen: Set<ObjectIdentifier> = []
      for r in target.residues where seen.insert(ObjectIdentifier(r.node)).inserted
      {
        ribbonChanges.append((r.node, targetSet.contains(r.node)))
      }
      let activatingRibbon: Bool = !drawsRibbon(for: structure)
      batches.append(StructureVisibilityBatch(
        structure: structure,
        ribbonVisibilities: ribbonChanges,
        drawRibbon: activatingRibbon ? true : nil))
    }

    applyVisibilityBatches(batches, actionName: actionTitle)
  }

  func sequenceStripShowAllRibbon(_ strip: SequenceStripView)
  {
    let targets: [(structure: Structure, residues: [SequenceStripResidue])] = sequenceStripTargets()
    var batches: [StructureVisibilityBatch] = []
    for target in targets
    {
      let structure: Structure = target.structure
      var ribbonChanges: [(node: SKAtomTreeNode, isRibbonVisible: Bool)] = []
      for node in structure.atomTreeController.flattenedNodes() where node.isGroup && !node.representedObject.isRibbonVisible
      {
        ribbonChanges.append((node, true))
      }
      let activatingRibbon: Bool = !drawsRibbon(for: structure)
      batches.append(StructureVisibilityBatch(
        structure: structure,
        ribbonVisibilities: ribbonChanges,
        drawRibbon: activatingRibbon ? true : nil))
    }
    let isDNA: Bool = sequenceStripStructure?.dnaRibbonEditor != nil
    applyVisibilityBatches(batches, actionName: isDNA ? NSLocalizedString("Show Entire Nucleic Acid", comment: "") : NSLocalizedString("Show Entire Protein", comment: ""))
  }

  func sequenceStrip(_ strip: SequenceStripView, applyRibbonColorScheme scheme: SequenceStripRibbonColorScheme, to nodes: [SKAtomTreeNode])
  {
    guard sequenceStripStructure != nil,
          let residues: [SequenceStripResidue] = sequenceStripPanel?.stripView.residues,
          !residues.isEmpty else {return}

    let wantedSet: Set<SKAtomTreeNode> = Set(nodes)
    let scopedResidues: [SequenceStripResidue] = (nodes.count > 1) ? residues.filter{wantedSet.contains($0.node)} : residues
    guard !scopedResidues.isEmpty else {return}

    var targetNodes: [SKAtomTreeNode] = []
    var colors: [NSColor?] = []
    targetNodes.reserveCapacity(scopedResidues.count)
    colors.reserveCapacity(scopedResidues.count)

    switch scheme
    {
    case .byChain:
      for r in scopedResidues
      {
        targetNodes.append(r.node)
        colors.append(SequenceStripModel.chainAccentColor(at: r.chainIndex))
      }
    case .rainbow:
      var countByChain: [Int: Int] = [:]
      for r in scopedResidues {countByChain[r.chainIndex, default: 0] += 1}
      var indexInChain: [Int: Int] = [:]
      for r in scopedResidues
      {
        let pos: Int = indexInChain[r.chainIndex, default: 0]
        indexInChain[r.chainIndex] = pos + 1
        let total: Int = max(1, (countByChain[r.chainIndex] ?? 1) - 1)
        targetNodes.append(r.node)
        colors.append(SequenceStripModel.rainbowColor(fraction: Double(pos) / Double(total)))
      }
    case .hydrophobicity:
      for r in scopedResidues
      {
        targetNodes.append(r.node)
        colors.append(SequenceStripModel.hydrophobicityColor(for: r.residueName))
      }
    case .byBaseType:
      let colorSet: DNARibbonColorSet = sequenceStripStructure?.dnaRibbonEditor?.ribbonColorSet ?? .ndbStandard
      for r in scopedResidues
      {
        targetNodes.append(r.node)
        colors.append(SequenceStripModel.nucleotideBaseColor(for: r.residueName, colorSet: colorSet))
      }
    case .byPurinePyrimidine:
      for r in scopedResidues
      {
        targetNodes.append(r.node)
        colors.append(SequenceStripModel.purinePyrimidineColor(for: r.residueName))
      }
    }

    for target in sequenceStripTargetNodes(for: targetNodes) where target.nodes.count == colors.count
    {
      self.setRibbonColorOverrides(colors, of: target.nodes, in: target.structure, registerUndo: true)
    }
    self.reloadSequenceStripNow()
  }

  func sequenceStripResetAllRibbonColors(_ strip: SequenceStripView)
  {
    guard let residues: [SequenceStripResidue] = sequenceStripPanel?.stripView.residues, !residues.isEmpty else {return}
    let allNodes: [SKAtomTreeNode] = residues.map{$0.node}
    for target in sequenceStripTargetNodes(for: allNodes)
    {
      self.setRibbonColorOverrides(Array(repeating: nil, count: target.nodes.count), of: target.nodes, in: target.structure, registerUndo: true)
    }
    self.reloadSequenceStripNow()
  }

  // MARK: SequenceStripSearchDelegate
  // =====================================================================

  func sequenceStripPanel(_ panel: SequenceStripPanel, searchQueryDidChange query: String)
  {
    let residues: [SequenceStripResidue] = panel.stripView.residues
    let descriptors: [ProteinStripSupport.ResidueDescriptor] = residues.map {
      ProteinStripSupport.ResidueDescriptor(
        chainIndex: $0.chainIndex,
        chainLabel: $0.chainLabel,
        residueName: $0.residueName,
        letter: $0.letter,
        displayName: $0.name,
        residueSequenceNumber: $0.residueSequenceNumber)
    }
    let matches: [Int] = ProteinStripSupport.searchResidues(query: query, in: descriptors)
    panel.searchMatches = matches
    panel.searchCursor = 0
    panel.stripView.setSearchMatchIndices(Set(matches))

    if matches.isEmpty
    {
      panel.setHoverText(query.trimmingCharacters(in: .whitespaces).isEmpty ? "" : NSLocalizedString("No matches", comment: ""))
      return
    }

    let nodes: Set<SKAtomTreeNode> = Set(matches.map{residues[$0].node})
    sequenceStrip(panel.stripView, select: nodes)
    panel.stripView.setSelectedNodes(nodes)
    if let rect: NSRect = panel.stripView.rectForCell(at: matches[0])
    {
      panel.reveal(rect)
    }
    panel.setHoverText(String(format: NSLocalizedString("%d match(es)", comment: ""), matches.count))
  }

  func sequenceStripPanel(_ panel: SequenceStripPanel, stepSearchMatch forward: Bool)
  {
    let matches: [Int] = panel.searchMatches
    guard !matches.isEmpty else {NSSound.beep(); return}
    let count: Int = matches.count
    panel.searchCursor = (panel.searchCursor + (forward ? 1 : count - 1)) % count
    let cellIdx: Int = matches[panel.searchCursor]
    if let rect: NSRect = panel.stripView.rectForCell(at: cellIdx)
    {
      panel.reveal(rect)
    }
    if cellIdx < panel.stripView.residues.count
    {
      let r: SequenceStripResidue = panel.stripView.residues[cellIdx]
      panel.setHoverText(String(format: "%d/%d · %@", panel.searchCursor + 1, count, r.hoverDescription))
    }
  }

  // MARK: Protein & MOF/COF building-block top pill bars
  // =====================================================================

  private func updateSequenceStripProteinBar(for structure: Structure, residues: [SequenceStripResidue], selection: Set<SKAtomTreeNode>, panel: SequenceStripPanel)
  {
    let ribbonGlobalOn: Bool = drawsRibbon(for: structure)
    let atomsGlobalOn: Bool = structure.drawAtoms

    struct ChainSummary
    {
      let chainIndex: Int
      let chainLabel: String
      let firstCellIndex: Int
      var nodes: [SKAtomTreeNode]
      var helixCount: Int
      var sheetCount: Int
      var isNucleotide: Bool
      var isMonomer: Bool
    }
    var chains: [ChainSummary] = []
    var lastSegmentForChain: [Int: Int] = [:]
    for (idx, r) in residues.enumerated()
    {
      if chains.last?.chainIndex != r.chainIndex
      {
        chains.append(ChainSummary(chainIndex: r.chainIndex, chainLabel: r.chainLabel, firstCellIndex: idx, nodes: [], helixCount: 0, sheetCount: 0, isNucleotide: r.secondaryStructure == .nucleotide, isMonomer: r.secondaryStructure == .monomer))
      }
      let cIdx: Int = chains.count - 1
      chains[cIdx].nodes.append(r.node)
      if lastSegmentForChain[r.chainIndex] != r.segmentIndex
      {
        lastSegmentForChain[r.chainIndex] = r.segmentIndex
        if r.secondaryStructure == .helix {chains[cIdx].helixCount += 1}
        else if r.secondaryStructure == .sheet {chains[cIdx].sheetCount += 1}
      }
    }

    let isDNA: Bool = !chains.isEmpty && chains.allSatisfy{$0.isNucleotide}
    let isSyntheticPolymer: Bool = !chains.isEmpty && chains.allSatisfy{$0.isMonomer}

    // Disulfide bridges (proteins) / Watson–Crick base pairs (nucleic acids)
    let ssInput = residues.map { (node: $0.node, residueName: $0.residueName, displayName: $0.name, chainLabel: $0.chainLabel) }
    let disulfides: ProteinStripSupport.DisulfideResult = (isDNA || isSyntheticPolymer)
      ? ProteinStripSupport.DisulfideResult(partnersByIndex: [:], pairs: [])
      : ProteinStripSupport.detectDisulfideBridges(in: ssInput, structure: structure)
    let basePairs: ProteinStripSupport.BasePairResult = isDNA
      ? ProteinStripSupport.detectBasePairs(in: ssInput, structure: structure)
      : ProteinStripSupport.BasePairResult(infoByIndex: [:], pairs: [], gcFraction: nil)

    // Collect HETATM residues (ligands, ions, waters)
    struct HetatmEntry
    {
      let node: SKAtomTreeNode
      let residueName: String
      let chainLabel: String
      let resSeq: Int
      let leafCount: Int
      let isWater: Bool
      let isIon: Bool
    }
    var hetatms: [HetatmEntry] = []
    func collectHetatm(_ groupNode: SKAtomTreeNode, chainLabel: String)
    {
      for resNode in groupNode.childNodes where ProteinRibbonSegmentSupport.isResidueGroupNode(resNode)
      {
        let leaves: [SKAtomTreeNode] = resNode.descendantLeafNodes()
        guard let firstAtom: SKAsymmetricAtom = leaves.first?.representedObject else {continue}
        let resName: String = firstAtom.residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let displayResName: String = resName.isEmpty ? resNode.displayName : resName
        let isWater: Bool = SKElement.isWaterResidueName(displayResName)
        let isIon: Bool = !isWater && ProteinStripSupport.isIonResidue(displayResName, leafNodes: leaves)
        hetatms.append(HetatmEntry(node: resNode, residueName: displayResName, chainLabel: chainLabel, resSeq: firstAtom.residueSequenceNumber, leafCount: leaves.count, isWater: isWater, isIon: isIon))
      }
    }
    for rootNode in structure.atomTreeController.rootNodes where rootNode.isGroup
    {
      if ProteinRibbonSegmentSupport.isChainGroupNode(rootNode)
      {
        let label: String = rootNode.displayName.hasPrefix("Chain ") ? String(rootNode.displayName.dropFirst(6)) : ""
        for child in rootNode.childNodes where ProteinRibbonSegmentSupport.isHetatmGroupNode(child)
        {
          collectHetatm(child, chainLabel: label)
        }
      }
      else if ProteinRibbonSegmentSupport.isHetatmGroupNode(rootNode)
      {
        collectHetatm(rootNode, chainLabel: "")
      }
    }

    let ligands: [HetatmEntry] = hetatms.filter{!$0.isWater && !$0.isIon}
    let ions: [HetatmEntry] = hetatms.filter{$0.isIon}
    let waters: [HetatmEntry] = hetatms.filter{$0.isWater}
    let multiChain: Bool = chains.count > 1

    var pills: [SequenceStripEntityPill] = []

    for chain in chains
    {
      let label: String
      if chain.isNucleotide
      {
        label = chain.chainLabel.isEmpty ? NSLocalizedString("Strand", comment: "") : String(format: NSLocalizedString("Strand %@", comment: ""), chain.chainLabel)
      }
      else
      {
        label = chain.chainLabel.isEmpty ? NSLocalizedString("Chain", comment: "") : String(format: NSLocalizedString("Chain %@", comment: ""), chain.chainLabel)
      }
      let visible: Bool = ribbonGlobalOn && chain.nodes.contains(where: {ProteinRibbonSegmentSupport.isRibbonResidueVisible($0)})
      let detail: String
      if chain.isNucleotide
      {
        detail = String(format: NSLocalizedString("%@ — %d nt (5'→3')", comment: ""), label, chain.nodes.count)
      }
      else if chain.isMonomer
      {
        detail = String(format: NSLocalizedString("%@ — %d monomers", comment: ""), label, chain.nodes.count)
      }
      else
      {
        detail = String(format: NSLocalizedString("%@ — %d res (%d α, %d β)", comment: ""), label, chain.nodes.count, chain.helixCount, chain.sheetCount)
      }
      let pillTitle: String
      if chain.isNucleotide
      {
        pillTitle = multiChain && !chain.chainLabel.isEmpty ? "\(chain.chainLabel) (\(chain.nodes.count) nt)" : "\(label) (\(chain.nodes.count) nt)"
      }
      else
      {
        pillTitle = multiChain && !chain.chainLabel.isEmpty ? "\(chain.chainLabel) (\(chain.nodes.count))" : "\(label) (\(chain.nodes.count))"
      }
      pills.append(SequenceStripEntityPill(
        kind: .chain(firstCellIndex: chain.firstCellIndex),
        title: pillTitle,
        detail: detail,
        nodes: Set(chain.nodes),
        accentColor: SequenceStripModel.chainAccentColor(at: chain.chainIndex),
        isVisible: visible,
        hasLeadingSeparator: false))
    }

    if isSyntheticPolymer
    {
      // Group monomers by chemical repeat-unit name (e.g. "Styrene ×10", or "PEO ×5", "PLA ×5" for copolymers).
      var kindOrder: [String] = []
      var kindDisplayNames: [String: String] = [:]
      var nodesByKind: [String: [SKAtomTreeNode]] = [:]
      for r in residues where r.secondaryStructure == .monomer
      {
        let parsed = PolymerMonomerCatalog.parseMonomerDisplayName(r.name)
        let key: String = parsed.kindName.uppercased()
        if nodesByKind[key] == nil
        {
          kindOrder.append(key)
          kindDisplayNames[key] = parsed.kindName
        }
        nodesByKind[key, default: []].append(r.node)
      }
      var addedFirstMonomerKind: Bool = false
      for key in kindOrder
      {
        guard let matching: [SKAtomTreeNode] = nodesByKind[key], !matching.isEmpty else { continue }
        let kindTitle: String = kindDisplayNames[key] ?? key
        let visible: Bool = ribbonGlobalOn && matching.contains(where: { ProteinRibbonSegmentSupport.isRibbonResidueVisible($0) })
        let totalAtoms: Int = matching.reduce(0) { $0 + $1.descendantLeafNodes().count }
        pills.append(SequenceStripEntityPill(
          kind: .secondaryStructure(.monomer),
          title: "\(kindTitle) ×\(matching.count)",
          detail: String(format: NSLocalizedString("%@ — %d monomers, %d atoms", comment: ""), kindTitle, matching.count, totalAtoms),
          nodes: Set(matching),
          accentColor: SequenceStripModel.monomerTintColor(for: key),
          isVisible: visible,
          hasLeadingSeparator: !addedFirstMonomerKind))
        addedFirstMonomerKind = true
      }

      if let tacticity: PolymerTacticitySummary = structure.polymerRibbon?.backbone.tacticity,
         tacticity.classification != .achiral,
         let mesoFrac: Double = tacticity.mesoFraction
      {
        let stereoNodes: [SKAtomTreeNode] = residues.filter { $0.stereocenter != .achiral }.map { $0.node }
        let pillNodes: Set<SKAtomTreeNode> = stereoNodes.isEmpty ? Set(residues.map { $0.node }) : Set(stereoNodes)
        let visible: Bool = ribbonGlobalOn && pillNodes.contains(where: { ProteinRibbonSegmentSupport.isRibbonResidueVisible($0) })
        let mesoPct: Int = Int((mesoFrac * 100.0).rounded())
        let accent: NSColor
        switch tacticity.classification
        {
        case .isotactic:    accent = NSColor(calibratedRed: 0.18, green: 0.74, blue: 0.56, alpha: 1.0)
        case .syndiotactic: accent = NSColor(calibratedRed: 0.72, green: 0.38, blue: 0.88, alpha: 1.0)
        case .atactic:      accent = NSColor(calibratedRed: 0.90, green: 0.44, blue: 0.22, alpha: 1.0)
        case .achiral:      accent = NSColor.secondaryLabelColor
        }
        pills.append(SequenceStripEntityPill(
          kind: .secondaryStructure(.monomer),
          title: "\(tacticity.classification.displayName) · \(mesoPct)% m",
          detail: String(format: NSLocalizedString("%@ — %d meso (m), %d racemo (r) diads across %d stereocenters", comment: ""),
                         tacticity.classification.displayName,
                         tacticity.mesoCount,
                         tacticity.racemoCount,
                         tacticity.stereocenterCount),
          nodes: pillNodes,
          accentColor: accent,
          isVisible: visible,
          hasLeadingSeparator: true))
      }
    }
    else if !multiChain && hetatms.isEmpty && disulfides.pairs.isEmpty
    {
      let ssClasses: [(SequenceStripSecondaryStructure, String, NSColor)] = [
        (.helix, NSLocalizedString("α-Helix", comment: ""), NSColor.systemRed),
        (.sheet, NSLocalizedString("β-Sheet", comment: ""), NSColor.systemBlue),
        (.coil, NSLocalizedString("Coil", comment: ""), NSColor.secondaryLabelColor)]
      var addedFirstSS: Bool = false
      for (ss, title, color) in ssClasses
      {
        let matching: [SKAtomTreeNode] = residues.filter{$0.secondaryStructure == ss}.map{$0.node}
        guard !matching.isEmpty else {continue}
        let visible: Bool = ribbonGlobalOn && matching.contains(where: {ProteinRibbonSegmentSupport.isRibbonResidueVisible($0)})
        pills.append(SequenceStripEntityPill(
          kind: .secondaryStructure(ss),
          title: "\(title) (\(matching.count))",
          detail: String(format: NSLocalizedString("%@ — %d residues", comment: ""), title, matching.count),
          nodes: Set(matching),
          accentColor: color,
          isVisible: visible,
          hasLeadingSeparator: !addedFirstSS))
        addedFirstSS = true
      }
    }

    // Disulfide bridges pill (S–S ×N)
    if !disulfides.pairs.isEmpty
    {
      var cysIndices: Set<Int> = []
      for (a, b) in disulfides.pairs {cysIndices.insert(a); cysIndices.insert(b)}
      let cysNodes: [SKAtomTreeNode] = cysIndices.sorted().map{residues[$0].node}
      let visible: Bool = atomsGlobalOn && cysNodes.contains(where: {resNode in
        resNode.descendantLeafNodes().contains(where: {$0.representedObject.isVisible && !ProteinStripSupport.isBackboneOnlyAtom($0.representedObject, residueName: "CYS")})
      })
      let pairCount: Int = disulfides.pairs.count
      let pairSummary: String = disulfides.pairs.prefix(4).map{"\(residues[$0.0].name)–\(residues[$0.1].name)"}.joined(separator: ", ")
      pills.append(SequenceStripEntityPill(
        kind: .disulfides(pairCount: pairCount),
        title: "S–S ×\(pairCount)",
        detail: String(format: NSLocalizedString("Disulfide bridges (%d): %@", comment: ""), pairCount, pairSummary),
        nodes: Set(cysNodes),
        accentColor: NSColor.systemYellow.blended(withFraction: 0.35, of: NSColor.systemOrange) ?? NSColor.systemYellow,
        isVisible: visible,
        hasLeadingSeparator: true))
    }

    // Base-pairs pill for nucleic acids (e.g. "12 bp · 58% GC")
    if !basePairs.pairs.isEmpty
    {
      var bpIndices: Set<Int> = []
      for (a, b) in basePairs.pairs {bpIndices.insert(a); bpIndices.insert(b)}
      let bpNodes: [SKAtomTreeNode] = bpIndices.sorted().map{residues[$0].node}
      let visible: Bool = atomsGlobalOn && bpNodes.contains(where: {resNode in
        let resName: String = resNode.descendantLeafNodes().first?.representedObject.residueName ?? ""
        return resNode.descendantLeafNodes().contains(where: {$0.representedObject.isVisible && !ProteinStripSupport.isBackboneOnlyAtom($0.representedObject, residueName: resName)})
      })
      let pairCount: Int = basePairs.pairs.count
      let gcSuffix: String = basePairs.gcFraction.map{String(format: " · %d%% GC", Int(round($0 * 100.0)))} ?? ""
      let pairSummary: String = basePairs.pairs.prefix(4).map{"\(residues[$0.0].name)–\(residues[$0.1].name)"}.joined(separator: ", ")
      pills.append(SequenceStripEntityPill(
        kind: .basePairs(pairCount: pairCount),
        title: "\(pairCount) bp\(gcSuffix)",
        detail: String(format: NSLocalizedString("Base pairs (%d%@): %@", comment: ""), pairCount, gcSuffix, pairSummary),
        nodes: Set(bpNodes),
        accentColor: NSColor.systemTeal,
        isVisible: visible,
        hasLeadingSeparator: true))
    }

    if !ligands.isEmpty
    {
      var countsByName: [String: Int] = [:]
      for lig in ligands {countsByName[lig.residueName, default: 0] += 1}
      let shouldGroupRepeated: Bool = ligands.count > 6
      var emittedGrouped: Set<String> = []
      var addedFirstLigand: Bool = false

      for lig in ligands
      {
        let count: Int = countsByName[lig.residueName] ?? 1
        if shouldGroupRepeated && count > 2
        {
          guard emittedGrouped.insert(lig.residueName).inserted else {continue}
          let groupEntries: [HetatmEntry] = ligands.filter{$0.residueName == lig.residueName}
          let nodes: [SKAtomTreeNode] = groupEntries.map{$0.node}
          let totalAtoms: Int = groupEntries.reduce(0){$0 + $1.leafCount}
          let visible: Bool = atomsGlobalOn && nodes.contains(where: {isHetatmNodeVisible($0)})
          pills.append(SequenceStripEntityPill(
            kind: .ligand,
            title: "\(lig.residueName) ×\(count)",
            detail: String(format: NSLocalizedString("Ligand %@ — %d copies, %d atoms", comment: ""), lig.residueName, count, totalAtoms),
            nodes: Set(nodes),
            accentColor: NSColor.systemOrange,
            isVisible: visible,
            hasLeadingSeparator: !addedFirstLigand))
          addedFirstLigand = true
        }
        else
        {
          let visible: Bool = atomsGlobalOn && isHetatmNodeVisible(lig.node)
          let chainSuffix: String = (multiChain && !lig.chainLabel.isEmpty) ? " (\(lig.chainLabel))" : ""
          let title: String = lig.resSeq > 0 ? "\(lig.residueName) \(lig.resSeq)\(chainSuffix)" : "\(lig.residueName)\(chainSuffix)"
          let detail: String = String(format: NSLocalizedString("Ligand %@ — %d atoms", comment: ""), title, lig.leafCount)
          pills.append(SequenceStripEntityPill(
            kind: .ligand,
            title: title,
            detail: detail,
            nodes: [lig.node],
            accentColor: NSColor.systemOrange,
            isVisible: visible,
            hasLeadingSeparator: !addedFirstLigand))
          addedFirstLigand = true
        }
      }
    }

    if !ions.isEmpty
    {
      var order: [String] = []
      var grouped: [String: [HetatmEntry]] = [:]
      for ion in ions
      {
        if grouped[ion.residueName] == nil {order.append(ion.residueName)}
        grouped[ion.residueName, default: []].append(ion)
      }
      var addedFirstIon: Bool = false
      for name in order
      {
        guard let entries: [HetatmEntry] = grouped[name] else {continue}
        let nodes: [SKAtomTreeNode] = entries.map{$0.node}
        let visible: Bool = atomsGlobalOn && nodes.contains(where: {isHetatmNodeVisible($0)})
        let title: String = entries.count == 1 && entries[0].resSeq > 0 ? "\(name) \(entries[0].resSeq)" : "\(name) ×\(entries.count)"
        let detail: String = entries.count == 1
          ? String(format: NSLocalizedString("Ion %@", comment: ""), title)
          : String(format: NSLocalizedString("Ion %@ — %d ions", comment: ""), name, entries.count)
        pills.append(SequenceStripEntityPill(
          kind: .ion,
          title: title,
          detail: detail,
          nodes: Set(nodes),
          accentColor: NSColor.systemPurple,
          isVisible: visible,
          hasLeadingSeparator: !addedFirstIon))
        addedFirstIon = true
      }
    }

    if !waters.isEmpty
    {
      let nodes: [SKAtomTreeNode] = waters.map{$0.node}
      let visible: Bool = atomsGlobalOn && nodes.contains(where: {isHetatmNodeVisible($0)})
      let resLabel: String = waters[0].residueName
      pills.append(SequenceStripEntityPill(
        kind: .water,
        title: "\(resLabel) ×\(waters.count)",
        detail: String(format: NSLocalizedString("Solvent — %d water molecules", comment: ""), waters.count),
        nodes: Set(nodes),
        accentColor: NSColor.systemTeal,
        isVisible: visible,
        hasLeadingSeparator: ions.isEmpty))
    }

    let rowTitle: String
    if isDNA
    {
      rowTitle = NSLocalizedString("Nucleic", comment: "")
    }
    else if isSyntheticPolymer
    {
      rowTitle = NSLocalizedString("Polymer", comment: "")
    }
    else
    {
      rowTitle = NSLocalizedString("Protein", comment: "")
    }
    let summary: String
    if isDNA
    {
      let gcText: String = basePairs.gcFraction.map{String(format: ", %d%% GC", Int(round($0 * 100.0)))} ?? ""
      summary = String(format: NSLocalizedString("%d strand(s), %d nt, %d bp%@, %d HETATM", comment: ""), chains.count, residues.count, basePairs.pairs.count, gcText, hetatms.count)
    }
    else if isSyntheticPolymer
    {
      summary = String(format: NSLocalizedString("%d chain(s), %d monomers, %d HETATM", comment: ""), chains.count, residues.count, hetatms.count)
    }
    else
    {
      summary = String(format: NSLocalizedString("%d chain(s), %d residues, %d HETATM", comment: ""), chains.count, residues.count, hetatms.count)
    }
    panel.setEntityPills(pills, rowTitle: rowTitle, toolTip: summary, selectedNodes: selection)
  }

  /// Builds clickable building-block pills for MOFs, COFs, and other grouped non-zeolite/perovskite structures.
  private func updateSequenceStripBuildingBlockBar(for structure: Structure, selection: Set<SKAtomTreeNode>, panel: SequenceStripPanel)
  {
    let rootGroups: [SKAtomTreeNode] = structure.atomTreeController.rootNodes.filter {
      $0.isGroup && ($0.groupKind == .buildingBlockKind || $0.groupKind == .buildingBlock || $0.groupKind == .custom)
    }
    guard rootGroups.contains(where: {$0.groupKind == .buildingBlockKind || $0.groupKind == .buildingBlock}) else
    {
      panel.setEntityPills([], rowTitle: "", toolTip: nil, selectedNodes: selection)
      return
    }

    var pills: [SequenceStripEntityPill] = []
    for (idx, group) in rootGroups.enumerated()
    {
      let leaves: [SKAtomTreeNode] = group.flattenedLeafNodes()
      guard !leaves.isEmpty else {continue}
      let instanceCount: Int = (group.groupKind == .buildingBlockKind) ? group.childNodes.count : 1
      let title: String = instanceCount > 1 ? "\(instanceCount)× \(group.displayName)" : group.displayName
      let detail: String = instanceCount > 1
        ? String(format: NSLocalizedString("%@ — %d blocks, %d atoms", comment: ""), group.displayName, instanceCount, leaves.count)
        : String(format: NSLocalizedString("%@ — %d atoms", comment: ""), group.displayName, leaves.count)
      let visible: Bool = group.representedObject.isVisible && leaves.contains(where: {$0.representedObject.isVisible})
      let isGuestOrOther: Bool = group.displayName.lowercased().hasPrefix("guest") || group.displayName.lowercased() == "other"
      let prevWasGuest: Bool = idx > 0 && (rootGroups[idx - 1].displayName.lowercased().hasPrefix("guest") || rootGroups[idx - 1].displayName.lowercased() == "other")

      pills.append(SequenceStripEntityPill(
        kind: .buildingBlock,
        title: title,
        detail: detail,
        nodes: Set(leaves),
        accentColor: SequenceStripModel.buildingBlockAccentColor(for: group.displayName, index: idx),
        isVisible: visible,
        hasLeadingSeparator: isGuestOrOther && !prevWasGuest))
    }

    let summary: String = String(format: NSLocalizedString("%d building-block kind(s)", comment: ""), pills.count)
    panel.setEntityPills(pills, rowTitle: NSLocalizedString("Blocks", comment: ""), toolTip: summary, selectedNodes: selection)
  }

  private func isHetatmNodeVisible(_ residueNode: SKAtomTreeNode) -> Bool
  {
    guard residueNode.representedObject.isVisible && residueNode.areAllAncestorsVisible else {return false}
    return residueNode.descendantLeafNodes().contains(where: {$0.representedObject.isVisible})
  }

  // MARK: SequenceStripEntityBarViewDelegate
  // =====================================================================

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, select pill: SequenceStripEntityPill, toggling: Bool)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    let next: Set<SKAtomTreeNode>
    if toggling
    {
      next = pill.nodes.isSubset(of: sequenceStripSelection) ? sequenceStripSelection.subtracting(pill.nodes) : sequenceStripSelection.union(pill.nodes)
    }
    else
    {
      next = pill.nodes
    }
    sequenceStrip(stripView, select: next)
    stripView.setSelectedNodes(next)
    if case .chain(let firstCellIndex) = pill.kind, let rect: NSRect = stripView.rectForCell(at: firstCellIndex)
    {
      sequenceStripPanel?.reveal(rect)
    }
  }

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, toggleVisibility pill: SequenceStripEntityPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    switch pill.kind
    {
    case .chain, .secondaryStructure:
      sequenceStrip(stripView, setRibbonVisible: !pill.isVisible, for: Array(pill.nodes))
    case .disulfides, .basePairs:
      if pill.isVisible
      {
        sequenceStrip(stripView, setAtomsVisible: false, for: Array(pill.nodes))
      }
      else
      {
        sequenceStrip(stripView, showSidechainsFor: Array(pill.nodes))
      }
    case .ligand, .ion, .water:
      sequenceStrip(stripView, setAtomsVisible: !pill.isVisible, for: Array(pill.nodes))
    case .buildingBlock:
      guard let structure: Structure = sequenceStripStructure else {return}
      let targetLeaves: [SKAtomTreeNode] = Array(pill.nodes)
      let groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = !pill.isVisible ? ancestorGroupsToUnhide(for: targetLeaves) : []
      let leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = targetLeaves.map{($0, !pill.isVisible)}
      applyVisibilityBatches([StructureVisibilityBatch(structure: structure, groupVisibilities: groupChanges, leafVisibilities: leafChanges, drawRibbon: nil, drawAtoms: nil, drawBonds: nil)],
                             actionName: pill.isVisible ? String(format: NSLocalizedString("Hide %@", comment: ""), pill.title) : String(format: NSLocalizedString("Show %@", comment: ""), pill.title))
    }
  }

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, isolate pill: SequenceStripEntityPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    if pill.kind == .buildingBlock
    {
      guard let structure: Structure = sequenceStripStructure else {return}
      let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
      let groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = ancestorGroupsToUnhide(for: Array(pill.nodes))
      let leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = allLeaves.map{($0, pill.nodes.contains($0))}
      applyVisibilityBatches([StructureVisibilityBatch(structure: structure, groupVisibilities: groupChanges, leafVisibilities: leafChanges, drawRibbon: nil, drawAtoms: nil, drawBonds: nil)],
                             actionName: String(format: NSLocalizedString("Show Only %@", comment: ""), pill.title))
      return
    }
    sequenceStrip(stripView, isolateRibbon: pill.nodes, actionTitle: String(format: NSLocalizedString("Show Only %@", comment: ""), pill.title))
  }

  func sequenceStripEntityBarShowAll(_ view: SequenceStripEntityBarView, forKind kind: SequenceStripEntityPillKind)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    if kind == .buildingBlock
    {
      guard let structure: Structure = sequenceStripStructure else {return}
      let allGroups: [(node: SKAtomTreeNode, isVisible: Bool)] = structure.atomTreeController.flattenedNodes().filter{$0.isGroup && !$0.representedObject.isVisible}.map{($0, true)}
      let allLeaves: [(node: SKAtomTreeNode, isVisible: Bool)] = structure.atomTreeController.flattenedLeafNodes().map{($0, true)}
      applyVisibilityBatches([StructureVisibilityBatch(structure: structure, groupVisibilities: allGroups, leafVisibilities: allLeaves, drawRibbon: nil, drawAtoms: nil, drawBonds: nil)],
                             actionName: NSLocalizedString("Show All Atoms", comment: ""))
      return
    }
    sequenceStripShowAllRibbon(stripView)
  }

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, showSidechainsFor pill: SequenceStripEntityPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, showSidechainsFor: Array(pill.nodes))
  }

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, setAtomsVisible visible: Bool, for pill: SequenceStripEntityPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, setAtomsVisible: visible, for: Array(pill.nodes))
  }

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, selectPocketFor pill: SequenceStripEntityPill, cutoff: Double)
  {
    guard let structure: Structure = sequenceStripStructure,
          let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    let pocket: [SKAtomTreeNode] = ProteinStripSupport.bindingPocketResidues(around: Array(pill.nodes), residueNodes: stripView.residues.map{$0.node}, structure: structure, cutoff: cutoff)
    guard !pocket.isEmpty else {NSSound.beep(); return}
    let next: Set<SKAtomTreeNode> = Set(pocket).union(pill.nodes)
    sequenceStrip(stripView, select: next)
    stripView.setSelectedNodes(next)
    if let rect: NSRect = stripView.firstSelectedResidueRect()
    {
      sequenceStripPanel?.reveal(rect)
    }
  }

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, showPocketSidechainsFor pill: SequenceStripEntityPill, cutoff: Double)
  {
    guard let structure: Structure = sequenceStripStructure,
          let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    let pocket: [SKAtomTreeNode] = ProteinStripSupport.bindingPocketResidues(around: Array(pill.nodes), residueNodes: stripView.residues.map{$0.node}, structure: structure, cutoff: cutoff)
    guard !pocket.isEmpty else {NSSound.beep(); return}

    let activatingAtoms: Bool = !structure.drawAtoms
    var groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = ancestorGroupsToUnhide(for: pocket + Array(pill.nodes))
    var seenGroups: Set<ObjectIdentifier> = Set(groupChanges.map{ObjectIdentifier($0.node)})
    for node in (Array(pill.nodes) + pocket) where node.isGroup && !node.representedObject.isVisible
    {
      if seenGroups.insert(ObjectIdentifier(node)).inserted {groupChanges.append((node, true))}
    }

    var targetLeafVisible: [ObjectIdentifier: Bool] = [:]
    for ligNode in pill.nodes
    {
      for leaf in ligNode.flattenedLeafNodes() {targetLeafVisible[ObjectIdentifier(leaf)] = true}
    }
    for resNode in pocket
    {
      let resName: String = resNode.descendantLeafNodes().first?.representedObject.residueName ?? ""
      for leaf in resNode.flattenedLeafNodes()
      {
        targetLeafVisible[ObjectIdentifier(leaf)] = !ProteinStripSupport.isBackboneOnlyAtom(leaf.representedObject, residueName: resName)
      }
    }

    let leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)]
    if activatingAtoms
    {
      leafChanges = structure.atomTreeController.flattenedLeafNodes().map{($0, targetLeafVisible[ObjectIdentifier($0)] ?? false)}
    }
    else
    {
      var seen: Set<ObjectIdentifier> = []
      leafChanges = (Array(pill.nodes) + pocket).flatMap{$0.flattenedLeafNodes()}.filter{seen.insert(ObjectIdentifier($0)).inserted}.map{($0, targetLeafVisible[ObjectIdentifier($0)] ?? true)}
    }

    let pocketActionName: String = String(format: NSLocalizedString("Show %@ Pocket Sidechains", comment: ""), pill.title)
    applyVisibilityBatches([StructureVisibilityBatch(
      structure: structure,
      groupVisibilities: groupChanges,
      leafVisibilities: leafChanges,
      drawRibbon: nil,
      drawAtoms: activatingAtoms ? true : nil,
      drawBonds: activatingAtoms ? true : nil)],
      actionName: pocketActionName)

    let next: Set<SKAtomTreeNode> = Set(pocket).union(pill.nodes)
    let previousAtomSelection: Set<SKAtomTreeNode> = structure.atomTreeController.selectedTreeNodes
    if next != previousAtomSelection
    {
      let previousBondSelection: IndexSet = structure.bondSetController.selectedObjects
      sequenceStripSelection = next
      sequenceStripPanel?.tilesView.setSelectedNodes(next)
      sequenceStripPanel?.entityBarView.setSelectedNodes(next)
      self.setCurrentSelection(object: structure,
                               atomSelection: next,
                               previousAtomSelection: previousAtomSelection,
                               bondSelection: [],
                               previousBondSelection: previousBondSelection,
                               actionName: pocketActionName)
      self.redraw()
    }
    stripView.setSelectedNodes(next)
  }

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, isolateWithPocket pill: SequenceStripEntityPill, cutoff: Double)
  {
    guard let structure: Structure = sequenceStripStructure,
          let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    let pocket: [SKAtomTreeNode] = ProteinStripSupport.bindingPocketResidues(around: Array(pill.nodes), residueNodes: stripView.residues.map{$0.node}, structure: structure, cutoff: cutoff)
    let pocketSet: Set<SKAtomTreeNode> = Set(pocket)

    var groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = ancestorGroupsToUnhide(for: pocket + Array(pill.nodes))
    var seenGroups: Set<ObjectIdentifier> = Set(groupChanges.map{ObjectIdentifier($0.node)})
    for node in (Array(pill.nodes) + pocket) where node.isGroup && !node.representedObject.isVisible
    {
      if seenGroups.insert(ObjectIdentifier(node)).inserted {groupChanges.append((node, true))}
    }
    var ribbonChanges: [(node: SKAtomTreeNode, isRibbonVisible: Bool)] = []
    var seenRibbon: Set<ObjectIdentifier> = []
    for r in stripView.residues where seenRibbon.insert(ObjectIdentifier(r.node)).inserted
    {
      ribbonChanges.append((r.node, pocketSet.contains(r.node)))
    }

    var targetLeafVisible: [ObjectIdentifier: Bool] = [:]
    for ligNode in pill.nodes
    {
      for leaf in ligNode.flattenedLeafNodes() {targetLeafVisible[ObjectIdentifier(leaf)] = true}
    }
    for resNode in pocket
    {
      let resName: String = resNode.descendantLeafNodes().first?.representedObject.residueName ?? ""
      for leaf in resNode.flattenedLeafNodes()
      {
        targetLeafVisible[ObjectIdentifier(leaf)] = !ProteinStripSupport.isBackboneOnlyAtom(leaf.representedObject, residueName: resName)
      }
    }
    let leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = structure.atomTreeController.flattenedLeafNodes().map{($0, targetLeafVisible[ObjectIdentifier($0)] ?? false)}

    applyVisibilityBatches([StructureVisibilityBatch(
      structure: structure,
      groupVisibilities: groupChanges,
      ribbonVisibilities: ribbonChanges,
      leafVisibilities: leafChanges,
      drawRibbon: !drawsRibbon(for: structure) ? true : nil,
      drawAtoms: !structure.drawAtoms ? true : nil,
      drawBonds: !structure.drawBonds ? true : nil)],
      actionName: String(format: NSLocalizedString("Focus on %@ & Pocket", comment: ""), pill.title))

    focusCameraOnNodes(Array(pill.nodes) + pocket, in: structure)
  }

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, pickColor lane: SequenceStripLane, for pill: SequenceStripEntityPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, pickColor: lane, for: Array(pill.nodes))
  }

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, resetColor lane: SequenceStripLane, for pill: SequenceStripEntityPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, resetColor: lane, for: Array(pill.nodes))
  }

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, applyRibbonColorScheme scheme: SequenceStripRibbonColorScheme, to pill: SequenceStripEntityPill)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, applyRibbonColorScheme: scheme, to: Array(pill.nodes))
  }

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, focusCameraOn pill: SequenceStripEntityPill)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    focusCameraOnNodes(Array(pill.nodes), in: structure)
  }

  func sequenceStripEntityBarAssignBuildingBlocks(_ view: SequenceStripEntityBarView)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStripAssignBuildingBlocks(stripView)
  }

  func sequenceStripEntityBar(_ view: SequenceStripEntityBarView, hover text: String)
  {
    sequenceStripPanel?.setHoverText(text)
  }

  // MARK: SequenceStripLaneLabelDelegate
  // =====================================================================

  func sequenceStripPanelDidClickLaneLabel(_ lane: SequenceStripLane)
  {
    guard let structure: Structure = sequenceStripStructure,
          let stripView: SequenceStripView = sequenceStripPanel?.stripView,
          stripView.isEnabled else {return}

    switch lane
    {
    case .ribbon:
      let currentlyVisible: Bool = drawsRibbon(for: structure) && stripView.residues.contains(where: {ProteinRibbonSegmentSupport.isRibbonResidueVisible($0.node)})
      if currentlyVisible
      {
        let batches: [StructureVisibilityBatch] = sequenceStripTargets().map {
          StructureVisibilityBatch(structure: $0.structure, groupVisibilities: [], leafVisibilities: [], drawRibbon: false, drawAtoms: nil, drawBonds: nil)
        }
        applyVisibilityBatches(batches, actionName: NSLocalizedString("Hide Ribbon", comment: ""))
      }
      else
      {
        sequenceStripShowAllRibbon(stripView)
      }
    case .atoms:
      if stripView.content == .polymer
      {
        let currentlyVisible: Bool = structure.drawAtoms && structure.atomTreeController.flattenedLeafNodes().contains(where: {$0.representedObject.isVisible && $0.representedObject.isVisibleEnabled})
        let batches: [StructureVisibilityBatch] = sequenceStripTargets().map { target in
          if currentlyVisible
          {
            return StructureVisibilityBatch(structure: target.structure, groupVisibilities: [], leafVisibilities: [], drawRibbon: nil, drawAtoms: false, drawBonds: false)
          }
          else
          {
            let allLeaves: [SKAtomTreeNode] = target.structure.atomTreeController.flattenedLeafNodes()
            let anyLeafOn: Bool = allLeaves.contains(where: {$0.representedObject.isVisible && $0.representedObject.isVisibleEnabled})
            let leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = anyLeafOn ? [] : allLeaves.map{($0, true)}
            let groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = anyLeafOn ? [] : ancestorGroupsToUnhide(for: allLeaves)
            return StructureVisibilityBatch(structure: target.structure, groupVisibilities: groupChanges, leafVisibilities: leafChanges, drawRibbon: nil, drawAtoms: true, drawBonds: true)
          }
        }
        applyVisibilityBatches(batches, actionName: currentlyVisible ? NSLocalizedString("Hide Atoms", comment: "") : NSLocalizedString("Show Atoms", comment: ""))
      }
      else
      {
        let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
        let allOn: Bool = allLeaves.allSatisfy{$0.representedObject.isVisible}
        self.setTileAtomVisibilities(Array(repeating: !allOn, count: allLeaves.count), of: allLeaves, in: structure, actionName: allOn ? NSLocalizedString("Hide All Atoms", comment: "") : NSLocalizedString("Show All Atoms", comment: ""))
      }
    case .ribbonColor, .atomColor:
      break
    }
  }

  func sequenceStripPanelMenuForLaneLabel(_ lane: SequenceStripLane) -> NSMenu?
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView, stripView.isEnabled else {return nil}
    let menu: NSMenu = NSMenu()
    switch lane
    {
    case .ribbon:
      let showItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Ribbon", comment: ""), action: #selector(laneShowAllRibbon(_:)), keyEquivalent: "")
      showItem.target = self
      menu.addItem(showItem)

      let hideItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Hide All Ribbon", comment: ""), action: #selector(laneHideAllRibbon(_:)), keyEquivalent: "")
      hideItem.target = self
      menu.addItem(hideItem)

      menu.addItem(NSMenuItem.separator())

      let byChainItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color by Chain", comment: ""), action: #selector(laneColorRibbonByChain(_:)), keyEquivalent: "")
      byChainItem.target = self
      menu.addItem(byChainItem)

      let rainbowItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color Rainbow (N → C)", comment: ""), action: #selector(laneColorRibbonRainbow(_:)), keyEquivalent: "")
      rainbowItem.target = self
      menu.addItem(rainbowItem)

      let hydroItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Color by Hydrophobicity", comment: ""), action: #selector(laneColorRibbonHydrophobicity(_:)), keyEquivalent: "")
      hydroItem.target = self
      menu.addItem(hydroItem)

      menu.addItem(NSMenuItem.separator())

      let resetItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset All Ribbon Colors", comment: ""), action: #selector(laneResetAllRibbonColors(_:)), keyEquivalent: "")
      resetItem.target = self
      menu.addItem(resetItem)

    case .atoms:
      let showAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Atoms", comment: ""), action: #selector(laneShowAllAtoms(_:)), keyEquivalent: "")
      showAllItem.target = self
      menu.addItem(showAllItem)

      if stripView.content == .polymer
      {
        let sidechainsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Sidechains Only", comment: ""), action: #selector(laneShowAllSidechains(_:)), keyEquivalent: "")
        sidechainsItem.target = self
        menu.addItem(sidechainsItem)
      }

      let hideAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Hide All Atoms", comment: ""), action: #selector(laneHideAllAtoms(_:)), keyEquivalent: "")
      hideAllItem.target = self
      menu.addItem(hideAllItem)

      menu.addItem(NSMenuItem.separator())

      let resetColorsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset All Atom Colors", comment: ""), action: #selector(laneResetAllAtomColors(_:)), keyEquivalent: "")
      resetColorsItem.target = self
      menu.addItem(resetColorsItem)

    case .ribbonColor:
      let resetItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset All Ribbon Colors", comment: ""), action: #selector(laneResetAllRibbonColors(_:)), keyEquivalent: "")
      resetItem.target = self
      menu.addItem(resetItem)

    case .atomColor:
      let resetItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset All Atom Colors", comment: ""), action: #selector(laneResetAllAtomColors(_:)), keyEquivalent: "")
      resetItem.target = self
      menu.addItem(resetItem)
    }
    return menu.items.isEmpty ? nil : menu
  }

  @objc private func laneShowAllRibbon(_ sender: NSMenuItem)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStripShowAllRibbon(stripView)
  }

  @objc private func laneHideAllRibbon(_ sender: NSMenuItem)
  {
    let batches: [StructureVisibilityBatch] = sequenceStripTargets().map {
      StructureVisibilityBatch(structure: $0.structure, groupVisibilities: [], leafVisibilities: [], drawRibbon: false, drawAtoms: nil, drawBonds: nil)
    }
    applyVisibilityBatches(batches, actionName: NSLocalizedString("Hide Ribbon", comment: ""))
  }

  @objc private func laneColorRibbonByChain(_ sender: NSMenuItem)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, applyRibbonColorScheme: .byChain, to: [])
  }

  @objc private func laneColorRibbonRainbow(_ sender: NSMenuItem)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, applyRibbonColorScheme: .rainbow, to: [])
  }

  @objc private func laneColorRibbonHydrophobicity(_ sender: NSMenuItem)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, applyRibbonColorScheme: .hydrophobicity, to: [])
  }

  @objc private func laneResetAllRibbonColors(_ sender: NSMenuItem)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStripResetAllRibbonColors(stripView)
  }

  @objc private func laneShowAllAtoms(_ sender: NSMenuItem)
  {
    let batches: [StructureVisibilityBatch] = sequenceStripTargets().map { target in
      let allLeaves: [SKAtomTreeNode] = target.structure.atomTreeController.flattenedLeafNodes()
      let groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = ancestorGroupsToUnhide(for: allLeaves)
      return StructureVisibilityBatch(structure: target.structure, groupVisibilities: groupChanges, leafVisibilities: allLeaves.map{($0, true)}, drawRibbon: nil, drawAtoms: true, drawBonds: true)
    }
    applyVisibilityBatches(batches, actionName: NSLocalizedString("Show All Atoms", comment: ""))
  }

  @objc private func laneShowAllSidechains(_ sender: NSMenuItem)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, showSidechainsFor: stripView.residues.map{$0.node})
  }

  @objc private func laneHideAllAtoms(_ sender: NSMenuItem)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    if sequenceStripPanel?.stripView.content == .polymer
    {
      let batches: [StructureVisibilityBatch] = sequenceStripTargets().map {
        StructureVisibilityBatch(structure: $0.structure, groupVisibilities: [], leafVisibilities: [], drawRibbon: nil, drawAtoms: false, drawBonds: false)
      }
      applyVisibilityBatches(batches, actionName: NSLocalizedString("Hide All Atoms", comment: ""))
    }
    else
    {
      let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
      self.setTileAtomVisibilities(Array(repeating: false, count: allLeaves.count), of: allLeaves, in: structure, actionName: NSLocalizedString("Hide All Atoms", comment: ""))
    }
  }

  @objc private func laneResetAllAtomColors(_ sender: NSMenuItem)
  {
    for target in sequenceStripTargets()
    {
      let atoms: [SKAsymmetricAtom] = target.structure.atomTreeController.flattenedLeafNodes().map{$0.representedObject}
      if !atoms.isEmpty
      {
        self.setColorOverrides(Array(repeating: nil, count: atoms.count), of: atoms, in: target.structure)
      }
    }
    self.reloadSequenceStripNow()
  }

  // MARK: Building blocks of a material
  // =====================================================================

  func sequenceStripCanAssignBuildingBlocks(_ strip: SequenceStripView) -> Bool
  {
    return sequenceStripStructure?.canAssignBuildingBlocks ?? false
  }

  func sequenceStripAssignBuildingBlocks(_ strip: SequenceStripView)
  {
    guard let structure: Structure = sequenceStripStructure,
          let coordinates: SKBuildingBlockAssigner.Coordinates = structure.buildingBlockCoordinates else {return}

    let bonds: [SKBondNode] = structure.bondSetController.bonds.isEmpty ? structure.computeBonds() : structure.bondSetController.bonds
    let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map{$0.representedObject}
    guard let rootNodes: [SKAtomTreeNode] = SKBuildingBlockAssigner.build(from: asymmetricAtoms, bonds: bonds, materialType: structure.chemicalMaterialType, coordinates: coordinates) else
    {
      NSSound.beep()
      return
    }
    self.setAtomTreeRootNodes(rootNodes, selectedNodes: [], of: structure)
  }

  func setAtomTreeRootNodes(_ rootNodes: [SKAtomTreeNode], selectedNodes: Set<SKAtomTreeNode>, selectedBonds: IndexSet = [], of structure: Structure)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    let oldRootNodes: [SKAtomTreeNode] = structure.atomTreeController.rootNodes
    let oldSelectedNodes: Set<SKAtomTreeNode> = structure.atomTreeController.selectedTreeNodes
    let oldSelectedBonds: IndexSet = structure.bondSetController.selectedObjects
    project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomTreeRootNodes(oldRootNodes, selectedNodes: oldSelectedNodes, selectedBonds: oldSelectedBonds, of: structure)})
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(NSLocalizedString("Assign Building Blocks", comment: ""))
    }

    structure.atomTreeController.rootNodes = rootNodes
    structure.atomTreeController.selectedTreeNodes = selectedNodes
    structure.atomTreeController.updateFilteredNodes()
    structure.atomTreeController.tag()
    SKBuildingBlockAssigner.reorderBonds(of: structure.bondSetController)
    structure.bondSetController.selectedObjects = selectedBonds.filteredIndexSet { $0 < structure.bondSetController.arrangedObjects.count }
    structure.invalidatePolyhedraCache()

    self.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
    self.syncTransformationPanelToSelection(animated: true)
    self.reloadData()
    (self.view as? RenderTabView)?.evaluateSelectionAnimation()
    self.redraw()

    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)

    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }

  // MARK: Polyhedra row (zeolite/ZIF natural tiling cages and perovskite coordination octahedra)
  // =====================================================================

  private func polyhedraMode(for structure: Structure) -> SequenceStripPolyhedraMode?
  {
    let materialType: SKStructure.MaterialType = structure.chemicalMaterialType
    if SKBuildingBlockAssigner.schemes(for: materialType).contains(.secondaryBuildingUnits)
    {
      return .zeoliteTiles
    }
    switch materialType
    {
    case .zif:
      return .zifTiles
    case .perovskite:
      return .perovskiteOctahedra
    case .mof:
      return .mofPolyhedra
    default:
      return nil
    }
  }

  private func updateSequenceStripTiles(for structure: Structure, content: SequenceStripContent, selection: Set<SKAtomTreeNode>, panel: SequenceStripPanel)
  {
    guard content == .atoms,
          let coordinates: SKBuildingBlockAssigner.Coordinates = structure.buildingBlockCoordinates,
          let mode: SequenceStripPolyhedraMode = polyhedraMode(for: structure) else
    {
      panel.setTiles([], signature: "", transitivity: nil, selectedNodes: selection)
      return
    }
    if case .nonPeriodic = coordinates
    {
      panel.setTiles([], signature: "", transitivity: nil, selectedNodes: selection)
      return
    }

    let leafNodes: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    let bondCount: Int = structure.bondSetController.bonds.count

    if let cache: SequenceStripTilingCache = sequenceStripTilingCache,
       cache.matches(structure: structure, mode: mode, atomCount: leafNodes.count, bondCount: bondCount)
    {
      applyCachedPolyhedra(cache, to: structure, leafNodes: leafNodes, selection: selection, panel: panel)
      return
    }

    let asymmetricAtoms: [SKAsymmetricAtom] = leafNodes.map{$0.representedObject}
    let bonds: [SKBondNode] = structure.bondSetController.bonds.isEmpty ? structure.computeBonds() : structure.bondSetController.bonds
    let atomIDs: [ObjectIdentifier] = asymmetricAtoms.map{ObjectIdentifier($0)}
    let cache: SequenceStripTilingCache = SequenceStripTilingCache(
      structureID: ObjectIdentifier(structure),
      mode: mode,
      atomCount: leafNodes.count,
      bondCount: bondCount,
      cellVolume: structure.cell.volume,
      polyhedraCacheVersion: structure.polyhedraCacheVersion,
      isComputing: true)
    sequenceStripTilingCache = cache

    switch mode
    {
    case .perovskiteOctahedra, .mofPolyhedra:
      cache.isComputing = false
      let mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra? = (mode == .perovskiteOctahedra)
        ? SKCoordinationPolyhedraAssigner.computePerovskiteOctahedra(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
        : SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
      if let mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra = mapped
      {
        cache.mappedCoordination = mapped
        cache.tileAtomIDs = mapped.polyhedra.map{$0.asymmetricAtomIndices.compactMap{($0 >= 0 && $0 < atomIDs.count) ? atomIDs[$0] : nil}}
        cache.tileTypeAtomIDs = mapped.polyhedronTypes.map{$0.asymmetricAtomIndices.compactMap{($0 >= 0 && $0 < atomIDs.count) ? atomIDs[$0] : nil}}
        if structure.drawPolyhedra
        {
          self.ensurePolyhedraBuilt(for: structure, cache: cache, forceRebuild: true)
          self.reloadPolyhedraData()
        }
      }
      applyCachedPolyhedra(cache, to: structure, leafNodes: leafNodes, selection: selection, panel: panel)

    case .zeoliteTiles, .zifTiles:
      let extractedNet: SKNaturalTilingAssigner.ExtractedNet? = (mode == .zeoliteTiles)
        ? SKNaturalTilingAssigner.extractNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
        : SKNaturalTilingAssigner.extractZIFNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)

      guard let net: SKNaturalTilingAssigner.ExtractedNet = extractedNet else
      {
        cache.isComputing = false
        panel.setTiles([], signature: "", transitivity: nil, selectedNodes: selection, mode: mode)
        return
      }

      panel.setTiles([], signature: "", transitivity: nil, selectedNodes: selection, mode: mode)

      DispatchQueue.global(qos: .userInitiated).async
      { [weak self, weak structure] in
        let mapped: SKNaturalTilingAssigner.MappedTiling? = SKNaturalTilingAssigner.compute(extractedNet: net)
        DispatchQueue.main.async
        {
          guard let self: RenderTabViewController = self,
                let structure: Structure = structure,
                self.sequenceStripTilingCache === cache else {return}
          cache.isComputing = false
          let currentAtomCount: Int = structure.atomTreeController.flattenedLeafNodes().count
          let currentBondCount: Int = structure.bondSetController.bonds.count
          guard cache.matches(structure: structure, mode: mode, atomCount: currentAtomCount, bondCount: currentBondCount) else
          {
            if self.sequenceStripStructure === structure
            {
              self.reloadSequenceStripNow()
            }
            return
          }
          if let mapped: SKNaturalTilingAssigner.MappedTiling = mapped, mapped.tiling.isSpaceFilling
          {
            cache.mappedTiling = mapped
            cache.tileAtomIDs = mapped.tileAsymmetricAtomIndices.map{$0.compactMap{($0 >= 0 && $0 < atomIDs.count) ? atomIDs[$0] : nil}}
            cache.tileTypeAtomIDs = mapped.tileTypeAsymmetricAtomIndices.map{$0.compactMap{($0 >= 0 && $0 < atomIDs.count) ? atomIDs[$0] : nil}}

            if structure.drawPolyhedra
            {
              self.ensurePolyhedraBuilt(for: structure, cache: cache, forceRebuild: true)
              self.reloadPolyhedraData()
            }
          }
          if self.sequenceStripStructure === structure
          {
            self.reloadSequenceStripNow()
          }
        }
      }
    }
  }

  private func applyCachedPolyhedra(_ cache: SequenceStripTilingCache, to structure: Structure, leafNodes: [SKAtomTreeNode], selection: Set<SKAtomTreeNode>, panel: SequenceStripPanel)
  {
    if structure.drawPolyhedra && !structure.polyhedraMatchesCurrentCellTransform && cache.polyhedronTypeCount > 0
    {
      if ensurePolyhedraBuilt(for: structure, cache: cache, forceRebuild: true)
      {
        self.reloadPolyhedraData()
      }
    }

    if let mapped: SKNaturalTilingAssigner.MappedTiling = cache.mappedTiling
    {
      let tiling: SKNaturalTilingAssigner.NaturalTiling = mapped.tiling
      let items: [SequenceStripTileItem] = buildSequenceStripTileItems(for: structure, tiling: tiling, mode: cache.mode, tileAtomIDs: cache.tileAtomIDs, tileTypeAtomIDs: cache.tileTypeAtomIDs, leafNodes: leafNodes)
      let shows3D: Bool = structure.drawPolyhedra && structure.polyhedraDrawRanges.contains(where: {$0.isVisible})
      panel.setTiles(items, signature: tiling.signature, transitivity: tiling.transitivity, selectedNodes: selection, mode: cache.mode, shows3DPolyhedra: shows3D)
    }
    else if let mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra = cache.mappedCoordination
    {
      let items: [SequenceStripTileItem] = buildSequenceStripCoordinationItems(for: structure, mapped: mapped, polyAtomIDs: cache.tileAtomIDs, polyTypeAtomIDs: cache.tileTypeAtomIDs, leafNodes: leafNodes)
      let shows3D: Bool = structure.drawPolyhedra && structure.polyhedraDrawRanges.contains(where: {$0.isVisible})
      let summary: String = mapped.polyhedronTypes.map{"\($0.countPerUnitCell)× \($0.label)"}.joined(separator: " + ")
      panel.setTiles(items, signature: summary, transitivity: nil, selectedNodes: selection, mode: cache.mode, shows3DPolyhedra: shows3D)
    }
    else
    {
      panel.setTiles([], signature: "", transitivity: nil, selectedNodes: selection, mode: cache.mode)
      if cache.mode == .mofPolyhedra && !cache.isComputing
      {
        updateSequenceStripBuildingBlockBar(for: structure, selection: selection, panel: panel)
      }
    }
  }

  @discardableResult
  private func ensurePolyhedraBuilt(for structure: Structure, cache: SequenceStripTilingCache, visibleTypeIndices: Set<Int>? = nil, forceRebuild: Bool = false) -> Bool
  {
    let expectedCount: Int = cache.polyhedronTypeCount
    guard expectedCount > 0 else {return false}
    if !forceRebuild && !structure.polyhedraVertices.isEmpty && structure.polyhedraDrawRanges.count == expectedCount && structure.polyhedraMatchesCurrentCellTransform
    {
      return false
    }
    let existingColors: [NSColor]?
    if structure.polyhedraDrawRanges.count == expectedCount
    {
      existingColors = structure.polyhedraDrawRanges.map{NSColor(calibratedRed: CGFloat($0.color.x), green: CGFloat($0.color.y), blue: CGFloat($0.color.z), alpha: 1.0)}
    }
    else if let savedColors: [NSColor] = structure.polyhedraSavedColors, savedColors.count == expectedCount
    {
      existingColors = savedColors
    }
    else
    {
      existingColors = nil
    }
    let existingVisible: Set<Int>?
    if let explicitVisible: Set<Int> = visibleTypeIndices
    {
      existingVisible = explicitVisible
    }
    else if structure.polyhedraDrawRanges.count == expectedCount
    {
      existingVisible = Set(structure.polyhedraDrawRanges.indices.filter{structure.polyhedraDrawRanges[$0].isVisible})
    }
    else if let savedVisible: Set<Int> = structure.polyhedraSavedVisibleIndices
    {
      existingVisible = savedVisible.filter { $0 >= 0 && $0 < expectedCount }
    }
    else
    {
      existingVisible = nil
    }
    if let mapped: SKNaturalTilingAssigner.MappedTiling = cache.mappedTiling
    {
      structure.setNaturalTilingPolyhedra(mapped, colors: existingColors, visibleTypeIndices: existingVisible)
      return true
    }
    if let mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra = cache.mappedCoordination
    {
      structure.setCoordinationPolyhedra(mapped, colors: existingColors, visibleTypeIndices: existingVisible)
      return true
    }
    return false
  }

  private func buildSequenceStripTileItems(for structure: Structure, tiling: SKNaturalTilingAssigner.NaturalTiling, mode: SequenceStripPolyhedraMode, tileAtomIDs: [[ObjectIdentifier]], tileTypeAtomIDs: [[ObjectIdentifier]], leafNodes: [SKAtomTreeNode]) -> [SequenceStripTileItem]
  {
    var nodeOfAtomID: [ObjectIdentifier: SKAtomTreeNode] = [:]
    nodeOfAtomID.reserveCapacity(leafNodes.count)
    for leaf in leafNodes {nodeOfAtomID[ObjectIdentifier(leaf.representedObject)] = leaf}

    var items: [SequenceStripTileItem] = []
    items.reserveCapacity(tiling.tileTypes.count)
    let vertexUnitLabel: String = (mode == .zifTiles) ? "M" : "T"

    for (typeIdx, tileType) in tiling.tileTypes.enumerated()
    {
      let labelBody: String = tileType.knownCode.map{"\($0) \(tileType.faceSymbol)"} ?? tileType.faceSymbol
      let title: String = "\(tileType.countPerUnitCell)× \(labelBody)"
      let detail: String = String(format: "%@ — %d/cell, %d %@, %d faces, %.0f Å³", labelBody, tileType.countPerUnitCell, tileType.vertexCount, vertexUnitLabel, tileType.faceCount, tileType.averageVolume)

      let typeNodes: Set<SKAtomTreeNode> = Set(tileTypeAtomIDs[typeIdx].compactMap{nodeOfAtomID[$0]})
      let instanceNodeSets: [Set<SKAtomTreeNode>] = tileType.tileIndices.map{tileIdx in Set(tileAtomIDs[tileIdx].compactMap{nodeOfAtomID[$0]})}
      let firstSet: Set<SKAtomTreeNode>? = instanceNodeSets.first
      let hasDistinctInstances: Bool = instanceNodeSets.contains(where: {$0 != firstSet})

      let accent: NSColor
      let isPolyVisible: Bool
      if typeIdx < structure.polyhedraDrawRanges.count
      {
        let c: SIMD4<Float> = structure.polyhedraDrawRanges[typeIdx].color
        accent = NSColor(calibratedRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1.0)
        isPolyVisible = structure.drawPolyhedra && structure.polyhedraDrawRanges[typeIdx].isVisible
      }
      else
      {
        accent = Structure.defaultTilePolyhedronColor(at: typeIdx)
        isPolyVisible = false
      }

      items.append(SequenceStripTileItem(tileTypeIndex: typeIdx, title: title, detail: detail, nodes: typeNodes, instanceNodes: instanceNodeSets, hasDistinctInstances: hasDistinctInstances, accentColor: accent, isPolyhedronVisible: isPolyVisible))
    }
    return items
  }

  private func buildSequenceStripCoordinationItems(for structure: Structure, mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra, polyAtomIDs: [[ObjectIdentifier]], polyTypeAtomIDs: [[ObjectIdentifier]], leafNodes: [SKAtomTreeNode]) -> [SequenceStripTileItem]
  {
    var nodeOfAtomID: [ObjectIdentifier: SKAtomTreeNode] = [:]
    nodeOfAtomID.reserveCapacity(leafNodes.count)
    for leaf in leafNodes {nodeOfAtomID[ObjectIdentifier(leaf.representedObject)] = leaf}

    var items: [SequenceStripTileItem] = []
    items.reserveCapacity(mapped.polyhedronTypes.count)

    for (typeIdx, polyType) in mapped.polyhedronTypes.enumerated()
    {
      let title: String = "\(polyType.countPerUnitCell)× \(polyType.label)"
      let detail: String
      if polyType.averageVolume < 0.05 && polyType.coordinationNumber == 4
      {
        detail = String(format: "%@ — %d/cell, square-planar, %.2f Å", polyType.label, polyType.countPerUnitCell, polyType.averageBondLength)
      }
      else
      {
        detail = String(format: "%@ — %d/cell, %.2f Å, %.1f Å³", polyType.label, polyType.countPerUnitCell, polyType.averageBondLength, polyType.averageVolume)
      }

      let typeNodes: Set<SKAtomTreeNode> = Set(polyTypeAtomIDs[typeIdx].compactMap{nodeOfAtomID[$0]})
      let instanceNodeSets: [Set<SKAtomTreeNode>] = polyType.polyhedronIndices.map{polyIdx in Set(polyAtomIDs[polyIdx].compactMap{nodeOfAtomID[$0]})}
      let firstSet: Set<SKAtomTreeNode>? = instanceNodeSets.first
      let hasDistinctInstances: Bool = instanceNodeSets.contains(where: {$0 != firstSet})

      let accent: NSColor
      let isPolyVisible: Bool
      if typeIdx < structure.polyhedraDrawRanges.count
      {
        let c: SIMD4<Float> = structure.polyhedraDrawRanges[typeIdx].color
        accent = NSColor(calibratedRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1.0)
        isPolyVisible = structure.drawPolyhedra && structure.polyhedraDrawRanges[typeIdx].isVisible
      }
      else
      {
        accent = Structure.defaultTilePolyhedronColor(at: typeIdx)
        isPolyVisible = false
      }

      items.append(SequenceStripTileItem(tileTypeIndex: typeIdx, title: title, detail: detail, nodes: typeNodes, instanceNodes: instanceNodeSets, hasDistinctInstances: hasDistinctInstances, accentColor: accent, isPolyhedronVisible: isPolyVisible))
    }
    return items
  }

  // MARK: SequenceStripTilesViewDelegate
  // =====================================================================

  func sequenceStripTiles(_ view: SequenceStripTilesView, select nodes: Set<SKAtomTreeNode>)
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, select: nodes)
    sequenceStripPanel?.stripView.setSelectedNodes(nodes)
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, focusCameraOn nodes: [SKAtomTreeNode])
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    focusCameraOnNodes(nodes, in: structure)
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, isolate nodes: Set<SKAtomTreeNode>, actionTitle: String)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    let newVisibilities: [Bool] = allLeaves.map{nodes.contains($0)}
    self.setTileAtomVisibilities(newVisibilities, of: allLeaves, in: structure, actionName: actionTitle)
  }

  func sequenceStripTilesShowAllAtoms(_ view: SequenceStripTilesView)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    self.setTileAtomVisibilities(Array(repeating: true, count: allLeaves.count), of: allLeaves, in: structure, actionName: NSLocalizedString("Show All Atoms", comment: ""))
  }

  private func setTileAtomVisibilities(_ visibilities: [Bool], of leafNodes: [SKAtomTreeNode], in structure: Structure, actionName: String)
  {
    let showingNodes: [SKAtomTreeNode] = zip(leafNodes, visibilities).compactMap { $0.1 ? $0.0 : nil }
    let groupChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = ancestorGroupsToUnhide(for: showingNodes)
    let leafChanges: [(node: SKAtomTreeNode, isVisible: Bool)] = Array(zip(leafNodes, visibilities))
    let drawAtomsFlag: Bool? = (!showingNodes.isEmpty && !structure.drawAtoms) ? true : nil
    applyVisibilityBatches([
      StructureVisibilityBatch(
        structure: structure,
        groupVisibilities: groupChanges,
        leafVisibilities: leafChanges,
        drawRibbon: nil,
        drawAtoms: drawAtomsFlag,
        drawBonds: nil)
    ], actionName: actionName)
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, pickColorFor nodes: [SKAtomTreeNode])
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, pickColor: .atomColor, for: nodes)
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, resetColorFor nodes: [SKAtomTreeNode])
  {
    guard let stripView: SequenceStripView = sequenceStripPanel?.stripView else {return}
    sequenceStrip(stripView, resetColor: .atomColor, for: nodes)
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, hover text: String)
  {
    sequenceStripPanel?.setHoverText(text)
  }

  func sequenceStripTilesPolyhedraState(_ view: SequenceStripTilesView) -> (isDrawing: Bool, opacity: Double, clipToUnitCell: Bool)
  {
    guard let structure: Structure = sequenceStripStructure else {return (false, 0.35, false)}
    let isDrawing: Bool = structure.drawPolyhedra && structure.polyhedraDrawRanges.contains(where: {$0.isVisible})
    return (isDrawing, structure.polyhedraOpacity, structure.polyhedraClipToUnitCell)
  }

  private func applyPolyhedraState(
    in structure: Structure,
    drawPolyhedra: Bool,
    visibleFlags: [Bool]?,
    colors: [SIMD4<Float>]?,
    opacity: Double,
    clipToUnitCell: Bool,
    actionName: String,
    registerUndo: Bool = true,
    reloadGeometry: Bool = false)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else {return}

    let clampedOpacity: Double = max(0.05, min(1.0, opacity))
    let oldDrawPolyhedra: Bool = structure.drawPolyhedra
    let oldVisibleFlags: [Bool] = structure.polyhedraDrawRanges.map{$0.isVisible}
    let oldColors: [SIMD4<Float>] = structure.polyhedraDrawRanges.map{$0.color}
    let oldOpacity: Double = structure.polyhedraOpacity
    let oldClipToUnitCell: Bool = structure.polyhedraClipToUnitCell

    let visibleChanged: Bool = visibleFlags.map{$0 != oldVisibleFlags} ?? false
    let colorChanged: Bool = colors.map{$0 != oldColors} ?? false
    let hasChange: Bool =
      (drawPolyhedra != oldDrawPolyhedra) ||
      visibleChanged ||
      colorChanged ||
      (abs(clampedOpacity - oldOpacity) > 1.0e-9) ||
      (clipToUnitCell != oldClipToUnitCell)

    if !hasChange && registerUndo && !project.undoManager.isUndoing && !project.undoManager.isRedoing
    {
      return
    }

    let needsGeometryReload: Bool = reloadGeometry || (oldClipToUnitCell != clipToUnitCell)
    if registerUndo
    {
      project.undoManager.registerUndo(withTarget: self, handler: { target in
        target.applyPolyhedraState(
          in: structure,
          drawPolyhedra: oldDrawPolyhedra,
          visibleFlags: oldVisibleFlags,
          colors: oldColors,
          opacity: oldOpacity,
          clipToUnitCell: oldClipToUnitCell,
          actionName: actionName,
          registerUndo: true,
          reloadGeometry: needsGeometryReload)
      })
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(actionName)
      }
    }

    var rebuilt: Bool = false
    if drawPolyhedra && structure.polyhedraDrawRanges.isEmpty,
       let cache: SequenceStripTilingCache = sequenceStripTilingCache,
       cache.structureID == ObjectIdentifier(structure)
    {
      rebuilt = ensurePolyhedraBuilt(for: structure, cache: cache)
    }

    structure.drawPolyhedra = drawPolyhedra
    structure.polyhedraOpacity = clampedOpacity
    structure.polyhedraClipToUnitCell = clipToUnitCell

    if let visibleFlags: [Bool] = visibleFlags
    {
      for idx in structure.polyhedraDrawRanges.indices where idx < visibleFlags.count
      {
        structure.polyhedraDrawRanges[idx].isVisible = visibleFlags[idx]
      }
      structure.polyhedraSavedVisibleIndices = Set(visibleFlags.indices.filter{visibleFlags[$0]})
    }
    if let colors: [SIMD4<Float>] = colors
    {
      for idx in structure.polyhedraDrawRanges.indices where idx < colors.count
      {
        structure.polyhedraDrawRanges[idx].color = colors[idx]
      }
      structure.polyhedraSavedColors = colors.map {
        NSColor(calibratedRed: CGFloat($0.x), green: CGFloat($0.y), blue: CGFloat($0.z), alpha: 1.0)
      }
    }

    if needsGeometryReload || rebuilt
    {
      self.reloadPolyhedraData()
    }
    else
    {
      self.redraw()
    }
    self.reloadSequenceStripNow()

    self.proxyProject?.representedObject.isEdited = true
    if registerUndo || project.undoManager.isUndoing || project.undoManager.isRedoing
    {
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
    }
  }

  func sequenceStripTilesToggleAllPolyhedra(_ view: SequenceStripTilesView)
  {
    guard let structure: Structure = sequenceStripStructure,
          let cache: SequenceStripTilingCache = sequenceStripTilingCache,
          cache.structureID == ObjectIdentifier(structure),
          cache.polyhedronTypeCount > 0 else {return}

    let currentlyDrawing: Bool = structure.drawPolyhedra && structure.polyhedraDrawRanges.contains(where: {$0.isVisible})
    if currentlyDrawing
    {
      applyPolyhedraState(
        in: structure,
        drawPolyhedra: false,
        visibleFlags: nil,
        colors: nil,
        opacity: structure.polyhedraOpacity,
        clipToUnitCell: structure.polyhedraClipToUnitCell,
        actionName: NSLocalizedString("Hide Polyhedra", comment: ""))
    }
    else
    {
      let rebuilt: Bool = ensurePolyhedraBuilt(for: structure, cache: cache)
      guard !structure.polyhedraDrawRanges.isEmpty else {return}
      let allVisible: [Bool] = Array(repeating: true, count: structure.polyhedraDrawRanges.count)
      applyPolyhedraState(
        in: structure,
        drawPolyhedra: true,
        visibleFlags: allVisible,
        colors: nil,
        opacity: structure.polyhedraOpacity,
        clipToUnitCell: structure.polyhedraClipToUnitCell,
        actionName: NSLocalizedString("Show Polyhedra", comment: ""),
        reloadGeometry: rebuilt)
    }
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, togglePolyhedronForType typeIndex: Int)
  {
    guard let structure: Structure = sequenceStripStructure,
          let cache: SequenceStripTilingCache = sequenceStripTilingCache,
          cache.structureID == ObjectIdentifier(structure),
          typeIndex >= 0, typeIndex < cache.polyhedronTypeCount else {return}

    let rebuilt: Bool = ensurePolyhedraBuilt(for: structure, cache: cache)
    guard typeIndex < structure.polyhedraDrawRanges.count else {return}

    var newVisible: [Bool] = structure.polyhedraDrawRanges.map{$0.isVisible}
    let newDraw: Bool
    if !structure.drawPolyhedra
    {
      newVisible = structure.polyhedraDrawRanges.indices.map{$0 == typeIndex}
      newDraw = true
    }
    else
    {
      newVisible[typeIndex].toggle()
      newDraw = newVisible.contains(true)
    }

    applyPolyhedraState(
      in: structure,
      drawPolyhedra: newDraw,
      visibleFlags: newVisible,
      colors: nil,
      opacity: structure.polyhedraOpacity,
      clipToUnitCell: structure.polyhedraClipToUnitCell,
      actionName: NSLocalizedString("Toggle Polyhedron Visibility", comment: ""),
      reloadGeometry: rebuilt)
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, isolatePolyhedronForType typeIndex: Int)
  {
    guard let structure: Structure = sequenceStripStructure,
          let cache: SequenceStripTilingCache = sequenceStripTilingCache,
          cache.structureID == ObjectIdentifier(structure),
          typeIndex >= 0, typeIndex < cache.polyhedronTypeCount else {return}

    let rebuilt: Bool = ensurePolyhedraBuilt(for: structure, cache: cache)
    guard typeIndex < structure.polyhedraDrawRanges.count else {return}

    let newVisible: [Bool] = structure.polyhedraDrawRanges.indices.map{$0 == typeIndex}
    applyPolyhedraState(
      in: structure,
      drawPolyhedra: true,
      visibleFlags: newVisible,
      colors: nil,
      opacity: structure.polyhedraOpacity,
      clipToUnitCell: structure.polyhedraClipToUnitCell,
      actionName: NSLocalizedString("Isolate Polyhedron Type", comment: ""),
      reloadGeometry: rebuilt)
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, pickPolyhedronColorForType typeIndex: Int)
  {
    guard let structure: Structure = sequenceStripStructure,
          let cache: SequenceStripTilingCache = sequenceStripTilingCache,
          cache.structureID == ObjectIdentifier(structure),
          typeIndex >= 0, typeIndex < cache.polyhedronTypeCount else {return}

    let rebuilt: Bool = ensurePolyhedraBuilt(for: structure, cache: cache)
    guard typeIndex < structure.polyhedraDrawRanges.count else {return}
    if rebuilt {self.reloadPolyhedraData()}

    let current: SIMD4<Float> = structure.polyhedraDrawRanges[typeIndex].color
    let initialColor: NSColor = NSColor(calibratedRed: CGFloat(current.x), green: CGFloat(current.y), blue: CGFloat(current.z), alpha: 1.0)
    let isStillValid: () -> Bool = { [weak self, weak structure] in
      return structure != nil && self?.sequenceStripStructure === structure && typeIndex < (structure?.polyhedraDrawRanges.count ?? 0)
    }

    AtomColorPicker.run(in: self.view, initialColor: initialColor, isStillValid: isStillValid,
      apply: { [weak self, weak structure] color, isFirstChange in
        guard let self: RenderTabViewController = self,
              let structure: Structure = structure,
              typeIndex < structure.polyhedraDrawRanges.count else {return}
        var newColors: [SIMD4<Float>] = structure.polyhedraDrawRanges.map{$0.color}
        newColors[typeIndex] = SIMD4<Float>(color: color)
        var newVisible: [Bool] = structure.polyhedraDrawRanges.map{$0.isVisible}
        let newDraw: Bool
        if !structure.drawPolyhedra
        {
          newDraw = true
          newVisible[typeIndex] = true
        }
        else
        {
          newDraw = true
        }
        self.applyPolyhedraState(
          in: structure,
          drawPolyhedra: newDraw,
          visibleFlags: newVisible,
          colors: newColors,
          opacity: structure.polyhedraOpacity,
          clipToUnitCell: structure.polyhedraClipToUnitCell,
          actionName: NSLocalizedString("Change Polyhedron Color", comment: ""),
          registerUndo: isFirstChange)
      })
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, resetPolyhedronColorForType typeIndex: Int)
  {
    guard let structure: Structure = sequenceStripStructure,
          typeIndex >= 0, typeIndex < structure.polyhedraDrawRanges.count else {return}
    var newColors: [SIMD4<Float>] = structure.polyhedraDrawRanges.map{$0.color}
    newColors[typeIndex] = SIMD4<Float>(color: Structure.defaultTilePolyhedronColor(at: typeIndex))
    applyPolyhedraState(
      in: structure,
      drawPolyhedra: structure.drawPolyhedra,
      visibleFlags: nil,
      colors: newColors,
      opacity: structure.polyhedraOpacity,
      clipToUnitCell: structure.polyhedraClipToUnitCell,
      actionName: NSLocalizedString("Reset Polyhedron Color", comment: ""))
  }

  func sequenceStripTiles(_ view: SequenceStripTilesView, setPolyhedraOpacity opacity: Double)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    applyPolyhedraState(
      in: structure,
      drawPolyhedra: structure.drawPolyhedra,
      visibleFlags: nil,
      colors: nil,
      opacity: opacity,
      clipToUnitCell: structure.polyhedraClipToUnitCell,
      actionName: NSLocalizedString("Change Polyhedra Opacity", comment: ""))
  }

  func sequenceStripTilesTogglePolyhedraClipToUnitCell(_ view: SequenceStripTilesView)
  {
    guard let structure: Structure = sequenceStripStructure else {return}
    applyPolyhedraState(
      in: structure,
      drawPolyhedra: structure.drawPolyhedra,
      visibleFlags: nil,
      colors: nil,
      opacity: structure.polyhedraOpacity,
      clipToUnitCell: !structure.polyhedraClipToUnitCell,
      actionName: NSLocalizedString("Toggle Clip Polyhedra to Unit Cell", comment: ""),
      reloadGeometry: true)
  }
}
