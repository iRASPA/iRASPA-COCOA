import Cocoa
import iRASPAKit
import SymmetryKit

extension NSTextField
{
  var builderNumber: Double?
  {
    let parts = stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: ",", with: ".").components(separatedBy: "/")
    guard parts.count <= 2, let value = Double(parts[0]) else { return nil }
    let result = parts.count == 1 ? value : value / (Double(parts[1]) ?? 0)
    return result.isFinite ? result : nil
  }
}

/// A page owns its controls and library. Only the active page receives viewport events.
protocol StructureBuilder: NSViewController
{
  func supports(_ structure: Structure) -> Bool
  func prefers(_ structure: Structure) -> Bool
  func activate(in tabs: MaterialsBuilderTabViewController)
  func deactivate()
  func refresh()
  var preview: BuilderPreview { get }
  var isPlacing: Bool { get }
  func handleKey(_ event: NSEvent) -> Bool
  func drag(_ sender: NSDraggingInfo, drop: Bool) -> Bool
  func place(at point: NSPoint)
  func invalidatePlacement()
}

final class MaterialsBuilderTabViewController: BorderlessSidebarTabViewController
{
  private(set) weak var renderer: RenderTabViewController?
  private(set) weak var host: RenderTabView?
  private(set) weak var activeBuilder: StructureBuilder?
  private weak var sidebarItem: NSSplitViewItem?
  private var wasCollapsed = false

  // A tool choice is window state, not a change to the structure or its undo history.
  private let choices = NSMapTable<Structure, NSNumber>(keyOptions: [.weakMemory, .objectPointerPersonality],
                                                       valueOptions: .strongMemory)
  private var emptySelectionChoice = 0
  private weak var previousStructure: Structure?

  private func canEdit(_ structure: Structure) -> Bool
  {
    tabViewItems.indices.contains { supports(structure, at: $0) }
  }

  var activeStructure: Structure?
  {
    guard let project = renderer?.proxyProject?.representedObject.loadedProjectStructureNode else { return nil }
    let visible = project.renderStructures.compactMap { $0 as? Structure }.filter { $0.isVisible }
    if let chosen = project.sceneList.selectedScene?.selectedMovie?.selectedFrame?.object as? Structure,
       visible.contains(where: { $0 === chosen }) { return canEdit(chosen) ? chosen : nil }
    let editable = visible.filter(canEdit)
    return editable.count == 1 ? editable.first : nil
  }

  func createStructure(molecule: Bool = false, template: BuilderTopology? = nil,
                       configure: (Structure) -> Void = { _ in }) -> Bool
  {
    let name = template?.name ?? (molecule ? "Molecule" : "Crystal")
    let structure = molecule ? Structure.molecule(name: name) : Structure.crystal(name: name)
    configure(structure)
    if let template { structure.cell = SKCell(unitCell: template.cell) }
    return insertStructure(structure, template: template)
  }

  func insertStructure(_ structure: Structure, template: BuilderTopology? = nil) -> Bool
  {
    guard let renderer, renderer.canOpenBuilder,
          let project = renderer.proxyProject?.representedObject.loadedProjectStructureNode,
          let master = renderer.windowController?.masterTabViewController?.masterViewController as? NSViewController,
          let tabs = master.children.first as? NSTabViewController,
          let list = tabs.tabViewItems.compactMap({ $0.viewController as? MovieListViewController }).first,
          list.proxyProject === renderer.proxyProject else { return false }
    let name = structure.displayName
    structure.reComputeBoundingBox()
    let existing = project.renderStructures.compactMap { $0 as? Structure }.filter { $0.isVisible }
    if !existing.isEmpty
    {
      structure.origin.x = project.renderBoundingBox.maximum.x - structure.cell.boundingBox.minimum.x + 5
    }
    let scene = Scene()
    scene.displayName = name
    let movie = Movie(name: name, structure: iRASPAObject(structure: structure))
    // Selection notifications can arrive before the new crystal contains its first block.
    rememberBuilder(for: structure)
    project.undoManager.beginUndoGrouping()
    list.addSceneNode(scene, atIndex: project.sceneList.scenes.count)
    list.addMovieNode(movie, inItem: scene, atIndex: 0, newSelectedScene: scene, newSelectedMovie: movie, newSelection: [scene: [movie]])
    if let template
    {
      renderer.applyBuilderEdit(to: structure, removing: [], inserting: template.blocks, actionName: "Build \(name)")
    }
    project.undoManager.setActionName("New \(name)")
    project.undoManager.endUndoGrouping()
    project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
    renderer.redraw()
    renderer.builder?.modelChanged()
    renderer.view.window?.makeFirstResponder(renderer.currentRenderViewController?.view)
    return true
  }

  private func supports(_ structure: Structure, at index: Int) -> Bool
  {
    guard tabViewItems.indices.contains(index), let page = tabViewItems[index].viewController as? StructureBuilder else { return false }
    return page.supports(structure)
  }

  func configure(_ picker: NSPopUpButton)
  {
    if picker.numberOfItems == 0
    {
      picker.autoenablesItems = false
      picker.addItems(withTitles: tabViewItems.map(\.label))
      picker.target = self
      picker.action = #selector(changeBuilder(_:))
    }
    let structure = activeStructure
    for (index, item) in picker.itemArray.enumerated()
    {
      item.isEnabled = structure.map { supports($0, at: index) } ?? true
    }
    picker.selectItem(at: selectedTabViewItemIndex)
  }

  func activate(renderer: RenderTabViewController, host: RenderTabView, item: NSSplitViewItem)
  {
    self.renderer = renderer
    self.host = host
    sidebarItem = item
    wasCollapsed = item.isCollapsed
    item.isCollapsed = false
    host.registerForDraggedTypes([BuilderPalette.pasteboardType])
    modelChanged()
    host.window?.makeFirstResponder(renderer.currentRenderViewController?.view)
  }

  func deactivate()
  {
    host?.unregisterDraggedTypes()
    host?.window?.makeFirstResponder(renderer?.currentRenderViewController?.view)
    detachPage()
    previousStructure = nil
    host = nil
    renderer = nil
    (sidebarItem?.viewController as? StructureSidebarTabViewController)?.show(.details)
    sidebarItem?.isCollapsed = wasCollapsed
    sidebarItem = nil
  }

  func modelChanged()
  {
    let structure = activeStructure
    if let activeBuilder, previousStructure === structure, structure.map(activeBuilder.supports) ?? true
    {
      activeBuilder.refresh()
      return
    }
    previousStructure = structure
    if let structure
    {
      let compatible = tabViewItems.indices.filter { supports(structure, at: $0) }
      if let remembered = choices.object(forKey: structure)?.intValue, compatible.contains(remembered)
      {
        showBuilder(at: remembered)
        return
      }
      let preferred = compatible.first {
        (tabViewItems[$0].viewController as? StructureBuilder)?.prefers(structure) == true
      }
      if let index = preferred ?? compatible.first
      {
        showBuilder(at: index)
      }
    }
    else
    {
      showBuilder(at: emptySelectionChoice)
    }
  }

  @objc func changeBuilder(_ sender: NSPopUpButton)
  {
    let index = sender.indexOfSelectedItem
    guard let renderer, tabViewItems.indices.contains(index) else { return }
    if let structure = activeStructure, !supports(structure, at: index) { configure(sender); return }
    if index != selectedTabViewItemIndex { showBuilder(at: index) }
    if let structure = activeStructure { rememberBuilder(for: structure) }
    else { emptySelectionChoice = index }
    host?.window?.makeFirstResponder(renderer.currentRenderViewController?.view)
  }

  func rememberBuilder(for structure: Structure)
  {
    choices.setObject(NSNumber(value: selectedTabViewItemIndex), forKey: structure)
  }

  private func showBuilder(at index: Int)
  {
    guard let host, let page = tabViewItems[index].viewController as? StructureBuilder else { return }
    if page !== activeBuilder
    {
      detachPage()
      selectPage(at: index)
      activeBuilder = page
      page.activate(in: self)
      page.preview.renderer = renderer
      page.preview.frame = host.bounds
      page.preview.autoresizingMask = [.width, .height]
      host.addSubview(page.preview)
      host.builder = page
    }
    page.refresh()
  }

  private func detachPage()
  {
    host?.builder = nil
    activeBuilder?.preview.removeFromSuperview()
    activeBuilder?.preview.renderer = nil
    activeBuilder?.deactivate()
    activeBuilder = nil
  }
}
