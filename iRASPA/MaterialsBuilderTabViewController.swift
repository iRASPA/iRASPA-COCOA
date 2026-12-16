import Cocoa
import simd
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

/// Rotatable orthographic preview shared by structure builders.
final class ChainPreviewView: NSView
{
  struct Model
  {
    let positions: [SIMD3<Double>]
    let atoms: [(element: Int, backbone: Bool)]
    let bonds: [(a: Int, b: Int)]
    var strands: [[Int]] = []
    var highlighted: Set<Int> = []
    var clashes: Set<Int> = []
    var showHydrogen = false
    var depthCue = false
    var cell: double3x3?
    var colors: [NSColor] = []
    var faces: [[SIMD3<Double>]] = []
  }

  var chain: Model?
  {
    didSet
    {
      geometry = chain.flatMap(PreviewGeometry.init)
      needsDisplay = true
    }
  }

  private var geometry: PreviewGeometry?
  private var rotation = simd_quatd(angle: 0.3, axis: SIMD3<Double>(1, 0, 0))

  override func mouseDragged(with event: NSEvent)
  {
    let pitch = simd_quatd(angle: Double(event.deltaY) * 0.015, axis: SIMD3<Double>(1,0,0))
    let yaw = simd_quatd(angle: Double(event.deltaX) * 0.015, axis: SIMD3<Double>(0,1,0))
    rotation = simd_normalize(pitch * yaw * rotation)
    needsDisplay = true
  }

  // Fit a sphere once in model space. Fitting the projected outline on each drag
  // would change both the scale and the pivot as the chain turns end-on.
  struct PreviewGeometry
  {
    let centered: [SIMD3<Double>]
    let diameter: Double
    let firstFace: Int

    init?(_ chain: Model)
    {
      guard let first = chain.positions.first else { return nil }
      var points = chain.positions
      if let cell = chain.cell
      {
        for i in 0..<8
        {
          let corner = SIMD3<Double>(i & 1 == 0 ? -0.5 : 0.5, i & 2 == 0 ? -0.5 : 0.5, i & 4 == 0 ? -0.5 : 0.5)
          points.append(cell * corner)
        }
      }
      firstFace = points.count
      for face in chain.faces { points.append(contentsOf: face) }
      var lo = first, hi = first
      for p in points { lo = simd_min(lo, p); hi = simd_max(hi, p) }
      let center = (lo + hi) / 2
      var radiusSquared = 0.0
      for i in points.indices
      {
        points[i] -= center
        radiusSquared = max(radiusSquared, simd_length_squared(points[i]))
      }
      centered = points
      diameter = max(1, 2 * sqrt(radiusSquared))
    }

    func project(_ rotation: simd_quatd, in bounds: NSRect) -> (positions: [SIMD3<Double>], scale: Double)
    {
      let scale = (min(bounds.width, bounds.height) - 26) / diameter
      return (centered.map { rotation.act($0) * scale }, scale)
    }
  }

  override func draw(_ dirtyRect: NSRect)
  {
    guard let chain, let geometry, min(bounds.width, bounds.height) > 32 else { return }
    NSColor.controlBackgroundColor.setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    let (positions, scale) = geometry.project(rotation, in: bounds)
    let start = chain.positions.count
    func point(_ i: Int) -> NSPoint
    {
      NSPoint(x: bounds.midX + positions[i].x, y: bounds.midY + positions[i].y)
    }
    if chain.cell != nil
    {
      let box = NSBezierPath()
      for i in 0..<8
      {
        for axis in [1,2,4] where i & axis == 0
        {
          box.move(to: point(start + i))
          box.line(to: point(start + i + axis))
        }
      }
      NSColor.tertiaryLabelColor.setStroke()
      box.stroke()
    }
    if !chain.faces.isEmpty
    {
      let outline = NSBezierPath()
      var first = geometry.firstFace
      for face in chain.faces where !face.isEmpty
      {
        outline.move(to: point(first))
        for i in 1..<face.count { outline.line(to: point(first + i)) }
        outline.close()
        first += face.count
      }
      NSColor.secondaryLabelColor.setStroke()
      outline.stroke()
    }
    let radius = chain.colors.isEmpty ? min(5.5, max(1.0, scale * 0.18)) : min(10, max(1.5, scale * 0.62))
    for (index, strand) in chain.strands.enumerated() where strand.count > 1
    {
      let trace = NSBezierPath()
      trace.lineWidth = max(2, radius * 2.4)
      trace.lineJoinStyle = .round
      trace.lineCapStyle = .round
      trace.move(to: point(strand[0]))
      for i in strand.dropFirst() { trace.line(to: point(i)) }
      let color: NSColor = index == 0 ? .systemTeal : .systemPurple
      color.withAlphaComponent(0.45).setStroke()
      trace.stroke()
    }
    // Batch bonds at similar depths so a cage stays legible while rotating.
    var near = positions[0].z, far = near
    for p in positions { near = max(near, p.z); far = min(far, p.z) }
    let depth = max(near - far, scale)
    let paths = (0..<(chain.depthCue ? 12 : 1)).map { _ in NSBezierPath() }
    for bond in chain.bonds where chain.showHydrogen || (chain.atoms[bond.a].element != 1 && chain.atoms[bond.b].element != 1)
    {
      let z = (positions[bond.a].z + positions[bond.b].z) / 2
      let segments = paths[Int(((z - far) / depth * Double(paths.count - 1)).rounded())]
      segments.move(to: point(bond.a))
      segments.line(to: point(bond.b))
    }
    for (i, path) in paths.enumerated()
    {
      let fraction = Double(i) / Double(max(1, paths.count - 1))
      let color = chain.depthCue ? NSColor.labelColor.withAlphaComponent(0.16 + 0.62 * fraction) : .secondaryLabelColor
      color.setStroke()
      path.lineWidth = max(1, radius * (chain.depthCue ? 0.38 + 0.45 * fraction : 0.65))
      path.stroke()
    }
    for i in chain.atoms.indices.sorted(by: { positions[$0].z < positions[$1].z }) where chain.showHydrogen || chain.atoms[i].element != 1
    {
      let atom = chain.atoms[i]
      let color: NSColor
      switch atom.element
      {
      case 1: color = .secondaryLabelColor
      case 7: color = .systemBlue
      case 8: color = .systemRed
      case 9, 17: color = .systemGreen
      case 15: color = .systemOrange
      case 16: color = .systemYellow
      default: color = atom.backbone ? .controlAccentColor : .secondaryLabelColor
      }
      let fraction = (positions[i].z - far) / depth
      let fill = chain.colors.indices.contains(i) ? chain.colors[i] : color
      (chain.depthCue ? fill.withAlphaComponent(0.25 + 0.75 * fraction) : fill).setFill()
      let p = point(i)
      let circle = NSRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
      NSBezierPath(ovalIn: circle).fill()
      if !chain.colors.isEmpty
      {
        NSColor.tertiaryLabelColor.setStroke()
        NSBezierPath(ovalIn: circle).stroke()
      }
      if chain.clashes.contains(i) || chain.highlighted.contains(i)
      {
        (chain.clashes.contains(i) ? NSColor.systemOrange : NSColor.labelColor).setStroke()
        let outline = NSBezierPath(ovalIn: circle.insetBy(dx: -2, dy: -2))
        outline.lineWidth = 1.5
        outline.stroke()
      }
    }
  }
}

extension Structure
{
  /// The builder supplies explicit connectivity and an atom hierarchy.
  /// Distance-based bond detection could join separate strands or side chains.
  typealias BuilderBond = SKAsymmetricBond<SKAsymmetricAtom, SKAsymmetricAtom>

  func installBuilderChain(sites: [SKAsymmetricAtom],
                           bonds: [(a: Int, b: Int, type: BuilderBond.SKBondType)],
                           document: iRASPADocument)
  {
    let tree = atomTreeController
    self.expandSymmetry()
    tree.tag()
    tree.updateFilteredNodes()
    let controller = self.bondSetController
    controller.arrangedObjects = bonds.map { edge in
      let a = sites[edge.a], b = sites[edge.b]
      var bond = BuilderBond(a, b)
      bond.bondType = edge.type
      let external = self.isFractional && abs(a.position - b.position).max() > 0.5
      bond.copies = [SKBondNode(atom1: a.copies[0], atom2: b.copies[0], boundaryType: external ? .external : .internal)]
      return bond
    }
    controller.tag()
    self.setRepresentationStyle(style: .licorice, colorSets: document.colorSets)
    self.setRepresentationForceField(forceField: self.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets)
  }
}
