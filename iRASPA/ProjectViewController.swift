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
import SystemConfiguration
import RenderKit
import iRASPAKit
import CloudKit
import simd
import OperationKit
import Compression
import SymmetryKit
import SimulationKit
import LogViewKit
import BinaryCodable


/// ProjectViewController controls an outlineView with the projects
///
/// Note: representedObject is a ProjectTreeController
class ProjectViewController: NSViewController, NSMenuItemValidation, NSOutlineViewDataSource, NSOpenSavePanelDelegate, NSProjectViewDelegate, WindowControllerConsumer, Reloadable
{
  @IBOutlet weak var projectOutlineView: ProjectOutlineView?
  @IBOutlet private var projectContextMenu: NSMenu?
  @IBOutlet weak var searchField: NSSearchField?
  
  private let projectNodeSubscriptionID = "iRASPA projects"
  private var reachability: Reachability? = nil
  
  weak var windowController: iRASPAWindowController?
  
  
  private var draggedNodes: [ProjectTreeNode] = []
  
  // Programmatically setting the selection induces a notification, use 'observeNotifications' to avoid this side-effect
  var observeNotifications: Bool = true
  
  var filterContent: Bool = false
  {
    didSet(oldValue)
    {
      switch(oldValue, filterContent)
      {
      case (false, false):
        break
      case (false, true):
        self.projectOutlineView?.expandItem(nil, expandChildren: true)
      case (true, true):
        self.projectOutlineView?.expandItem(nil, expandChildren: true)
      case (true, false):
        // switch from filtering to non-filtering
        if let document: iRASPADocument = windowController?.document as? iRASPADocument
        {
          let storedObservedNotifications: Bool = self.observeNotifications
          self.observeNotifications = false
          self.projectOutlineView?.collapseItem(document.documentData.projectRootNode, collapseChildren: true)
          self.projectOutlineView?.expandItem(document.documentData.projectRootNode)
          self.projectOutlineView?.collapseItem(document.documentData.cloudCoREMOFRootNode, collapseChildren: true)
          self.projectOutlineView?.collapseItem(document.documentData.cloudCoREMOFDDECRootNode, collapseChildren: true)
          self.projectOutlineView?.collapseItem(document.documentData.cloudIZARootNode, collapseChildren: true)
          
          if let proxyProject: ProjectTreeNode = selectedProject
          {
            self.projectOutlineView?.makeItemVisible(item: proxyProject)
            if let row = self.projectOutlineView?.row(forItem: proxyProject)
            {
              self.projectOutlineView?.scrollRowToVisible(row)
            }
          }
          self.observeNotifications = storedObservedNotifications
        }
      }
    }
  }
  
  lazy var projectQueue: FKOperationQueue = {
    var queue = FKOperationQueue()
    queue.name = "Project queue"
    queue.qualityOfService = .userInitiated
    queue.maxConcurrentOperationCount = 8
    return queue
  }()
  
  override func awakeFromNib()
  {
    super.awakeFromNib()
    
    self.projectOutlineView?.doubleAction = #selector(ProjectViewController.projectOutlineViewDoubleClick)
  }
  
  // ViewDidLoad: bounds are not yet set (do not do geometry-related setup here)
  override func viewDidLoad()
  {
    super.viewDidLoad()
    
    self.searchField?.toolTip = "Show Projects with matching names"
    
    // check that it works with strong-references off (for compatibility with 'El Capitan')
    self.projectOutlineView?.stronglyReferencesItems = false
    
    self.reachability = Reachability()
    do
    {
      try self.reachability?.startNotifier()
    }
    catch
    {
      
    }
    
    
    // add viewMaxXMargin: necessary to avoid LAYOUT_CONSTRAINTS_NOT_SATISFIABLE during swiping
    self.view.autoresizingMask = [.height, .width, .maxXMargin]
    
    self.projectOutlineView?.registerForDraggedTypes([NSPasteboardTypeProjectTreeNode,
                                                      NSPasteboardTypeMovie,
                                                      NSPasteboardTypeFrame])
    self.projectOutlineView?.registerForDraggedTypes([NSPasteboard.PasteboardType.fileURL])
    //self.projectOutlineView?.registerForDraggedTypes([NSPasteboard.PasteboardType.filePromise])
    
    
    self.projectOutlineView?.setDraggingSourceOperationMask(.every, forLocal: true)
    self.projectOutlineView?.setDraggingSourceOperationMask(.every, forLocal: false)
    
    // Draw selection in ProjectTableRowView; outline must share the same rect as the blue fill.
    self.projectOutlineView?.selectionHighlightStyle = .none
    self.projectOutlineView?.allowsEmptySelection = false

    
    NotificationCenter.default.addObserver(self, selector: #selector(ProjectViewController.handleIdentityChanged(_:)), name: NSNotification.Name.NSUbiquityIdentityDidChange,
      object: nil)
    
    NotificationCenter.default.addObserver(self, selector: #selector(ProjectViewController.handleIdentityChanged(_:)), name: NSNotification.Name.CKAccountChanged, object: nil)
    
    NotificationCenter.default.addObserver(self, selector: #selector(ProjectViewController.InsertCloudNode(_:)), name: NSNotification.Name(rawValue: NotificationStrings.iCloudAddNodeNotification), object: nil)
    
    NotificationCenter.default.addObserver(self, selector: #selector(ProjectViewController.handleCloudReloadData(_:)), name: NSNotification.Name(rawValue: NotificationStrings.iCloudReloadDataNotification), object: nil)
  }
  
  deinit
  {
    NotificationCenter.default.removeObserver(self)
  }

  func initializeData()
  {
    // load the document library-data
    if let documentData: DocumentData = (self.windowController?.document as? iRASPADocument)?.documentData
    {
      self.loadGalleryDatabase(documentData: documentData)
      self.loadCoREMOFDatabase(documentData: documentData)
      self.loadCoREMOFDDECDatabase(documentData: documentData)
      self.loadCoREMOFASR2019Database(documentData: documentData)
      self.loadCoREMOFFSR2019Database(documentData: documentData)
      self.loadIZADatabase(documentData: documentData)
    }
  }
  
 
  
  @objc func handleNetworkChanged(_ notification: Notification)
  {
    self.reloadData()
  }
  
  @objc func handleCloudReloadData(_ notification: Notification)
  {
    self.reloadData()
  }

  
  @objc func InsertCloudNode(_ notification: Notification)
  {
    guard let parent: ProjectTreeNode = notification.userInfo?["parent"] as? ProjectTreeNode else { return }
    if let document: iRASPADocument = windowController?.document as? iRASPADocument,
       parent.isDescendantOfNode(document.documentData.cloudRootNode)
    {
      if !filterContent, let index: Int = notification.userInfo?["index"] as? Int
      {
        self.projectOutlineView?.insertItems(at: IndexSet(integer: index), inParent: parent, withAnimation: .slideRight)
      }
      else
      {
        document.documentData.projectData.updateFilteredNodes()
        self.projectOutlineView?.reloadData()
      }
    }
  }
  
  @objc func handleIdentityChanged(_ notification: Notification)
  {
    let fileManager = FileManager()
    
    if let _ = fileManager.ubiquityIdentityToken
    {
      LogQueue.shared.info(destination: self.windowController, message: "User had logged in into iCloud")
    }
    else
    {
      LogQueue.shared.info(destination: self.windowController, message: "User has logged out of iCloud")
    }
    
  }
  
  // called when the project-view tab is selected
  override func viewWillAppear()
  {
    super.viewWillAppear()
    
    NotificationCenter.default.addObserver(self, selector: #selector(ProjectViewController.handleNetworkChanged(_:)), name: ReachabilityChangedNotification, object: self.reachability)
        
    // reload before the view will appear for the switch between tabs to show the up-to-date data in the transition
    // load all data for the project-views
    self.reloadData()
    
    self.reloadSelection()
    
    self.setDetailViewController()
  }
  
  
  override func viewDidAppear()
  {
    super.viewDidAppear()
    
    // for a NSOutlineView in SourceList-style, a reloadData must be done when on-screen
    // resulting artificts from not doing this: lost selection when resigning first-responder (e.g. import file)
    self.reloadData()
    DispatchQueue.main.async(execute: { [weak self] in
      self?.reloadSelection()
    })
  }
  
  
  override func viewWillDisappear()
  {
    super.viewWillDisappear()
    
    NotificationCenter.default.removeObserver(self, name: ReachabilityChangedNotification, object: self.reachability)
  }
  
  // MARK: Utility
  // =====================================================================
  
  func restoreExpandedState(nodes: [ProjectTreeNode])
  {
    for node in nodes
    {
      if node.isExpanded
      {
        self.projectOutlineView?.expandItem(node)
      }
      else
      {
        self.projectOutlineView?.collapseItem(node)
      }
      restoreExpandedState(nodes: node.childNodes)
    }
  }
  
  
  func connectedToNetwork() -> Bool
  {
    return self.reachability?.isReachable ?? false
  }
  
  
  
  
  

  func IndexSetForSelection(_ nodes: [ProjectTreeNode]) -> IndexSet
  {
    let set: NSMutableIndexSet = NSMutableIndexSet()
    for node in nodes
    {
      if let row: Int = self.projectOutlineView?.row(forItem: node)
      {
        set.add(row)
      }
    }
    return set as IndexSet
  }
  
  var indexPathForInsertion: IndexPath
  {
    if let documentData: DocumentData = (self.windowController?.document as? iRASPADocument)?.documentData,
      let indexSet: IndexSet = self.projectOutlineView?.selectedRowIndexes,
      let beginRow: Int = self.projectOutlineView?.row(forItem: documentData.projectRootNode),
      let endRow: Int = self.projectOutlineView?.row(forItem: documentData.cloudRootNode)
    {
      let defaultInsertionIndexPath: IndexPath = documentData.projectRootNode.indexPath
      let projectRange: IndexSet = indexSet.intersection(IndexSet(beginRow..<endRow))
      if let firstRow: Int = projectRange.first,
         let item: ProjectTreeNode = self.projectOutlineView?.item(atRow: firstRow) as? ProjectTreeNode
      {
        return item.indexPath
      }
      return defaultInsertionIndexPath
    }
    return IndexPath()
  }
  
  var firstRowOfProjectSelection: Int?
  {
    if let documentData: DocumentData = (self.windowController?.document as? iRASPADocument)?.documentData,
      let indexSet: IndexSet = self.projectOutlineView?.selectedRowIndexes,
      let beginRow: Int = self.projectOutlineView?.row(forItem: documentData.projectRootNode),
      let endRow: Int = self.projectOutlineView?.row(forItem: documentData.cloudRootNode)
    {
      let projectRange: IndexSet = indexSet.intersection(IndexSet(beginRow..<endRow))
      return projectRange.first
    }
    return nil
  }
  
  
  // MARK: keyboard handling
  // =====================================================================
  
  
  override func keyDown(with theEvent: NSEvent)
  {
    self.interpretKeyEvents([theEvent])
    super.keyDown(with: theEvent)
  }
  
  override func cancelOperation(_ sender: Any?)
  {
    self.windowController?.detailTabViewController?.cancelOperation(sender)
  }
  
  // shift-option-up
  override func moveParagraphBackwardAndModifySelection(_ sender: Any?)
  {
    self.windowController?.detailTabViewController?.moveParagraphBackwardAndModifySelection(sender)
  }
  
  // shift-option-down
  override func moveParagraphForwardAndModifySelection(_ sender: Any?)
  {
    self.windowController?.detailTabViewController?.moveParagraphForwardAndModifySelection(sender)
  }
  
  // shift-option-left
  override func moveWordLeftAndModifySelection(_ sender: Any?)
  {
    self.windowController?.detailTabViewController?.moveWordLeftAndModifySelection(sender)
  }
  
  // shift-option-right
  override func moveWordRightAndModifySelection(_ sender: Any?)
  {
    self.windowController?.detailTabViewController?.moveWordRightAndModifySelection(sender)
  }
  
  override func deleteBackward(_ sender: Any?)
  {
    deleteSelection()
  }
  
 
  override func deleteForward(_ sender: Any?)
  {
    deleteSelection()
  }

  
 
  // MARK: Import data
  // =====================================================================
  
  @IBAction func cancelImport(sender: NSButton)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument,
       let superview = sender.superview,
       let row: Int = self.projectOutlineView?.row(for: superview), row >= 0
    {
      if let projectTreeNode: ProjectTreeNode = self.projectOutlineView?.item(atRow: row) as? ProjectTreeNode
      {
        let treeController: ProjectTreeController = document.documentData.projectData
        let fromItem: Any? = self.projectOutlineView?.parent(forItem: projectTreeNode)
        let childIndex: Int = self.projectOutlineView?.childIndex(forItem: projectTreeNode) ?? -1
      
        projectTreeNode.importOperation?.cancel()
        treeController.removeNode(projectTreeNode)
        
        if filterContent
        {
          treeController.updateFilteredNodes()
          self.projectOutlineView?.reloadData()
          self.projectOutlineView?.expandItem(nil, expandChildren: true)
          self.reloadSelection()
        }
        else if childIndex >= 0
        {
          self.projectOutlineView?.beginUpdates()
          self.projectOutlineView?.removeItems(at: IndexSet(integer: childIndex), inParent: fromItem, withAnimation: .slideLeft)
          self.projectOutlineView?.endUpdates()
        }
        self.windowController?.masterTabViewController?.reloadAllProjectLists(excluding: self)
      }
    }
  }
  
  func panel(_ sender: Any, shouldEnable url: URL) -> Bool
  {
    if url.hasDirectoryPath
    {
      return true
    }
    
    if #available(OSX 11.0, *)
    {
      if let resourceValues = try? url.resourceValues(forKeys: [.contentTypeKey]),
         let type = resourceValues.contentType
      {
        if type.conforms(to: .cif)
        {
          return true
        }
        if type.conforms(to: .pdb)
        {
          return true
        }
        if type.conforms(to: .xyz)
        {
          return true
        }
        if type.conforms(to: .vtk)
        {
          return true
        }
        if type.conforms(to: .cube)
        {
          return true
        }
      }
    }
    else
    {
      if let resourceValues = try? url.resourceValues(forKeys: [.typeIdentifierKey]),
         let type = resourceValues.typeIdentifier
      {
        if UTTypeConformsTo(type as CFString, typeCIF)
        {
          return true
        }
        if UTTypeConformsTo(type as CFString, typePDB)
        {
          return true
        }
        if UTTypeConformsTo(type as CFString, typeXYZ)
        {
          return true
        }
        if UTTypeConformsTo(type as CFString, typeVTK)
        {
          return true
        }
        if UTTypeConformsTo(type as CFString, typeGAUSSIANCUBE)
        {
          return true
        }
      }
    }
    
    let ext: String = url.pathExtension.uppercased()
    if ext == "CIF" || ext == "MMCIF" || ext == "PDB" || ext == "XYZ" || ext == "VTK" || ext == "CUBE"
    {
      return true
    }
    
    if url.pathExtension.isEmpty &&
      (url.lastPathComponent.uppercased() == "POSCAR" ||
       url.lastPathComponent.uppercased() == "CONTCAR" ||
       url.lastPathComponent.uppercased() == "CHGCAR" ||
       url.lastPathComponent.uppercased() == "LOCPOT" ||
       url.lastPathComponent.uppercased() == "ELFCAR" ||
       url.lastPathComponent.uppercased() == "XDATCAR")
    {
      return true
    }
    
    return false
  }
  
  
  func importFileOpenPanel()
  {
    let importAccessoryViewController: ImportAccessoryViewController = ImportAccessoryViewController(nibName: "ImportAccessoryViewController", bundle: Bundle.main)
     
     let openPanel: NSOpenPanel = NSOpenPanel()
    
     openPanel.accessoryView = importAccessoryViewController.view
     openPanel.isAccessoryViewDisclosed = true
     openPanel.allowsMultipleSelection = true
     openPanel.canChooseDirectories = false
     
     openPanel.delegate = self
     openPanel.canChooseFiles = true
     openPanel.allowedFileTypes = nil
     
     openPanel.begin { (result) -> Void in
       if result == NSApplication.ModalResponse.OK
       {
         if let onlyAsymmetricUnitButton: NSButton = importAccessoryViewController.proteinsOnlyAsymmetricUnit,
            let asMoleculeButton: NSButton = importAccessoryViewController.importAsMolecule
         {
           let onlyAsymmetricUnit: Bool = onlyAsymmetricUnitButton.state == NSControl.StateValue.on
           let asMolecule: Bool = asMoleculeButton.state == NSControl.StateValue.on
           let separatePolymerChains: Bool = importAccessoryViewController.separatePolymerChains?.state == NSControl.StateValue.on
         
           self.importStructureFiles(openPanel.urls as [URL],
                                     importType: importAccessoryViewController.importType,
                                     onlyAsymmetricUnit: onlyAsymmetricUnit,
                                     asMolecule: asMolecule,
                                     separatePolymerChains: separatePolymerChains)
         }
       }
     }
  }
  
  func importStructureFiles(_ URLs: [URL],
                            importType: SKParser.ImportType,
                            onlyAsymmetricUnit: Bool,
                            asMolecule: Bool,
                            separatePolymerChains: Bool = false)
  {
    guard URLs.count > 0 else {return}
    
    if let document: iRASPADocument = windowController?.document as? iRASPADocument,
       let selectedRow: Int = self.projectOutlineView?.selectedRow
    {
      let treeController: ProjectTreeController = document.documentData.projectData
      
      var index = selectedRow
      var toItem: ProjectTreeNode? = nil
      
    
      if index < 0
      {
        toItem = document.documentData.projectLocalRootNode
        index=0
      }
      else
      {
        if let node: ProjectTreeNode = self.projectOutlineView?.item(atRow: index) as? ProjectTreeNode,
           node.isDescendantOfNode(document.documentData.projectLocalRootNode), !(node === document.documentData.projectLocalRootNode)
        {
          toItem = node.parentNode
          index = (node.indexPath.last ?? 0) + 1
          
        }
        else
        {
          toItem = document.documentData.projectLocalRootNode
          index = 0
        }
      }
      

      if (importType == .asSeperateProjects)
      {
        // import as separate projects: loop over urls
        if !filterContent
        {
          self.projectOutlineView?.beginUpdates()
        }
        for url: URL in URLs
        {
          let displayName = url.deletingPathExtension().lastPathComponent
          let iraspaproject: iRASPAProject = iRASPAProject(projectType: .material, fileName: UUID().uuidString, nodeType: .leaf, storageType: .local, lazyStatus: .loading)
          iraspaproject.displayName = displayName
          iraspaproject.isEdited = true
          let node: ProjectTreeNode = ProjectTreeNode(displayName: displayName, representedObject: iraspaproject)
          let projectData: ProjectTreeController = document.documentData.projectData
          
          do
          {
            let operation = try ImportProjectOperation(projectTreeNode: node, outlineView: self.projectOutlineView, treeController: projectData, colorSets: document.colorSets, forceFieldSets: document.forceFieldSets, urls: [url], onlyAsymmetricUnit: onlyAsymmetricUnit, asMolecule: asMolecule, separatePolymerChains: separatePolymerChains, asMovie: false)
            node.importOperation = operation
            projectData.insertNode(node, inItem: toItem, atIndex: index)
            if !filterContent
            {
              self.projectOutlineView?.insertItems(at: IndexSet(integer: index), inParent: toItem, withAnimation: .slideRight)
            }
            windowController?.projectConcurrentQueue.addOperation(operation)
            index = index + 1
          }
          catch let error
          {
            LogQueue.shared.warning(destination: windowController, message: "\(error.localizedDescription)")
          }
        }
        if !filterContent
        {
          self.projectOutlineView?.endUpdates()
        }
      }
      else
      {
        let displayName = URLs[0].deletingPathExtension().lastPathComponent
        let iraspaproject: iRASPAProject = iRASPAProject.init(projectType: .material, fileName: UUID().uuidString, nodeType: .leaf, storageType: .local, lazyStatus: .loading)
        iraspaproject.isEdited = true
        let node: ProjectTreeNode = ProjectTreeNode(displayName: displayName, representedObject: iraspaproject)
        let projectData: ProjectTreeController = document.documentData.projectData

        do
        {
          let operation = try ImportProjectOperation(projectTreeNode: node, outlineView: self.projectOutlineView, treeController: projectData, colorSets: document.colorSets, forceFieldSets: document.forceFieldSets, urls: URLs, onlyAsymmetricUnit: onlyAsymmetricUnit, asMolecule: asMolecule, separatePolymerChains: separatePolymerChains, asMovie: importType == SKParser.ImportType.asMovieFrames)
          node.importOperation = operation
          projectData.insertNode(node, inItem: toItem, atIndex: index)
          if !filterContent
          {
            self.projectOutlineView?.insertItems(at: IndexSet(integer: index), inParent: toItem, withAnimation: .slideRight)
          }
          windowController?.projectConcurrentQueue.addOperation(operation)
        }
        catch let error
        {
          LogQueue.shared.warning(destination: windowController, message: "\(error.localizedDescription)")
        }
      }
    
      if (filterContent)
      {
        treeController.updateFilteredNodes()
        self.projectOutlineView?.reloadData()
        self.projectOutlineView?.expandItem(nil, expandChildren: true)
        self.reloadSelection()
      }
      self.windowController?.masterTabViewController?.reloadAllProjectLists(excluding: self)
      
      self.windowController?.document?.updateChangeCount(.changeDone)
      
      // reload, e.g. for updating the directory-viewer
      self.windowController?.detailTabViewController?.reloadData()
    }
  }
  
  
  // MARK: NSOutlineView required datasource methods
  // =====================================================================
  
  
  // Returns the number of child items encompassed by a given item
  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let projectViewController: ProjectTreeController = document.documentData.projectData
      // return count of root-items (dictionary 'contents' with parent is one of "LIBRARY", "PROJECTS", "ICLOUD PUBLIC", "CLUSTERS")
      // when asked for root
      if(item==nil)
      {
        return projectViewController.rootNodes.count
      }
    }
    
    // check if the item is a ProjectTreeNode
    if let node: ProjectTreeNode = item as? ProjectTreeNode
    {
      return node.filteredAndSortedNodes.filter{$0.matchesFilter}.count
    }
    
    return 0
  }
  
  
  // Returns the child item at the specified index of a given item
  func outlineView(_ outlineView: NSOutlineView, child index: Int,ofItem item: Any?) -> Any
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let projectViewController: ProjectTreeController = document.documentData.projectData
      // return root-items (dictionaries with parent is one of "LIBRARY", "PROJECTS", "ICLOUD PUBLIC", "CLUSTERS") when asked for root
      if item == nil,
         index < projectViewController.rootNodes.count
      {
        return projectViewController.rootNodes[index]
      }
    
      // check if the item is an ProjectTreeNode
      if let node: ProjectTreeNode = item as? ProjectTreeNode
      {
        let nodes = node.filteredAndSortedNodes.filter{$0.matchesFilter}
        if index < nodes.count
        {
          return nodes[index]
        }
      }
    }
    return 0
  }
  
  
  func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool
  {
    // the top-level items are of type Dictionary<String, String>
    if let document: iRASPADocument = windowController?.document as? iRASPADocument,
      let projectNode: ProjectTreeNode = item as? ProjectTreeNode
    {
      let projectTreeController: ProjectTreeController = document.documentData.projectData
      if projectTreeController.rootNodes.contains(projectNode)
      {
        return true
      }
    }
    
    return false
  }

  
  
  func outlineView(_ outlineView: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool
  {
    if let _: Dictionary<NSString, NSString> = item as? Dictionary<NSString, NSString>
    {
      return false
    }
    
    if let projectNode : ProjectTreeNode = item as? ProjectTreeNode
    {
      if let document: iRASPADocument = windowController?.document as? iRASPADocument
      {
        let projectTreeController: ProjectTreeController = document.documentData.projectData
        if projectTreeController.isRootNode(projectNode)
        {
          return false
        }
      }
      return true
    }
    
   
    return true
  }
 
  
  // Returns a Boolean value that indicates whether the a given item is expandable
  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool
  {

    if let node: ProjectTreeNode = item as? ProjectTreeNode
    {
      return node.representedObject.isProjectGroup
    }
  
    return false
  }
    
  func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView?
  {
    if let node: ProjectTreeNode  = item as? ProjectTreeNode,
      let view: NSTableCellView = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "projectViewRoot"), owner: self) as? NSTableCellView,
      let document: iRASPADocument = self.windowController?.currentDocument,
       document.documentData.projectData.rootNodes.contains(node)
    {
      view.textField?.stringValue = node.displayName
      (view.textField as? TableListNameTextField)?.endRenaming()
            
      // Bug: after a few drag and drops the system draws the GroupItem wrong
      // Work around: draw like GroupItem
      view.textField?.font = .boldSystemFont(ofSize: 10.85)
      view.textField?.textColor = .lightGray
      view.toolTip = readOnlyLibraryTooltip(for: node, document: document)
      return view
    }
    
    if let node: ProjectTreeNode  = item as? ProjectTreeNode,
       let view: ProjectTableCellView = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "projectView"), owner: self) as? ProjectTableCellView
    {
      (view.textField as? TableListNameTextField)?.endRenaming()
      view.textField?.stringValue = node.displayName
      (view.imageView as? TableImageViewIcon)?.image = node.infoPanelIcon
      
      view.setImportProgressVisible(node.showsImportProgress)
      
      view.textField?.textColor = nil
      
      if let document: iRASPADocument = self.windowController?.currentDocument
      {
        let readOnly = isReadOnlyLibraryNode(node, document: document)
        view.configureReadOnly(readOnly, toolTip: readOnly ? readOnlyLibraryTooltip(for: node, document: document) : nil)
      }
      else
      {
        view.configureReadOnly(false, toolTip: nil)
      }
      
      if let documentData: DocumentData = self.windowController?.currentDocument?.documentData,
        node.isDescendantOfNode(documentData.cloudRootNode)
      {
        if !self.connectedToNetwork()
        {
          view.textField?.textColor = NSColor.gray
        }
      }
      
      if node.representedObject.lazyStatus == .error
      {
        view.textField?.textColor = NSColor.red
      }
      
      let row = outlineView.row(forItem: node)
      let isSelectedInOutline = row >= 0 && outlineView.selectedRowIndexes.contains(row)
      let isSelectedInModel = (self.windowController?.document as? iRASPADocument).map {
        $0.documentData.projectData.selectedTreeNodes.contains(node)
      } ?? false
      if isSelectedInOutline || isSelectedInModel
      {
        view.backgroundStyle = .emphasized
      }
      else
      {
        view.backgroundStyle = .normal
      }
      
      view.syncSelectionAppearance(for: view.backgroundStyle)
      
      return view
    }
    
    return nil
  }
  
  func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument,
      let projectNode: ProjectTreeNode = item as? ProjectTreeNode
    {
      let projectTreeController: ProjectTreeController = document.documentData.projectData
      if projectTreeController.rootNodes.contains(projectNode)
      {
        return 22.0
      }
    }
    return 18.0
  }
  
  // MARK: Row-views
  // =====================================================================
  
  func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView?
  {
    if let rowView: ProjectTableRowView = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "projectTableRowView"), owner: self) as? ProjectTableRowView,
      let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      if let node = item as? ProjectTreeNode
      {
        rowView.isImplicitelySelected = node.isImplicitelySelected
        let row = outlineView.row(forItem: item)
        if row >= 0
        {
          syncProjectRowViewHighlight(rowView, row: row, outlineView: outlineView, treeController: document.documentData.projectData)
        }
      }
      return rowView
    }

    return nil
  }
  
  func outlineView(_ outlineView: NSOutlineView, didAdd rowView: NSTableRowView, forRow row: Int)
  {
    if let rowView = rowView as? ProjectTableRowView,
       let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      if let item: ProjectTreeNode = outlineView.item(atRow: row) as? ProjectTreeNode
      {
        rowView.isImplicitelySelected = item.isImplicitelySelected
      }
      syncProjectRowViewHighlight(rowView, row: row, outlineView: outlineView, treeController: document.documentData.projectData)
    }
  }
  
  func outlineView(_ outlineView: NSOutlineView, didRemove rowView: NSTableRowView, forRow row: Int)
  {
    if (row<0)
    {
      (rowView as? ProjectTableRowView)?.isSelected = false
      (rowView as? ProjectTableRowView)?.secondaryHighlighted = false
      
      (rowView as? ProjectTableRowView)?.isImplicitelySelected = false
    }
  }
  
 
  
  // MARK: NSOutlineView methods for adding and removing projects
  // =====================================================================
  
  func addNode(_ treeNode: ProjectTreeNode, inItem: ProjectTreeNode?, atIndex: Int, animationOptions: NSTableView.AnimationOptions = [.slideRight], reloadSelection: Bool = true)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let projectData: ProjectTreeController = document.documentData.projectData
      let targetChildrenCount: Int = (inItem?.childNodes.count ?? projectData.rootNodes.count)
      let clampedIndex: Int = min(max(0, atIndex), targetChildrenCount)
      
      if let undoManager = document.undoManager
      {
        undoManager.registerUndo(withTarget: self, handler: {$0.removeNode(treeNode, fromItem: inItem, atIndex: clampedIndex)})
        if !undoManager.isUndoing
        {
          undoManager.setActionName(NSLocalizedString("Add Projects", comment: ""))
        }
      }
      
      let previousObserve: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = previousObserve }
      
      projectData.insertNode(treeNode, inItem: inItem, atIndex: clampedIndex)
      
      if filterContent
      {
        projectData.updateFilteredNodes()
        self.projectOutlineView?.reloadData()
        self.projectOutlineView?.expandItem(nil, expandChildren: true)
      }
      else
      {
        self.projectOutlineView?.insertItems(at: IndexSet(integer: clampedIndex), inParent: inItem, withAnimation: animationOptions)
      }
      
      if reloadSelection
      {
        self.reloadSelection()
      }
      self.windowController?.detailTabViewController?.directoryViewController?.reloadData()
      self.windowController?.masterTabViewController?.reloadAllProjectLists(excluding: self)
    }
  }
  
  func addCloudNode(_ node: ProjectTreeNode, parent: ProjectTreeNode)
  {
    let index: Int = parent.childNodes.binarySearch{ $0.displayName.lowercased() < node.displayName.lowercased() }
    node.owner = CKCurrentUserDefaultName
    node.isEditable = false
    self.addCloudNode(node, inItem: parent, atIndex: index)
  }
  
  func addCloudNode(_ treeNode: ProjectTreeNode, inItem: ProjectTreeNode?, atIndex: Int)
  {
    let siblingCount: Int = inItem?.childNodes.count ?? Cloud.shared.projectData.rootNodes.count
    let clampedIndex: Int = min(max(0, atIndex), siblingCount)
    if let undoManager = (windowController?.document as? iRASPADocument)?.undoManager
    {
      undoManager.registerUndo(withTarget: self, handler: {$0.removeCloudNode(treeNode, fromItem: inItem, atIndex: clampedIndex)})
      if !undoManager.isUndoing
      {
        undoManager.setActionName(NSLocalizedString("Add Projects", comment: ""))
      }
    }
    Cloud.shared.projectData.insertNode(treeNode, inItem: inItem, atIndex: clampedIndex)
    
    let operation = SaveProjectToCloudOperation(proxyProjects: [treeNode], parentNode: inItem)
    Cloud.shared.cloudQueue.addOperation(operation)
      
    if !filterContent
    {
      self.projectOutlineView?.insertItems(at: IndexSet(integer: clampedIndex), inParent: inItem, withAnimation: .slideRight)
    }
    else
    {
      Cloud.shared.projectData.updateFilteredNodes()
      self.projectOutlineView?.reloadData()
    }
    self.windowController?.masterTabViewController?.reloadAllProjectLists(excluding: self)
  }

  func removeNode(_ node: ProjectTreeNode, fromItem: ProjectTreeNode?, atIndex: Int, animationOptions: NSTableView.AnimationOptions = [.slideLeft, .effectFade])
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let actualParent: ProjectTreeNode? = node.parentNode
      let lastIndex: Int = node.indexPath.last ?? atIndex
      
      if let undoManager = document.undoManager
      {
        undoManager.registerUndo(withTarget: self, handler: {$0.addNode(node, inItem: actualParent, atIndex: lastIndex)})
        if !undoManager.isUndoing
        {
          undoManager.setActionName(NSLocalizedString("Remove Projects", comment: ""))
        }
      }
      
      let projectData: ProjectTreeController = document.documentData.projectData
      let removedSubtree: Set<ProjectTreeNode> = Set(node.flattenedNodes())
      let removedSelectedPrimary: Bool = {
        guard let selected = projectData.selectedTreeNode else { return false }
        return removedSubtree.contains(selected)
      }()
      
      node.unwrapLazyLocalPresentedObjectIfNeeded()
      
      let previousObserve: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = previousObserve }
      
      projectData.removeNode(node)
      projectData.selectedTreeNodes.subtract(removedSubtree)
      if removedSelectedPrimary
      {
        projectData.selectedTreeNode = projectData.selectedTreeNodes.first
      }
      
      if filterContent
      {
        projectData.updateFilteredNodes()
        self.projectOutlineView?.reloadData()
        self.projectOutlineView?.expandItem(nil, expandChildren: true)
      }
      else
      {
        self.projectOutlineView?.removeItems(at: IndexSet(integer: lastIndex), inParent: actualParent, withAnimation: animationOptions)
      }
      
      self.reloadSelection()
      if removedSelectedPrimary
      {
        self.switchToCurrentProject()
      }
      self.windowController?.detailTabViewController?.directoryViewController?.reloadData()
      self.windowController?.masterTabViewController?.reloadAllProjectLists(excluding: self)
    }
  }
  
  func removeCloudNode(_ node: ProjectTreeNode, fromItem: ProjectTreeNode?, atIndex: Int)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let actualParent: ProjectTreeNode? = node.parentNode
      let lastIndex: Int = node.indexPath.last ?? atIndex
      if let undoManager = document.undoManager
      {
        undoManager.registerUndo(withTarget: self, handler: {$0.addCloudNode(node, inItem: actualParent, atIndex: lastIndex)})
        if !undoManager.isUndoing
        {
          undoManager.setActionName(NSLocalizedString("Remove Projects", comment: ""))
        }
      }
      
      Cloud.shared.projectData.removeNode(node)
      
      if !filterContent
      {
        self.projectOutlineView?.removeItems(at: IndexSet(integer: lastIndex), inParent: actualParent, withAnimation: .slideLeft)
      }
      else
      {
        Cloud.shared.projectData.updateFilteredNodes()
        self.projectOutlineView?.reloadData()
      }
      self.windowController?.masterTabViewController?.reloadAllProjectLists(excluding: self)
    }
  }
  
  @IBAction func removeProject(_ sender: NSButton)
  {
    deleteSelection()
  }
  

  
  func moveNode(_ node: ProjectTreeNode, toItem: ProjectTreeNode?, childIndex: Int)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let nodeIndexPath: IndexPath = node.indexPath
      let lastIndex: Int = nodeIndexPath.last ?? 0
      let fromItem: ProjectTreeNode? = node.parentNode
    
      if let undoManager = document.undoManager
      {
        if !undoManager.isUndoing
        {
          undoManager.setActionName(NSLocalizedString("Reorder Projects", comment: ""))
        }
        undoManager.registerUndo(withTarget: self, handler: {$0.moveNode(node, toItem: fromItem, childIndex: lastIndex)})
      }
      
      let projectData: ProjectTreeController = document.documentData.projectData
      
      let previousObserve: Bool = self.observeNotifications
      self.observeNotifications = false
      defer { self.observeNotifications = previousObserve }
      
      // remove old node
      projectData.removeNodeAtArrangedObjectIndexPath(nodeIndexPath)
      
      if !filterContent
      {
        self.projectOutlineView?.removeItems(at: IndexSet(integer: lastIndex), inParent: fromItem, withAnimation: [])
      }
      
      // insert new node
      let targetChildrenCount: Int = (toItem?.childNodes.count ?? projectData.rootNodes.count)
      let clampedIndex: Int = min(max(0, childIndex), targetChildrenCount)
      projectData.insertNode(node, inItem: toItem, atIndex: clampedIndex)
      projectData.updateImplicitlySelected()
      
      if filterContent
      {
        projectData.updateFilteredNodes()
        self.projectOutlineView?.reloadData()
        self.projectOutlineView?.expandItem(nil, expandChildren: true)
      }
      else
      {
        self.projectOutlineView?.insertItems(at: IndexSet(integer: clampedIndex), inParent: toItem, withAnimation: [.effectGap])
      }
      
      self.reloadSelection()
      self.windowController?.detailTabViewController?.directoryViewController?.reloadData()
      self.windowController?.masterTabViewController?.reloadAllProjectLists(excluding: self)
    }
  }

  func moveCloudNode(_ node: ProjectTreeNode, toItem: ProjectTreeNode?, childIndex: Int)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let nodeIndexPath: IndexPath = node.indexPath
      let lastIndex: Int = nodeIndexPath.last ?? 0
      let fromItem: ProjectTreeNode? = node.parentNode
      
      if let undoManager = document.undoManager
      {
        if !undoManager.isUndoing
        {
          undoManager.setActionName(NSLocalizedString("Reorder Projects", comment: ""))
        }
        undoManager.registerUndo(withTarget: self, handler: {$0.moveCloudNode(node, toItem: fromItem, childIndex: lastIndex)})
      }
      
      // remove old node
      Cloud.shared.projectData.removeNodeAtArrangedObjectIndexPath(nodeIndexPath)
      
      if (!filterContent)
      {
        self.projectOutlineView?.removeItems(at: IndexSet(integer: lastIndex), inParent: fromItem, withAnimation: NSTableView.AnimationOptions())
      }
      
      // insert new node
      let targetChildrenCount: Int = toItem?.childNodes.count ?? Cloud.shared.projectData.rootNodes.count
      let clampedIndex: Int = min(max(0, childIndex), targetChildrenCount)
      Cloud.shared.projectData.insertNode(node, inItem: toItem, atIndex: clampedIndex)
      
      if (!filterContent)
      {
        self.projectOutlineView?.insertItems(at: IndexSet(integer: clampedIndex), inParent: toItem, withAnimation: .effectGap)
      }
      else
      {
        Cloud.shared.projectData.updateFilteredNodes()
        self.projectOutlineView?.reloadData()
      }
      self.windowController?.masterTabViewController?.reloadAllProjectLists(excluding: self)
    }
  }


 

  // MARK: NSOutlineView required delegate methods for drag&drop
  // =====================================================================
  
  
  
  // enable the outlineView to be an NSDraggingSource that supports dragging multiple items.
  // Returns a custom object that implements NSPasteboardWriting protocol (or simply use NSPasteboardItem).
  // so here we return ProjectTreeNode which means ProjectTreeNode is put on the pastboard
  
 
  // Called from 'canDrag', the first method in a drag. Sets the nodes that need to be dragged, i.e. the local root-nodes for the various subtrees of the selection
  func dragItems(_ outlineView: NSOutlineView, item: ProjectTreeNode?) -> [ProjectTreeNode]
  {
    if let projectTreeController: ProjectTreeController = (windowController?.document as? iRASPADocument)?.documentData.projectData
    {
      var selection: Set<ProjectTreeNode> = projectTreeController.selectedTreeNodes
      if let item = item
      {
        selection.insert(item)
      }
      return projectTreeController.findLocalRootsOfSelectedSubTrees(selection: selection)
    }
    return []
  }
  
  func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting?
  {
    if let localRootsOfSelectedNodes = self.projectOutlineView?.localRootsOfSelectedNodes,
       let node: ProjectTreeNode = item as? ProjectTreeNode,
       localRootsOfSelectedNodes.contains(node)
    {
      return node
    }
    
    return EmptyPasteboardItem()
  }
  
  
  // Required: Implement this method know when the given dragging session is about to begin and potentially modify the dragging session.
  // draggedItems: A array of items to be dragged, excluding items for which outlineView:pasteboardWriterForItem: returns nil.
  func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forItems draggedItems: [Any])
  {
    // store the dragged-node locally
    self.draggedNodes=draggedItems as? [ProjectTreeNode] ?? []
    
    let location: NSPoint = session.draggingLocation
    let numberOfDragItems: Int = self.draggedNodes.count
    session.enumerateDraggingItems(options: [], for: nil, classes: [NSPasteboardItem.self], searchOptions: [:], using: { (draggingItem, index, stop) in
      
      let frame = draggingItem.draggingFrame
      let size: NSSize = frame.size
      let height: CGFloat = outlineView.rowHeight
      draggingItem.draggingFrame = NSMakeRect(location.x - 0.5 * size.width, location.y - height * CGFloat(index) + (CGFloat(numberOfDragItems) - 1.5) * height, size.width , size.height)
    })
  }

  // Optional: You can implement this optional delegate method to know when the dragging source operation ended at a specific location,
  //           such as the trash (by checking for an operation of NSDragOperationDelete).
  func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation)
  {
    
    // check whether dragged to trashcan
    if operation == NSDragOperation.delete
    {
      let editableNodes: [ProjectTreeNode] = self.draggedNodes
        .filter { $0.isEditable }
        .sorted { $0.indexPath > $1.indexPath }
      if !editableNodes.isEmpty
      {
        self.projectOutlineView?.beginUpdates()
        editableNodes.forEach { node in
          if let index: Int = node.indexPath.last
          {
            self.removeNode(node, fromItem: node.parentNode, atIndex: index)
          }
        }
        self.projectOutlineView?.endUpdates()
      }
    }
    self.draggedNodes = []
  }
  
  // Optional: Based on the mouse position, the outline view will suggest a proposed drop location. The data source may “retarget” a drop if desired by calling
  // setDropItem:dropChildIndex: and returning something other than NSDragOperationNone. You may choose to retarget for various reasons (for example, for
  // better visual feedback when inserting into a sorted position).
  public func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation
  {
    // can not drag a parent into its descendent
    if let document: iRASPADocument = windowController?.document as? iRASPADocument,
       let parentProjectTreeNode = item as? ProjectTreeNode
    {
      let projectController: ProjectTreeController = document.documentData.projectData
      
     
      // A 'drop on' is not allowed on anything but a ProjectGroup
      if index == NSOutlineViewDropOnItemIndex, !(parentProjectTreeNode.representedObject.isProjectGroup)
      {
        return []
      }
      
      // disallow dragging projects to the directory-trees of 'GALLERY' and 'ICLOUD PUBLIC'
      if parentProjectTreeNode.isDescendantOfNode(document.documentData.galleryRootNode) ||
         parentProjectTreeNode.isDescendantOfNode(document.documentData.cloudRootNode)
      {
        //return .copy
        return []
      }

      // dragging within the same project-outlineView
      if let draggingSource = info.draggingSource as? NSOutlineView, outlineView === draggingSource
      {
        for node: ProjectTreeNode in self.draggedNodes
        {
          // node can not be dragged to a descendant
          if projectController.isDescendantOfNode(parentProjectTreeNode, parentNode: node)
          {
            return []
          }
        }
      
        // a valid target is anything "under" projectLocalRootNode
        if parentProjectTreeNode.isDescendantOfNode(document.documentData.projectLocalRootNode)
        {
          // animate to destination
          info.animatesToDestination = true
          return .move
        }
        return []
      }
      else
      {
        if iRASPAWindowController.dragAndDropConcurrentQueue.operationCount > 0
        {
          return []
        }
        
        // animate to destination
        info.animatesToDestination = true
        
        // a valid target is anything "under" projectLocalRootNode
        if parentProjectTreeNode.isDescendantOfNode(document.documentData.projectLocalRootNode)
        {
          return .copy
        }
        return []
      }
    }
    
    // otherwise dropping not allowed
    return []
  }

  func itemsAreSiblings(_ node: ProjectTreeNode, parentItem: Any?) -> Bool
  {
    if let parentItem: ProjectTreeNode = parentItem as? ProjectTreeNode
    {
      return node.parentNode == parentItem
    }
    
    return false
  }
  
  // The data source should incorporate the data from the dragging pasteboard in the implementation of this method. You can get the data for the drop operation
  // from info using the draggingPasteboard method.
  func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool
  {
    if let draggingSource = info.draggingSource as? NSOutlineView, outlineView === draggingSource
    {
      // drag/drop occured within the same outlineView -> reordering
      return internalDrop(info: info, item: item, index: index)
    }
    else
    {
      // drag/drop occured from another outlineView -> inserting copies
      return externalDrop(info: info, item: item, index: index)
    }
  }
  
  // drag/drop occured within the same outlineView -> reordering
  func internalDrop(info: NSDraggingInfo, item: Any?, index: Int) -> Bool
  {
    var childIndex: Int = index
    var placeholders: [ProjectTreeNode] = []
    
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let projectController: ProjectTreeController = document.documentData.projectData
      let predicate = document.documentData.projectData.filterPredicate
      
      let toItem: ProjectTreeNode? = item as? ProjectTreeNode
      
      if (childIndex == NSOutlineViewDropOnItemIndex)
      {
        self.projectOutlineView?.expandItem(toItem)
        childIndex = 0
      }
      
      // use real child-Index
      childIndex = projectController.filteredChildIndexOfItem(toItem, index: childIndex)
      
      let savedObserveNotifications: Bool = observeNotifications
      self.observeNotifications = false
      
      self.projectOutlineView?.beginUpdates()
      
      let sortedDraggedNodes: [ProjectTreeNode] = self.draggedNodes.sorted { $0.indexPath < $1.indexPath }
      
      for node: ProjectTreeNode in sortedDraggedNodes
      {
        // Moving it from within the same parent -> account for the remove, if it is past the oldIndex
        if (self.itemsAreSiblings(node, parentItem: item))
        {
          // Moving it from within the same parent! Account for the remove, if it is past the oldIndex
          if let oldIndex = node.parentNode?.childNodes.firstIndex(of: node) , childIndex > oldIndex
          {
            childIndex = childIndex - 1 // account for the remove
          }
        }
        
        if node.isDescendantOfNode(document.documentData.galleryRootNode)
        {
          if let placeholder = node.deepCopy
          {
            // give the projects new uuid's
            placeholder.flattenedNodes().forEach { (node) in
              node.isEditable = true
              node.representedObject.fileNameUUID = UUID().uuidString
            }
            
            placeholder.isEditable = true
            placeholder.lockedChildren = false
            placeholder.updateFilteredChildrenRecursively(predicate)
            
            placeholders.append(placeholder)
            
            self.addNode(placeholder, inItem: toItem, atIndex: childIndex, animationOptions:  [.effectGap], reloadSelection: false)
            
            placeholder.parentNode?.updateFilteredChildrenRecursively(predicate)
            placeholder.representedObject.isEdited = true
            
          }
        }
        else if node.isDescendantOfNode(document.documentData.cloudRootNode)
        {
          if let placeholder = node.deepCopy
          {
            // Give the projects new uuid's if loaded, but uuid's are left the same for a lazy cloud project (so that theycan be loaded from the cloud via the uuid)
            placeholder.flattenedNodes().forEach { (node) in
              if node.representedObject.lazyStatus == .loaded
              {
                node.isEditable = true
                node.representedObject.fileNameUUID = UUID().uuidString
              }
            }
            placeholder.isEditable = true
            placeholder.lockedChildren = false
            placeholder.updateFilteredChildrenRecursively(predicate)
            
            placeholders.append(placeholder)
            
            self.addNode(placeholder, inItem: toItem, atIndex: childIndex, animationOptions:  [.effectGap], reloadSelection: false)
            
            placeholder.parentNode?.updateFilteredChildrenRecursively(predicate)
            placeholder.representedObject.isEdited = true
          }
        }
        else
        {
          // Note: uuid's are left the same for a move
          
          placeholders.append(node)
          self.moveNode(node, toItem: toItem, childIndex: childIndex)
        }
        
        childIndex = childIndex + 1
      }
      
      var placeholderIndex: Int = 0
      info.enumerateDraggingItems(options: [], for: self.projectOutlineView, classes: [ProjectTreeNode.self], searchOptions: [:], using: { (draggingItem, index, stop) in
        guard placeholderIndex < placeholders.count else { return }
        let node = placeholders[placeholderIndex]
        placeholderIndex += 1
        if let row: Int = self.projectOutlineView?.row(forItem: node), row>=0,
           let frame: NSRect = self.projectOutlineView?.frameOfCell(atColumn: 0, row: row),
           let height: CGFloat = self.projectOutlineView?.rowHeight
        {
          draggingItem.draggingFrame = NSMakeRect(frame.origin.x, frame.origin.y+height*(CGFloat(placeholderIndex - 1)), frame.width, height)
        }
      })
      
      document.documentData.projectData.updateFilteredNodes()
      document.documentData.projectData.updateImplicitlySelected()
      
      self.projectOutlineView?.endUpdates()
      self.reloadSelection()
      self.observeNotifications = savedObserveNotifications
    }
    return true
  }
  
  // drag/drop occured from another outlineView -> inserting copies
  func externalDrop(info: NSDraggingInfo, item: Any?, index: Int) -> Bool
  {
    var childIndex: Int = index
            
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      var insertionIndex: Int = 0
      
      let projectController: ProjectTreeController = document.documentData.projectData
      
      let toItem: ProjectTreeNode? = item as? ProjectTreeNode
      
      if (childIndex == NSOutlineViewDropOnItemIndex)
      {
        self.projectOutlineView?.expandItem(toItem)
        childIndex = 0
      }
      
      // use real child-Index
      childIndex = projectController.filteredChildIndexOfItem(toItem, index: childIndex)
      
      
      self.projectOutlineView?.beginUpdates()

      info.enumerateDraggingItems(options: [], for: self.projectOutlineView, classes: [ProjectTreeNode.self], searchOptions: [:], using: { (draggingItem , idx, stop)  in
        
        if let item: ProjectTreeNode = draggingItem.item as? ProjectTreeNode
        {
          debugPrint("drag/drop \(item.displayName)")
          self.addNode(item, inItem: toItem, atIndex: childIndex, animationOptions:  [.effectGap], reloadSelection: false)
          
          childIndex += 1
          insertionIndex += 1
        
          // set the draggingframe for all pasteboard-items
          if let height: CGFloat = self.projectOutlineView?.rowHeight,
             let row: Int = self.projectOutlineView?.row(forItem: item), row>=0,
             let frame: NSRect = self.projectOutlineView?.frameOfCell(atColumn: 0, row: row),
             frame.width > 0, height > 0
          {
            // frameOfCell(atColumn:row:) not working in NSOutlineview 'Sourcelist'-style
            draggingItem.draggingFrame = NSMakeRect(frame.origin.x, frame.origin.y + height * CGFloat(insertionIndex - 1), frame.width, height)
          }
        }
      })
      document.documentData.projectData.updateFilteredNodes()
      document.documentData.projectData.updateImplicitlySelected()
      
      self.projectOutlineView?.endUpdates()
      self.reloadSelection()
    }
    
    return true
  }

  
  
  // NOTE: only used for drag&drop (not copy&paste) and not called when the item is an NSPasteboardItemDataProvider
  func outlineView(_ outlineView: NSOutlineView, namesOfPromisedFilesDroppedAtDestination dropDestination: URL, forDraggedItems items: [Any]) -> [String]
  {
    for node in self.draggedNodes
    {
      if let data: Data = node.pasteboardPropertyList(forType: NSPasteboardTypeProjectTreeNode) as? Data,
         let compressedData: Data = data.compress(withAlgorithm: .lzma)
      {
        let pathExtension: String = URL(fileURLWithPath: NSPasteboardTypeProjectTreeNode.rawValue).pathExtension
        let url: URL = dropDestination.appendingPathComponent(node.displayName).appendingPathExtension(pathExtension)
        do
        {
          try compressedData.write(to: url, options: .atomic)
        }
        catch
        {
          
        }
      }
    }
    return self.draggedNodes.map{$0.displayName}
  }

  
  // MARK: methods for reacting to Notifications
  // =====================================================================
  
  func restoreSelectedItems(_ parent: ProjectTreeNode)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let treeController: ProjectTreeController = document.documentData.projectData
      let updatedSelectedIndex: NSMutableIndexSet = NSMutableIndexSet()
      for node in parent.childNodes
      {
        if treeController.selectedTreeNodes.contains(node)
        {
          if let row: Int = self.projectOutlineView?.row(forItem: node), row >= 0
          {
            updatedSelectedIndex.add(row)
          }
        }
      }
      self.projectOutlineView?.selectRowIndexes(updatedSelectedIndex as IndexSet, byExtendingSelection: true)
    }
  }
  
  
  func outlineViewItemWillExpand(_ notification:Notification)
  {
  }
  
  func outlineViewItemDidExpand(_ notification:Notification)
  {
    if let treeNode: ProjectTreeNode = notification.userInfo?["NSObject"] as? ProjectTreeNode
    {
      treeNode.isExpanded = true
    }
  }
  
  func outlineViewItemWillCollapse(_ notification:Notification)
  {
  }
  
  func outlineViewItemDidCollapse(_ notification:Notification)
  {
    if let treeNode: ProjectTreeNode = notification.userInfo?["NSObject"] as? ProjectTreeNode
    {
      treeNode.isExpanded = false
    }
  }
  
  
  
  
  
 
  
  // MARK: Menu validation
  // =====================================================================
  
  
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      if (menuItem.action == #selector(addProjectGroupContextMenu))
      {
        if let row: Int = self.projectOutlineView?.clickedRow, row >= 0
        {
          if let item: ProjectTreeNode = self.projectOutlineView?.item(atRow: row) as? ProjectTreeNode
          {
            return item.isDescendantOfNode(document.documentData.projectLocalRootNode)
          }
          return false
        }
      }
      
      if (menuItem.action == #selector(addStructureProjectContextMenu(_:)))
      {
        if let row: Int = self.projectOutlineView?.clickedRow, row >= 0
        {
          if let item: ProjectTreeNode = self.projectOutlineView?.item(atRow: row) as? ProjectTreeNode
          {
            return item.isDescendantOfNode(document.documentData.projectLocalRootNode)
          }
          return false
        }
      }
      
      if (menuItem.action == #selector(deleteSelectionContextMenu))
      {
        let treeController: ProjectTreeController = document.documentData.projectData
        return treeController.selectedTreeNode != nil || treeController.selectedNodes.count > 0
      }
      
      if (menuItem.action == #selector(ProjectContextMenuStoreSelectionInCloud(_:)))
      {
        let treeController: ProjectTreeController = document.documentData.projectData
        return treeController.selectedTreeNode != nil || treeController.selectedNodes.count > 0
      }
      
      if (menuItem.action == #selector(addStructureProject(_:)))
      {
        return true
      }
      
      if (menuItem.action == #selector(addVASPProject(_:)))
      {
        return true
      }
      
      if (menuItem.action == #selector(addRASPAProject(_:)))
      {
        return true
      }
      
      if (menuItem.action == #selector(copy(_:)))
      {
        return (self.projectOutlineView?.selectedRowIndexes.count ?? 0) > 0
      }
      
      if (menuItem.action == #selector(paste(_:)))
      {
        return iRASPAWindowController.copyAndPasteConcurrentQueue.operationCount == 0
         // NSPasteboard.general.canReadObject(forClasses: [ProjectTreeNode.self], options: [:])
      }
      
      if (menuItem.action == #selector(cut(_:)))
      {
        return (self.projectOutlineView?.selectedRowIndexes.count ?? 0) > 0
      }
      
    }
    return true
  }
  
  
  // MARK: Context Menu
  // =====================================================================
  
  func menuNeedsUpdate(_ menu: NSMenu)
  {
    if let clickRow: Int = self.projectOutlineView?.clickedRow,
      let contextMenu: NSMenu = self.projectContextMenu, menu == contextMenu,
      let menu: NSMenuItem = menu.item(at: 0)
    {
      if let item: ProjectTreeNode = self.projectOutlineView?.item(atRow: clickRow) as? ProjectTreeNode
      {
        menu.title = "You clicked on: \(item.displayName)"
        menu.isEnabled = true
      }
      else
      {
        menu.title = "You didn't click on any rows..."
        menu.isEnabled = false
      }
    }
  }
  
  @IBAction func deleteSelectionContextMenu(_ sender: NSMenuItem)
  {
    self.deleteSelection()
  }
  
  @IBAction func addProjectGroupContextMenu(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      var index=self.projectOutlineView?.clickedRow ?? -1
      var toItem: ProjectTreeNode? = nil
      
      
      if index < 0
      {
        toItem = document.documentData.projectLocalRootNode
        index=0
      }
      else
      {
        if let node: ProjectTreeNode = self.projectOutlineView?.item(atRow: index) as? ProjectTreeNode,
           node.isDescendantOfNode(document.documentData.projectLocalRootNode)
        {
          if node.representedObject.isProjectGroup
          {
            toItem = node
            index = 0
          }
          else
          {
            toItem = node.parentNode
            index = (node.indexPath.last ?? 0) + 1
          }
        }
        else
        {
          toItem = document.documentData.projectLocalRootNode
          index = 0
        }
      }
      
      
      let project: ProjectGroup = ProjectGroup(name: "New Group project")
      project.isEdited = true
      let node: ProjectTreeNode = ProjectTreeNode(representedObject: iRASPAProject(group: project))
      node.isDropEnabled = true
      node.matchesFilter = true
      
      NSAnimationContext.beginGrouping()
      self.projectOutlineView?.beginUpdates()
      
      NSAnimationContext.current.completionHandler = { () -> Void in
        self.reloadData()
      }
      
      self.addNode(node, inItem: toItem, atIndex: index)
      
      self.projectOutlineView?.endUpdates()
      NSAnimationContext.endGrouping()
    }
  }

  
  @IBAction func addStructureProjectContextMenu(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      var index=self.projectOutlineView?.clickedRow ?? -1
      var toItem: ProjectTreeNode? = nil
      
      if index < 0
      {
        index=0
        toItem = document.documentData.projectLocalRootNode
      }
      else
      {
        if let node: ProjectTreeNode = self.projectOutlineView?.item(atRow: index) as? ProjectTreeNode,
           node.isDescendantOfNode(document.documentData.projectLocalRootNode)
        {
          if node.representedObject.isProjectGroup
          {
            toItem = node
            index = 0
          }
          else
          {
            toItem = node.parentNode
            index = (node.indexPath.last ?? 0) + 1
          }
        }
        else
        {
          index = 0
          toItem = document.documentData.projectLocalRootNode
        }
      }
      
      let sceneList: SceneList = SceneList(name: "New scenelist", scenes: [])
      let project: ProjectStructureNode = ProjectStructureNode(name: "New Structure project", sceneList: sceneList)
      project.isEdited = true
      
      let node: ProjectTreeNode = ProjectTreeNode(displayName: project.displayName, representedObject: iRASPAProject(structureProject: project))
      //node.status = .ready
      node.isDropEnabled = false
      node.matchesFilter = true
      
      NSAnimationContext.beginGrouping()
      self.projectOutlineView?.beginUpdates()
      
      NSAnimationContext.current.completionHandler = { () -> Void in
        self.reloadData()
      }
      
      self.addNode(node, inItem: toItem, atIndex: index)
      
      self.projectOutlineView?.endUpdates()
      NSAnimationContext.endGrouping()
    }
  }
  
  
  @IBAction func ProjectContextMenuStoreSelectionInCloud(_ sender: NSMenuItem)
  {
      if let document: iRASPADocument = windowController?.document as? iRASPADocument
      {
        let selectedObjects = document.documentData.projectData.selectedTreeNodes
        
        for node in selectedObjects
        {
          let downloadsDirectory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
          let url = downloadsDirectory.appendingPathComponent(node.displayName + ".cif")
          debugPrint("display \(node.displayName) url \(url)")
          //importStructureFiles([url], asSeparateProjects: true, onlyAsymmetricUnit: false, asMolecule: false)
          
          let displayName: String = (url.lastPathComponent as NSString).deletingPathExtension
          
          let data: Data
          do
          {
            data = try Data.init(contentsOf: url)
          }
          catch let error
          {
            LogQueue.shared.warning(destination: windowController, message: "\(error.localizedDescription)")
            return
          }
                    
          do
          {
            let cifParser: SKCIFParser = try SKCIFParser(displayName: displayName, data: data)
            try cifParser.startParsing()
            let scene: Scene = Scene(parser: cifParser.scene)
            let sceneList: SceneList = SceneList.init(name: displayName, scenes: [scene])
            
            let uuid = node.representedObject.fileNameUUID
            node.representedObject = iRASPAProject(structureProject:   ProjectStructureNode.init(name: displayName, sceneList: sceneList))
            node.representedObject.fileNameUUID = uuid
            
            node.representedObject.storageType = .local
            node.representedObject.nodeType = .leaf
            node.representedObject.lazyStatus = .loaded
            
              
            //let loadingStatus: iRASPAProject = iRASPAProject(projectType: .structure, fileName: node.representedObject.fileNameUUID, nodeType: node.representedObject.nodeType, storageType: node.representedObject.storageType, lazyStatus: iRASPAProject.LazyStatus.loaded)
            
            
            //node.representedObject = loadingStatus
          }
          catch
          {
            
          }
          
          if let projectStructureNode: ProjectStructureNode = node.representedObject.loadedProjectStructureNode
          {
          // if no camera present yet (e.g. after cif-import), create one
             
            node.representedObject.loadedProjectStructureNode?.allObjects.forEach{$0.reComputeBoundingBox()}
            
            projectStructureNode.renderCamera = RKCamera()
              projectStructureNode.renderCamera?.initialized = true
              projectStructureNode.allObjects.forEach{$0.reComputeBoundingBox()}
              if let renderCamera = projectStructureNode.renderCamera
              {
                renderCamera.resetForNewBoundingBox(projectStructureNode.renderBoundingBox)
                renderCamera.resetCameraDistance()
              }
            
            
            // adjust the camera to a possible change of the window-size
            if let renderCamera = projectStructureNode.renderCamera
            {
              if let size: CGSize = self.windowController?.detailTabViewController?.renderViewController?.renderViewController.viewBounds
              {
                renderCamera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
              }
            }
            
            node.representedObject.loadedProjectStructureNode?.allObjects.compactMap({$0 as? BondEditor}).forEach
            {
              bondEditor in
              if let structure: Structure = bondEditor as? Structure, structure.drawBonds
              {
                bondEditor.reComputeBonds()
              }
            }
          }
        }
      }
    self.reloadData()
  }
  
  @IBAction func ProjectContextMenuStoreSelectionInCloudSave(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let selectedObjects = document.documentData.projectData.selectedTreeNodes
      let objects: [[ProjectTreeNode]] = Array(selectedObjects).chunked(by: 100)
      
      for chunck in objects
      {
        let saveOperation: CKModifyRecordsOperation = CKModifyRecordsOperation(recordsToSave: [], recordIDsToDelete: [])
        saveOperation.recordsToSave = []
        saveOperation.recordIDsToDelete = nil
        saveOperation.isAtomic = false
        saveOperation.database = CKContainer(identifier: "iCloud.nl.darkwing.iRASPA").publicCloudDatabase
      
     
        for node in chunck
        {
          if let projectStructure: ProjectStructureNode = node.representedObject.loadedProjectStructureNode,
             let structure: StructuralPropertyEditor = projectStructure.allIRASPAStructures.first as? StructuralPropertyEditor
          {
            let VSA: NSNumber = NSNumber(value: structure.structureVolumetricNitrogenSurfaceArea)
            let GSA: NSNumber = NSNumber(value: structure.structureGravimetricNitrogenSurfaceArea)
            let helium: NSNumber = NSNumber(value: structure.structureHeliumVoidFraction)
            let di: NSNumber = NSNumber(value: structure.structureLargestCavityDiameter)
            let df: NSNumber = NSNumber(value: structure.structureRestrictingPoreLimitingDiameter)
            let dif: NSNumber = NSNumber(value: structure.structureLargestCavityDiameterAlongAViablePath)
            let density: NSNumber = NSNumber(value: structure.structureDensity)
            let mass: NSNumber = NSNumber(value: structure.structureMass)
            let specificV: NSNumber = NSNumber(value: structure.structureSpecificVolume)
            let AccesibleV: NSNumber = NSNumber(value: structure.structureAccessiblePoreVolume)
            let Nchannels: NSNumber = NSNumber(value: structure.structureNumberOfChannelSystems)
            let Npockets: NSNumber = NSNumber(value: structure.structureNumberOfInaccessiblePockets)
            let dim: NSNumber = NSNumber(value: structure.structureDimensionalityOfPoreSystem)
            let type: NSString =  NSString(string: structure.structureMaterialType)
            node.representedObjectInfo =
            [ "vsa": VSA,
              "gsa": GSA,
              "voidfraction" : helium,
              "di" : di,
              "df" : df,
              "dif" : dif,
              "density" : density,
              "mass" : mass,
              "specific_v" : specificV,
              "accesible_v" : AccesibleV,
              "n_channels" : Nchannels,
              "n_pockets" : Npockets,
              "dim" : dim,
              "type" : type
            ]
          }
          //let parentRecordID = CKRecordID(recordName: parentId)
          
          let recordID: CKRecord.ID = CKRecord.ID(recordName: node.representedObject.fileNameUUID)
          let record: CKRecord = CKRecord(recordType: "ProjectNode", recordID: recordID)
          
          //record["displayName"] = node.representedObject.displayName as CKRecordValue
          //record["parent"] = CKRecord.Reference(recordID: CKRecord.ID(recordName: parentId), action: CKRecord.Reference.Action.none)
          //record["type"] = node.representedObject.projectType.rawValue as CKRecordValue
          
          //let representedObjectInfoData: Data = NSKeyedArchiver.archivedData(withRootObject: node.representedObjectInfo)
          do
          {
            let representedObjectInfoData: Data = try NSKeyedArchiver.archivedData(withRootObject: node.representedObjectInfo, requiringSecureCoding: false)
            record["representedObjectInfo"] = representedObjectInfoData as CKRecordValue
          
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(node.representedObject.fileNameUUID)
          
            let binaryEncoder: BinaryEncoder = BinaryEncoder()
            binaryEncoder.encode(node.representedObject, encodeRepresentedObject: true)
            let data = Data(binaryEncoder.data).compress(withAlgorithm: .lzma)!
          
            try data.write(to: url, options: .atomicWrite)
            record["representedObject"] = CKAsset(fileURL: url)
          }
          catch let error
          {
            debugPrint("Error icloud save \(error.localizedDescription)")
          }
          
          saveOperation.savePolicy = CKModifyRecordsOperation.RecordSavePolicy.changedKeys
          
          saveOperation.recordsToSave?.append(record)
          //debugPrint("node.representedObject.fileNameUUID: ", node.representedObject.fileNameUUID)
        }
        
        Cloud.shared.cloudQueue.addOperations([saveOperation], waitUntilFinished: true)
        debugPrint("cloud save done!")
      }
      
    }
  }
  
  /*
  @IBAction func ProjectContextMenuStoreSelectionInCloud2(_ sender: NSMenuItem)
  {
    debugPrint("ProjectContextMenuStoreSelectionInCloud")
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let selectedObjects = document.documentData.projectData.selectedTreeNodes
      
      for node in selectedObjects
      {
        debugPrint("node \(node.representedObject.fileNameUUID)")
        let loadingStatus: iRASPAProject = iRASPAProject(projectType: .structure, fileName: node.representedObject.fileNameUUID, nodeType: node.representedObject.nodeType, storageType: node.representedObject.storageType, lazyStatus: iRASPAProject.LazyStatus.loaded)
          
        node.representedObject = loadingStatus
        
        let operation: ImportProjectFromCloudOperation = ImportProjectFromCloudOperation(projectTreeNode: node, outlineView:  nil, forceFieldSets: document.forceFieldSets, reloadCompletionBlock: {
          
          if let projectStructureNode: ProjectStructureNode = node.representedObject.loadedProjectStructureNode
          {
          // if no camera present yet (e.g. after cif-import), create one
             
          
            
            node.representedObject.loadedProjectStructureNode?.allObjects.forEach{$0.reComputeBoundingBox()}
            
            projectStructureNode.renderCamera = RKCamera()
              projectStructureNode.renderCamera?.initialized = true
              projectStructureNode.allObjects.forEach{$0.reComputeBoundingBox()}
              if let renderCamera = projectStructureNode.renderCamera
              {
                renderCamera.resetForNewBoundingBox(projectStructureNode.renderBoundingBox)
                renderCamera.resetCameraDistance()
              }
            
            
            // adjust the camera to a possible change of the window-size
            if let renderCamera = projectStructureNode.renderCamera
            {
              if let size: CGSize = self.windowController?.detailTabViewController?.renderViewController?.renderViewController.viewBounds
              {
                renderCamera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
              }
            }
            
            
            node.representedObject.loadedProjectStructureNode?.allObjects.forEach
            {
              object in
              if let bondEditor: BondEditor = object as? BondEditor,
                 let structure: Structure = object as? Structure,
                 structure.drawBonds
              {
                bondEditor.reComputeBonds()
              }
            }
            
          }
          
          let saveOperation: CKModifyRecordsOperation = CKModifyRecordsOperation(recordsToSave: [], recordIDsToDelete: [])
          saveOperation.recordsToSave = []
          saveOperation.recordIDsToDelete = nil
          saveOperation.isAtomic = false
          saveOperation.database = CKContainer(identifier: "iCloud.nl.darkwing.iRASPA").publicCloudDatabase
          
          let recordID: CKRecord.ID = CKRecord.ID(recordName: node.representedObject.fileNameUUID)
          let record: CKRecord = CKRecord(recordType: "ProjectNode", recordID: recordID)
           
            //record["displayName"] = node.representedObject.displayName as CKRecordValue
            //record["parent"] = CKRecord.Reference(recordID: CKRecord.ID(recordName: parentId), action: CKRecord.Reference.Action.none)
            //record["type"] = node.representedObject.projectType.rawValue as CKRecordValue
            
            //let representedObjectInfoData: Data = NSKeyedArchiver.archivedData(withRootObject: node.representedObjectInfo)
            //record["representedObjectInfo"] = representedObjectInfoData as CKRecordValue
            
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(node.representedObject.fileNameUUID)
            
            let binaryEncoder: BinaryEncoder = BinaryEncoder()
            binaryEncoder.encode(node.representedObject, encodeRepresentedObject: true)
            let data = Data(binaryEncoder.data).compress(withAlgorithm: .lzma)!
            
            do
            {
              try data.write(to: url, options: .atomicWrite)
              record["representedObject"] = CKAsset(fileURL: url)
            }
            catch let error
            {
              debugPrint("Error icloud save \(error.localizedDescription)")
            }
            saveOperation.savePolicy = CKModifyRecordsOperation.RecordSavePolicy.changedKeys
            
            saveOperation.recordsToSave?.append(record)
          
            Cloud.shared.cloudQueue.addOperations([saveOperation], waitUntilFinished: false)
        })
        
        Cloud.shared.cloudQueue.addOperations([operation], waitUntilFinished: true)
        
        
        
        node.representedObject.loadedProjectStructureNode?.allObjects.forEach{$0.setRepresentationForceField(forceField: $0.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets)}
      }
      
     
      return
      
      let saveOperation: CKModifyRecordsOperation = CKModifyRecordsOperation(recordsToSave: [], recordIDsToDelete: [])
      saveOperation.recordsToSave = []
      saveOperation.recordIDsToDelete = nil
      saveOperation.isAtomic = false
      saveOperation.database = CKContainer(identifier: "iCloud.nl.darkwing.iRASPA").publicCloudDatabase
      
      
      
      
      for node in selectedObjects
      {
          debugPrint("id \(node.representedObject.fileNameUUID)")
          if let projectStructure: ProjectStructureNode = node.representedObject.loadedProjectStructureNode,
             let structure = projectStructure.allIRASPAStructures.first
          {
            
            let VSA: NSNumber = NSNumber(value: structure.renderStructureVolumetricNitrogenSurfaceArea ?? 0.0)
            let GSA: NSNumber = NSNumber(value: structure.renderStructureGravimetricNitrogenSurfaceArea ?? 0.0)
            let helium: NSNumber = NSNumber(value: structure.renderStructureHeliumVoidFraction ?? 0.0)
            let di: NSNumber = NSNumber(value: structure.renderStructureLargestCavityDiameter ?? 0.0)
            let df: NSNumber = NSNumber(value: structure.renderStructureRestrictingPoreLimitingDiameter ?? 0.0)
            let dif: NSNumber = NSNumber(value: structure.renderStructureLargestCavityDiameterAlongAViablePath ?? 0.0)
            let density: NSNumber = NSNumber(value: structure.renderStructureDensity ?? 0.0)
            let mass: NSNumber = NSNumber(value: structure.renderStructureMass ?? 0.0)
            let specificV: NSNumber = NSNumber(value: structure.renderStructureSpecificVolume ?? 0.0)
            let AccesibleV: NSNumber = NSNumber(value: structure.renderStructureAccessiblePoreVolume ?? 0.0)
            let Nchannels: NSNumber = NSNumber(value: structure.renderStructureNumberOfChannelSystems ?? 0)
            let Npockets: NSNumber = NSNumber(value: structure.renderStructureNumberOfInaccessiblePockets ?? 0)
            let dim: NSNumber = NSNumber(value: structure.renderStructureDimensionalityOfPoreSystem ?? 0)
            let type: NSString =  NSString(string: structure.renderStructureMaterialType ?? "Unspecified")
            node.representedObjectInfo =
              [ "vsa": VSA,
                "gsa": GSA,
                "voidfraction" : helium,
                "di" : di,
                "df" : df,
                "dif" : dif,
                "density" : density,
                "mass" : mass,
                "specific_v" : specificV,
                "accesible_v" : AccesibleV,
                "n_channels" : Nchannels,
                "n_pockets" : Npockets,
                "dim" : dim,
                "type" : type
            ]
          }
          //let parentRecordID = CKRecordID(recordName: parentId)
  
        let recordID: CKRecord.ID = CKRecord.ID(recordName: node.representedObject.fileNameUUID)
        let record: CKRecord = CKRecord(recordType: "ProjectNode", recordID: recordID)
         
          //record["displayName"] = node.representedObject.displayName as CKRecordValue
          //record["parent"] = CKRecord.Reference(recordID: CKRecord.ID(recordName: parentId), action: CKRecord.Reference.Action.none)
          //record["type"] = node.representedObject.projectType.rawValue as CKRecordValue
          
          let representedObjectInfoData: Data = NSKeyedArchiver.archivedData(withRootObject: node.representedObjectInfo)
          record["representedObjectInfo"] = representedObjectInfoData as CKRecordValue
          
          let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(node.representedObject.fileNameUUID)
          
        
          let binaryEncoder: BinaryEncoder = BinaryEncoder()
          binaryEncoder.encode(node.representedObject, encodeRepresentedObject: true)
          let data = Data(binaryEncoder.data).compress(withAlgorithm: .lzma)!
          
          do
          {
            try data.write(to: url, options: .atomicWrite)
            record["representedObject"] = CKAsset(fileURL: url)
          }
          catch let error
          {
            debugPrint("Error icloud save \(error.localizedDescription)")
          }
          
          //saveOperation.savePolicy = CKModifyRecordsOperation.RecordSavePolicy.changedKeys
          
          //saveOperation.recordsToSave?.append(record)
      }
      
      //Cloud.shared.cloudQueue.addOperations([saveOperation], waitUntilFinished: true)
      debugPrint("done!")
    }
  }*/
  
  @IBAction func ProjectContextMenuMakeSelectionEditable(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let selectedObjects = document.documentData.projectData.selectedTreeNodes
      
      for node in selectedObjects
      {
        node.isEditable = true
      }
      
      self.windowController?.detailTabViewController?.reloadData()
    }
  }
  
  @IBAction func ProjectContextMenuSetCloudToLoaded(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let selectedObjects = document.documentData.projectData.selectedTreeNodes
      
      for node in selectedObjects
      {
        debugPrint("node.displayName: \(node.displayName)  \(node.representedObject.fileNameUUID)")
        let fileName = node.representedObject.fileNameUUID
        
        let projectStructureNode = ProjectStructureNode(name: node.displayName, sceneList: SceneList(scenes: []))
        let project = iRASPAProject(structureProject: projectStructureNode)
        projectStructureNode.fileName = node.representedObject.fileNameUUID
        node.representedObject = project
        node.representedObject.fileNameUUID = fileName        
        node.representedObject.lazyStatus = .loaded
        node.representedObject.nodeType = .leaf
        
      }
    }
  }
  
  @IBAction func ProjectContextMenuSetToCoreMOF(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let selectedObjects = document.documentData.projectData.selectedTreeNodes
      
      for node in selectedObjects
      {
        if let projectStructureNode: ProjectStructureNode = node.representedObject.loadedProjectStructureNode
        {
          if let scene: Scene = projectStructureNode.sceneList.scenes.first
          {
            projectStructureNode.allObjects.compactMap({$0 as? Structure}).forEach{scene.setToCoreMOFStyle(structure: $0)}
          }
        }
      }
    }
  }
  
  @IBAction func ProjectContextMenuSetToCoreMOFDDEC(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let selectedObjects = document.documentData.projectData.selectedTreeNodes
      
      for node in selectedObjects
      {
        if let projectStructureNode: ProjectStructureNode = node.representedObject.loadedProjectStructureNode
        {
          if let scene: Scene = projectStructureNode.sceneList.scenes.first
          {
            projectStructureNode.allObjects.compactMap({$0 as? Structure}).forEach{scene.setToDDECStyle(structure: $0)}
          }
        }
      }
    }
  }
  
  @IBAction func ProjectContextMenuMakeSelectionUnEditable(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let selectedObjects = document.documentData.projectData.selectedTreeNodes
      
      for node in selectedObjects
      {
        node.isEditable = false
      }
      self.windowController?.detailTabViewController?.reloadData()
    }
  }
  
  @IBAction func ProjectContextMenuLoadSelectionFromCloud(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let selectedObjects = document.documentData.projectData.selectedTreeNodes
      
      for node in selectedObjects
      {
        node.isEditable = true
        
        do
        {
          try node.unwrapProject(outlineView: projectOutlineView, queue: self.projectQueue, colorSets: document.colorSets, forceFieldSets: document.forceFieldSets, reloadCompletionBlock: {
                  self.switchToCurrentProject()
            })
            
          node.representedObject.loadedProjectStructureNode?.undoManager = node.representedObject.undoManager
        }
        catch let error
        {
          LogQueue.shared.error(destination: self.windowController, message: "(\(node.displayName))" + error.localizedDescription)
        }
      }
      self.windowController?.detailTabViewController?.reloadData()
    }
  }
  
  @IBAction func ProjectContextMenuComputePropertiesSelection(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let selectedObjects = document.documentData.projectData.selectedTreeNodes
      
      for node in selectedObjects
      {
        if node.isEditable
        {
          node.unwrapLazyLocalPresentedObjectIfNeeded()
          if let projectStructure: ProjectStructureNode = node.representedObject.loadedProjectStructureNode
          {
            projectStructure.allObjects.compactMap({$0 as? Structure}).forEach({$0.recomputeDensityProperties()})
          
            let structures: [Structure] = projectStructure.allObjects.compactMap({$0 as? Structure})
            
            let results: [(minimumEnergyValue: Double, voidFraction: Double)] = SKVoidFraction.compute(structures: structures.map(SKFrameworkSnapshot.applyingBlockingPockets))
            
            for (i, result) in results.enumerated()
            {
              structures[i].minimumGridEnergyValue = Float(result.minimumEnergyValue)
              structures[i].structureHeliumVoidFraction = result.voidFraction
            }
          
            do
            {
              let snapshots: [SKFrameworkSnapshot] = structures.map(SKFrameworkSnapshot.init)
              let energyResults: [SKSurfaceAreaResult] = try SKNitrogenSurfaceArea.computeEnergySurface(structures: snapshots)
              let wellResults: [SKSurfaceAreaResult] = try SKNitrogenSurfaceArea.compute(structures: snapshots)
              let geometricResults: [SKSurfaceAreaResult] = SKGeometricSurface.surfaceAreas(of: structures.map(SKFrameworkSnapshot.applyingBlockingPockets))
              let vanDerWaalsResults: [SKSurfaceAreaResult] = SKGeometricSurface.vanDerWaalsSurfaceAreas(of: structures.map(SKFrameworkSnapshot.applyingBlockingPockets))
              for (i, result) in energyResults.enumerated()
              {
                structures[i].structureNitrogenSurfaceArea = result.area
              }
              for (i, result) in wellResults.enumerated()
              {
                structures[i].structureWellSurfaceArea = result.area
              }
              for (i, result) in geometricResults.enumerated()
              {
                structures[i].structureGeometricSurfaceArea = result.area
              }
              for (i, result) in vanDerWaalsResults.enumerated()
              {
                structures[i].structureVanDerWaalsGeometricSurfaceArea = result.area
              }
              LogQueue.shared.info(destination: self.view.window?.windowController, message: "Computed surface area for " + projectStructure.displayName)
            }
            catch let error
            {
              LogQueue.shared.error(destination: self.view.window?.windowController, message: error.localizedDescription)
            }
          
            structures.forEach({$0.recomputeDensityProperties()})
          
            structures.forEach({$0.setRepresentationStyle(style: .fancy, colorSets: document.colorSets)})
      
            projectStructure.isEdited = true
          }
          else
          {
            LogQueue.shared.info(destination: self.view.window?.windowController, message: "Project " + node.displayName + " not loaded")
          }
        }
      }
    }
    self.windowController?.detailTabViewController?.reloadData()
  }
  
  @IBAction func ProjectContextMenuSaveCoREMOF(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      saveCoREMOFDatabase(documentData: document.documentData)
      
    }
  }
  
  @IBAction func ProjectContextMenuSaveCoreMOFDDEC(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      saveCoREMOFDDECDatabase(documentData: document.documentData)
      
    }
  }
  
  @IBAction func ProjectContextMenuSaveCoreASRMOF2019(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      saveCoREMOFASR2019Database(documentData: document.documentData)
    }
  }
  
  @IBAction func ProjectContextMenuSaveCoreFSRMOF2019(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      saveCoREMOFFSR2019Database(documentData: document.documentData)
    }
  }
  
  @IBAction func ProjectContextMenuSaveIZA(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      saveIZADatabase(documentData: document.documentData)
      
    }
  }
  
  @IBAction func ProjectContextRegenerateThumbnail(_ sender: NSMenuItem)
  {
    generateThumbnail()
  }
  
  @IBAction func ProjectContextMenuSetToCoreMOF2019(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let selectedObjects = document.documentData.projectData.selectedTreeNodes
      
      for node in selectedObjects
      {
        if let projectStructureNode: ProjectStructureNode = node.representedObject.loadedProjectStructureNode
        {
          // if no camera present yet (e.g. after cif-import), create one
          if projectStructureNode.renderCamera == nil
          {
            projectStructureNode.renderCamera = RKCamera()
            projectStructureNode.renderCamera?.initialized = true
            projectStructureNode.allObjects.forEach{$0.reComputeBoundingBox()}
            if let renderCamera = projectStructureNode.renderCamera
            {
              renderCamera.resetForNewBoundingBox(projectStructureNode.renderBoundingBox)
              renderCamera.resetCameraDistance()
            }
          }
          
          // adjust the camera to a possible change of the window-size
          if let renderCamera = projectStructureNode.renderCamera
          {
            renderCamera.resetPercentage = 0.85
            if let size: CGSize = self.windowController?.detailTabViewController?.renderViewController?.renderViewController.viewBounds
            {
              renderCamera.resetForNewBoundingBox(projectStructureNode.renderBoundingBox)
              renderCamera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
              renderCamera.resetCameraDistance()
            }
          }
          
          if let scene: Scene = projectStructureNode.sceneList.scenes.first
          {
            projectStructureNode.allObjects.compactMap({$0 as? Structure}).forEach{scene.setToCoreMOF2019Style(structure: $0)}
          }
        }
      }
    }
  }
  
  @IBAction func ProjectContextGenerateThumbnailForSelection(_ sender: NSMenuItem)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument,
       let device = MTLCreateSystemDefaultDevice()
    {
      let selectedObjects = document.documentData.projectData.selectedTreeNodes
      
      for node in selectedObjects
      {
        node.unwrapLazyLocalPresentedObjectIfNeeded()
        
        
        
        if let projectStructureNodeOriginal: ProjectStructureNode = node.representedObject.loadedProjectStructureNode
        {
          // make copy so as to leave the original settings intact
          let binaryEncoder: BinaryEncoder = BinaryEncoder()
          binaryEncoder.encode(projectStructureNodeOriginal)
          let data = Data(binaryEncoder.data)
          let binaryDecoder = BinaryDecoder(data: [UInt8](data))
          if let projectStructureNode: ProjectStructureNode = try? ProjectStructureNode(fromBinary: binaryDecoder)
          {
            let size: NSSize = NSSize(width: 96, height: 84)
            
            // adjust the camera to a possible change of the window-size
            let camera: RKCamera = RKCamera()
  
            // Critical: set the selection, otherwise no frames will be drawn
            projectStructureNode.setInitialSelectionIfNeeded()
            
            projectStructureNode.renderAxes.position = .none
            
            projectStructureNode.renderBackgroundType = .color
            projectStructureNode.renderBackgroundColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
            projectStructureNode.renderBackgroundCachedImage = projectStructureNode.drawGradientCGImage()
            camera.resetPercentage = 0.85
            camera.resetForNewBoundingBox(projectStructureNode.renderBoundingBox)
            
            camera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
            camera.resetCameraDistance()
            
            
            let renderer: MetalRenderer = MetalRenderer(device: device, size: size, dataSource: projectStructureNode, camera: camera)
            
            if let data: Data = renderer.renderPictureData(device: device, size: size, camera: camera, imageQuality: .rgb_8_bits, renderQuality: .picture)
            {
              let cgImage: CGImage
            
              let bitmapInfo: CGBitmapInfo = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.first.rawValue)
              let colorSpace: CGColorSpace = CGColorSpaceCreateDeviceRGB()
              let dataProvider: CGDataProvider = CGDataProvider(data: data as CFData)!
              let bitsPerComponent: Int = 8
              let bitsPerPixel: Int = 32
              let bytesPerRow: Int = 4 * Int(size.width)
              cgImage = CGImage(width: Int(size.width), height: Int(size.height), bitsPerComponent: bitsPerComponent, bitsPerPixel: bitsPerPixel, bytesPerRow:   bytesPerRow, space: colorSpace, bitmapInfo: bitmapInfo, provider: dataProvider, decode: nil, shouldInterpolate: false, intent:   CGColorRenderingIntent.defaultIntent)!
            
              let imageRep: NSBitmapImageRep = NSBitmapImageRep(cgImage: cgImage)
              imageRep.size = NSMakeSize(CGFloat(projectStructureNode.renderImagePhysicalSizeInInches * 72),   CGFloat(projectStructureNode.renderImagePhysicalSizeInInches * 72.0 * Double(size.height) / Double(size.width)))
            
              if let thumbnail: Data = imageRep.representation(using: NSBitmapImageRep.FileType.jpeg2000, properties: [:])
              {
                debugPrint(cgImage.width, cgImage.height, thumbnail.count)
                node.thumbnail = thumbnail
              }
            }
          }
        }
      }
    }
  }
  
  func generateThumbnail()
  {
    if let proxyProject: ProjectTreeNode = selectedProject,
       let projectStructureNodeOriginal: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let camera: RKCamera = projectStructureNodeOriginal.renderCamera
    {
      // make copy so as to leave the original settings intact
      let binaryEncoder: BinaryEncoder = BinaryEncoder()
      binaryEncoder.encode(projectStructureNodeOriginal)
      let data = Data(binaryEncoder.data)
      let binaryDecoder = BinaryDecoder(data: [UInt8](data))
      if let projectStructureNode: ProjectStructureNode = try? ProjectStructureNode(fromBinary: binaryDecoder)
      {
        projectStructureNode.renderBackgroundType = .color
        projectStructureNode.renderBackgroundColor = NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        projectStructureNode.renderBackgroundCachedImage = projectStructureNode.drawGradientCGImage()
        
        let thumbnailSize: NSSize = NSSize(width: 80, height: 70)
        let camera: RKCamera = RKCamera(camera: camera)
        camera.updateCameraForWindowResize(width: Double(thumbnailSize.width), height: Double(thumbnailSize.height))
        
        if let data: Data = self.windowController?.detailTabViewController?.renderViewController?.thumbnail(size: thumbnailSize, camera: camera)
        {
          debugPrint("size: \(data.count)")
          proxyProject.thumbnail = data
        }
      }
    }
  }

  
  // MARK: Add button
  // =====================================================================
  
  @IBAction func addProjectGroup(_ sender: AnyObject)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      var index = self.projectOutlineView?.selectedRow ?? -1
      var toItem: ProjectTreeNode? = nil
      
      
      if index < 0
      {
        toItem = document.documentData.projectLocalRootNode
        index=0
      }
      else
      {
        if let node: ProjectTreeNode = self.projectOutlineView?.item(atRow: index) as? ProjectTreeNode,
          node.isDescendantOfNode(document.documentData.projectLocalRootNode)
        {
          if node.representedObject.isProjectGroup
          {
            toItem = node
            index = 0
          }
          else
          {
            toItem = node.parentNode
            index = (node.indexPath.last ?? 0) + 1
          }
        }
        else
        {
          toItem = document.documentData.projectLocalRootNode
          index = 0
        }
      }
      
      
      let project: ProjectGroup = ProjectGroup(name: "New Group project")
      project.isEdited = true
      let iraspaproject: iRASPAProject = iRASPAProject(group: project)
      let node: ProjectTreeNode = ProjectTreeNode(representedObject: iraspaproject)
      node.isDropEnabled = true
      node.matchesFilter = true
      
      if !filterContent
      {
        NSAnimationContext.beginGrouping()
        self.projectOutlineView?.beginUpdates()
        NSAnimationContext.current.completionHandler = { () -> Void in
          self.reloadData()
        }
        self.addNode(node, inItem: toItem, atIndex: index, reloadSelection: false)
        self.projectOutlineView?.endUpdates()
        NSAnimationContext.endGrouping()
        self.reloadSelection()
      }
      else
      {
        self.addNode(node, inItem: toItem, atIndex: index)
      }
    }
  }
  
  @IBAction func addStructureProject(_ sender: AnyObject)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      var index = self.projectOutlineView?.selectedRow ?? -1
      var toItem: ProjectTreeNode? = nil
      
      if index < 0
      {
        index = 0
        toItem = document.documentData.projectLocalRootNode
      }
      else
      {
        if let node: ProjectTreeNode = self.projectOutlineView?.item(atRow: index) as? ProjectTreeNode,
           node.isDescendantOfNode(document.documentData.projectLocalRootNode)
        {
          if node.representedObject.isProjectGroup
          {
            toItem = node
            index = 0
          }
          else
          {
            toItem = node.parentNode
            index = (node.indexPath.last ?? 0) + 1
          }
        }
        else
        {
          index = 0
          toItem = document.documentData.projectLocalRootNode
        }
      }
      
      let sceneList: SceneList = SceneList(name: "New scenelist", scenes: [])
      let project: ProjectStructureNode = ProjectStructureNode(name: "New structure", sceneList: sceneList)
      project.isEdited = true
      
      let node: ProjectTreeNode = ProjectTreeNode(displayName: project.displayName, representedObject: iRASPAProject(structureProject: project))
      node.isDropEnabled = false
      node.matchesFilter = true
      
      if !filterContent
      {
        NSAnimationContext.beginGrouping()
        self.projectOutlineView?.beginUpdates()
        NSAnimationContext.current.completionHandler = { () -> Void in
          self.reloadData()
        }
        self.addNode(node, inItem: toItem, atIndex: index, reloadSelection: false)
        self.projectOutlineView?.endUpdates()
        NSAnimationContext.endGrouping()
        self.reloadSelection()
      }
      else
      {
        self.addNode(node, inItem: toItem, atIndex: index)
      }
    }
  }
  
  
  @IBAction func addVASPProject(_ sender: AnyObject)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      var index = self.projectOutlineView?.selectedRow ?? -1
      var toItem: ProjectTreeNode? = nil
      
      if index < 0
      {
        toItem = document.documentData.projectLocalRootNode
        index = 0
      }
      else
      {
        if let node: ProjectTreeNode = self.projectOutlineView?.item(atRow: index) as? ProjectTreeNode,
           node.isDescendantOfNode(document.documentData.projectLocalRootNode)
        {
          if node.representedObject.isProjectGroup
          {
            toItem = node
            index = 0
          }
          else
          {
            toItem = node.parentNode
            index = (node.indexPath.last ?? 0) + 1
          }
        }
        else
        {
          toItem = document.documentData.projectLocalRootNode
          index = 0
        }
      }
      
      
      let project: ProjectNode = ProjectNode(name: "VASP project")
      project.isEdited = true
      
      let node: ProjectTreeNode = ProjectTreeNode(displayName: "VASP project", representedObject: iRASPAProject(project: project, projectType: .VASP))
      node.matchesFilter = true
      
      if !filterContent
      {
        NSAnimationContext.beginGrouping()
        self.projectOutlineView?.beginUpdates()
        NSAnimationContext.current.completionHandler = { () -> Void in
          self.reloadData()
        }
        self.addNode(node, inItem: toItem, atIndex: index, reloadSelection: false)
        self.projectOutlineView?.endUpdates()
        NSAnimationContext.endGrouping()
        self.reloadSelection()
      }
      else
      {
        self.addNode(node, inItem: toItem, atIndex: index)
      }
    }
  }

  @IBAction func addRASPAProject(_ sender: AnyObject)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      var index = self.projectOutlineView?.selectedRow ?? -1
      var toItem: ProjectTreeNode? = nil
      
      if index < 0
      {
        toItem = document.documentData.projectLocalRootNode
        index = 0
      }
      else
      {
        if let node: ProjectTreeNode = self.projectOutlineView?.item(atRow: index) as? ProjectTreeNode,
           node.isDescendantOfNode(document.documentData.projectLocalRootNode)
        {
          if node.representedObject.isProjectGroup
          {
            toItem = node
            index = 0
          }
          else
          {
            toItem = node.parentNode
            index = (node.indexPath.last ?? 0) + 1
          }
        }
        else
        {
          toItem = document.documentData.projectLocalRootNode
          index = 0
        }
      }
      
      
      let project: ProjectNode = ProjectNode(name: "RASPA project")
      project.isEdited = true
      let node: ProjectTreeNode = ProjectTreeNode(displayName: "RASPA project", representedObject: iRASPAProject(project: project, projectType: .RASPA))
      node.isDropEnabled = false
      node.matchesFilter = true
      
      if !filterContent
      {
        NSAnimationContext.beginGrouping()
        self.projectOutlineView?.beginUpdates()
        NSAnimationContext.current.completionHandler = { () -> Void in
          self.reloadData()
        }
        self.addNode(node, inItem: toItem, atIndex: index, reloadSelection: false)
        self.projectOutlineView?.endUpdates()
        NSAnimationContext.endGrouping()
        self.reloadSelection()
      }
      else
      {
        self.addNode(node, inItem: toItem, atIndex: index)
      }
    }
  }

  
 
  
  // MARK: Selection handling
  // =====================================================================
  
  private func primarySelectedRow(in outlineView: NSOutlineView, treeController: ProjectTreeController) -> Int?
  {
    let selectedRowIndexes = outlineView.selectedRowIndexes
    
    if let selectedTreeNode = treeController.selectedTreeNode
    {
      let row = outlineView.row(forItem: selectedTreeNode)
      if row >= 0, selectedRowIndexes.contains(row)
      {
        return row
      }
    }
    
    let anchorRow = outlineView.selectedRow
    if anchorRow >= 0, selectedRowIndexes.contains(anchorRow)
    {
      return anchorRow
    }
    
    return selectedRowIndexes.first
  }
  
  private func syncProjectRowViewHighlight(_ rowView: ProjectTableRowView, row: Int, outlineView: NSOutlineView, treeController: ProjectTreeController)
  {
    guard let node = outlineView.item(atRow: row) as? ProjectTreeNode else { return }
    
    let isInTableSelection = outlineView.selectedRowIndexes.contains(row)
    let isInModelSelection = treeController.selectedTreeNodes.contains(node)
    rowView.isSelected = isInTableSelection || isInModelSelection
    rowView.secondaryHighlighted = (row == primarySelectedRow(in: outlineView, treeController: treeController))
    rowView.needsDisplay = true
  }
  
  private func syncProjectRowViewHighlights()
  {
    guard let outlineView = self.projectOutlineView,
          let document = windowController?.document as? iRASPADocument else { return }
    
    let treeController = document.documentData.projectData
    outlineView.enumerateAvailableRowViews({ (rowView, row) in
      if let rowView = rowView as? ProjectTableRowView
      {
        self.syncProjectRowViewHighlight(rowView, row: row, outlineView: outlineView, treeController: treeController)
      }
    })
  }
  
  private func ensureProjectListSelection(treeController: ProjectTreeController)
  {
    if let selectedTreeNode = treeController.selectedTreeNode
    {
      treeController.selectedTreeNodes.insert(selectedTreeNode)
    }
    else if let firstNode = treeController.selectedNodes.first
    {
      treeController.selectedTreeNode = firstNode
      treeController.selectedTreeNodes.insert(firstNode)
    }
  }
  
  private func firstSelectableProjectRow(in outlineView: NSOutlineView) -> Int?
  {
    guard let document = windowController?.document as? iRASPADocument else { return nil }
    let projectData = document.documentData.projectData
    
    for row in 0..<outlineView.numberOfRows
    {
      guard let node = outlineView.item(atRow: row) as? ProjectTreeNode else { continue }
      if projectData.rootNodes.contains(node) { continue }
      if node.representedObject.isLoading { continue }
      if node.isDescendantOfNode(document.documentData.cloudRootNode), !connectedToNetwork() { continue }
      return row
    }
    return nil
  }
  
  private func nonEmptyProjectSelection(from proposedSelectionIndexes: IndexSet, in outlineView: NSOutlineView) -> IndexSet
  {
    if !proposedSelectionIndexes.isEmpty
    {
      return proposedSelectionIndexes
    }
    
    if !outlineView.selectedRowIndexes.isEmpty
    {
      return outlineView.selectedRowIndexes
    }
    
    if let row = firstSelectableProjectRow(in: outlineView)
    {
      return IndexSet(integer: row)
    }
    
    return proposedSelectionIndexes
  }
  
  private func restoreProjectOutlineSelection(projectTreeController: ProjectTreeController, cloudKitTreeController: ProjectTreeController)
  {
    guard let outlineView = self.projectOutlineView else { return }
    
    outlineView.selectRowIndexes(IndexSet(), byExtendingSelection: false)
    
    for node in projectTreeController.selectedNodes
    {
      let row = outlineView.row(forItem: node)
      if row >= 0
      {
        outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: true)
      }
    }
    
    if let selectedTreeNode = projectTreeController.selectedTreeNode
    {
      let row = outlineView.row(forItem: selectedTreeNode)
      if row >= 0
      {
        outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: true)
      }
    }
    
    for node in cloudKitTreeController.selectedNodes
    {
      let row = outlineView.row(forItem: node)
      if row >= 0
      {
        outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: true)
      }
    }
  }
  
  func setCurrentSelection(treeController: ProjectTreeController, newValue: (selected: ProjectTreeNode?, selection: Set<ProjectTreeNode>), oldValue: (selected: ProjectTreeNode?, selection: Set<ProjectTreeNode>))
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument,
      let undoManager: UndoManager = document.undoManager
    {
      if !undoManager.isUndoing
      {
        undoManager.setActionName(NSLocalizedString("Change Project Selection", comment: ""))
      }
      
      // save off the current selectedNode and current selection for undo/redo
      undoManager.registerUndo(withTarget: self, handler: {[unowned treeController]  in
        $0.setCurrentSelection(treeController: treeController, newValue: oldValue, oldValue: newValue)})
      
      let switchToNewProject = newValue.selected != treeController.selectedTreeNode
      
      // Here the selection of the model is set
      // 'selectedTreeNodes' sets the property 'selected' on all implicitely selected projects
      treeController.selectedTreeNode = newValue.selected
      treeController.selectedTreeNodes = newValue.selection
      
      if switchToNewProject
      {
        let message: String = String.localizedStringWithFormat(NSLocalizedString("Loading (%@)", comment: ""), treeController.selectedTreeNode?.displayName ?? "")
        self.windowController?.infoPanel?.showInfoItem(item: MaterialsInfoPanelItemView(image: treeController.selectedTreeNode?.infoPanelIcon, message: message))
      }
      
      self.projectOutlineView?.enumerateAvailableRowViews({ (rowView, row) in
        if let item: ProjectTreeNode = self.projectOutlineView?.item(atRow: row) as? ProjectTreeNode
        {
          (rowView as? ProjectTableRowView)?.isImplicitelySelected = item.isImplicitelySelected
        }
      })
    
      if let selected = newValue.selected
      {
        self.projectOutlineView?.makeItemVisible(item: selected)
      }
      
      NSAnimationContext.beginGrouping()
      
      NSAnimationContext.current.completionHandler = { () -> Void in
        if switchToNewProject
        {
          self.switchToCurrentProject()
        }
      }
      
      self.reloadSelection()
      
      NSAnimationContext.endGrouping()
    }
  }

  
  func syncProjectListCellBackgroundStyles()
  {
    self.projectOutlineView?.enumerateAvailableRowViews({ (rowView, row) in
      (rowView as? SourceListStyledTableRowView)?.refreshCellBackgroundStyles()
    })
    
    DispatchQueue.main.async { [weak self] in
      self?.projectOutlineView?.enumerateAvailableRowViews({ (rowView, row) in
        (rowView as? SourceListStyledTableRowView)?.refreshCellBackgroundStyles()
      })
    }
  }
  
  func reloadSelection()
  {
    guard let document = windowController?.document as? iRASPADocument,
          let outlineView = self.projectOutlineView else { return }
    
    let savedObserveNotifications: Bool = self.observeNotifications
    self.observeNotifications = false
    
    let projectTreeController: ProjectTreeController = document.documentData.projectData
    let cloudKitTreeController: ProjectTreeController = Cloud.shared.projectData
    
    ensureProjectListSelection(treeController: projectTreeController)
    ensureProjectListSelection(treeController: cloudKitTreeController)
    
    restoreProjectOutlineSelection(projectTreeController: projectTreeController, cloudKitTreeController: cloudKitTreeController)
    
    if let selectedTreeNode = projectTreeController.selectedTreeNode
    {
      let selectedRow = outlineView.row(forItem: selectedTreeNode)
      if selectedRow >= 0
      {
        outlineView.reloadData(forRowIndexes: IndexSet(integer: selectedRow), columnIndexes: IndexSet(integer: 0))
      }
    }
    
    syncProjectRowViewHighlights()
    syncProjectListCellBackgroundStyles()
    
    self.observeNotifications = savedObserveNotifications
  }
  

  func reloadData()
  {
    self.reloadData(filter: true)
    
    // expand the 'PROJECTS'-item (without animation)
    // (otherwise nothing is shown and the expand-icon is hidden)
    NSAnimationContext.beginGrouping()
    NSAnimationContext.current.duration=0
    
    self.projectOutlineView?.expandItem(nil)
    if let documentData: DocumentData = (self.windowController?.document as? iRASPADocument)?.documentData
    {
      self.restoreExpandedState(nodes: documentData.projectData.rootNodes)
    }
    
    NSAnimationContext.endGrouping()
    
    setDetailViewController()
  }
  
  
  func reloadData(filter updateFilter: Bool)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      let savedObserveNotifications: Bool = observeNotifications
      self.observeNotifications = false
    
      let projectTreeController: ProjectTreeController = document.documentData.projectData
      let cloudKitTreeController: ProjectTreeController = Cloud.shared.projectData
      
      if (updateFilter)
      {
        projectTreeController.updateFilteredNodes()
        cloudKitTreeController.updateFilteredNodes()
      }
    
      // // Drops all the visible row views and cell views, and re-acquires them all. The selection is lost.
      self.projectOutlineView?.reloadData()
      
      if (filterContent)
      {
        self.projectOutlineView?.expandItem(nil, expandChildren: true)
      }
      
      let updatedSelectedIndex: NSMutableIndexSet = NSMutableIndexSet()
      
      
      
      if let selectedNode = projectTreeController.selectedTreeNode
      {
        projectTreeController.selectedTreeNodes.insert(selectedNode)
      }
      for node in projectTreeController.selectedNodes
      {
        if let row: Int = self.projectOutlineView?.row(forItem: node), row >= 0
        {
          updatedSelectedIndex.add(row)
        }
      }
      
      if let selectedNode = cloudKitTreeController.selectedTreeNode
      {
        cloudKitTreeController.selectedTreeNodes.insert(selectedNode)
      }
      for node in cloudKitTreeController.selectedNodes
      {
        if let row: Int = self.projectOutlineView?.row(forItem: node), row >= 0
        {
          updatedSelectedIndex.add(row)
        }
      }
      
      self.projectOutlineView?.selectRowIndexes(updatedSelectedIndex as IndexSet, byExtendingSelection: false)
      
      self.syncProjectRowViewHighlights()
      self.syncProjectListCellBackgroundStyles()
      
      self.observeNotifications = savedObserveNotifications
    }
  }
  
  
  
  var selectedProject: ProjectTreeNode?
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      if let projectTreeNode = document.documentData.projectData.selectedTreeNode
      {
        return projectTreeNode
      }
    }
    return nil
  }
  
  // MARK: Set and update detail views
  // =====================================================================
  
  func setDetailViewController()
  {
    if let proxyProject: ProjectTreeNode = selectedProject,
       let projectStructureNode = proxyProject.representedObject.loadedProjectStructureNode
    {
      let sceneList: [SceneList] = [projectStructureNode.sceneList]
      let selectedArrangedObjects: [Any] = projectStructureNode.sceneList.scenes.isEmpty ? [[]] : sceneList
      let arrangedObjects: [Any] = projectStructureNode.sceneList.scenes.isEmpty ? [[]] : sceneList
      
      windowController?.setPageControllerObjects(arrangedObjects: arrangedObjects,  selectedArrangedObjects: selectedArrangedObjects, selectedIndex: 0)
      
      let secondArrangedObjects: [Any] = [projectStructureNode.sceneList.selectedScene?.selectedMovie?.selectedFrame ?? [] ]
      
      windowController?.setPageControllerFrameObject(arrangedObjects: secondArrangedObjects, selectedIndex: 0)
    }
    else
    {
      windowController?.setPageControllerObjects(arrangedObjects: [[]], selectedArrangedObjects: [[]], selectedIndex: 0)
      windowController?.setPageControllerFrameObject(arrangedObjects: [[]], selectedIndex: 0)
    }
  }
  
  // MARK: Switch to selected project
  // =====================================================================
  
  
  // Switches to a new current project. Occurs in 3 cases:
  // (1) when click on by the mouse to select a project or using the up/down-arrow keys ('outlineViewSelectionDidChange')
  // (2) when deleting the selection and the current project is set to nil
  // (3) after undo/redo
  func switchToCurrentProject()
  {
    if let proxyProject: ProjectTreeNode = selectedProject,
       let projectOutlineView = self.projectOutlineView,
       let windowController: iRASPAWindowController = self.windowController,
       let document: iRASPADocument = windowController.currentDocument
    {
      //windowController.infoPanel?.showInfoItem(item: MaterialsInfoPanelItemView(image: proxyProject.displayIcon, message: proxyProject.displayName))
      
      self.projectOutlineView?.makeItemVisible(item: proxyProject)
      if let row = self.projectOutlineView?.row(forItem: proxyProject)
      {
        self.projectOutlineView?.scrollRowToVisible(row)
        self.projectOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
        self.syncProjectListCellBackgroundStyles()
      }
    
      do
      {
        try proxyProject.unwrapProject(outlineView: projectOutlineView, queue: self.projectQueue, colorSets: document.colorSets, forceFieldSets: document.forceFieldSets, reloadCompletionBlock: {
                self.switchToCurrentProject()
          })
          
        proxyProject.representedObject.loadedProjectStructureNode?.undoManager = proxyProject.representedObject.undoManager
      }
      catch let error
      {
        LogQueue.shared.error(destination: self.windowController, message: "(\(proxyProject.displayName))" + error.localizedDescription)
      }
      
      
      if let _: ProjectGroup = proxyProject.representedObject.project as? ProjectGroup
      {
        self.windowController?.masterTabViewController?.selectedTabViewItemIndex = DetailTabViewController.ProjectViewType.directoryBrowser.rawValue
        self.windowController?.detailTabViewController?.selectedTabViewItemIndex = DetailTabViewController.ProjectViewType.directoryBrowser.rawValue
      }
      
      if proxyProject.representedObject.projectType == .VASP
      {
        self.windowController?.masterTabViewController?.selectedTabViewItemIndex = DetailTabViewController.ProjectViewType.structureVisualisation.rawValue
        self.windowController?.detailTabViewController?.selectedTabViewItemIndex = DetailTabViewController.ProjectViewType.VASP.rawValue
      }
      
      if let projectStructureNode: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode
      {
        // if no camera present yet (e.g. after cif-import), create one
        if projectStructureNode.renderCamera == nil
        {
          projectStructureNode.renderCamera = RKCamera()
          projectStructureNode.renderCamera?.initialized = true
          projectStructureNode.allObjects.forEach{$0.reComputeBoundingBox()}
          if let renderCamera = projectStructureNode.renderCamera
          {
            renderCamera.resetForNewBoundingBox(projectStructureNode.renderBoundingBox)
            renderCamera.resetCameraDistance()
          }
        }
        
        // adjust the camera to a possible change of the window-size
        if let renderCamera = projectStructureNode.renderCamera
        {
          if let size: CGSize = self.windowController?.detailTabViewController?.renderViewController?.renderViewController.viewBounds
          {
            renderCamera.resetForNewBoundingBox(projectStructureNode.renderBoundingBox)
            renderCamera.updateCameraForWindowResize(width: Double(size.width), height: Double(size.height))
            renderCamera.resetCameraDistance()
          }
        }
        
        projectStructureNode.setInitialSelectionIfNeeded()
        projectStructureNode.renderBackgroundCachedImage = projectStructureNode.drawGradientCGImage()
        self.windowController?.masterTabViewController?.selectedTabViewItemIndex = DetailTabViewController.ProjectViewType.structureVisualisation.rawValue
        self.windowController?.detailTabViewController?.selectedTabViewItemIndex = DetailTabViewController.ProjectViewType.structureVisualisation.rawValue
      }
      
      // propagate proxyProject
      self.windowController?.propagate(proxyProject, toChildrenOf: self.windowController!.contentViewController!)
      
      // update the render-view
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      
      self.setDetailViewController()
      
      // create a thumbnail if not created before
      if let projectStructureNode: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
         let camera: RKCamera = projectStructureNode.renderCamera,
         proxyProject.thumbnail == nil
      {
        //try? proxyProject.thumbnail?.write(to: URL(fileURLWithPath: "/Users/dubbelda/Downloads/12345.png"))
        let thumbnailSize: NSSize = NSSize(width: 96, height: 84)
        //let thumbnailSize: NSSize = NSSize(width: 160, height: 140)
        let camera: RKCamera = RKCamera(camera: camera)
        camera.initialized = true
        camera.resetPercentage = 0.85
        camera.resetForNewBoundingBox(projectStructureNode.renderBoundingBox)
        camera.resetCameraDistance()
        camera.updateCameraForWindowResize(width: Double(thumbnailSize.width), height: Double(thumbnailSize.height))
        
        if let data: Data = self.windowController?.detailTabViewController?.renderViewController?.thumbnail(size: thumbnailSize, camera: camera)
        {
          proxyProject.thumbnail = data
        }
      }
      
      self.windowController?.infoPanel?.showInfoItem(item: MaterialsInfoPanelItemView(image: proxyProject.infoPanelIcon, message: proxyProject.representedObject.infoPanelString))
    }
    else
    {
      // propagate proxyProject
      if let contentVC = self.windowController?.contentViewController
      {
        self.windowController?.propagate(nil, toChildrenOf: contentVC)
      }
      
      // update the render-view
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.infoPanel?.showInfoItem(item: MaterialsInfoPanelItemView(image: nil, message: ""))
      
      self.setDetailViewController()
    }
  }
  

  // Keep the TreeController's selection in-sync with the NSOutlineView
  // This method may be called multiple times with one new index added to the existing selection to find out if a particular index
  // can be selected when the user is extending the selection with the keyboard or mouse.
  // purpose: (1) restrict the selection to certain nodes, (2) keep controller's selection up to date.
  func outlineView(_ outlineView: NSOutlineView, selectionIndexesForProposedSelection proposedSelectionIndexes: IndexSet) -> IndexSet
  {
    let allowedSelection: NSMutableIndexSet = NSMutableIndexSet()
    
    if let document = windowController?.document as? iRASPADocument
    {
      for index in proposedSelectionIndexes
      {
        if let node: ProjectTreeNode = self.projectOutlineView?.item(atRow: index) as? ProjectTreeNode
        {
          // do not allow the selection of loading nodes
          if(node.representedObject.isLoading)
          {
            return self.projectOutlineView?.selectedRowIndexes ?? IndexSet()
          }
          
          // do not allow the selection of root nodes like GALLERY, LOCAL PROJECTS, and ICLOUD PUBLIC
          if document.documentData.projectData.rootNodes.contains(node)
          {
            return self.projectOutlineView?.selectedRowIndexes ?? IndexSet()
          }
          
          // do not allow the selection of cloud-nodes when disconnected from the network
          if node.isDescendantOfNode(document.documentData.cloudRootNode), !connectedToNetwork()
          {
            return self.projectOutlineView?.selectedRowIndexes ?? IndexSet()
          }
        
          // allow selection of already loaded projects or projects that can be lazily loaded on request
          allowedSelection.add(index)
        }
      }
    }
      
      
    // when loading a large project, clicking the project is not allowed but still changes the selection
    // check if that happens and then return the old selection
    if(proposedSelectionIndexes.count == 1)
    {
      if let selectedRow: Int = proposedSelectionIndexes.first,
         let node: ProjectTreeNode = self.projectOutlineView?.item(atRow: selectedRow) as? ProjectTreeNode,
         node.showsImportProgress
      {
        // if the project is not present then it can not be selected unless it is loaded lazily
        return self.projectOutlineView?.selectedRowIndexes ?? IndexSet()
      }
    }
    
    return nonEmptyProjectSelection(from: allowedSelection as IndexSet, in: outlineView)
  }

  
  func outlineViewSelectionDidChange(_ aNotification: Notification)
  {
    if self.observeNotifications
    {
      if let projectOutlineView = self.projectOutlineView,
         let document = windowController?.document as? iRASPADocument
      {
        if let undoManager = document.undoManager, undoManager.isUndoing || undoManager.isRedoing
        {
          return
        }
        let projectTreeController: ProjectTreeController = document.documentData.projectData
        
        if projectOutlineView.selectedRowIndexes.isEmpty,
           projectOutlineView.numberOfRows > 0
        {
          ensureProjectListSelection(treeController: projectTreeController)
          reloadSelection()
          return
        }
        
        var projectSelectedTreeNode: ProjectTreeNode? = document.documentData.projectData.selectedTreeNode
        if let oldSelectedRow: Int = self.projectOutlineView?.row(forItem: projectSelectedTreeNode),
           let selectedRows: IndexSet = self.projectOutlineView?.selectedRowIndexes,
           let selectedRow: Int = self.projectOutlineView?.selectedRow, selectedRow >= 0
        {
          var projectSelectedTreeNodes: Set<ProjectTreeNode> = []
            
          if((selectedRows.count == 1) || (!selectedRows.contains(oldSelectedRow)))
          {
            if let projectTreeNode: ProjectTreeNode = self.projectOutlineView?.item(atRow: selectedRow) as? ProjectTreeNode
            {
              projectSelectedTreeNode = projectTreeNode
              projectSelectedTreeNodes.insert(projectTreeNode)
            }
          }
          else
          {
            self.projectOutlineView?.selectRowIndexes(IndexSet(integer: oldSelectedRow), byExtendingSelection: true)
            syncProjectRowViewHighlights()
            syncProjectListCellBackgroundStyles()
          }
            
          for row in projectOutlineView.selectedRowIndexes
          {
            if let selectedNode: ProjectTreeNode = self.projectOutlineView?.item(atRow: row) as? ProjectTreeNode
            {
              projectSelectedTreeNodes.insert(selectedNode)
            }
          }
          
          if projectSelectedTreeNode !== projectTreeController.selectedTreeNode ||
             projectSelectedTreeNodes != projectTreeController.selectedTreeNodes
          {
            self.setCurrentSelection(treeController: projectTreeController, newValue: (projectSelectedTreeNode,projectSelectedTreeNodes), oldValue: (projectTreeController.selectedTreeNode, projectTreeController.selectedTreeNodes))
          }
        }
      }
    }
  }
  
  func pageControllerArrangedObjectsDidChange(_ notification: Notification)
  {
    if let document: iRASPADocument = windowController?.document as? iRASPADocument,
       let selectedIndex: Int = notification.userInfo?["selectedIndex"] as? Int
    {
      let treeController: ProjectTreeController = document.documentData.projectData
      
      if let proxyProject = treeController.selectedTreeNode,
         let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode
      {
        let movies: [Movie] = project.sceneList.scenes.flatMap{$0.movies}
        guard movies.indices.contains(selectedIndex) else { return }
        let movie: Movie = movies[selectedIndex]
        if let indexPath: IndexPath = project.sceneList.indexPath(movie)
        {
          // clear old selection
          project.sceneList.scenes.forEach { $0.selectedMovie = nil; $0.selectedMovies = [] }
        
          // set new selection
          let selectedScene: Scene = project.sceneList.scenes[indexPath[0]]
          let selectedMovie: Movie = selectedScene.movies[indexPath[1]]
        
          project.sceneList.selectedScene = selectedScene
        
          selectedScene.selectedMovies = [selectedMovie]
          selectedScene.selectedMovie = selectedMovie
        }
      }
    }
  }

  
  func convertSelectionToFilteredSelection()
  {
    // avoid sending notification due to selection change
    let savedObserveNotifications: Bool = observeNotifications
    observeNotifications = false
    
    if let treeController: ProjectTreeController = (windowController?.document as? iRASPADocument)?.documentData.projectData
    {
      let selectedNodes: [ProjectTreeNode] = treeController.selectedNodes
      let previousPrimary: ProjectTreeNode? = treeController.selectedTreeNode
      
      treeController.setSelectedNodes([])
      
      self.projectOutlineView?.selectRowIndexes(IndexSet(), byExtendingSelection: false)
      
      var visibleSelected: [ProjectTreeNode] = []
      for node in selectedNodes
      {
        if let row: Int = self.projectOutlineView?.row(forItem: node), row >= 0
        {
          treeController.addSelectionNode(node)
          visibleSelected.append(node)
          self.projectOutlineView?.selectRowIndexes(NSIndexSet(index: row) as IndexSet, byExtendingSelection: true)
        }
      }
      if let prev = previousPrimary, !visibleSelected.contains(where: { $0 === prev })
      {
        treeController.selectedTreeNode = visibleSelected.first
      }
    }
    
    observeNotifications = savedObserveNotifications
  }
  
  
  func deleteSelection()
  {
    let useBatchUpdates: Bool = !filterContent
    if useBatchUpdates
    {
      NSAnimationContext.beginGrouping()
      self.projectOutlineView?.beginUpdates()
    }
    
    if let indexes: IndexSet = self.projectOutlineView?.selectedRowIndexes, (indexes.count > 0)
    {
      let deletableProjects: [ProjectTreeNode] = indexes.compactMap{self.projectOutlineView?.item(atRow: $0) as? ProjectTreeNode}.filter{$0.isEditable}
      if let document: iRASPADocument = windowController?.document as? iRASPADocument, deletableProjects.count > 0
      {
        document.undoManager?.beginUndoGrouping()
        let treeController: ProjectTreeController = document.documentData.projectData
        
        // save-off the current selection for undo/redo
        self.setCurrentSelection(treeController: treeController, newValue: (nil,[]), oldValue: (treeController.selectedTreeNode, treeController.selectedTreeNodes))
        
        // Deduplicate & sort descending by indexPath so child nodes are removed before parents
        let nodesToRemove: [ProjectTreeNode] = Array(Set(deletableProjects.filter { $0.isDescendantOfNode(document.documentData.projectRootNode) })).sorted { $0.indexPath > $1.indexPath }
        for node in nodesToRemove
        {
          self.removeNode(node, fromItem: node.parentNode, atIndex: node.indexPath.last ?? 0)
        }
        
        document.undoManager?.endUndoGrouping()
      }
    }
    
    if useBatchUpdates
    {
      self.projectOutlineView?.endUpdates()
      NSAnimationContext.endGrouping()
    }
    self.reloadSelection()
  }

  
  // MARK: Search and filter
  // =====================================================================
  
  
  @IBAction func updateFilterAction(_ sender: NSSearchField)
  {
    let searchString: String = sender.stringValue
    
    if (searchString.isEmpty)
    {
      // restore no filtering
      if let document: iRASPADocument = windowController?.document as? iRASPADocument
      {
        let savedObserveNotifications = observeNotifications
        self.observeNotifications = false

        document.documentData.projectData.filterPredicate = {_ in return true}
        document.documentData.projectData.updateFilteredNodes()
        
        // reload before toggling filterContent so expand/collapse/scroll act on full unfiltered rows
        self.projectOutlineView?.reloadItem(nil, reloadChildren: true)
        filterContent = false
        self.reloadSelection()
      
        self.observeNotifications = savedObserveNotifications
        
        self.windowController?.detailTabViewController?.directoryViewController?.reloadData()
      }
    }
    else
    {
      // filter
      if let document: iRASPADocument = windowController?.document as? iRASPADocument
      {
        let savedObserveNotifications = observeNotifications
        self.observeNotifications = false

        document.documentData.projectData.filterPredicate = {[weak document]
          projectTreeNode in
          
          // always show the local project root to allow dragging matching nodes to the local projects
          if (projectTreeNode === document?.documentData.projectRootNode) ||
            (projectTreeNode === document?.documentData.projectLocalRootNode)
          {
            return true
          }
          
          let nodeString = projectTreeNode.displayName 
          return nodeString.range(of: searchString, options: [.caseInsensitive,.regularExpression]) != nil
        }
        
        document.documentData.projectData.updateFilteredNodes()
        filterContent = true
        
        // reload all available items, expand all filtered branches, then sync selection
        self.projectOutlineView?.reloadData()
        self.projectOutlineView?.expandItem(nil, expandChildren: true)
        self.convertSelectionToFilteredSelection()
        self.reloadSelection()

        self.observeNotifications = savedObserveNotifications
        
        self.windowController?.detailTabViewController?.directoryViewController?.reloadData()
      }
    }
    
  }
  
  // MARK: NSOutlineView rename on double-click
  // =====================================================================
  
  
  @objc func projectOutlineViewDoubleClick(_ sender: AnyObject)
  {
    if let clickedRow: Int = self.projectOutlineView?.clickedRow, clickedRow >= 0,
       let projectTreeNode: ProjectTreeNode = self.projectOutlineView?.item(atRow: clickedRow) as? ProjectTreeNode, projectTreeNode.isEditable
    {
      if let view: NSTableCellView = self.projectOutlineView?.view(atColumn: 0, row: clickedRow, makeIfNecessary: true) as? NSTableCellView,
         let textField = view.textField as? TableListNameTextField
      {
        textField.beginRenaming()
        view.window?.makeFirstResponder(textField)
      }
    }
  }
  
  
  func setProjectDisplayName(_ projectTreeNode: ProjectTreeNode, to newValue: String)
  {
    let oldName: String = projectTreeNode.displayName
    guard oldName != newValue else { return }
    
    if let document: iRASPADocument = windowController?.document as? iRASPADocument,
       let undoManager = document.undoManager
    {
      undoManager.registerUndo(withTarget: self, handler: {$0.setProjectDisplayName(projectTreeNode, to: oldName)})
      
      if !undoManager.isUndoing
      {
        undoManager.setActionName(NSLocalizedString("Change Project Name", comment: ""))
      }
      projectTreeNode.displayName = newValue
      projectTreeNode.representedObject.displayName = newValue
      projectTreeNode.representedObject.isEdited = true
      
      if filterContent
      {
        document.documentData.projectData.updateFilteredNodes()
        self.projectOutlineView?.reloadData()
        self.reloadSelection()
      }
      else if let row: Int = self.projectOutlineView?.row(forItem: projectTreeNode), row >= 0,
              let column: Int = self.projectOutlineView?.column(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "displayNameColumn")), column >= 0
      {
        self.projectOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
      }
      self.syncProjectListCellBackgroundStyles()
      if document.documentData.projectData.selectedTreeNode === projectTreeNode
      {
        self.windowController?.infoPanel?.showInfoItem(item: MaterialsInfoPanelItemView(image: projectTreeNode.infoPanelIcon, message: projectTreeNode.infoPanelString))
      }
      self.windowController?.detailTabViewController?.directoryViewController?.reloadData()
      self.windowController?.masterTabViewController?.reloadAllProjectLists(excluding: self)
    }
  }
  
  @IBAction func changeProjectDisplayName(_ sender: NSTextField)
  {
    defer { (sender as? TableListNameTextField)?.endRenaming() }
    
    let newValue: String = sender.stringValue
    
    if let outlineView = self.projectOutlineView
    {
      let senderRow: Int = outlineView.row(for: sender)
      let row: Int = senderRow >= 0 ? senderRow : outlineView.selectedRow
      if row >= 0
      {
        if let projectTreeNode: ProjectTreeNode = outlineView.item(atRow: row) as? ProjectTreeNode,
           projectTreeNode.isEditable,
           projectTreeNode.displayName != newValue
        {
          setProjectDisplayName(projectTreeNode, to: newValue)
        }

        self.reloadData()
      }
    }
  }

  // MARK: Read-only gallery and iCloud projects
  // =====================================================================
  
  private func isReadOnlyLibraryNode(_ node: ProjectTreeNode, document: iRASPADocument) -> Bool
  {
    if document.documentData.projectData.rootNodes.contains(node)
    {
      return false
    }
    return node.isDescendantOfNode(document.documentData.galleryRootNode) ||
           node.isDescendantOfNode(document.documentData.cloudRootNode)
  }
  
  private func readOnlyLibraryTooltip(for node: ProjectTreeNode, document: iRASPADocument) -> String?
  {
    if node.isDescendantOfNode(document.documentData.galleryRootNode)
    {
      return NSLocalizedString("Gallery projects are read-only. Drag them to Local Projects to edit.", comment: "")
    }
    if node.isDescendantOfNode(document.documentData.cloudRootNode)
    {
      return NSLocalizedString("iCloud projects are read-only. Drag them to Local Projects to edit.", comment: "")
    }
    return nil
  }
  
  // MARK: Copy / Paste / Cut / Delete
  // =====================================================================
  
  // Copy is a server-side operation where the current state of the selection is stored in a snapshot stored locally in each ProjectTreeNode
  @objc func copy(_ sender: AnyObject)
  {
    if let document: iRASPADocument = self.windowController?.document as? iRASPADocument
    {
      let treeController: ProjectTreeController = document.documentData.projectData
      
      // copy&paste in via the general pasteboard
      let pasteboard = NSPasteboard.general
      
      let localRoots: [ProjectTreeNode] = treeController.findLocalRootsOfSelectedSubTrees(selection: treeController.selectedTreeNodes)
      let treeNodesToBeCopied: [ProjectTreeNode] = localRoots.sorted { a, b in
        return a.indexPath < b.indexPath
      }
      
      pasteboard.clearContents()
      pasteboard.writeObjects(treeNodesToBeCopied)
    }
  }
  
  @objc func paste(_ sender: AnyObject)
  {
    if let document: iRASPADocument = self.windowController?.document as? iRASPADocument
    {
      let pasteboard = NSPasteboard.general
      
      if let pasteboardItems: [Any] = pasteboard.readObjects(forClasses: [ProjectTreeNode.self], options: nil),
         !pasteboardItems.isEmpty,
         let selectedRow: Int = self.projectOutlineView?.selectedRow, selectedRow >= 0,
         let selectedProject: ProjectTreeNode = self.projectOutlineView?.item(atRow: selectedRow) as? ProjectTreeNode,
         let isExpandable: Bool = self.projectOutlineView?.isExpandable(selectedProject),
         let parentProject: ProjectTreeNode = self.projectOutlineView?.parent(forItem: selectedProject) as? ProjectTreeNode,
         selectedProject.isDescendantOfNode(document.documentData.projectLocalRootNode)
      {
        let toItem: ProjectTreeNode = isExpandable ? selectedProject : parentProject
        var insertionIndex: Int = isExpandable ? 0 : ((selectedProject.indexPath.last ?? 0) + 1)
        
        let useBatchUpdates: Bool = !filterContent
        if useBatchUpdates
        {
          self.projectOutlineView?.beginUpdates()
        }
        
        for pasteboardItem in pasteboardItems
        {
          if let projectTreeNode = pasteboardItem as? ProjectTreeNode
          {
            // give the projects new uuid's, unless they are cloud-stored projects
            projectTreeNode.flattenedNodes().forEach { (node) in
              if(![.publicCloud, .privateCloud, .sharedCloud].contains(node.representedObject.storageType) || node.representedObject.lazyStatus == .loaded)
              {
                node.isEditable = true
                node.representedObject.fileNameUUID = UUID().uuidString
              }
            }
            
            self.addNode(projectTreeNode, inItem: toItem, atIndex: insertionIndex, animationOptions: [.effectGap], reloadSelection: false)
            insertionIndex += 1
          }
          else
          {
            LogQueue.shared.info(destination: self.windowController, message: "Pasted item of unknown type skipped")
          }
        }
        document.documentData.projectData.updateFilteredNodes()
        document.documentData.projectData.updateImplicitlySelected()
        if useBatchUpdates
        {
          self.projectOutlineView?.endUpdates()
        }
        else
        {
          self.projectOutlineView?.reloadData()
          self.projectOutlineView?.expandItem(nil, expandChildren: true)
        }
        self.reloadSelection()
      }
    }
  }
  
  @objc func cut(_ sender: AnyObject)
  {
    copy(sender)
    self.deleteSelection()
  }
}

