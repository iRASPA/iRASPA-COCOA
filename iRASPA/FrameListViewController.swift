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
import RenderKit
import SymmetryKit
import iRASPAKit
import OperationKit

/// FrameListViewController controls a tableView with the frames.
///
/// Note: representedObject is a Movie (an array of type [iRASPAStructure])
class FrameListViewController: NSViewController, NSMenuItemValidation, WindowControllerConsumer, ProjectConsumer, NSTableViewDataSource, NSTableViewDelegate, Reloadable, SelectionIndex
{
  @IBOutlet private weak var framesTableView: FrameListTableView?
  
  weak var windowController: iRASPAWindowController?
  
  var observeNotifications: Bool = true
  var filterContent: Bool = false
  
  private var draggedNodes: [iRASPAObject] = []
  private var draggedIndexSet: IndexSet = IndexSet()
  
  @IBOutlet private var addContextMenu: NSMenu?
  {
    didSet
    {
      if let addContextMenu
      {
        StructureAddition.extend(addContextMenu, target: self, action: #selector(addStructurePreset(_:)))
      }
    }
  }
  
  let crystalIcon: NSImage = NSImage(named: "CrystalIcon")!
  let molecularIcon: NSImage = NSImage(named: "MolecularIcon")!
  let molecularCrystalIcon: NSImage = NSImage(named: "MolecularCrystalIcon")!
  let proteinIcon: NSImage = NSImage(named: "ProteinIcon")!
  let proteinCrystalIcon: NSImage = NSImage(named: "ProteinCrystalIcon")!
  let ellipsoidIcon: NSImage = NSImage(named: "EllipsoidIcon")!
  let ellipsoidCrystalIcon: NSImage = NSImage(named: "EllipsoidCrystalIcon")!
  let cylinderIcon: NSImage = NSImage(named: "CylinderIcon")!
  let cylinderCrystalIcon: NSImage = NSImage(named: "CylinderCrystalIcon")!
  let prismIcon: NSImage = NSImage(named: "PrismIcon")!
  let prismCrystalIcon: NSImage = NSImage(named: "PrismCrystalIcon")!
  let unknownIcon: NSImage = NSImage(named: "UnknownIcon")!
  
  lazy var frameQueue: FKOperationQueue = {
    var queue = FKOperationQueue()
    queue.name = "Structure queue"
    queue.qualityOfService = .userInitiated
    queue.maxConcurrentOperationCount = 8
    return queue
  }()
  
  lazy var copyAndPasteSerialQueue: FKOperationQueue = {
    var queue = FKOperationQueue()
    queue.name = "Structure queue"
    queue.qualityOfService = .userInitiated
    queue.maxConcurrentOperationCount = 1
    return queue
  }()
  
  
  // called when present in a storyboard
  required init?(coder aDecoder: NSCoder)
  {
    super.init(coder: aDecoder)
  }
  
  deinit
  {
    //Swift.print("deinit: FrameListViewController")
  }
  
  override func awakeFromNib()
  {
    super.awakeFromNib()
    
    self.framesTableView?.doubleAction = #selector(FrameListViewController.frameTableViewDoubleClick)
  }
  
  
  // MARK: NSViewController lifecycle
  // =====================================================================
  
  // ViewDidLoad: bounds are not yet set (do not do geometry-related etup here)
  override func viewDidLoad()
  {
    super.viewDidLoad()
    
    // add viewMaxXMargin: necessary to avoid LAYOUT_CONSTRAINTS_NOT_SATISFIABLE during swiping
    self.view.autoresizingMask = [.height, .width, .maxXMargin]
    
    self.framesTableView?.registerForDraggedTypes([NSPasteboardTypeProjectTreeNode,
                                                   NSPasteboardTypeMovie,
                                                   NSPasteboardTypeFrame])
    self.framesTableView?.registerForDraggedTypes([NSPasteboard.PasteboardType.fileURL])
    //self.framesTableView?.registerForDraggedTypes([NSPasteboard.PasteboardType.filePromise])
    
    self.framesTableView?.setDraggingSourceOperationMask(.every, forLocal: true)
    self.framesTableView?.setDraggingSourceOperationMask(.every, forLocal: false)
    
    // Draw selection in FrameTableRowView; AppKit source-list highlighting no longer works
    // reliably with layer-backed row views on recent macOS releases.
    self.framesTableView?.selectionHighlightStyle = .none
    self.framesTableView?.allowsEmptySelection = false
    self.framesTableView?.applySourceListChrome()
  }

  
  override func viewWillAppear()
  {
    super.viewWillAppear()
    
    // reload the data again after the view did appear to have the correct background for the NSTableRowViews
    self.reloadData()
    
    //windowController?.masterViewControllerTabChanged(tab: 2)
    self.setDetailViewController()
  }
  
  override func viewDidAppear()
  {
    super.viewDidAppear()
    
    // for a NSTableView in SourceList-style, a reloadData must be done when on-screen
    // resulting artificts from not doing this: lost selection when resigning first-responder (e.g. import file)
    self.reloadData()
    self.framesTableView?.window?.makeFirstResponder(self.framesTableView)
  }
  
  override func viewWillDisappear()
  {
    super.viewWillDisappear()
    // do not receive updates from detail-view page-controllers when not visible
  }
  
  // MARK: protocol ProjectConsumer
  // =====================================================================
  
  weak var proxyProject: ProjectTreeNode?
  
  // MARK: Reloading data
  // =====================================================================
  
  func reloadData()
  {
    let storedObserveNotifications: Bool = self.observeNotifications
    self.observeNotifications = false
    
    if let tableView = self.framesTableView
    {
      let allowsEmptySelection = tableView.allowsEmptySelection
      tableView.allowsEmptySelection = true
      tableView.reloadData()
      tableView.allowsEmptySelection = allowsEmptySelection
    }
    
    reloadSelection()
    setDetailViewController()
    self.observeNotifications = storedObserveNotifications
  }
  
  private func primarySelectedRow(movie: Movie, tableView: NSTableView) -> Int?
  {
    let selectedRowIndexes = tableView.selectedRowIndexes
    
    if let selectedFrame = movie.selectedFrame,
       let row = movie.frames.firstIndex(of: selectedFrame),
       selectedRowIndexes.contains(row)
    {
      return row
    }
    
    let anchorRow = tableView.selectedRow
    if anchorRow >= 0, selectedRowIndexes.contains(anchorRow)
    {
      return anchorRow
    }
    
    return selectedRowIndexes.first
  }
  
  private func ensureFrameSelectionConsistency(movie: Movie, tableView: NSTableView)
  {
    let selectedRowIndexes = tableView.selectedRowIndexes
    
    movie.selectedFrames = Set(selectedRowIndexes.compactMap { row -> iRASPAObject? in
      guard row >= 0, row < movie.frames.count else { return nil }
      return movie.frames[row]
    })
    
    if let selectedFrame = movie.selectedFrame,
       let row = movie.frames.firstIndex(of: selectedFrame),
       selectedRowIndexes.contains(row)
    {
      return
    }
    
    let anchorRow = tableView.selectedRow
    if anchorRow >= 0, selectedRowIndexes.contains(anchorRow)
    {
      movie.selectedFrame = movie.frames[anchorRow]
    }
    else if let row = selectedRowIndexes.first, row < movie.frames.count
    {
      movie.selectedFrame = movie.frames[row]
    }
    else if let frame = movie.frames.first
    {
      movie.selectedFrame = frame
      movie.selectedFrames.insert(frame)
    }
  }
  
  private func ensureFrameListSelection(movie: Movie)
  {
    if movie.selectedFrame == nil, let frame = movie.frames.first
    {
      movie.selectedFrame = frame
      movie.selectedFrames.insert(frame)
    }
    else if let selectedFrame = movie.selectedFrame
    {
      movie.selectedFrames.insert(selectedFrame)
    }
  }
  
  private func restoreFrameTableSelection(movie: Movie, tableView: NSTableView)
  {
    var indexSet = IndexSet()
    for frame in movie.selectedFrames
    {
      if let row = movie.frames.firstIndex(of: frame)
      {
        indexSet.insert(row)
      }
    }
    
    if indexSet.isEmpty, let selectedFrame = movie.selectedFrame,
       let row = movie.frames.firstIndex(of: selectedFrame)
    {
      indexSet.insert(row)
    }
    
    tableView.selectRowIndexes(indexSet, byExtendingSelection: false)
    
    if let selectedFrame = movie.selectedFrame,
       let row = movie.frames.firstIndex(of: selectedFrame)
    {
      tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: true)
    }
  }
  
  private func syncFrameListCellBackgroundStyles()
  {
    self.framesTableView?.enumerateAvailableRowViews({ (rowView, row) in
      (rowView as? SourceListStyledTableRowView)?.refreshCellBackgroundStyles()
    })
    
    DispatchQueue.main.async { [weak self] in
      self?.framesTableView?.enumerateAvailableRowViews({ (rowView, row) in
        (rowView as? SourceListStyledTableRowView)?.refreshCellBackgroundStyles()
      })
    }
  }
  
  private func syncFrameRowViewHighlight(_ rowView: FrameTableRowView, row: Int, movie: Movie, tableView: NSTableView)
  {
    guard row >= 0, row < movie.frames.count else
    {
      rowView.isSelected = false
      rowView.secondaryHighlighted = false
      rowView.needsDisplay = true
      return
    }
    
    let frame = movie.frames[row]
    let isInTableSelection = tableView.selectedRowIndexes.contains(row)
    let isInModelSelection = movie.selectedFrames.contains(frame)
    
    rowView.isSelected = isInTableSelection || isInModelSelection
    rowView.secondaryHighlighted = (row == primarySelectedRow(movie: movie, tableView: tableView))
    rowView.needsDisplay = true
  }
  
  private func syncFrameRowViewHighlights()
  {
    guard let tableView = self.framesTableView,
          let movie = self.proxyProject?.representedObject.loadedProjectStructureNode?.sceneList.selectedScene?.selectedMovie else { return }
    
    tableView.enumerateAvailableRowViews({ (rowView, row) in
      if let rowView = rowView as? FrameTableRowView
      {
        self.syncFrameRowViewHighlight(rowView, row: row, movie: movie, tableView: tableView)
      }
    })
  }
  
  // MARK: adding/removing 
  // =====================================================================
  
  func removeFrame(_ frame: iRASPAObject, atIndex index: Int, in targetMovie: Movie? = nil,
                   restoring selection: (iRASPAObject?, Set<iRASPAObject>)? = nil)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let movie: Movie = targetMovie ?? project.sceneList.selectedScene?.selectedMovie,
       index >= 0 && index < movie.frames.count
    {
      let isDisplayedMovie: Bool = (project.sceneList.selectedScene?.selectedMovie === movie)
      project.undoManager.registerUndo(withTarget: self, handler: {$0.addFrame(frame, atIndex: index, in: movie, selecting: selection != nil)})
      project.isEdited = true
      (self.windowController?.document as? NSDocument)?.recordProjectChange(undoManager: project.undoManager)
      
      let previousObserve: Bool = self.observeNotifications
      self.observeNotifications = false
      
      let removedFrame = movie.frames.remove(at: index)
      if movie.selectedFrame == removedFrame
      {
        movie.selectedFrame = nil
      }
      movie.selectedFrames.remove(removedFrame)
      if let selection { (movie.selectedFrame, movie.selectedFrames) = selection }
      self.ensureFrameListSelection(movie: movie)
      
      if isDisplayedMovie
      {
        self.framesTableView?.beginUpdates()
        self.framesTableView?.removeRows(at: IndexSet(integer: index), withAnimation: .slideLeft)
        self.framesTableView?.endUpdates()
      }
      self.observeNotifications = previousObserve
      
      if isDisplayedMovie
      {
        self.reloadSelection()
      }
      self.setDetailViewController()
      
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: project.renderStructures)
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    }
  }
  
  func addFrame(_ frame: iRASPAObject, atIndex index: Int, in targetMovie: Movie? = nil, selecting: Bool = false)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let movie: Movie = targetMovie ?? project.sceneList.selectedScene?.selectedMovie
    {
      let isDisplayedMovie: Bool = (project.sceneList.selectedScene?.selectedMovie === movie)
      let clampedIndex: Int = min(max(0, index), movie.frames.count)
      let previous = selecting ? (movie.selectedFrame, movie.selectedFrames) : nil
      project.undoManager.registerUndo(withTarget: self, handler: {
        $0.removeFrame(frame, atIndex: clampedIndex, in: movie, restoring: previous)
      })
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Add frame(s)", comment: "Add frame"))
      }
      project.isEdited = true
      (self.windowController?.document as? NSDocument)?.recordProjectChange(undoManager: project.undoManager)
      
      let previousObserve: Bool = self.observeNotifications
      self.observeNotifications = false
      movie.frames.insert(frame, at: clampedIndex)
      if isDisplayedMovie
      {
        self.framesTableView?.beginUpdates()
        self.framesTableView?.insertRows(at: IndexSet(integer: clampedIndex), withAnimation: .slideRight)
        self.framesTableView?.endUpdates()
      }
      if selecting || movie.selectedFrame == nil
      {
        movie.selectedFrame = frame
        movie.selectedFrames = [frame]
      }
      self.observeNotifications = previousObserve
      
      if isDisplayedMovie
      {
        self.reloadSelection()
      }
      self.setDetailViewController()
      
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: project.renderStructures)
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    }
  }
  
  func moveFrame(fromIndex: Int, toIndex: Int, in targetMovie: Movie? = nil)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let movie: Movie = targetMovie ?? project.sceneList.selectedScene?.selectedMovie,
       fromIndex >= 0 && fromIndex < movie.frames.count
    {
      let isDisplayedMovie: Bool = (project.sceneList.selectedScene?.selectedMovie === movie)
      let clampedToIndex: Int = min(max(0, toIndex), max(0, movie.frames.count - 1))
      guard fromIndex != clampedToIndex else { return }
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Reorder frames", comment: "Reorder frames"))
      }
      project.undoManager.registerUndo(withTarget: self, handler: {$0.moveFrame(fromIndex: clampedToIndex, toIndex: fromIndex, in: movie)})
      project.isEdited = true
      (self.windowController?.document as? NSDocument)?.recordProjectChange(undoManager: project.undoManager)
      
      let previousObserve: Bool = self.observeNotifications
      self.observeNotifications = false
      let frame = movie.frames.remove(at: fromIndex)
      movie.frames.insert(frame, at: clampedToIndex)
      if isDisplayedMovie
      {
        self.framesTableView?.beginUpdates()
        self.framesTableView?.removeRows(at: IndexSet(integer: fromIndex), withAnimation: [])
        self.framesTableView?.insertRows(at: IndexSet(integer: clampedToIndex), withAnimation: [.effectGap])
        self.framesTableView?.endUpdates()
      }
      self.observeNotifications = previousObserve
      
      if isDisplayedMovie
      {
        self.reloadSelection()
      }
      self.setDetailViewController()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    }
  }


  // MARK: NSTableView required method
  // =====================================================================
  

  func numberOfRows(in aTableView: NSTableView) -> Int
  {
    if let movie: Movie = (self.proxyProject?.representedObject.loadedProjectStructureNode)?.sceneList.selectedScene?.selectedMovie
    {
      return movie.frames.count
    }
    return 0
  }

  
  
  func tableView(_ tableView: NSTableView, viewFor viewForTableColumn: NSTableColumn?, row: Int) -> NSView?
  {
    if let projectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let movie: Movie = projectStructureNode.sceneList.selectedScene?.selectedMovie,
       let view: FrameTableCellView = self.framesTableView?.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "frameName"), owner: self) as? FrameTableCellView,
       row < movie.frames.count
    {
      let frame = movie.frames[row]
      view.textField?.stringValue = frame.object.displayName
      (view.textField as? TableListNameTextField)?.endRenaming()
      (view.imageView as? TableImageViewIcon)?.image = frame.infoPanelIcon
      
      let isSelectedInTable = tableView.selectedRowIndexes.contains(row)
      let isSelectedInModel = movie.selectedFrames.contains(frame)
      view.backgroundStyle = (isSelectedInTable || isSelectedInModel) ? .emphasized : .normal
      view.syncSelectionAppearance(for: view.backgroundStyle)
      
      return view
    }
    return nil
  }
  
  func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat
  {
    return 18.0
  }

  
  // MARK: Row-view
  // =====================================================================
  
  
  func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView?
  {
    if let rowView: FrameTableRowView = self.framesTableView?.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "frameTableRowView"), owner: self) as? FrameTableRowView
    {
      if let selectedMovie: Movie = self.proxyProject?.representedObject.loadedProjectStructureNode?.sceneList.selectedScene?.selectedMovie
      {
        syncFrameRowViewHighlight(rowView, row: row, movie: selectedMovie, tableView: tableView)
      }
      else
      {
        rowView.isSelected = false
        rowView.secondaryHighlighted = false
        rowView.needsDisplay = true
      }
      return rowView
    }
    return nil
  }
  
  func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int)
  {
    if let rowView = rowView as? FrameTableRowView,
       let selectedMovie: Movie = self.proxyProject?.representedObject.loadedProjectStructureNode?.sceneList.selectedScene?.selectedMovie
    {
      syncFrameRowViewHighlight(rowView, row: row, movie: selectedMovie, tableView: tableView)
    }
  }
  
  func tableView(_ tableView: NSTableView, didRemove rowView: NSTableRowView, forRow row: Int)
  {
    if (row<0)
    {
      (rowView as? FrameTableRowView)?.isSelected = false
      (rowView as? FrameTableRowView)?.secondaryHighlighted = false
    }
  }
  
  // MARK: NSOutlineView rename on double-click
  // =====================================================================
  
  @objc func frameTableViewDoubleClick(_ sender: AnyObject)
  {
    if let proxyProject = self.proxyProject, proxyProject.isEditable,
       let clickedRow: Int = self.framesTableView?.clickedRow, clickedRow >= 0
    {
      if let view: NSTableCellView = self.framesTableView?.view(atColumn: 0, row: clickedRow, makeIfNecessary: true) as? NSTableCellView,
         let textField = view.textField as? TableListNameTextField
      {
        textField.beginRenaming()
        view.window?.makeFirstResponder(textField)
      }
    }
  }
  
  func setFrameDisplayName(_ frame: iRASPAObject, to newValue: String, in targetMovie: Movie? = nil)
  {
    if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
    {
      let movie: Movie? = targetMovie ?? project.sceneList.selectedScene?.selectedMovie
      let oldName: String = frame.object.displayName
      project.undoManager.registerUndo(withTarget: self, handler: {$0.setFrameDisplayName(frame, to: oldName, in: movie)})
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Change frame name", comment: "Change frame name"))
      }
      
      frame.object.displayName = newValue
      
      // reload item in the tableView if its movie is displayed
      if let selectedMovie: Movie = project.sceneList.selectedScene?.selectedMovie,
         let row: Int = selectedMovie.frames.firstIndex(of: frame)
      {
        self.framesTableView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
        self.syncFrameListCellBackgroundStyles()
        if selectedMovie.selectedFrame === frame
        {
          self.windowController?.infoPanel?.showInfoItem(item: MaterialsInfoPanelItemView(image: frame.infoPanelIcon, message: frame.infoPanelString))
        }
      }
      self.windowController?.detailTabViewController?.renderViewController?.reloadSequenceStrip()
      
      project.isEdited = true
      (self.windowController?.document as? NSDocument)?.recordProjectChange(undoManager: project.undoManager)
    }
  }
  
  @IBAction func changeFrameDisplayName(_ sender: NSTextField)
  {
    defer { (sender as? TableListNameTextField)?.endRenaming() }
    
    if let row: Int = self.framesTableView?.row(for: sender), row >= 0,
       let proxyProject = self.proxyProject, proxyProject.isEditable,
       let project: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let selectedScene: Scene = project.sceneList.selectedScene,
       let selectedMovie: Movie = selectedScene.selectedMovie,
       row < selectedMovie.frames.count
    {
      let newValue: String = sender.stringValue
      
      let frame = selectedMovie.frames[row]
      if frame.object.displayName != newValue
      {
        self.setFrameDisplayName(frame, to: newValue)
      }
    }
  }
  
  
  // MARK: keyboard handling
  // =====================================================================
  
  
  override func keyDown(with theEvent: NSEvent)
  {
    self.interpretKeyEvents([theEvent])
  }
  
  override func deleteBackward(_ sender: Any?)
  {
    guard self.proxyProject?.isEditable == true else { return }
    deleteSelection()
  }
  
  
  override func deleteForward(_ sender: Any?)
  {
    guard self.proxyProject?.isEditable == true else { return }
    deleteSelection()
  }

  // MARK: Editing 
  // =====================================================================
  
  func insertSelectedFrames(_ frames: [iRASPAObject], at indexSet: IndexSet, newSelectedFrame: iRASPAObject?, newSelection: Set<iRASPAObject>, in targetMovie: Movie? = nil)
  {
    if let proxyProject = self.proxyProject,
       let project = proxyProject.representedObject.loadedProjectStructureNode,
       let movie: Movie = targetMovie ?? project.sceneList.selectedScene?.selectedMovie
    {
      let isDisplayedMovie: Bool = (project.sceneList.selectedScene?.selectedMovie === movie)
      let currentSelectedFrame: iRASPAObject? = movie.selectedFrame
      let currentSelection: Set<iRASPAObject> = movie.selectedFrames
      
      let previousObserve: Bool = self.observeNotifications
      self.observeNotifications = false
      if isDisplayedMovie { self.framesTableView?.beginUpdates() }
      
      for (i, index) in indexSet.enumerated() where i < frames.count
      {
        let clampedIndex: Int = min(max(0, index), movie.frames.count)
        movie.frames.insert(frames[i], at: clampedIndex)
        if isDisplayedMovie
        {
          self.framesTableView?.insertRows(at: IndexSet(integer: clampedIndex), withAnimation: .slideRight)
        }
      }
      
      movie.selectedFrame = newSelectedFrame
      movie.selectedFrames = newSelection
      
      if isDisplayedMovie { self.framesTableView?.endUpdates() }
      self.observeNotifications = previousObserve
      
      project.undoManager.registerUndo(withTarget: self, handler: {$0.deleteSelectedFrames(frames, from: indexSet, newSelectedFrame: currentSelectedFrame, newSelection: currentSelection, in: movie)})
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Insert selection", comment: "Insert selection"))
      }
      project.isEdited = true
      (self.windowController?.document as? NSDocument)?.recordProjectChange(undoManager: project.undoManager)
      
      if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure}), !renderStructures.isEmpty
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      
      if isDisplayedMovie
      {
        self.reloadSelection()
      }
      self.setDetailViewController()
      
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    }
  }
  
  func deleteSelectedFrames(_ frames: [iRASPAObject], from indexSet: IndexSet, newSelectedFrame: iRASPAObject?, newSelection: Set<iRASPAObject>, in targetMovie: Movie? = nil)
  {
    if let proxyProject = self.proxyProject,
       let project = proxyProject.representedObject.loadedProjectStructureNode,
       let movie: Movie = targetMovie ?? project.sceneList.selectedScene?.selectedMovie
    {
      let isDisplayedMovie: Bool = (project.sceneList.selectedScene?.selectedMovie === movie)
      let currentSelectedFrame: iRASPAObject? = movie.selectedFrame
      let currentSelection: Set<iRASPAObject> = movie.selectedFrames
      
      project.undoManager.registerUndo(withTarget: self, handler: {$0.insertSelectedFrames(frames, at: indexSet, newSelectedFrame: currentSelectedFrame, newSelection: currentSelection, in: movie)})
      
      let previousObserve: Bool = self.observeNotifications
      self.observeNotifications = false
      if isDisplayedMovie { self.framesTableView?.beginUpdates() }
      
      for index in indexSet.reversed() where index >= 0 && index < movie.frames.count
      {
        movie.frames.remove(at: index)
        if isDisplayedMovie
        {
          self.framesTableView?.removeRows(at: IndexSet(integer: index), withAnimation: .slideLeft)
        }
      }
      
      movie.selectedFrame = newSelectedFrame
      movie.selectedFrames = newSelection
      
      if isDisplayedMovie { self.framesTableView?.endUpdates() }
      self.observeNotifications = previousObserve
      
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(NSLocalizedString("Delete selection", comment: "Delete selection"))
      }
      project.isEdited = true
      (self.windowController?.document as? NSDocument)?.recordProjectChange(undoManager: project.undoManager)
      
      if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure}), !renderStructures.isEmpty
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      
      if isDisplayedMovie
      {
        self.reloadSelection()
      }
      self.setDetailViewController()
      
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    }
  }
  
  func deleteSelection()
  {
    if let proxyProject = self.proxyProject, proxyProject.isEditable,
       let project = proxyProject.representedObject.loadedProjectStructureNode,
       let selectedScene: Scene = project.sceneList.selectedScene,
       let selectedMovie: Movie = selectedScene.selectedMovie,
       let indexSet: IndexSet = self.framesTableView?.selectedRowIndexes, !indexSet.isEmpty
    {
      let validIndexSet: IndexSet = indexSet.filteredIndexSet { $0 >= 0 && $0 < selectedMovie.frames.count }
      guard !validIndexSet.isEmpty else { return }
      let selectedFrames: [iRASPAObject] = validIndexSet.map { selectedMovie.frames[$0] }
      
      var newSelectedFrame: iRASPAObject? = nil
      var newSelection: Set<iRASPAObject> = []
      
      if let first: Int = IndexSet(integersIn: 0..<selectedMovie.frames.count).subtracting(validIndexSet).first
      {
        newSelectedFrame = selectedMovie.frames[first]
        newSelection.insert(selectedMovie.frames[first])
      }
      
      self.deleteSelectedFrames(selectedFrames, from: validIndexSet, newSelectedFrame: newSelectedFrame, newSelection: newSelection, in: selectedMovie)
    }
  }
  
  // MARK: Set and update detail views
  // =====================================================================
  
  func setDetailViewController()
  {
    defer { windowController?.detailTabViewController?.renderViewController?.builder?.modelChanged() }
    if let proxyProject = self.proxyProject,
       let project = proxyProject.representedObject.loadedProjectStructureNode,
       let selectedScene: Scene = project.sceneList.selectedScene,
       let selectionMovie: Movie = selectedScene.selectedMovie
    {
      let selectedArrangedObjects: [Any] = project.sceneList.selectedScene?.selectedMovie?.selectedFrames.compactMap{$0} ?? [[]]
      let frames: [iRASPAObject] = selectionMovie.allIRASPObjects
      let arrangedObjects: [Any] = frames.isEmpty ? [[]] : frames
      
      if let selectedFrame: iRASPAObject = selectionMovie.selectedFrame,
         let selectionIndex: Int = selectionMovie.frames.firstIndex(of: selectedFrame)
      {
        self.windowController?.setPageControllerObjects(arrangedObjects: arrangedObjects, selectedArrangedObjects: selectedArrangedObjects, selectedIndex: selectionIndex)
      
        self.windowController?.setPageControllerFrameObject(arrangedObjects: arrangedObjects,  selectedIndex: selectionIndex)
      }
      else
      {
        self.windowController?.setPageControllerObjects(arrangedObjects: [[]], selectedArrangedObjects: [[]], selectedIndex: 0)
        
        self.windowController?.setPageControllerFrameObject(arrangedObjects: [[]],  selectedIndex: 0)
      }
    }
    else
    {
      self.windowController?.setPageControllerObjects(arrangedObjects: [[]], selectedArrangedObjects: [[]], selectedIndex: 0)
      self.windowController?.setPageControllerFrameObject(arrangedObjects: [[]], selectedIndex: 0)
    }
  }
  
  func updateDetailViewController()
  {
    defer { windowController?.detailTabViewController?.renderViewController?.builder?.modelChanged() }
    if let proxyProject = self.proxyProject,
       let project = proxyProject.representedObject.loadedProjectStructureNode,
       let selectedScene: Scene = project.sceneList.selectedScene,
       let selectedMovie: Movie = selectedScene.selectedMovie,
       let selectedFrame: iRASPAObject = selectedMovie.selectedFrame,
       let selectionIndex: Int = selectedMovie.frames.firstIndex(of: selectedFrame)
    {
      let selectedArrangedObjects: [Any] = project.sceneList.selectedScene?.selectedMovie?.selectedFrames.compactMap{$0} ?? [[]]
      
      self.windowController?.setPageControllerSelection(selectedArrangedObjects: selectedArrangedObjects, selectedIndex: selectionIndex)
      
      self.windowController?.setPageControllerFrameSelection(selectedIndex: selectionIndex)
    }
    else
    {
      self.windowController?.setPageControllerObjects(arrangedObjects: [[]], selectedArrangedObjects: [[]], selectedIndex: 0)
      self.windowController?.setPageControllerFrameObject(arrangedObjects: [[]], selectedIndex: 0)
    }
  }
  
  func setSelectionIndex(index: Int)
  {
    if let sceneList = (self.proxyProject?.representedObject.loadedProjectStructureNode)?.sceneList,
       let movie: Movie = sceneList.selectedScene?.selectedMovie,
       movie.frames.indices.contains(index)
    {
      movie.selectedFrames = [movie.frames[index]]
      movie.selectedFrame = movie.frames[index]
      sceneList.synchronizeAllMovieFrames(to: index)
      self.reloadSelection()
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    }
   
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    
    // set the other detail view-controllers to the same index
    updateDetailViewController()
  }
  
  // MARK: Selection handling
  // =====================================================================
  
  func reloadSelection()
  {
    let storedObserveNotifications: Bool = self.observeNotifications
    self.observeNotifications = false
    
    if let proxyProject = self.proxyProject,
       let project = proxyProject.representedObject.loadedProjectStructureNode,
       let selectedMovie: Movie = project.sceneList.selectedScene?.selectedMovie,
       let tableView = self.framesTableView
    {
      ensureFrameListSelection(movie: selectedMovie)
      restoreFrameTableSelection(movie: selectedMovie, tableView: tableView)
      ensureFrameSelectionConsistency(movie: selectedMovie, tableView: tableView)
      
      if let selectedFrame = selectedMovie.selectedFrame
      {
        self.windowController?.infoPanel?.showInfoItem(item: MaterialsInfoPanelItemView(image: selectedFrame.infoPanelIcon, message: selectedFrame.infoPanelString))
      }
      else
      {
        self.windowController?.infoPanel?.showInfoItem(item: MaterialsInfoPanelItemView(image: proxyProject.infoPanelIcon, message: proxyProject.infoPanelString))
      }
      
      syncFrameRowViewHighlights()
      syncFrameListCellBackgroundStyles()
    }
    else if let proxyProject = self.proxyProject
    {
      self.windowController?.infoPanel?.showInfoItem(item: MaterialsInfoPanelItemView(image: proxyProject.infoPanelIcon, message: proxyProject.infoPanelString))
    }
    
    self.observeNotifications = storedObserveNotifications
  }
  
  func tableView(_ tableView: NSTableView, selectionIndexesForProposedSelection proposedSelectionIndexes: IndexSet) -> IndexSet
  {
    if let projectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
      let movie: Movie = projectStructureNode.sceneList.selectedScene?.selectedMovie
    {
      if proposedSelectionIndexes.isEmpty && !movie.frames.isEmpty
      {
        return tableView.selectedRowIndexes
      }
      
      if self.observeNotifications
      {
        movie.selectedFrames = []
        
        for row in proposedSelectionIndexes
        {
          if row >= 0, row < movie.frames.count
          {
            movie.selectedFrames.insert(movie.frames[row])
          }
        }
        
        let oldSelectedRow = movie.selectedFrame.flatMap { movie.frames.firstIndex(of: $0) } ?? -1
        if proposedSelectionIndexes.count == 1 || (oldSelectedRow >= 0 && !proposedSelectionIndexes.contains(oldSelectedRow))
        {
          let row = proposedSelectionIndexes.count == 1 ? proposedSelectionIndexes.first! : tableView.selectedRow
          if row >= 0, row < movie.frames.count, proposedSelectionIndexes.contains(row)
          {
            movie.selectedFrame = movie.frames[row]
            movie.selectedFrames.insert(movie.frames[row])
          }
        }
      }
    }
    return proposedSelectionIndexes
  }

  func tableViewSelectionDidChange(_ aNotification: Notification)
  {
    if (self.observeNotifications)
    {
      if let proxyProject = self.proxyProject,
         let project = proxyProject.representedObject.loadedProjectStructureNode,
         !project.undoManager.isUndoing && !project.undoManager.isRedoing,
         let selectedMovie: Movie = project.sceneList.selectedScene?.selectedMovie,
         let tableView = self.framesTableView
      {
        if tableView.selectedRow < 0 || tableView.selectedRowIndexes.isEmpty,
           !selectedMovie.frames.isEmpty
        {
          ensureFrameListSelection(movie: selectedMovie)
          reloadSelection()
          return
        }
        
        let oldSelectedRow: Int = selectedMovie.selectedFrame != nil ? selectedMovie.frames.firstIndex(of: selectedMovie.selectedFrame!) ?? -1 : -1
        let selectedRow = tableView.selectedRow
        let selectedRows = tableView.selectedRowIndexes
        if selectedRow >= 0 && selectedRow < selectedMovie.frames.count
        {
          if ((selectedRows.count == 1) || (!selectedRows.contains(oldSelectedRow)))
          {
            selectedMovie.selectedFrame = selectedMovie.frames[selectedRow]
            selectedMovie.selectedFrames.insert(selectedMovie.frames[selectedRow])
            
            self.windowController?.infoPanel?.showInfoItem(item: MaterialsInfoPanelItemView(image: selectedMovie.selectedFrame?.infoPanelIcon, message: selectedMovie.selectedFrame?.infoPanelString))
          
            project.sceneList.synchronizeAllMovieFrames(to: selectedRow)
          }
          else if oldSelectedRow >= 0 && oldSelectedRow < selectedMovie.frames.count
          {
            tableView.selectRowIndexes(IndexSet(integer: oldSelectedRow), byExtendingSelection: true)
          }
          
          ensureFrameSelectionConsistency(movie: selectedMovie, tableView: tableView)
          syncFrameRowViewHighlights()
          syncFrameListCellBackgroundStyles()
        }
      }
      
      self.updateDetailViewController()
        
      if let proxyProject = self.proxyProject,
        let project = proxyProject.representedObject.loadedProjectStructureNode,
        let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure}), !renderStructures.isEmpty
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
    }
  }
  
  // MARK: Import/Export
  // =====================================================================
  
  
  func importStructureFiles(_ URLs: [URL], asSeparateProjects: Bool)
  {
    
  }

  // MARK: Menu validation
  // =====================================================================
  
  
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool
  {
    if let action = menuItem.action,
       [#selector(addStructurePreset(_:)), #selector(addCrystal(_:)), #selector(addMolecularCrystal(_:)),
        #selector(addMolecule(_:)), #selector(addProtein(_:)), #selector(addProteinCrystal(_:))].contains(action)
    {
      return proxyProject?.isEnabled == true && proxyProject?.isEditable == true && windowController?.isPlayingMovie != true
        && proxyProject?.representedObject.loadedProjectStructureNode?.sceneList.selectedScene?.selectedMovie != nil
    }
    if (menuItem.action == #selector(copy(_:)))
    {
      return (self.framesTableView?.selectedRowIndexes.count ?? 0) > 0
    }
    
    if let proxyProject: ProjectTreeNode = self.proxyProject, !proxyProject.isEnabled
    {
      return false
    }
    
    if (menuItem.action == #selector(paste(_:)))
    {
      return iRASPAWindowController.copyAndPasteConcurrentQueue.operationCount == 0
    }
    
    if (menuItem.action == #selector(cut(_:)))
    {
      return (self.framesTableView?.selectedRowIndexes.count ?? 0) > 0
    }
    
    return true
  }
  
  // MARK: plus/minus buttons
  // =====================================================================
  
  @IBAction func deleteSelectedFrames(_ sender: NSButton)
  {
    if let project = self.proxyProject, project.isEditable
    {
      self.deleteSelection()
    }
  }
  
  
  
  func contextMenu(at row: Int) -> NSMenu?
  {
    guard let addContextMenu,
          let movie = proxyProject?.representedObject.loadedProjectStructureNode?.sceneList.selectedScene?.selectedMovie
    else { return nil }
    let after = movie.frames.indices.contains(row) ? movie.frames[row] : nil
    return ListInsertion.menu("Add Frame", copying: addContextMenu, destination: .frames(movie, after: after))
  }

  private func insertNewStructureFrame(_ structure: Structure, template: BuilderTopology?, destination: ListInsertion?)
  {
    if let proxyProject = self.proxyProject, proxyProject.isEditable,
       let projectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let movie: Movie = projectStructureNode.sceneList.selectedScene?.selectedMovie
    {
      let insertionIndex: Int
      if case let .frames(target, after) = destination
      {
        guard target === movie else { return }
        if let after
        {
          guard let index = movie.frames.firstIndex(where: { $0 === after }) else { return }
          insertionIndex = index + 1
        }
        else { insertionIndex = movie.frames.count }
      }
      else { insertionIndex = movie.selectedFrame.flatMap { movie.frames.firstIndex(of: $0) }.map { $0 + 1 } ?? 0 }

      structure.reComputeBoundingBox()
      let frame: iRASPAObject = iRASPAObject(structure: structure)
      let renderer = windowController?.detailTabViewController?.renderViewController
      guard windowController?.isPlayingMovie != true, template == nil || renderer?.canOpenBuilder == true else { return }
      projectStructureNode.undoManager.beginUndoGrouping()
      addFrame(frame, atIndex: insertionIndex, in: movie, selecting: true)
      renderer?.editAddedStructure(structure, template: template)
      projectStructureNode.undoManager.setActionName("Add \(structure.displayName)")
      projectStructureNode.undoManager.endUndoGrouping()
    }
  }
  
  @IBAction func showAddMenu(_ sender: NSButton)
  {
    addContextMenu?.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY), in: sender)
  }

  @objc func addStructurePreset(_ sender: NSMenuItem)
  {
    guard let addition = sender.representedObject as? StructureAddition else { return }
    insertStructure(addition, from: sender)
  }

  @IBAction func addCrystal(_ sender: AnyObject) { insertStructure(.crystal, from: sender) }
  @IBAction func addMolecularCrystal(_ sender: NSMenuItem) { insertStructure(.molecularCrystal, from: sender) }
  @IBAction func addMolecule(_ sender: NSMenuItem) { insertStructure(.molecule, from: sender) }
  @IBAction func addProtein(_ sender: NSMenuItem) { insertStructure(.protein, from: sender) }
  @IBAction func addProteinCrystal(_ sender: NSMenuItem) { insertStructure(.proteinCrystal, from: sender) }

  private func insertStructure(_ addition: StructureAddition, from sender: AnyObject)
  {
    let structure = addition.make()
    insertNewStructureFrame(structure, template: addition.template, destination: ListInsertion.from(sender))
  }

  // MARK: Drag & Drop
  // =====================================================================
  
  func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet)
  {
    if let projectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let movie: Movie = projectStructureNode.sceneList.selectedScene?.selectedMovie
    {
      let validIndexes = rowIndexes.filteredIndexSet { $0 >= 0 && $0 < movie.frames.count }
      self.draggedNodes = validIndexes.map { movie.frames[$0] }
      self.draggedIndexSet = validIndexes
    
      let location: NSPoint = session.draggingLocation
      let numberOfDragItems: Int = self.draggedNodes.count
      session.enumerateDraggingItems(options: [], for: nil, classes: [NSPasteboardItem.self], searchOptions: [:], using: { (draggingItem, index, stop) in
      
        let frame = draggingItem.draggingFrame
        let size: NSSize = frame.size
        let height: CGFloat = tableView.rowHeight
        draggingItem.draggingFrame = NSMakeRect(location.x - 0.5 * size.width, location.y - height * CGFloat(index) + (CGFloat(numberOfDragItems) - 1.5) * height, size.width , size.height)
      })
    }
  }

  func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation)
  {
    self.draggedNodes = []
    self.draggedIndexSet = []
  }
  
  func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting?
  {
    if let projectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode,
       let movie: Movie = projectStructureNode.sceneList.selectedScene?.selectedMovie,
       row >= 0 && row < movie.frames.count
    {
      return movie.frames[row]
    }
    return nil
  }
  
  func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation
  {
    guard let proxyProject = self.proxyProject, proxyProject.isEditable,
          proxyProject.representedObject.loadedProjectStructureNode?.sceneList.selectedScene?.selectedMovie != nil else
    {
      return []
    }
    if dropOperation == .on
    {
      return []
    }
    if let draggingSource = info.draggingSource as? NSTableView, tableView === draggingSource
    {
      return .move
    }
    return .copy
  }
  
  func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool
  {
    guard self.proxyProject?.isEditable == true else { return false }
    if let draggingSource = info.draggingSource as? NSTableView, tableView === draggingSource
    {
      return internalDrop(info: info, row: row)
    }
    else
    {
      return externalDrop(info: info, tableView: tableView, row: row)
    }
  }

  func internalDrop(info: NSDraggingInfo, row: Int) -> Bool
  {
    guard let proxyProject = self.proxyProject, proxyProject.isEditable,
          let projectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
          let movie: Movie = projectStructureNode.sceneList.selectedScene?.selectedMovie,
          !self.draggedNodes.isEmpty else
    {
      return false
    }

    var childIndex: Int = min(max(0, row), movie.frames.count)
    let observeNotificationsStored: Bool = self.observeNotifications
    self.observeNotifications = false
    
    for frame: iRASPAObject in self.draggedNodes
    {
      if let fromIndex = movie.frames.firstIndex(of: frame)
      {
        if (childIndex > fromIndex)
        {
          childIndex = childIndex - 1
        }
        
        self.moveFrame(fromIndex: fromIndex, toIndex: childIndex, in: movie)
        childIndex = childIndex + 1
      }
    }
    self.draggedNodes = []
    self.draggedIndexSet = []
    self.observeNotifications = observeNotificationsStored
    
    self.reloadSelection()
    self.setDetailViewController()
    
    return true
  }
  
  func externalDrop(info: NSDraggingInfo, tableView: NSTableView, row: Int) -> Bool
  {
    guard let proxyProject = self.proxyProject, proxyProject.isEditable,
          let project = proxyProject.representedObject.loadedProjectStructureNode,
          let movie: Movie = project.sceneList.selectedScene?.selectedMovie else
    {
      return false
    }

    var childIndex: Int = min(max(0, row), movie.frames.count)
    var insertedAny: Bool = false
    
    info.enumerateDraggingItems(options: [], for: self.framesTableView, classes: [iRASPAObject.self], searchOptions: [:], using: { (draggingItem , idx, stop)  in
      if let frame  = draggingItem.item as? iRASPAObject
      {
        self.addFrame(frame, atIndex: childIndex, in: movie)
        let insertedRow: Int = childIndex
        childIndex += 1
        insertedAny = true
        
        if let tableView = self.framesTableView,
           insertedRow >= 0 && insertedRow < tableView.numberOfRows
        {
          let height: CGFloat = tableView.rowHeight
          let cellFrame: NSRect = tableView.frameOfCell(atColumn: 0, row: insertedRow)
          if cellFrame.width > 0 && height > 0
          {
            draggingItem.draggingFrame = NSMakeRect(cellFrame.origin.x, cellFrame.origin.y, cellFrame.width, height)
          }
        }
      }
    })

    if insertedAny
    {
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      
      let renderStructures: [RKRenderObject] = project.renderStructures
      if !renderStructures.isEmpty
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
        self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      }
    }
    return insertedAny
  }
  
  // NOTE: only used for drag&drop (not copy&paste) and not called when the item is an NSPasteboardItemDataProvider
  func tableView(_ tableView: NSTableView, namesOfPromisedFilesDroppedAtDestination dropDestination: URL, forDraggedRowsWith indexSet: IndexSet) -> [String]
  {
    for node in self.draggedNodes
    {
      if let data: Data = node.pasteboardPropertyList(forType: NSPasteboardTypeProjectTreeNode) as? Data,
         let compressedData: Data = data.compressProjectArchiveData()
      {
        let displayName: String = node.object.displayName
        let pathExtension: String = URL(fileURLWithPath: NSPasteboardTypeProjectTreeNode.rawValue).pathExtension
        let url: URL = dropDestination.appendingPathComponent(displayName).appendingPathExtension(pathExtension)
        do
        {
          try compressedData.write(to: url, options: Data.WritingOptions.atomic)
        }
        catch
        {
          
        }
      }
    }
    return self.draggedNodes.map{$0.object.displayName}
  }

  // MARK: Copy / Paste / Cut / Delete
  // =====================================================================
  
  // copy all selected 'frame'-elements in table order
  @objc func copy(_ sender: AnyObject)
  {
    if let proxyProject: ProjectTreeNode = self.proxyProject,
       let parentProject: ProjectStructureNode = proxyProject.representedObject.loadedProjectStructureNode,
       let selectedMovie: Movie = parentProject.sceneList.selectedScene?.selectedMovie
    {
      let selectedFrames: [iRASPAObject] = selectedMovie.frames.filter { selectedMovie.selectedFrames.contains($0) }
      guard !selectedFrames.isEmpty else { return }
      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()
      pasteboard.writeObjects(selectedFrames)
    }
  }
  
  @objc func paste(_ sender: AnyObject)
  {
    guard let proxyProject = self.proxyProject, proxyProject.isEditable,
          let project = proxyProject.representedObject.loadedProjectStructureNode,
          let selectedMovie: Movie = project.sceneList.selectedScene?.selectedMovie else
    {
      return
    }

    var insertionIndex: Int = selectedMovie.frames.count
    if let selectedRow = self.framesTableView?.selectedRow, selectedRow >= 0
    {
      insertionIndex = min(selectedRow + 1, selectedMovie.frames.count)
    }
    
    let pasteboard = NSPasteboard.general
    if let pasteboardItems: [Any] = pasteboard.readObjects(forClasses: [iRASPAObject.self], options: nil),
       !pasteboardItems.isEmpty
    {
      let frames: [iRASPAObject] = pasteboardItems.compactMap { $0 as? iRASPAObject }
      guard !frames.isEmpty else { return }
      for frame in frames
      {
        self.addFrame(frame, atIndex: insertionIndex, in: selectedMovie)
        insertionIndex += 1
      }
      
      self.setDetailViewController()
      
      project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      let renderStructures: [RKRenderObject] = project.renderStructures
      if !renderStructures.isEmpty
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    }
  }
  
  @objc func cut(_ sender: AnyObject)
  {
    guard self.proxyProject?.isEditable == true else { return }
    copy(sender)
    self.deleteSelection()
  }
}
