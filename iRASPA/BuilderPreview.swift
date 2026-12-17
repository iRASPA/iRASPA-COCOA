import Cocoa
import simd
import MathKit
import RenderKit
import iRASPAKit
import SymmetryKit

/// Coordinates for a proposed product, before the user adds it to the project.
struct BuilderProduct
{
  let positions: [SIMD3<Double>]
  let elements: [Int]
  var highlighted: Set<Int> = []
  var clashes: Set<Int> = []
  var cell: double3x3?
  let colors: [NSColor]
  let occupancies: [Double]
  var faces: [[SIMD3<Double>]] = []
  var unitCount: Int?

  var outlines: [[SIMD3<Double>]]
  {
    guard let cell else { return faces }
    let corners = (0..<8).map { i in
      cell * SIMD3<Double>(i & 1 == 0 ? -0.5 : 0.5, i & 2 == 0 ? -0.5 : 0.5, i & 4 == 0 ? -0.5 : 0.5)
    }
    var paths = faces
    for i in 0..<8
    {
      for axis in [1,2,4] where i & axis == 0 { paths.append([corners[i], corners[i+axis]]) }
    }
    return paths
  }
}

/// A transparent overlay, never part of the pick texture, undo history or exports.
final class BuilderPreview: NSView
{
  weak var renderer: RenderTabViewController?
  var placement: BuilderPlacement? { didSet { needsDisplay = true } }
  var warning = false
  var sites: [BuilderSite] = [] { didSet { needsDisplay = true } }
  var showNet = false { didSet { needsDisplay = true } }
  private var bridges: [(site: BuilderSite, ends: [SIMD3<Double>])] = []
  private var netOrigin = SIMD3<Double>.zero
  var hasNet: Bool { !bridges.isEmpty }

  let statistics = BuilderStatistics(frame: .zero)
  private weak var currentStructure: Structure?
  private weak var markedStructure: Structure?
  private(set) var clashPositions: [SIMD3<Double>] = []
  private(set) var selectedPositions: [SIMD3<Double>] = []
  private(set) var links: [(SIMD3<Double>, SIMD3<Double>)] = []
  private(set) var reactive: [(SIMD3<Double>, SIMD3<Double>)] = []

  func updateStatistics(_ structure: Structure)
  {
    currentStructure = structure
    if product == nil && packingProduct == nil { statistics.update(structure) }
  }

  func clearMarkers()
  {
    markedStructure = nil
    selectedPositions = []
    clashPositions = []
    links = []
    reactive = []
    needsDisplay = true
  }

  func mark(in structure: Structure, selected: [SIMD3<Double>], clashes: [SIMD3<Double>] = [])
  {
    clearMarkers()
    markedStructure = structure
    selectedPositions = selected
    clashPositions = clashes
  }

  // Explicit builder bonds retain the original primary chain and residue IDs.
  // Read them from the installed structure, including after undo or reopening.
  func markPolymer(in structure: Structure)
  {
    clearMarkers()
    markedStructure = structure
    for edge in structure.bondSetController.arrangedObjects
    {
      let a = edge.atom1, b = edge.atom2
      guard !a.backBoneAtom, !b.backBoneAtom, a.elementIdentifier == 6, b.elementIdentifier == 6 else { continue }
      if edge.bondType == .double { reactive.append((a.position, b.position)) }
      else if a.chainIdentifier != b.chainIdentifier || a.residueSequenceNumber != b.residueSequenceNumber
      { links.append((a.position, b.position)) }
    }
  }

  override func viewDidMoveToWindow()
  {
    super.viewDidMoveToWindow()
    let name = Notification.Name(CameraNotificationStrings.didChangeNotification)
    NotificationCenter.default.removeObserver(self, name: name, object: nil)
    if let window
    {
      NotificationCenter.default.addObserver(self, selector: #selector(previewCameraDidChange(_:)),
                                             name: name, object: window.windowController)
    }
  }

  @objc private func previewCameraDidChange(_ notification: Notification) { refreshMarkers() }

  func refreshMarkers()
  {
    if markedStructure != nil || productProject != nil { needsDisplay = true }
  }

  private func project(_ position: SIMD3<Double>, in structure: Structure) -> NSPoint?
  {
    guard structure.isVisible, let viewport = renderer?.currentRenderViewController,
          let camera = viewport.renderCameraSource?.renderCamera else { return nil }
    let metal = viewport.view
    let world = structure.absoluteCartesianScenePosition(for: position, replicaPosition: .zero)
    let p = camera.myGluProject(world, inViewPort: metal.bounds)
    guard (0...1).contains(p.z), p.x.isFinite, p.y.isFinite else { return nil }
    return convert(NSPoint(x: p.x, y: p.y), from: metal)
  }

  func projectedClashes() -> [NSPoint]
  {
    guard let structure = markedStructure else { return [] }
    return clashPositions.compactMap { project($0, in: structure) }
  }

  private func drawMarkers(in structure: Structure, selected: [SIMD3<Double>], clashes: [SIMD3<Double>])
  {
    func stroke(_ path: NSBezierPath, color: NSColor)
    {
      path.lineCapStyle = .round
      NSColor.black.withAlphaComponent(0.65).setStroke()
      path.lineWidth = 4
      path.stroke()
      color.setStroke()
      path.lineWidth = 2.5
      path.stroke()
    }
    func rings(_ positions: [SIMD3<Double>], radius: CGFloat, color: NSColor)
    {
      guard !positions.isEmpty else { return }
      let path = NSBezierPath()
      for p in positions
      {
        guard let point = project(p, in: structure) else { continue }
        path.appendOval(in: NSRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius))
      }
      stroke(path, color: color)
    }
    func bonds(_ pairs: [(SIMD3<Double>, SIMD3<Double>)], color: NSColor)
    {
      guard !pairs.isEmpty else { return }
      let path = NSBezierPath()
      for (a,b) in pairs
      {
        // Draw half of a periodic bond at each image.
        let shift = structure.isFractional ? round(b - a) : .zero
        let ends = shift == .zero ? [(a,b)] : [(a,(a+b-shift)/2), (b,(a+b+shift)/2)]
        for (start,end) in ends
        {
          guard let p = project(start, in: structure), let q = project(end, in: structure) else { continue }
          path.move(to: p)
          path.line(to: q)
        }
      }
      stroke(path, color: color)
    }
    if structure === markedStructure
    {
      bonds(reactive, color: .systemTeal)
      bonds(links, color: .systemPink)
    }
    rings(selected, radius: 8, color: .systemCyan)
    rings(clashes, radius: 5, color: .systemOrange)
  }

  // Derived results use the existing Metal viewport. Only its data and
  // camera sources change. No scene, selection or undo record is created.
  var product: BuilderProduct? { didSet { if packingProduct == nil { showProduct() } } }
  var packingProduct: BuilderProduct? { didSet { if oldValue != nil || packingProduct != nil { showProduct() } } }
  private(set) var productProject: ProjectStructureNode?
  private weak var viewport: RenderViewController?
  private weak var savedData: RKRenderDataSource?
  private weak var savedCamera: RKRenderCameraSource?
  private var orientation = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)

  func reset()
  {
    clearMarkers()
    currentStructure = nil
    product = nil
    packingProduct = nil
    orientation = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
  }

  private func showProduct()
  {
    needsDisplay = true
    let wasPreviewing = productProject != nil
    defer
    {
      if wasPreviewing != (productProject != nil) { renderer?.builder?.commonTools.refresh() }
    }
    guard let result = packingProduct ?? product, let view = renderer?.currentRenderViewController else
    {
      if let viewport, let productProject, viewport.renderDataSource === productProject
      {
        viewport.renderDataSource = savedData
        viewport.renderCameraSource = savedCamera
        let size = viewport.view.bounds.size
        if size.width > 0, size.height > 0
        { savedCamera?.renderCamera?.updateCameraForWindowResize(width: size.width, height: size.height) }
        viewport.reloadData()
      }
      productProject = nil
      viewport = nil
      if let currentStructure { statistics.update(currentStructure) }
      return
    }

    if viewport == nil
    {
      viewport = view
      savedData = view.renderDataSource
      savedCamera = view.renderCameraSource
    }
    let structure = Structure.molecule(name: "Construction preview")
    let elements = PredefinedElements.sharedInstance.elementSet
    structure.atomTreeController.rootNodes = result.elements.enumerated().map { i, number in
      let element = elements[number]
      let atom = SKAsymmetricAtom(displayName: element.chemicalSymbol, elementId: number,
        uniqueForceFieldName: element.chemicalSymbol, position: result.positions[i], charge: 0,
        color: result.colors[i], drawRadius: 0.55, bondDistanceCriteria: element.covalentRadius, occupancy: result.occupancies[i])
      return SKAtomTreeNode(representedObject: atom)
    }
    structure.expandSymmetry()
    structure.atomTreeController.tag()
    structure.drawAtoms = true
    structure.reComputeBoundingBox()
    let scene = SceneList(frames: [iRASPAObject(structure: structure)])
    let project = ProjectStructureNode(name: "Construction preview", sceneList: scene)
    project.setInitialSelectionIfNeeded()
    if let source = savedData as? ProjectStructureNode
    {
      project.renderBackgroundCachedImage = source.renderBackgroundCachedImage
      project.renderBackgroundColor = source.renderBackgroundColor
    }
    let camera = RKCamera()
    project.renderCamera = camera
    camera.worldRotation = orientation
    var box = project.renderBoundingBox
    for point in result.outlines.flatMap({ $0 })
    {
      box.minimum = simd_min(box.minimum, point)
      box.maximum = simd_max(box.maximum, point)
    }
    let size = view.view.bounds.size
    camera.updateCameraForWindowResize(width: max(1, size.width), height: max(1, size.height))
    camera.resetForNewBoundingBox(box)
    camera.resetCameraDistance()
    statistics.update(structure, volume: result.cell.map { abs($0.determinant) },
                      product: true, unitCount: result.unitCount)
    productProject = project
    view.renderDataSource = project
    view.renderCameraSource = project
    view.reloadData()
  }

  override func hitTest(_ point: NSPoint) -> NSView?
  {
    productProject == nil ? nil : super.hitTest(point)
  }

  // Consume the entire gesture, including the release. Source picking
  // interprets atom indices in the document, never in the preview.
  override func mouseDown(with event: NSEvent) {}
  override func mouseUp(with event: NSEvent) {}
  override func rightMouseDown(with event: NSEvent) {}
  override func rightMouseUp(with event: NSEvent) {}

  override func mouseDragged(with event: NSEvent)
  {
    guard let camera = productProject?.renderCamera else { return }
    let pitch = simd_quatd(angle: Double(event.deltaY) * 0.015, axis: SIMD3<Double>(1,0,0))
    let yaw = simd_quatd(angle: Double(event.deltaX) * 0.015, axis: SIMD3<Double>(0,1,0))
    orientation = simd_normalize(pitch * yaw * orientation)
    camera.worldRotation = orientation
    viewport?.redraw()
    needsDisplay = true
  }

  override func scrollWheel(with event: NSEvent)
  {
    productProject?.renderCamera?.increaseDistance(Double(event.scrollingDeltaY))
    viewport?.redraw()
    needsDisplay = true
  }

  private func drawProduct(_ result: BuilderProduct, in structure: Structure)
  {
    let outline = NSBezierPath()
    for path in result.outlines
    {
      let points = path.compactMap { project($0, in: structure) }
      guard let first = points.first else { continue }
      outline.move(to: first)
      for point in points.dropFirst() { outline.line(to: point) }
      outline.close()
    }
    NSColor.systemGray.setStroke()
    outline.stroke()
    drawMarkers(in: structure, selected: result.highlighted.map { result.positions[$0] },
                clashes: result.clashes.map { result.positions[$0] })
  }

  // Derive the editable net from actual Cu–O connections, not a second copy
  // of the model. Use the closest image so external edges cross the cell.
  func updateNet(_ structure: Structure?)
  {
    bridges.removeAll()
    defer { needsDisplay = true }
    guard let structure, structure.spaceGroupHallNumber == 1 else { return }
    let nodes = structure.atomTreeController.rootNodes.filter { $0.displayName == "Cu₂ paddlewheel" && $0.groupKind == .custom }
    guard !nodes.isEmpty else { return }
    var copper: [SKAsymmetricAtom: SIMD3<Double>] = [:]
    for node in nodes where node.childNodes.count == 2
    {
      let atoms = node.childNodes.map(\.representedObject)
      let a = BuilderSite.cartesian(atoms[0].position, in: structure)
      let b = BuilderSite.cartesian(atoms[1].position, in: structure)
      for atom in atoms where atom.elementIdentifier == 29
      {
        copper[atom] = a + 0.5 * BuilderSite.displacement(b-a, in: structure)
      }
    }
    var contacts: [SKAsymmetricAtom: SIMD3<Double>] = [:]
    for bond in structure.bondSetController.arrangedObjects
    {
      if let center = copper[bond.atom1] { contacts[bond.atom2] = center }
      if let center = copper[bond.atom2] { contacts[bond.atom1] = center }
    }
    for group in structure.atomTreeController.rootNodes where group.groupKind == .custom
    {
      let children = group.childNodes
      guard let node = children.first, node.areAllAncestorsVisible,
            let copy = node.representedObject.copies.first else { continue }
      let ends = Set(children.compactMap { contacts[$0.representedObject] })
      guard ends.count == 2 else { continue }
      let atoms = children.map { BuilderAtom(element: $0.representedObject.elementIdentifier,
                                              position: BuilderSite.cartesian($0.representedObject.position, in: structure)) }
      guard let frame = BuilderTopology.linkerFrame(atoms) else { continue }
      let site = BuilderSite(structure: structure, position: frame.center, node: node, copy: copy)
      bridges.append((site, ends.map { frame.center + BuilderSite.displacement($0-frame.center, in: structure) }))
    }
    if let start = copper.values.first
    {
      netOrigin = structure.cell.convertToFractional(copper.values.reduce(start) { simd_min($0,$1) })
    }
  }

  // Net is a plan view of the layer, independent of the atom view rotation.
  private var netFrame: NSRect
  {
    let side = max(1, min(bounds.width, bounds.height) - 90)
    return NSRect(x: bounds.midX-side/2, y: bounds.midY-side/2, width: side, height: side)
  }

  func netPoint(_ p: SIMD3<Double>, in structure: Structure) -> NSPoint
  {
    let frame = netFrame
    let f = structure.cell.convertToFractional(p) - netOrigin
    return NSPoint(x: frame.minX + f.x*frame.width, y: frame.minY + f.y*frame.height)
  }

  private func handles(draw: Bool, at cursor: NSPoint? = nil) -> BuilderSite?
  {
    guard let renderer, let metal = renderer.currentRenderViewController?.view,
          let camera = renderer.proxyProject?.representedObject.loadedProjectStructureNode?.renderCamera else { return nil }
    var best: BuilderSite?
    var distance: CGFloat = showNet ? 24 : 13
    func handle(_ site: BuilderSite, ends: [SIMD3<Double>])
    {
      let structure = site.structure
      func project(_ p: SIMD3<Double>) -> NSPoint
      {
        if showNet { return netPoint(p, in: structure) }
        let native = structure.isFractional ? structure.cell.convertToFractional(p) : p
        let world = structure.absoluteCartesianScenePosition(for: native, replicaPosition: .zero)
        let q = camera.myGluProject(world, inViewPort: metal.bounds)
        return convert(NSPoint(x:q.x, y:q.y), from: metal)
      }
      let point = project(site.position + (site.direction ?? .zero) * 1.25)
      if let cursor
      {
        let d = hypot(point.x-cursor.x,point.y-cursor.y)
        if d < distance { best = site; distance = d }
      }
      guard draw else { return }
      let path = NSBezierPath()
      for end in ends
      {
        path.move(to:point)
        path.line(to:project(end))
      }
      let selected = placement?.removed.contains(where: { $0 === site.node?.parentNode }) == true
      let accent = NSColor.controlAccentColor
      let line = selected || !showNet ? accent : NSColor.secondaryLabelColor
      line.setStroke()
      path.lineWidth = showNet ? (selected ? 5 : 3) : 1.5
      path.stroke()
      if showNet
      {
        let frame = netFrame
        // The last row and column are images of the first row and column.
        if point.x < frame.minX + 0.1 * frame.width || point.y < frame.minY + 0.1 * frame.height
        {
          let repeatX = point.x < frame.minX + 0.1 * frame.width
          let shift = AffineTransform(translationByX: repeatX ? frame.width : 0, byY: repeatX ? 0 : frame.height)
          path.transform(using: shift)
          path.setLineDash([5,5], count: 2, phase: 0)
          line.withAlphaComponent(0.35).setStroke()
          path.stroke()
          NSColor.systemOrange.withAlphaComponent(0.35).setFill()
          for end in ends
          {
            let p = shift.transform(project(end))
            NSBezierPath(ovalIn: NSRect(x:p.x-9,y:p.y-9,width:18,height:18)).fill()
          }
        }
        NSColor.systemOrange.setFill()
        for end in ends
        {
          let p = project(end)
          let node = NSBezierPath(ovalIn: NSRect(x:p.x-10,y:p.y-10,width:20,height:20))
          node.fill()
          NSColor.windowBackgroundColor.setStroke()
          node.lineWidth = 2
          node.stroke()
        }
        let text = (selected ? placement?.block.name : site.node?.parentNode?.displayName) ?? ""
        let attrs: [NSAttributedString.Key:Any] = [.font: NSFont.systemFont(ofSize: 12, weight:.semibold),
                                                  .foregroundColor: selected ? NSColor.white : NSColor.labelColor]
        let size = text.size(withAttributes: attrs)
        let rect = NSRect(x:point.x-size.width/2,y:point.y-size.height/2,width:size.width,height:size.height)
        (selected ? accent : NSColor.controlBackgroundColor).setFill()
        let label = NSBezierPath(roundedRect: rect.insetBy(dx:-9,dy:-5), xRadius:7,yRadius:7)
        label.fill()
        NSColor.separatorColor.setStroke()
        label.stroke()
        text.draw(in:rect,withAttributes:attrs)
      }
      else
      {
        let ring = NSBezierPath(ovalIn:NSRect(x:point.x-5,y:point.y-5,width:10,height:10))
        NSColor.controlBackgroundColor.setFill()
        ring.fill()
        ring.lineWidth = 2
        ring.stroke()
      }
    }
    if showNet { for bridge in bridges { handle(bridge.site, ends:bridge.ends) } }
    else { for site in sites { handle(site, ends:[site.position]) } }
    return best
  }

  func snap(at point: NSPoint) -> BuilderSite? { handles(draw:false, at:point) }

  override func draw(_ dirtyRect: NSRect)
  {
    if let result = packingProduct ?? product, let structure = productProject?.renderStructures.first as? Structure
    {
      drawProduct(result, in: structure)
      return
    }
    if showNet
    {
      NSColor.windowBackgroundColor.setFill()
      bounds.fill()
    }
    if let markedStructure { drawMarkers(in: markedStructure, selected: selectedPositions, clashes: clashPositions) }
    _ = handles(draw:true)
    if showNet { return }
    guard let renderer, let plan = placement, let metal = renderer.currentRenderViewController?.view,
          let camera = renderer.proxyProject?.representedObject.loadedProjectStructureNode?.renderCamera,
          metal.bounds.width > 0, metal.bounds.height > 0 else { return }
    let structure = plan.site.structure
    let periodic = structure.periodicDomain
    let cell = structure.cell
    let accent = warning ? NSColor.systemOrange : NSColor.systemTeal
    let bonds = plan.block.bonds
    let operations = periodic?.spaceGroup.symmetryOperationsFractional() ?? [(rotation: matrix_identity_double3x3, translation: SIMD3<Double>.zero)]
    let replicas = periodic == nil ? 1 : max(1,structure.numberOfReplicas())
    let sticks = NSBezierPath()
    let dots = NSBezierPath()
    let ports = NSBezierPath()
    var count = 0
    for op in operations
    {
      for index in 0..<replicas
      {
        let replica = periodic == nil ? SIMD3<Int32>.zero : cell.replicaFromIndex(index)
        func project(_ p: SIMD3<Double>) -> (point: NSPoint, local: SIMD3<Double>)
        {
          var native = p
          if periodic != nil
          {
            let fractional = fract(op.rotation * cell.convertToFractional(p) + op.translation)
            native = structure.isFractional ? fractional : cell.convertToCartesian(fractional)
          }
          let world = structure.absoluteCartesianScenePosition(for: native, replicaPosition: replica)
          let projected = camera.myGluProject(world, inViewPort: metal.bounds)
          let point = convert(NSPoint(x: projected.x, y: projected.y), from: metal)
          return (point, world)
        }
        for atoms in plan.groups
        {
          let points = atoms.map { project($0.position) }
          for (a,b) in bonds where simd_distance(points[a].local, points[b].local) < simd_distance(atoms[a].position, atoms[b].position) + 0.1
          {
            sticks.move(to: points[a].point)
            sticks.line(to: points[b].point)
          }
          for (i,p) in points.enumerated()
          {
            let r: CGFloat = atoms[i].element == 1 ? 3.0 : 5.0
            dots.appendOval(in: NSRect(x:p.point.x-r,y:p.point.y-r,width:2*r,height:2*r))
          }
          count += atoms.count
        }
        if let (host, start) = plan.connection
        {
          let a = project(host), b = project(start)
          if simd_distance(a.local, b.local) < simd_distance(host,start) + 0.1
          {
            sticks.move(to:a.point)
            sticks.line(to:b.point)
          }
          ports.appendOval(in: NSRect(x:a.point.x-10,y:a.point.y-10,width:20,height:20))
        }
        if count >= 12000 { break }
      }
      if count >= 12000 { break }
    }
    NSColor.black.withAlphaComponent(0.45).setStroke()
    sticks.lineWidth = 4
    sticks.stroke()
    accent.setStroke()
    sticks.lineWidth = 2
    sticks.stroke()
    ports.lineWidth = 2.5
    ports.stroke()
    accent.withAlphaComponent(0.83).setFill()
    dots.fill()
    NSColor.white.withAlphaComponent(0.9).setStroke()
    dots.lineWidth = 1
    dots.stroke()
  }
}
