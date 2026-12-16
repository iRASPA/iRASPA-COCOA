import Cocoa
import simd
import MathKit
import RenderKit
import iRASPAKit
import SymmetryKit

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

  private weak var clashStructure: Structure?
  private(set) var clashPositions: [SIMD3<Double>] = []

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

  @objc private func previewCameraDidChange(_ notification: Notification) { refreshClashMarkers() }

  func refreshClashMarkers()
  {
    if !clashPositions.isEmpty { needsDisplay = true }
  }

  func showClashes(_ chain: ChainPreviewView.Model?, in structure: Structure?)
  {
    clashStructure = structure
    clashPositions = chain.map { model in model.clashes.map { model.positions[$0] } } ?? []
    needsDisplay = true
  }

  // Draw screen-space rings so even atoms hidden behind a ribbon can be
  // located without changing atom visibility, picking, or the document.
  func projectedClashes() -> [NSPoint]
  {
    guard !clashPositions.isEmpty, let structure = clashStructure, structure.isVisible,
          let viewport = renderer?.currentRenderViewController,
          let camera = (viewport.interactivePreview ?? viewport.renderCameraSource)?.renderCamera else { return [] }
    let metal = viewport.view
    return clashPositions.compactMap { position in
      let world = structure.absoluteCartesianScenePosition(for: position, replicaPosition: .zero)
      let p = camera.myGluProject(world, inViewPort: metal.bounds)
      guard (0...1).contains(p.z), p.x.isFinite, p.y.isFinite else { return nil }
      return convert(NSPoint(x: p.x, y: p.y), from: metal)
    }
  }

  private func drawClashes()
  {
    guard !clashPositions.isEmpty else { return }
    let rings = NSBezierPath()
    for point in projectedClashes()
    {
      rings.appendOval(in: NSRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12))
    }
    NSColor.black.withAlphaComponent(0.65).setStroke()
    rings.lineWidth = 4
    rings.stroke()
    NSColor.systemOrange.setStroke()
    rings.lineWidth = 2.5
    rings.stroke()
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

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func draw(_ dirtyRect: NSRect)
  {
    if showNet
    {
      NSColor.windowBackgroundColor.setFill()
      bounds.fill()
    }
    drawClashes()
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
