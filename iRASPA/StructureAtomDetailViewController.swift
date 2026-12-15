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
import LogViewKit
import RenderKit
import iRASPAKit
import SymmetryKit
import SimulationKit
import MathKit

class StructureAtomDetailViewController: NSViewController, NSMenuItemValidation, NSMenuDelegate, WindowControllerConsumer, NSOutlineViewDataSource, NSOutlineViewDelegate, ProjectConsumer, Reloadable
{
  @IBOutlet private weak var atomOutlineView: AtomOutlineView?
  @IBOutlet private weak var atomNetChargeTextField: AtomNetChargeTextField?
  @IBOutlet private var atomContextMenu: NSMenu?
  @IBOutlet private weak var replaceAminoAcidMenuItem: NSMenuItem?
  
  private var replaceAminoAcidSubmenu: NSMenu?
  private var groupStyleMenuItem: NSMenuItem?
  private var groupStyleSubmenu: NSMenu?
  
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
      let newObject: Object? = (self.representedObject as? iRASPAObject)?.object
      if self.observedObject !== newObject
      {
        self.filterContent = false
      }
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
    NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: NotificationStrings.AtomsShouldReloadNotification), object: nil)
  }

  private func updateNotificationObservers()
  {
    // Remove only our custom notifications; calling removeObserver(self) would also strip
    // NSOutlineView's delegate notification subscriptions (e.g. selectionDidChange).
    self.removeCustomNotificationObservers()
    self.observedObject = nil

    guard self.isViewVisible,
          let object: Object = (self.representedObject as? iRASPAObject)?.object else
    {
      return
    }

    self.observedObject = object
    NotificationCenter.default.addObserver(self, selector: #selector(StructureAtomDetailViewController.setSelectionFromExternalSource), name: NSNotification.Name(rawValue: NotificationStrings.RendererSelectionDidChangeNotification), object: object)
    NotificationCenter.default.addObserver(self, selector: #selector(StructureAtomDetailViewController.reloadAllData), name: NSNotification.Name(rawValue: NotificationStrings.AtomsShouldReloadNotification), object: object)
  }
  
  var observeNotifications: Bool = true
  var filterContent: Bool = false
  
  
  private var draggedNodes: [Any] = []
 
  var fractionalFormatter: FractionalNumberFormatter = FractionalNumberFormatter()
  var occupancyFormatter: OccupancyNumberFormatter = OccupancyNumberFormatter()
  var cartesianFormatter: CartesianNumberFormatter = CartesianNumberFormatter()
  var chargeFormatter: ChargeNumberFormatter = ChargeNumberFormatter()
  var fullPrecisionNumberFormatter: FullPrecisionNumberFormatter = FullPrecisionNumberFormatter()
  
  // ViewDidLoad: bounds are not yet set (do not do geometry-related etup here)
  override func viewDidLoad()
  {
    super.viewDidLoad()
    
    self.atomOutlineView?.dataSource = nil
    self.atomOutlineView?.delegate = nil
    
    // check that it works with strong-references off (for compatibility with 'El Capitan')
    self.atomOutlineView?.stronglyReferencesItems = false
    
    // add viewMaxXMargin: necessary to avoid LAYOUT_CONSTRAINTS_NOT_SATISFIABLE during swiping
    self.view.autoresizingMask = [.height, .width, .maxXMargin]
        
    self.atomOutlineView?.registerForDraggedTypes([NSPasteboardTypeAtomTreeNode])
    
    self.atomOutlineView?.setDraggingSourceOperationMask(.every, forLocal: true)
    self.atomOutlineView?.setDraggingSourceOperationMask(.every, forLocal: false)
    
    self.atomOutlineView?.doubleAction = #selector(atomOutlineViewDoubleClick(_:))
  }
  
  @objc func atomOutlineViewDoubleClick(_ sender: AnyObject)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let clickedColumn: Int = self.atomOutlineView?.clickedColumn,
       let clickedRow: Int = self.atomOutlineView?.clickedRow, clickedRow >= 0
    {
      if clickedColumn >= 0
      {
        if let identifier: String = self.atomOutlineView?.tableColumns[clickedColumn].identifier.rawValue
        {
          switch(identifier)
          {
          case "atomNameColumn", "atomElementColumn", "atomUniqueForceFieldIdentifierColumn", "atomOccupancyColumn","atomPositionXColumn", "atomPositionYColumn", "atomPositionZColumn", "atomChargeColumn":
            self.atomOutlineView?.editColumn(clickedColumn, row: clickedRow, with: nil, select: false)
          default:
            break
          }
        }
      }
      else
      {
        if let node: SKAtomTreeNode = self.atomOutlineView?.item(atRow: clickedRow) as? SKAtomTreeNode,
           node.representedObject.symmetryType == .container
        {
          self.atomOutlineView?.editColumn(-1, row: clickedRow, with: nil, select: false)
        }
      }
    }
  }
  
  override func viewWillAppear()
  {
    self.atomOutlineView?.needsLayout = true
    super.viewWillAppear()
    
    self.atomOutlineView?.dataSource = self
    self.atomOutlineView?.delegate = self
    
    self.setupReplaceAminoAcidMenuIfNeeded()
    self.setupAtomColorMenuIfNeeded()
    self.setupGroupStyleMenuIfNeeded()
    self.reloadData()
  }
  
  override func viewDidAppear()
  {
    super.viewDidAppear()
    
    self.setupReplaceAminoAcidMenuIfNeeded()
    
    self.isViewVisible = true
    self.updateNotificationObservers()
  }
  
  override func viewWillDisappear()
  {
    super.viewWillDisappear()
    
    self.isViewVisible = false
    self.observedObject = nil
    self.atomOutlineView?.dataSource = nil
    self.atomOutlineView?.delegate = nil
    
    self.removeCustomNotificationObservers()
  }
  
  
  
  
  func updateNetChargeTextField()
  {
    if let atomViewer: AtomViewer = (self.representedObject as? iRASPAObject)?.object as? AtomViewer
    {
      let asymmetricAtoms: [SKAsymmetricAtom] = atomViewer.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
      let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
      let netCharge: Double = atoms.map{$0.asymmetricParentAtom.charge}.reduce(0.0, +)
      self.atomNetChargeTextField?.doubleValue = netCharge
    }
    else
    {
      self.atomNetChargeTextField?.stringValue = ""
    }
  }
  
  @objc func reloadAllData()
  {
    self.reloadData(filter: true)
    self.programmaticallySetSelection()
    self.updateNetChargeTextField()
  }
  
  func reloadData()
  {
    self.reloadData(filter: true)
    self.programmaticallySetSelection()
    self.updateNetChargeTextField()
  }
  
  func reloadDataFull()
  {
    self.reloadData(filter: true)
  }
  
  
  func reloadData(filter updateFilter: Bool)
  {
    if self.isViewVisible && self.observedObject !== (self.representedObject as? iRASPAObject)?.object
    {
      self.updateNotificationObservers()
    }
    if let atomViewer: AtomViewer = (self.representedObject as? iRASPAObject)?.object as? AtomViewer
    {
      let treeController: SKAtomTreeController = atomViewer.atomTreeController
      self.observeNotifications = false
      
      if (updateFilter)
      {
        treeController.updateFilteredNodes()
      }
      
      // Drops all the visible row views and cell views, and re-acquires them all. The selection is lost.
      self.atomOutlineView?.reloadData()
      
      if (filterContent)
      {
        self.atomOutlineView?.expandItem(nil, expandChildren: true)
      }
      
      
      self.syncOutlineSelectionFromModel()

      self.observeNotifications = true
    }
    else
    {
      // Drops all the visible row views and cell views, and re-acquires them all. The selection is lost.
      self.atomOutlineView?.reloadData()
    }
    
    
    self.updateNetChargeTextField()
  }
  
  
  // MARK: NSOutlineView required datasource methods
  // =====================================================================
  
  
  // Returns the number of child items encompassed by a given item
  
  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int
  {
    if(item==nil)
    {
      if let atomViewer: AtomViewer =  (self.representedObject as? iRASPAObject)?.object as? AtomViewer
      {
        return filterContent ? atomViewer.atomTreeController.filteredRootNodes.count : atomViewer.atomTreeController.rootNodes.count
      }
      return 0
    }
    else
    {
      if let node: SKAtomTreeNode = item as? SKAtomTreeNode
      {
        return filterContent ? node.filteredAndSortedNodes.count : node.childNodes.count
      }
      return 0
    }
  }
  
  
  // Returns the child item at the specified index of a given item
  func outlineView(_ outlineView: NSOutlineView, child index: Int,ofItem item: Any?) -> Any
  {
    if(item == nil)
    {
      if let atomViewer: AtomViewer =  (self.representedObject as? iRASPAObject)?.object as? AtomViewer
      {
        return filterContent ? atomViewer.atomTreeController.filteredRootNodes[index] : atomViewer.atomTreeController.rootNodes[index]
      }
    }
    else
    {
      if let node: SKAtomTreeNode = (item as? SKAtomTreeNode)
      {
        return filterContent ? node.filteredAndSortedNodes[index] : node.childNodes[index]
      }
    }
    
    return 0
  }
  
  // Returns a Boolean value that indicates whether the a given item is expandable
  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool
  {
    if let node: SKAtomTreeNode = (item as? SKAtomTreeNode)
    {
      return filterContent ? !node.filteredAndSortedNodes.isEmpty : !node.childNodes.isEmpty
    }
    return false
  }
  
  func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView?
  {
    var view: NSTableCellView? = nil
    
    if let proxyProject: ProjectTreeNode = self.proxyProject,
       let atomViewer: AtomViewer = (representedObject as? iRASPAObject)?.object as? AtomViewer,
       let node: SKAtomTreeNode = item as? SKAtomTreeNode
    {
      let isAtomEditor: Bool = (representedObject as? iRASPAObject)?.object is AtomEditor
      
      let atomNode: SKAsymmetricAtom = node.representedObject
      if (node.isGroup)
      {
        let localview: NSView? = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomGroupRow"), owner: self)

        // group-row
        if tableColumn == nil
        {
          if let checkBox: NSButton = localview?.viewWithTag(10) as? NSButton
          {
            checkBox.state = atomNode.isVisible ? NSControl.StateValue.on : NSControl.StateValue.off
            checkBox.isEnabled = atomNode.isVisibleEnabled && proxyProject.isEnabled
            checkBox.toolTip = "Show this group and everything under it"
          }
          if let textField: NSTextField = localview?.viewWithTag(11) as? NSTextField
          {
            textField.isBezeled = false
            textField.drawsBackground = false
            textField.stringValue = atomNode.displayName
            textField.alignment = .left
            textField.isEditable = proxyProject.isEnabled && isAtomEditor
          }
          (localview as? AtomGroupStackView)?.configureHorizontalLayout()
          let badgeText: String? = node.styleOverride != .inherit ? node.styleOverride.shortBadge : nil
          let badgeToolTip: String? = node.styleOverride != .inherit
            ? String(format: NSLocalizedString("Style override: %@", comment: ""), node.styleOverride.displayName)
            : nil
          (localview as? AtomGroupStackView)?.configureStyleBadge(text: badgeText, toolTip: badgeToolTip)
          return localview
        }
      }
      else if let tableColumn = tableColumn
      {
        switch(tableColumn.identifier)
        {
        case NSUserInterfaceItemIdentifier(rawValue: "atomVisibilityColumn"):
          view = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomVisibility"), owner: self) as? NSTableCellView
          if let checkBox: NSButton = view?.viewWithTag(10) as? NSButton
          {
            checkBox.state = atomNode.isVisible ? NSControl.StateValue.on : NSControl.StateValue.off
            checkBox.isEnabled = atomNode.isVisibleEnabled && proxyProject.isEnabled
          }
        case NSUserInterfaceItemIdentifier(rawValue: "atomFixedColumn"):
          view = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomFixed"), owner: self) as? NSTableCellView
          if let segmentedControl: NSLabelSegmentedControl = view?.viewWithTag(11) as? NSLabelSegmentedControl
          {
            segmentedControl.label = NSString(string: String(atomNode.tag))
            segmentedControl.setLabel("", forSegment: 0)
            segmentedControl.setLabel("", forSegment: 1)
            segmentedControl.setLabel("", forSegment: 2)
            segmentedControl.setSelected(atomNode.isFixed.x, forSegment: 0)
            segmentedControl.setSelected(atomNode.isFixed.y, forSegment: 1)
            segmentedControl.setSelected(atomNode.isFixed.z, forSegment: 2)
            segmentedControl.setEnabled(true, forSegment: 0)
            segmentedControl.setEnabled(true, forSegment: 1)
            segmentedControl.setEnabled(true, forSegment: 2)
            segmentedControl.isEnabled = proxyProject.isEnabled && isAtomEditor
          }
        case NSUserInterfaceItemIdentifier(rawValue: "atomNameColumn"):
          view = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomName"), owner: self) as? NSTableCellView
          view?.textField?.stringValue = atomNode.displayName
          view?.textField?.isEditable = node.isEditable && proxyProject.isEnabled && isAtomEditor
          var nameToolTip: String = NSLocalizedString("copies", comment: "copies") + " (\(atomNode.numberOfCopies)), " + NSLocalizedString("duplicates", comment: "duplicates")  + " (\(atomNode.numberOfDuplicates))"
          let effectiveStyle: SKAtomGroupStyleOverride = node.effectiveStyleOverride.style
          if effectiveStyle != .inherit
          {
            let suffix: String = node.styleOverride != .inherit
              ? String(format: NSLocalizedString("Style override: %@", comment: ""), effectiveStyle.displayName)
              : String(format: NSLocalizedString("Inherited style: %@", comment: ""), effectiveStyle.displayName)
            nameToolTip += " — " + suffix
          }
          view?.toolTip = nameToolTip
          if let view: NSTableCellView = view
          {
            let colorDot: AtomColorDot = AtomColorDot.installed(in: view)
            colorDot.color = atomNode.color
            colorDot.isOverridden = atomNode.colorOverride != nil
            colorDot.isEnabled = proxyProject.isEnabled
            colorDot.target = self
            colorDot.action = #selector(atomColorDotClicked(_:))
            colorDot.toolTip = atomNode.colorOverride != nil ? NSLocalizedString("Custom atom color (click to change)", comment: "") : NSLocalizedString("Atom color from the color scheme (click to change)", comment: "")
          }
case NSUserInterfaceItemIdentifier(rawValue: "atomElementColumn"):
          view = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomElement"), owner: self) as? NSTableCellView
         
          view?.textField?.stringValue = PredefinedElements.sharedInstance.elementSet[node.representedObject.elementIdentifier].chemicalSymbol
          view?.textField?.textColor = NSColor.controlTextColor
          view?.textField?.font = NSFont.systemFont(ofSize: view?.textField?.font?.pointSize ?? 18.0, weight: NSFont.Weight.regular)
          
          view?.textField?.isEditable = node.isEditable && proxyProject.isEnabled && isAtomEditor
          if let _ = (self.representedObject as? iRASPAObject)?.object as? RKRenderPrimitiveSource
          {
            view?.textField?.isEditable = false
          }
        case NSUserInterfaceItemIdentifier(rawValue: "atomUniqueForceFieldIdentifierColumn"):
          view = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomUniqueForceFieldIdentifier"), owner: self) as? NSTableCellView
          view?.textField?.stringValue = node.representedObject.uniqueForceFieldName
          if let document: iRASPADocument = self.windowController?.currentDocument,
             let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure
          {
            if document.forceFieldSets[structure.atomForceFieldIdentifier]?[node.representedObject.uniqueForceFieldName] != nil
            {
              view?.textField?.textColor = NSColor.controlTextColor
              view?.textField?.font = NSFont.systemFont(ofSize: view?.textField?.font?.pointSize ?? 13.0, weight: NSFont.Weight.regular)
            }
            else
            {
              view?.textField?.textColor = NSColor.systemRed
              view?.textField?.font = NSFont.systemFont(ofSize: view?.textField?.font?.pointSize ?? 13.0, weight: NSFont.Weight.bold)
            }
          }
          else
          {
            view?.textField?.textColor = NSColor.controlTextColor
            view?.textField?.font = NSFont.systemFont(ofSize: view?.textField?.font?.pointSize ?? 13.0, weight: NSFont.Weight.regular)
          }
          
          view?.textField?.isEditable = node.isEditable && proxyProject.isEnabled && isAtomEditor
          if let _ = (self.representedObject as? iRASPAObject)?.object as? RKRenderPrimitiveSource
          {
            view?.textField?.isEditable = false
          }
        case NSUserInterfaceItemIdentifier(rawValue: "atomOccupancyColumn"):
          view = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomOccupancy"), owner: self) as? NSTableCellView
          view?.textField?.doubleValue=atomNode.occupancy
          view?.textField?.formatter = occupancyFormatter
          view?.textField?.isEditable = node.isEditable && proxyProject.isEnabled && isAtomEditor
        case NSUserInterfaceItemIdentifier(rawValue: "atomPositionXColumn"):
          view = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomPositionX"), owner: self) as? NSTableCellView
          view?.textField?.doubleValue=atomNode.position.x
          view?.textField?.formatter = atomViewer.isFractional ? fractionalFormatter : cartesianFormatter
          view?.textField?.isEditable = node.isEditable && proxyProject.isEnabled && isAtomEditor
        case NSUserInterfaceItemIdentifier(rawValue: "atomPositionYColumn"):
          view = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomPositionY"), owner: self) as? NSTableCellView
          view?.textField?.doubleValue=atomNode.position.y
          view?.textField?.formatter = atomViewer.isFractional ? fractionalFormatter : cartesianFormatter
          view?.textField?.isEditable = node.isEditable && proxyProject.isEnabled && isAtomEditor
        case NSUserInterfaceItemIdentifier(rawValue: "atomPositionZColumn"):
          view = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomPositionZ"), owner: self) as? NSTableCellView
          view?.textField?.doubleValue=atomNode.position.z
          view?.textField?.formatter = atomViewer.isFractional ? fractionalFormatter : cartesianFormatter 
          view?.textField?.isEditable = node.isEditable && proxyProject.isEnabled && isAtomEditor
        case NSUserInterfaceItemIdentifier(rawValue: "atomChargeColumn"):
          view = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomCharge"), owner: self) as? NSTableCellView
          view?.textField?.doubleValue=atomNode.charge
          view?.textField?.formatter = chargeFormatter
          view?.textField?.isEditable = node.isEditable && proxyProject.isEnabled && isAtomEditor
        default:
          view = nil
        }
      }
    }
    
    return view
  }
  
  func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool
  {
    if let node = item as? SKAtomTreeNode
    {
      return node.isGroup
    }
    
    return false
  }
  
  
  func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView?
  {
    if let rowView: AtomTableRowView = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomTableRowView"), owner: self) as? AtomTableRowView
    {
      if let item: SKAtomTreeNode = item as? SKAtomTreeNode
      {
        rowView.isImplicitelySelected = item.isImplicitelySelected
      }
      
      return rowView
    }
    return nil
  }
  
  func outlineView(_ outlineView: NSOutlineView, didAdd rowView: NSTableRowView, forRow row: Int)
  {
    for view in rowView.subviews
    {
      if let view = view as? AtomGroupStackView
      {
        view.isSelected = rowView.isSelected
        view.needsDisplay = true
      }
    }
    if let item: SKAtomTreeNode = outlineView.item(atRow: row) as? SKAtomTreeNode
    {
      (rowView as? AtomTableRowView)?.isImplicitelySelected = item.isImplicitelySelected
    }
    rowView.needsDisplay = true
  }
  
  func outlineView(_ outlineView: NSOutlineView, didRemove rowView: NSTableRowView, forRow row: Int)
  {
    rowView.isSelected = false
    (rowView as? AtomTableRowView)?.isImplicitelySelected = false
  }
  
  
  func convertSelectionToFilteredSelection()
  {
    // avoid sending notification due to selection change
    observeNotifications = false
    
    if let atomViewer: AtomViewer = (self.representedObject as? iRASPAObject)?.object as? AtomViewer
    {
      let selectedNodes:[SKAtomTreeNode] = atomViewer.atomTreeController.selectedNodes
      
      atomViewer.atomTreeController.setSelectedNodes([])
      
      self.atomOutlineView?.selectRowIndexes(IndexSet(), byExtendingSelection: false)
      
      for node in selectedNodes
      {
        if let index: Int = self.atomOutlineView?.row(forItem: node)
        {
          if (index>=0)
          {
            atomViewer.atomTreeController.addSelectionNode(node)
            self.atomOutlineView?.selectRowIndexes(NSIndexSet(index: index) as IndexSet, byExtendingSelection: true)
          }
        }
      }
    }
    
    observeNotifications = true
    
    //self.atomOutlineView.reloadData()
  }
  
  
  
  // MARK: Copy / Paste / Cut / Delete
  // =====================================================================
  
  @objc func copy(_ sender: AnyObject)
  {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    
    if let atomViewer: AtomViewer = (self.representedObject as? iRASPAObject)?.object as? AtomViewer
    {
      pasteboard.writeObjects(atomViewer.readySelectedAtomsForCopyAndPaste())
    }
  }
  
  @objc func paste(_ sender: AnyObject)
  {
    let selectedRow: Int = self.atomOutlineView?.selectedRow ?? -1
    let selectedAtom: SKAtomTreeNode? = selectedRow >= 0 ? (self.atomOutlineView?.item(atRow: selectedRow) as? SKAtomTreeNode) : nil
    
    
    if let proxyProject: ProjectTreeNode = self.proxyProject,
       let _: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let object: Object = (self.representedObject as? iRASPAObject)?.object
    {
      if !proxyProject.isEditable
      {
        LogQueue.shared.warning(destination: windowController, message: "Paste unsuccesful: project is not editable.")
        return
      }
      
      if !proxyProject.isEnabled
      {
        LogQueue.shared.warning(destination: windowController, message: "Paste unsuccesful: project is temporary disabled.")
        return
      }
      
      let pasteboard = NSPasteboard.general
      if let objects: [SKAtomTreeNode] = pasteboard.readObjects(forClasses: [SKAtomTreeNode.self], options: nil) as? [SKAtomTreeNode],
         !objects.isEmpty
      {
        let asymmetricAtoms: [SKAsymmetricAtom] = objects.flatMap { $0.flattenedLeafNodes() }.map { $0.representedObject }
        
        let indexPath: IndexPath = selectedAtom?.indexPath ?? [-1]
        let insertionIndex: Int = (indexPath.last ?? -1) + 1
        let prefixIndexPath = indexPath.dropLast()
        
        let indexPaths = Array(0..<objects.count).map{prefixIndexPath + IndexPath(index: insertionIndex + $0)}
        
        var pastedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = []
        var pastedBondIndexes: IndexSet = []
        if let structure: Structure = object as? Structure
        {
          if let document: iRASPADocument = self.windowController?.currentDocument
          {
            structure.setRepresentationColorScheme(colorSets: document.colorSets, for: asymmetricAtoms)
            structure.setRepresentationForceField(forceField: structure.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets, for: asymmetricAtoms)
          }
          structure.setRepresentationType(type: structure.atomRepresentationType, for: asymmetricAtoms)
          
          structure.convertToNativePositions(newAtoms: objects)
          for atom in asymmetricAtoms
          {
            structure.expandSymmetry(asymmetricAtom: atom)
          }
          let newBondNodes: [SKBondNode] = structure.bonds(subset: asymmetricAtoms)
          if !newBondNodes.isEmpty
          {
            let tempBondController: SKBondSetController = SKBondSetController(arrangedObjects: [])
            tempBondController.bonds = newBondNodes
            pastedBonds = tempBondController.arrangedObjects
            let baseCount: Int = structure.bondSetController.arrangedObjects.count
            pastedBondIndexes = IndexSet(integersIn: baseCount..<(baseCount + pastedBonds.count))
          }
        }
                
        self.insertSelectedAtomsIn(object: object, atoms: objects, at: indexPaths, bonds: pastedBonds, at: pastedBondIndexes)
      }
    }
  }
  
  @objc func cut(_ sender: AnyObject)
  {
    if let atomViewer: AtomEditor = (self.representedObject as? iRASPAObject)?.object as? AtomEditor
    {
      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()
  
      let nodes: [SKAtomTreeNode] = atomViewer.readySelectedAtomsForCopyAndPaste()
      pasteboard.writeObjects(nodes)
      self.deleteSelection()
    }
  }
  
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
  
  
  
  // MARK: methods for adding and removing projects
  // =====================================================================

  private func isDisplayingObject(_ object: Object) -> Bool
  {
    return (self.representedObject as? iRASPAObject)?.object === object && self.atomOutlineView?.dataSource != nil
  }

  @IBAction func addGroupAtom(_ sender: AnyObject)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let proxyProject = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let object = (self.representedObject as? iRASPAObject)?.object,
       let atomEditor: AtomEditor = object as? AtomEditor
    {
      let observeNotificationsStored: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = observeNotificationsStored }

      var selectedNode: SKAtomTreeNode? = nil
      var atomGroupTreeNode: SKAtomTreeNode
      var atomGroupNode: SKAsymmetricAtom
      
      let displayName: String = PredefinedElements.sharedInstance.elementSet[6].chemicalSymbol
      let color: NSColor = document.colorSets[atomEditor.atomColorSchemeIdentifier]?[displayName] ?? NSColor.black
      let drawRadius: Double = (object as? Structure)?.drawRadius(elementId: 6) ?? 1.0
      let bondDistanceCriteria: Double = document.forceFieldSets[atomEditor.atomForceFieldIdentifier]?[displayName]?.userDefinedRadius ?? 1.0
      
      atomGroupNode = SKAsymmetricAtom(displayName: displayName, elementId: 6, uniqueForceFieldName: displayName, position: SIMD3<Double>(0,0,0), charge: 0.0, color: color, drawRadius: drawRadius, bondDistanceCriteria: bondDistanceCriteria, occupancy: 1.0)
      atomGroupNode.displayName = "New group"
      atomGroupNode.symmetryType = .container
      atomEditor.expandSymmetry(asymmetricAtom: atomGroupNode)
      atomGroupTreeNode = SKAtomTreeNode(representedObject: atomGroupNode, isGroup: true)
      atomGroupTreeNode.matchesFilter = true
      
      if let clickedRowContextMenu = self.atomOutlineView?.clickedRow
      {
        if !project.undoManager.isUndoing
        {
          project.undoManager.setActionName(NSLocalizedString("Add Atom-Group", comment: ""))
        }
        
        if clickedRowContextMenu != -1,
           let node = self.atomOutlineView?.item(atRow: clickedRowContextMenu) as? SKAtomTreeNode,
           let index: Int = node.indexPath.last
        {
          selectedNode = node
          let toItem: SKAtomTreeNode? = node.isRootNode() ? nil : node.parentNode
          addNode(atomGroupTreeNode, inItem: toItem, atIndex: index + 1, inStructure: object)
        }
        else
        {
          addNode(atomGroupTreeNode, inItem: nil, atIndex: 0, inStructure: object)
        }
      }
    }
  }
  
  @IBAction func addAtom(_ sender: AnyObject)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let atomEditor: AtomEditor = object as? AtomEditor,
       proxyProject?.isEnabled == true
    {
      let observeNotificationsStored: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = observeNotificationsStored }
      
      let element: Int
      let displayName: String
      if let _  = (self.representedObject as? iRASPAObject)?.object as? RKRenderPrimitiveSource
      {
        element = 0
        displayName = "center"
      }
      else
      {
        element = 6
        displayName = PredefinedElements.sharedInstance.elementSet[element].chemicalSymbol
      }
      
      let color: NSColor = document.colorSets[atomEditor.atomColorSchemeIdentifier]?[displayName] ?? NSColor.black
      let drawRadius: Double = (object as? Structure)?.drawRadius(elementId: element) ?? 1.0
      let bondDistanceCriteria: Double = document.forceFieldSets[atomEditor.atomForceFieldIdentifier]?[displayName]?.userDefinedRadius ?? 1.0
      let asymmetricAtom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: displayName, elementId:  element, uniqueForceFieldName: displayName, position: SIMD3<Double>(0,0,0), charge: 0.0, color: color, drawRadius: drawRadius, bondDistanceCriteria: bondDistanceCriteria, occupancy: 1.0)
      atomEditor.expandSymmetry(asymmetricAtom: asymmetricAtom)
      let atomTreeNode: SKAtomTreeNode = SKAtomTreeNode(representedObject: asymmetricAtom)
      
      atomTreeNode.matchesFilter = true
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Adding New Atom", comment: ""))
      }
      
      self.addNode(atomTreeNode, inItem: nil, atIndex: 0, inStructure: object)
    }
  }
  
  func addNode(_ node: SKAtomTreeNode, inItem: SKAtomTreeNode?, atIndex: Int, inStructure object: Object, bonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = [], atBondIndexes bondIndexSet: IndexSet = [])
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomEditor: AtomEditor = object as? AtomEditor,
       proxyProject?.isEnabled == true
    {
      let observeNotificationsStored: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = observeNotificationsStored }

      let siblingCount: Int = inItem?.childNodes.count ?? atomEditor.atomTreeController.rootNodes.count
      let clampedIndex: Int = min(max(0, atIndex), siblingCount)

      project.undoManager.registerUndo(withTarget: self, handler: {$0.removeNode(node, fromItem: inItem, atIndex: clampedIndex, inStructure: object)})
      
      atomEditor.atomTreeController.insertNode(node, inItem: inItem, atIndex: clampedIndex)
      atomEditor.atomTreeController.selectedTreeNodes.insert(node)
      
      if let bondEditor: BondEditor = object as? BondEditor, !bondIndexSet.isEmpty
      {
        bondEditor.bondSetController.arrangedObjects.insertItems(bonds, atIndexes: bondIndexSet)
        bondEditor.bondSetController.tag()
      }
      
      atomEditor.atomTreeController.tag()

      if self.isDisplayingObject(object)
      {
        if (!filterContent)
        {
          if let outlineView = self.atomOutlineView,
             outlineView.numberOfRows >= 0
          {
            outlineView.insertItems(at: IndexSet(integer: clampedIndex), inParent: inItem, withAnimation: .slideRight)
            let row: Int = outlineView.row(forItem: node)
            if row >= 0
            {
              outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: true)
            }
          }
        }

        if let column: Int = (self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomFixedColumn"))),
           let numberOfRows: Int = self.atomOutlineView?.numberOfRows,
           column >= 0, numberOfRows > 0
        {
          self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integersIn: 0..<numberOfRows), columnIndexes: IndexSet(integer: column))
        }
        
        if (self.filterContent)
        {
          atomEditor.atomTreeController.updateFilteredNodes()
          self.atomOutlineView?.reloadData()
          self.programmaticallySetSelection()
        }
      }
      else if self.filterContent
      {
        atomEditor.atomTreeController.updateFilteredNodes()
      }
      
      object.reComputeBoundingBox()
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      if let structure: Structure = object as? Structure
      {
        if !project.undoManager.isUndoing && !project.undoManager.isRedoing
        {
          let addedAtoms: [SKAsymmetricAtom] = node.flattenedLeafNodes().map{$0.representedObject}
          if !addedAtoms.isEmpty
          {
            structure.setRepresentationForceField(forceField: structure.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets, for: addedAtoms)
            structure.setRepresentationStyle(style: structure.atomRepresentationStyle, for: addedAtoms)
          }
        }
        structure.recomputeDensityProperties()
        structure.invalidatePolyhedraCache()
        structure.rebuildBackbone()
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [object])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: object)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
      
      project.isEdited = true
      document.recordProjectChange(undoManager: project.undoManager)
      
      self.updateNetChargeTextField()
    }
  }
  

  func removeNode(_ node: SKAtomTreeNode, fromItem: SKAtomTreeNode?, atIndex: Int, inStructure object: Object)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomEditor: AtomEditor = object as? AtomEditor,
       proxyProject?.isEnabled == true
    {
      let observeNotificationsStored: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = observeNotificationsStored }

      let liveParent: SKAtomTreeNode? = node.isRootNode() ? nil : node.parentNode
      let index: Int = node.indexPath.last ?? atIndex
      
      // the bonds that are connected to the removed atom, or to any of its descendants, have to be removed as well
      var removedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = []
      var removedBondIndexSet: IndexSet = []
      if let bondEditor: BondEditor = object as? BondEditor
      {
        let asymmetricAtoms: Set<SKAsymmetricAtom> = Set(node.flattenedNodes().map{$0.representedObject})
        for (bondIndex, bond) in bondEditor.bondSetController.arrangedObjects.enumerated()
        {
          if asymmetricAtoms.contains(bond.atom1) || asymmetricAtoms.contains(bond.atom2)
          {
            removedBondIndexSet.insert(bondIndex)
          }
        }
        removedBonds = bondEditor.bondSetController.arrangedObjects[removedBondIndexSet]
      }
      
      project.undoManager.registerUndo(withTarget: self, handler: {$0.addNode(node, inItem: liveParent, atIndex: index, inStructure: object, bonds: removedBonds, atBondIndexes: removedBondIndexSet)})
      
      atomEditor.atomTreeController.removeNode(node)
      atomEditor.atomTreeController.selectedTreeNodes.remove(node)
      
      if let bondEditor: BondEditor = object as? BondEditor, !removedBondIndexSet.isEmpty
      {
        bondEditor.bondSetController.arrangedObjects.remove(at: removedBondIndexSet)
        bondEditor.bondSetController.selectedObjects = []
        bondEditor.bondSetController.tag()
      }
      
      atomEditor.atomTreeController.tag()

      if self.isDisplayingObject(object)
      {
        if (!filterContent)
        {
          if let outlineView = self.atomOutlineView,
             outlineView.numberOfRows > 0
          {
            outlineView.removeItems(at: IndexSet(integer: index), inParent: liveParent, withAnimation: .slideLeft)
          }
        }

        if let column: Int = (self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomFixedColumn"))),
           let numberOfRows: Int = self.atomOutlineView?.numberOfRows,
           column >= 0, numberOfRows > 0
        {
          self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integersIn: 0..<numberOfRows), columnIndexes: IndexSet(integer: column))
        }
        
        if (self.filterContent)
        {
          atomEditor.atomTreeController.updateFilteredNodes()
          self.atomOutlineView?.reloadData()
          self.programmaticallySetSelection()
        }
      }
      else if self.filterContent
      {
        atomEditor.atomTreeController.updateFilteredNodes()
      }
      
      object.reComputeBoundingBox()
      project.renderCamera?.boundingBox = project.renderBoundingBox
      if let structure: Structure = object as? Structure
      {
        structure.recomputeDensityProperties()
        structure.invalidatePolyhedraCache()
        structure.rebuildBackbone()
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [object])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.clearMeasurement()
      self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: object)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
      
      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      self.updateNetChargeTextField()
    }
  }
  

  
  
  func visibilityOfFirstParentGroupAtom(_ treeNode: SKAtomTreeNode) -> Bool
  {
    var atomTreeNode: SKAtomTreeNode? = treeNode
    while(atomTreeNode != nil)
    {
      if let atomNode = atomTreeNode?.representedObject , atomTreeNode!.isGroup
      {
        return atomNode.isVisible
      }
      else
      {
        atomTreeNode=atomTreeNode!.parentNode
      }
    }
    return true
  }
  
  @IBAction func removeSelection(_ sender: NSSquareButton)
  {
    self.deleteSelection()
  }
  
  
  // MARK: NSOutlineView required delegate methods for drag&drop
  // =====================================================================
  
  
  // enable the outlineView to be an NSDraggingSource that supports dragging multiple items.
  // Returns a custom object that implements NSPasteboardWriting protocol (or simply use NSPasteboardItem).
  // so here we return AtomNode which means AtomNode is put on the pastboard
  
  func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting?
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled
    {
      return item as? SKAtomTreeNode
    }
    return nil
  }
  
  
  
  
  // Required: Implement this method know when the given dragging session is about to begin and potentially modify the dragging session.
  // draggedItems: A array of items to be dragged, excluding items for which outlineView:pasteboardWriterForItem: returns nil.
  func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forItems draggedItems: [Any])
  {
    // store the dragged-node locally
    self.draggedNodes = draggedItems
  }
  
  
  
  
  // Optional: You can implement this optional delegate method to know when the dragging source operation ended at a specific location,
  //           such as the trash (by checking for an operation of NSDragOperationDelete).
  func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation)
  {
    self.draggedNodes = []
  }
  
  // Optional: Based on the mouse position, the outline view will suggest a proposed drop location. The data source may “retarget” a drop if desired by calling
  // setDropItem:dropChildIndex: and returning something other than NSDragOperationNone. You may choose to retarget for various reasons (for example, for
  // better visual feedback when inserting into a sorted position).
  func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure,
       let draggingSource = info.draggingSource
    {
      if (outlineView === draggingSource as AnyObject)
      {
        // drag&drop is reordering in the same outlineView
        for node in self.draggedNodes
        {
          if let node = node as? SKAtomTreeNode
          {
            // can not drag a parent into its descendent
            if structure.atomTreeController.isDescendantOfNode(item as? SKAtomTreeNode, parentNode: node)
            {
              return []
            }
          }
        }
        
        if let targetNode: SKAtomTreeNode = item as? SKAtomTreeNode
        {
          if targetNode.representedObject.symmetryType == .container
          {
            return .move
          }
        }
        
        // A drop on an atom is not allowed
        if index == NSOutlineViewDropOnItemIndex
        {
          return []
        }
        
        return .move
      }
      else
      {
        // dropped from another outlineView
        if let targetNode: SKAtomTreeNode = item as? SKAtomTreeNode
        {
          if targetNode.representedObject.symmetryType == .container
          {
            // drag&drop is reordering in the same outlineView
            return .copy
          }
        }
        
        // A drop on an atom is not allowed
        if index == NSOutlineViewDropOnItemIndex
        {
          return []
        }
        
        return .copy
      }
    }
    
    // otherwise dropping not allowed
    return []
  }
  
  
  
  
  func itemsAreSiblings(_ node: SKAtomTreeNode, item: SKAtomTreeNode?) -> Bool
  {
    if let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure
    {
      return structure.atomTreeController.nodeIsChildOfItem(node, item: item)
    }
    return false
  }
  
  
  func moveNodes(_ moves: [(node: SKAtomTreeNode, toItem: SKAtomTreeNode?, childIndex: Int)], inStructure structure: Structure)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode
    {
      let observeNotificationsStored: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = observeNotificationsStored }

      let isDisplaying: Bool = self.isDisplayingObject(structure)
      
      if isDisplaying
      {
        NSAnimationContext.beginGrouping()
        
        // set the completion-handler _before_ any animations have been run
        NSAnimationContext.current.completionHandler = {
          structure.atomTreeController.flattenedNodes().forEach({$0.isImplicitelySelected = false})
          structure.atomTreeController.allSelectedNodes.forEach({$0.isImplicitelySelected = true})
          
          if self.isDisplayingObject(structure)
          {
            self.atomOutlineView?.enumerateAvailableRowViews({ (rowView,row) in
              if let item: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
              {
                (rowView as? AtomTableRowView)?.isImplicitelySelected = item.isImplicitelySelected
                rowView.needsDisplay = true
              }
            })
            self.reloadData()
          }
        }

        // the outlineView will not call the datasource inbetween beginUpdates/endUpdates
        self.atomOutlineView?.beginUpdates()
      }
      
      var reverseMoves: [(node: SKAtomTreeNode, toItem: SKAtomTreeNode?, childIndex: Int)] = []
      
      for move in moves
      {
        let nodeIndexPath: IndexPath = move.node.indexPath
        let fromItem: SKAtomTreeNode? = move.node.isRootNode() ? nil: move.node.parentNode
        let fromIndex: Int = nodeIndexPath.last ?? 0
        
        // build up the reverse moves
        reverseMoves.append((node: move.node, toItem: fromItem, childIndex: fromIndex))
      
        // remove old node
        structure.atomTreeController.removeNodeAtArrangedObjectIndexPath(nodeIndexPath)
      
        if isDisplaying && (!filterContent)
        {
          if let outlineView = self.atomOutlineView,
             outlineView.numberOfRows > 0
          {
            outlineView.removeItems(at: IndexSet(integer: fromIndex), inParent: fromItem, withAnimation: [])
          }
        }
      
        // insert new node
        let targetSiblingCount: Int = move.toItem?.childNodes.count ?? structure.atomTreeController.rootNodes.count
        let clampedTargetIndex: Int = min(max(0, move.childIndex), targetSiblingCount)
        structure.atomTreeController.insertNode(move.node, inItem: move.toItem, atIndex: clampedTargetIndex)
      
        if isDisplaying && (!filterContent)
        {
          if let outlineView = self.atomOutlineView,
             outlineView.numberOfRows >= 0
          {
            outlineView.insertItems(at: IndexSet(integer: clampedTargetIndex), inParent: move.toItem, withAnimation: .effectGap)
          }
          
          // keep the selection outlineView automatically in sync without having to call 'programmaticallySetSelection()'
          if structure.atomTreeController.selectedTreeNodes.contains(move.node),
             let outlineView = self.atomOutlineView
          {
            let row: Int = outlineView.row(forItem: move.node)
            if row >= 0
            {
              outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: true)
            }
          }
        }
      }
      
      structure.atomTreeController.tag()
      
      if isDisplaying
      {
        if let column: Int = (self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomFixedColumn"))),
           let numberOfRows: Int = self.atomOutlineView?.numberOfRows,
           column >= 0, numberOfRows > 0
        {
          self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integersIn: 0..<numberOfRows), columnIndexes: IndexSet(integer: column))
        }

        self.atomOutlineView?.endUpdates()
        NSAnimationContext.endGrouping()
        
        if (self.filterContent)
        {
          structure.atomTreeController.updateFilteredNodes()
          self.reloadData()
        }
      }
      else
      {
        structure.atomTreeController.flattenedNodes().forEach({$0.isImplicitelySelected = false})
        structure.atomTreeController.allSelectedNodes.forEach({$0.isImplicitelySelected = true})
        if self.filterContent
        {
          structure.atomTreeController.updateFilteredNodes()
        }
      }
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Reorder Atoms", comment: ""))
      }
      project.undoManager.registerUndo(withTarget: self, handler: {$0.moveNodes(reverseMoves.reversed(), inStructure: structure)})
      
      // the order of the atoms of the structure have changed, so remake the textures and reload the render-data
      structure.invalidatePolyhedraCache()
      structure.rebuildBackbone()
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)

      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
    }
  }
  
  // The data source should incorporate the data from the dragging pasteboard in the implementation of this method. You can get the data for the drop operation
  // from info using the draggingPasteboard method.
  func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool
  {
    var childIndex: Int = index
    
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure
    {
      let toItem: SKAtomTreeNode? = item as? SKAtomTreeNode
      
      if (childIndex == NSOutlineViewDropOnItemIndex)
      {
        childIndex = 0
      }
      else if (self.filterContent)
      {
        // filtering 'on' and we drop before a node
        // get the node, get the indexpath and set the childIndex to the last-index
        childIndex = structure.atomTreeController.filteredChildIndexOfItem(toItem, index: childIndex)
      }
      
      if (info.draggingSource as AnyObject) === self.atomOutlineView
      {
        // drag/drop occured within the same outlineView -> reordering
        var moves: [(node: SKAtomTreeNode, toItem: SKAtomTreeNode?, childIndex: Int)] = []
        for node in self.draggedNodes
        {
          if let node = node as? SKAtomTreeNode
          {
            // Moving it from within the same parent -> account for the remove, if it is past the oldIndex
            if (self.itemsAreSiblings(node, item: item as? SKAtomTreeNode))
            {
              // Moving it from within the same parent! Account for the remove, if it is past the oldIndex
              if let oldIndex = node.parentNode?.childNodes.firstIndex(of: node) , (childIndex > oldIndex)
              {
               childIndex -= 1 // account for the remove
              }
            }
          
          
            moves.append((node: node, toItem: toItem, childIndex: childIndex))
            childIndex += 1
          }
        }
        
        // move the selected nodes to the destination
        self.moveNodes(moves, inStructure: structure)
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
        self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      }
      else
      {
        // drop occured in another outlineView as the drag -> copying
        let observeNotificationsStored: Bool = self.observeNotifications
        self.observeNotifications = false
        defer { self.observeNotifications = observeNotificationsStored }

        if let project = proxyProject.representedObject.loadedProjectStructureNode,
           !project.undoManager.isUndoing
        {
          project.undoManager.setActionName(NSLocalizedString("Drop Atoms", comment: ""))
        }

        info.enumerateDraggingItems(options: [], for: outlineView, classes: [SKAtomTreeNode.self], searchOptions: [:], using: { (draggingItem , idx, stop)  in
          
          if let node: SKAtomTreeNode = (draggingItem as NSDraggingItem).item as? SKAtomTreeNode,
             let outlineView = self.atomOutlineView
          {
            let leafAtoms: [SKAsymmetricAtom] = node.flattenedLeafNodes().map { $0.representedObject }
            if let document: iRASPADocument = self.windowController?.currentDocument
            {
              structure.setRepresentationColorScheme(colorSets: document.colorSets, for: leafAtoms)
              structure.setRepresentationForceField(forceField: structure.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets, for: leafAtoms)
            }
            structure.setRepresentationType(type: structure.atomRepresentationType, for: leafAtoms)
            structure.convertToNativePositions(newAtoms: [node])
            for atom in leafAtoms
            {
              structure.expandSymmetry(asymmetricAtom: atom)
            }
            var droppedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = []
            var droppedBondIndexes: IndexSet = []
            let newBondNodes: [SKBondNode] = structure.bonds(subset: leafAtoms)
            if !newBondNodes.isEmpty
            {
              let tempBondController: SKBondSetController = SKBondSetController(arrangedObjects: [])
              tempBondController.bonds = newBondNodes
              droppedBonds = tempBondController.arrangedObjects
              let baseCount: Int = structure.bondSetController.arrangedObjects.count
              droppedBondIndexes = IndexSet(integersIn: baseCount..<(baseCount + droppedBonds.count))
            }

            self.addNode(node, inItem: toItem, atIndex: childIndex, inStructure: structure, bonds: droppedBonds, atBondIndexes: droppedBondIndexes)
            // keep the selected node selected
            let row: Int = outlineView.row(forItem: node)
            if row >= 0
            {
              outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: true)
            }
            
            childIndex = childIndex + 1
          }
        })
        
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
        self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
        self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      }
      
      return true
    }
    return false
  }
  
  
  // MARK: NSOutlineView notifications for expanding/collapsing items
  // =====================================================================
  
  
  private func expandAncestors(of node: SKAtomTreeNode, in outlineView: NSOutlineView)
  {
    var parent: SKAtomTreeNode? = node.parentNode
    while let item: SKAtomTreeNode = parent, item.parentNode != nil
    {
      if !outlineView.isItemExpanded(item)
      {
        outlineView.expandItem(item)
      }
      parent = item.parentNode
    }
  }
  
  private func rowIndexes(for selectedNodes: Set<SKAtomTreeNode>, in outlineView: NSOutlineView) -> IndexSet
  {
    var rows: IndexSet = IndexSet()
    for node in selectedNodes
    {
      expandAncestors(of: node, in: outlineView)
      let row: Int = outlineView.row(forItem: node)
      if row >= 0
      {
        rows.insert(row)
      }
    }
    return rows
  }
  
  func syncOutlineSelectionFromModel()
  {
    if let atomViewer: AtomViewer = (self.representedObject as? iRASPAObject)?.object as? AtomViewer,
       let outlineView: NSOutlineView = self.atomOutlineView
    {
      let rows: IndexSet = rowIndexes(for: atomViewer.atomTreeController.selectedTreeNodes, in: outlineView)
      outlineView.selectRowIndexes(rows, byExtendingSelection: false)
      
      atomViewer.atomTreeController.flattenedNodes().forEach({$0.isImplicitelySelected = false})
      atomViewer.atomTreeController.allSelectedNodes.forEach({$0.isImplicitelySelected = true})
      
      atomViewer.recomputeSelectionBodyFixedBasis(index: -1)
      
      outlineView.enumerateAvailableRowViews({ (rowView, row) in
        if let item: SKAtomTreeNode = outlineView.item(atRow: row) as? SKAtomTreeNode
        {
          (rowView as? AtomTableRowView)?.isImplicitelySelected = item.isImplicitelySelected
          rowView.needsDisplay = true
        }
      })
    }
  }
  
  func restoreSelectedItems(_ parent: SKAtomTreeNode)
  {
    if let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure,
       let outlineView: NSOutlineView = self.atomOutlineView
    {
      let selectedChildren: Set<SKAtomTreeNode> = Set(parent.childNodes.filter { structure.atomTreeController.selectedTreeNodes.contains($0) })
      let rows: IndexSet = rowIndexes(for: selectedChildren, in: outlineView)
      outlineView.selectRowIndexes(rows, byExtendingSelection: true)
    }
  }
  
  
  func outlineViewItemWillExpand(_ notification:Notification)
  {
  }
  
  func outlineViewItemDidExpand(_ notification:Notification)
  {
    if let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure,
       let treeNode: SKAtomTreeNode = notification.userInfo?["NSObject"] as? SKAtomTreeNode
    {
      let observeNotificationsStored: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = observeNotificationsStored }

      self.atomOutlineView?.reloadItem(treeNode)
      self.restoreSelectedItems(treeNode)
      
      structure.atomTreeController.flattenedNodes().forEach({$0.isImplicitelySelected = false})
      structure.atomTreeController.allSelectedNodes.forEach({$0.isImplicitelySelected = true})
      
      self.atomOutlineView?.enumerateAvailableRowViews({ (rowView,row) in
        if let item: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
        {
          (rowView as? AtomTableRowView)?.isImplicitelySelected = item.isImplicitelySelected
          rowView.needsDisplay = true
        }
      })
    }
  }
  
  func outlineViewItemWillCollapse(_ notification:Notification)
  {
  }
  
  func outlineViewItemDidCollapse(_ notification:Notification)
  {
    
  }
  
  // MARK: NSOutlineView notifications for the selection
  // =====================================================================
  
  
  @objc func setSelectionFromExternalSource()
  {
    let observeNotificationsStored: Bool = self.observeNotifications
    self.observeNotifications = false
    
    self.syncOutlineSelectionFromModel()
    
    self.observeNotifications = observeNotificationsStored
  }
  
  func programmaticallySetSelection()
  {
    let observeNotificationsStored: Bool = self.observeNotifications
    self.observeNotifications = false
    
    self.syncOutlineSelectionFromModel()
    
    self.observeNotifications = observeNotificationsStored
  }
  
  func setCurrentSelection(object: Object, atomSelection: Set<SKAtomTreeNode>, previousAtomSelection: Set<SKAtomTreeNode>, bondSelection: IndexSet, previousBondSelection: IndexSet, actionName: String = NSLocalizedString("Change Atom Selection", comment: ""))
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomViewer: AtomViewer = object as? AtomViewer
    {
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(actionName)
      }
      // save off the current selectedNode and current selection for undo/redo
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setCurrentSelection(object: object, atomSelection: previousAtomSelection, previousAtomSelection: atomSelection, bondSelection: previousBondSelection, previousBondSelection: bondSelection, actionName: actionName)})
    
      atomViewer.atomTreeController.selectedTreeNodes = atomSelection
      (object as? BondViewer)?.bondSetController.selectedObjects = bondSelection
    
      // reload the selection in the renderer
      self.windowController?.detailTabViewController?.renderViewController?.reloadRenderDataSelectedAtoms()
      self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
      
      // set the basis for the selected atoms once the selection is set and use that for subsequent translations and rotations
      atomViewer.recomputeSelectionBodyFixedBasis(index: -1)
    
      // reload the selection in the atom-outlineview if displaying this object
      if self.isDisplayingObject(object)
      {
        self.programmaticallySetSelection()
      }
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: object)
    }
  }


  
  
  // Keep the AtomTreeController's selection in-sync with the NSOutlineView
  // This method may be called multiple times with one new index added to the existing selection to find out if a particular index
  // can be selected when the user is extending the selection with the keyboard or mouse.
  // purpose: (1) restrict the selection to certain nodes, (2) keep controller's selection up to date.
  func outlineView(_ outlineView: NSOutlineView, selectionIndexesForProposedSelection proposedSelectionIndexes: IndexSet) -> IndexSet
  {
    return proposedSelectionIndexes
  }
  
  
  // Invoked when the selection did change notification is posted—that is, immediately after the outline view’s selection has changed
  func outlineViewSelectionDidChange(_ aNotification: Notification)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let object: Object = (self.representedObject as? iRASPAObject)?.object
    {
      if (self.observeNotifications && !project.undoManager.isUndoing && !project.undoManager.isRedoing)
      {
        var selectedAtomTreeNodes: Set<SKAtomTreeNode> = []
        if let selectedRows: IndexSet = self.atomOutlineView?.selectedRowIndexes
        {
          for index in selectedRows
          {
            if let node: SKAtomTreeNode = self.atomOutlineView?.item(atRow: index) as? SKAtomTreeNode
            {
              selectedAtomTreeNodes.insert(node)
            }
          }
        }
        
        let asymmetricAtoms: Set<SKAsymmetricAtom> = Set(selectedAtomTreeNodes.flatMap{$0.flattenedNodes()}.map{$0.representedObject})
        
        // add also all the bonds that are connected to a selected atom
        var selectedBonds: IndexSet = []
        if let bondViewer = object as? BondEditor
        {
          for (index, bond) in bondViewer.bondSetController.arrangedObjects.enumerated()
          {
            if(asymmetricAtoms.contains(bond.atom1) ||
               asymmetricAtoms.contains(bond.atom2))
            {
              selectedBonds.insert(index)
            }
          }
        }
        
        let previousAtomSelection = (object as? AtomViewer)?.atomTreeController.selectedTreeNodes ?? []
        let previousBondSelection = (object as? BondViewer)?.bondSetController.selectedObjects ?? []
        if selectedAtomTreeNodes != previousAtomSelection || selectedBonds != previousBondSelection
        {
          setCurrentSelection(object: object, atomSelection: selectedAtomTreeNodes, previousAtomSelection: previousAtomSelection, bondSelection: selectedBonds, previousBondSelection: previousBondSelection)
        }
        
        // draw implicitely seleceted nodes as 'light blue'
        (object as? AtomViewer)?.atomTreeController.flattenedNodes().forEach({$0.isImplicitelySelected = false})
        (object as? AtomViewer)?.atomTreeController.allSelectedNodes.forEach({$0.isImplicitelySelected = true})
        
        self.atomOutlineView?.enumerateAvailableRowViews({ (rowView,row) in
          if let item: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
          {
            (rowView as? AtomTableRowView)?.isImplicitelySelected = item.isImplicitelySelected
            rowView.needsDisplay = true
          }
        })
        
        // redraw to show selected atoms
        self.windowController?.detailTabViewController?.renderViewController?.reloadRenderDataSelectedAtoms()
      }
    }
  }
  
  func deleteSelectedAtomsFor(object: Object, atoms: [SKAtomTreeNode], from indexPaths: [IndexPath], bonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>], from indexSet: IndexSet, restoredAtomSelection: Set<SKAtomTreeNode>? = nil, restoredBondSelection: IndexSet? = nil)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomViewer: AtomEditor = object as? AtomEditor
    {
      let savedAtomSelection: Set<SKAtomTreeNode> = atomViewer.atomTreeController.selectedTreeNodes
      let savedBondSelection: IndexSet = (object as? BondViewer)?.bondSetController.selectedObjects ?? []

      project.undoManager.registerUndo(withTarget: self, handler: {$0.insertSelectedAtomsIn(object: object, atoms: atoms.reversed(), at: indexPaths.reversed(), bonds: bonds, at: indexSet, restoredAtomSelection: savedAtomSelection, restoredBondSelection: savedBondSelection)})
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Delete Atoms", comment: ""))
      }
      
      if let bondViewer: BondEditor = object as? BondEditor
      {
        bondViewer.bondSetController.arrangedObjects.remove(at: indexSet)
        bondViewer.bondSetController.selectedObjects = restoredBondSelection ?? []
        bondViewer.bondSetController.tag()
      }
      
      let observeNotificationsStored: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = observeNotificationsStored }

      let isDisplaying: Bool = self.isDisplayingObject(object)
      
      if isDisplaying
      {
        NSAnimationContext.beginGrouping()
        
        // set the completion-handler _before_ any animations have been run
        NSAnimationContext.current.completionHandler = {
          if self.isDisplayingObject(object), let atomOutlineView = self.atomOutlineView
          {
            if(atomOutlineView.numberOfRows == 0)
            {
              // if deleted all, reloadData to redraw all the alternating rows
              atomOutlineView.reloadData()
            }
            else
            {
              // reload to redraw all the alternating rows
              atomOutlineView.reloadData(forRowIndexes: IndexSet(integersIn: 0..<atomOutlineView.numberOfRows), columnIndexes: IndexSet(integer: 0))
            }
          }
        }
        
        self.atomOutlineView?.beginUpdates()
      }

      for atom in atoms
      {
        let toItem: SKAtomTreeNode? = atom.isRootNode() ? nil: atom.parentNode
        let index: Int = atom.indexPath.last ?? 0
        atomViewer.atomTreeController.removeNode(atom)
      
        if isDisplaying && (!self.filterContent)
        {
          if let atomOutlineView = atomOutlineView,
             atomOutlineView.numberOfRows > 0
          {
            atomOutlineView.removeItems(at: IndexSet(integer: index), inParent: toItem, withAnimation: .slideLeft)
          }
        }
      }
    
      atomViewer.atomTreeController.selectedTreeNodes = restoredAtomSelection ?? []
      atomViewer.atomTreeController.tag()
      object.reComputeBoundingBox()
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      if let structure: Structure = object as? Structure
      {
        structure.recomputeDensityProperties()
        structure.invalidatePolyhedraCache()
        structure.rebuildBackbone()
      }
    
      if isDisplaying
      {
        if let column: Int = (self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomFixedColumn"))),
           let numberOfRows: Int = self.atomOutlineView?.numberOfRows,
           column >= 0, numberOfRows > 0
        {
          self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integersIn: 0..<numberOfRows), columnIndexes: IndexSet(integer: column))
        }
        self.atomOutlineView?.endUpdates()
        NSAnimationContext.endGrouping()
        
        if (self.filterContent)
        {
          atomViewer.atomTreeController.updateFilteredNodes()
          self.atomOutlineView?.reloadData()
        }
        self.programmaticallySetSelection()
      }
      else if self.filterContent
      {
        atomViewer.atomTreeController.updateFilteredNodes()
      }
      
      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [object])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.clearMeasurement()
      self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
    
      self.updateNetChargeTextField()
    
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: object)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
    }
  }
  
  func insertSelectedAtomsIn(object: Object, atoms: [SKAtomTreeNode], at indexPaths: [IndexPath], bonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>], at indexSet: IndexSet, restoredAtomSelection: Set<SKAtomTreeNode>? = nil, restoredBondSelection: IndexSet? = nil)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let atomViewer: AtomEditor = object as? AtomEditor
    {
      let savedAtomSelection: Set<SKAtomTreeNode> = atomViewer.atomTreeController.selectedTreeNodes
      let savedBondSelection: IndexSet = (object as? BondViewer)?.bondSetController.selectedObjects ?? []

      project.undoManager.registerUndo(withTarget: self, handler: {$0.deleteSelectedAtomsFor(object: object, atoms: atoms.reversed(), from: indexPaths.reversed(), bonds: bonds, from: indexSet, restoredAtomSelection: savedAtomSelection, restoredBondSelection: savedBondSelection)})
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Insert Atoms", comment: ""))
      }
      let observeNotificationsStored: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = observeNotificationsStored }

      let isDisplaying: Bool = self.isDisplayingObject(object)
      if isDisplaying
      {
        self.atomOutlineView?.beginUpdates()
      }

      var insertedSet: Set<SKAtomTreeNode> = []
      for (index, atom) in atoms.enumerated()
      {
        atomViewer.atomTreeController.insertNode(atom, atArrangedObjectIndexPath: indexPaths[index])
        insertedSet.insert(atom)
        
        let toItem: SKAtomTreeNode? = atom.isRootNode() ? nil: atom.parentNode
        let childIdx: Int = atom.indexPath.last ?? 0
        
        if isDisplaying && (!self.filterContent)
        {
          if let atomOutlineView = atomOutlineView,
             atomOutlineView.numberOfRows >= 0
          {
            atomOutlineView.insertItems(at: IndexSet(integer: childIdx), inParent: toItem, withAnimation: .slideLeft)
            let row: Int = atomOutlineView.row(forItem: atom)
            if row >= 0
            {
              atomOutlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: true)
            }
          }
        }
      }
      if let restoredAtomSelection = restoredAtomSelection
      {
        atomViewer.atomTreeController.selectedTreeNodes = restoredAtomSelection
      }
      else
      {
        atomViewer.atomTreeController.selectedTreeNodes.formUnion(insertedSet)
      }
      atomViewer.atomTreeController.tag()
      object.reComputeBoundingBox()
      if let structure: Structure = object as? Structure
      {
        structure.recomputeDensityProperties()
        structure.invalidatePolyhedraCache()
        structure.rebuildBackbone()
      }
      
      if let bondViewer: BondEditor = object as? BondEditor
      {
        bondViewer.bondSetController.arrangedObjects.insertItems(bonds, atIndexes: indexSet)
        if let restoredBondSelection = restoredBondSelection
        {
          bondViewer.bondSetController.selectedObjects = restoredBondSelection
        }
        else
        {
          bondViewer.bondSetController.selectedObjects.formUnion(indexSet)
        }
        bondViewer.bondSetController.tag()
      }
      
      if isDisplaying
      {
        if let column: Int = (self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomFixedColumn"))),
           let numberOfRows: Int = self.atomOutlineView?.numberOfRows,
           column >= 0, numberOfRows > 0
        {
          self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integersIn: 0..<numberOfRows), columnIndexes: IndexSet(integer: column))
        }
        self.atomOutlineView?.endUpdates()
        
        if (self.filterContent)
        {
          atomViewer.atomTreeController.updateFilteredNodes()
          self.atomOutlineView?.reloadData()
        }
        self.programmaticallySetSelection()
      }
      else if self.filterContent
      {
        atomViewer.atomTreeController.updateFilteredNodes()
      }
      
      // after a delete, and before an undo, the style, colors, and forcefields potentially could change and update. Therefore: re-apply these at undo.
      (object as? Structure)?.applyRepresentationStyle()
      if let document: iRASPADocument = self.windowController?.currentDocument
      {
        (object as? Structure)?.applyRepresentationColorOrder(colorSets: document.colorSets)
        (object as? Structure)?.applyRepresentationForceField(forceFieldSets: document.forceFieldSets)
      }
      
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      
      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [object])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      
      self.updateNetChargeTextField()
      self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: object)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
    }
  }

  
  func deleteSelection()
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let atomViewer: AtomEditor = object as? AtomEditor
    {
      // get all selected atom tree nodes _and_ the children that are implicitly selected,
      // deduplicated so selecting both a group and its children never removes a node twice,
      // and sorted deepest/highest index-path first!
      let uniqueAtomNodes: Set<SKAtomTreeNode> = Set(atomViewer.atomTreeController.selectedTreeNodes.flatMap{$0.flattenedNodes()})
      let selectedAtomTreeNodes: [SKAtomTreeNode] = uniqueAtomNodes.sorted(by: { $0.indexPath > $1.indexPath })
      let indexPaths: [IndexPath] = selectedAtomTreeNodes.map{$0.indexPath}
      
      let asymmetricAtoms: Set<SKAsymmetricAtom> = Set(selectedAtomTreeNodes.map{$0.representedObject})
            
      if let bondViewer: BondEditor = object as? BondEditor
      {
        var indexSet: IndexSet = bondViewer.bondSetController.selectedObjects
        
        // add also all the bonds that are connected to a selected atom
        for (index, bond) in bondViewer.bondSetController.arrangedObjects.enumerated()
        {
          if(asymmetricAtoms.contains(bond.atom1) ||
             asymmetricAtoms.contains(bond.atom2))
          {
            indexSet.insert(index)
          }
        }
        guard !selectedAtomTreeNodes.isEmpty || !indexSet.isEmpty else { return }
        let selectedBonds: [SKAsymmetricBond] = bondViewer.bondSetController.arrangedObjects[indexSet]
        deleteSelectedAtomsFor(object: object, atoms: selectedAtomTreeNodes, from: indexPaths, bonds: selectedBonds, from: indexSet)
      }
      else
      {
        guard !selectedAtomTreeNodes.isEmpty else { return }
        deleteSelectedAtomsFor(object: object, atoms: selectedAtomTreeNodes, from: indexPaths, bonds: [], from: [])
      }
    }
  }

  
  // MARK: Context Menu
  // =====================================================================
  
  private func setupReplaceAminoAcidMenuIfNeeded()
  {
    let replaceMenuItem: NSMenuItem? = self.replaceAminoAcidMenuItem ?? self.atomContextMenu?.items.first(where: {$0.title == "Replace Amino Acid"})
    guard let replaceMenuItem: NSMenuItem = replaceMenuItem,
          let submenu: NSMenu = replaceMenuItem.submenu else {return}
    
    self.replaceAminoAcidSubmenu = submenu
    submenu.delegate = self
    
    guard submenu.items.isEmpty else {return}
    
    for residueCode in SKAminoAcidIdealGeometry.replaceableResidueCodes
    {
      let menuItem: NSMenuItem = NSMenuItem(title: residueCode, action: #selector(replaceAminoAcid(_:)), keyEquivalent: "")
      menuItem.target = self
      submenu.addItem(menuItem)
    }
  }
  
  // the color items live in the "Selection" submenu, next to the other commands that operate on the selected atoms
  private func setupAtomColorMenuIfNeeded()
  {
    guard let contextMenu: NSMenu = self.atomContextMenu,
          let selectionMenu: NSMenu = contextMenu.items.compactMap({$0.submenu}).first(where: {$0.items.contains(where: {$0.action == #selector(selectionInversion(_:))})}),
          !selectionMenu.items.contains(where: {$0.action == #selector(setColorOfSelectedAtoms(_:))}) else {return}

    selectionMenu.addItem(NSMenuItem.separator())
    let setColorMenuItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Set Color…", comment: ""), action: #selector(setColorOfSelectedAtoms(_:)), keyEquivalent: "")
    setColorMenuItem.target = self
    selectionMenu.addItem(setColorMenuItem)
    let resetColorMenuItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Reset Color", comment: ""), action: #selector(resetColorOfSelectedAtoms(_:)), keyEquivalent: "")
    resetColorMenuItem.target = self
    selectionMenu.addItem(resetColorMenuItem)
  }
  
  private func setupGroupStyleMenuIfNeeded()
  {
    guard let contextMenu: NSMenu = self.atomContextMenu,
          self.groupStyleMenuItem == nil else { return }
    
    let submenu: NSMenu = NSMenu(title: NSLocalizedString("Style", comment: ""))
    submenu.delegate = self
    
    let inheritItem: NSMenuItem = NSMenuItem(title: SKAtomGroupStyleOverride.inherit.displayName,
                                             action: #selector(setGroupStyleOverride(_:)),
                                             keyEquivalent: "")
    inheritItem.target = self
    inheritItem.tag = SKAtomGroupStyleOverride.inherit.rawValue
    submenu.addItem(inheritItem)
    submenu.addItem(NSMenuItem.separator())
    
    for style in SKAtomGroupStyleOverride.allCases where style != .inherit
    {
      let item: NSMenuItem = NSMenuItem(title: style.displayName,
                                        action: #selector(setGroupStyleOverride(_:)),
                                        keyEquivalent: "")
      item.target = self
      item.tag = style.rawValue
      submenu.addItem(item)
    }
    
    submenu.addItem(NSMenuItem.separator())
    let clearAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Clear All Style Overrides", comment: ""),
                                              action: #selector(clearAllGroupStyleOverrides(_:)),
                                              keyEquivalent: "")
    clearAllItem.target = self
    submenu.addItem(clearAllItem)
    
    let parentItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Style", comment: ""), action: nil, keyEquivalent: "")
    parentItem.submenu = submenu
    
    // Insert right after the "Selection" submenu if present, otherwise at the top.
    if let selectionIndex: Int = contextMenu.items.firstIndex(where: { item in
      item.submenu?.items.contains(where: { $0.action == #selector(selectionInversion(_:)) }) ?? false
    })
    {
      contextMenu.insertItem(parentItem, at: selectionIndex + 1)
    }
    else
    {
      contextMenu.insertItem(parentItem, at: 0)
    }
    
    self.groupStyleMenuItem = parentItem
    self.groupStyleSubmenu = submenu
  }
  
  private func contextMenuTargetStyleNodes() -> [SKAtomTreeNode]
  {
    guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return [] }
    
    let rawNodes: [SKAtomTreeNode]
    if let outlineView: AtomOutlineView = self.atomOutlineView,
       outlineView.clickedRow >= 0,
       let clickedNode: SKAtomTreeNode = outlineView.item(atRow: outlineView.clickedRow) as? SKAtomTreeNode
    {
      if outlineView.isRowSelected(outlineView.clickedRow) && !structure.atomTreeController.selectedTreeNodes.isEmpty
      {
        rawNodes = Array(structure.atomTreeController.selectedTreeNodes)
      }
      else
      {
        rawNodes = [clickedNode]
      }
    }
    else
    {
      rawNodes = Array(structure.atomTreeController.selectedTreeNodes)
    }
    
    // Prefer top-level selected nodes so styling a selected group does not stamp every descendant redundantly.
    let nodeSet: Set<SKAtomTreeNode> = Set(rawNodes)
    return rawNodes.filter { node in
      var ancestor: SKAtomTreeNode? = node.parentNode
      while let current: SKAtomTreeNode = ancestor
      {
        if nodeSet.contains(current) { return false }
        ancestor = current.parentNode
      }
      return true
    }
  }
  
  private func updateGroupStyleMenu(for menu: NSMenu)
  {
    self.setupGroupStyleMenuIfNeeded()
    
    guard let contextMenu: NSMenu = self.atomContextMenu,
          menu == contextMenu || menu == self.groupStyleSubmenu,
          let parentItem: NSMenuItem = self.groupStyleMenuItem,
          let submenu: NSMenu = self.groupStyleSubmenu else { return }
    
    guard let proxyProject: ProjectTreeNode = self.proxyProject,
          proxyProject.isEnabled,
          let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else
    {
      parentItem.isHidden = true
      return
    }
    
    let targets: [SKAtomTreeNode] = self.contextMenuTargetStyleNodes()
    let hasAnyOverrides: Bool = structure.hasGroupStyleOverrides
    parentItem.isHidden = targets.isEmpty && !hasAnyOverrides
    parentItem.isEnabled = !targets.isEmpty || hasAnyOverrides
    
    let styles: Set<SKAtomGroupStyleOverride> = Set(targets.map { $0.styleOverride })
    for item in submenu.items
    {
      if item.action == #selector(setGroupStyleOverride(_:)),
         let itemStyle: SKAtomGroupStyleOverride = SKAtomGroupStyleOverride(rawValue: item.tag)
      {
        if targets.isEmpty
        {
          item.state = .off
        }
        else if styles.count == 1 && styles.contains(itemStyle)
        {
          item.state = .on
        }
        else if styles.contains(itemStyle)
        {
          item.state = .mixed
        }
        else
        {
          item.state = .off
        }
      }
    }
  }
  
  @objc func setGroupStyleOverride(_ sender: NSMenuItem)
  {
    guard let style: SKAtomGroupStyleOverride = SKAtomGroupStyleOverride(rawValue: sender.tag),
          let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return }
    
    let targets: [SKAtomTreeNode] = self.contextMenuTargetStyleNodes()
    guard !targets.isEmpty else { return }
    
    var styleChanges: [(node: SKAtomTreeNode, style: SKAtomGroupStyleOverride, scale: Double)] = []
    var visibilityChanges: [(atom: SKAsymmetricAtom, isVisible: Bool)] = []
    var seenAtoms: Set<ObjectIdentifier> = []
    
    for node in targets
    {
      if node.styleOverride != style
      {
        styleChanges.append((node: node, style: style, scale: node.styleScaleFactor))
      }
      
      // Smart convenience: when applying an explicit style to a hidden node/group (e.g. a protein residue
      // whose atoms are unchecked), automatically make its atoms visible in the same atomic Undo action.
      if style != .inherit
      {
        let leaves: [SKAtomTreeNode] = node.isGroup ? node.flattenedLeafNodes() : [node]
        let allLeavesHidden: Bool = !leaves.isEmpty && leaves.allSatisfy { !$0.representedObject.isVisible }
        if allLeavesHidden || !node.representedObject.isVisible
        {
          let affected: [SKAtomTreeNode] = node.isGroup ? node.flattenedNodes() : [node]
          for affectedNode in affected
          {
            let atom: SKAsymmetricAtom = affectedNode.representedObject
            if seenAtoms.insert(ObjectIdentifier(atom)).inserted && !atom.isVisible
            {
              visibilityChanges.append((atom: atom, isVisible: true))
            }
          }
        }
      }
    }
    
    guard !styleChanges.isEmpty || !visibilityChanges.isEmpty else { return }
    
    let actionName: String = style == .inherit
      ? NSLocalizedString("Reset Group Style", comment: "")
      : String(format: NSLocalizedString("Set Group Style to %@", comment: ""), style.displayName)
    self.applyGroupStyleChanges(styleChanges, visibilityChanges: visibilityChanges, in: structure, actionName: actionName)
  }
  
  @objc func clearAllGroupStyleOverrides(_ sender: NSMenuItem)
  {
    guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return }
    
    var styleChanges: [(node: SKAtomTreeNode, style: SKAtomGroupStyleOverride, scale: Double)] = []
    func collect(_ nodes: [SKAtomTreeNode])
    {
      for node in nodes
      {
        if node.styleOverride != .inherit || node.styleScaleFactor != 1.0
        {
          styleChanges.append((node: node, style: .inherit, scale: 1.0))
        }
        if !node.childNodes.isEmpty
        {
          collect(node.childNodes)
        }
      }
    }
    collect(structure.atomTreeController.rootNodes)
    
    guard !styleChanges.isEmpty else { return }
    self.applyGroupStyleChanges(styleChanges,
                                visibilityChanges: [],
                                in: structure,
                                actionName: NSLocalizedString("Clear All Style Overrides", comment: ""))
  }
  
  func applyGroupStyleChanges(_ styleChanges: [(node: SKAtomTreeNode, style: SKAtomGroupStyleOverride, scale: Double)],
                              visibilityChanges: [(atom: SKAsymmetricAtom, isVisible: Bool)],
                              in structure: Structure,
                              actionName: String)
  {
    guard (!styleChanges.isEmpty || !visibilityChanges.isEmpty),
          let document: iRASPADocument = self.windowController?.currentDocument,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else { return }
    
    let reverseStyles: [(node: SKAtomTreeNode, style: SKAtomGroupStyleOverride, scale: Double)] = styleChanges.map {
      (node: $0.node, style: $0.node.styleOverride, scale: $0.node.styleScaleFactor)
    }
    let reverseVisibilities: [(atom: SKAsymmetricAtom, isVisible: Bool)] = visibilityChanges.map {
      (atom: $0.atom, isVisible: $0.atom.isVisible)
    }
    project.undoManager.registerUndo(withTarget: self, handler: {
      $0.applyGroupStyleChanges(reverseStyles, visibilityChanges: reverseVisibilities, in: structure, actionName: actionName)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }
    
    for change in styleChanges
    {
      change.node.styleOverride = change.style
      change.node.styleScaleFactor = change.scale
    }
    for change in visibilityChanges
    {
      change.atom.isVisible = change.isVisible
    }
    if !visibilityChanges.isEmpty
    {
      structure.atomTreeController.tag()
    }
    
    self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
    self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
    self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    self.windowController?.detailTabViewController?.renderViewController?.reloadVisibility()
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
    
    if self.isDisplayingObject(structure)
    {
      let savedObserveNotifications: Bool = observeNotifications
      observeNotifications = false
      self.atomOutlineView?.reloadData()
      self.programmaticallySetSelection()
      observeNotifications = savedObserveNotifications
    }
    
    project.isEdited = true
    document.recordProjectChange(undoManager: project.undoManager)
  }

  // the "Selection" menu commands operate on the selected atoms only; groups expand to their atoms
  private func contextMenuTargetAtoms() -> [SKAsymmetricAtom]
  {
    return self.targetAtoms(clickedNode: nil)
  }
  
  private func targetAtoms(clickedNode: SKAtomTreeNode?) -> [SKAsymmetricAtom]
  {
    guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else {return []}
    
    var nodes: Set<SKAtomTreeNode> = structure.atomTreeController.selectedTreeNodes
    // the selection always wins (it can be made in the 3D view, with the selected rows scrolled out of sight);
    // the clicked row is only used when nothing is selected
    if let clickedNode: SKAtomTreeNode = clickedNode, nodes.isEmpty
    {
      nodes = [clickedNode]
    }

    var seen: Set<ObjectIdentifier> = []
    return nodes.flatMap{$0.flattenedLeafNodes()}.map{$0.representedObject}.filter{seen.insert(ObjectIdentifier($0)).inserted}
  }

  @objc func setColorOfSelectedAtoms(_ sender: NSMenuItem)
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = self.contextMenuTargetAtoms()
    guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
          let firstAtom: SKAsymmetricAtom = asymmetricAtoms.first else {return}

    self.pickColor(for: asymmetricAtoms, in: structure, clickedNode: nil, initialColor: firstAtom.color)
  }

  @objc func atomColorDotClicked(_ sender: AtomColorDot)
  {
    guard let outlineView: AtomOutlineView = self.atomOutlineView else {return}
    let row: Int = outlineView.row(for: sender)
    guard row >= 0,
          let clickedNode: SKAtomTreeNode = outlineView.item(atRow: row) as? SKAtomTreeNode else {return}
    
    let asymmetricAtoms: [SKAsymmetricAtom] = self.targetAtoms(clickedNode: clickedNode)
    guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
          !asymmetricAtoms.isEmpty else {return}
    
    let clickedAtom: SKAsymmetricAtom = clickedNode.representedObject
    let initialColor: NSColor = asymmetricAtoms.contains(where: {$0 === clickedAtom}) ? clickedAtom.color : asymmetricAtoms[0].color
    self.pickColor(for: asymmetricAtoms, in: structure, clickedNode: clickedNode, initialColor: initialColor)
  }
  
  // opens the color panel; picked colors go to these atoms for as long as they remain the atoms a color would be set for
  private func pickColor(for asymmetricAtoms: [SKAsymmetricAtom], in structure: Structure, clickedNode: SKAtomTreeNode?, initialColor: NSColor)
  {
    let targets: Set<ObjectIdentifier> = Set(asymmetricAtoms.map{ObjectIdentifier($0)})
    AtomColorPicker.run(in: self.view, initialColor: initialColor,
      isStillValid: { [weak self, weak structure] in
        guard let self = self, let structure = structure,
              ((self.representedObject as? iRASPAObject)?.object as? Structure) === structure else {return false}
        return Set(self.targetAtoms(clickedNode: clickedNode).map{ObjectIdentifier($0)}) == targets
      },
      apply: { [weak self] color, isFirstChange in
        self?.setColorOverrides(Array(repeating: color, count: asymmetricAtoms.count), of: asymmetricAtoms, in: structure, registerUndo: isFirstChange)
      })
  }
  
  @objc func resetColorOfSelectedAtoms(_ sender: NSMenuItem)
  {
    let asymmetricAtoms: [SKAsymmetricAtom] = self.contextMenuTargetAtoms()
    guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else {return}

    self.setColorOverrides(Array(repeating: nil, count: asymmetricAtoms.count), of: asymmetricAtoms, in: structure)
  }

  // 'registerUndo' is false for the follow-up colors of one color-panel session, so that a single undo restores the colors from before the panel was opened
  func setColorOverrides(_ colorOverrides: [NSColor?], of asymmetricAtoms: [SKAsymmetricAtom], in structure: Structure, registerUndo: Bool = true)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      if registerUndo
      {
        let oldColorOverrides: [NSColor?] = asymmetricAtoms.map{$0.colorOverride}
        project.undoManager.registerUndo(withTarget: self, handler: {$0.setColorOverrides(oldColorOverrides, of: asymmetricAtoms, in: structure)})
        if !project.undoManager.isUndoing
        {
          project.undoManager.setActionName(NSLocalizedString("Change Atom Color", comment: ""))
        }
      }

      structure.setColorOverrides(colorOverrides, for: asymmetricAtoms, colorSets: document.colorSets)
      
      if self.isDisplayingObject(structure)
      {
        self.reloadAtomColorDots()
      }
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()

      project.isEdited = true
      if registerUndo || project.undoManager.isUndoing || project.undoManager.isRedoing
      {
        document.recordProjectChange(undoManager: project.undoManager)
      }
    }
  }

  private func reloadAtomColorDots()
  {
    guard let outlineView: AtomOutlineView = self.atomOutlineView,
          outlineView.numberOfRows > 0 else {return}
    let column: Int = outlineView.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomNameColumn"))
    guard column >= 0 else {return}
    outlineView.reloadData(forRowIndexes: IndexSet(integersIn: 0..<outlineView.numberOfRows), columnIndexes: IndexSet(integer: column))
  }
  
  private func contextMenuClickedNode() -> SKAtomTreeNode?
  {
    guard let outlineView: AtomOutlineView = self.atomOutlineView else {return nil}
    
    var row: Int = outlineView.clickedRow
    if row < 0
    {
      row = outlineView.selectedRow
    }
    guard row >= 0 else {return nil}
    return outlineView.item(atRow: row) as? SKAtomTreeNode
  }
  
  private func updateReplaceAminoAcidMenu(for menu: NSMenu)
  {
    self.setupReplaceAminoAcidMenuIfNeeded()
    
    guard let contextMenu: NSMenu = self.atomContextMenu,
          menu == contextMenu || menu == self.replaceAminoAcidSubmenu,
          let replaceMenuItem: NSMenuItem = self.replaceAminoAcidMenuItem ?? contextMenu.items.first(where: {$0.title == "Replace Amino Acid"}),
          let submenu: NSMenu = replaceMenuItem.submenu else {return}
    
    var context: (residueNode: SKAtomTreeNode?, atomNodes: [SKAtomTreeNode])? = nil
    var currentCode: String? = nil
    
    if let clickedNode: SKAtomTreeNode = self.contextMenuClickedNode(),
       let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
       ProteinAminoAcidResidueReplacer.isProteinStructure(structure)
    {
      context = ProteinAminoAcidResidueReplacer.residueContext(for: clickedNode, in: structure.atomTreeController)
      if let context: (residueNode: SKAtomTreeNode?, atomNodes: [SKAtomTreeNode]) = context
      {
        currentCode = ProteinAminoAcidResidueReplacer.currentResidueCode(for: context.atomNodes)
      }
    }
    
    let showMenu: Bool = context != nil && currentCode != nil
    replaceMenuItem.isHidden = !showMenu
    replaceMenuItem.isEnabled = showMenu
    
    for menuItem in submenu.items
    {
      let residueCode: String = menuItem.title
      guard SKAminoAcidIdealGeometry.idealCoordinates(for: residueCode) != nil else {continue}
      
      if let context: (residueNode: SKAtomTreeNode?, atomNodes: [SKAtomTreeNode]) = context,
         let currentCode: String = currentCode
      {
        menuItem.representedObject = ReplaceAminoAcidContext(residueNode: context.residueNode,
                                                             atomNodes: context.atomNodes,
                                                             newResidueCode: residueCode)
        menuItem.state = (residueCode == currentCode) ? .on : .off
        menuItem.isEnabled = residueCode != currentCode
      }
      else
      {
        menuItem.representedObject = nil
        menuItem.state = .off
        menuItem.isEnabled = false
      }
    }
  }
  
  func menuNeedsUpdate(_ menu: NSMenu)
  {
    self.atomOutlineView?.window?.makeFirstResponder(self.atomOutlineView)
    self.updateReplaceAminoAcidMenu(for: menu)
    self.updateGroupStyleMenu(for: menu)
  }
  
  private final class ReplaceAminoAcidContext: NSObject
  {
    let residueNode: SKAtomTreeNode?
    let atomNodes: [SKAtomTreeNode]
    let newResidueCode: String
    
    init(residueNode: SKAtomTreeNode?, atomNodes: [SKAtomTreeNode], newResidueCode: String)
    {
      self.residueNode = residueNode
      self.atomNodes = atomNodes
      self.newResidueCode = newResidueCode
      super.init()
    }
  }
  
  
  // undo for large-changes: completely replace all atoms and bonds by new ones
  func setAtomBondState(inStructure structure: Structure, atomTreeController: SKAtomTreeController, bondController: SKBondSetController)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      guard let oldState: (atoms: SKAtomTreeController, bonds: SKBondSetController) = ProteinAminoAcidResidueReplacer.snapshotAtomBondState(for: structure) else {return}
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomBondState(inStructure: structure, atomTreeController: oldState.atoms, bondController: oldState.bonds)})
      
      structure.atomTreeController = atomTreeController
      structure.bondSetController = bondController
      
      structure.reComputeBoundingBox()
      structure.recomputeDensityProperties()
      structure.invalidatePolyhedraCache()
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      
      if !project.undoManager.isUndoing && !project.undoManager.isRedoing
      {
        structure.setRepresentationColorScheme(scheme: structure.atomColorSchemeIdentifier, colorSets: document.colorSets)
        structure.setRepresentationForceField(forceField: structure.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets)
      }
      
      structure.rebuildBackbone()
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      self.windowController?.detailTabViewController?.renderViewController?.clearMeasurement()
      self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
      
      if self.isDisplayingObject(structure)
      {
        self.reloadData()
      }
      
      project.isEdited = true
      document.recordProjectChange(undoManager: project.undoManager)
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
    }
  }
  
  @IBAction func replaceAminoAcid(_ sender: NSMenuItem)
  {
    guard let context: ReplaceAminoAcidContext = sender.representedObject as? ReplaceAminoAcidContext,
          let document: iRASPADocument = self.windowController?.currentDocument,
          let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
          let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
          let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
          let oldState: (atoms: SKAtomTreeController, bonds: SKBondSetController) = ProteinAminoAcidResidueReplacer.snapshotAtomBondState(for: structure) else {return}
    
    project.undoManager.setActionName(NSLocalizedString("Replace Amino Acid", comment: ""))
    
    guard ProteinAminoAcidResidueReplacer.replaceResidue(in: structure,
                                                           residueNode: context.residueNode,
                                                           atomNodes: context.atomNodes,
                                                           with: context.newResidueCode,
                                                           colorSets: document.colorSets,
                                                           forceFieldSets: document.forceFieldSets) else {return}
    
    project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomBondState(inStructure: structure, atomTreeController: oldState.atoms, bondController: oldState.bonds)})
    
    structure.recomputeDensityProperties()
    structure.invalidatePolyhedraCache()
    project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
    project.isEdited = true
    document.recordProjectChange(undoManager: project.undoManager)
    
    self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
    self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
    self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    self.windowController?.detailTabViewController?.renderViewController?.clearMeasurement()
    self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
    
    self.reloadData()
    
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
  }
  
  // undo for large-changes: completely replace all atoms and bonds by new ones
  func setStructureState(inStructure crystal: Structure, cell: SKCell, spaceGroup: SKSpacegroup, atomTreeController: SKAtomTreeController, bondController: SKBondSetController)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let spaceGroupEditor: SpaceGroupEditor = crystal.spaceGroupEditor
    {
      let oldCell: SKCell = crystal.cell
      let oldSpaceGroup: SKSpacegroup = spaceGroupEditor.spaceGroup
      let oldAtoms: SKAtomTreeController = crystal.atomTreeController
      let oldBonds: SKBondSetController = crystal.bondSetController
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setStructureState(inStructure: crystal, cell: oldCell, spaceGroup: oldSpaceGroup, atomTreeController: oldAtoms, bondController: oldBonds)})
      
      crystal.cell = cell
      spaceGroupEditor.spaceGroup = spaceGroup
      crystal.atomTreeController = atomTreeController
      crystal.bondSetController = bondController
      
      crystal.reComputeBoundingBox()
      crystal.recomputeDensityProperties()
      crystal.invalidatePolyhedraCache()
      crystal.rebuildBackbone()
    
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      
      if !project.undoManager.isUndoing && !project.undoManager.isRedoing
      {
        crystal.setRepresentationColorScheme(scheme: crystal.atomColorSchemeIdentifier, colorSets: document.colorSets)
        crystal.setRepresentationForceField(forceField: crystal.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets)
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [crystal])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [crystal])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      self.windowController?.detailTabViewController?.renderViewController?.clearMeasurement()
      self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
      
      if self.isDisplayingObject(crystal)
      {
        self.reloadData()
      }
      
      project.isEdited = true
      document.recordProjectChange(undoManager: project.undoManager)
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: crystal)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
    }
  }
  
  @IBAction func FindAndImposeSymmetry(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let outlineView: AtomOutlineView = self.atomOutlineView,
       let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
       let crystal: SpaceGroupEditor = structure.spaceGroupEditor
    {
      if let state: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController) = crystal.imposedSymmetry(colorSets: document.colorSets, forceFieldSets: document.forceFieldSets)
      {
        project.undoManager.setActionName(NSLocalizedString("Find and Impose Symmetry", comment: ""))
        project.measurementTreeNodes = []
        self.setStructureState(inStructure: structure, cell: state.cell, spaceGroup: state.spaceGroup, atomTreeController: state.atoms, bondController: state.bonds)
      }
      
      outlineView.window?.makeFirstResponder(atomOutlineView)
    }
  }

  
  @IBAction func FlattenHierarchy(_ sender: NSMenuItem)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let outlineView: AtomOutlineView = self.atomOutlineView,
       let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
       let crystal: SpaceGroupEditor = structure.spaceGroupEditor
    {
      project.undoManager.setActionName(NSLocalizedString("Flatten Hierarchy", comment: ""))
      project.measurementTreeNodes = []
      
      let state: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController) = crystal.flattenedHierarchy
      self.setStructureState(inStructure: structure, cell: state.cell, spaceGroup: state.spaceGroup, atomTreeController: state.atoms, bondController: state.bonds)
      
      outlineView.window?.makeFirstResponder(atomOutlineView)
    }
  }
  
  @IBAction func RemoveSymmetry(_ sender: NSMenuItem)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let outlineView: AtomOutlineView = self.atomOutlineView,
       let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
       let crystal: SpaceGroupEditor = structure.spaceGroupEditor
    {
      project.undoManager.setActionName(NSLocalizedString("Remove Symmetry", comment: ""))
      project.measurementTreeNodes = []
      
      let state: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController) = crystal.removedSymmetry
      self.setStructureState(inStructure: structure, cell: state.cell, spaceGroup: state.spaceGroup, atomTreeController: state.atoms, bondController: state.bonds)
      
      outlineView.window?.makeFirstResponder(atomOutlineView)
    }
  }
  
  @IBAction func WrapAtomsToCell(_ sender: NSMenuItem)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let outlineView: AtomOutlineView = self.atomOutlineView,
       let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
       let crystal: SpaceGroupEditor = structure.spaceGroupEditor
    {
      project.undoManager.setActionName(NSLocalizedString("Wrap Atoms to Cell", comment: ""))
      project.measurementTreeNodes = []
      
      let state: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController) = crystal.wrapAtomsToCell
      self.setStructureState(inStructure: structure, cell: state.cell, spaceGroup: state.spaceGroup, atomTreeController: state.atoms, bondController: state.bonds)
      
      outlineView.window?.makeFirstResponder(atomOutlineView)
    }
  }
  
  @IBAction func FindPrimitive(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let outlineView: AtomOutlineView = self.atomOutlineView,
       let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
       let crystal: SpaceGroupEditor = structure.spaceGroupEditor
    {
      if let state: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController) = crystal.primitive(colorSets: document.colorSets, forceFieldSets: document.forceFieldSets)
      {
        project.undoManager.setActionName(NSLocalizedString("Find Primitive", comment: ""))
        project.measurementTreeNodes = []
        self.setStructureState(inStructure: structure, cell: state.cell, spaceGroup: state.spaceGroup, atomTreeController: state.atoms, bondController: state.bonds)
      }
      outlineView.window?.makeFirstResponder(atomOutlineView)
    }
  }
  
  @IBAction func FindNiggli(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let outlineView: AtomOutlineView = self.atomOutlineView,
       let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
       let crystal: SpaceGroupEditor = structure.spaceGroupEditor
    {
      if let state: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController) = crystal.Niggli(colorSets: document.colorSets, forceFieldSets: document.forceFieldSets)
      {
        project.undoManager.setActionName(NSLocalizedString("Find Niggli", comment: ""))
        project.measurementTreeNodes = []
        self.setStructureState(inStructure: structure, cell: state.cell, spaceGroup: state.spaceGroup, atomTreeController: state.atoms, bondController: state.bonds)
      }
      outlineView.window?.makeFirstResponder(atomOutlineView)
    }
  }
  
  @IBAction func makeSuperCell(_ sender: NSMenuItem)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let outlineView: AtomOutlineView = self.atomOutlineView,
       let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
       let crystal: SpaceGroupEditor = structure.spaceGroupEditor
    {
      project.undoManager.setActionName(NSLocalizedString("Make Super-Cell", comment: ""))
      project.measurementTreeNodes = []
      
      let state: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController) = crystal.superCell
      self.setStructureState(inStructure: structure, cell: state.cell, spaceGroup: state.spaceGroup, atomTreeController: state.atoms, bondController: state.bonds)
      
      outlineView.window?.makeFirstResponder(atomOutlineView)
    }
  }

  
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool
  {
    guard let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled else
    {
      return false
    }
    
    if (menuItem.action == #selector(addAtom))
    {
      return ((self.representedObject as? iRASPAObject)?.object is AtomEditor)
    }
    
    if (menuItem.action == #selector(addGroupAtom))
    {
      return ((self.representedObject as? iRASPAObject)?.object is AtomEditor)
    }
    
    if (menuItem.action == #selector(setColorOfSelectedAtoms(_:)))
    {
      return !self.contextMenuTargetAtoms().isEmpty
    }
    
    if (menuItem.action == #selector(resetColorOfSelectedAtoms(_:)))
    {
      return self.contextMenuTargetAtoms().contains(where: {$0.colorOverride != nil})
    }
    
    if (menuItem.action == #selector(setGroupStyleOverride(_:)))
    {
      return !self.contextMenuTargetStyleNodes().isEmpty
    }
    
    if (menuItem.action == #selector(clearAllGroupStyleOverrides(_:)))
    {
      if let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure
      {
        return structure.hasGroupStyleOverrides
      }
      return false
    }
    
    if (menuItem.action == #selector(visibilityInversion))
    {
      if let numberOfRows = self.atomOutlineView?.numberOfRows
      {
        return numberOfRows > 1
      }
      return false
    }
    
    if (menuItem.action == #selector(selectionInversion))
    {
      if let numberOfRows = self.atomOutlineView?.numberOfRows
      {
        return numberOfRows >= 1
      }
      return false
    }
    
    if (menuItem.action == #selector(visibilityMatchSelection))
    {
      if let numberOfSelectedRows = self.atomOutlineView?.selectedRowIndexes.count
      {
        return numberOfSelectedRows >= 1
      }
      return false
    }
    
    if (menuItem.action == #selector(FlattenHierarchy))
    {
      return (self.representedObject as? iRASPAObject)?.object.spaceGroupEditor != nil
    }
    
    if (menuItem.action == #selector(WrapAtomsToCell))
    {
      return (self.representedObject as? iRASPAObject)?.object.spaceGroupEditor != nil
    }
    
    if (menuItem.action == #selector(FindAndImposeSymmetry))
    {
      return (self.representedObject as? iRASPAObject)?.object.spaceGroupEditor != nil
    }
    
    if (menuItem.action == #selector(RemoveSymmetry))
    {
      return (self.representedObject as? iRASPAObject)?.object.spaceGroupEditor != nil
    }
    
    if (menuItem.action == #selector(FindPrimitive))
    {
      return (self.representedObject as? iRASPAObject)?.object.spaceGroupEditor != nil
    }
    
    if (menuItem.action == #selector(FindNiggli))
    {
      return (self.representedObject as? iRASPAObject)?.object.spaceGroupEditor != nil
    }
    
    if (menuItem.action == #selector(makeSuperCell))
    {
      return (self.representedObject as? iRASPAObject)?.object.spaceGroupEditor != nil
    }
    
    if (menuItem.action == #selector(replaceAminoAcid(_:)))
    {
      if let clickedNode: SKAtomTreeNode = self.contextMenuClickedNode(),
         let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
         ProteinAminoAcidResidueReplacer.isProteinStructure(structure),
         ProteinAminoAcidResidueReplacer.residueContext(for: clickedNode, in: structure.atomTreeController) != nil
      {
        return menuItem.isEnabled
      }
      return false
    }
    
    if(menuItem.action == #selector(scrollToTop))
    {
      if let numberOfRows = self.atomOutlineView?.numberOfRows
      {
        return numberOfRows > 1
      }
      return false
    }
    
    if(menuItem.action == #selector(scrollToBottom))
    {
      if let numberOfRows = self.atomOutlineView?.numberOfRows
      {
        return numberOfRows > 1
      }
      return false
    }
    
    if(menuItem.action == #selector(scrollToFirstSelected))
    {
      if let structure: AtomViewer = (self.representedObject as? iRASPAObject)?.object as? AtomViewer
      {
        return structure.atomTreeController.selectedTreeNodes.count > 0
      }
      return false
    }
    
    if(menuItem.action == #selector(scrollToLastSelected))
    {
      if let structure: AtomViewer = (self.representedObject as? iRASPAObject)?.object as? AtomViewer
      {
        return structure.atomTreeController.selectedTreeNodes.count > 0
      }
      return false
    }
    
    return true
  }
  
  @IBAction func selectionInversion(_ sender: NSMenuItem)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let _: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure
    {
      let invertedSelectedTreeNodes: Set<SKAtomTreeNode> = structure.atomTreeController.invertedSelection
      let invertedSelectedAsymmetricAtoms: Set<SKAsymmetricAtom> = Set(invertedSelectedTreeNodes.flatMap{$0.flattenedNodes()}.map{$0.representedObject})
      var invertedSelectedBonds = structure.bondSetController.invertedSelection
  
      // add also all the bonds that are connected to a selected atom
      for (index, bond) in structure.bondSetController.arrangedObjects.enumerated()
      {
        if(invertedSelectedAsymmetricAtoms.contains(bond.atom1) ||
           invertedSelectedAsymmetricAtoms.contains(bond.atom2))
        {
          invertedSelectedBonds.insert(index)
        }
      }
      
      setCurrentSelection(object: structure,
                          atomSelection: invertedSelectedTreeNodes,
                          previousAtomSelection: structure.atomTreeController.selectedTreeNodes,
                          bondSelection: invertedSelectedBonds,
                          previousBondSelection: structure.bondSetController.selectedObjects,
                          actionName: NSLocalizedString("Invert Selection", comment: ""))
    }
  }
  
  func removeMovieNode(_ movie: Movie, fromItem: Scene, atIndex childIndex: Int, structure: Structure, atoms: [SKAtomTreeNode], from indexPaths: [IndexPath], bonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>], from indexSet: IndexSet, move: Bool)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      let liveIndex: Int = fromItem.movies.firstIndex(of: movie) ?? childIndex

      project.undoManager.registerUndo(withTarget: self, handler: {$0.addMovieNode(movie, inItem: fromItem, atIndex: liveIndex, structure: structure, atoms: atoms.reversed(), from: indexPaths.reversed(), bonds: bonds, from: indexSet, move: move)})
      
      if(move)
      {
        for (index, atom) in atoms.enumerated()
        {
          structure.atomTreeController.insertNode(atom, atArrangedObjectIndexPath: indexPaths[index])
          structure.atomTreeController.selectedTreeNodes.insert(atom)
        }
      
        structure.atomTreeController.tag()
      
        structure.bondSetController.arrangedObjects.insertItems(bonds, atIndexes: indexSet)
        structure.bondSetController.selectedObjects.formUnion(indexSet)
        structure.bondSetController.tag()
        structure.reComputeBoundingBox()
        structure.recomputeDensityProperties()
        structure.invalidatePolyhedraCache()
        structure.rebuildBackbone()
      }
      
      if liveIndex >= 0 && liveIndex < fromItem.movies.count
      {
        fromItem.movies.remove(at: liveIndex)
      }
      fromItem.selectedMovies.remove(movie)
      if fromItem.selectedMovie === movie
      {
        fromItem.selectedMovie = fromItem.selectedMovies.first ?? fromItem.movies.first
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: fromItem.allRenderFrames)
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      
      self.windowController?.masterTabViewController?.reloadData()
      self.windowController?.detailTabViewController?.reloadData()
      
      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      
      self.windowController?.detailTabViewController?.renderViewController?.clearMeasurement()
      self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
      
      self.updateNetChargeTextField()
    }
  }
  
  func addMovieNode(_ movie: Movie, inItem: Scene, atIndex childIndex: Int, structure: Structure, atoms: [SKAtomTreeNode], from indexPaths: [IndexPath], bonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>], from indexSet: IndexSet, move: Bool)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      let clampedIndex: Int = min(max(0, childIndex), inItem.movies.count)

      project.undoManager.registerUndo(withTarget: self, handler: {$0.removeMovieNode(movie, fromItem: inItem, atIndex: clampedIndex, structure: structure, atoms: atoms.reversed(), from: indexPaths.reversed(), bonds: bonds, from: indexSet, move: move)})
      if(!project.undoManager.isUndoing)
      {
        project.undoManager.setActionName(NSLocalizedString(move ? "Move Selection to Movie" : "Copy Selection to Movie", comment: ""))
      }

      // Compute & sort leaf nodes BEFORE removing them from structure.atomTreeController (removal clears indexPath)
      let orderedLeafNodes: [SKAtomTreeNode] = Array(Set(atoms.flatMap{$0.flattenedLeafNodes()})).sorted(by: { $0.indexPath < $1.indexPath })
      
      if(move)
      {
        for atom in atoms
        {
          structure.atomTreeController.removeNode(atom)
        }
      
        structure.atomTreeController.selectedTreeNodes = []
        structure.atomTreeController.tag()
        
        structure.bondSetController.arrangedObjects.remove(at: indexSet)
        structure.bondSetController.selectedObjects = []
        structure.bondSetController.tag()
        structure.reComputeBoundingBox()
        structure.recomputeDensityProperties()
        structure.invalidatePolyhedraCache()
        structure.rebuildBackbone()
      }
      
      // Only populate the new movie's structure on initial creation; on Redo it already holds its atoms/bonds.
      if let newstructure = movie.frames.first?.frames.first?.object as? Structure,
         newstructure.atomTreeController.flattenedLeafNodes().isEmpty
      {
        for (index, atom) in orderedLeafNodes.enumerated()
        {
          let assymetricAtom: SKAsymmetricAtom = SKAsymmetricAtom(copy: atom.representedObject.copy())
          let treeNode: SKAtomTreeNode = SKAtomTreeNode(name: atom.displayName, representedObject: assymetricAtom)
          newstructure.atomTreeController.insertNode(treeNode, atArrangedObjectIndexPath: [index])
          newstructure.expandSymmetry(asymmetricAtom: assymetricAtom)
        }
        newstructure.atomTreeController.tag()
        
        newstructure.setRepresentationStyle(style: structure.atomRepresentationStyle)
        newstructure.setRepresentationType(type: structure.atomRepresentationType)
        
        if let document: iRASPADocument = self.windowController?.currentDocument
        {
          newstructure.setRepresentationForceField(forceField: newstructure.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets)
        }
        
        newstructure.reComputeBoundingBox()
        newstructure.reComputeBonds()
        newstructure.bondSetController.tag()
      }
      
      // make sure the movie has a selected-frame
      // (otherwise it does not show up in the RenderView)
      if movie.selectedFrame == nil
      {
        if let selectedFrame = movie.frames.first
        {
          movie.selectedFrame = selectedFrame
          movie.selectedFrames.insert(selectedFrame)
        }
      }
      
      // insert new node
      inItem.movies.insert(movie, at: clampedIndex)
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: inItem.allRenderFrames)
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
      
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      
      self.windowController?.masterTabViewController?.reloadData()
      self.windowController?.detailTabViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      
      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      
      self.windowController?.detailTabViewController?.renderViewController?.clearMeasurement()
      self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
      
      self.updateNetChargeTextField()
    }
  }
  
  @IBAction func selectionCopyToMovie(_ sender: NSMenuItem)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let iRASPAStructure: iRASPAObject = self.representedObject as? iRASPAObject,
       let currentSelectedScene: Scene = project.sceneList.selectedScene,
       let currentSelectedMovie: Movie = currentSelectedScene.selectedMovie,
       let index: Int = currentSelectedScene.movies.firstIndex(of: currentSelectedMovie),
       let structure: Structure = iRASPAStructure.object as? Structure
    {
      let selectedAtoms: [SKAtomTreeNode] = Array(Set(structure.atomTreeController.selectedTreeNodes.flatMap{$0.flattenedNodes()})).sorted(by: { $0.indexPath > $1.indexPath })
      guard !selectedAtoms.isEmpty else { return }

      let frame: iRASPAObject = iRASPAStructure.copy()
      let movie: Movie = Movie(frame: frame)
      
      movie.selectedFrame = frame
      movie.selectedFrames.insert(frame)
      
      let indexPaths: [IndexPath] = selectedAtoms.map{$0.indexPath}
      
      let indexSet: IndexSet = structure.bondSetController.selectedObjects
      let selectedBonds: [SKAsymmetricBond] = structure.bondSetController.arrangedObjects[indexSet]
      
      self.addMovieNode(movie, inItem: currentSelectedScene, atIndex: index+1, structure: structure, atoms: selectedAtoms, from: indexPaths, bonds: selectedBonds,  from: indexSet, move: false)
    }
  }
  
  @IBAction func selectionMoveToMovie(_ sender: NSMenuItem)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let iRASPAStructure: iRASPAObject = self.representedObject as? iRASPAObject,
       let currentSelectedScene: Scene = project.sceneList.selectedScene,
       let currentSelectedMovie: Movie = currentSelectedScene.selectedMovie,
       let index: Int = currentSelectedScene.movies.firstIndex(of: currentSelectedMovie),
       let structure: Structure = iRASPAStructure.object as? Structure
    {
      let selectedAtoms: [SKAtomTreeNode] = Array(Set(structure.atomTreeController.selectedTreeNodes.flatMap{$0.flattenedNodes()})).sorted(by: { $0.indexPath > $1.indexPath })
      guard !selectedAtoms.isEmpty else { return }

      let frame: iRASPAObject = iRASPAStructure.copy()
      let movie: Movie = Movie(frame: frame)
      
      movie.selectedFrame = frame
      movie.selectedFrames.insert(frame)
      
      let indexPaths: [IndexPath] = selectedAtoms.map{$0.indexPath}
      
      // the atoms are moved out of this structure, so also take the bonds that are connected to them
      var indexSet: IndexSet = structure.bondSetController.selectedObjects
      let movedAtoms: Set<SKAsymmetricAtom> = Set(selectedAtoms.map{$0.representedObject})
      for (bondIndex, bond) in structure.bondSetController.arrangedObjects.enumerated()
      {
        if movedAtoms.contains(bond.atom1) || movedAtoms.contains(bond.atom2)
        {
          indexSet.insert(bondIndex)
        }
      }
      let selectedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = structure.bondSetController.arrangedObjects[indexSet]
      
      self.addMovieNode(movie, inItem: currentSelectedScene, atIndex: index+1, structure: structure, atoms: selectedAtoms, from: indexPaths, bonds: selectedBonds, from: indexSet, move: true)
    }
  }

  func setAtomVisibilities(_ changes: [(atom: SKAsymmetricAtom, isVisible: Bool)], inStructure structure: Structure, actionName: String)
  {
    guard !changes.isEmpty,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else { return }

    let reverseChanges: [(atom: SKAsymmetricAtom, isVisible: Bool)] = changes.map { ($0.atom, $0.atom.isVisible) }
    project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomVisibilities(reverseChanges, inStructure: structure, actionName: actionName)})
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    for change in changes
    {
      change.atom.isVisible = change.isVisible
    }

    structure.atomTreeController.tag()

    self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    self.windowController?.detailTabViewController?.renderViewController?.reloadVisibility()
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)

    if self.isDisplayingObject(structure)
    {
      let savedObserveNotifications: Bool = observeNotifications
      observeNotifications = false
      self.atomOutlineView?.reloadData()
      self.programmaticallySetSelection()
      observeNotifications = savedObserveNotifications
    }

    project.isEdited = true
    self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }
  
  @IBAction func visibilityInversion(_ sender: NSMenuItem)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure
    {
      let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map{$0.representedObject}
      let changes: [(atom: SKAsymmetricAtom, isVisible: Bool)] = asymmetricAtoms.map { ($0, !$0.isVisible) }
      self.setAtomVisibilities(changes, inStructure: structure, actionName: NSLocalizedString("Invert Visibility", comment: ""))
    }
  }
  
  @IBAction func visibilityMatchSelection(_ sender: NSMenuItem)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure
    {
      let selectedAsymmetricAtoms: Set<ObjectIdentifier> = Set(structure.atomTreeController.selectedTreeNodes.flatMap{$0.flattenedLeafNodes()}.map{ObjectIdentifier($0.representedObject)})
      let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map{$0.representedObject}
      let changes: [(atom: SKAsymmetricAtom, isVisible: Bool)] = asymmetricAtoms.compactMap { atom in
        let target: Bool = selectedAsymmetricAtoms.contains(ObjectIdentifier(atom))
        return atom.isVisible == target ? nil : (atom, target)
      }
      self.setAtomVisibilities(changes, inStructure: structure, actionName: NSLocalizedString("Match Visibility to Selection", comment: ""))
    }
  }
  
  @IBAction func checkBoxAction(_ sender: NSButton)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let row: Int = self.atomOutlineView?.row(for: sender), row >= 0,
       let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure
    {
      let toggledState: Bool = sender.state == NSControl.StateValue.on
      var changes: [(atom: SKAsymmetricAtom, isVisible: Bool)] = []
      if NSEvent.modifierFlags.contains(.option)
      {
        let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map{$0.representedObject}
        changes = asymmetricAtoms.compactMap { $0.isVisible == toggledState ? nil : ($0, toggledState) }
      }
      else if let treeNode: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
      {
        let affectedNodes: [SKAtomTreeNode] = treeNode.isGroup ? treeNode.flattenedNodes() : [treeNode]
        let seen = NSMutableSet()
        for node in affectedNodes
        {
          let atom: SKAsymmetricAtom = node.representedObject
          if !seen.contains(atom)
          {
            seen.add(atom)
            if atom.isVisible != toggledState
            {
              changes.append((atom, toggledState))
            }
          }
        }
      }
      self.setAtomVisibilities(changes, inStructure: structure, actionName: NSLocalizedString("Change Atom Visibility", comment: ""))
    }
  }
  
  @IBAction func scrollToTop(_ sender: NSMenuItem)
  {
    if let numberOfRows = self.atomOutlineView?.numberOfRows, numberOfRows>0
    {
      self.atomOutlineView?.scrollRowToVisible(0)
    }
  }
  
  @IBAction func scrollToBottom(_ sender: NSMenuItem)
  {
    if let lastRow = self.atomOutlineView?.numberOfRows
    {
      self.atomOutlineView?.scrollRowToVisible(lastRow - 1)
    }
  }
  
  @IBAction func scrollToFirstSelected(_ sender: NSMenuItem)
  {
    if let selectedRowIndexSet = self.atomOutlineView?.selectedRowIndexes,
       let firstSelectedRow = selectedRowIndexSet.first
    {
      self.atomOutlineView?.scrollRowToVisible(firstSelectedRow)
    }
  }
  
  @IBAction func scrollToLastSelected(_ sender: NSMenuItem)
  {
    if let selectedRowIndexSet = self.atomOutlineView?.selectedRowIndexes,
       let lastSelectedRow = selectedRowIndexSet.last
    {
      self.atomOutlineView?.scrollRowToVisible(lastSelectedRow)
    }
  }
  
  @IBAction func exportAsPDB(_ sender: NSMenuItem)
  {
    if let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure
    {
      let state: (cell: SKCell, spaceGroup: SKSpacegroup, atoms: SKAtomTreeController, bonds: SKBondSetController) = structure.superCell
      
      // PDB uses Cartesian coordinates
      let exportAtoms: [SKAsymmetricAtom] = state.atoms.flattenedLeafNodes().compactMap{$0.representedObject}.compactMap({ (atomModel) -> SKAsymmetricAtom? in
        atomModel.position = structure.absoluteCartesianModelPosition(for: atomModel.position, replicaPosition: SIMD3<Int32>())
        return atomModel
      })
      
      let isPeriodic: Bool = structure.periodicDomain != nil
      let exportCell: SKCell = isPeriodic ? structure.cell : SKCell(boundingBox: structure.cell.boundingBox)
      let exportOrigin: SIMD3<Double> = isPeriodic ? SIMD3<Double>(0, 0, 0) : structure.cell.boundingBox.minimum
      let stringData: String = SKPDBWriter.shared.string(displayName: structure.displayName, spaceGroupHallNumber: 1, cell: exportCell, atoms: exportAtoms, origin: exportOrigin)
        
      let savePanel: NSSavePanel = NSSavePanel()
      savePanel.allowedFileTypes = ["pdb"]
      savePanel.nameFieldStringValue = "\(structure.displayName).pdb"
      savePanel.canSelectHiddenExtension = true
      
      let attributedString: NSAttributedString = NSAttributedString(string: "Note: Precision was lost when converting to PDB-format.")
      let accessoryView: NSView = NSView(frame: NSMakeRect(0.0, 0.0, 400, 20.0))
      let textView: NSTextView = NSTextView(frame: NSMakeRect(0.0, 2.0, 400, 16.0))
      textView.drawsBackground = false
      textView.isEditable = false
      textView.textStorage?.setAttributedString(attributedString)
      accessoryView.addSubview(textView)
      savePanel.accessoryView = textView
      
      guard let window: NSWindow = self.view.window else { return }
      savePanel.beginSheetModal(for: window, completionHandler: { (result) -> Void in
        if result == NSApplication.ModalResponse.OK
        {
          if let url = savePanel.url
          {
            do
            {
              try stringData.write(to: url, atomically: true, encoding: String.Encoding.utf8)
            }
            catch
            {
              
            }
          }
        }
      })
    }
  }
  
  @IBAction func exportAsMMCIF(_ sender: NSMenuItem)
  {
    if let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure
    {
      let atoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
      
      
      let isPeriodic: Bool = structure.periodicDomain != nil
      let exportCell: SKCell = isPeriodic ? structure.cell : SKCell(boundingBox: structure.cell.boundingBox)
      let exportOrigin: SIMD3<Double> = isPeriodic ? SIMD3<Double>(0, 0, 0) : structure.cell.boundingBox.minimum
      let withBioInfo: Bool = (structure.proteinRibbon != nil || structure.dnaRibbon != nil)
      let stringData: String = SKmmCIFWriter.shared.string(displayName: structure.displayName, spaceGroupHallNumber: structure.spaceGroupHallNumber, cell: exportCell, atoms: atoms, atomsAreFractional: structure.isFractional, exportFractional: false, withProteinInfo: withBioInfo, origin: exportOrigin)
      
      let savePanel: NSSavePanel = NSSavePanel()
      savePanel.allowedFileTypes = ["cif"]
      savePanel.nameFieldStringValue = "\(structure.displayName).cif"
      savePanel.canSelectHiddenExtension = true
      
      guard let window: NSWindow = self.view.window else { return }
      savePanel.beginSheetModal(for: window, completionHandler: { (result) -> Void in
        if result == NSApplication.ModalResponse.OK
        {
          if let url = savePanel.url
          {
            do
            {
              try stringData.write(to: url, atomically: true, encoding: String.Encoding.utf8)
            }
            catch
            {
              
            }
          }
        }
      })
    }
  }
  
  @IBAction func exportAsCIF(_ sender: NSMenuItem)
  {
    if let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure
    {
      let atoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
      
      
      let isPeriodic: Bool = structure.periodicDomain != nil
      let exportCell: SKCell = isPeriodic ? structure.cell : SKCell(boundingBox: structure.cell.boundingBox)
      let exportOrigin: SIMD3<Double> = isPeriodic ? SIMD3<Double>(0, 0, 0) : structure.cell.boundingBox.minimum
      let stringData: String = SKCIFWriter.shared.string(displayName: structure.displayName, spaceGroupHallNumber: structure.spaceGroupHallNumber, cell: exportCell, atoms: atoms, exportFractional: structure.isFractional, origin: exportOrigin)
      
      let savePanel: NSSavePanel = NSSavePanel()
      savePanel.allowedFileTypes = ["cif"]
      savePanel.nameFieldStringValue = "\(structure.displayName).cif"
      savePanel.canSelectHiddenExtension = true
      
      guard let window: NSWindow = self.view.window else { return }
      savePanel.beginSheetModal(for: window, completionHandler: { (result) -> Void in
        if result == NSApplication.ModalResponse.OK
        {
          if let url = savePanel.url
          {
            do
            {
              try stringData.write(to: url, atomically: true, encoding: String.Encoding.utf8)
            }
            catch
            {
              
            }
          }
        }
      })
    }
  }
  
  @IBAction func exportAsXYZ(_ sender: NSMenuItem)
  {
    if let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure
    {
      let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
      let atoms: [(Int, SIMD3<Double>)] = asymmetricAtoms.flatMap{$0.copies}.compactMap{($0.asymmetricParentAtom.elementIdentifier,structure.absoluteCartesianModelPosition(for: $0.position, replicaPosition: SIMD3<Int32>()) )}
      
      let isPeriodic: Bool = structure.periodicDomain != nil
      let unitCell: double3x3 = isPeriodic ? structure.cell.unitCell : SKCell(boundingBox: structure.cell.boundingBox).unitCell
      let exportOrigin: SIMD3<Double> = isPeriodic ? SIMD3<Double>(0, 0, 0) : structure.cell.boundingBox.minimum
      let commentString: String = "Lattice=\"\(unitCell[0][0]) \(unitCell[0][1]) \(unitCell[0][2]) \(unitCell[1][0]) \(unitCell[1][1]) \(unitCell[1][2]) \(unitCell[2][0]) \(unitCell[2][1]) \(unitCell[2][2])\" "
      let stringData: String = SKXYZWriter.shared.string(displayName: structure.displayName, commentString: commentString, atoms: atoms, origin: exportOrigin)
      
      
      let savePanel: NSSavePanel = NSSavePanel()
      savePanel.allowedFileTypes = ["xyz"]
      savePanel.nameFieldStringValue = "\(structure.displayName).xyz"
      savePanel.canSelectHiddenExtension = true
      
      let attributedString: NSAttributedString = NSAttributedString(string: "Note: Any information on the unit-cell is lost.")
      let accessoryView: NSView = NSView(frame: NSMakeRect(0.0, 0.0, 400, 20.0))
      let textView: NSTextView = NSTextView(frame: NSMakeRect(0.0, 2.0, 400, 16.0))
      textView.drawsBackground = false
      textView.isEditable = false
      textView.textStorage?.setAttributedString(attributedString)
      accessoryView.addSubview(textView)
      savePanel.accessoryView = textView
      
      guard let window: NSWindow = self.view.window else { return }
      savePanel.beginSheetModal(for: window, completionHandler: { (result) -> Void in
        if result == NSApplication.ModalResponse.OK
        {
          if let url = savePanel.url
          {
            do
            {
              try stringData.write(to: url, atomically: true, encoding: String.Encoding.utf8)
            }
            catch
            {
              
            }
          }
        }
      })
    }
  }
  
  // VASP: positions between 0.0 and 1.0
  // if "atomsAreFractional" is true, then fractional positions are written, otherwise Cartesian
  @IBAction func exportAsVASP(_ sender: NSMenuItem)
  {
    if let object: Object = (self.representedObject as? iRASPAObject)?.object,
       let structure: Structure = object as? Structure
    {
      let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
      let atomCopies: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
      
      let isPeriodic: Bool = structure.periodicDomain != nil
      let exportCell: SKCell = isPeriodic ? structure.cell : SKCell(boundingBox: structure.cell.boundingBox)
      let exportOrigin: SIMD3<Double> = isPeriodic ? SIMD3<Double>(0, 0, 0) : structure.cell.boundingBox.minimum
      let exportFractional: Bool = structure.isFractional || (isPeriodic && (structure.proteinRibbon != nil || structure.dnaRibbon != nil))
      let atoms: [(Int, SIMD3<Double>, Bool3)] = atomCopies.map { copy in
        let pos: SIMD3<Double>
        if structure.isFractional
        {
          pos = fract(copy.position)
        }
        else if exportFractional
        {
          pos = fract(structure.cell.convertToFractional(copy.position))
        }
        else
        {
          pos = copy.position
        }
        return (copy.asymmetricParentAtom.elementIdentifier, pos, copy.asymmetricParentAtom.isFixed)
      }
      let stringData: String = SKVASPWriter.shared.string(displayName: structure.displayName, cell: exportCell, atoms: atoms, atomsAreFractional: exportFractional, origin: exportOrigin)
      
      
      let savePanel: NSSavePanel = NSSavePanel()
      savePanel.allowedFileTypes = ["poscar"]
      savePanel.nameFieldStringValue = "\(structure.displayName).poscar"
      savePanel.canSelectHiddenExtension = true
      
      
      guard let window: NSWindow = self.view.window else { return }
      savePanel.beginSheetModal(for: window, completionHandler: { (result) -> Void in
        if result == NSApplication.ModalResponse.OK
        {
          if let url = savePanel.url
          {
            do
            {
              try stringData.write(to: url, atomically: true, encoding: String.Encoding.utf8)
            }
            catch
            {
              
            }
          }
        }
      })
    }
  }
  
  
  func outlineView(_ outlineView: NSOutlineView, mouseDownInHeaderOf tableColumn: NSTableColumn)
  {
    outlineView.window?.makeFirstResponder(outlineView)
  }
  
  
  
  // MARK: Search and filter
  // =====================================================================
  
  
  @IBAction func updateFilterAction(_ sender: NSSearchField)
  {
    let searchString: String = sender.stringValue
    
    if (searchString.isEmpty)
    {
      // restore no filtering
      if let object: Object = (self.representedObject as? iRASPAObject)?.object,
         let structure: Structure = object as? Structure
      {
        structure.atomTreeController.filterPredicate = {_ in return true}
        structure.atomTreeController.updateFilteredNodes()
        filterContent = false
        
        self.observeNotifications = false
        
        // reload all available items and reacquire all views
        self.atomOutlineView?.reloadData()
        self.programmaticallySetSelection()
        
        self.windowController?.detailTabViewController?.renderViewController?.reloadData()
        
        self.observeNotifications = true
      }
    }
    else
    {
      // filter
      if let object: Object = (self.representedObject as? iRASPAObject)?.object,
         let structure: Structure = object as? Structure
      {
        structure.atomTreeController.filterPredicate = {
          atomTreeNode in
          let nodeString =  atomTreeNode.representedObject.displayName
          return nodeString.range(of: searchString, options: [.caseInsensitive,.regularExpression]) != nil
        }
        filterContent = true
        structure.atomTreeController.updateFilteredNodes()
        
        self.observeNotifications = false
        
        // reload all available items and reacquire all views
        self.atomOutlineView?.reloadData()
        self.atomOutlineView?.expandItem(nil, expandChildren: true)
        self.programmaticallySetSelection()
        
        self.windowController?.detailTabViewController?.renderViewController?.reloadData()
        
        self.observeNotifications = true
      }
    }
    
  }
  
  // MARK: Edit tableview
  // =====================================================================
  
  

  func fixAsymmetricAtom(_ atomNode: SKAtomTreeNode, to isFixed: Bool3, inObject object: Object? = nil)
  {
    let asymmetricAtom = atomNode.representedObject
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let targetObject: Object = object ?? (self.representedObject as? iRASPAObject)?.object
    {
      let oldIsFixed: Bool3 = asymmetricAtom.isFixed
      
      project.undoManager.registerUndo(withTarget: self, handler: {$0.fixAsymmetricAtom(atomNode, to: oldIsFixed, inObject: targetObject)})
        
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Fix Atom", comment: ""))
      }
      
      asymmetricAtom.isFixed = isFixed
      
      proxyProject.representedObject.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      
      // Update at the next iteration (reloading could be in progress)
      DispatchQueue.main.async(execute: {
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: targetObject)
        if self.isDisplayingObject(targetObject),
           let row: Int = self.atomOutlineView?.row(forItem: atomNode), row >= 0,
           let column: Int = self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomFixedColumn")), column >= 0
        {
          self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
        }
      })
    }
  }
  
  @IBAction func fixAtom(_ sender: NSSegmentedControl)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let superView = sender.superview,
       let row: Int = self.atomOutlineView?.row(for: superView), row >= 0
    {
      self.atomOutlineView?.window?.makeFirstResponder(self.atomOutlineView)
      if let atomNode: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
      {
        let isFixed: Bool3
        if NSEvent.modifierFlags.contains(.option)
        {
          isFixed = Bool3(sender.isSelected(forSegment: 0),sender.isSelected(forSegment: 1),sender.isSelected(forSegment: 2))
        }
        else
        {
          let state: Bool = sender.isSelected(forSegment: sender.selectedSegment)
          isFixed = Bool3(state, state, state)
        }
        self.fixAsymmetricAtom(atomNode, to: isFixed, inObject: (self.representedObject as? iRASPAObject)?.object)
      }
    }
  }

  
  func setAtomName(_ atomTreeNode: SKAtomTreeNode, to newValue: String, inObject object: Object? = nil)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      let targetObject: Object? = object ?? (self.representedObject as? iRASPAObject)?.object
      let atom = atomTreeNode.representedObject
      let oldName: String = atom.displayName
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomName(atomTreeNode, to: oldName, inObject: targetObject)})
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Atom Name", comment: "Change atom name"))
      }
      atomTreeNode.displayName = newValue
      atomTreeNode.representedObject.displayName = newValue
      
      // reload item in the outlineView
      if let targetObject = targetObject, self.isDisplayingObject(targetObject),
         let row: Int = self.atomOutlineView?.row(forItem: atomTreeNode), row >= 0
      {
        if atomTreeNode.isGroup
        {
          self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
        }
        else if let column: Int = self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomNameColumn")), column >= 0
        {
          self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
        }
      }

      self.proxyProject?.representedObject.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      if let targetObject = targetObject
      {
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: targetObject)
      }
    }
  }
  
  
  @IBAction func changedName(_ sender: NSTextField)
  {
    let newValue: String = sender.stringValue
    
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let superView = sender.superview,
       let row: Int = self.atomOutlineView?.row(for: superView), row >= 0,
       let node: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
    {
      guard node.representedObject.displayName != newValue else { return }
      setAtomName(node, to: newValue, inObject: (self.representedObject as? iRASPAObject)?.object)
    }
  }
  
  func setAtomElement(_ atomTreeNode: SKAtomTreeNode, to newElementId: Int, inStructure targetStructure: Structure? = nil, restoredBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>]? = nil, restoredBondSelection: IndexSet? = nil)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let structure: Structure = targetStructure ?? ((self.representedObject as? iRASPAObject)?.object as? Structure)
    {
      let atom = atomTreeNode.representedObject
      let oldId: Int = atom.elementIdentifier
      let savedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = structure.bondSetController.arrangedObjects
      let savedBondSelection: IndexSet = structure.bondSetController.selectedObjects
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomElement(atomTreeNode, to: oldId, inStructure: structure, restoredBonds: savedBonds, restoredBondSelection: savedBondSelection)})
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Atom Element", comment: ""))
      }
      
      atom.elementIdentifier = newElementId
      
      structure.setRepresentationStyle(style: structure.atomRepresentationStyle, for: [atom])
      structure.setRepresentationType(type: structure.atomRepresentationType, for: [atom])
      structure.setRepresentationColorScheme(scheme: structure.atomColorSchemeIdentifier, colorSets: document.colorSets)
      
      // reload item in the outlineView (both element and name/color-dot column)
      if self.isDisplayingObject(structure),
         let row: Int = self.atomOutlineView?.row(forItem: atomTreeNode), row >= 0
      {
        var columns: IndexSet = []
        if let column: Int = self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomElementColumn")), column >= 0
        {
          columns.insert(column)
        }
        if let nameCol: Int = self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomNameColumn")), nameCol >= 0
        {
          columns.insert(nameCol)
        }
        if !columns.isEmpty
        {
          self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: columns)
        }
      }
      
      // reload: the size and influence of the atom has changed
      if let restoredBonds = restoredBonds
      {
        structure.bondSetController.arrangedObjects = restoredBonds
        structure.bondSetController.selectedObjects = (restoredBondSelection ?? []).filteredIndexSet { $0 >= 0 && $0 < restoredBonds.count }
        structure.bondSetController.tag()
      }
      else
      {
        structure.bondSetController.selectedObjects = []
        structure.reComputeBonds()
      }
      structure.reComputeBoundingBox()
      structure.recomputeDensityProperties()
      structure.recomputeSelectionBodyFixedBasis(index: -1)
      structure.invalidatePolyhedraCache()
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
      
      project.isEdited = true
      document.recordProjectChange(undoManager: project.undoManager)
    }
  }
  
  func setForceFieldType(_ atomTreeNode: SKAtomTreeNode, to newUniqueForceFieldName: String, inStructure targetStructure: Structure? = nil, restoredBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>]? = nil, restoredBondSelection: IndexSet? = nil)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let structure: Structure = targetStructure ?? ((self.representedObject as? iRASPAObject)?.object as? Structure)
    {
      let atom = atomTreeNode.representedObject
      let oldId: String = atom.uniqueForceFieldName
      let savedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = structure.bondSetController.arrangedObjects
      let savedBondSelection: IndexSet = structure.bondSetController.selectedObjects
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setForceFieldType(atomTreeNode, to: oldId, inStructure: structure, restoredBonds: savedBonds, restoredBondSelection: savedBondSelection)})
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Atom Force Field Type", comment: ""))
      }
      
      atom.uniqueForceFieldName = newUniqueForceFieldName
      
      structure.setRepresentationColorScheme(scheme: structure.atomColorSchemeIdentifier, colorSets: document.colorSets)
      structure.setRepresentationForceField(forceField: structure.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets)
      
      // reload item in the outlineView
      if self.isDisplayingObject(structure),
         let row: Int = self.atomOutlineView?.row(forItem: atomTreeNode), row >= 0
      {
        var columns: IndexSet = []
        if let column: Int = self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomUniqueForceFieldIdentifierColumn")), column >= 0
        {
          columns.insert(column)
        }
        if let nameCol: Int = self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomNameColumn")), nameCol >= 0
        {
          columns.insert(nameCol)
        }
        if !columns.isEmpty
        {
          self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: columns)
        }
      }
      
      // reload: the size and influence of the atom has changed
      if let restoredBonds = restoredBonds
      {
        structure.bondSetController.arrangedObjects = restoredBonds
        structure.bondSetController.selectedObjects = (restoredBondSelection ?? []).filteredIndexSet { $0 >= 0 && $0 < restoredBonds.count }
        structure.bondSetController.tag()
      }
      else
      {
        structure.bondSetController.selectedObjects = []
        structure.reComputeBonds()
      }
      structure.reComputeBoundingBox()
      structure.invalidatePolyhedraCache()
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
      
      project.isEdited = true
      document.recordProjectChange(undoManager: project.undoManager)
    }
  }
  
  @IBAction func changedElement(_ sender: NSTextField)
  {
    let elementName: String = sender.stringValue
    
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let superView = sender.superview,
       let row: Int = self.atomOutlineView?.row(for: superView), row >= 0,
       let atomTreeNode: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
    {
      if let atomicNumber: Int = SKElement.atomicNumber(forSymbol: elementName)
      {
        guard atomTreeNode.representedObject.elementIdentifier != atomicNumber else { return }
        setAtomElement(atomTreeNode, to: atomicNumber, inStructure: (self.representedObject as? iRASPAObject)?.object as? Structure)
      }
      else
      {
        // reload item in the outlineView
        if let row: Int = self.atomOutlineView?.row(forItem: atomTreeNode), row >= 0
        {
          // work around bug that causes 'reloadItem' to not do anything
          if let column: Int = self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomElementColumn")), column >= 0
          {
            self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
          }
        }
        LogQueue.shared.error(destination: self.windowController, message: "Element \(elementName) unknown. Select correct element type.")
      }
    }
  }
  
  @IBAction func changedUniqueForceFieldIdentifier(_ sender: NSTextField)
  {
    let uniqueForceFieldName: String = sender.stringValue
    
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let superView = sender.superview,
       let row: Int = self.atomOutlineView?.row(for: superView), row >= 0,
       let node: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
    {
      guard node.representedObject.uniqueForceFieldName != uniqueForceFieldName else { return }
      setForceFieldType(node, to: uniqueForceFieldName, inStructure: (self.representedObject as? iRASPAObject)?.object as? Structure)
    }
  }
  
  func setAtomOccupancy(_ atomTreeNode: SKAtomTreeNode, to newValue: Double, inStructure targetStructure: Structure? = nil, restoredBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>]? = nil, restoredBondSelection: IndexSet? = nil)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let structure: Structure = targetStructure ?? ((self.representedObject as? iRASPAObject)?.object as? Structure)
    {
      let atom = atomTreeNode.representedObject
      let oldOccupancy: Double = atom.occupancy
      let savedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = structure.bondSetController.arrangedObjects
      let savedBondSelection: IndexSet = structure.bondSetController.selectedObjects
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomOccupancy(atomTreeNode, to: oldOccupancy, inStructure: structure, restoredBonds: savedBonds, restoredBondSelection: savedBondSelection)})
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Atom Occupancy", comment: ""))
      }
      atom.occupancy = newValue
      
      structure.expandSymmetry(asymmetricAtom: atom)
      
      // reload item in the outlineView
      if self.isDisplayingObject(structure),
         let row: Int = self.atomOutlineView?.row(forItem: atomTreeNode), row >= 0,
         let column: Int = self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomOccupancyColumn")), column >= 0
      {
        self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
      }
      
      structure.reComputeBoundingBox()
      structure.recomputeDensityProperties()
      structure.invalidatePolyhedraCache()
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      if let restoredBonds = restoredBonds
      {
        structure.bondSetController.arrangedObjects = restoredBonds
        structure.bondSetController.selectedObjects = (restoredBondSelection ?? []).filteredIndexSet { $0 >= 0 && $0 < restoredBonds.count }
        structure.bondSetController.tag()
      }
      else
      {
        structure.bondSetController.selectedObjects = []
        structure.reComputeBonds()
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
      
      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
    }
  }
  
  
  @IBAction func changedOccupancy(_ sender: NSTextField)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let superView = sender.superview,
       let row: Int = self.atomOutlineView?.row(for: superView), row >= 0,
       let node: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
    {
      let atom = node.representedObject
      // make sure we can convert it to a number
      if let _: NSNumber = fullPrecisionNumberFormatter.number(from: sender.stringValue)
      {
        guard atom.occupancy != sender.doubleValue else { return }
        // but use the full precision from the textField
        setAtomOccupancy(node, to: sender.doubleValue, inStructure: (self.representedObject as? iRASPAObject)?.object as? Structure)
      }
      else
      {
        // reset value if the input is not correct
        sender.doubleValue = atom.occupancy
      }
    }
  }
  
  func setAtomPositionX(_ atomTreeNode: SKAtomTreeNode, to newValue: Double, inObject targetObject: Object? = nil, restoredBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>]? = nil, restoredBondSelection: IndexSet? = nil)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let object: Object = targetObject ?? (self.representedObject as? iRASPAObject)?.object,
       let atomViewer: AtomEditor = object as? AtomEditor
    {
      let atom = atomTreeNode.representedObject
      let oldPosition: Double = atom.position.x
      let savedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>]? = (object as? BondEditor)?.bondSetController.arrangedObjects
      let savedBondSelection: IndexSet? = (object as? BondEditor)?.bondSetController.selectedObjects
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomPositionX(atomTreeNode, to: oldPosition, inObject: object, restoredBonds: savedBonds, restoredBondSelection: savedBondSelection)})
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Atom X-Position", comment: ""))
      }
      atom.position.x = newValue
      
      atomViewer.expandSymmetry(asymmetricAtom: atom)
      atomViewer.recomputeSelectionBodyFixedBasis(index: -1)
      
      // reload item in the outlineView
      if self.isDisplayingObject(object),
         let row: Int = self.atomOutlineView?.row(forItem: atomTreeNode), row >= 0,
         let column: Int = self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomPositionXColumn")), column >= 0
      {
        self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
      }
      
      object.reComputeBoundingBox()
      project.renderCamera?.boundingBox = project.renderBoundingBox
      if let structure: Structure = object as? Structure
      {
        structure.invalidatePolyhedraCache()
        structure.rebuildBackbone()
      }
      
      if let bondViewer: BondEditor = object as? BondEditor
      {
        if let restoredBonds = restoredBonds
        {
          bondViewer.bondSetController.arrangedObjects = restoredBonds
          bondViewer.bondSetController.selectedObjects = (restoredBondSelection ?? []).filteredIndexSet { $0 >= 0 && $0 < restoredBonds.count }
          bondViewer.bondSetController.tag()
        }
        else
        {
          bondViewer.bondSetController.selectedObjects = []
          bondViewer.reComputeBonds()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [object])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: object)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
      
      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
    }
  }
  
  
  @IBAction func changedPositionX(_ sender: NSTextField)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let superView = sender.superview,
       let row: Int = self.atomOutlineView?.row(for: superView), row >= 0,
       let node: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
    {
      let atom = node.representedObject
      // make sure we can convert it to a number
      if let _: NSNumber = fullPrecisionNumberFormatter.number(from: sender.stringValue)
      {
        guard atom.position.x != sender.doubleValue else { return }
        // but use the full precision from the textField
        setAtomPositionX(node, to: sender.doubleValue, inObject: (self.representedObject as? iRASPAObject)?.object)
      }
      else
      {
        // reset value if the input is not correct
        sender.doubleValue = atom.position.x
      }
    }
  }
  
  
  func setAtomPositionY(_ atomTreeNode: SKAtomTreeNode, to newValue: Double, inObject targetObject: Object? = nil, restoredBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>]? = nil, restoredBondSelection: IndexSet? = nil)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let object: Object = targetObject ?? (self.representedObject as? iRASPAObject)?.object,
       let atomViewer: AtomEditor = object as? AtomEditor
    {
      let atom = atomTreeNode.representedObject
      let oldPosition: Double = atom.position.y
      let savedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>]? = (object as? BondEditor)?.bondSetController.arrangedObjects
      let savedBondSelection: IndexSet? = (object as? BondEditor)?.bondSetController.selectedObjects
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomPositionY(atomTreeNode, to: oldPosition, inObject: object, restoredBonds: savedBonds, restoredBondSelection: savedBondSelection)})
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Atom Y-Position", comment: ""))
      }
      atom.position.y = newValue
      
      atomViewer.expandSymmetry(asymmetricAtom: atom)
      atomViewer.recomputeSelectionBodyFixedBasis(index: -1)
      
      // reload item in the outlineView
      if self.isDisplayingObject(object),
         let row: Int = self.atomOutlineView?.row(forItem: atomTreeNode), row >= 0,
         let column: Int = self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomPositionYColumn")), column >= 0
      {
        self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
      }
      
      object.reComputeBoundingBox()
      project.renderCamera?.boundingBox = project.renderBoundingBox
      if let structure: Structure = object as? Structure
      {
        structure.invalidatePolyhedraCache()
        structure.rebuildBackbone()
      }
      
      if let bondViewer: BondEditor = object as? BondEditor
      {
        if let restoredBonds = restoredBonds
        {
          bondViewer.bondSetController.arrangedObjects = restoredBonds
          bondViewer.bondSetController.selectedObjects = (restoredBondSelection ?? []).filteredIndexSet { $0 >= 0 && $0 < restoredBonds.count }
          bondViewer.bondSetController.tag()
        }
        else
        {
          bondViewer.bondSetController.selectedObjects = []
          bondViewer.reComputeBonds()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [object])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: object)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
      
      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
    }
  }
  
  @IBAction func changedPositionY(_ sender: NSTextField)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let superView = sender.superview,
       let row: Int = self.atomOutlineView?.row(for: superView), row >= 0,
       let node: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
    {
      let atom = node.representedObject
      // make sure we can convert it to a number
      if let _: NSNumber = fullPrecisionNumberFormatter.number(from: sender.stringValue)
      {
        guard atom.position.y != sender.doubleValue else { return }
        // but use the full precision from the textField
        setAtomPositionY(node, to: sender.doubleValue, inObject: (self.representedObject as? iRASPAObject)?.object)
      }
      else
      {
        // reset value if the input is not correct
        sender.doubleValue = atom.position.y
      }
    }
  }
  
  
  func setAtomPositionZ(_ atomTreeNode: SKAtomTreeNode, to newValue: Double, inObject targetObject: Object? = nil, restoredBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>]? = nil, restoredBondSelection: IndexSet? = nil)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let object: Object = targetObject ?? (self.representedObject as? iRASPAObject)?.object,
       let atomViewer: AtomEditor = object as? AtomEditor
    {
      let atom = atomTreeNode.representedObject
      let oldPosition: Double = atom.position.z
      let savedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>]? = (object as? BondEditor)?.bondSetController.arrangedObjects
      let savedBondSelection: IndexSet? = (object as? BondEditor)?.bondSetController.selectedObjects
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomPositionZ(atomTreeNode, to: oldPosition, inObject: object, restoredBonds: savedBonds, restoredBondSelection: savedBondSelection)})
 
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Atom Z-position", comment: ""))
      }
      atom.position.z = newValue
     
      atomViewer.expandSymmetry(asymmetricAtom: atom)
      atomViewer.recomputeSelectionBodyFixedBasis(index: -1)
      
      // reload item in the outlineView
      if self.isDisplayingObject(object),
         let row: Int = self.atomOutlineView?.row(forItem: atomTreeNode), row >= 0,
         let column: Int = self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomPositionZColumn")), column >= 0
      {
        self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
      }
      
      object.reComputeBoundingBox()
      project.renderCamera?.boundingBox = project.renderBoundingBox
      if let structure: Structure = object as? Structure
      {
        structure.invalidatePolyhedraCache()
        structure.rebuildBackbone()
      }
      
      if let bondViewer: BondEditor = object as? BondEditor
      {
        if let restoredBonds = restoredBonds
        {
          bondViewer.bondSetController.arrangedObjects = restoredBonds
          bondViewer.bondSetController.selectedObjects = (restoredBondSelection ?? []).filteredIndexSet { $0 >= 0 && $0 < restoredBonds.count }
          bondViewer.bondSetController.tag()
        }
        else
        {
          bondViewer.bondSetController.selectedObjects = []
          bondViewer.reComputeBonds()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [object])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [object])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: object)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: self.windowController)
      
      project.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
    }
  }
  
  @IBAction func changedPositionZ(_ sender: NSTextField)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let superView = sender.superview,
       let row: Int = self.atomOutlineView?.row(for: superView), row >= 0,
       let node: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
    {
      let atom = node.representedObject
      // make sure we can convert it to a number
      if let _: NSNumber = fullPrecisionNumberFormatter.number(from: sender.stringValue)
      {
        guard atom.position.z != sender.doubleValue else { return }
        // but use the full precision from the textField
        setAtomPositionZ(node, to: sender.doubleValue, inObject: (self.representedObject as? iRASPAObject)?.object)
      }
      else
      {
        // reset value if the input is not correct
        sender.doubleValue = atom.position.z
      }
    }
  }
  
  
  
  func setAtomCharge(_ atomTreeNode: SKAtomTreeNode, to newValue: Double, inObject targetObject: Object? = nil)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      let object: Object? = targetObject ?? (self.representedObject as? iRASPAObject)?.object
      let atom = atomTreeNode.representedObject
      let oldChargeValue: Double = atom.charge
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setAtomCharge(atomTreeNode, to: oldChargeValue, inObject: object)})
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change Atom Charge", comment: ""))
      }
      atomTreeNode.representedObject.charge = newValue
      
      // reload item in the outlineView
      if let object = object, self.isDisplayingObject(object),
         let row: Int = self.atomOutlineView?.row(forItem: atomTreeNode), row >= 0,
         let column: Int = self.atomOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "atomChargeColumn")), column >= 0
      {
        self.atomOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.proxyProject?.representedObject.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      
      self.updateNetChargeTextField()
    }
  }
  
  @IBAction func changedCharge(_ sender: NSTextField)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
       let superView = sender.superview,
       let row: Int = self.atomOutlineView?.row(for: superView), row >= 0,
       let node: SKAtomTreeNode = self.atomOutlineView?.item(atRow: row) as? SKAtomTreeNode
    {
      if let _: NSNumber = fullPrecisionNumberFormatter.number(from: sender.stringValue)
      {
        guard node.representedObject.charge != sender.doubleValue else { return }
        setAtomCharge(node, to: sender.doubleValue, inObject: (self.representedObject as? iRASPAObject)?.object)
      }
      else
      {
        sender.doubleValue = node.representedObject.charge
      }
    }
  }
}

/// Opens the color panel directly and applies every picked color to the atoms it was opened for.
/// The panel is bound through a private (invisible) color well, so activating any other color well takes the panel over,
/// and the session ends as soon as the panel closes or the targeted atoms are no longer the current ones:
/// the panel never edits atoms behind the user's back.
final class AtomColorPicker: NSObject
{
  private static var current: AtomColorPicker? = nil
  
  private let colorWell: NSColorWell = NSColorWell(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
  private let isStillValid: () -> Bool
  private let apply: (_ color: NSColor, _ isFirstChange: Bool) -> Void
  private var isFirstChange: Bool = true
  
  /// - parameter isStillValid: whether the atoms the panel was opened for are still the atoms to color
  /// - parameter apply: sets the color; 'isFirstChange' is true for the first color of the session (the one to register undo for)
  static func run(in view: NSView, initialColor: NSColor, isStillValid: @escaping () -> Bool, apply: @escaping (_ color: NSColor, _ isFirstChange: Bool) -> Void)
  {
    current?.end()
    let picker: AtomColorPicker = AtomColorPicker(isStillValid: isStillValid, apply: apply)
    current = picker
    picker.begin(in: view, initialColor: initialColor)
  }
  
  private init(isStillValid: @escaping () -> Bool, apply: @escaping (_ color: NSColor, _ isFirstChange: Bool) -> Void)
  {
    self.isStillValid = isStillValid
    self.apply = apply
    super.init()
  }
  
  private func begin(in view: NSView, initialColor: NSColor)
  {
    colorWell.isHidden = true
    colorWell.color = initialColor
    colorWell.target = self
    colorWell.action = #selector(colorChanged(_:))
    view.addSubview(colorWell)
    
    NotificationCenter.default.addObserver(self, selector: #selector(colorPanelWillClose(_:)), name: NSWindow.willCloseNotification, object: NSColorPanel.shared)
    NotificationCenter.default.addObserver(self, selector: #selector(undoOrRedoDidChange(_:)), name: .NSUndoManagerDidUndoChange, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(undoOrRedoDidChange(_:)), name: .NSUndoManagerDidRedoChange, object: nil)
    
    colorWell.activate(true)
    NSColorPanel.shared.color = initialColor
    NSColorPanel.shared.orderFront(nil)
  }
  
  private func end()
  {
    NotificationCenter.default.removeObserver(self)
    colorWell.target = nil
    colorWell.action = nil
    colorWell.deactivate()
    colorWell.removeFromSuperview()
    if AtomColorPicker.current === self
    {
      AtomColorPicker.current = nil
    }
  }
  
  @objc private func colorChanged(_ sender: NSColorWell)
  {
    // taken over by another color well, or the selection changed since the panel was opened
    guard sender.isActive, isStillValid() else
    {
      end()
      return
    }
    
    apply(sender.color, isFirstChange)
    isFirstChange = false
  }

  @objc private func undoOrRedoDidChange(_ notification: Notification)
  {
    isFirstChange = true
  }
  
  @objc private func colorPanelWillClose(_ notification: Notification)
  {
    end()
  }
}

/// Dot in front of the atom name showing the color the atom is drawn with; a ring marks a user-set color
final class AtomColorDot: NSButton
{
  private static let dotIdentifier: NSUserInterfaceItemIdentifier = NSUserInterfaceItemIdentifier(rawValue: "atomColorDot")
  private static let size: CGFloat = 12.0
  
  var color: NSColor = NSColor.black {didSet {self.needsDisplay = true}}
  var isOverridden: Bool = false {didSet {self.needsDisplay = true}}
  
  // adds the dot in front of the text field of a reusable cell (once), and returns it
  static func installed(in cellView: NSTableCellView) -> AtomColorDot
  {
    if let colorDot: AtomColorDot = cellView.subviews.first(where: {$0.identifier == dotIdentifier}) as? AtomColorDot
    {
      return colorDot
    }
    
    let colorDot: AtomColorDot = AtomColorDot(frame: NSRect(x: 0, y: 0, width: size, height: size))
    colorDot.identifier = dotIdentifier
    colorDot.translatesAutoresizingMaskIntoConstraints = false
    cellView.addSubview(colorDot)
    
    var constraints: [NSLayoutConstraint] = [
      colorDot.leadingAnchor.constraint(equalTo: cellView.leadingAnchor, constant: 1.0),
      colorDot.centerYAnchor.constraint(equalTo: cellView.centerYAnchor),
      colorDot.widthAnchor.constraint(equalToConstant: size),
      colorDot.heightAnchor.constraint(equalToConstant: size)]
    if let textField: NSTextField = cellView.textField
    {
      NSLayoutConstraint.deactivate(cellView.constraints.filter{
        ($0.firstItem === textField && $0.firstAttribute == .leading) || ($0.secondItem === textField && $0.secondAttribute == .leading)})
      constraints.append(textField.leadingAnchor.constraint(equalTo: colorDot.trailingAnchor, constant: 3.0))
    }
    NSLayoutConstraint.activate(constraints)
    return colorDot
  }
  
  override init(frame frameRect: NSRect)
  {
    super.init(frame: frameRect)
    self.isBordered = false
    self.title = ""
    self.setButtonType(.momentaryChange)
  }
  
  required init?(coder: NSCoder)
  {
    fatalError("init(coder:) has not been implemented")
  }
  
  override var intrinsicContentSize: NSSize
  {
    return NSSize(width: AtomColorDot.size, height: AtomColorDot.size)
  }
  
  override func draw(_ dirtyRect: NSRect)
  {
    let bounds: NSRect = self.bounds
    
    if self.isOverridden
    {
      // ring around a smaller dot
      let ring: NSBezierPath = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.75, dy: 0.75))
      ring.lineWidth = 1.5
      NSColor.labelColor.setStroke()
      ring.stroke()
      
      let dot: NSBezierPath = NSBezierPath(ovalIn: bounds.insetBy(dx: 3.0, dy: 3.0))
      self.color.setFill()
      dot.fill()
    }
    else
    {
      let dot: NSBezierPath = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5))
      self.color.setFill()
      dot.fill()
      // thin outline keeps white and very light atom colors visible
      dot.lineWidth = 0.5
      NSColor.tertiaryLabelColor.setStroke()
      dot.stroke()
    }
  }
}
