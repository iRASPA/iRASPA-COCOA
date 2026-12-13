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
import SymmetryKit
import SimulationKit
import RenderKit
import iRASPAKit
import MathKit

class StructureElementDetailViewController: NSViewController, NSMenuItemValidation, WindowControllerConsumer, ProjectConsumer, Reloadable, NSTableViewDataSource, NSTableViewDelegate
{
  weak var windowController: iRASPAWindowController?
  
  @IBOutlet private weak var forceFieldTableView: NSTableView?
  @IBOutlet private weak var forceFieldSetComboBox: NSComboBox?
  @IBOutlet private weak var colorSetComboBox: NSComboBox?
  
  @IBOutlet private var elementContextMenu: NSMenu?
  
  var selectedColorSetIndex: Int = 0
  var selectedForceFieldSetIndex: Int = 0
  private var elementRowHeight: CGFloat?
  private var elementRowHeightCacheWidth: CGFloat = 0
  
  
  // MARK: protocol ProjectConsumer
  // =====================================================================
  
  weak var proxyProject: ProjectTreeNode?
  {
    didSet
    {
      if let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode
      {
        self.representedObject = project
        self.reloadData()
      }
      else
      {
        self.representedObject = nil
        self.reloadData()
      }
    }
  }
  
  // ViewDidLoad: bounds are not yet set (do not do geometry-related etup here)
  override func viewDidLoad()
  {
    super.viewDidLoad()
    
    // add viewMaxXMargin: necessary to avoid LAYOUT_CONSTRAINTS_NOT_SATISFIABLE during swiping
    self.view.autoresizingMask = [.height, .width, .maxXMargin]
  }
  
  override func viewWillAppear()
  {
    self.forceFieldTableView?.needsLayout = true
    self.refreshElementRowHeightIfNeeded()
    super.viewWillAppear()
    
    self.reloadData()
  }
  
  // the windowController still exists when the view is there
  override func viewWillDisappear()
  {
    super.viewWillDisappear()
  }
  
  
  func reloadData()
  {
    if let document = self.windowController?.document as? iRASPADocument
    {
      if document.forceFieldSets.count > 0
      {
        selectedForceFieldSetIndex = max(0, min(selectedForceFieldSetIndex, document.forceFieldSets.count - 1))
      }
      else
      {
        selectedForceFieldSetIndex = 0
      }
      if document.colorSets.count > 0
      {
        selectedColorSetIndex = max(0, min(selectedColorSetIndex, document.colorSets.count - 1))
      }
      else
      {
        selectedColorSetIndex = 0
      }
    }

    refreshElementRowHeightIfNeeded()
    self.forceFieldTableView?.reloadData()
    
    if let forceFieldSetComboBox: NSComboBox = forceFieldSetComboBox
    {
      forceFieldSetComboBox.isEditable = true
      
      forceFieldSetComboBox.removeAllItems()
      if let document = self.windowController?.document as? iRASPADocument
      {
        let forceFieldSets: SKForceFieldSets = document.forceFieldSets
        for i in 0..<forceFieldSets.count
        {
          forceFieldSetComboBox.addItem(withObjectValue: forceFieldSets[i].displayName)
        }
        if selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < forceFieldSets.count
        {
          forceFieldSetComboBox.selectItem(at: selectedForceFieldSetIndex)
        }
      }
    }
    
    if let colorSetComboBox: NSComboBox = colorSetComboBox
    {
      colorSetComboBox.isEditable = true
      
      colorSetComboBox.removeAllItems()
      if let document = self.windowController?.document as? iRASPADocument
      {
        let colorSets: SKColorSets = document.colorSets
        for i in 0..<colorSets.count
        {
          colorSetComboBox.addItem(withObjectValue: colorSets[i].displayName)
        }
        if selectedColorSetIndex >= 0 && selectedColorSetIndex < colorSets.count
        {
          colorSetComboBox.selectItem(at: selectedColorSetIndex)
        }
      }
    }
  }
  
  private func refreshElementRowHeightIfNeeded()
  {
    guard let tableView = self.forceFieldTableView else { return }
    
    let width = max(tableView.bounds.width, tableView.tableColumns.first?.width ?? 0.0)
    if width < 1.0
    {
      return
    }
    
    if abs(width - elementRowHeightCacheWidth) > 0.5
    {
      elementRowHeight = nil
      elementRowHeightCacheWidth = width
    }
    
    if elementRowHeight == nil
    {
      elementRowHeight = tableView.measuredPrototypeRowHeight(identifier: "elementView", owner: self, width: width)
    }
  }
  
  func numberOfRows(in tableView: NSTableView) -> Int
  {
    if let document = self.windowController?.document as? iRASPADocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count
    {
      let forceFieldData: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      return forceFieldData.atomTypeList.count
    }
    return 0
  }
  
  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
  {
    var view: NSTableCellView? = nil
    
    if let document = self.windowController?.document as? iRASPADocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       selectedColorSetIndex >= 0 && selectedColorSetIndex < document.colorSets.count
    {
      let forceFieldData: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      guard row >= 0 && row < forceFieldData.atomTypeList.count else { return nil }
      let uniqueForceFieldName = forceFieldData.atomTypeList[row].forceFieldStringIdentifier
      let rawAtomicNumber: Int = forceFieldData.atomTypeList[row].atomicNumber
      let elementSet = PredefinedElements.sharedInstance.elementSet
      let atomicNumber: Int = max(0, min(rawAtomicNumber, elementSet.count - 1))
      let element: SKElement = elementSet[atomicNumber]
      
      //let sortIndex: Int = forceFieldData.sortedAtomTypes[row].value.sortIndex
      let potentialParameters: SIMD2<Double> = forceFieldData.atomTypeList[row].potentialParameters
      
      view = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "elementView"), owner: self) as? NSTableCellView
      
      let editable: Bool = forceFieldData.editable
      
      if let visibilityCheckBox: NSButton = view?.viewWithTag(50) as? NSButton
      {
        visibilityCheckBox.isEnabled = editable
        let isVisible: Bool = document.forceFieldSets[selectedForceFieldSetIndex][uniqueForceFieldName]?.isVisible ?? true
        visibilityCheckBox.state = isVisible ? NSControl.StateValue.on : NSControl.StateValue.off
      }
      
      if let sortIndexView: NSTextField = view?.viewWithTag(1) as? NSTextField
      {
        sortIndexView.integerValue = row
        sortIndexView.isEditable = false
      }
      if let uniqueForceFieldNameView: NSTextField = view?.viewWithTag(2) as? NSTextField
      {
        uniqueForceFieldNameView.stringValue = uniqueForceFieldName
        uniqueForceFieldNameView.isEditable = editable && !SKForceFieldSet.isDefaultForceFieldType(uniqueForceFieldName: uniqueForceFieldName)
      }
      if let atomElementNameView: NSTextField = view?.viewWithTag(3) as? NSTextField
      {
        if let bundle = Bundle(identifier: "nl.darkwing.SymmetryKit")
        {
          atomElementNameView.stringValue = NSLocalizedString(element.name, bundle: bundle, comment: element.name)
        }
        else
        {
          atomElementNameView.stringValue = element.name
        }
        atomElementNameView.isEditable = false
      }
      
      if let atomColorView: NSColorWell = view?.viewWithTag(4) as? NSColorWell
      {
        atomColorView.color = document.colorSets[selectedColorSetIndex][uniqueForceFieldName] ?? document.colorSets[selectedColorSetIndex][element.chemicalSymbol] ?? NSColor.black
        atomColorView.isEnabled = document.colorSets[selectedColorSetIndex].editable
      }
      
      if let atomAtomicNumberView: NSTextField = view?.viewWithTag(10) as? NSTextField
      {
        atomAtomicNumberView.intValue = Int32(element.atomicNumber)
        atomAtomicNumberView.isEditable = editable && !SKForceFieldSet.isDefaultForceFieldType(uniqueForceFieldName: uniqueForceFieldName)
      }
      if let atomElementView: NSTextField = view?.viewWithTag(11) as? NSTextField
      {
        atomElementView.stringValue = element.chemicalSymbol
        atomElementView.isEditable = editable && !SKForceFieldSet.isDefaultForceFieldType(uniqueForceFieldName: uniqueForceFieldName)
      }
      if let atomGroupView: NSTextField = view?.viewWithTag(12) as? NSTextField
      {
        atomGroupView.intValue = Int32(element.group)
        atomGroupView.isEditable = false
      }
      if let atomPeriodView: NSTextField = view?.viewWithTag(13) as? NSTextField
      {
        atomPeriodView.intValue = Int32(element.period)
        atomPeriodView.isEditable = false
      }
      
      if let possibleOxidationStatesView: NSTextField = view?.viewWithTag(15) as? NSTextField
      {
        possibleOxidationStatesView.stringValue =  element.possibleOxidationStates.map{String($0)}.joined(separator: ",")
        possibleOxidationStatesView.isEditable = false
      }
      
      if let atomMassView: NSTextField = view?.viewWithTag(20) as? NSTextField
      {
        atomMassView.doubleValue = document.forceFieldSets[selectedForceFieldSetIndex][uniqueForceFieldName]?.mass ?? 0.0
        atomMassView.isEditable = editable && !SKForceFieldSet.isDefaultForceFieldType(uniqueForceFieldName: uniqueForceFieldName)
      }
      if let atomicRadiusView: NSTextField = view?.viewWithTag(21) as? NSTextField
      {
        atomicRadiusView.doubleValue = element.atomRadius
        atomicRadiusView.isEditable = false
      }
      if let covalentRadiusView: NSTextField = view?.viewWithTag(22) as? NSTextField
      {
        covalentRadiusView.doubleValue = element.covalentRadius
        covalentRadiusView.isEditable = false
      }
      if let vDWRadiusView: NSTextField = view?.viewWithTag(23) as? NSTextField
      {
        vDWRadiusView.doubleValue = element.VDWRadius
        vDWRadiusView.isEditable = false
      }
      if let tripleBondCovalentRadiusView: NSTextField = view?.viewWithTag(24) as? NSTextField
      {
        tripleBondCovalentRadiusView.doubleValue = element.tripleBondCovalentRadius
        tripleBondCovalentRadiusView.isEditable = false
      }
      if let userDefinedRadiusView: NSTextField = view?.viewWithTag(25) as? NSTextField
      {
        userDefinedRadiusView.doubleValue = document.forceFieldSets[selectedForceFieldSetIndex][uniqueForceFieldName]?.userDefinedRadius ?? 0.0
        userDefinedRadiusView.isEditable = editable
      }
     
      if let potentialParametersEpsilonView: NSTextField = view?.viewWithTag(30) as? NSTextField
      {
        potentialParametersEpsilonView.doubleValue = potentialParameters.x
        potentialParametersEpsilonView.isEditable = editable
      }
      if let potentialParametersSigmaView: NSTextField = view?.viewWithTag(31) as? NSTextField
      {
        potentialParametersSigmaView.doubleValue = potentialParameters.y
        potentialParametersSigmaView.isEditable = editable
      }
    }
    return view
  }
  
  func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat
  {
    if let height = elementRowHeight
    {
      return height
    }
    
    let width = max(tableView.bounds.width, tableView.tableColumns.first?.width ?? 0.0, 1.0)
    let height = tableView.measuredPrototypeRowHeight(identifier: "elementView", owner: self, width: width)
    elementRowHeight = height
    elementRowHeightCacheWidth = width
    return height
  }
  
  func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView?
  {
    if let rowView: ElementsTableRowView = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "elementsTableRowView"), owner: self) as? ElementsTableRowView
    {
      return rowView
    }
    return nil
  }
  
  
  // MARK: Menu and validation
  // =====================================================================
  
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool
  {
    if (menuItem.action == #selector(addForceFieldTypeContextMenu(_:)))
    {
      if let document: iRASPADocument = self.windowController?.currentDocument,
         selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
         document.forceFieldSets[selectedForceFieldSetIndex].editable,
         let forceFieldTableView = self.forceFieldTableView,
         forceFieldTableView.clickedRow >= 0 && forceFieldTableView.clickedRow < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
      {
        return true
      }
    }
    if (menuItem.action == #selector(removeForceFieldTypeContextMenu(_:)))
    {
      if let document: iRASPADocument = self.windowController?.currentDocument,
         selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
         document.forceFieldSets[selectedForceFieldSetIndex].editable,
         let forceFieldTableView = self.forceFieldTableView,
         forceFieldTableView.clickedRow >= 0 && forceFieldTableView.clickedRow < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
      {
        let forceFieldData: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
        let uniqueForceFieldName = forceFieldData.atomTypeList[forceFieldTableView.clickedRow].forceFieldStringIdentifier
        
        if !SKForceFieldSet.isDefaultForceFieldType(uniqueForceFieldName: uniqueForceFieldName)
        {
          return true
        }
      }
    }
    return false
  }
  
  // MARK: Undo helpers
  // =====================================================================

  private func activeUndoManager(for document: iRASPADocument) -> UndoManager?
  {
    return (self.representedObject as? ProjectStructureNode)?.undoManager ?? document.undoManager
  }

  private func recordDocumentChange(document: iRASPADocument, undoManager: UndoManager?)
  {
    if let undoManager = undoManager, undoManager === document.undoManager
    {
      return
    }
    document.recordProjectChange(undoManager: undoManager)
  }

  private func refreshStructures(document: iRASPADocument, refreshColors: Bool, refreshForceField: Bool, invalidateAO: Bool, invalidateIsosurface: Bool)
  {
    if let project: ProjectStructureNode = self.representedObject as? ProjectStructureNode
    {
      let structures: [Structure] = project.allObjects.compactMap { $0 as? Structure }
      if refreshForceField
      {
        structures.forEach { $0.setRepresentationForceField(forceField: $0.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets) }
      }
      if refreshColors
      {
        structures.forEach { $0.setRepresentationColorScheme(scheme: $0.atomColorSchemeIdentifier, colorSets: document.colorSets) }
      }
      if invalidateIsosurface
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: project.allObjects)
      }
      if invalidateAO
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: structures)
      }
      if refreshForceField || refreshColors || invalidateAO || invalidateIsosurface
      {
        project.isEdited = true
      }
    }
    if invalidateIsosurface
    {
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    }
    if refreshColors && !refreshForceField && !invalidateAO && !invalidateIsosurface
    {
      self.windowController?.detailTabViewController?.renderViewController?.reloadRenderData()
    }
    else if refreshForceField || refreshColors || invalidateAO || invalidateIsosurface
    {
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    }
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
  }

  private func applyForceFieldType(
    _ newType: SKForceFieldType,
    at row: Int,
    inSetIndex setIndex: Int,
    actionName: String,
    refreshColors: Bool,
    refreshForceField: Bool,
    invalidateAO: Bool,
    invalidateIsosurface: Bool)
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument,
          setIndex >= 0 && setIndex < document.forceFieldSets.count else { return }
    let forceFieldSet: SKForceFieldSet = document.forceFieldSets[setIndex]
    guard forceFieldSet.editable, row >= 0 && row < forceFieldSet.atomTypeList.count else { return }

    let oldType: SKForceFieldType = forceFieldSet.atomTypeList[row]
    let undoManager: UndoManager? = self.activeUndoManager(for: document)
    undoManager?.registerUndo(withTarget: self, handler: { target in
      target.applyForceFieldType(
        oldType,
        at: row,
        inSetIndex: setIndex,
        actionName: actionName,
        refreshColors: refreshColors,
        refreshForceField: refreshForceField,
        invalidateAO: invalidateAO,
        invalidateIsosurface: invalidateIsosurface)
    })
    if undoManager?.isUndoing == false
    {
      undoManager?.setActionName(actionName)
    }

    forceFieldSet.atomTypeList[row] = newType
    self.refreshStructures(document: document, refreshColors: refreshColors, refreshForceField: refreshForceField, invalidateAO: invalidateAO, invalidateIsosurface: invalidateIsosurface)
    self.reloadData()
    self.recordDocumentChange(document: document, undoManager: undoManager)
  }

  private func applyUniqueForceFieldName(
    _ newName: String,
    at row: Int,
    inSetIndex setIndex: Int,
    restoringColors: [Int: NSColor]? = nil,
    actionName: String)
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument,
          setIndex >= 0 && setIndex < document.forceFieldSets.count else { return }
    let forceFieldSet: SKForceFieldSet = document.forceFieldSets[setIndex]
    guard forceFieldSet.editable, row >= 0 && row < forceFieldSet.atomTypeList.count else { return }

    let oldName: String = forceFieldSet.atomTypeList[row].forceFieldStringIdentifier
    let atomicNumber: Int = forceFieldSet.atomTypeList[row].atomicNumber
    var savedOldColors: [Int: NSColor] = [:]
    for i in 0..<document.colorSets.count
    {
      if let color = document.colorSets[i][oldName]
      {
        savedOldColors[i] = color
      }
    }

    let undoManager: UndoManager? = self.activeUndoManager(for: document)
    undoManager?.registerUndo(withTarget: self, handler: { target in
      target.applyUniqueForceFieldName(oldName, at: row, inSetIndex: setIndex, restoringColors: savedOldColors, actionName: actionName)
    })
    if undoManager?.isUndoing == false
    {
      undoManager?.setActionName(actionName)
    }

    document.colorSets.insert(key: newName, element: atomicNumber)
    if let restoringColors = restoringColors
    {
      for (colorSetIdx, color) in restoringColors where colorSetIdx >= 0 && colorSetIdx < document.colorSets.count
      {
        document.colorSets[colorSetIdx][newName] = color
      }
    }
    forceFieldSet.atomTypeList[row].forceFieldStringIdentifier = newName

    if !document.forceFieldSets.contains(uniqueIdentifier: oldName)
    {
      document.colorSets.remove(key: oldName)
    }

    self.reloadData()
    self.recordDocumentChange(document: document, undoManager: undoManager)
  }

  private func applyElementColor(_ color: NSColor, forKey key: String, inColorSetIndex colorSetIndex: Int, actionName: String)
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument,
          colorSetIndex >= 0 && colorSetIndex < document.colorSets.count,
          document.colorSets[colorSetIndex].editable else { return }

    let oldColor: NSColor = document.colorSets[colorSetIndex][key] ?? NSColor.black
    let undoManager: UndoManager? = self.activeUndoManager(for: document)
    undoManager?.registerUndo(withTarget: self, handler: { target in
      target.applyElementColor(oldColor, forKey: key, inColorSetIndex: colorSetIndex, actionName: actionName)
    })
    if undoManager?.isUndoing == false
    {
      undoManager?.setActionName(actionName)
    }

    document.colorSets[colorSetIndex][key] = color
    self.refreshStructures(document: document, refreshColors: true, refreshForceField: false, invalidateAO: false, invalidateIsosurface: false)
    self.reloadData()
    self.recordDocumentChange(document: document, undoManager: undoManager)
  }

  private func insertForceFieldTypes(
    _ entries: [(row: Int, type: SKForceFieldType)],
    inSetIndex setIndex: Int,
    restoringColors: [String: [Int: NSColor]] = [:],
    actionName: String)
  {
    guard !entries.isEmpty,
          let document: iRASPADocument = self.windowController?.currentDocument,
          setIndex >= 0 && setIndex < document.forceFieldSets.count else { return }
    let forceFieldSet: SKForceFieldSet = document.forceFieldSets[setIndex]
    guard forceFieldSet.editable else { return }

    let sortedEntries = entries.sorted { $0.row < $1.row }
    let insertedIndexes = IndexSet(sortedEntries.map { $0.row })

    let undoManager: UndoManager? = self.activeUndoManager(for: document)
    undoManager?.registerUndo(withTarget: self, handler: { target in
      target.removeForceFieldTypes(at: insertedIndexes, inSetIndex: setIndex, actionName: actionName)
    })
    if undoManager?.isUndoing == false
    {
      undoManager?.setActionName(actionName)
    }

    let isDisplayedSet: Bool = (self.selectedForceFieldSetIndex == setIndex)
    if isDisplayedSet
    {
      self.forceFieldTableView?.beginUpdates()
    }
    for entry in sortedEntries
    {
      let clampedRow: Int = max(0, min(entry.row, forceFieldSet.atomTypeList.count))
      forceFieldSet.insert(entry.type, at: clampedRow)
      let key: String = entry.type.forceFieldStringIdentifier
      document.colorSets.insert(key: key, element: entry.type.atomicNumber)
      if let savedColors = restoringColors[key]
      {
        for (colorSetIdx, color) in savedColors where colorSetIdx >= 0 && colorSetIdx < document.colorSets.count
        {
          document.colorSets[colorSetIdx][key] = color
        }
      }
      if isDisplayedSet
      {
        self.forceFieldTableView?.insertRows(at: IndexSet(integer: clampedRow), withAnimation: [.slideRight])
      }
    }
    if isDisplayedSet, let tableView = self.forceFieldTableView
    {
      tableView.reloadData(forRowIndexes: IndexSet(0..<tableView.numberOfRows), columnIndexes: IndexSet(integer: 0))
      tableView.endUpdates()
    }
    self.recordDocumentChange(document: document, undoManager: undoManager)
  }

  private func removeForceFieldTypes(at indexes: IndexSet, inSetIndex setIndex: Int, actionName: String)
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument,
          setIndex >= 0 && setIndex < document.forceFieldSets.count else { return }
    let forceFieldSet: SKForceFieldSet = document.forceFieldSets[setIndex]
    guard forceFieldSet.editable else { return }

    let validIndexes: IndexSet = indexes.filteredIndexSet { index in
      guard index >= 0 && index < forceFieldSet.atomTypeList.count else { return false }
      let name: String = forceFieldSet.atomTypeList[index].forceFieldStringIdentifier
      return !SKForceFieldSet.isDefaultForceFieldType(uniqueForceFieldName: name)
    }
    guard !validIndexes.isEmpty else { return }

    var removedEntries: [(row: Int, type: SKForceFieldType)] = []
    var savedColors: [String: [Int: NSColor]] = [:]
    for row in validIndexes
    {
      let item: SKForceFieldType = forceFieldSet.atomTypeList[row]
      removedEntries.append((row: row, type: item))
      let key: String = item.forceFieldStringIdentifier
      var colorMap: [Int: NSColor] = [:]
      for i in 0..<document.colorSets.count
      {
        if let color = document.colorSets[i][key]
        {
          colorMap[i] = color
        }
      }
      savedColors[key] = colorMap
    }

    let undoManager: UndoManager? = self.activeUndoManager(for: document)
    undoManager?.registerUndo(withTarget: self, handler: { target in
      target.insertForceFieldTypes(removedEntries, inSetIndex: setIndex, restoringColors: savedColors, actionName: actionName)
    })
    if undoManager?.isUndoing == false
    {
      undoManager?.setActionName(actionName)
    }

    let isDisplayedSet: Bool = (self.selectedForceFieldSetIndex == setIndex)
    if isDisplayedSet
    {
      self.forceFieldTableView?.beginUpdates()
    }
    forceFieldSet.remove(sortIndices: validIndexes)
    for entry in removedEntries
    {
      let oldUniqueName: String = entry.type.forceFieldStringIdentifier
      if !document.forceFieldSets.contains(uniqueIdentifier: oldUniqueName)
      {
        document.colorSets.remove(key: oldUniqueName)
      }
    }
    if isDisplayedSet, let tableView = self.forceFieldTableView
    {
      tableView.removeRows(at: validIndexes, withAnimation: .slideLeft)
      tableView.reloadData(forRowIndexes: IndexSet(0..<tableView.numberOfRows), columnIndexes: IndexSet(integer: 0))
      tableView.endUpdates()
    }
    self.recordDocumentChange(document: document, undoManager: undoManager)
  }

  private func appendForceFieldSet(_ forceFieldSet: SKForceFieldSet, previousIndex: Int)
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument else { return }
    let insertedIndex: Int = document.forceFieldSets.count
    let undoManager: UndoManager? = self.activeUndoManager(for: document)
    undoManager?.registerUndo(withTarget: self, handler: { target in
      target.removeForceFieldSet(at: insertedIndex, restoringIndex: previousIndex)
    })
    if undoManager?.isUndoing == false
    {
      undoManager?.setActionName(NSLocalizedString("Add Force Field Set", comment: ""))
    }
    document.forceFieldSets.append(forceFieldSet)
    self.selectedForceFieldSetIndex = max(0, document.forceFieldSets.count - 1)
    self.reloadData()
    self.recordDocumentChange(document: document, undoManager: undoManager)
  }

  private func removeForceFieldSet(at index: Int, restoringIndex: Int)
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument,
          let removed: SKForceFieldSet = document.forceFieldSets.remove(at: index) else { return }
    let undoManager: UndoManager? = self.activeUndoManager(for: document)
    undoManager?.registerUndo(withTarget: self, handler: { target in
      target.appendForceFieldSet(removed, previousIndex: restoringIndex)
    })
    if undoManager?.isUndoing == false
    {
      undoManager?.setActionName(NSLocalizedString("Add Force Field Set", comment: ""))
    }
    self.selectedForceFieldSetIndex = max(0, min(restoringIndex, document.forceFieldSets.count - 1))
    self.reloadData()
    self.recordDocumentChange(document: document, undoManager: undoManager)
  }

  private func appendColorSet(_ colorSet: SKColorSet, previousIndex: Int)
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument else { return }
    let insertedIndex: Int = document.colorSets.count
    let undoManager: UndoManager? = self.activeUndoManager(for: document)
    undoManager?.registerUndo(withTarget: self, handler: { target in
      target.removeColorSet(at: insertedIndex, restoringIndex: previousIndex)
    })
    if undoManager?.isUndoing == false
    {
      undoManager?.setActionName(NSLocalizedString("Add Color Set", comment: ""))
    }
    document.colorSets.append(colorSet)
    self.selectedColorSetIndex = max(0, document.colorSets.count - 1)
    self.reloadData()
    self.recordDocumentChange(document: document, undoManager: undoManager)
  }

  private func removeColorSet(at index: Int, restoringIndex: Int)
  {
    guard let document: iRASPADocument = self.windowController?.currentDocument,
          let removed: SKColorSet = document.colorSets.remove(at: index) else { return }
    let undoManager: UndoManager? = self.activeUndoManager(for: document)
    undoManager?.registerUndo(withTarget: self, handler: { target in
      target.appendColorSet(removed, previousIndex: restoringIndex)
    })
    if undoManager?.isUndoing == false
    {
      undoManager?.setActionName(NSLocalizedString("Add Color Set", comment: ""))
    }
    self.selectedColorSetIndex = max(0, min(restoringIndex, document.colorSets.count - 1))
    self.reloadData()
    self.recordDocumentChange(document: document, undoManager: undoManager)
  }

  @IBAction func addForceFieldTypeContextMenu(_ sender: NSMenuItem)
  {
    let clickedRow: Int = self.forceFieldTableView?.clickedRow ?? -1
    
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       document.forceFieldSets[selectedForceFieldSetIndex].editable,
       clickedRow >= 0 && clickedRow < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
    {
      let forceFieldData: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      var forceFieldType: SKForceFieldType = forceFieldData.atomTypeList[clickedRow]
      let elementId: Int = forceFieldData.atomTypeList[clickedRow].atomicNumber
      forceFieldType.forceFieldStringIdentifier = forceFieldData.uniqueName(for: elementId)
      self.insertForceFieldTypes([(row: clickedRow + 1, type: forceFieldType)], inSetIndex: selectedForceFieldSetIndex, actionName: NSLocalizedString("Add Force Field Type", comment: ""))
    }
  }
  
  @IBAction func removeForceFieldTypeContextMenu(_ sender: NSMenuItem)
  {
    let clickedRow: Int = self.forceFieldTableView?.clickedRow ?? -1
    
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       document.forceFieldSets[selectedForceFieldSetIndex].editable,
       clickedRow >= 0 && clickedRow < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
    {
      self.removeForceFieldTypes(at: IndexSet(integer: clickedRow), inSetIndex: selectedForceFieldSetIndex, actionName: NSLocalizedString("Remove Force Field Type", comment: ""))
    }
  }
  
  // MARK: Selection
  // =====================================================================
  
  func tableView(_ tableView: NSTableView, selectionIndexesForProposedSelection proposedSelectionIndexes: IndexSet) -> IndexSet
  {
    if let document = self.windowController?.document as? iRASPADocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count
    {
      let forceFieldData: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      if forceFieldData.editable
      {
        return proposedSelectionIndexes
      }
    }
    
    return []
  }
  
  // MARK: Actions
  // =====================================================================
  
  @IBAction func changeUniqueForceFieldName(_ sender: NSTextField)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       document.forceFieldSets[selectedForceFieldSetIndex].editable,
       let superView = sender.superview,
       let row: Int = self.forceFieldTableView?.row(for: superView),
       row >= 0 && row < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
    {
      let forceFieldData: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      let newUniqueName: String = sender.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      let oldUniqueName: String = forceFieldData.atomTypeList[row].forceFieldStringIdentifier
      
      guard !SKForceFieldSet.isDefaultForceFieldType(uniqueForceFieldName: oldUniqueName),
            newUniqueName != oldUniqueName,
            !(forceFieldData.atomTypeList.contains(where: {$0.forceFieldStringIdentifier == newUniqueName}) ||
              SKForceFieldSet.isDefaultForceFieldType(uniqueForceFieldName: newUniqueName) ||
              newUniqueName.isEmpty) else
      {
        sender.stringValue = oldUniqueName
        return
      }
      
      self.applyUniqueForceFieldName(newUniqueName, at: row, inSetIndex: selectedForceFieldSetIndex, actionName: NSLocalizedString("Rename Force Field Type", comment: ""))
    }
  }
  
  @IBAction func changeElementAtomicNumber(_ sender: NSTextField)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       document.forceFieldSets[selectedForceFieldSetIndex].editable,
       let superView = sender.superview,
       let row: Int = self.forceFieldTableView?.row(for: superView),
       row >= 0 && row < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
    {
      let forceFieldData: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      let uniqueForceFieldName = forceFieldData.atomTypeList[row].forceFieldStringIdentifier
      
      let highestAtomicNumber: Int = PredefinedElements.sharedInstance.elementSet.last?.atomicNumber ?? 118
      let newAtomicNumber: Int = sender.integerValue
      guard (0...highestAtomicNumber).contains(newAtomicNumber),
            !SKForceFieldSet.isDefaultForceFieldType(uniqueForceFieldName: uniqueForceFieldName) else
      {
        sender.integerValue = forceFieldData.atomTypeList[row].atomicNumber
        return
      }
      guard newAtomicNumber != forceFieldData.atomTypeList[row].atomicNumber else { return }

      var updatedType: SKForceFieldType = forceFieldData.atomTypeList[row]
      updatedType.atomicNumber = newAtomicNumber
      self.applyForceFieldType(
        updatedType,
        at: row,
        inSetIndex: selectedForceFieldSetIndex,
        actionName: NSLocalizedString("Change Atomic Number", comment: ""),
        refreshColors: true,
        refreshForceField: true,
        invalidateAO: false,
        invalidateIsosurface: false)
    }
  }
  
  @IBAction func changeElement(_ sender: NSTextField)
  {
    let chemicalElement: String = sender.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       document.forceFieldSets[selectedForceFieldSetIndex].editable,
       let superView = sender.superview,
       let row: Int = self.forceFieldTableView?.row(for: superView),
       row >= 0 && row < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
    {
      let forceFieldData: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      let uniqueForceFieldName = forceFieldData.atomTypeList[row].forceFieldStringIdentifier
      
      guard let atomicNumber: Int = SKElement.atomicNumber(forSymbol: chemicalElement),
            !SKForceFieldSet.isDefaultForceFieldType(uniqueForceFieldName: uniqueForceFieldName) else
      {
        let oldAtomicNumber: Int = forceFieldData.atomTypeList[row].atomicNumber
        sender.stringValue = PredefinedElements.sharedInstance.elementSet[oldAtomicNumber].chemicalSymbol
        return
      }
      guard atomicNumber != forceFieldData.atomTypeList[row].atomicNumber else
      {
        sender.stringValue = PredefinedElements.sharedInstance.elementSet[atomicNumber].chemicalSymbol
        return
      }

      var updatedType: SKForceFieldType = forceFieldData.atomTypeList[row]
      updatedType.atomicNumber = atomicNumber
      self.applyForceFieldType(
        updatedType,
        at: row,
        inSetIndex: selectedForceFieldSetIndex,
        actionName: NSLocalizedString("Change Element", comment: ""),
        refreshColors: true,
        refreshForceField: true,
        invalidateAO: false,
        invalidateIsosurface: false)
    }
  }
  
  @IBAction func changeElementColor(_ sender: NSColorWell)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedColorSetIndex >= 0 && selectedColorSetIndex < document.colorSets.count,
       document.colorSets[selectedColorSetIndex].editable,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       let superView = sender.superview,
       let row: Int = self.forceFieldTableView?.row(for: superView),
       row >= 0 && row < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
    {
      let forceFieldData: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      let uniqueForceFieldName = forceFieldData.atomTypeList[row].forceFieldStringIdentifier
      self.applyElementColor(sender.color, forKey: uniqueForceFieldName, inColorSetIndex: selectedColorSetIndex, actionName: NSLocalizedString("Change Element Color", comment: ""))
    }
  }
  
  @IBAction func addForceFieldType(_ sender: AnyObject)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       document.forceFieldSets[selectedForceFieldSetIndex].editable,
       let forceFieldTableView = self.forceFieldTableView,
       forceFieldTableView.selectedRow >= 0 && forceFieldTableView.selectedRow < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
    {
      let selectedRow: Int = forceFieldTableView.selectedRow
      let forceFieldData: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      var forceFieldType: SKForceFieldType = forceFieldData.atomTypeList[selectedRow]
      let elementId: Int = forceFieldData.atomTypeList[selectedRow].atomicNumber
      forceFieldType.forceFieldStringIdentifier = forceFieldData.uniqueName(for: elementId)
      self.insertForceFieldTypes([(row: selectedRow + 1, type: forceFieldType)], inSetIndex: selectedForceFieldSetIndex, actionName: NSLocalizedString("Add Force Field Type", comment: ""))
    }
  }
  
  @IBAction func removeSelectedForceFieldTypes(_ sender: AnyObject)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       document.forceFieldSets[selectedForceFieldSetIndex].editable,
       let forceFieldTableView = self.forceFieldTableView, forceFieldTableView.selectedRow >= 0
    {
      self.removeForceFieldTypes(at: forceFieldTableView.selectedRowIndexes, inSetIndex: selectedForceFieldSetIndex, actionName: NSLocalizedString("Remove Force Field Types", comment: ""))
    }
  }
  
  @IBAction func changeAtomVisibility(_ sender: NSButton)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       document.forceFieldSets[selectedForceFieldSetIndex].editable,
       let superView = sender.superview,
       let row: Int = self.forceFieldTableView?.row(for: superView),
       row >= 0 && row < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
    {
      var updatedType: SKForceFieldType = document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList[row]
      let newVisible: Bool = (sender.state == NSControl.StateValue.on)
      guard updatedType.isVisible != newVisible else { return }
      updatedType.isVisible = newVisible
      self.applyForceFieldType(
        updatedType,
        at: row,
        inSetIndex: selectedForceFieldSetIndex,
        actionName: NSLocalizedString("Change Element Visibility", comment: ""),
        refreshColors: false,
        refreshForceField: true,
        invalidateAO: true,
        invalidateIsosurface: false)
    }
  }
  
  @IBAction func changeAtomMass(_ sender: NSTextField)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       document.forceFieldSets[selectedForceFieldSetIndex].editable,
       let superView = sender.superview,
       let row: Int = self.forceFieldTableView?.row(for: superView),
       row >= 0 && row < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
    {
      let forceFieldSet: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      let uniqueForceFieldName: String = forceFieldSet.atomTypeList[row].forceFieldStringIdentifier
      let newMass: Double = sender.doubleValue
      guard !SKForceFieldSet.isDefaultForceFieldType(uniqueForceFieldName: uniqueForceFieldName),
            newMass.isFinite && newMass >= 0.0 else
      {
        sender.doubleValue = forceFieldSet.atomTypeList[row].mass
        return
      }
      guard abs(newMass - forceFieldSet.atomTypeList[row].mass) > 1.0e-12 else { return }
      var updatedType: SKForceFieldType = forceFieldSet.atomTypeList[row]
      updatedType.mass = newMass
      self.applyForceFieldType(
        updatedType,
        at: row,
        inSetIndex: selectedForceFieldSetIndex,
        actionName: NSLocalizedString("Change Element Mass", comment: ""),
        refreshColors: false,
        refreshForceField: false,
        invalidateAO: false,
        invalidateIsosurface: false)
    }
  }
  
  @IBAction func changeUserDefinedRadius(_ sender: NSTextField)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       document.forceFieldSets[selectedForceFieldSetIndex].editable,
       let superView = sender.superview,
       let row: Int = self.forceFieldTableView?.row(for: superView),
       row >= 0 && row < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
    {
      let forceFieldSet: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      let newRadius: Double = sender.doubleValue
      guard newRadius.isFinite && newRadius >= 0.0 else
      {
        sender.doubleValue = forceFieldSet.atomTypeList[row].userDefinedRadius
        return
      }
      guard abs(newRadius - forceFieldSet.atomTypeList[row].userDefinedRadius) > 1.0e-12 else { return }
      var updatedType: SKForceFieldType = forceFieldSet.atomTypeList[row]
      updatedType.userDefinedRadius = newRadius
      self.applyForceFieldType(
        updatedType,
        at: row,
        inSetIndex: selectedForceFieldSetIndex,
        actionName: NSLocalizedString("Change Element Radius", comment: ""),
        refreshColors: false,
        refreshForceField: true,
        invalidateAO: true,
        invalidateIsosurface: true)
    }
  }
  
  @IBAction func changePotentialParameterEpsilon(_ sender: NSTextField)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       document.forceFieldSets[selectedForceFieldSetIndex].editable,
       let superView = sender.superview,
       let row: Int = self.forceFieldTableView?.row(for: superView),
       row >= 0 && row < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
    {
      let forceFieldSet: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      let newEpsilon: Double = sender.doubleValue
      guard newEpsilon.isFinite && newEpsilon >= 0.0 else
      {
        sender.doubleValue = forceFieldSet.atomTypeList[row].potentialParameters.x
        return
      }
      guard abs(newEpsilon - forceFieldSet.atomTypeList[row].potentialParameters.x) > 1.0e-12 else { return }
      var updatedType: SKForceFieldType = forceFieldSet.atomTypeList[row]
      updatedType.potentialParameters = SIMD2<Double>(newEpsilon, updatedType.potentialParameters.y)
      self.applyForceFieldType(
        updatedType,
        at: row,
        inSetIndex: selectedForceFieldSetIndex,
        actionName: NSLocalizedString("Change Potential Epsilon", comment: ""),
        refreshColors: false,
        refreshForceField: true,
        invalidateAO: false,
        invalidateIsosurface: true)
    }
  }
  
  @IBAction func changePotentialParameterSigma(_ sender: NSTextField)
  {
    if let document: iRASPADocument = self.windowController?.currentDocument,
       selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count,
       document.forceFieldSets[selectedForceFieldSetIndex].editable,
       let superView = sender.superview,
       let row: Int = self.forceFieldTableView?.row(for: superView),
       row >= 0 && row < document.forceFieldSets[selectedForceFieldSetIndex].atomTypeList.count
    {
      let forceFieldSet: SKForceFieldSet = document.forceFieldSets[selectedForceFieldSetIndex]
      let newSigma: Double = sender.doubleValue
      guard newSigma.isFinite && newSigma >= 0.0 else
      {
        sender.doubleValue = forceFieldSet.atomTypeList[row].potentialParameters.y
        return
      }
      guard abs(newSigma - forceFieldSet.atomTypeList[row].potentialParameters.y) > 1.0e-12 else { return }
      var updatedType: SKForceFieldType = forceFieldSet.atomTypeList[row]
      updatedType.potentialParameters = SIMD2<Double>(updatedType.potentialParameters.x, newSigma)
      self.applyForceFieldType(
        updatedType,
        at: row,
        inSetIndex: selectedForceFieldSetIndex,
        actionName: NSLocalizedString("Change Potential Sigma", comment: ""),
        refreshColors: false,
        refreshForceField: true,
        invalidateAO: false,
        invalidateIsosurface: true)
    }
  }
  
  @IBAction func addForceFieldSet(_ sender: NSComboBox)
  {
    let typed: String = sender.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    if let document: iRASPADocument = self.windowController?.currentDocument,
       !typed.isEmpty
    {
      if let index: Int = forceFieldSetIndex(named: typed, in: document.forceFieldSets)
      {
        self.selectedForceFieldSetIndex = index
        self.reloadData()
      }
      else if selectedForceFieldSetIndex >= 0 && selectedForceFieldSetIndex < document.forceFieldSets.count
      {
        let previousIndex: Int = self.selectedForceFieldSetIndex
        let forceFieldSet: SKForceFieldSet = SKForceFieldSet(name: typed, forceFieldSet: document.forceFieldSets[selectedForceFieldSetIndex], editable: true)
        self.appendForceFieldSet(forceFieldSet, previousIndex: previousIndex)
      }
    }
    else
    {
      self.reloadData()
    }
    self.windowController?.window?.makeFirstResponder(self.forceFieldTableView)
  }
  
  /// Combo-box lookup used to use `capitalizeFirst`, which lowercases every character
  /// after the first and therefore misses multi-word names such as "VMD CPK".
  private func colorSetIndex(named name: String, in colorSets: SKColorSets) -> Int?
  {
    let trimmed: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return (0..<colorSets.count).first {
      colorSets[$0].displayName.caseInsensitiveCompare(trimmed) == .orderedSame
    }
  }
  
  /// Combo-box lookup used to use `capitalizeFirst`, which lowercases every character
  /// after the first and therefore misses multi-word names.
  private func forceFieldSetIndex(named name: String, in forceFieldSets: SKForceFieldSets) -> Int?
  {
    let trimmed: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return (0..<forceFieldSets.count).first {
      forceFieldSets[$0].displayName.caseInsensitiveCompare(trimmed) == .orderedSame
    }
  }
  
  // select color set or add new one if not found
  @IBAction func addColorSet(_ sender: NSComboBox)
  {
    let typed: String = sender.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    if let document: iRASPADocument = self.windowController?.currentDocument,
       !typed.isEmpty
    {
      let colorSets: SKColorSets = document.colorSets
      if let index: Int = colorSetIndex(named: typed, in: colorSets)
      {
        self.selectedColorSetIndex = index
        self.reloadData()
      }
      else if selectedColorSetIndex >= 0 && selectedColorSetIndex < colorSets.count
      {
        let previousIndex: Int = self.selectedColorSetIndex
        let colorSet: SKColorSet = SKColorSet(name: typed, from: colorSets[selectedColorSetIndex], editable: true)
        self.appendColorSet(colorSet, previousIndex: previousIndex)
        sender.reloadData()
      }
    }
    else
    {
      self.reloadData()
    }
    self.windowController?.window?.makeFirstResponder(self.forceFieldTableView)
  }
}
