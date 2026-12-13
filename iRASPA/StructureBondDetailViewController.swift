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

import Cocoa
import simd
import RenderKit
import iRASPAKit
import SymmetryKit
import MathKit

class StructureBondDetailViewController: NSViewController, NSMenuItemValidation,WindowControllerConsumer, NSTableViewDataSource, NSTableViewDelegate, ProjectConsumer, Reloadable
{
  @IBOutlet private weak var bondTableView: NSTableView?
  @IBOutlet private var bondContextMenu: NSMenu?
  var observeNotifications: Bool = true
  
  weak var windowController: iRASPAWindowController?
  
  // MARK: protocol ProjectConsumer
  // =====================================================================
  
  weak var proxyProject: ProjectTreeNode?
  private weak var observedObject: Object?
  private var isViewVisible: Bool = false

  override var representedObject: Any?
  {
    didSet
    {
      if self.isViewVisible
      {
        self.updateNotificationObservers()
      }
    }
  }

  deinit
  {
    NotificationCenter.default.removeObserver(self)
  }

  private func removeCustomNotificationObservers()
  {
    NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: NotificationStrings.RendererSelectionDidChangeNotification), object: nil)
    NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: NotificationStrings.BondsShouldReloadNotification), object: nil)
  }

  private func updateNotificationObservers()
  {
    // Remove only our custom notifications; calling removeObserver(self) would also strip
    // NSTableView's delegate notification subscriptions (e.g. selectionDidChange).
    self.removeCustomNotificationObservers()
    self.observedObject = nil

    guard self.isViewVisible else { return }

    if let windowController = self.windowController
    {
      NotificationCenter.default.addObserver(self, selector: #selector(StructureBondDetailViewController.reloadData), name: NSNotification.Name(rawValue: NotificationStrings.RendererSelectionDidChangeNotification), object: windowController)
    }

    if let object = (self.representedObject as? iRASPAObject)?.object
    {
      self.observedObject = object
      NotificationCenter.default.addObserver(self, selector: #selector(StructureBondDetailViewController.reloadData), name: NSNotification.Name(rawValue: NotificationStrings.BondsShouldReloadNotification), object: object)
    }
  }
    
  override func viewDidLoad()
  {
    super.viewDidLoad()
    
    self.bondTableView?.dataSource = nil
    self.bondTableView?.delegate = nil
    
    // add viewMaxXMargin: necessary to avoid LAYOUT_CONSTRAINTS_NOT_SATISFIABLE during swiping
    self.view.autoresizingMask = [.height, .width, .maxXMargin]
    
    self.bondTableView?.doubleAction = #selector(bondViewDoubleClick(_:))
  }
  
  @objc func bondViewDoubleClick(_ sender: AnyObject)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let clickedColumn: Int = self.bondTableView?.clickedColumn, clickedColumn >= 0,
       let clickedRow: Int = self.bondTableView?.clickedRow, clickedRow >= 0,
       let identifier: String = (self.bondTableView?.tableColumns[clickedColumn].identifier).map({ $0.rawValue })
    {
      switch(identifier)
      {
      case "bondLengthColumn":
        self.bondTableView?.editColumn(clickedColumn, row: clickedRow, with: nil, select: false)
      default:
        break
      }
    }
  }
  
  override func viewWillAppear()
  {
    self.bondTableView?.needsLayout = true
    super.viewWillAppear()
    
    self.bondTableView?.dataSource = self
    self.bondTableView?.delegate = self
    
    self.reloadData()
  }
  
  override func viewDidAppear()
  {
    super.viewDidAppear()
    
    self.isViewVisible = true
    self.updateNotificationObservers()
  }
  
  // the windowController still exists when the view is there
  override func viewWillDisappear()
  {
    super.viewWillDisappear()
    
    self.isViewVisible = false
    self.observedObject = nil
    self.bondTableView?.dataSource = nil
    self.bondTableView?.delegate = nil
    
    self.removeCustomNotificationObservers()
  }
  
  
  @objc func reloadData()
  {
    if self.isViewVisible && self.observedObject !== (self.representedObject as? iRASPAObject)?.object
    {
      self.updateNotificationObservers()
    }
    self.bondTableView?.reloadData()
    self.programmaticallySetSelection()
  }
  
  func numberOfRows(in tableView: NSTableView) -> Int
  {
    if let bondViewer: BondEditor =  (self.representedObject as? iRASPAObject)?.object as? BondEditor
    {
      return bondViewer.bondSetController.arrangedObjects.count
    }
    return 0
  }
  
  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
  {
    var view: NSTableCellView? = nil
    
    if let proxyProject: ProjectTreeNode = self.proxyProject,
       let tableColumn = tableColumn,
       let bondViewer: BondEditor = (self.representedObject as? iRASPAObject)?.object as? BondEditor
    {
      let asymmetricBond: SKAsymmetricBond = bondViewer.bondSetController.arrangedObjects[row]
      
      guard let bond: SKBondNode = asymmetricBond.copies.first else {return nil}
      let bondLength = bondViewer.bondLength(bond)
      
      switch(tableColumn.identifier)
      {
      case NSUserInterfaceItemIdentifier(rawValue: "bondVisibilityColumn"):
        view = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "bondVisibility"), owner: self) as? NSTableCellView
        if let checkBox: NSButton = view?.viewWithTag(10) as? NSButton
        {
          let isVisible: Bool = asymmetricBond.isVisible && asymmetricBond.atom1.isVisible && asymmetricBond.atom2.isVisible
          checkBox.state = isVisible ? NSControl.StateValue.on : NSControl.StateValue.off
          checkBox.isEnabled = proxyProject.isEnabled
        }
      case NSUserInterfaceItemIdentifier(rawValue: "bondIdColumn"):
        view = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "bondIdRow"), owner: self) as? NSTableCellView
        view?.textField?.intValue = Int32(row)
        view?.textField?.isEditable = false
      case NSUserInterfaceItemIdentifier(rawValue: "bondFixedAtomColumn"):
        view = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "fixedAtomsInBondRow"), owner: self) as? NSTableCellView
        if let segmentedControl: NSLabelSegmentedControl = view?.viewWithTag(11) as? NSLabelSegmentedControl
        {
          segmentedControl.label = NSString(string: String(asymmetricBond.atom1.tag))
          segmentedControl.setSelected(asymmetricBond.atom1.isFixed.x, forSegment: 0)
          segmentedControl.setSelected(asymmetricBond.atom1.isFixed.y, forSegment: 1)
          segmentedControl.setSelected(asymmetricBond.atom1.isFixed.z, forSegment: 2)
          segmentedControl.isEnabled = proxyProject.isEnabled
        }
        
        if let segmentedControl: NSLabelSegmentedControl = view?.viewWithTag(12) as? NSLabelSegmentedControl
        {
          segmentedControl.label = NSString(string: String(asymmetricBond.atom2.tag))
          segmentedControl.setSelected(asymmetricBond.atom2.isFixed.x, forSegment: 0)
          segmentedControl.setSelected(asymmetricBond.atom2.isFixed.y, forSegment: 1)
          segmentedControl.setSelected(asymmetricBond.atom2.isFixed.z, forSegment: 2)
          segmentedControl.isEnabled = proxyProject.isEnabled
        }
      case  NSUserInterfaceItemIdentifier(rawValue: "bondTypeColumn"):
        view = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "bondTypeRow"), owner: self) as? NSTableCellView
        if let popUp: NSPopUpButton = view?.viewWithTag(13) as? NSPopUpButton
        {
          popUp.selectItem(at: asymmetricBond.bondType.rawValue)
          let element1: SKElement = PredefinedElements.sharedInstance.elementSet[asymmetricBond.atom1.elementIdentifier]
          let element2: SKElement = PredefinedElements.sharedInstance.elementSet[asymmetricBond.atom2.elementIdentifier]
          let maxCoordination: Int = min(element1.maximumUFFCoordination, element2.maximumUFFCoordination)
          popUp.autoenablesItems = false
          popUp.itemArray[0].isEnabled = true   // single
          popUp.itemArray[1].isEnabled = maxCoordination >= 2 ? true : false   // double
          popUp.itemArray[2].isEnabled = maxCoordination >= 2 ? true : false   // partial double
          popUp.itemArray[3].isEnabled = maxCoordination >= 3 ? true : false   // triple
          popUp.isEnabled = proxyProject.isEnabled
        }
      case NSUserInterfaceItemIdentifier(rawValue: "bondFirstAtomColumn"):
        view = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "bondFirstAtomRow"), owner: self) as? NSTableCellView
        let element: SKElement = PredefinedElements.sharedInstance.elementSet[asymmetricBond.atom1.elementIdentifier]
        view?.textField?.stringValue = element.chemicalSymbol
        view?.textField?.isEditable = false
      case NSUserInterfaceItemIdentifier(rawValue: "bondSecondAtomColumn"):
        view = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "bondSecondAtomRow"), owner: self) as? NSTableCellView
        let element: SKElement = PredefinedElements.sharedInstance.elementSet[asymmetricBond.atom2.elementIdentifier]
        view?.textField?.stringValue = element.chemicalSymbol
        view?.textField?.isEditable = false
      case NSUserInterfaceItemIdentifier(rawValue: "bondLengthColumn"):
        let allFixed: Bool = asymmetricBond.atom1.isFixed.x && asymmetricBond.atom1.isFixed.y && asymmetricBond.atom1.isFixed.z &&                          asymmetricBond.atom2.isFixed.x && asymmetricBond.atom2.isFixed.y && asymmetricBond.atom2.isFixed.z
        view = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "bondLengthRow"), owner: self) as? NSTableCellView
        view?.textField?.doubleValue = bondLength
        view?.textField?.isEditable = proxyProject.isEnabled && !allFixed
      case NSUserInterfaceItemIdentifier(rawValue: "bondLengthSliderColumn"):
        let allFixed: Bool = asymmetricBond.atom1.isFixed.x && asymmetricBond.atom1.isFixed.y && asymmetricBond.atom1.isFixed.z &&                          asymmetricBond.atom2.isFixed.x && asymmetricBond.atom2.isFixed.y && asymmetricBond.atom2.isFixed.z
        view = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "bondLengthSliderRow"), owner: self) as? NSTableCellView
        if let slider: NSSlider = view?.viewWithTag(11) as? NSSlider
        {
          slider.doubleValue = bondLength
          slider.isEnabled = proxyProject.isEnabled && !allFixed
        }
      default:
        view = nil
      }
    }
    
    return view
  }
  
  func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView?
  {
    let view: NSTableRowView = NSTableRowView()
    view.wantsLayer = true
    view.canDrawSubviewsIntoLayer = true
    return view
  }
  
  
  // MARK: Edit tableview
  // =====================================================================
  
  private func isDisplayingObject(_ object: Object) -> Bool
  {
    return (self.representedObject as? iRASPAObject)?.object === object && self.bondTableView?.dataSource != nil
  }

  func fixAsymmetricAtom(_ asymmetricAtom: SKAsymmetricAtom, to isFixed: Bool3, inObject object: Object? = nil)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode
    {
      let targetObject: Object? = object ?? (self.representedObject as? iRASPAObject)?.object
      let oldIsFixed: Bool3 = asymmetricAtom.isFixed
      
      project.undoManager.registerUndo(withTarget: self, handler: {$0.fixAsymmetricAtom(asymmetricAtom, to: oldIsFixed, inObject: targetObject)})
        
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Fix Atom", comment: ""))
      }
      
      asymmetricAtom.isFixed = isFixed
      for copy in asymmetricAtom.copies
      {
        copy.asymmetricParentAtom.isFixed = isFixed
      }
      
      proxyProject.representedObject.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: targetObject)
      if let targetObject = targetObject, self.isDisplayingObject(targetObject)
      {
        self.reloadData()
      }
    }
  }
  
  @IBAction func fixAtom1(_ sender: NSSegmentedControl)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let bondViewer: BondEditor = object as? BondEditor,
       let superView = sender.superview,
       let row: Int = self.bondTableView?.row(for: superView), row >= 0,
       row < bondViewer.bondSetController.arrangedObjects.count
    {
      self.bondTableView?.window?.makeFirstResponder(self.bondTableView)
      
      let asymmetricAtom: SKAsymmetricAtom = bondViewer.bondSetController.arrangedObjects[row].atom1
      
      let isFixed: Bool3
      if NSEvent.modifierFlags.contains(NSEvent.ModifierFlags.option)
      {
        isFixed = Bool3(sender.isSelected(forSegment: 0),sender.isSelected(forSegment: 1),sender.isSelected(forSegment: 2))
      }
      else
      {
        let state: Bool = sender.isSelected(forSegment: sender.selectedSegment)
        isFixed = Bool3(state, state, state)
      }
      self.fixAsymmetricAtom(asymmetricAtom, to: isFixed, inObject: object)
    }
  }
  
  @IBAction func fixAtom2(_ sender: NSSegmentedControl)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let bondViewer: BondEditor = object as? BondEditor,
       let superView = sender.superview,
       let row: Int = self.bondTableView?.row(for: superView), row >= 0,
       row < bondViewer.bondSetController.arrangedObjects.count
    {
      self.bondTableView?.window?.makeFirstResponder(bondTableView)
      let asymmetricAtom: SKAsymmetricAtom = bondViewer.bondSetController.arrangedObjects[row].atom2
      
      let isFixed: Bool3
      if NSEvent.modifierFlags.contains(NSEvent.ModifierFlags.option)
      {
        isFixed = Bool3(sender.isSelected(forSegment: 0),sender.isSelected(forSegment: 1),sender.isSelected(forSegment: 2))
      }
      else
      {
        let state: Bool = sender.isSelected(forSegment: sender.selectedSegment)
        isFixed = Bool3(state, state, state)
      }
      self.fixAsymmetricAtom(asymmetricAtom, to: isFixed, inObject: object)
    }
  }

  func setBondTypes(_ changes: [(index: Int, bondType: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>.SKBondType)], inObject object: Object, actionName: String)
  {
    guard !changes.isEmpty,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
          let bondViewer: BondEditor = object as? BondEditor else { return }

    let count: Int = bondViewer.bondSetController.arrangedObjects.count
    let reverseChanges: [(index: Int, bondType: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>.SKBondType)] = changes.compactMap { change in
      guard change.index >= 0 && change.index < count else { return nil }
      return (change.index, bondViewer.bondSetController.arrangedObjects[change.index].bondType)
    }
    guard !reverseChanges.isEmpty else { return }

    project.undoManager.registerUndo(withTarget: self, handler: {$0.setBondTypes(reverseChanges, inObject: object, actionName: actionName)})
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    for change in changes where change.index >= 0 && change.index < count
    {
      bondViewer.bondSetController.arrangedObjects[change.index].bondType = change.bondType
    }

    if self.isDisplayingObject(object)
    {
      self.reloadData()
    }
    self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
    self.windowController?.detailTabViewController?.renderViewController?.reloadData()

    project.isEdited = true
    self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }

  func setBondVisibilities(_ changes: [(index: Int, isVisible: Bool)], inObject object: Object, actionName: String)
  {
    guard !changes.isEmpty,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
          let bondViewer: BondEditor = object as? BondEditor else { return }

    let count: Int = bondViewer.bondSetController.arrangedObjects.count
    let reverseChanges: [(index: Int, isVisible: Bool)] = changes.compactMap { change in
      guard change.index >= 0 && change.index < count else { return nil }
      return (change.index, bondViewer.bondSetController.arrangedObjects[change.index].isVisible)
    }
    guard !reverseChanges.isEmpty else { return }

    project.undoManager.registerUndo(withTarget: self, handler: {$0.setBondVisibilities(reverseChanges, inObject: object, actionName: actionName)})
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    for change in changes where change.index >= 0 && change.index < count
    {
      bondViewer.bondSetController.arrangedObjects[change.index].isVisible = change.isVisible
    }

    if self.isDisplayingObject(object)
    {
      self.reloadData()
    }
    self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
    self.windowController?.detailTabViewController?.renderViewController?.reloadData()

    project.isEdited = true
    self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }
  
  @IBAction func changedBondType(_ sender: NSPopUpButton)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let bondViewer: BondEditor = object as? BondEditor,
       let superView = sender.superview,
       let row: Int = self.bondTableView?.row(for: superView), row >= 0,
       row < bondViewer.bondSetController.arrangedObjects.count,
       let bondType = SKAsymmetricBond .SKBondType(rawValue: sender.indexOfSelectedItem)
    {
      self.windowController?.window?.makeFirstResponder(self.bondTableView)
      
      if bondViewer.bondSetController.arrangedObjects[row].bondType != bondType
      {
        self.setBondTypes([(row, bondType)], inObject: object, actionName: NSLocalizedString("Change Bond Type", comment: ""))
      }
    }
  }
  
  func updatePositions(object: Object, atoms: [SKAsymmetricAtom], newpositions: [SIMD3<Double>], oldpositions: [SIMD3<Double>], newbonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>], newBondSelection: IndexSet, oldbonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>], oldBondSelection: IndexSet)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomViewer: AtomEditor = object as? AtomEditor
    {
      project.undoManager.registerUndo(withTarget: self, handler: {
        $0.updatePositions(object: object, atoms: atoms, newpositions: oldpositions, oldpositions: newpositions, newbonds: oldbonds, newBondSelection: oldBondSelection, oldbonds: newbonds, oldBondSelection: newBondSelection)
      })
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Bond-Length", comment: ""))
      }
      
      for i in 0..<atoms.count
      {
        atoms[i].position = newpositions[i]
        atoms[i].displacement = SIMD3<Double>(0.0,0.0,0.0)
        atomViewer.expandSymmetry(asymmetricAtom: atoms[i])
      }
      atomViewer.atomTreeController.tag()
      atomViewer.recomputeSelectionBodyFixedBasis(index: -1)
      
      if let bondViewer: BondEditor = object as? BondEditor
      {
        bondViewer.bondSetController.arrangedObjects = newbonds
        bondViewer.bondSetController.selectedObjects = newBondSelection.filteredIndexSet { $0 >= 0 && $0 < newbonds.count }
        bondViewer.bondSetController.tag()
      }
      
      object.reComputeBoundingBox()
      project.renderCamera?.boundingBox = project.renderBoundingBox
      if let structure: Structure = object as? Structure
      {
        structure.invalidatePolyhedraCache()
        structure.rebuildBackbone()
      }
      
      if self.isDisplayingObject(object)
      {
        self.reloadData()
      }
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [object])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: object)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
      
      project.isEdited = true
      document.recordProjectChange(undoManager: project.undoManager)
    }
  }

  func setBondAtomPositions(atom1: SKAsymmetricAtom, pos1: SIMD3<Double>, atom2: SKAsymmetricAtom, pos2: SIMD3<Double>)
  {
    if let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let bondViewer: BondEditor = object as? BondEditor
    {
      let isSelfBond: Bool = (atom1 === atom2)
      let targetAtoms: [SKAsymmetricAtom] = isSelfBond ? [atom1] : [atom1, atom2]
      let oldPositions: [SIMD3<Double>] = isSelfBond ? [atom1.position] : [atom1.position, atom2.position]
      let newPositions: [SIMD3<Double>] = isSelfBond ? [pos1] : [pos1, pos2]
      
      let oldArrangedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = bondViewer.bondSetController.arrangedObjects
      let oldBondSelection: IndexSet = bondViewer.bondSetController.selectedObjects
      
      for i in 0..<targetAtoms.count
      {
        targetAtoms[i].position = newPositions[i]
        bondViewer.expandSymmetry(asymmetricAtom: targetAtoms[i])
      }
      let recomputedBondNodes: [SKBondNode] = bondViewer.bonds(subset: targetAtoms)
      let newBondSelection: IndexSet = bondViewer.bondSetController.selectedAsymmetricBonds(atoms: targetAtoms, bonds: recomputedBondNodes)
      let tempController: SKBondSetController = SKBondSetController()
      tempController.arrangedObjects = oldArrangedBonds
      tempController.replaceBonds(atoms: targetAtoms, bonds: recomputedBondNodes)
      let newArrangedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = tempController.arrangedObjects

      // Restore old positions before calling updatePositions so if updatePositions guards out, model stays unmodified
      for i in 0..<targetAtoms.count
      {
        targetAtoms[i].position = oldPositions[i]
        bondViewer.expandSymmetry(asymmetricAtom: targetAtoms[i])
      }
      
      self.updatePositions(object: object, atoms: targetAtoms, newpositions: newPositions, oldpositions: oldPositions, newbonds: newArrangedBonds, newBondSelection: newBondSelection, oldbonds: oldArrangedBonds, oldBondSelection: oldBondSelection)
    }
  }

  
  @IBAction func changedBondLengthTextField(_ sender: NSTextField)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let bondViewer: BondEditor = object as? BondEditor,
       let superView = sender.superview,
       let row: Int = self.bondTableView?.row(for: superView), row >= 0,
       row < bondViewer.bondSetController.arrangedObjects.count
    {
      if let nf: NumberFormatter = sender.formatter as? NumberFormatter,
         let number: NSNumber = nf.number(from: sender.stringValue)
      {
        let asymmetricBond: SKAsymmetricBond = bondViewer.bondSetController.arrangedObjects[row]
        if let bond: SKBondNode = asymmetricBond.copies.first
        {
          let asymmetricAtom1: SKAsymmetricAtom = bond.atom1.asymmetricParentAtom
          let asymmetricAtom2: SKAsymmetricAtom = bond.atom2.asymmetricParentAtom
        
          let bondLength: Double = number.doubleValue
        
          let newPos: (SIMD3<Double>, SIMD3<Double>) = bondViewer.computeChangedBondLength(bond: bond, to: bondLength)
          setBondAtomPositions(atom1: asymmetricAtom1, pos1: newPos.0, atom2: asymmetricAtom2, pos2: newPos.1)
        }
      }
      else
      {
        // Reset text field back to current model bond length if input was invalid
        self.bondTableView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integersIn: 0..<(self.bondTableView?.numberOfColumns ?? 0)))
      }
    }
  }
  
  @IBAction func changedBondLengthSlider(_ sender: NSSlider)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let bondViewer: BondEditor = object as? BondEditor,
       let superView = sender.superview,
       let row: Int = self.bondTableView?.row(for: superView), row >= 0,
       row < bondViewer.bondSetController.arrangedObjects.count
    {
      self.windowController?.window?.makeFirstResponder(self.bondTableView)
      
      // fast way of updating: get the current-view, set properties on it, and update the rect to redraw
      if let column: Int = self.bondTableView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "bondLengthColumn")), column >= 0,
         let view: NSTableCellView = self.bondTableView?.view(atColumn: column, row: row, makeIfNecessary: false) as?  NSTableCellView,
         let textFieldBondLength: NSTextField = view.viewWithTag(10) as? NSTextField
      {
        textFieldBondLength.doubleValue = sender.doubleValue
      }
      
      
      let eventType: NSEvent.EventType? = NSApplication.shared.currentEvent?.type
      let shouldCommit: Bool = (eventType != .leftMouseDown && eventType != .leftMouseDragged)
      if shouldCommit
      {
        let asymmetricBond: SKAsymmetricBond = bondViewer.bondSetController.arrangedObjects[row]
        if let bond: SKBondNode = asymmetricBond.copies.first
        {
          let asymmetricAtom1: SKAsymmetricAtom = bond.atom1.asymmetricParentAtom
          let asymmetricAtom2: SKAsymmetricAtom = bond.atom2.asymmetricParentAtom
        
          let bondLength: Double = sender.doubleValue
        
          let newPos: (SIMD3<Double>, SIMD3<Double>) = bondViewer.computeChangedBondLength(bond: bond, to: bondLength)
          setBondAtomPositions(atom1: asymmetricAtom1, pos1: newPos.0, atom2: asymmetricAtom2, pos2: newPos.1)
        }
      }
    }
  }
  
  // MARK: Context Menu
  // =====================================================================
  
  func menuNeedsUpdate(_ menu: NSMenu)
  {
    self.bondTableView?.window?.makeFirstResponder(self.bondTableView)
  }
  
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool
  {
    guard let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled else
    {
      return false
    }
    
    if (menuItem.action == #selector(RecomputeBonds(_:)))
    {
      return (self.representedObject as? iRASPAObject)?.object is BondEditor
    }
    
    if (menuItem.action == #selector(TypeBonds(_:)))
    {
      return (self.representedObject as? iRASPAObject)?.object is BondEditor
    }
    
    return true
  }
  
  // undo for large-changes: completely replace all bonds by new ones
  func setBondState(inObject targetObject: Object? = nil, oldBonds: SKBondSetController, newBonds: SKBondSetController)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let object: Object = targetObject ?? (self.representedObject as? iRASPAObject)?.object,
       let bondViewer: BondEditor = object as? BondEditor
    {
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Recompute Bonds", comment: ""))
      }
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setBondState(inObject: object, oldBonds: newBonds, newBonds: oldBonds)})
      
      bondViewer.bondSetController = newBonds
      bondViewer.bondSetController.tag()
      (object as? Structure)?.invalidatePolyhedraCache()
      
      if self.isDisplayingObject(object)
      {
        self.reloadData()
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      project.isEdited = true
      document.recordProjectChange(undoManager: project.undoManager)
    }
  }
  
  @IBAction func RecomputeBonds(_ sender: NSMenuItem)
  {
    if let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let bondViewer: BondEditor = object as? BondEditor
    {
      let oldBonds: SKBondSetController = bondViewer.bondSetController
      
      let newBonds: SKBondSetController = SKBondSetController(arrangedObjects: bondViewer.computeBonds(cancelHandler: {return false}, updateHandler: {}))
      newBonds.tag()
      
      self.setBondState(inObject: object, oldBonds: oldBonds, newBonds: newBonds)
    }
  }
  
  @IBAction func TypeBonds(_ sender: NSMenuItem)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let bondViewer: BondEditor = object as? BondEditor
    {
      let previousTypes: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>.SKBondType] = bondViewer.bondSetController.arrangedObjects.map { $0.bondType }
      bondViewer.typeBonds()
      var changes: [(index: Int, bondType: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>.SKBondType)] = []
      for i in 0..<min(previousTypes.count, bondViewer.bondSetController.arrangedObjects.count)
      {
        let newType = bondViewer.bondSetController.arrangedObjects[i].bondType
        if newType != previousTypes[i]
        {
          bondViewer.bondSetController.arrangedObjects[i].bondType = previousTypes[i]
          changes.append((i, newType))
        }
      }
      self.setBondTypes(changes, inObject: object, actionName: NSLocalizedString("Type Bonds", comment: ""))
    }
  }
  
  @IBAction func toggleBondVisiblity(_ sender: NSButton)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let bondViewer: BondEditor = object as? BondEditor,
       let row: Int = self.bondTableView?.row(for: sender), row >= 0
    {
      let toggledState: Bool = sender.state == NSControl.StateValue.on
      var changes: [(index: Int, isVisible: Bool)] = []
      if NSEvent.modifierFlags.contains(NSEvent.ModifierFlags.option)
      {
        for i in 0..<bondViewer.bondSetController.arrangedObjects.count
        {
          if bondViewer.bondSetController.arrangedObjects[i].isVisible != toggledState
          {
            changes.append((i, toggledState))
          }
        }
      }
      else if row < bondViewer.bondSetController.arrangedObjects.count
      {
        if bondViewer.bondSetController.arrangedObjects[row].isVisible != toggledState
        {
          changes.append((row, toggledState))
        }
      }
      if changes.isEmpty
      {
        if row < (self.bondTableView?.numberOfRows ?? 0),
           let col: Int = self.bondTableView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "bondVisibilityColumn")), col >= 0
        {
          self.bondTableView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: col))
        }
      }
      else
      {
        self.setBondVisibilities(changes, inObject: object, actionName: NSLocalizedString("Change Bond Visibility", comment: ""))
      }
    }
  }
  
  // MARK: Delete selection
  // =====================================================================
  
  override func keyDown(with event: NSEvent)
  {
    // interpretKeyEvents makes 'deleteBackward' and 'deleteForward' work
    self.interpretKeyEvents([event])
  }
  
  override func deleteBackward(_ sender: Any?)
  {
    deleteSelection()
  }
  
  override func deleteForward(_ sender: Any?)
  {
    deleteSelection()
  }
  
  func deleteSelection()
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let bondViewer: BondEditor = object as? BondEditor
    {
      let indexSet: IndexSet = bondViewer.bondSetController.selectedObjects
      guard !indexSet.isEmpty else { return }
      let selectedBonds: [SKAsymmetricBond] = bondViewer.bondSetController.arrangedObjects[indexSet]
      
      deleteSelectedBondsFor(object: object, bonds: selectedBonds, from: indexSet)
    }
  }
  
  func deleteSelectedBondsFor(object: Object, bonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>], from indexSet: IndexSet)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let bondViewer: BondEditor = object as? BondEditor
    {
      project.undoManager.registerUndo(withTarget: self, handler: {$0.insertSelectedBondsIn(object: object, bonds: bonds, at: indexSet)})
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Delete Bonds", comment: ""))
      }
      
      let observeNotificationsStored: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = observeNotificationsStored }

      let isDisplaying: Bool = self.isDisplayingObject(object)
      if isDisplaying
      {
        self.bondTableView?.beginUpdates()
      }
      
      bondViewer.bondSetController.arrangedObjects.remove(at: indexSet)
      bondViewer.bondSetController.selectedObjects = []
      bondViewer.bondSetController.tag()
      (object as? Structure)?.invalidatePolyhedraCache()
      
      if isDisplaying, let bondTableView = bondTableView, bondTableView.numberOfRows > 0
      {
        bondTableView.removeRows(at: indexSet, withAnimation: .slideLeft)
      }
    
      if isDisplaying
      {
        self.bondTableView?.endUpdates()
        if let bondTableView = self.bondTableView, bondTableView.numberOfRows > 0
        {
          let idCol: Int = bondTableView.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "bondIdColumn"))
          if idCol >= 0
          {
            bondTableView.reloadData(forRowIndexes: IndexSet(integersIn: 0..<bondTableView.numberOfRows), columnIndexes: IndexSet(integer: idCol))
          }
        }
      }
    
      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    }
  }
  
  func insertSelectedBondsIn(object: Object, bonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>], at indexSet: IndexSet)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let bondViewer: BondEditor = object as? BondEditor
    {
      project.undoManager.registerUndo(withTarget: self, handler: {$0.deleteSelectedBondsFor(object: object, bonds: bonds, from: indexSet)})
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Insert Bonds", comment: ""))
      }
      let observeNotificationsStored: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = observeNotificationsStored }

      let isDisplaying: Bool = self.isDisplayingObject(object)
      if isDisplaying
      {
        self.bondTableView?.beginUpdates()
      }
      
      bondViewer.bondSetController.arrangedObjects.insertItems(bonds, atIndexes: indexSet)
      bondViewer.bondSetController.selectedObjects.formUnion(indexSet)
      bondViewer.bondSetController.tag()
      (object as? Structure)?.invalidatePolyhedraCache()
      
      if isDisplaying, let bondTableView = bondTableView
      {
        bondTableView.insertRows(at: indexSet, withAnimation: .slideLeft)
        bondTableView.selectRowIndexes(indexSet, byExtendingSelection: true)
      }
      
      if isDisplaying
      {
        self.bondTableView?.endUpdates()
        if let bondTableView = self.bondTableView, bondTableView.numberOfRows > 0
        {
          let idCol: Int = bondTableView.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "bondIdColumn"))
          if idCol >= 0
          {
            bondTableView.reloadData(forRowIndexes: IndexSet(integersIn: 0..<bondTableView.numberOfRows), columnIndexes: IndexSet(integer: idCol))
          }
        }
      }
      
      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    }
  }

  // MARK: Selection
  // =====================================================================
  
  func programmaticallySetSelection()
  {
    if let bondViewer: BondEditor = (self.representedObject as? iRASPAObject)?.object as? BondEditor
    {
      // avoid sending notification due to selection change
      let observeNotificationsStored: Bool = self.observeNotifications
      self.observeNotifications = false
      
      let indexSet: IndexSet = bondViewer.bondSetController.selectedObjects
      self.bondTableView?.selectRowIndexes(indexSet, byExtendingSelection: false)
      
      self.observeNotifications = observeNotificationsStored
    }
  }
  
  func tableView(_ tableView: NSTableView, selectionIndexesForProposedSelection proposedSelectionIndexes: IndexSet) -> IndexSet
  {
    var selectedBonds: IndexSet = proposedSelectionIndexes
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let bondViewer: BondEditor = (self.representedObject as? iRASPAObject)?.object as? BondEditor
    {
      // add the bonds due the atom selection (including group children)
      let asymmetricAtoms: Set<SKAsymmetricAtom> = Set(bondViewer.atomTreeController.selectedTreeNodes.flatMap{$0.flattenedNodes()}.map{$0.representedObject})
    
      // add also all the bonds that are connected to a selected atom
      for (index, bond) in bondViewer.bondSetController.arrangedObjects.enumerated()
      {
        if(asymmetricAtoms.contains(bond.atom1) ||
           asymmetricAtoms.contains(bond.atom2))
        {
          selectedBonds.insert(index)
        }
      }
    }
    return selectedBonds
  }
  
  func setCurrentSelection(object: Object, atomSelection: Set<SKAtomTreeNode>, previousAtomSelection: Set<SKAtomTreeNode>, bondSelection: IndexSet, previousBondSelection: IndexSet)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
      let bondViewer: BondEditor = object as? BondEditor
    {
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Bond Selection", comment: ""))
      }
      
      // save off the current selectedNode and current selection for undo/redo
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setCurrentSelection(object: object, atomSelection: previousAtomSelection, previousAtomSelection: atomSelection, bondSelection: previousBondSelection, previousBondSelection: bondSelection)})
    
      bondViewer.atomTreeController.selectedTreeNodes = atomSelection
      bondViewer.bondSetController.selectedObjects = bondSelection
    
      // reload the selection in the renderer
      self.windowController?.detailTabViewController?.renderViewController?.reloadRenderDataSelectedInternalBonds()
    
      if (project.undoManager.isUndoing || project.undoManager.isRedoing) && self.isDisplayingObject(object)
      {
        self.reloadData()
      }
    }
  }
  
  func tableViewSelectionDidChange(_ notification: Notification)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let bondViewer: BondEditor = object as? BondEditor,
       let selectedBonds: IndexSet = self.bondTableView?.selectedRowIndexes
    {
      if (self.observeNotifications && !(project.undoManager.isUndoing || project.undoManager.isRedoing))
      {
        guard selectedBonds != bondViewer.bondSetController.selectedObjects else { return }
        setCurrentSelection(object: object, atomSelection: bondViewer.atomTreeController.selectedTreeNodes, previousAtomSelection: bondViewer.atomTreeController.selectedTreeNodes, bondSelection: selectedBonds, previousBondSelection: bondViewer.bondSetController.selectedObjects)
      }
    }
  }
}
