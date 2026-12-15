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
  private var groupStyleScaleSubmenu: NSMenu?
  private var groupExcludeSurfaceMenuItem: NSMenuItem?
  private var groupTogglePolyhedraMenuItem: NSMenuItem?
  private var groupWorkflowMenuItem: NSMenuItem?
  private var groupWorkflowSubmenu: NSMenu?
  private var focusCameraMenuItem: NSMenuItem?
  private var soloGroupMenuItem: NSMenuItem?
  private var showAllAtomsMenuItem: NSMenuItem?
  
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
    self.setupGroupWorkflowMenuIfNeeded()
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
          let groupLeaves: [SKAtomTreeNode] = node.flattenedLeafNodes()
          if !groupLeaves.isEmpty
          {
            let firstOverride: NSColor? = groupLeaves.first(where: { $0.representedObject.colorOverride != nil })?.representedObject.colorOverride
            let isGroupColorOverridden: Bool = firstOverride != nil
            let dotColor: NSColor = firstOverride ?? groupLeaves[0].representedObject.color
            let dotToolTip: String = isGroupColorOverridden
              ? NSLocalizedString("Click to change group atom color (custom color active)", comment: "")
              : NSLocalizedString("Click to change group atom color", comment: "")
            (localview as? AtomGroupStackView)?.configureColorDot(color: dotColor,
                                                                  isOverridden: isGroupColorOverridden,
                                                                  isEnabled: proxyProject.isEnabled,
                                                                  target: self,
                                                                  action: #selector(groupColorDotClicked(_:)),
                                                                  toolTip: dotToolTip)
          }
          else
          {
            (localview as? AtomGroupStackView)?.configureColorDot(color: nil,
                                                                  isOverridden: false,
                                                                  isEnabled: false,
                                                                  target: nil,
                                                                  action: nil,
                                                                  toolTip: nil)
          }
          let summary: SKAtomGroupSummary = node.computeGroupSummary()
          let summaryToolTip: String = summary.detailedToolTip(styleOverride: node.styleOverride,
                                                               styleScaleFactor: node.styleScaleFactor,
                                                               excludeFromSurface: node.excludeFromSurface)
          (localview as? AtomGroupStackView)?.configureSummary(text: summary.compactBadgeText, toolTip: summaryToolTip)
          var badgeParts: [String] = []
          var badgeTipParts: [String] = []
          if node.styleOverride != .inherit
          {
            badgeParts.append(node.styleOverride.shortBadge)
            badgeTipParts.append(String(format: NSLocalizedString("Style override: %@", comment: ""), node.styleOverride.displayName))
          }
          if abs(node.styleScaleFactor - 1.0) > 1.0e-6
          {
            let scaleText: String = Self.formatGroupScale(node.styleScaleFactor)
            badgeParts.append(scaleText)
            badgeTipParts.append(String(format: NSLocalizedString("Scale: %@", comment: ""), scaleText))
          }
          if node.excludeFromSurface
          {
            badgeParts.append(NSLocalizedString("No Surf", comment: ""))
            badgeTipParts.append(NSLocalizedString("Excluded from adsorption/VDW surface", comment: ""))
          }
          let badgeText: String? = badgeParts.isEmpty ? nil : badgeParts.joined(separator: " · ")
          let badgeToolTip: String? = badgeTipParts.isEmpty ? nil : badgeTipParts.joined(separator: " — ")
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
          let effectiveOverride: (style: SKAtomGroupStyleOverride, scale: Double) = node.effectiveStyleOverride
          if effectiveOverride.style != .inherit
          {
            let suffix: String = node.styleOverride != .inherit
              ? String(format: NSLocalizedString("Style override: %@", comment: ""), effectiveOverride.style.displayName)
              : String(format: NSLocalizedString("Inherited style: %@", comment: ""), effectiveOverride.style.displayName)
            nameToolTip += " — " + suffix
          }
          if abs(effectiveOverride.scale - 1.0) > 1.0e-6
          {
            nameToolTip += " — " + String(format: NSLocalizedString("Scale: %@", comment: ""), Self.formatGroupScale(effectiveOverride.scale))
          }
          if node.isExcludedFromSurface
          {
            nameToolTip += " — " + NSLocalizedString("Excluded from surface", comment: "")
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
    let modifiers: NSEvent.ModifierFlags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    if modifiers.isEmpty,
       let chars: String = event.charactersIgnoringModifiers?.lowercased(),
       chars == "f",
       self.view.window?.firstResponder === self.atomOutlineView
    {
      self.focusCameraOnTargetNodes(self)
      return
    }
    // interpretKeyEvents makes 'deleteBackward' and 'deleteForward' work
    self.interpretKeyEvents([event])
  }
  
  override func performKeyEquivalent(with event: NSEvent) -> Bool
  {
    guard self.view.window?.firstResponder === self.atomOutlineView,
          let chars: String = event.charactersIgnoringModifiers?.lowercased() else
    {
      return super.performKeyEquivalent(with: event)
    }
    let modifiers: NSEvent.ModifierFlags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    if modifiers == [.command] && chars == "g"
    {
      self.groupSelectedNodes(self)
      return true
    }
    if modifiers == [.command, .shift] && chars == "g"
    {
      self.ungroupSelectedNodes(self)
      return true
    }
    if modifiers == [.command] && chars == "d"
    {
      self.duplicateSelectedNodes(self)
      return true
    }
    return super.performKeyEquivalent(with: event)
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
  
  private static func formatGroupScale(_ scale: Double) -> String
  {
    return String(format: "%.3g×", scale)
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
    
    let scaleSubmenu: NSMenu = NSMenu(title: NSLocalizedString("Scale", comment: ""))
    scaleSubmenu.delegate = self
    let scaleOptions: [(title: String, tag: Int)] = [
      ("0.5×", 50),
      ("0.75×", 75),
      (NSLocalizedString("1.0× (Default)", comment: ""), 100),
      ("1.25×", 125),
      ("1.5×", 150),
      ("2.0×", 200)
    ]
    for option in scaleOptions
    {
      let scaleItem: NSMenuItem = NSMenuItem(title: option.title,
                                             action: #selector(setGroupStyleScale(_:)),
                                             keyEquivalent: "")
      scaleItem.target = self
      scaleItem.tag = option.tag
      scaleSubmenu.addItem(scaleItem)
    }
    let scaleParentItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Scale", comment: ""), action: nil, keyEquivalent: "")
    scaleParentItem.submenu = scaleSubmenu
    submenu.addItem(scaleParentItem)
    
    submenu.addItem(NSMenuItem.separator())
    
    let excludeSurfaceItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Exclude from Adsorption / VDW Surface", comment: ""),
                                                    action: #selector(toggleExcludeGroupFromSurface(_:)),
                                                    keyEquivalent: "")
    excludeSurfaceItem.target = self
    submenu.addItem(excludeSurfaceItem)
    
    let togglePolyhedraItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Toggle Polyhedra for Group", comment: ""),
                                                     action: #selector(togglePolyhedraForTargetGroup(_:)),
                                                     keyEquivalent: "")
    togglePolyhedraItem.target = self
    submenu.addItem(togglePolyhedraItem)
    
    submenu.addItem(NSMenuItem.separator())
    let presetGuestsItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Preset: Highlight Guests (VDW · Wireframe Host)", comment: ""),
                                                  action: #selector(applyBuildingBlockStyleHighlightGuests(_:)),
                                                  keyEquivalent: "")
    presetGuestsItem.target = self
    submenu.addItem(presetGuestsItem)
    
    let presetNodesItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Preset: Highlight Nodes / Units (B&S · Licorice · VDW Guests)", comment: ""),
                                                 action: #selector(applyBuildingBlockStyleHighlightNodes(_:)),
                                                 keyEquivalent: "")
    presetNodesItem.target = self
    submenu.addItem(presetNodesItem)
    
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
    self.groupStyleScaleSubmenu = scaleSubmenu
    self.groupExcludeSurfaceMenuItem = excludeSurfaceItem
    self.groupTogglePolyhedraMenuItem = togglePolyhedraItem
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
          menu == contextMenu || menu == self.groupStyleSubmenu || menu == self.groupStyleScaleSubmenu,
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
    
    if let scaleSubmenu: NSMenu = self.groupStyleScaleSubmenu
    {
      let scaleTags: Set<Int> = Set(targets.map { Int(($0.styleScaleFactor * 100.0).rounded()) })
      for item in scaleSubmenu.items where item.action == #selector(setGroupStyleScale(_:))
      {
        if targets.isEmpty
        {
          item.state = .off
        }
        else if scaleTags.count == 1 && scaleTags.contains(item.tag)
        {
          item.state = .on
        }
        else if scaleTags.contains(item.tag)
        {
          item.state = .mixed
        }
        else
        {
          item.state = .off
        }
      }
    }
    
    if let excludeItem: NSMenuItem = self.groupExcludeSurfaceMenuItem
    {
      let excludedFlags: Set<Bool> = Set(targets.map { $0.excludeFromSurface })
      if targets.isEmpty
      {
        excludeItem.state = .off
      }
      else if excludedFlags == [true]
      {
        excludeItem.state = .on
      }
      else if excludedFlags.contains(true)
      {
        excludeItem.state = .mixed
      }
      else
      {
        excludeItem.state = .off
      }
    }
  }
  
  @objc func setGroupStyleScale(_ sender: NSMenuItem)
  {
    guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return }
    let scale: Double = max(0.1, Double(sender.tag) / 100.0)
    let targets: [SKAtomTreeNode] = self.contextMenuTargetStyleNodes()
    guard !targets.isEmpty else { return }
    
    var styleChanges: [(node: SKAtomTreeNode, style: SKAtomGroupStyleOverride, scale: Double)] = []
    for node in targets
    {
      if abs(node.styleScaleFactor - scale) > 1.0e-6
      {
        styleChanges.append((node: node, style: node.styleOverride, scale: scale))
      }
    }
    guard !styleChanges.isEmpty else { return }
    
    let actionName: String = abs(scale - 1.0) < 1.0e-6
      ? NSLocalizedString("Reset Group Scale", comment: "")
      : String(format: NSLocalizedString("Set Group Scale to %@", comment: ""), Self.formatGroupScale(scale))
    self.applyGroupStyleChanges(styleChanges, visibilityChanges: [], in: structure, actionName: actionName)
  }
  
  @objc func toggleExcludeGroupFromSurface(_ sender: NSMenuItem)
  {
    guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return }
    let targets: [SKAtomTreeNode] = self.contextMenuTargetStyleNodes()
    guard !targets.isEmpty else { return }
    
    let allExcluded: Bool = targets.allSatisfy { $0.excludeFromSurface }
    let newExclude: Bool = !allExcluded
    let changes: [(node: SKAtomTreeNode, exclude: Bool)] = targets.compactMap { node in
      node.excludeFromSurface != newExclude ? (node: node, exclude: newExclude) : nil
    }
    guard !changes.isEmpty else { return }
    
    let actionName: String = newExclude
      ? NSLocalizedString("Exclude Group from Surface", comment: "")
      : NSLocalizedString("Include Group in Surface", comment: "")
    self.applySurfaceExclusionChanges(changes, in: structure, actionName: actionName)
  }
  
  func applySurfaceExclusionChanges(_ changes: [(node: SKAtomTreeNode, exclude: Bool)],
                                    in structure: Structure,
                                    actionName: String)
  {
    guard !changes.isEmpty,
          let document: iRASPADocument = self.windowController?.currentDocument,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else { return }
    
    let reverseChanges: [(node: SKAtomTreeNode, exclude: Bool)] = changes.map {
      (node: $0.node, exclude: $0.node.excludeFromSurface)
    }
    project.undoManager.registerUndo(withTarget: self, handler: {
      $0.applySurfaceExclusionChanges(reverseChanges, in: structure, actionName: actionName)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }
    
    for change in changes
    {
      change.node.excludeFromSurface = change.exclude
    }
    
    self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
    self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    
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
  
  private func resolvePolyhedraForGroup(in structure: Structure,
                                        targetAtomIndices: Set<Int>) -> (matchedTypeIndices: [Int], rebuilt: Bool)?
  {
    guard !targetAtomIndices.isEmpty,
          let coordinates: SKBuildingBlockAssigner.Coordinates = structure.buildingBlockCoordinates else { return nil }
    
    let leafNodes: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    let asymmetricAtoms: [SKAsymmetricAtom] = leafNodes.map { $0.representedObject }
    guard !asymmetricAtoms.isEmpty else { return nil }
    let bonds: [SKBondNode] = structure.bondSetController.bonds.isEmpty ? structure.computeBonds() : structure.bondSetController.bonds
    
    let wantsZeoliteTiles: Bool = SKBuildingBlockAssigner.schemes(for: structure.chemicalMaterialType).contains(.secondaryBuildingUnits)
    let wantsZIFTiles: Bool = structure.chemicalMaterialType == .zif
    if wantsZeoliteTiles || wantsZIFTiles
    {
      let net: SKNaturalTilingAssigner.ExtractedNet? = wantsZeoliteTiles
        ? SKNaturalTilingAssigner.extractNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
        : SKNaturalTilingAssigner.extractZIFNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
      if let net: SKNaturalTilingAssigner.ExtractedNet = net,
         let mapped: SKNaturalTilingAssigner.MappedTiling = SKNaturalTilingAssigner.compute(extractedNet: net),
         mapped.tiling.isSpaceFilling
      {
        var rebuilt: Bool = false
        if structure.polyhedraDrawRanges.count != mapped.tiling.tileTypes.count || !structure.polyhedraMatchesCurrentCellTransform
        {
          structure.setNaturalTilingPolyhedra(mapped,
                                              colors: structure.polyhedraSavedColors,
                                              visibleTypeIndices: structure.polyhedraSavedVisibleIndices)
          rebuilt = true
        }
        let matched: [Int] = mapped.tileTypeAsymmetricAtomIndices.enumerated().compactMap { (idx, indices) in
          !targetAtomIndices.isDisjoint(with: indices) ? idx : nil
        }
        if !matched.isEmpty
        {
          return (matched, rebuilt)
        }
      }
    }
    
    let wantsPerovskite: Bool = structure.chemicalMaterialType == .perovskite
    let mappedCoord: SKCoordinationPolyhedraAssigner.MappedPolyhedra? = wantsPerovskite
      ? (SKCoordinationPolyhedraAssigner.computePerovskiteOctahedra(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
         ?? SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates))
      : (SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
         ?? SKCoordinationPolyhedraAssigner.computePerovskiteOctahedra(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates))
    
    if let mappedCoord: SKCoordinationPolyhedraAssigner.MappedPolyhedra = mappedCoord
    {
      var rebuilt: Bool = false
      if structure.polyhedraDrawRanges.count != mappedCoord.polyhedronTypes.count || !structure.polyhedraMatchesCurrentCellTransform
      {
        structure.setCoordinationPolyhedra(mappedCoord,
                                           colors: structure.polyhedraSavedColors,
                                           visibleTypeIndices: structure.polyhedraSavedVisibleIndices)
        rebuilt = true
      }
      let matched: [Int] = mappedCoord.polyhedronTypes.enumerated().compactMap { (idx, polyType) in
        !targetAtomIndices.isDisjoint(with: polyType.asymmetricAtomIndices) ? idx : nil
      }
      if !matched.isEmpty
      {
        return (matched, rebuilt)
      }
    }
    
    return nil
  }
  
  @objc func togglePolyhedraForTargetGroup(_ sender: NSMenuItem)
  {
    guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return }
    let targets: [SKAtomTreeNode] = self.contextMenuTargetStyleNodes()
    guard !targets.isEmpty else { return }
    
    let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    var indexByAtomID: [ObjectIdentifier: Int] = [:]
    indexByAtomID.reserveCapacity(allLeaves.count)
    for (idx, leaf) in allLeaves.enumerated()
    {
      indexByAtomID[ObjectIdentifier(leaf.representedObject)] = idx
    }
    
    var targetAtomIndices: Set<Int> = []
    for node in targets
    {
      let leaves: [SKAtomTreeNode] = node.isGroup ? node.flattenedLeafNodes() : [node]
      for leaf in leaves
      {
        if let idx: Int = indexByAtomID[ObjectIdentifier(leaf.representedObject)]
        {
          targetAtomIndices.insert(idx)
        }
      }
    }
    guard !targetAtomIndices.isEmpty,
          let resolved = self.resolvePolyhedraForGroup(in: structure, targetAtomIndices: targetAtomIndices),
          !structure.polyhedraDrawRanges.isEmpty else
    {
      NSSound.beep()
      return
    }
    
    let matchedSet: Set<Int> = Set(resolved.matchedTypeIndices.filter { $0 >= 0 && $0 < structure.polyhedraDrawRanges.count })
    guard !matchedSet.isEmpty else { return }
    
    let allMatchedVisible: Bool = structure.drawPolyhedra && matchedSet.allSatisfy { structure.polyhedraDrawRanges[$0].isVisible }
    var newVisible: [Bool] = structure.polyhedraDrawRanges.map { $0.isVisible }
    let newDraw: Bool
    if allMatchedVisible
    {
      for idx in matchedSet
      {
        newVisible[idx] = false
      }
      newDraw = newVisible.contains(true)
    }
    else if !structure.drawPolyhedra
    {
      newVisible = structure.polyhedraDrawRanges.indices.map { matchedSet.contains($0) }
      newDraw = true
    }
    else
    {
      for idx in matchedSet
      {
        newVisible[idx] = true
      }
      newDraw = true
    }
    
    let actionName: String = allMatchedVisible
      ? NSLocalizedString("Hide Group Polyhedra", comment: "")
      : NSLocalizedString("Show Group Polyhedra", comment: "")
    self.applyGroupPolyhedraVisibility(in: structure,
                                       drawPolyhedra: newDraw,
                                       visibleFlags: newVisible,
                                       actionName: actionName,
                                       reloadGeometry: resolved.rebuilt)
  }
  
  func applyGroupPolyhedraVisibility(in structure: Structure,
                                     drawPolyhedra: Bool,
                                     visibleFlags: [Bool],
                                     actionName: String,
                                     reloadGeometry: Bool = false)
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else { return }
    
    let oldDraw: Bool = structure.drawPolyhedra
    let oldFlags: [Bool] = structure.polyhedraDrawRanges.map { $0.isVisible }
    
    project.undoManager.registerUndo(withTarget: self, handler: {
      $0.applyGroupPolyhedraVisibility(in: structure,
                                       drawPolyhedra: oldDraw,
                                       visibleFlags: oldFlags,
                                       actionName: actionName,
                                       reloadGeometry: false)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }
    
    structure.drawPolyhedra = drawPolyhedra
    for idx in structure.polyhedraDrawRanges.indices where idx < visibleFlags.count
    {
      structure.polyhedraDrawRanges[idx].isVisible = visibleFlags[idx]
    }
    structure.polyhedraSavedVisibleIndices = Set(structure.polyhedraDrawRanges.indices.filter { structure.polyhedraDrawRanges[$0].isVisible })
    
    if reloadGeometry
    {
      self.windowController?.detailTabViewController?.renderViewController?.reloadPolyhedraData()
    }
    else
    {
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
    }
    self.windowController?.detailTabViewController?.renderViewController?.reloadSequenceStripNow()
    
    project.isEdited = true
    document.recordProjectChange(undoManager: project.undoManager)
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
  
  // MARK: - Group Organization, Auto-Group, Duplicate & Viewport Workflow
  // =====================================================================
  
  private struct AtomTreeHierarchySnapshot
  {
    let rootNodes: [SKAtomTreeNode]
    let childEntries: [(node: SKAtomTreeNode, children: [SKAtomTreeNode], styleOverride: SKAtomGroupStyleOverride, styleScaleFactor: Double, excludeFromSurface: Bool)]
    let selectedNodes: Set<SKAtomTreeNode>
    let selectedNode: SKAtomTreeNode?
  }
  
  private func captureHierarchySnapshot(for structure: Structure) -> AtomTreeHierarchySnapshot
  {
    var entries: [(node: SKAtomTreeNode, children: [SKAtomTreeNode], styleOverride: SKAtomGroupStyleOverride, styleScaleFactor: Double, excludeFromSurface: Bool)] = []
    func visit(_ nodes: [SKAtomTreeNode])
    {
      for node in nodes
      {
        entries.append((node: node, children: node.childNodes, styleOverride: node.styleOverride, styleScaleFactor: node.styleScaleFactor, excludeFromSurface: node.excludeFromSurface))
        if !node.childNodes.isEmpty
        {
          visit(node.childNodes)
        }
      }
    }
    let roots: [SKAtomTreeNode] = structure.atomTreeController.rootNodes
    visit(roots)
    return AtomTreeHierarchySnapshot(rootNodes: roots,
                                     childEntries: entries,
                                     selectedNodes: structure.atomTreeController.selectedTreeNodes,
                                     selectedNode: structure.atomTreeController.selectedTreeNode)
  }
  
  private func applyHierarchySnapshot(_ snapshot: AtomTreeHierarchySnapshot, in structure: Structure, actionName: String, expandNodes: [SKAtomTreeNode] = [])
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else { return }
    
    let reverseSnapshot: AtomTreeHierarchySnapshot = self.captureHierarchySnapshot(for: structure)
    project.undoManager.registerUndo(withTarget: self, handler: {
      $0.applyHierarchySnapshot(reverseSnapshot, in: structure, actionName: actionName)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }
    
    for entry in snapshot.childEntries
    {
      entry.node.childNodes = entry.children
      entry.node.styleOverride = entry.styleOverride
      entry.node.styleScaleFactor = entry.styleScaleFactor
      entry.node.excludeFromSurface = entry.excludeFromSurface
      for child in entry.children
      {
        child.parentNode = entry.node
      }
    }
    structure.atomTreeController.rootNodes = snapshot.rootNodes
    structure.atomTreeController.selectedTreeNodes = snapshot.selectedNodes
    structure.atomTreeController.selectedTreeNode = snapshot.selectedNode
    structure.atomTreeController.tag()
    structure.atomTreeController.updateFilteredNodes()
    
    self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
    self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    self.windowController?.detailTabViewController?.renderViewController?.reloadVisibility()
    self.windowController?.detailTabViewController?.renderViewController?.reloadRenderDataSelectedAtoms()
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
    
    if self.isDisplayingObject(structure)
    {
      let savedObserve: Bool = self.observeNotifications
      self.observeNotifications = false
      self.atomOutlineView?.reloadData()
      for node in expandNodes
      {
        self.atomOutlineView?.expandItem(node)
      }
      self.syncOutlineSelectionFromModel()
      self.observeNotifications = savedObserve
    }
    
    project.isEdited = true
    document.recordProjectChange(undoManager: project.undoManager)
  }
  
  private func makeGroupTreeNode(name: String,
                                 for structure: Structure,
                                 document: iRASPADocument,
                                 groupKind: SKAtomTreeGroupKind = .custom,
                                 isVisible: Bool = true) -> SKAtomTreeNode
  {
    let symbol: String = PredefinedElements.sharedInstance.elementSet[6].chemicalSymbol
    let color: NSColor = document.colorSets[structure.atomColorSchemeIdentifier]?[symbol] ?? NSColor.black
    let drawRadius: Double = structure.drawRadius(elementId: 6)
    let bondDistanceCriteria: Double = document.forceFieldSets[structure.atomForceFieldIdentifier]?[symbol]?.userDefinedRadius ?? 1.0
    let atom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: name,
                                                  elementId: 6,
                                                  uniqueForceFieldName: symbol,
                                                  position: SIMD3<Double>(0, 0, 0),
                                                  charge: 0.0,
                                                  color: color,
                                                  drawRadius: drawRadius,
                                                  bondDistanceCriteria: bondDistanceCriteria,
                                                  occupancy: 1.0)
    atom.displayName = name
    atom.symmetryType = .container
    atom.isVisible = isVisible
    structure.expandSymmetry(asymmetricAtom: atom)
    let node: SKAtomTreeNode = SKAtomTreeNode(name: name, representedObject: atom, isGroup: true, groupKind: groupKind)
    node.matchesFilter = true
    return node
  }
  
  private func setupGroupWorkflowMenuIfNeeded()
  {
    guard let contextMenu: NSMenu = self.atomContextMenu,
          self.groupWorkflowMenuItem == nil else { return }
    
    let submenu: NSMenu = NSMenu(title: NSLocalizedString("Group", comment: ""))
    submenu.delegate = self
    
    let groupItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Group Selection", comment: ""),
                                           action: #selector(groupSelectedNodes(_:)),
                                           keyEquivalent: "g")
    groupItem.keyEquivalentModifierMask = [.command]
    groupItem.target = self
    submenu.addItem(groupItem)
    
    let ungroupItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Ungroup", comment: ""),
                                             action: #selector(ungroupSelectedNodes(_:)),
                                             keyEquivalent: "G")
    ungroupItem.keyEquivalentModifierMask = [.command, .shift]
    ungroupItem.target = self
    submenu.addItem(ungroupItem)
    
    let duplicateItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Duplicate", comment: ""),
                                               action: #selector(duplicateSelectedNodes(_:)),
                                               keyEquivalent: "d")
    duplicateItem.keyEquivalentModifierMask = [.command]
    duplicateItem.target = self
    submenu.addItem(duplicateItem)
    
    submenu.addItem(NSMenuItem.separator())
    
    let selectParentItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Select Parent Group", comment: ""),
                                                  action: #selector(selectParentGroup(_:)),
                                                  keyEquivalent: "")
    selectParentItem.target = self
    submenu.addItem(selectParentItem)
    
    submenu.addItem(NSMenuItem.separator())
    
    let byElementItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Auto-Group by Element", comment: ""),
                                               action: #selector(autoGroupByElement(_:)),
                                               keyEquivalent: "")
    byElementItem.target = self
    submenu.addItem(byElementItem)
    
    let byForceFieldItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Auto-Group by Force-Field Type", comment: ""),
                                                  action: #selector(autoGroupByForceFieldType(_:)),
                                                  keyEquivalent: "")
    byForceFieldItem.target = self
    submenu.addItem(byForceFieldItem)
    
    let byMoleculeItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Auto-Group by Connected Molecule", comment: ""),
                                                action: #selector(autoGroupByMolecule(_:)),
                                                keyEquivalent: "")
    byMoleculeItem.target = self
    submenu.addItem(byMoleculeItem)
    
    let bySolventItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Auto-Group by Solvent / Framework", comment: ""),
                                               action: #selector(autoGroupBySolventFramework(_:)),
                                               keyEquivalent: "")
    bySolventItem.target = self
    submenu.addItem(bySolventItem)
    
    submenu.addItem(NSMenuItem.separator())
    
    let bbAutoItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Auto-Group by Building Blocks (Auto)", comment: ""),
                                            action: #selector(autoGroupByBuildingBlocksAuto(_:)),
                                            keyEquivalent: "")
    bbAutoItem.target = self
    submenu.addItem(bbAutoItem)
    
    let bbSBUItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Auto-Group by Zeolite SBUs", comment: ""),
                                           action: #selector(autoGroupByZeoliteSBUs(_:)),
                                           keyEquivalent: "")
    bbSBUItem.target = self
    submenu.addItem(bbSBUItem)
    
    let bbCBUItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Auto-Group by Zeolite CBUs", comment: ""),
                                           action: #selector(autoGroupByZeoliteCBUs(_:)),
                                           keyEquivalent: "")
    bbCBUItem.target = self
    submenu.addItem(bbCBUItem)
    
    let bbMOFItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Auto-Group by MOF Metal Nodes & Linkers", comment: ""),
                                           action: #selector(autoGroupByMOFNodesAndLinkers(_:)),
                                           keyEquivalent: "")
    bbMOFItem.target = self
    submenu.addItem(bbMOFItem)
    
    let bbCOFItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Auto-Group by COF Nodes & Linkers", comment: ""),
                                           action: #selector(autoGroupByCOFNodesAndLinkers(_:)),
                                           keyEquivalent: "")
    bbCOFItem.target = self
    submenu.addItem(bbCOFItem)
    
    let groupParentItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Group", comment: ""), action: nil, keyEquivalent: "")
    groupParentItem.submenu = submenu
    
    let focusItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Focus Camera", comment: ""),
                                           action: #selector(focusCameraOnTargetNodes(_:)),
                                           keyEquivalent: "")
    focusItem.target = self
    
    let soloItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Solo (Hide Others)", comment: ""),
                                          action: #selector(soloTargetNodes(_:)),
                                          keyEquivalent: "")
    soloItem.target = self
    
    let showAllItem: NSMenuItem = NSMenuItem(title: NSLocalizedString("Show All Atoms", comment: ""),
                                             action: #selector(showAllAtomsInStructure(_:)),
                                             keyEquivalent: "")
    showAllItem.target = self
    
    // Insert right after the "Style" submenu if present, otherwise at the top.
    let insertionBase: Int
    if let styleItem: NSMenuItem = self.groupStyleMenuItem,
       let styleIndex: Int = contextMenu.items.firstIndex(of: styleItem)
    {
      insertionBase = styleIndex + 1
    }
    else
    {
      insertionBase = 0
    }
    contextMenu.insertItem(groupParentItem, at: insertionBase)
    contextMenu.insertItem(focusItem, at: insertionBase + 1)
    contextMenu.insertItem(soloItem, at: insertionBase + 2)
    contextMenu.insertItem(showAllItem, at: insertionBase + 3)
    
    self.groupWorkflowMenuItem = groupParentItem
    self.groupWorkflowSubmenu = submenu
    self.focusCameraMenuItem = focusItem
    self.soloGroupMenuItem = soloItem
    self.showAllAtomsMenuItem = showAllItem
  }
  
  private func orderedTopLevelTargetNodes(in structure: Structure) -> [SKAtomTreeNode]
  {
    let targets: [SKAtomTreeNode] = self.contextMenuTargetStyleNodes()
    guard !targets.isEmpty else { return [] }
    let targetSet: Set<ObjectIdentifier> = Set(targets.map { ObjectIdentifier($0) })
    var ordered: [SKAtomTreeNode] = []
    func collect(_ nodes: [SKAtomTreeNode])
    {
      for node in nodes
      {
        if targetSet.contains(ObjectIdentifier(node))
        {
          ordered.append(node)
        }
        else if !node.childNodes.isEmpty
        {
          collect(node.childNodes)
        }
      }
    }
    collect(structure.atomTreeController.rootNodes)
    return ordered
  }
  
  @objc func groupSelectedNodes(_ sender: Any?)
  {
    guard let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
          let document: iRASPADocument = self.windowController?.currentDocument,
          let object: Object = (self.representedObject as? iRASPAObject)?.object,
          object is AtomEditor,
          let structure: Structure = object as? Structure else { return }
    
    let targets: [SKAtomTreeNode] = self.orderedTopLevelTargetNodes(in: structure)
    guard !targets.isEmpty else { return }
    
    let firstTarget: SKAtomTreeNode = targets[0]
    let insertionParent: SKAtomTreeNode? = structure.atomTreeController.parentItem(firstTarget)
    let siblingList: [SKAtomTreeNode] = insertionParent?.childNodes ?? structure.atomTreeController.rootNodes
    let insertionIndex: Int = siblingList.firstIndex(where: { $0 === firstTarget }) ?? siblingList.count
    
    // Build a smart default name from the grouped atoms' Hill formula when compact.
    var elementCounts: [Int: Int] = [:]
    var anyVisible: Bool = false
    for node in targets
    {
      let leaves: [SKAtomTreeNode] = node.isGroup ? node.flattenedLeafNodes() : [node]
      for leaf in leaves
      {
        let atom: SKAsymmetricAtom = leaf.representedObject
        if atom.isVisible { anyVisible = true }
        let copies: Int = max(1, atom.copies.reduce(0) { $0 + ($1.type == .copy ? 1 : 0) })
        if atom.elementIdentifier > 0
        {
          elementCounts[atom.elementIdentifier, default: 0] += copies
        }
      }
    }
    let formulas = SKAtomGroupSummary.hillFormula(for: elementCounts)
    let groupName: String = (!formulas.plain.isEmpty && elementCounts.count <= 4 && formulas.plain.count <= 14)
      ? formulas.plain
      : NSLocalizedString("New Group", comment: "")
    
    let newGroup: SKAtomTreeNode = self.makeGroupTreeNode(name: groupName,
                                                          for: structure,
                                                          document: document,
                                                          groupKind: .custom,
                                                          isVisible: anyVisible)
    
    // Compute the target snapshot without mutating live pointers prematurely.
    let targetIds: Set<ObjectIdentifier> = Set(targets.map { ObjectIdentifier($0) })
    var entries: [(node: SKAtomTreeNode, children: [SKAtomTreeNode], styleOverride: SKAtomGroupStyleOverride, styleScaleFactor: Double, excludeFromSurface: Bool)] = []
    
    func buildChildren(of parent: SKAtomTreeNode?, existing: [SKAtomTreeNode]) -> [SKAtomTreeNode]
    {
      var updated: [SKAtomTreeNode] = []
      var insertedNewGroup: Bool = false
      for (idx, child) in existing.enumerated()
      {
        if parent === insertionParent && idx == insertionIndex && !insertedNewGroup
        {
          updated.append(newGroup)
          insertedNewGroup = true
        }
        if targetIds.contains(ObjectIdentifier(child))
        {
          continue
        }
        updated.append(child)
        let nested: [SKAtomTreeNode] = buildChildren(of: child, existing: child.childNodes)
        entries.append((node: child, children: nested, styleOverride: child.styleOverride, styleScaleFactor: child.styleScaleFactor, excludeFromSurface: child.excludeFromSurface))
      }
      if parent === insertionParent && !insertedNewGroup
      {
        updated.append(newGroup)
      }
      return updated
    }
    
    let newRoots: [SKAtomTreeNode] = buildChildren(of: nil, existing: structure.atomTreeController.rootNodes)
    // Preserve each moved target's existing subtree inside `newGroup`.
    func preserveSubtree(_ nodes: [SKAtomTreeNode])
    {
      for node in nodes
      {
        entries.append((node: node, children: node.childNodes, styleOverride: node.styleOverride, styleScaleFactor: node.styleScaleFactor, excludeFromSurface: node.excludeFromSurface))
        if !node.childNodes.isEmpty
        {
          preserveSubtree(node.childNodes)
        }
      }
    }
    preserveSubtree(targets)
    entries.append((node: newGroup, children: targets, styleOverride: .inherit, styleScaleFactor: 1.0, excludeFromSurface: false))
    
    let snapshot: AtomTreeHierarchySnapshot = AtomTreeHierarchySnapshot(rootNodes: newRoots,
                                                                        childEntries: entries,
                                                                        selectedNodes: [newGroup],
                                                                        selectedNode: newGroup)
    self.applyHierarchySnapshot(snapshot,
                                in: structure,
                                actionName: NSLocalizedString("Group Atoms", comment: ""),
                                expandNodes: [newGroup])
  }
  
  @objc func ungroupSelectedNodes(_ sender: Any?)
  {
    guard let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
          let object: Object = (self.representedObject as? iRASPAObject)?.object,
          object is AtomEditor,
          let structure: Structure = object as? Structure else { return }
    
    let targetGroups: [SKAtomTreeNode] = self.orderedTopLevelTargetNodes(in: structure).filter { $0.isGroup }
    guard !targetGroups.isEmpty else { return }
    
    let groupIds: Set<ObjectIdentifier> = Set(targetGroups.map { ObjectIdentifier($0) })
    var entries: [(node: SKAtomTreeNode, children: [SKAtomTreeNode], styleOverride: SKAtomGroupStyleOverride, styleScaleFactor: Double, excludeFromSurface: Bool)] = []
    var promotedSelection: Set<SKAtomTreeNode> = []
    
    func splice(_ nodes: [SKAtomTreeNode]) -> [SKAtomTreeNode]
    {
      var result: [SKAtomTreeNode] = []
      for node in nodes
      {
        if groupIds.contains(ObjectIdentifier(node))
        {
          // Propagate active style, scale, and surface exclusion overrides onto direct children so visual appearance stays intact.
          for child in node.childNodes
          {
            let childStyle: SKAtomGroupStyleOverride = (child.styleOverride == .inherit && node.styleOverride != .inherit)
              ? node.styleOverride
              : child.styleOverride
            let childScale: Double = (abs(child.styleScaleFactor - 1.0) <= 1.0e-6 && abs(node.styleScaleFactor - 1.0) > 1.0e-6)
              ? node.styleScaleFactor
              : child.styleScaleFactor
            let childExclude: Bool = child.excludeFromSurface || node.excludeFromSurface
            let nested: [SKAtomTreeNode] = splice(child.childNodes)
            entries.append((node: child, children: nested, styleOverride: childStyle, styleScaleFactor: childScale, excludeFromSurface: childExclude))
            result.append(child)
            promotedSelection.insert(child)
          }
        }
        else
        {
          let nested: [SKAtomTreeNode] = splice(node.childNodes)
          entries.append((node: node, children: nested, styleOverride: node.styleOverride, styleScaleFactor: node.styleScaleFactor, excludeFromSurface: node.excludeFromSurface))
          result.append(node)
        }
      }
      return result
    }
    
    let newRoots: [SKAtomTreeNode] = splice(structure.atomTreeController.rootNodes)
    let snapshot: AtomTreeHierarchySnapshot = AtomTreeHierarchySnapshot(rootNodes: newRoots,
                                                                        childEntries: entries,
                                                                        selectedNodes: promotedSelection,
                                                                        selectedNode: promotedSelection.first)
    self.applyHierarchySnapshot(snapshot, in: structure, actionName: NSLocalizedString("Ungroup", comment: ""))
  }
  
  private func applyAutoGroups(_ buckets: [(name: String, leaves: [SKAtomTreeNode], subgroups: [(name: String, leaves: [SKAtomTreeNode])])],
                               in structure: Structure,
                               actionName: String)
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument else { return }
    var newRoots: [SKAtomTreeNode] = []
    var entries: [(node: SKAtomTreeNode, children: [SKAtomTreeNode], styleOverride: SKAtomGroupStyleOverride, styleScaleFactor: Double, excludeFromSurface: Bool)] = []
    
    for bucket in buckets
    {
      if !bucket.subgroups.isEmpty
      {
        var childGroups: [SKAtomTreeNode] = []
        var anyParentVisible: Bool = false
        for sub in bucket.subgroups
        {
          let subVisible: Bool = sub.leaves.contains { $0.representedObject.isVisible }
          if subVisible { anyParentVisible = true }
          let subGroup: SKAtomTreeNode = self.makeGroupTreeNode(name: sub.name, for: structure, document: document, groupKind: .custom, isVisible: subVisible)
          for leaf in sub.leaves
          {
            entries.append((node: leaf, children: [], styleOverride: leaf.styleOverride, styleScaleFactor: leaf.styleScaleFactor, excludeFromSurface: leaf.excludeFromSurface))
          }
          entries.append((node: subGroup, children: sub.leaves, styleOverride: .inherit, styleScaleFactor: 1.0, excludeFromSurface: false))
          childGroups.append(subGroup)
        }
        let parentGroup: SKAtomTreeNode = self.makeGroupTreeNode(name: bucket.name, for: structure, document: document, groupKind: .custom, isVisible: anyParentVisible)
        entries.append((node: parentGroup, children: childGroups, styleOverride: .inherit, styleScaleFactor: 1.0, excludeFromSurface: false))
        newRoots.append(parentGroup)
      }
      else if !bucket.leaves.isEmpty
      {
        let groupVisible: Bool = bucket.leaves.contains { $0.representedObject.isVisible }
        let group: SKAtomTreeNode = self.makeGroupTreeNode(name: bucket.name, for: structure, document: document, groupKind: .custom, isVisible: groupVisible)
        for leaf in bucket.leaves
        {
          entries.append((node: leaf, children: [], styleOverride: leaf.styleOverride, styleScaleFactor: leaf.styleScaleFactor, excludeFromSurface: leaf.excludeFromSurface))
        }
        entries.append((node: group, children: bucket.leaves, styleOverride: .inherit, styleScaleFactor: 1.0, excludeFromSurface: false))
        newRoots.append(group)
      }
    }
    
    guard !newRoots.isEmpty else { return }
    let snapshot: AtomTreeHierarchySnapshot = AtomTreeHierarchySnapshot(rootNodes: newRoots,
                                                                        childEntries: entries,
                                                                        selectedNodes: [],
                                                                        selectedNode: nil)
    self.applyHierarchySnapshot(snapshot, in: structure, actionName: actionName)
  }
  
  @objc func autoGroupByElement(_ sender: NSMenuItem)
  {
    guard let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
          let object: Object = (self.representedObject as? iRASPAObject)?.object,
          object is AtomEditor,
          let structure: Structure = object as? Structure else { return }
    
    let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    guard !leaves.isEmpty else { return }
    
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    var grouped: [Int: [SKAtomTreeNode]] = [:]
    for leaf in leaves
    {
      grouped[leaf.representedObject.elementIdentifier, default: []].append(leaf)
    }
    
    let sortedKeys: [Int] = grouped.keys.sorted { lhs, rhs in
      if lhs == 6 { return true }
      if rhs == 6 { return false }
      if lhs == 1 { return true }
      if rhs == 1 { return false }
      return lhs > rhs
    }
    
    let buckets = sortedKeys.compactMap { elementId -> (name: String, leaves: [SKAtomTreeNode], subgroups: [(name: String, leaves: [SKAtomTreeNode])])? in
      guard let nodes: [SKAtomTreeNode] = grouped[elementId], !nodes.isEmpty else { return nil }
      let elementName: String
      if elementId > 0 && elementId < elements.count
      {
        elementName = "\(elements[elementId].chemicalSymbol) (\(elements[elementId].name))"
      }
      else
      {
        elementName = NSLocalizedString("Other", comment: "")
      }
      return (name: elementName, leaves: nodes, subgroups: [])
    }
    
    self.applyAutoGroups(buckets, in: structure, actionName: NSLocalizedString("Auto-Group by Element", comment: ""))
  }
  
  @objc func autoGroupByForceFieldType(_ sender: NSMenuItem)
  {
    guard let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
          let object: Object = (self.representedObject as? iRASPAObject)?.object,
          object is AtomEditor,
          let structure: Structure = object as? Structure else { return }
    
    let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    guard !leaves.isEmpty else { return }
    
    var grouped: [String: [SKAtomTreeNode]] = [:]
    var order: [String] = []
    for leaf in leaves
    {
      let key: String = leaf.representedObject.uniqueForceFieldName.isEmpty
        ? NSLocalizedString("Unassigned", comment: "")
        : leaf.representedObject.uniqueForceFieldName
      if grouped[key] == nil
      {
        order.append(key)
      }
      grouped[key, default: []].append(leaf)
    }
    
    let buckets = order.sorted().compactMap { key -> (name: String, leaves: [SKAtomTreeNode], subgroups: [(name: String, leaves: [SKAtomTreeNode])])? in
      guard let nodes: [SKAtomTreeNode] = grouped[key], !nodes.isEmpty else { return nil }
      return (name: key, leaves: nodes, subgroups: [])
    }
    
    self.applyAutoGroups(buckets, in: structure, actionName: NSLocalizedString("Auto-Group by Force-Field Type", comment: ""))
  }
  
  @objc func autoGroupByMolecule(_ sender: NSMenuItem)
  {
    guard let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
          let object: Object = (self.representedObject as? iRASPAObject)?.object,
          object is AtomEditor,
          let structure: Structure = object as? Structure else { return }
    
    let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    guard !leaves.isEmpty else { return }
    
    var indexByAtom: [ObjectIdentifier: Int] = [:]
    indexByAtom.reserveCapacity(leaves.count)
    for (idx, leaf) in leaves.enumerated()
    {
      indexByAtom[ObjectIdentifier(leaf.representedObject)] = idx
    }
    
    var adjacency: [[Int]] = Array(repeating: [], count: leaves.count)
    for bond in structure.bondSetController.arrangedObjects
    {
      if let i1: Int = indexByAtom[ObjectIdentifier(bond.atom1)],
         let i2: Int = indexByAtom[ObjectIdentifier(bond.atom2)],
         i1 != i2
      {
        adjacency[i1].append(i2)
        adjacency[i2].append(i1)
      }
    }
    
    var visited: [Bool] = Array(repeating: false, count: leaves.count)
    var components: [(formulaPlain: String, formulaSub: String, leaves: [SKAtomTreeNode])] = []
    
    for start in 0..<leaves.count where !visited[start]
    {
      var queue: [Int] = [start]
      visited[start] = true
      var head: Int = 0
      var compIndices: [Int] = []
      while head < queue.count
      {
        let u: Int = queue[head]
        head += 1
        compIndices.append(u)
        for v in adjacency[u] where !visited[v]
        {
          visited[v] = true
          queue.append(v)
        }
      }
      compIndices.sort()
      let compLeaves: [SKAtomTreeNode] = compIndices.map { leaves[$0] }
      var elementCounts: [Int: Int] = [:]
      for leaf in compLeaves
      {
        let atom: SKAsymmetricAtom = leaf.representedObject
        let copies: Int = max(1, atom.copies.reduce(0) { $0 + ($1.type == .copy ? 1 : 0) })
        if atom.elementIdentifier > 0
        {
          elementCounts[atom.elementIdentifier, default: 0] += copies
        }
      }
      let f = SKAtomGroupSummary.hillFormula(for: elementCounts)
      let plain: String = f.plain.isEmpty ? NSLocalizedString("Fragment", comment: "") : f.plain
      let sub: String = f.subscripted.isEmpty ? plain : f.subscripted
      components.append((formulaPlain: plain, formulaSub: sub, leaves: compLeaves))
    }
    
    // Sort largest components first (e.g. main framework / protein before small guest / solvent molecules).
    components.sort { $0.leaves.count > $1.leaves.count }
    
    // Group repeated small molecules (3+ identical formulas) into neat parent folders (e.g. "H₂O (×48)").
    var formulaCounts: [String: Int] = [:]
    for comp in components
    {
      formulaCounts[comp.formulaPlain, default: 0] += 1
    }
    
    var groupedByFormula: [String: [(formulaPlain: String, formulaSub: String, leaves: [SKAtomTreeNode])]] = [:]
    var emittedFormulas: Set<String> = []
    var formulaCounters: [String: Int] = [:]
    var buckets: [(name: String, leaves: [SKAtomTreeNode], subgroups: [(name: String, leaves: [SKAtomTreeNode])])] = []
    
    for comp in components
    {
      if (formulaCounts[comp.formulaPlain] ?? 0) >= 3
      {
        groupedByFormula[comp.formulaPlain, default: []].append(comp)
      }
    }
    
    for comp in components
    {
      let totalOfFormula: Int = formulaCounts[comp.formulaPlain] ?? 1
      if totalOfFormula >= 3
      {
        if emittedFormulas.insert(comp.formulaPlain).inserted,
           let list = groupedByFormula[comp.formulaPlain]
        {
          let subs: [(name: String, leaves: [SKAtomTreeNode])] = list.enumerated().map { (idx, entry) in
            (name: "\(entry.formulaSub) #\(idx + 1)", leaves: entry.leaves)
          }
          buckets.append((name: "\(comp.formulaSub) (×\(list.count))", leaves: [], subgroups: subs))
        }
      }
      else if totalOfFormula == 2
      {
        let nextIndex: Int = (formulaCounters[comp.formulaPlain] ?? 0) + 1
        formulaCounters[comp.formulaPlain] = nextIndex
        buckets.append((name: "\(comp.formulaSub) #\(nextIndex)", leaves: comp.leaves, subgroups: []))
      }
      else
      {
        buckets.append((name: comp.formulaSub, leaves: comp.leaves, subgroups: []))
      }
    }
    
    self.applyAutoGroups(buckets, in: structure, actionName: NSLocalizedString("Auto-Group by Connected Molecule", comment: ""))
  }
  
  @objc func autoGroupBySolventFramework(_ sender: NSMenuItem)
  {
    guard let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
          let object: Object = (self.representedObject as? iRASPAObject)?.object,
          object is AtomEditor,
          let structure: Structure = object as? Structure else { return }
    
    let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    guard !leaves.isEmpty else { return }
    
    let framework: [SKAtomTreeNode] = leaves.filter { !$0.representedObject.solvent }
    let solvent: [SKAtomTreeNode] = leaves.filter { $0.representedObject.solvent }
    
    var buckets: [(name: String, leaves: [SKAtomTreeNode], subgroups: [(name: String, leaves: [SKAtomTreeNode])])] = []
    if !framework.isEmpty
    {
      buckets.append((name: NSLocalizedString("Framework", comment: ""), leaves: framework, subgroups: []))
    }
    if !solvent.isEmpty
    {
      buckets.append((name: NSLocalizedString("Solvent", comment: ""), leaves: solvent, subgroups: []))
    }
    
    self.applyAutoGroups(buckets, in: structure, actionName: NSLocalizedString("Auto-Group by Solvent / Framework", comment: ""))
  }
  
  private func runBuildingBlockAutoGroup(schemes: [SKBuildingBlockAssigner.Scheme]?, actionName: String)
  {
    guard let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
          let object: Object = (self.representedObject as? iRASPAObject)?.object,
          object is AtomEditor,
          let structure: Structure = object as? Structure,
          let coordinates: SKBuildingBlockAssigner.Coordinates = structure.buildingBlockCoordinates else { return }
    
    let oldLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    guard !oldLeaves.isEmpty else { return }
    
    var styleByAtom: [ObjectIdentifier: (style: SKAtomGroupStyleOverride, scale: Double, excludeFromSurface: Bool)] = [:]
    for leaf in oldLeaves where leaf.hasStyleOrScaleOverride || leaf.excludeFromSurface
    {
      styleByAtom[ObjectIdentifier(leaf.representedObject)] = (leaf.styleOverride, leaf.styleScaleFactor, leaf.excludeFromSurface)
    }
    
    let asymmetricAtoms: [SKAsymmetricAtom] = oldLeaves.map { $0.representedObject }
    let bonds: [SKBondNode] = structure.bondSetController.bonds.isEmpty ? structure.computeBonds() : structure.bondSetController.bonds
    
    let builtRoots: [SKAtomTreeNode]?
    if let explicitSchemes: [SKBuildingBlockAssigner.Scheme] = schemes
    {
      builtRoots = SKBuildingBlockAssigner.build(from: asymmetricAtoms,
                                                 bonds: bonds,
                                                 schemes: explicitSchemes,
                                                 materialType: structure.chemicalMaterialType,
                                                 coordinates: coordinates)
    }
    else
    {
      builtRoots = SKBuildingBlockAssigner.build(from: asymmetricAtoms,
                                                 bonds: bonds,
                                                 materialType: structure.chemicalMaterialType,
                                                 coordinates: coordinates)
    }
    
    guard let newRoots: [SKAtomTreeNode] = builtRoots, !newRoots.isEmpty else
    {
      NSSound.beep()
      return
    }
    
    var entries: [(node: SKAtomTreeNode, children: [SKAtomTreeNode], styleOverride: SKAtomGroupStyleOverride, styleScaleFactor: Double, excludeFromSurface: Bool)] = []
    func collect(_ nodes: [SKAtomTreeNode])
    {
      for node in nodes
      {
        let resolvedStyle: SKAtomGroupStyleOverride
        let resolvedScale: Double
        let resolvedExclude: Bool
        if !node.isGroup, let prev = styleByAtom[ObjectIdentifier(node.representedObject)]
        {
          resolvedStyle = prev.style
          resolvedScale = prev.scale
          resolvedExclude = prev.excludeFromSurface
        }
        else
        {
          resolvedStyle = node.styleOverride
          resolvedScale = node.styleScaleFactor
          resolvedExclude = node.excludeFromSurface
        }
        entries.append((node: node, children: node.childNodes, styleOverride: resolvedStyle, styleScaleFactor: resolvedScale, excludeFromSurface: resolvedExclude))
        if !node.childNodes.isEmpty
        {
          collect(node.childNodes)
        }
      }
    }
    collect(newRoots)
    
    let snapshot: AtomTreeHierarchySnapshot = AtomTreeHierarchySnapshot(rootNodes: newRoots,
                                                                        childEntries: entries,
                                                                        selectedNodes: [],
                                                                        selectedNode: nil)
    self.applyHierarchySnapshot(snapshot, in: structure, actionName: actionName)
    SKBuildingBlockAssigner.reorderBonds(of: structure.bondSetController)
    structure.invalidatePolyhedraCache()
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
  }
  
  @objc func autoGroupByBuildingBlocksAuto(_ sender: NSMenuItem)
  {
    self.runBuildingBlockAutoGroup(schemes: nil, actionName: NSLocalizedString("Auto-Group by Building Blocks", comment: ""))
  }
  
  @objc func autoGroupByZeoliteSBUs(_ sender: NSMenuItem)
  {
    self.runBuildingBlockAutoGroup(schemes: [.secondaryBuildingUnits], actionName: NSLocalizedString("Auto-Group by Zeolite SBUs", comment: ""))
  }
  
  @objc func autoGroupByZeoliteCBUs(_ sender: NSMenuItem)
  {
    self.runBuildingBlockAutoGroup(schemes: [.compositeBuildingUnits], actionName: NSLocalizedString("Auto-Group by Zeolite CBUs", comment: ""))
  }
  
  @objc func autoGroupByMOFNodesAndLinkers(_ sender: NSMenuItem)
  {
    self.runBuildingBlockAutoGroup(schemes: [.metalOrganic], actionName: NSLocalizedString("Auto-Group by MOF Metal Nodes & Linkers", comment: ""))
  }
  
  @objc func autoGroupByCOFNodesAndLinkers(_ sender: NSMenuItem)
  {
    self.runBuildingBlockAutoGroup(schemes: [.covalentOrganic], actionName: NSLocalizedString("Auto-Group by COF Nodes & Linkers", comment: ""))
  }
  
  private func buildingBlockRole(for groupNode: SKAtomTreeNode) -> String
  {
    let name: String = groupNode.representedObject.displayName.lowercased()
    if name.hasPrefix("guest") || name.hasPrefix("solvent") || name.hasPrefix("hetatm") || name.hasPrefix("water") { return "guest" }
    if name.hasPrefix("metal") || name.hasPrefix("sbu") || name.hasPrefix("cbu") || name.hasPrefix("node") || name.hasPrefix("b-site") { return "node" }
    if name.hasPrefix("bridging") || name.hasPrefix("linking") { return "bridge" }
    if name.hasPrefix("linker") || name.hasPrefix("coordinated") || name.hasPrefix("organic") { return "linker" }
    return "host"
  }
  
  @objc func applyBuildingBlockStyleHighlightGuests(_ sender: NSMenuItem)
  {
    guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return }
    let rootGroups: [SKAtomTreeNode] = structure.atomTreeController.rootNodes.filter { $0.isGroup }
    guard !rootGroups.isEmpty else { return }
    
    var styleChanges: [(node: SKAtomTreeNode, style: SKAtomGroupStyleOverride, scale: Double)] = []
    for group in rootGroups
    {
      let role: String = self.buildingBlockRole(for: group)
      let targetStyle: SKAtomGroupStyleOverride = (role == "guest") ? .spaceFilling : .wireframe
      if group.styleOverride != targetStyle
      {
        styleChanges.append((node: group, style: targetStyle, scale: group.styleScaleFactor))
      }
      // Clear nested subgroup overrides so the top-level role preset applies uniformly.
      for desc in group.descendantNodes() where desc.styleOverride != .inherit
      {
        styleChanges.append((node: desc, style: .inherit, scale: 1.0))
      }
    }
    self.applyGroupStyleChanges(styleChanges,
                                visibilityChanges: [],
                                in: structure,
                                actionName: NSLocalizedString("Apply Highlight Guests Preset", comment: ""))
  }
  
  @objc func applyBuildingBlockStyleHighlightNodes(_ sender: NSMenuItem)
  {
    guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return }
    let rootGroups: [SKAtomTreeNode] = structure.atomTreeController.rootNodes.filter { $0.isGroup }
    guard !rootGroups.isEmpty else { return }
    
    var styleChanges: [(node: SKAtomTreeNode, style: SKAtomGroupStyleOverride, scale: Double)] = []
    for group in rootGroups
    {
      let role: String = self.buildingBlockRole(for: group)
      let targetStyle: SKAtomGroupStyleOverride
      switch role
      {
      case "guest":  targetStyle = .spaceFilling
      case "node":   targetStyle = .ballAndStick
      case "bridge": targetStyle = .wireframe
      default:       targetStyle = .licorice
      }
      if group.styleOverride != targetStyle
      {
        styleChanges.append((node: group, style: targetStyle, scale: group.styleScaleFactor))
      }
      for desc in group.descendantNodes() where desc.styleOverride != .inherit
      {
        styleChanges.append((node: desc, style: .inherit, scale: 1.0))
      }
    }
    self.applyGroupStyleChanges(styleChanges,
                                visibilityChanges: [],
                                in: structure,
                                actionName: NSLocalizedString("Apply Highlight Nodes / Units Preset", comment: ""))
  }
  
  @objc func duplicateSelectedNodes(_ sender: Any?)
  {
    guard let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
          let object: Object = (self.representedObject as? iRASPAObject)?.object,
          let atomEditor: AtomEditor = object as? AtomEditor,
          let structure: Structure = object as? Structure else { return }
    
    let targets: [SKAtomTreeNode] = self.orderedTopLevelTargetNodes(in: structure)
    guard !targets.isEmpty else { return }
    
    let cartesianOffset: SIMD3<Double> = SIMD3<Double>(1.0, 0.0, 0.0)
    let positionOffset: SIMD3<Double> = structure.isFractional
      ? structure.cell.convertToFractional(cartesianOffset)
      : cartesianOffset
    
    var oldToNewAtom: [ObjectIdentifier: SKAsymmetricAtom] = [:]
    
    func cloneTree(_ node: SKAtomTreeNode, isTopLevel: Bool) -> SKAtomTreeNode
    {
      let clonedAtom: SKAsymmetricAtom = node.representedObject.copy()
      if !node.isGroup
      {
        clonedAtom.position += positionOffset
        oldToNewAtom[ObjectIdentifier(node.representedObject)] = clonedAtom
      }
      else if isTopLevel
      {
        clonedAtom.displayName = node.representedObject.displayName + " " + NSLocalizedString("Copy", comment: "")
      }
      atomEditor.expandSymmetry(asymmetricAtom: clonedAtom)
      let clonedNode: SKAtomTreeNode = SKAtomTreeNode(name: clonedAtom.displayName,
                                                      representedObject: clonedAtom,
                                                      isGroup: node.isGroup,
                                                      groupKind: node.groupKind)
      clonedNode.styleOverride = node.styleOverride
      clonedNode.styleScaleFactor = node.styleScaleFactor
      clonedNode.excludeFromSurface = node.excludeFromSurface
      clonedNode.isEditable = node.isEditable
      clonedNode.matchesFilter = true
      for child in node.childNodes
      {
        let clonedChild: SKAtomTreeNode = cloneTree(child, isTopLevel: false)
        clonedChild.parentNode = clonedNode
        clonedNode.childNodes.append(clonedChild)
      }
      return clonedNode
    }
    
    let duplicatedNodes: [SKAtomTreeNode] = targets.map { cloneTree($0, isTopLevel: true) }
    
    // Clone internal bonds whose both endpoints were duplicated.
    var clonedBonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>] = []
    for bond in structure.bondSetController.arrangedObjects
    {
      guard let newAtom1: SKAsymmetricAtom = oldToNewAtom[ObjectIdentifier(bond.atom1)],
            let newAtom2: SKAsymmetricAtom = oldToNewAtom[ObjectIdentifier(bond.atom2)] else { continue }
      
      var newBond: SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom> = SKAsymmetricBond(newAtom1, newAtom2)
      newBond.bondType = bond.bondType
      newBond.isVisible = bond.isVisible
      
      let oldCopies1: [SKAtomCopy] = bond.atom1.copies
      let oldCopies2: [SKAtomCopy] = bond.atom2.copies
      let newCopies1: [SKAtomCopy] = newAtom1.copies
      let newCopies2: [SKAtomCopy] = newAtom2.copies
      
      if oldCopies1.count == newCopies1.count && oldCopies2.count == newCopies2.count
      {
        for copyBond in bond.copies
        {
          if let i1: Int = oldCopies1.firstIndex(where: { $0 === copyBond.atom1 }),
             let i2: Int = oldCopies2.firstIndex(where: { $0 === copyBond.atom2 })
          {
            newBond.copies.append(SKBondNode(atom1: newCopies1[i1], atom2: newCopies2[i2], boundaryType: copyBond.boundaryType))
          }
          else if let i1: Int = oldCopies1.firstIndex(where: { $0 === copyBond.atom2 }),
                  let i2: Int = oldCopies2.firstIndex(where: { $0 === copyBond.atom1 })
          {
            newBond.copies.append(SKBondNode(atom1: newCopies1[i1], atom2: newCopies2[i2], boundaryType: copyBond.boundaryType))
          }
        }
      }
      if !newBond.copies.isEmpty
      {
        clonedBonds.append(newBond)
      }
    }
    
    let lastTarget: SKAtomTreeNode = targets.last!
    let insertionParent: SKAtomTreeNode? = structure.atomTreeController.parentItem(lastTarget)
    let siblingList: [SKAtomTreeNode] = insertionParent?.childNodes ?? structure.atomTreeController.rootNodes
    let insertionIndex: Int = (siblingList.firstIndex(where: { $0 === lastTarget }) ?? (siblingList.count - 1)) + 1
    
    self.insertDuplicatedNodes(duplicatedNodes,
                               into: insertionParent,
                               at: insertionIndex,
                               bonds: clonedBonds,
                               in: structure,
                               actionName: NSLocalizedString("Duplicate", comment: ""))
  }
  
  private func insertDuplicatedNodes(_ nodes: [SKAtomTreeNode],
                                     into parent: SKAtomTreeNode?,
                                     at index: Int,
                                     bonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>],
                                     in structure: Structure,
                                     actionName: String)
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else { return }
    
    let previousSelection: Set<SKAtomTreeNode> = structure.atomTreeController.selectedTreeNodes
    let previousSelectedNode: SKAtomTreeNode? = structure.atomTreeController.selectedTreeNode
    
    project.undoManager.registerUndo(withTarget: self, handler: {
      $0.removeDuplicatedNodes(nodes,
                               from: parent,
                               at: index,
                               bonds: bonds,
                               restoredSelection: previousSelection,
                               restoredSelectedNode: previousSelectedNode,
                               in: structure,
                               actionName: actionName)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }
    
    let siblingCount: Int = parent?.childNodes.count ?? structure.atomTreeController.rootNodes.count
    let baseIndex: Int = min(max(0, index), siblingCount)
    for (offset, node) in nodes.enumerated()
    {
      structure.atomTreeController.insertNode(node, inItem: parent, atIndex: baseIndex + offset)
    }
    if !bonds.isEmpty
    {
      structure.bondSetController.arrangedObjects.append(contentsOf: bonds)
      structure.bondSetController.tag()
    }
    structure.atomTreeController.selectedTreeNodes = Set(nodes)
    structure.atomTreeController.selectedTreeNode = nodes.first
    structure.atomTreeController.tag()
    structure.atomTreeController.updateFilteredNodes()
    
    structure.reComputeBoundingBox()
    project.renderCamera?.boundingBox = project.renderBoundingBox
    structure.recomputeDensityProperties()
    structure.invalidatePolyhedraCache()
    structure.rebuildBackbone()
    
    self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
    self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
    self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    self.windowController?.detailTabViewController?.renderViewController?.reloadRenderDataSelectedAtoms()
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
    
    if self.isDisplayingObject(structure)
    {
      let savedObserve: Bool = self.observeNotifications
      self.observeNotifications = false
      self.atomOutlineView?.reloadData()
      self.syncOutlineSelectionFromModel()
      self.observeNotifications = savedObserve
      self.updateNetChargeTextField()
    }
    
    project.isEdited = true
    document.recordProjectChange(undoManager: project.undoManager)
  }
  
  private func removeDuplicatedNodes(_ nodes: [SKAtomTreeNode],
                                     from parent: SKAtomTreeNode?,
                                     at index: Int,
                                     bonds: [SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>],
                                     restoredSelection: Set<SKAtomTreeNode>,
                                     restoredSelectedNode: SKAtomTreeNode?,
                                     in structure: Structure,
                                     actionName: String)
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument,
          let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else { return }
    
    project.undoManager.registerUndo(withTarget: self, handler: {
      $0.insertDuplicatedNodes(nodes, into: parent, at: index, bonds: bonds, in: structure, actionName: actionName)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }
    
    var removedAtoms: Set<ObjectIdentifier> = []
    for node in nodes
    {
      for leaf in node.flattenedNodes()
      {
        removedAtoms.insert(ObjectIdentifier(leaf.representedObject))
      }
      structure.atomTreeController.removeNode(node)
    }
    if !removedAtoms.isEmpty
    {
      structure.bondSetController.arrangedObjects.removeAll { bond in
        removedAtoms.contains(ObjectIdentifier(bond.atom1)) || removedAtoms.contains(ObjectIdentifier(bond.atom2))
      }
      structure.bondSetController.selectedObjects = []
      structure.bondSetController.tag()
    }
    structure.atomTreeController.selectedTreeNodes = restoredSelection
    structure.atomTreeController.selectedTreeNode = restoredSelectedNode
    structure.atomTreeController.tag()
    structure.atomTreeController.updateFilteredNodes()
    
    structure.reComputeBoundingBox()
    project.renderCamera?.boundingBox = project.renderBoundingBox
    structure.recomputeDensityProperties()
    structure.invalidatePolyhedraCache()
    structure.rebuildBackbone()
    
    self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [structure])
    self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
    self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    self.windowController?.detailTabViewController?.renderViewController?.reloadRenderDataSelectedAtoms()
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
    
    if self.isDisplayingObject(structure)
    {
      let savedObserve: Bool = self.observeNotifications
      self.observeNotifications = false
      self.atomOutlineView?.reloadData()
      self.syncOutlineSelectionFromModel()
      self.observeNotifications = savedObserve
      self.updateNetChargeTextField()
    }
    
    project.isEdited = true
    document.recordProjectChange(undoManager: project.undoManager)
  }
  
  @objc func soloTargetNodes(_ sender: Any?)
  {
    guard let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
          let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return }
    
    let targets: [SKAtomTreeNode] = self.contextMenuTargetStyleNodes()
    guard !targets.isEmpty else { return }
    
    var visibleAtoms: Set<ObjectIdentifier> = []
    for target in targets
    {
      for node in (target.isGroup ? target.flattenedNodes() : [target])
      {
        visibleAtoms.insert(ObjectIdentifier(node.representedObject))
      }
      var ancestor: SKAtomTreeNode? = target.parentNode
      while let current: SKAtomTreeNode = ancestor
      {
        visibleAtoms.insert(ObjectIdentifier(current.representedObject))
        ancestor = current.parentNode
      }
    }
    
    var changes: [(atom: SKAsymmetricAtom, isVisible: Bool)] = []
    var seen: Set<ObjectIdentifier> = []
    for node in structure.atomTreeController.flattenedNodes()
    {
      let atom: SKAsymmetricAtom = node.representedObject
      let id: ObjectIdentifier = ObjectIdentifier(atom)
      guard seen.insert(id).inserted else { continue }
      let shouldBeVisible: Bool = visibleAtoms.contains(id)
      if atom.isVisible != shouldBeVisible
      {
        changes.append((atom: atom, isVisible: shouldBeVisible))
      }
    }
    
    self.setAtomVisibilities(changes, inStructure: structure, actionName: NSLocalizedString("Solo Group", comment: ""))
  }
  
  @objc func showAllAtomsInStructure(_ sender: Any?)
  {
    guard let proxyProject: ProjectTreeNode = self.proxyProject, proxyProject.isEnabled,
          let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return }
    
    var changes: [(atom: SKAsymmetricAtom, isVisible: Bool)] = []
    var seen: Set<ObjectIdentifier> = []
    for node in structure.atomTreeController.flattenedNodes()
    {
      let atom: SKAsymmetricAtom = node.representedObject
      let id: ObjectIdentifier = ObjectIdentifier(atom)
      guard seen.insert(id).inserted else { continue }
      if !atom.isVisible
      {
        changes.append((atom: atom, isVisible: true))
      }
    }
    
    self.setAtomVisibilities(changes, inStructure: structure, actionName: NSLocalizedString("Show All Atoms", comment: ""))
  }
  
  @objc func focusCameraOnTargetNodes(_ sender: Any?)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
          let camera: RKCamera = project.renderCamera,
          let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return }
    
    let targets: [SKAtomTreeNode] = self.contextMenuTargetStyleNodes()
    guard !targets.isEmpty else { return }
    
    var leafAtoms: [SKAsymmetricAtom] = []
    var seen: Set<ObjectIdentifier> = []
    for target in targets
    {
      let leaves: [SKAtomTreeNode] = target.isGroup ? target.flattenedLeafNodes() : [target]
      for leaf in leaves
      {
        let atom: SKAsymmetricAtom = leaf.representedObject
        if seen.insert(ObjectIdentifier(atom)).inserted
        {
          leafAtoms.append(atom)
        }
      }
    }
    guard !leafAtoms.isEmpty else { return }
    
    let centerOfRotation: SIMD3<Double> = structure.cell.boundingBox.center
    let modelMatrix: double4x4 = double4x4(transformation: double4x4(simd_quatd: structure.orientation),
                                           aroundPoint: centerOfRotation,
                                           withTranslation: structure.origin)
    
    var minPt: SIMD3<Double> = SIMD3<Double>(repeating: Double.greatestFiniteMagnitude)
    var maxPt: SIMD3<Double> = SIMD3<Double>(repeating: -Double.greatestFiniteMagnitude)
    var foundAny: Bool = false
    
    func includePoint(_ localCartesian: SIMD3<Double>, radius: Double)
    {
      let world4: SIMD4<Double> = modelMatrix * SIMD4<Double>(localCartesian.x, localCartesian.y, localCartesian.z, 1.0)
      let p: SIMD3<Double> = SIMD3<Double>(world4.x, world4.y, world4.z)
      let pad: SIMD3<Double> = SIMD3<Double>(repeating: max(0.5, radius))
      minPt = min(minPt, p - pad)
      maxPt = max(maxPt, p + pad)
      foundAny = true
    }
    
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      let minR: SIMD3<Int32> = structure.cell.minimumReplica
      let maxR: SIMD3<Int32> = structure.cell.maximumReplica
      for atom in leafAtoms
      {
        let radius: Double = atom.drawRadius * max(structure.atomScaleFactor, 0.5)
        let copies: [SKAtomCopy] = atom.copies.filter { $0.type == .copy }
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
                let replica: SIMD3<Double> = SIMD3<Double>(Double(k1), Double(k2), Double(k3))
                let cart: SIMD3<Double> = periodic.isFractional
                  ? structure.cell.convertToCartesian(basePos + replica + structure.cell.contentShift)
                  : basePos + structure.cell.unitCell * replica + structure.cell.contentShift
                includePoint(cart, radius: radius)
              }
            }
          }
        }
      }
    }
    else
    {
      for atom in leafAtoms
      {
        let radius: Double = atom.drawRadius * max(structure.atomScaleFactor, 0.5)
        let copies: [SKAtomCopy] = atom.copies.filter { $0.type == .copy }
        if copies.isEmpty
        {
          includePoint(atom.position + structure.cell.contentShift, radius: radius)
        }
        else
        {
          for copy in copies
          {
            includePoint(copy.position + structure.cell.contentShift, radius: radius)
          }
        }
      }
    }
    
    guard foundAny else { return }
    camera.focus(on: SKBoundingBox(minimum: minPt, maximum: maxPt))
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    let notification: Notification = Notification(name: Notification.Name(CameraNotificationStrings.didChangeNotification), object: self.windowController)
    NotificationQueue(notificationCenter: NotificationCenter.default).enqueue(notification, postingStyle: .whenIdle)
  }
  
  @objc func selectParentGroup(_ sender: Any?)
  {
    guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return }
    let targets: [SKAtomTreeNode] = self.contextMenuTargetStyleNodes()
    var parentGroups: Set<SKAtomTreeNode> = []
    for node in targets
    {
      if let parent: SKAtomTreeNode = structure.atomTreeController.parentItem(node), parent.isGroup
      {
        parentGroups.insert(parent)
      }
    }
    guard !parentGroups.isEmpty else { return }
    
    structure.atomTreeController.selectedTreeNodes = parentGroups
    structure.atomTreeController.selectedTreeNode = parentGroups.first
    if self.isDisplayingObject(structure)
    {
      let savedObserve: Bool = self.observeNotifications
      self.observeNotifications = false
      self.syncOutlineSelectionFromModel()
      self.observeNotifications = savedObserve
    }
    self.windowController?.detailTabViewController?.renderViewController?.reloadRenderDataSelectedAtoms()
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    self.windowController?.detailTabViewController?.renderViewController?.syncTransformationPanelToSelection(animated: true)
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

  @objc func groupColorDotClicked(_ sender: AtomColorDot)
  {
    guard let outlineView: AtomOutlineView = self.atomOutlineView,
          let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return }
    let row: Int = outlineView.row(for: sender)
    guard row >= 0,
          let clickedNode: SKAtomTreeNode = outlineView.item(atRow: row) as? SKAtomTreeNode else { return }
    
    let targetNodes: [SKAtomTreeNode]
    if outlineView.isRowSelected(row) && !structure.atomTreeController.selectedTreeNodes.isEmpty
    {
      targetNodes = Array(structure.atomTreeController.selectedTreeNodes)
    }
    else
    {
      targetNodes = [clickedNode]
    }
    
    var seen: Set<ObjectIdentifier> = []
    let asymmetricAtoms: [SKAsymmetricAtom] = targetNodes
      .flatMap { $0.flattenedLeafNodes() }
      .map { $0.representedObject }
      .filter { seen.insert(ObjectIdentifier($0)).inserted }
    guard !asymmetricAtoms.isEmpty else { return }
    
    let initialColor: NSColor = asymmetricAtoms.first(where: { $0.colorOverride != nil })?.colorOverride ?? asymmetricAtoms[0].color
    let targetIDs: Set<ObjectIdentifier> = Set(asymmetricAtoms.map { ObjectIdentifier($0) })
    AtomColorPicker.run(in: self.view, initialColor: initialColor,
      isStillValid: { [weak self, weak structure, weak clickedNode] in
        guard let self = self,
              let structure = structure,
              let clickedNode = clickedNode,
              ((self.representedObject as? iRASPAObject)?.object as? Structure) === structure,
              structure.atomTreeController.contains(clickedNode) else { return false }
        let currentNodes: [SKAtomTreeNode] = structure.atomTreeController.selectedTreeNodes.contains(clickedNode)
          ? Array(structure.atomTreeController.selectedTreeNodes)
          : [clickedNode]
        let currentIDs: Set<ObjectIdentifier> = Set(currentNodes.flatMap { $0.flattenedLeafNodes() }.map { ObjectIdentifier($0.representedObject) })
        return currentIDs == targetIDs
      },
      apply: { [weak self] color, isFirstChange in
        self?.setColorOverrides(Array(repeating: color, count: asymmetricAtoms.count), of: asymmetricAtoms, in: structure, registerUndo: isFirstChange)
      })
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
    if column >= 0
    {
      outlineView.reloadData(forRowIndexes: IndexSet(integersIn: 0..<outlineView.numberOfRows), columnIndexes: IndexSet(integer: column))
    }
    let visibleRows: NSRange = outlineView.rows(in: outlineView.visibleRect)
    if visibleRows.location != NSNotFound && visibleRows.length > 0
    {
      let isEnabled: Bool = self.proxyProject?.isEnabled ?? false
      for row in visibleRows.location..<(visibleRows.location + visibleRows.length)
      {
        guard let node: SKAtomTreeNode = outlineView.item(atRow: row) as? SKAtomTreeNode,
              node.isGroup,
              let groupView: AtomGroupStackView = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? AtomGroupStackView else { continue }
        let leaves: [SKAtomTreeNode] = node.flattenedLeafNodes()
        if !leaves.isEmpty
        {
          let firstOverride: NSColor? = leaves.first(where: { $0.representedObject.colorOverride != nil })?.representedObject.colorOverride
          let isOverridden: Bool = firstOverride != nil
          let dotColor: NSColor = firstOverride ?? leaves[0].representedObject.color
          let dotToolTip: String = isOverridden
            ? NSLocalizedString("Click to change group atom color (custom color active)", comment: "")
            : NSLocalizedString("Click to change group atom color", comment: "")
          groupView.configureColorDot(color: dotColor,
                                      isOverridden: isOverridden,
                                      isEnabled: isEnabled,
                                      target: self,
                                      action: #selector(groupColorDotClicked(_:)),
                                      toolTip: dotToolTip)
        }
        else
        {
          groupView.configureColorDot(color: nil, isOverridden: false, isEnabled: false, target: nil, action: nil, toolTip: nil)
        }
      }
    }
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
    self.setupGroupWorkflowMenuIfNeeded()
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
    if (menuItem.action == #selector(focusCameraOnTargetNodes(_:)))
    {
      return !self.contextMenuTargetStyleNodes().isEmpty
    }
    
    if (menuItem.action == #selector(selectParentGroup(_:)))
    {
      guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return false }
      return self.contextMenuTargetStyleNodes().contains { node in
        if let parent: SKAtomTreeNode = structure.atomTreeController.parentItem(node)
        {
          return parent.isGroup
        }
        return false
      }
    }
    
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
    
    if (menuItem.action == #selector(setGroupStyleOverride(_:)) ||
        menuItem.action == #selector(setGroupStyleScale(_:)) ||
        menuItem.action == #selector(toggleExcludeGroupFromSurface(_:)))
    {
      return !self.contextMenuTargetStyleNodes().isEmpty
    }
    
    if (menuItem.action == #selector(togglePolyhedraForTargetGroup(_:)))
    {
      guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure,
            structure.buildingBlockCoordinates != nil else { return false }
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
    
    if (menuItem.action == #selector(applyBuildingBlockStyleHighlightGuests(_:)) ||
        menuItem.action == #selector(applyBuildingBlockStyleHighlightNodes(_:)))
    {
      if let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure
      {
        return structure.atomTreeController.rootNodes.contains(where: { $0.isGroup })
      }
      return false
    }
    
    if (menuItem.action == #selector(autoGroupByBuildingBlocksAuto(_:)) ||
        menuItem.action == #selector(autoGroupByZeoliteSBUs(_:)) ||
        menuItem.action == #selector(autoGroupByZeoliteCBUs(_:)) ||
        menuItem.action == #selector(autoGroupByMOFNodesAndLinkers(_:)) ||
        menuItem.action == #selector(autoGroupByCOFNodesAndLinkers(_:)))
    {
      guard let object: Object = (self.representedObject as? iRASPAObject)?.object,
            object is AtomEditor,
            let structure: Structure = object as? Structure else { return false }
      return !structure.atomTreeController.flattenedLeafNodes().isEmpty
    }
    
    if (menuItem.action == #selector(groupSelectedNodes(_:)) ||
        menuItem.action == #selector(duplicateSelectedNodes(_:)))
    {
      let isAtomEditor: Bool = (self.representedObject as? iRASPAObject)?.object is AtomEditor
      return isAtomEditor && !self.contextMenuTargetStyleNodes().isEmpty
    }
    
    if (menuItem.action == #selector(ungroupSelectedNodes(_:)))
    {
      let isAtomEditor: Bool = (self.representedObject as? iRASPAObject)?.object is AtomEditor
      return isAtomEditor && self.contextMenuTargetStyleNodes().contains(where: { $0.isGroup })
    }
    
    if (menuItem.action == #selector(autoGroupByElement(_:)) ||
        menuItem.action == #selector(autoGroupByForceFieldType(_:)) ||
        menuItem.action == #selector(autoGroupByMolecule(_:)) ||
        menuItem.action == #selector(autoGroupBySolventFramework(_:)))
    {
      guard let object: Object = (self.representedObject as? iRASPAObject)?.object,
            object is AtomEditor,
            let structure: Structure = object as? Structure else { return false }
      return !structure.atomTreeController.flattenedLeafNodes().isEmpty
    }
    
    if (menuItem.action == #selector(selectParentGroup(_:)))
    {
      guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return false }
      return self.contextMenuTargetStyleNodes().contains { node in
        if let parent: SKAtomTreeNode = structure.atomTreeController.parentItem(node)
        {
          return parent.isGroup
        }
        return false
      }
    }
    
    if (menuItem.action == #selector(focusCameraOnTargetNodes(_:)) ||
        menuItem.action == #selector(soloTargetNodes(_:)))
    {
      return !self.contextMenuTargetStyleNodes().isEmpty
    }
    
    if (menuItem.action == #selector(showAllAtomsInStructure(_:)))
    {
      guard let structure: Structure = (self.representedObject as? iRASPAObject)?.object as? Structure else { return false }
      return structure.atomTreeController.flattenedNodes().contains { !$0.representedObject.isVisible }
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
        structure.atomTreeController.filterPredicate = self.makeSmartAtomTreeFilterPredicate(for: searchString, in: structure)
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
  
  private func makeSmartAtomTreeFilterPredicate(for rawQuery: String, in structure: Structure) -> (SKAtomTreeNode) -> Bool
  {
    // Tokenize by whitespace while respecting single/double quotes (e.g. group:"Chain A" element:O).
    var terms: [String] = []
    var current: String = ""
    var activeQuote: Character? = nil
    for ch in rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    {
      if let q: Character = activeQuote
      {
        if ch == q
        {
          activeQuote = nil
        }
        else
        {
          current.append(ch)
        }
      }
      else if ch == "\"" || ch == "'"
      {
        activeQuote = ch
      }
      else if ch.isWhitespace
      {
        if !current.isEmpty
        {
          terms.append(current)
          current = ""
        }
      }
      else
      {
        current.append(ch)
      }
    }
    if !current.isEmpty
    {
      terms.append(current)
    }
    guard !terms.isEmpty else { return { _ in true } }
    
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    var selectedNodeIds: Set<ObjectIdentifier> = []
    for sel in structure.atomTreeController.selectedTreeNodes
    {
      for n in (sel.isGroup ? sel.flattenedNodes() : [sel])
      {
        selectedNodeIds.insert(ObjectIdentifier(n))
      }
    }
    
    enum ParsedTerm
    {
      case group(String)
      case element(String)
      case forceField(String)
      case residue(String)
      case chain(String)
      case style(String)
      case visible(Bool)
      case selected
      case solvent(Bool)
      case charge(op: String, value: Double)
      case plain(String)
      
      var isLeafOnly: Bool
      {
        switch self
        {
        case .element, .forceField, .residue, .chain, .solvent, .charge:
          return true
        case .group, .style, .visible, .selected, .plain:
          return false
        }
      }
    }
    
    func parseTerm(_ raw: String) -> ParsedTerm
    {
      let lower: String = raw.lowercased()
      if lower == "visible" { return .visible(true) }
      if lower == "hidden" { return .visible(false) }
      if lower == "selected" { return .selected }
      if lower == "solvent" { return .solvent(true) }
      if lower == "framework" { return .solvent(false) }
      
      if lower.hasPrefix("charge")
      {
        let tail: String = String(raw.dropFirst("charge".count))
        for op in [">=", "<=", "!=", "==", ">", "<", "="]
        {
          if tail.hasPrefix(op), let val: Double = Double(tail.dropFirst(op.count).trimmingCharacters(in: .whitespaces))
          {
            return .charge(op: op == "=" ? "==" : op, value: val)
          }
        }
      }
      
      if let colonIdx: String.Index = raw.firstIndex(of: ":")
      {
        let key: String = String(raw[..<colonIdx]).lowercased()
        let val: String = String(raw[raw.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
        if !val.isEmpty
        {
          switch key
          {
          case "group", "g":            return .group(val)
          case "element", "el", "elem": return .element(val)
          case "ff", "type":            return .forceField(val)
          case "res", "resname":        return .residue(val)
          case "chain":                 return .chain(val)
          case "style":                 return .style(val)
          default: break
          }
        }
      }
      return .plain(raw)
    }
    
    let parsedTerms: [ParsedTerm] = terms.map(parseTerm)
    let hasLeafOnlyTerms: Bool = parsedTerms.contains { $0.isLeafOnly }
    
    func textMatches(_ candidate: String, query: String) -> Bool
    {
      if candidate.range(of: query, options: [.caseInsensitive]) != nil { return true }
      if candidate.range(of: query, options: [.caseInsensitive, .regularExpression]) != nil { return true }
      return false
    }
    
    func ancestorGroupNamesContain(_ node: SKAtomTreeNode, query: String) -> Bool
    {
      var cursor: SKAtomTreeNode? = node.isGroup ? node : node.parentNode
      while let current: SKAtomTreeNode = cursor
      {
        if current.parentNode == nil { break }
        if current.isGroup && textMatches(current.representedObject.displayName, query: query)
        {
          return true
        }
        cursor = current.parentNode
      }
      return false
    }
    
    func styleMatches(_ node: SKAtomTreeNode, query: String) -> Bool
    {
      let lower: String = query.lowercased().replacingOccurrences(of: "-", with: "_").replacingOccurrences(of: " ", with: "_")
      let eff: SKAtomGroupStyleOverride = node.effectiveStyleOverride.style
      if lower == "override" || lower == "any" || lower == "custom"
      {
        return eff != .inherit
      }
      switch lower
      {
      case "inherit", "default", "none":             return eff == .inherit
      case "ball_and_stick", "bs", "b&s", "sticks_and_balls": return eff == .ballAndStick
      case "licorice", "sticks", "unity":            return eff == .licorice
      case "space_filling", "vdw", "cpk":            return eff == .spaceFilling
      case "wireframe", "wire":                      return eff == .wireframe
      case "balls_only", "balls":                    return eff == .ballsOnly
      case "forcefield", "force_field", "ff":        return eff == .forceField
      default:
        return textMatches(eff.displayName, query: query) || textMatches(eff.shortBadge, query: query)
      }
    }
    
    return { node in
      // When any leaf-only filter is active (e.g. `group:"Chain A" element:O`), do not match group containers
      // directly so `ancestorMatched` does not reveal non-matching siblings inside the group.
      if node.isGroup && hasLeafOnlyTerms
      {
        return false
      }
      
      let atom: SKAsymmetricAtom = node.representedObject
      let elemId: Int = atom.elementIdentifier
      let element: SKElement? = (elemId > 0 && elemId < elements.count) ? elements[elemId] : nil
      
      for term in parsedTerms
      {
        switch term
        {
        case .group(let q):
          if !ancestorGroupNamesContain(node, query: q) { return false }
        case .element(let q):
          guard !node.isGroup, let el = element else { return false }
          let lowerQ: String = q.lowercased()
          if el.chemicalSymbol.lowercased() != lowerQ && !textMatches(el.name, query: q) { return false }
        case .forceField(let q):
          guard !node.isGroup else { return false }
          if !textMatches(atom.uniqueForceFieldName, query: q) { return false }
        case .residue(let q):
          guard !node.isGroup else { return false }
          if !textMatches(atom.residueName, query: q) { return false }
        case .chain(let q):
          guard !node.isGroup else { return false }
          if String(atom.chainIdentifier).trimmingCharacters(in: .whitespaces).lowercased() != q.lowercased() { return false }
        case .style(let q):
          if !styleMatches(node, query: q) { return false }
        case .visible(let expected):
          if node.isGroup { return false }
          if atom.isVisible != expected { return false }
        case .selected:
          if !selectedNodeIds.contains(ObjectIdentifier(node)) { return false }
        case .solvent(let expected):
          guard !node.isGroup else { return false }
          if atom.solvent != expected { return false }
        case .charge(let op, let val):
          guard !node.isGroup else { return false }
          let c: Double = atom.charge
          let ok: Bool
          switch op
          {
          case ">":  ok = c > val
          case "<":  ok = c < val
          case ">=": ok = c >= val - 1.0e-9
          case "<=": ok = c <= val + 1.0e-9
          case "==": ok = abs(c - val) <= 1.0e-6
          case "!=": ok = abs(c - val) > 1.0e-6
          default:   ok = false
          }
          if !ok { return false }
        case .plain(let q):
          if node.isGroup
          {
            if !textMatches(atom.displayName, query: q) { return false }
          }
          else
          {
            let matchedLeaf: Bool =
              textMatches(atom.displayName, query: q) ||
              textMatches(atom.uniqueForceFieldName, query: q) ||
              (!atom.residueName.isEmpty && textMatches(atom.residueName, query: q)) ||
              (element != nil && (element!.chemicalSymbol.lowercased() == q.lowercased() || textMatches(element!.name, query: q))) ||
              (parsedTerms.count > 1 && ancestorGroupNamesContain(node, query: q))
            if !matchedLeaf { return false }
          }
        }
      }
      return true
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
