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

import Foundation
import OperationKit
import SimulationKit
import SymmetryKit
import MathKit

public class ImportProjectOperation: FKGroupOperation, @unchecked Sendable
{
  private var progressObservation: NSKeyValueObservation?

  weak var projectTreeNode: ProjectTreeNode?
  weak var outlineView: NSOutlineView?
  weak var treeController: ProjectTreeController?
  private var importedProject: iRASPAProject? = nil

  // urls are in order of selection in import panel.
  public init(projectTreeNode: ProjectTreeNode, outlineView: NSOutlineView?, treeController: ProjectTreeController, colorSets: SKColorSets, forceFieldSets: SKForceFieldSets, urls: [URL], onlyAsymmetricUnit: Bool, asMolecule: Bool, separatePolymerChains: Bool = false, asMovie: Bool) throws
  {
    self.outlineView = outlineView
    self.projectTreeNode = projectTreeNode
    self.treeController = treeController
    let displayName: String = projectTreeNode.displayName
    let windowController: NSWindowController? = outlineView?.window?.windowController

    super.init()

    // Create a new Progress-object (Progress-objects cannot be reused)
    // This progress's children are weighted: reading takes 20% and bond computation takes 80%.
    progress = Progress.discreteProgress(totalUnitCount: 100)
    progress.completedUnitCount = 0

    let readStructureOperation: ReadStructureGroupOperation = try ReadStructureGroupOperation(
      projectTreeNode: projectTreeNode,
      urls: urls,
      windowController: windowController,
      colorSets: colorSets,
      forceFieldSets: forceFieldSets,
      onlyAsymmetricUnit: onlyAsymmetricUnit,
      asMolecule: asMolecule,
      separatePolymerChains: separatePolymerChains
    )
    progress.addChild(readStructureOperation.progress, withPendingUnitCount: 20)

    self.addOperation(readStructureOperation)

    let adapterOperation = BlockOperation(block: { [weak self, weak readStructureOperation] in
      guard let self = self,
            !self.isCancelled,
            let readStructureOperation = readStructureOperation else { return }

      let sceneList: SceneList
      if asMovie
      {
        sceneList = SceneList(frames: readStructureOperation.scenes.flatMap { $0.allIRASPObjects })
      }
      else
      {
        sceneList = SceneList(scenes: readStructureOperation.scenes)
      }

      let projectStructureNode: ProjectStructureNode = ProjectStructureNode(name: displayName, sceneList: sceneList)
      self.importedProject = iRASPAProject(structureProject: projectStructureNode)

      // Non-ribbon structures get the default ball-and-stick look. Proteins/DNA already got
      // licorice + ribbon defaults during Scene import (same order as WINUI).
      projectStructureNode.sceneList.allObjects.compactMap({ $0 as? Structure }).forEach
      {
        if $0.rkRibbonSource != nil { return }
        $0.setRepresentationStyle(style: .default, colorSets: colorSets)
        $0.setRepresentationForceField(forceField: SKForceFieldSets.suggestedDisplayName(forMaterialTypeName: $0.structureMaterialType), forceFieldSets: forceFieldSets)
      }

      guard !self.isCancelled else { return }
      let computeBondsGroupOperation: ComputeBondsGroupOperation = ComputeBondsGroupOperation(structures: projectStructureNode.sceneList.allObjects, windowController: windowController)
      self.progress.addChild(computeBondsGroupOperation.progress, withPendingUnitCount: 80)

      self.addOperation(computeBondsGroupOperation)
    })

    adapterOperation.addDependency(readStructureOperation)
    self.addOperation(adapterOperation)

    progressObservation = progress.observe(\.fractionCompleted, options: [.new]) { [weak self] observedProgress, _ in
      let fraction: Double = observedProgress.fractionCompleted
      DispatchQueue.main.async { [weak self] in
        guard let self = self,
              let projectTreeNode = self.projectTreeNode,
              let row = self.outlineView?.row(forItem: projectTreeNode), row >= 0,
              let view: ProgressIndicator = self.outlineView?.view(atColumn: 0, row: row, makeIfNecessary: false) as? ProgressIndicator else
        {
          return
        }
        view.syncImportProgress(with: projectTreeNode, fraction: fraction)
      }
    }

    completionBlock = { [weak self] in
      guard let self = self else { return }
      self.progress.completedUnitCount = 100
      self.progressObservation?.invalidate()
      self.progressObservation = nil

      let wasCancelled: Bool = self.isCancelled
      let node: ProjectTreeNode? = self.projectTreeNode
      let outlineView: NSOutlineView? = self.outlineView
      let treeController: ProjectTreeController? = self.treeController
      let importedProject: iRASPAProject? = self.importedProject

      DispatchQueue.main.async {
        guard let node: ProjectTreeNode = node else { return }
        if wasCancelled
        {
          if let outlineView: NSOutlineView = outlineView
          {
            let fromItem: Any? = outlineView.parent(forItem: node)
            let childIndex: Int = outlineView.childIndex(forItem: node)
            outlineView.beginUpdates()
            treeController?.removeNode(node)
            if childIndex >= 0
            {
              outlineView.removeItems(at: IndexSet(integer: childIndex), inParent: fromItem, withAnimation: .slideLeft)
            }
            outlineView.endUpdates()
          }
          else
          {
            treeController?.removeNode(node)
          }
        }
        else
        {
          if let importedProject: iRASPAProject = importedProject
          {
            node.representedObject = importedProject
          }
          node.representedObject.isEdited = true
          node.finishImportProgressUI(in: outlineView)
        }
      }
    }
  }
}
