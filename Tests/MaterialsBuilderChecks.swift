// Run after building the Debug macOS scheme, with D pointing at Build/Products/Debug:
// swiftc -parse-as-library -I "$D" -F "$D" -I PythonKit Tests/MaterialsBuilderChecks.swift \
//   "$D/iRASPA.app/Contents/MacOS/iRASPA.debug.dylib" -Xlinker -rpath -Xlinker "$D" \
//   -Xlinker -rpath -Xlinker "$D/iRASPA.app/Contents/MacOS" -o /tmp/BuilderChecks && /tmp/BuilderChecks
import Cocoa
import BinaryCodable
import simd
import iRASPAKit
import SymmetryKit
import RenderKit
@testable import iRASPA

// Exercise the real document edit/undo path without a Metal drawable.
@objc(BuilderTestRenderer)
private final class TestRenderer: RenderTabViewController
{
  let testView = RenderViewController(nibName: nil, bundle: nil)
  var pick: [Int32] = [0,0,0,0]
  override var currentRenderViewController: RenderViewController? { testView }
  override func pickPoint(_ pointInTabView: NSPoint) -> [Int32] { pick }
  override func syncTransformationPanelToSelection(animated: Bool = true) {}
  override func viewDidLoad() {}
  var onReload: (() -> Void)?
  override func reloadData() { onReload?() }
}

private final class TestDrag: NSObject, NSDraggingInfo
{
  var draggingDestinationWindow: NSWindow? { nil }
  let draggingSourceOperationMask: NSDragOperation = .copy
  var draggingLocation = NSPoint.zero
  var draggedImageLocation: NSPoint { draggingLocation }
  var draggedImage: NSImage? { nil }
  let draggingPasteboard = NSPasteboard.withUniqueName()
  var draggingSource: Any?
  let draggingSequenceNumber = 1
  var draggingFormation: NSDraggingFormation = .none
  var animatesToDestination = false
  var numberOfValidItemsForDrop = 1
  var springLoadingHighlight: NSSpringLoadingHighlight { .none }
  func slideDraggedImage(to screenPoint: NSPoint) {}
  override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }
  func resetSpringLoading() {}
  func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                              searchOptions: [NSPasteboard.ReadingOptionKey : Any] = [:],
                              using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}

@main
struct MaterialsBuilderChecks
{
  @MainActor static func checkCommonTools(_ tabs: MaterialsBuilderTabViewController, _ project: ProjectStructureNode,
                                         _ document: iRASPADocument) throws
  {
    typealias Point = SIMD3<Double>
    let renderer = tabs.renderer!
    let undo = project.undoManager
    let frame = project.sceneList.selectedScene!.selectedMovie!.selectedFrame!
    let original = frame.object
    defer { frame.object = original; tabs.modelChanged(); undo.removeAllActions() }
    let molecule = Structure.molecule(name: "Chain")
    let sites = [Point(0,1,0), .zero, Point(1,0,0), Point(1,1,0), Point(2,1,0)]
    let atoms = sites.map { SKAsymmetricAtom(displayName: "C", elementId: 6, uniqueForceFieldName: "C",
      position: $0, charge: 0.125, color: .gray, drawRadius: 0.4, bondDistanceCriteria: 0.7, occupancy: 1) }
    let tree = molecule.atomTreeController
    tree.rootNodes = atoms.map { SKAtomTreeNode(representedObject: $0) }
    molecule.installBuilderChain(sites: atoms, bonds: [(0,1,.single),(1,2,.double),(2,3,.single),(3,4,.single)], document: document)
    molecule.reComputeBoundingBox()
    frame.object = molecule
    tabs.modelChanged()
    let tools = tabs.commonTools
    precondition(!tools.isHidden && tools.superview === tabs.host)
    let nodes = tree.flattenedLeafNodes()
    func select(_ indices: [Int])
    {
      tree.selectedTreeNodes = []
      tools.refresh()
      for index in indices
      {
        tree.selectedTreeNodes.insert(nodes[index])
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: molecule)
      }
      precondition(tools.order == indices.map { nodes[$0] })
    }
    func enter(_ value: Double)
    {
      let x = tools.allSubViewsOf(type: NSTextField.self).first { $0.isEditable && !$0.isHiddenOrHasHiddenAncestor && $0.tag == 0 }!
      x.doubleValue = value
      x.sendAction(x.action, to: x.target)
    }
    // Exercise both strip layouts independently of the user's split-view widths.
    let sample = RenderTabView(frame: NSRect(x: 0, y: 0, width: 900, height: 480))
    let strip = BuilderTools(tabs: tabs)
    strip.attach(to: sample)
    select([2])
    strip.refresh()
    for width: CGFloat in [900, 420, 680, 960]
    {
      sample.setFrameSize(NSSize(width: width, height: 480))
      sample.layoutSubtreeIfNeeded()
      let frame = strip.frame
      precondition(frame.minX == 8 && frame.width == width - 16 && frame.minY == 8)
      precondition(frame.height == (width < 720 ? 62 : 38))
      let visible = strip.allSubViewsOf(type: NSControl.self).filter { !$0.isHiddenOrHasHiddenAncestor }
      precondition(visible.compactMap { $0 as? NSTextField }.filter(\.isEditable).count == 3)
      for control in visible
      {
        let rect = control.convert(control.bounds, to: strip)
        precondition(rect.width > 0 && strip.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Clipped construction control \(control)")
      }
    }
    strip.detach()
    select([])
    let ruler = tools.allSubViewsOf(type: NSButton.self).first { $0.tag == 5 }!
    ruler.sendAction(ruler.action, to: ruler.target)
    for i: Int32 in [3,0,1] { precondition(tools.measure([1,0,0,i])) }
    precondition(tools.order == [nodes[3], nodes[0], nodes[1]])
    precondition(tools.stopPicking())
    let draw = tools.allSubViewsOf(type: NSButton.self).first { $0.tag == 3 }!
    draw.sendAction(draw.action, to: draw.target)
    precondition(tools.draw(at: NSPoint(x: 180, y: 120)))
    precondition(tree.flattenedLeafNodes().count == 6)
    precondition(tools.stopPicking())
    undo.undo()
    precondition(tree.flattenedLeafNodes().count == 5)
    select([4])
    let trash = tools.allSubViewsOf(type: NSButton.self).first { $0.tag == 6 }!
    trash.sendAction(trash.action, to: trash.target)
    precondition(tree.flattenedLeafNodes().count == 4)
    undo.undo()
    precondition(tree.flattenedLeafNodes().count == 5)
    select([2])
    enter(1.5)
    precondition(atoms[2].position == Point(1.5,0,0))
    undo.undo()
    precondition(atoms[2].position == sites[2])
    select([2,1])
    enter(2)
    precondition(atoms[1].position.x == -1 && atoms[0].position.x == -1 && atoms[2].position == sites[2])
    undo.undo()
    select([0,1,2])
    enter(60)
    let angle = try BuilderGeometryEditor(structure: molecule, atoms: Array(atoms.prefix(3))).values()
    precondition(abs(angle[0] - 60) < 1e-8 && abs(simd_distance(atoms[2].position, atoms[3].position) - 1) < 1e-8)
    undo.undo()
    select([0,1,2,3])
    enter(-90)
    let torsion = BuilderGeometryEditor(structure: molecule, atoms: Array(atoms.prefix(4)))
    let values = try torsion.values()
    precondition(abs(values[0]+90) < 1e-8 && abs(atoms[4].position.z+1) < 1e-8)
    undo.undo()
    undo.redo()
    precondition(abs(atoms[4].position.z+1) < 1e-8)
    undo.undo()
    precondition(atoms.map(\.position) == sites && molecule.bondSetController.arrangedObjects[1].bondType == .double)
    molecule.bondSetController.arrangedObjects.append(Structure.BuilderBond(atoms[4],atoms[0]))
    precondition((try? torsion.positions(value: 45, branch: true)) == nil)
    molecule.bondSetController.arrangedObjects.removeLast()
    var history = BuilderHistory(molecule)
    history.queries["Ends"] = .coordination(1)
    history.queries["C"] = .element(6)
    history.queries["Base"] = .zRange(-0.2,0.2)
    undo.beginUndoGrouping()
    renderer.editBuilderSelections(["A": [atoms[0],atoms[1]], "B": [atoms[1],atoms[3]]],
                                  history: history, in: molecule, project: project, document: document)
    undo.endUndoGrouping()
    undo.undo()
    precondition(molecule.builderSelections.isEmpty && molecule.builderData.isEmpty)
    undo.redo()
    let encoder = BinaryEncoder()
    encoder.encode(iRASPAObject(structure: molecule))
    let copy = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self).object as! Structure
    let tags = copy.builderSelections
    precondition(tags["A"]!.intersection(tags["B"]!).count == 1)
    let rules = BuilderHistory(copy).queries
    precondition(rules["Ends"]!.evaluate(in: copy).count == 2 && rules["C"]!.evaluate(in: copy).count == 5)
    copy.atomTreeController.flattenedLeafNodes()[1].representedObject.position.z = 3
    precondition(rules["Base"]!.evaluate(in: copy).count == 4 && tags["A"]!.count == 2)

    let host = particleFixture()
    let cell = double3x3(columns: (Point(16,0,0),Point(11,14,0),Point(1,2,16)))
    host.cell = SKCell(unitCell: cell)
    var assembly = try BuilderAssembly(host: host, inputs: [(molecule, 3), (copy, 2)], mode: .pack)
    assembly.request.minimum = 1.8
    let first = try assembly.request.generate(), second = try assembly.request.generate()
    precondition(first.placements.count == 5 && first.freeFraction! > 0.9)
    precondition(first.placements.map(\.positions) == second.placements.map(\.positions))
    var previous = [Point.zero]
    for placement in first.placements
    {
      for site in placement.positions
      {
        for p in previous
        {
          for i in -2...2
          {
            for j in -2...2
            {
              for k in -2...2
              {
                let shift = cell * Point(Double(i),Double(j),Double(k))
                precondition(simd_length(site - p - shift) >= 1.8)
              }
            }
          }
        }
      }
      previous += placement.positions
    }
    let result = try assembly.product(first, document: document)
    precondition(BuilderHistory(result).construction?.contains("Seed 42") == true)
    precondition(host.atomTreeController.flattenedLeafNodes().count == 1 && atoms.map(\.position) == sites)
    precondition(result.atomTreeController.flattenedLeafNodes().count == 26 && result.bondSetController.arrangedObjects.count == 20)
    precondition(result.bondSetController.arrangedObjects.filter { $0.bondType == .double }.count == 5)
    precondition(result.atomTreeController.flattenedLeafNodes().last!.representedObject.charge == 0.125)
    var small = BuilderPacking(mode: .pack, cell: double3x3(diagonal: Point(repeating: 1)), host: [], guests: [.init(sites: [.zero], count: 1)])
    precondition((try? small.generate()) == nil)
    small.mode = .adsorb
    small.cell = nil
    small.host = [Point(2,3,5)]
    small.offset = Point(0,0,2.5)
    let placed = try small.generate()
    precondition(placed.placements.first?.positions == [Point(2,3,7.5)])
    small.offset = .zero
    precondition((try? small.generate()) == nil)
    small.mode = .align
    small.offset = Point(2.5,0,0)
    let aligned = try small.generate()
    precondition(aligned.placements.first?.positions == [Point(4.5,3,5)])
    small.mode = .merge
    let merged = try small.generate()
    precondition(merged.placements.first?.positions == [Point(2.5,0,0)])
  }

  @MainActor static func checkPackingPanel(_ tabs: MaterialsBuilderTabViewController, _ undo: UndoManager)
  {
    let source = tabs.activeStructure!
    let guest = Structure.molecule(name: "Helium")
    let atom = SKAsymmetricAtom(displayName: "He", elementId: 2, uniqueForceFieldName: "He",
      position: .zero, charge: 0, color: .orange, drawRadius: 0.5, bondDistanceCriteria: 0.4, occupancy: 1)
    guest.atomTreeController.rootNodes = [SKAtomTreeNode(representedObject: atom)]
    guest.expandSymmetry()
    guest.atomTreeController.tag()
    precondition(tabs.insertDerivedStructure(guest))
    let host = particleFixture()
    host.cell = SKCell(unitCell: double3x3(diagonal: SIMD3(repeating: 10.0)))
    precondition(tabs.insertDerivedStructure(host))
    tabs.modelChanged()
    let stats = BuilderStatistics(frame: .zero)
    let test = Structure.molecule(name: "Occupancy")
    let half = SKAsymmetricAtom(displayName: "C", elementId: 6, uniqueForceFieldName: "C",
      position: .zero, charge: 0, color: .black, drawRadius: 0.5, bondDistanceCriteria: 0.7, occupancy: 0.5)
    test.atomTreeController.rootNodes = [SKAtomTreeNode(representedObject: half)]
    test.expandSymmetry()
    stats.update(test, volume: 100, product: true)
    let info = stats.allSubViewsOf(type: NSTextField.self).map(\.stringValue)
    precondition(info.contains { $0.contains("C0.5") } && info.contains { $0.contains("0.100 g/cm³") })
    let panel = BuilderPackingPanel(tabs: tabs, host: host)
    let chooser = panel.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemArray.contains { $0.representedObject as? Structure === guest } }!
    chooser.select(chooser.itemArray.first { $0.representedObject as? Structure === guest })
    chooser.sendAction(chooser.action, to: chooser.target)
    let buttons = panel.allSubViewsOf(type: NSButton.self)
    let preview = buttons.first { $0.title == "Preview" }!
    let build = buttons.first { $0.title == "Build in New Scene" }!
    precondition(!build.isEnabled)
    preview.sendAction(preview.action, to: preview.target)
    let end = Date().addingTimeInterval(4)
    while !build.isEnabled && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    precondition(build.isEnabled && tabs.activeBuilder?.preview.packingProduct?.elements.count == 2)
    build.sendAction(build.action, to: build.target)
    tabs.modelChanged()
    let result = tabs.activeStructure!
    precondition(tabs.activeBuilder?.preview.productProject == nil)
    precondition(result !== guest && result !== host && result.atomTreeController.flattenedLeafNodes().count == 2)
    precondition(result.bondSetController.arrangedObjects.isEmpty && result.spaceGroupHallNumber == 1)
    undo.undo()
    tabs.modelChanged()
    precondition(tabs.activeStructure === host && host.atomTreeController.flattenedLeafNodes().count == 1)
    undo.redo()
    tabs.modelChanged()
    precondition(tabs.activeStructure === result)
    undo.undo()
    undo.undo()
    undo.undo()
    tabs.modelChanged()
    precondition(tabs.activeStructure === source)
  }

  @MainActor static func particleFixture() -> Structure
  {
    let source = Structure.crystal(name: "Simple cubic")
    source.cell = SKCell(unitCell: double3x3(diagonal: SIMD3(2,2,2)))
    let atom = SKAsymmetricAtom(displayName: "Cu", elementId: 29, uniqueForceFieldName: "Cu",
      position: .zero, charge: 0.25, color: .systemOrange, drawRadius: 1, bondDistanceCriteria: 1.3, occupancy: 0.8)
    atom.fractional = true
    source.atomTreeController.rootNodes = [SKAtomTreeNode(representedObject: atom)]
    source.expandSymmetry()
    source.atomTreeController.tag()
    return source
  }

  @MainActor static func checkNanoparticles(_ document: iRASPADocument) throws
  {
    let crystal = particleFixture()
    let source = try CrystalCutSource(crystal)
    var recipe = NanoparticleRecipe(center: .zero, dimensions: SIMD3(repeating: 4), cutoff: 2.0)
    let sphere = try recipe.geometry(in: source)
    precondition(sphere.atoms.count == 7 && sphere.surfaceCount == 6 && sphere.histogram == [1:6, 6:1])
    recipe.minimumCoordination = 2
    precondition((try? recipe.geometry(in: source)) == nil) // the center loses every neighbor
    recipe.dimensions.x = 8
    let pruned = try recipe.geometry(in: source)
    precondition(pruned.removed == 6 && pruned.atoms.count == 27 && pruned.surfaceCount == 26)
    recipe.minimumCoordination = 0
    recipe.dimensions.x = 4
    recipe.shape = .cylinder
    let cylinder = try recipe.geometry(in: source)
    precondition(cylinder.atoms.count == 15)
    recipe.shape = .ellipsoid
    recipe.dimensions.y = 8
    let ellipsoid = try recipe.geometry(in: source)
    precondition(ellipsoid.atoms.count == 9 && ellipsoid.atoms.contains { $0.position.y == 4 })
    recipe.shape = .cube
    let cube = try recipe.geometry(in: source)
    precondition(cube.atoms.count == 27 && cube.histogram == [3:8, 4:12, 5:6, 6:1])
    precondition(cube.atoms.allSatisfy { $0.bulkCoordination == 6 })
    precondition(cube.atoms.filter { $0.environment == .surface }.count == 26)
    var shortCutoff = recipe
    shortCutoff.cutoff = 1.99
    let isolated = try shortCutoff.geometry(in: source)
    precondition(isolated.atoms.allSatisfy { $0.environment == .unclassified })
    let isolatedParticle = try isolated.structure(from: crystal, document: document)
    precondition(isolatedParticle.atomTreeController.rootNodes.first?.displayName == "Unclassified · CN 0")
    recipe.center = SIMD3(repeating: 0.5)
    let shifted = try recipe.geometry(in: source)
    precondition(shifted.atoms.count == 8 && shifted.surfaceCount == 8)
    recipe.center = .zero
    recipe.shape = .faceted
    let faces = "1 0 0 2\n0 1 0 2\n0 0 1 2"
    recipe.facets = faces
    let direct = try recipe.geometry(in: source)
    precondition(direct.faces.count == 6 && direct.atoms.map(\.position) == cube.atoms.map(\.position))
    recipe.oppositeFaces = false
    precondition((try? recipe.geometry(in: source)) == nil)
    recipe.facets = faces + "\n-1 0 0 4\n0 -1 0 2\n0 0 -1 2"
    let asymmetric = try recipe.geometry(in: source)
    precondition(asymmetric.atoms.count == 36 && asymmetric.atoms.contains { $0.position.x == -4 })
    recipe.oppositeFaces = true
    recipe.shape = .wulff
    recipe.dimensions.x = 2
    recipe.facets = "1 0 0 1\n0 1 0 1\n0 0 1 2"
    let wulff = try recipe.geometry(in: source)
    precondition(wulff.atoms.count == 45 && wulff.atoms.contains { $0.position.z == -4 })
    recipe.facets = "1 0 0 5\n0 1 0 5\n0 0 1 10"
    let scaled = try recipe.geometry(in: source)
    precondition(scaled.atoms.map(\.position) == wulff.atoms.map(\.position))
    for bad in ["", "0 0 0 1", "1 0 0 nan", "1 1 1 -1", "1 0 0", "1 1 0 4\n0 0 1 4", faces + "\n2 0 0 3"]
    {
      recipe.facets = bad
      precondition((try? recipe.geometry(in: source)) == nil)
    }
    let cubic = particleFixture()
    cubic.spaceGroupHallNumber = 517  // Pm-3m
    let highSymmetry = try CrystalCutSource(cubic)
    recipe.facets = "1 0 0 1"
    let expanded = try recipe.geometry(in: highSymmetry)
    precondition(expanded.faces.count == 6 && expanded.atoms.count == 27)
    recipe.facets = "1 1 1 1"
    let octahedron = try recipe.geometry(in: highSymmetry)
    precondition(octahedron.faces.count == 8 && octahedron.atoms.count == 7)
    recipe.useSymmetry = false
    precondition((try? recipe.geometry(in: highSymmetry)) == nil)

    let skew = particleFixture()
    skew.cell = SKCell(unitCell: double3x3(columns: (SIMD3(3,0,0), SIMD3(1,4,0), SIMD3(0.5,1.2,5))))
    let tilted = try CrystalCutSource(skew)
    recipe.shape = .faceted
    recipe.facets = faces
    let planes = try recipe.planes(in: tilted)
    precondition(abs(simd_dot(planes[0].normal, tilted.cell[1])) < 1e-8)
    precondition(abs(simd_dot(planes[0].normal, tilted.cell[2])) < 1e-8)
    recipe.shape = .sphere
    recipe.dimensions.x = 14
    let skewed = try recipe.geometry(in: tilted)
    var brute = 0
    for i in -5...5 { for j in -5...5 { for k in -5...5
    {
      if simd_length(tilted.cell * SIMD3(Double(i),Double(j),Double(k))) <= 7 { brute += 1 }
    }}}
    precondition(skewed.atoms.count == brute)
    recipe.shape = .cube
    recipe.dimensions.x = 4
    recipe.periodic = true
    recipe.gap = 8
    let boxed = try recipe.geometry(in: source)
    precondition(boxed.cell!.unitCell[0].x == 12 && boxed.surfaceCount == 26)
    for result in [cube, boxed]
    {
      let particle = try result.structure(from: crystal, document: document)
      let encoder = BinaryEncoder()
      encoder.encode(iRASPAObject(structure: particle))
      let restored = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self).object as! Structure
      for sample in [particle,restored]
      {
        let tree = sample.atomTreeController
        precondition(sample.isFractional == (result.cell != nil))
        precondition(tree.rootNodes.count == 4 && tree.rootNodes.first?.displayName == "Surface · CN 3")
        precondition(tree.rootNodes.last?.displayName == "Interior · CN 6")
        precondition(tree.flattenedLeafNodes().count == 27 && sample.bondSetController.externalBonds.isEmpty)
        precondition(tree.flattenedLeafNodes().allSatisfy {
          $0.representedObject.charge == 0.25 && $0.representedObject.occupancy == 0.8
        })
      }
    }
    crystal.atomTreeController.rootNodes[0].representedObject.charge = 1
    precondition((try? cube.structure(from: crystal, document: document)) == nil)
    for bad in [NanoparticleRecipe(center: SIMD3(-1,0,0)), NanoparticleRecipe(cutoff: .nan),
                NanoparticleRecipe(periodic: true, gap: 0), NanoparticleRecipe(dimensions: SIMD3(repeating: 500))]
    { precondition((try? bad.geometry(in: source)) == nil) }
  }

  @MainActor static func slabFixture() -> Structure
  {
    let source = Structure.crystal(name: "Binary crystal")
    source.cell = SKCell(unitCell: double3x3(diagonal: SIMD3(4,4,4)))
    source.atomTreeController.rootNodes = [11,17].enumerated().map { i, number in
      let element = PredefinedElements.sharedInstance.elementSet[number]
      let atom = SKAsymmetricAtom(displayName: element.chemicalSymbol, elementId: number,
        uniqueForceFieldName: element.chemicalSymbol, position: SIMD3<Double>(repeating: Double(i) / 2),
        charge: i == 0 ? 1 : -1, color: i == 0 ? .systemBlue : .systemGreen, drawRadius: 1,
        bondDistanceCriteria: element.covalentRadius, occupancy: 1)
      atom.fractional = true
      return SKAtomTreeNode(representedObject: atom)
    }
    source.expandSymmetry()
    source.atomTreeController.tag()
    return source
  }

  @MainActor static func checkInterfaces(_ document: iRASPADocument) throws
  {
    let binary = slabFixture(), copper = particleFixture()
    func cut(_ source: Structure, _ indices: SIMD3<Int> = SIMD3(0,0,1)) throws -> SlabCut
    {
      try SlabCut(source: CrystalCutSource(source), indices: indices)
    }
    let base = try cut(binary), film = try cut(copper)
    var recipe = InterfaceRecipe(substrateTop: 1, substrateLayers: 3, filmLayers: 2, gap: 2, vacuum: 12)
    let stack = try recipe.geometry(substrate: base, film: film)
    let choices = try recipe.candidates(substrate: base, film: film)
    precondition(choices.count > 1 && choices[0].atoms == stack.atoms.count)
    let alternate = try recipe.geometry(substrate: base, film: film, chosen: choices[1].match)
    precondition(alternate.atoms.count == choices[1].atoms && alternate.atoms.count > stack.atoms.count)
    let plot = InterfaceMatchPlot(candidates: choices, selected: stack.match)
    var selectedMatch: InterfaceMatch?
    plot.choose = { selectedMatch = $0 }
    let menu = plot.allSubViewsOf(type: NSPopUpButton.self).first!
    menu.selectItem(at: 1)
    menu.sendAction(menu.action, to: menu.target)
    precondition(selectedMatch?.substrate == choices[1].match.substrate)
    let m = stack.match
    precondition(m.substrate.determinant == 1 && m.film.determinant == 4 && m.mismatch < 1e-10)
    precondition(stack.atoms.count == 11 && stack.atoms[2].source == 1 && stack.labels.count == 5)
    precondition(stack.cell.unitCell[2].z == 20 && stack.atoms[3].position.z - stack.atoms[2].position.z == 2)
    precondition(Set(stack.atoms.filter { $0.isFilm }.map(\.position)).count == 8)
    let output = try stack.structure(substrate: binary, film: copper, document: document)
    let encoder = BinaryEncoder()
    encoder.encode(iRASPAObject(structure: output))
    let restored = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self).object as! Structure
    for sample in [output,restored]
    {
      let tree = sample.atomTreeController
      precondition(sample.spaceGroupHallNumber == 1 && sample.isFractional)
      precondition(tree.rootNodes.map(\.displayName) == stack.labels)
      let atoms = tree.flattenedLeafNodes().map(\.representedObject)
      precondition(atoms.count == 11 && atoms[0].elementIdentifier == 17 && atoms[1].charge == 1)
      precondition(atoms.suffix(8).allSatisfy { $0.elementIdentifier == 29 && $0.charge == 0.25 && $0.occupancy == 0.8 })
      precondition(atoms.allSatisfy { $0.position.min() >= 0 && $0.position.max() < 1 })
      precondition(sample.bondSetController.bonds.allSatisfy { abs($0.atom1.position.z - $0.atom2.position.z) <= 0.5 })
    }
    recipe.repeats = 3
    recipe.vacuum = nil
    let periodic = try recipe.geometry(substrate: base, film: film)
    precondition(periodic.periodic && periodic.cell.unitCell[2].z == 30 && periodic.labels.count == 15)
    precondition(periodic.atoms.count == 33 && periodic.atoms[11].position.z - periodic.atoms[0].position.z == 10)
    recipe.repeats = 1
    recipe.gap = 0.3
    recipe.shift = SIMD2(0.99,-1)
    recipe.substrateLayers = 2
    // The bottom substrate plane and the top film plane also meet across z.
    let contacts = try recipe.geometry(substrate: base, film: film)
    precondition(contacts.overlaps.count == 2)
    precondition((try? contacts.structure(substrate: binary, film: copper, document: document)) == nil)
    recipe.vacuum = 10
    let free = try recipe.geometry(substrate: base, film: film)
    precondition(free.overlaps.count == 1)
    recipe.removeOverlaps = true
    let cleaned = try recipe.geometry(substrate: base, film: film)
    precondition(cleaned.removed == 1 && cleaned.atoms.count == 9 && cleaned.overlaps.isEmpty)
    recipe.shift = SIMD2(0.25,0.25)
    let shifted = try recipe.geometry(substrate: base, film: film)
    precondition(shifted.removed == 0 && shifted.atoms.count == 10)
    recipe.shift = .zero
    recipe.substrateTop = 0
    precondition((try? recipe.geometry(substrate: base, film: base)) == nil) // would remove a layer

    // A square lattice rotated by atan(3/4) has a coincidence cell of index 5.
    let angle = atan2(3.0,4.0) * 180 / Double.pi
    var search = InterfaceMatch.Search(maxCells: 5, angle: angle, tolerance: 0, mismatch: 0, strain: 0)
    let twisted = try InterfaceRecipe(search: search, substrateLayers: 1, filmLayers: 1)
      .geometry(substrate: film, film: film)
    precondition(abs(twisted.match.angle - angle) < 1e-8 && twisted.atoms.count == 10)
    precondition(abs(twisted.match.common.determinant - 20) < 1e-8)
    for material in [true,false]
    {
      let points = twisted.atoms.filter { $0.isFilm == material }.map { SIMD2<Int>(round($0.uv * 1e6)) }
      precondition(Set(points).count == 5)
    }
    search.maxCells = 4
    precondition((try? search.best(substrate: film, film: film)) == nil)
    search.maxCells = 5
    search.angle = -angle
    let reverse = try search.best(substrate: film, film: film)
    precondition(abs(reverse.angle + angle) < 1e-8)
    let strained = particleFixture()
    strained.cell = SKCell(unitCell: double3x3(diagonal: SIMD3(2.08,2.08,2)))
    let larger = try cut(strained)
    search = InterfaceMatch.Search(maxCells: 1, strain: 0.021)
    precondition((try? search.best(substrate: film, film: larger)) == nil)
    search.constraint = .shared
    let shared = try search.best(substrate: film, film: larger)
    precondition(abs(shared.common[0].x - 2.04) < 1e-8 && abs(shared.substrateStrain - 0.02) < 1e-8)
    precondition(abs(shared.filmStrain - 0.04 / 2.08) < 1e-8)
    search.strain = 0.05
    search.constraint = .fixedFilm
    let fixed = try search.best(substrate: film, film: larger)
    precondition(fixed.filmStrain == 0 && abs(fixed.substrateStrain - 0.04) < 1e-8)
    search.mismatch = 0.03
    precondition((try? search.best(substrate: film, film: larger)) == nil)
    // A shear leaves the area unchanged but still stretches a principal axis.
    let shear = particleFixture()
    shear.cell = SKCell(unitCell: double3x3(columns: (SIMD3(2,0,0), SIMD3(0.2,2,0), SIMD3(0,0,2))))
    let sheared = try cut(shear)
    search = InterfaceMatch.Search(maxCells: 1, tolerance: 3, mismatch: 0.05, strain: 0.06)
    precondition((try? search.best(substrate: film, film: sheared)) == nil)
    search.mismatch = 0.06
    let distorted = try search.best(substrate: film, film: sheared)
    precondition(abs(distorted.angle - atan(0.05) * 180 / Double.pi) < 1e-8)
    precondition(abs(distorted.filmStrain - (sqrt(1.0025) + 0.05 - 1)) < 1e-8)
    let tilted = try cut(copper, SIMD3(1,1,1))
    let oblique = try InterfaceRecipe().geometry(substrate: tilted, film: tilted)
    precondition(oblique.atoms.count == 7 && abs(oblique.match.common.determinant - 4 * sqrt(3)) < 1e-8)
    let side = try cut(binary, SIMD3(1,0,0))
    let cross = try InterfaceRecipe(filmBottom: 1).geometry(substrate: base, film: side)
    precondition(cross.atoms[4].source == 1 && cross.atoms[3].source == 0)
    for bad in [InterfaceRecipe(substrateLayers: 0), InterfaceRecipe(filmBottom: 5), InterfaceRecipe(gap: -1),
                InterfaceRecipe(repeats: 0), InterfaceRecipe(vacuum: 0), InterfaceRecipe(cutoff: .nan),
                InterfaceRecipe(substrateLayers: 512, repeats: 64),
                InterfaceRecipe(substrateLayers: 1, filmLayers: 1, gap: 0, repeats: 2)]
    { precondition((try? bad.geometry(substrate: base, film: film)) == nil) }
    copper.atomTreeController.rootNodes[0].representedObject.charge = 0
    precondition((try? stack.structure(substrate: binary, film: copper, document: document)) == nil)
  }

  @MainActor static func checkSlabGeometry(_ document: iRASPADocument) throws
  {
    let crystal = slabFixture()
    let source = try CrystalCutSource(crystal)
    precondition((try? CrystalCutSource(Structure.molecule())) == nil)
    precondition((try? CrystalCutSource(Structure.crystal())) == nil)
    precondition((try? SlabCut(source: source, indices: .zero)) == nil)
    let cut = try SlabCut(source: source, indices: SIMD3(0,0,2))
    precondition(cut.indices == SIMD3(0,0,1) && cut.spacing == 4 && cut.layers.count == 2)
    let bulk = try cut.geometry(SlabRecipe(size: .layers(4), repeats: SIMD2(3,2), vacuum: 12, frozen: 2))
    precondition(bulk.layerCount == 4 && bulk.thickness == 6 && bulk.atoms.count == 24)
    precondition(bulk.cell!.unitCell[2] == SIMD3(0,0,18))
    precondition(bulk.atoms.first!.source == 0 && bulk.atoms.last!.source == 1)
    let opposite = try cut.geometry(SlabRecipe(termination: 1, size: .thickness(5.5)))
    precondition(opposite.layerCount == 4 && opposite.thickness == 6 && opposite.atoms[0].source == 1)
    let matching = try cut.geometry(SlabRecipe(size: .layers(4), symmetric: true))
    precondition(matching.layerCount == 5 && matching.thickness == 8 && matching.netCharge == 4)
    precondition(bulk.netCharge == 0)
    precondition(matching.atoms.first!.source == matching.atoms.last!.source)
    let finite = try cut.geometry(SlabRecipe(size: .layers(3), periodic: false, symmetric: true, frozen: 1))
    let cluster = try finite.structure(from: crystal, document: document)
    precondition(cluster.periodicDomain == nil && cluster.atomTreeController.rootNodes.count == 3)
    precondition(cluster.bondSetController.externalBonds.isEmpty)
    let monolayer = try cut.geometry(SlabRecipe(size: .layers(1), periodic: false))
    precondition(monolayer.thickness == 0 && monolayer.atoms.count == 4)
    for recipe in [SlabRecipe(termination: -1), SlabRecipe(size: .layers(0)), SlabRecipe(size: .thickness(.nan)),
                   SlabRecipe(repeats: SIMD2(100,100)), SlabRecipe(vacuum: 0), SlabRecipe(frozen: 6)]
    { precondition((try? cut.geometry(recipe)) == nil) }

    let structure = try bulk.structure(from: crystal, document: document)
    let encoder = BinaryEncoder()
    encoder.encode(iRASPAObject(structure: structure))
    let restored = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self).object as! Structure
    for sample in [structure,restored]
    {
      precondition(sample.spaceGroupHallNumber == 1 && sample.isFractional)
      let tree = sample.atomTreeController
      precondition(tree.rootNodes.count == 4 && tree.rootNodes.allSatisfy { $0.groupKind == .custom })
      let sites = tree.flattenedLeafNodes().map(\.representedObject)
      precondition(sites.count == 24 && sites.filter { $0.isFixed.x && $0.isFixed.y && $0.isFixed.z }.count == 12)
      precondition(sites[0].charge == 1 && sites[6].charge == -1)
      let heights = sites.map { sample.cell.convertToCartesian($0.position).z }
      precondition(abs(heights.min()! - 6) < 1e-7 && abs(heights.max()! - 12) < 1e-7)
    }
    precondition(crystal.atomTreeController.rootNodes.count == 2 && !crystal.atomTreeController.rootNodes[0].representedObject.isFixed.x)
    crystal.atomTreeController.rootNodes[0].representedObject.occupancy = 0.75
    precondition((try? bulk.structure(from: crystal, document: document)) == nil)
    crystal.atomTreeController.rootNodes[0].representedObject.occupancy = 1

    // Non-centrosymmetric stacking must not be "fixed" by reflecting a half slab.
    let polar = slabFixture()
    polar.atomTreeController.rootNodes[1].representedObject.position.z = 0.25
    polar.expandSymmetry()
    let polarCut = try SlabCut(source: CrystalCutSource(polar), indices: SIMD3(0,0,1))
    precondition((try? polarCut.geometry(SlabRecipe(size: .layers(4), symmetric: true))) == nil)
    let polarStack = try polarCut.geometry(SlabRecipe(size: .layers(4)))
    precondition(polarStack.thickness == 5)

    // A special position in Fm-3m has 4 sites, even before duplicate marking.
    let centered = slabFixture()
    centered.atomTreeController.rootNodes = [centered.atomTreeController.rootNodes[0]]
    centered.spaceGroupHallNumber = 523
    let fcc = try CrystalCutSource(centered)
    precondition(fcc.sites.count == 4)
    let fcc111 = try SlabCut(source: fcc, indices: SIMD3(1,1,1))
    precondition(fcc111.layers.count == 1 && abs(fcc111.spacing - 4 / sqrt(3.0)) < 1e-8)
    let fccSlab = try fcc111.geometry(SlabRecipe(size: .layers(3), repeats: SIMD2(1,1), symmetric: true))
    precondition(fccSlab.atoms.count == 12 && abs(fccSlab.thickness - 8 / sqrt(3.0)) < 1e-7)

    let skew = double3x3(columns: (SIMD3(4,0,0), SIMD3(1.2,5,0), SIMD3(-0.7,1.3,6)))
    crystal.cell = SKCell(unitCell: skew)
    let skewSource = try CrystalCutSource(crystal)
    for hkl in [SIMD3(1,0,0), SIMD3(0,-1,0), SIMD3(0,0,-1), SIMD3(-1,1,1),
                SIMD3(2,-3,4), SIMD3(-6,4,-3), SIMD3(0,3,-2)]
    {
      let plane = try SlabCut(source: skewSource, indices: hkl)
      let g = skew.inverse.transpose * SIMD3<Double>(hkl)
      precondition(simd_distance(plane.normal, simd_normalize(g)) < 1e-8)
      precondition(abs(plane.basis.determinant - 1) < 1e-7)
      precondition(abs(simd_length(simd_cross(plane.a, plane.b)) * plane.spacing - skew.determinant) < 1e-6)
      let lattice = skew * plane.basis
      precondition(abs(simd_dot(lattice[0],g)) < 1e-7 && abs(simd_dot(lattice[1],g)) < 1e-7)
      let stack = try plane.geometry(SlabRecipe(size: .layers(plane.layers.count * 3), repeats: SIMD2(1,1)))
      precondition(stack.atoms.count == 6)
      let x = simd_normalize(lattice[0]), y = simd_cross(plane.normal, x)
      let intoBulk = skew.inverse * double3x3(columns: (x,y,plane.normal))
      let first = stack.atoms[0]
      for atom in stack.atoms
      {
        let delta = intoBulk * (atom.position - first.position)
        let offset = skewSource.sites[atom.source].fractional - skewSource.sites[first.source].fractional
        precondition(simd_length(delta - offset - round(delta - offset)) < 1e-7, "Lost registry \(hkl)")
      }
    }
    let molecular = Structure.molecularCrystal()
    molecular.cell = crystal.cell
    molecular.atomTreeController.rootNodes = crystal.atomTreeController.rootNodes.map {
      let atom = SKAsymmetricAtom(atom: $0.representedObject)
      atom.position = skew * atom.position
      atom.fractional = false
      return SKAtomTreeNode(representedObject: atom)
    }
    molecular.expandSymmetry()
    let cartesian = try CrystalCutSource(molecular)
    precondition(simd_distance(cartesian.sites[1].fractional, skewSource.sites[1].fractional) < 1e-8)
  }

  @MainActor static func checkCarbonGeometry(_ document: iRASPADocument) throws
  {
    func checked(_ recipe: CarbonRecipe) throws -> CarbonGeometry
    {
      let g = try recipe.geometry()
      precondition((g.cell != nil) == recipe.periodic)
      var graph = Array(repeating: Set<Int>(), count: g.atoms.count)
      for e in g.bonds
      {
        let a = g.atoms[e.a], b = g.atoms[e.b]
        precondition(e.a != e.b && a.group == b.group)
        precondition(graph[e.a].insert(e.b).inserted && graph[e.b].insert(e.a).inserted)
        var displacement = a.position - b.position
        if let cell = g.cell
        {
          precondition(e.external == (abs(displacement).max() > 0.5))
          displacement = cell.unitCell * (displacement - round(displacement))
        }
        let length = simd_length(displacement)
        if a.element == 1 || b.element == 1 { precondition(abs(length - 1.09) < 1e-7) }
        else if recipe.kind.tubular { precondition(length > 0.96 * recipe.bond && length < recipe.bond + 1e-7) }
        else { precondition(abs(length - recipe.bond) < 1e-7, "\(g.name) \(length)") }
      }
      var remaining = Set(g.atoms.indices)
      var components = 0
      while let start = remaining.first
      {
        components += 1
        var stack = [start]
        while let i = stack.popLast()
        {
          if remaining.remove(i) != nil { stack.append(contentsOf: graph[i]) }
        }
      }
      precondition(components == g.groups.count)
      for (i, atom) in g.atoms.enumerated()
      {
        if g.cell != nil { precondition(atom.position.min() >= 0 && atom.position.max() < 1) }
        if atom.element == 1 { precondition(graph[i].count == 1 && recipe.hasEdges && recipe.hydrogen) }
        else if recipe.hydrogen || !recipe.hasEdges { precondition(graph[i].count == 3) }
        else { precondition((2...3).contains(graph[i].count)) }
      }
      return g
    }

    let sheet = try checked(CarbonRecipe(length: 3, width: 4))
    precondition(sheet.atoms.count == 48 && sheet.bonds.count == 72 && sheet.bonds.contains { $0.external })
    let bare = try checked(CarbonRecipe(periodic: false, hydrogen: false))
    let capped = try checked(CarbonRecipe(periodic: false))
    precondition(capped.atoms.count > bare.atoms.count && capped.atoms.filter { $0.element == 6 }.count == bare.atoms.count)
    for stacking in CarbonRecipe.Stacking.allCases
    {
      let g = try checked(CarbonRecipe(kind: .graphite, stacking: stacking))
      precondition(g.atoms.count == 6 * 6 * 4 * 6 && g.groups.count == 6)
      let offset = g.previewPositions[144] - g.previewPositions[0]
      precondition(abs(offset.z - 3.35) < 1e-8 && abs(offset.x - (stacking == .aa ? 0 : 1.42)) < 1e-8)
      precondition(abs(g.periods.z - 6 * 3.35) < 1e-8)
      _ = try checked(CarbonRecipe(kind: .graphite, periodic: false, stacking: stacking, layers: 3))
    }
    for edge in CarbonRecipe.Edge.allCases
    {
      let ribbon = try checked(CarbonRecipe(kind: .ribbon, length: 5, width: 7, edge: edge))
      precondition(ribbon.atoms.filter { $0.element == 6 }.count == 70)
      precondition(ribbon.atoms.filter { $0.element == 1 }.count == (edge == .zigzag ? 10 : 20))
      _ = try checked(CarbonRecipe(kind: .ribbon, periodic: false, edge: edge))
    }
    for (n,m,count) in [(5,5,20), (9,0,36), (6,3,84), (7,2,268), (8,4,112)]
    {
      let tube = try checked(CarbonRecipe(kind: .tube, length: 3, n: n, m: m))
      precondition(tube.atoms.count == 3 * count && tube.bonds.contains { $0.external })
      let radius = 1.42 * sqrt(3 * Double(n * n + n * m + m * m)) / (2 * .pi)
      precondition(tube.previewPositions.allSatisfy { abs(hypot($0.y, $0.z) - radius) < 1e-8 })
      let finite = try checked(CarbonRecipe(kind: .tube, periodic: false, length: 2, n: n, m: m))
      precondition(finite.atoms.contains { $0.element == 1 })
    }
    let multi = try checked(CarbonRecipe(kind: .multiWall, length: 2, walls: 3))
    precondition(multi.atoms.count == 2 * (20 + 40 + 60) && multi.groups.count == 3)
    _ = try checked(CarbonRecipe(kind: .multiWall, periodic: false, length: 3, n: 6, m: 3))
    for cage in CarbonRecipe.Cage.allCases
    {
      for periodic in [false, true]
      {
        let g = try checked(CarbonRecipe(kind: .cage, periodic: periodic, cage: cage))
        precondition(g.atoms.count == cage.rawValue && g.bonds.count == 3 * cage.rawValue / 2)
        precondition(!g.bonds.contains { $0.external })
      }
    }
    for invalid in [CarbonRecipe(length: 0), CarbonRecipe(width: Int.max),
                    CarbonRecipe(kind: .graphite, stacking: .abc, layers: 4),
                    CarbonRecipe(kind: .tube, n: 5, m: 6), CarbonRecipe(kind: .tube, n: 0, m: 0),
                    CarbonRecipe(kind: .tube, n: 100, m: 99), CarbonRecipe(bond: .nan), CarbonRecipe(gap: 0)]
    { precondition((try? invalid.geometry()) == nil) }

    for geometry in [capped, multi, sheet]
    {
      let original = geometry.structure(document: document)
      let encoder = BinaryEncoder()
      encoder.encode(iRASPAObject(structure: original))
      let restored = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self).object as! Structure
      for sample in [original, restored]
      {
        precondition(sample.chemicalMaterialType == .carbon && sample.isFractional == (geometry.cell != nil))
        precondition(sample.atomTreeController.rootNodes.map(\.displayName) == geometry.groups)
        precondition(sample.atomTreeController.flattenedLeafNodes().count == geometry.atoms.count)
        precondition(sample.bondSetController.bonds.count == geometry.bonds.count)
        precondition(sample.bondSetController.externalBonds.count == geometry.bonds.filter(\.external).count)
      }
    }
  }

  @MainActor static func checkNucleicAcidGeometry(_ document: iRASPADocument) throws
  {
    let fasta = try NucleicAcidRecipe(sequence: ">Example\r\nag\nT").strands()
    precondition(fasta == [Array("AGT"), Array("ACT")])
    let reverse = try NucleicAcidRecipe(sequence: "agU", form: .aRNA, reverseInput: true).strands()
    precondition(reverse == [Array("UGA"), Array("UCA")])
    for text in ["", "A1", "U", "N", ">A\nAA\n>B\nA", String(repeating: "A", count: NucleicAcidRecipe.limit + 1)]
    {
      precondition((try? NucleicAcidRecipe(sequence: text).geometry()) == nil)
    }
    precondition((try? NucleicAcidRecipe(sequence: "T", form: .aRNA).geometry()) == nil)
    var custom = NucleicAcidRecipe(sequence: "CGCG")
    custom.custom = custom.form.defaults
    custom.custom?.rise = 3.5
    custom.custom?.twist = 35
    let adjusted = try custom.geometry()
    let positions = adjusted.atoms.filter { $0.chain == "A" && $0.name == "C1'" }.map(\.position)
    precondition(abs(positions[1].z - positions[0].z - 3.5) < 1e-7)
    let rotation = simd_quatd(angle: 35 * .pi / 180, axis: SIMD3<Double>(0,0,1))
    precondition(simd_distance(rotation.act(positions[0]) + SIMD3(0,0,3.5), positions[1]) < 1e-7)
    custom.custom?.rise = .nan
    precondition((try? custom.geometry()) == nil)
    custom.custom?.rise = 5
    custom.custom?.twist = 50
    precondition((try? custom.geometry()) == nil)

    for form in NucleicAcidRecipe.Form.allCases
    {
      for duplex in [false, true]
      {
        let input = form == .aRNA ? "CGUAUGCA" : "CGTATGCA"
        let recipe = NucleicAcidRecipe(sequence: input, form: form, duplex: duplex)
        let g = try recipe.geometry()
        let n = input.count
        let chains = duplex ? 2 : 1
        precondition(g.strands.count == chains && !g.nonAlternatingZ)
        precondition(g.atoms.filter { $0.name == "O2'" }.count == (form == .aRNA ? n * chains : 0))
        precondition(g.atoms.filter { $0.element == 15 }.count == (n - 1) * chains)
        precondition(g.atoms.map(\.charge).reduce(0,+) == -Double((n - 1) * chains))
        var links = 0
        for (i,j,_) in g.bonds
        {
          let a = g.atoms[i], b = g.atoms[j]
          precondition(a.chain == b.chain)
          let d = simd_distance(a.position, b.position)
          precondition((1.15...1.65).contains(d), "\(form) \(a.name)–\(b.name) \(d)")
          if a.number != b.number
          {
            precondition(a.name == "O3'" && b.name == "P" && b.number == a.number + 1)
            precondition(abs(d - 1.607) < 1e-6)
            links += 1
          }
        }
        precondition(links == (n - 1) * chains)
        let c1 = g.atoms.filter { $0.name == "C1'" && $0.chain == "A" }.map(\.position)
        let winding = simd_cross(c1[0], c1[2]).z
        precondition((winding < 0) == (form == .zDNA))
        precondition(abs(c1[2].z - c1[0].z - 2 * form.defaults.rise) < 1e-7)
        let helix = try g.structure(document: document)
        precondition(helix.chemicalMaterialType == .dnaRna && helix.periodicDomain == nil)
        let tree = helix.atomTreeController
        let atoms = tree.flattenedLeafNodes().map(\.representedObject)
        precondition(atoms.count == g.atoms.count)
        precondition(helix.bondSetController.bonds.count == g.bonds.count)
        let strip = SequenceStripModel.residues(of: tree, structure: helix)
        precondition(strip.map(\.letter).joined() == String(g.strands.joined()), "\(form) strip")
        precondition(strip.filter { $0.basePairPartner != nil }.count == (duplex ? 2 * n : 0), "\(form) strip partners")
        let geometry = DNANucleotideGeometry.build(from: atoms)
        let pairs = DNANucleotideGeometry.detectWatsonCrickPairs(geometry)
        precondition(pairs.count == (duplex ? n : 0), "\(form) pairs \(pairs.count)")
        if duplex
        {
          for i in strip.indices
          {
            precondition(strip[i].basePairPartnerNode === strip[2 * n - 1 - i].node)
          }
          // A partial import may provide only the glycosidic anchors.
          let anchors = [geometry.residues.first!.baseAnchor!, geometry.residues.last!.baseAnchor!]
          let partial = DNANucleotideGeometry.build(from: anchors)
          precondition(DNANucleotideGeometry.detectWatsonCrickPairs(partial).count == 1)
        }
        for pair in pairs
        {
          let a = geometry.residues[pair.residueGeometryIndexA], b = geometry.residues[pair.residueGeometryIndexB]
          precondition(a.residueSequenceNumber + b.residueSequenceNumber == n + 1, "\(form) mismatched pair")
        }
        let ribbon = helix.dnaRibbon!
        precondition(ribbon.backbone.nucleotideResidueCount == n * chains)
        precondition(!ribbon.ribbonMesh.vertices.isEmpty && !ribbon.ribbonMesh.indices.isEmpty)
      }
    }

    for five in NucleicAcidRecipe.End.allCases
    {
      for three in NucleicAcidRecipe.End.allCases
      {
        let g = try NucleicAcidRecipe(sequence: "A", duplex: false, fivePrime: five, threePrime: three).geometry()
        let count = (five == .phosphate ? 1 : 0) + (three == .phosphate ? 1 : 0)
        precondition(g.atoms.filter { $0.element == 15 }.count == count)
        precondition(Set(g.atoms.map(\.name)).count == g.atoms.count)
        precondition(g.atoms.map(\.charge).reduce(0,+) == -2 * Double(count))
        let site = try g.structure(document: document)
        precondition(site.dnaRibbon!.backbone.nucleotideResidueCount == 1)
      }
    }
  }

  @MainActor static func checkProteinCamera(_ camera: RKCamera, _ protein: Structure, _ project: ProjectStructureNode)
  {
    let box = project.renderBoundingBox
    precondition(camera.boundingBox.minimum == box.minimum && camera.boundingBox.maximum == box.maximum)
    let atoms = protein.atomTreeController.flattenedLeafNodes().map(\.representedObject)
    let masses = atoms.map { PredefinedElements.sharedInstance.elementSet[$0.elementIdentifier].mass }
    let center = zip(atoms, masses).reduce(SIMD3<Double>.zero) { $0 + $1.0.position * $1.1 } / masses.reduce(0, +)
    let pivot = protein.absoluteCartesianScenePosition(for: center, replicaPosition: .zero)
    precondition(simd_distance(camera.centerOfRotation, pivot) < 1e-8)
    precondition(simd_distance(camera.centerOfScene, pivot) < 1e-8)
    let rotation = camera.worldRotation
    let viewport = NSRect(x: 0, y: 0, width: camera.windowWidth, height: camera.windowHeight)
    let positions = atoms.map { protein.absoluteCartesianScenePosition(for: $0.position, replicaPosition: .zero) }
    for step in 0..<12
    {
      camera.worldRotation = simd_quatd(angle: Double(step) * .pi / 6, axis: simd_normalize([1, 2, 3])) * rotation
      let p = camera.myGluProject(pivot, inViewPort: viewport)
      precondition(abs(p.x - viewport.midX) < 1e-7 && abs(p.y - viewport.midY) < 1e-7)
      for position in positions
      {
        let q = camera.myGluProject(position, inViewPort: viewport)
        precondition(viewport.contains(NSPoint(x: q.x, y: q.y)) && (0...1).contains(q.z))
      }
    }
    camera.worldRotation = rotation
  }

  @MainActor static func checkImportedProtein(_ document: iRASPADocument) throws
  {
    // Two chains with overlapping residue numbers, an insertion code, a
    // non-ideal backbone and no explicit connectivity in the input.
    let sample = try ProteinRecipe(residues: ["VAL", "LYS", "THR", "PRO", "SER", "GLY"]).geometry()
      .structure(document: document)
    // Atom visibility can be controlled globally even when all leaf atoms
    // are enabled. No edit should create a local style override.
    for drawAtoms in [false, true]
    {
      sample.drawAtoms = drawAtoms
      sample.drawBonds = drawAtoms
      let edit = try ProteinEditDraft(sample)
      try edit.insert("ALA", chain: 0, at: 2, document: document)
      try edit.mutate(edit.chains[0][2], to: "LYS", document: document)
      try edit.rotate(.chi1, at: edit.chains[0][2], to: 42)
      let edited = Structure(copy: sample)
      edited.atomTreeController = edit.atoms
      edited.bondSetController = edit.bonds
      precondition(edited.effectiveDrawAtoms == drawAtoms && edited.effectiveDrawBonds == drawAtoms)
      let inserted = edit.atoms.flattenedLeafNodes().filter { ProteinEditDraft.Key($0.representedObject) == edit.chains[0][2] }
      let rendered = edited.renderAtoms
      precondition(!inserted.isEmpty && inserted.allSatisfy { (rendered[$0.representedObject.tag].position.w > 0) == drawAtoms })
    }
    let sites = sample.atomTreeController.flattenedLeafNodes().map(\.representedObject)
    for atom in sites
    {
      let i = atom.residueSequenceNumber - 1
      atom.chainIdentifier = i < 3 ? "A" : "B"
      atom.residueSequenceNumber = [17, 17, 18, 17, 18, 19][i]
      if i == 1 { atom.codeForInsertionOfResidues = "A" }
      if i == 1 && atom.displayName == "CA" { atom.position.x += 0.125 }
      sample.expandSymmetry(asymmetricAtom: atom)
    }
    sample.bondSetController.arrangedObjects = []
    let positions = sites.map(\.position)
    let draft = try ProteinEditDraft(sample)
    precondition(draft.chains.count == 2 && draft.chains[0].map(\.label) == ["17","17A","18"])
    let key = draft.chains[0][1]
    precondition(draft.atoms.flattenedLeafNodes().map(\.representedObject.position) == positions)
    precondition(draft.angle(.phi, at: draft.chains[0][0]) == nil)
    precondition(draft.angle(.psi, at: draft.chains[0][2]) == nil)
    precondition(draft.angle(.omega, at: draft.chains[0][2]) == nil)
    precondition((try? draft.rotate(.chi1, at: draft.chains[1][0], to: 42)) == nil)
    for angle in [ProteinEditDraft.Angle.phi, .psi, .omega, .chi1, .chi2, .chi3, .chi4]
    {
      try draft.rotate(angle, at: key, to: 37)
      precondition(abs(draft.angle(angle, at: key)! - 37) < 1e-8)
    }
    for (i, p) in draft.atoms.flattenedLeafNodes().map(\.representedObject.position).enumerated() where sites[i].chainIdentifier == "B"
    { precondition(p == positions[i]) }
    let before = draft.atoms.flattenedLeafNodes().map(\.representedObject).filter { $0.backBoneAtom }
    let unchanged = before.map(\.position)
    try draft.mutate(key, to: "TRP", document: document)
    precondition(before.map(\.position) == unchanged && draft.code(key) == "TRP")
    precondition(sites.map(\.position) == positions && draft.sourceIsCurrent)
    sites[0].position.x += 1
    precondition(!draft.sourceIsCurrent)
  }

  @MainActor static func checkProteinClashes(_ document: iRASPADocument) throws
  {
    // Atoms 0 and 3 straddle a grid boundary. Direct and two-bond neighbors,
    // hydrogen and mutually exclusive alternate locations must be ignored.
    let check = ProteinClashCheck(elements: [6, 6, 6, 8, 1], edges: [(0,1), (1,2), (2,3)])
    let contacts = try check.evaluate([[-0.1,0,0], [1,0,0], [1,1,0], [0,1,0], [0,0,0]])
    precondition(contacts.pairs == 1 && contacts.atoms == [0,3])
    let alternate = ProteinClashCheck(elements: [6,6], edges: [], alternates: ["A","B"])
    let exclusive = try alternate.evaluate([.zero,.zero])
    precondition(exclusive.atoms.isEmpty)

    // The default TYR side chain overlaps the preceding turn of this helix.
    var recipe = ProteinRecipe(residues: Array(repeating: "ALA", count: 12))
    recipe.residues[5] = "TYR"
    let baseline = try recipe.geometry()
    let (selected, rotamers) = try recipe.preview(choosingRotamerAt: 5)
    precondition(!baseline.clashes.isEmpty && selected.clashes.isEmpty && rotamers[5] != nil)
    for insert in [false, true]
    {
      let source = try ProteinRecipe(residues: Array(repeating: "ALA", count: insert ? 11 : 12))
        .geometry().structure(document: document)
      let original = source.atomTreeController.flattenedLeafNodes().map { $0.representedObject.position }
      let draft = try ProteinEditDraft(source)
      if insert { try draft.insert("TYR", chain: 0, at: 5, document: document) }
      else { try draft.mutate(draft.chains[0][5], to: "TYR", document: document) }
      let key = draft.chains[0][5]
      precondition(draft.contacts.pairs == 0 && draft.clashPositions.isEmpty)
      let chosen = draft.angle(.chi1, at: key)!
      try draft.rotate(.chi1, at: key, to: -60)
      precondition(!draft.clashPositions.isEmpty && abs(draft.angle(.chi1, at: key)! + 60) < 1e-6)
      try draft.rotate(.chi1, at: key, to: chosen)
      precondition(draft.contacts.atoms.isEmpty)
      precondition(source.atomTreeController.flattenedLeafNodes().map { $0.representedObject.position } == original)
    }
  }

  @MainActor static func checkProteinGeometry(_ document: iRASPADocument) throws
  {
    let fasta = try ProteinRecipe.parse(">Example\r\nag\nP", format: .letters)
    let triplets = try ProteinRecipe.parse("Ala-Gly, PRO", format: .triplets)
    precondition(fasta == ["ALA", "GLY", "PRO"] && fasta == triplets)
    for input in ["", "AA?", ">A\nAA\n>B\nA", "A1", String(repeating: "A", count: ProteinRecipe.limit + 1)]
    {
      precondition((try? ProteinRecipe.parse(input, format: .letters)) == nil)
    }
    precondition((try? ProteinRecipe.parse("AA", format: .triplets)) == nil)
    precondition(ProteinRecipe.codes.count == 20)
    let standard = try ProteinRecipe(residues: ProteinRecipe.codes).geometry().structure(document: document)
    let residues = standard.proteinRibbon!.backbone.chains[0].residues
    precondition(residues.map(\.residueName) == ProteinRecipe.codes)
    precondition(residues.allSatisfy {
      $0.nitrogen?.displayName == "N" && $0.alphaCarbon?.displayName == "CA" &&
      $0.carbonylCarbon?.displayName == "C" && $0.carbonylOxygen?.displayName == "O"
    })
    for code in ProteinRecipe.codes
    {
      for rotamer in ProteinRecipe.Rotamer.allCases
      {
        let single = ProteinRecipe(residues: [code], rotamers: [0: rotamer])
        let geometry = try single.geometry()
        let atoms = geometry.atoms
        let cycles = ["HIS","PHE","PRO","TYR"].contains(code) ? 1 : (code == "TRP" ? 2 : 0)
        precondition(geometry.bonds.count == atoms.count - 1 + cycles, code)
        precondition(atoms.allSatisfy { $0.element > 0 && simd_length($0.position).isFinite })
        for (i, j, _) in geometry.bonds
        {
          let length = simd_distance(atoms[i].position, atoms[j].position)
          let hydrogen = atoms[i].element == 1 || atoms[j].element == 1
          precondition((hydrogen ? 0.9...1.1 : 1.15...1.9).contains(length), "\(code) \(atoms[i].name)–\(atoms[j].name) \(length)")
          if code == "PRO" && Set([atoms[i].name, atoms[j].name]) == ["CD", "N"]
          { precondition(abs(length - 1.47) < 0.05, "Proline ring \(length)") }
        }
      }
    }

    var recipe = ProteinRecipe(residues: Array(repeating: "ALA", count: 12))
    let helix = try recipe.geometry()
    precondition(helix.clashes.isEmpty)
    let alpha = helix.atoms.filter { $0.name == "CA" }
    precondition(abs(simd_distance(alpha[0].position, alpha[4].position) - 6.2) < 0.4)
    for shape in ProteinRecipe.Shape.allCases
    {
      recipe.shape = shape
      let g = try recipe.geometry()
      let repeatGeometry = try recipe.geometry()
      precondition(g.atoms.map(\.position) == repeatGeometry.atoms.map(\.position))
      for (a, b, _) in g.bonds where g.atoms[a].number != g.atoms[b].number
      {
        precondition(abs(simd_distance(g.atoms[a].position, g.atoms[b].position) - 1.329) < 1e-8)
      }
    }
    recipe.overrides = [1: .init(phi: -80, psi: 70, omega: 165)]
    let custom = try recipe.geometry()
    func torsion(_ i: Int, _ a: String, _ b: String, _ c: String, _ d: String) -> Double
    {
      let named = custom.atoms.filter { ["N", "CA", "C"].contains($0.name) }
      let four = Array(named[i...i+3])
      precondition(four.map(\.name) == [a,b,c,d])
      let p = four.map(\.position)
      let axis = simd_normalize(p[2] - p[1])
      let u = simd_cross(p[1] - p[0], axis), v = simd_cross(axis, p[3] - p[2])
      return atan2(simd_dot(simd_cross(u, v), axis), simd_dot(u, v)) * 180 / .pi
    }
    precondition(abs(torsion(2, "C","N","CA","C") + 80) < 1e-6)
    precondition(abs(torsion(3, "N","CA","C","N") - 70) < 1e-6)
    precondition(abs(torsion(4, "CA","C","N","CA") - 165) < 1e-6)
    recipe.overrides[1]?.omega = .nan
    precondition((try? recipe.geometry()) == nil)
    for i in recipe.residues.indices { recipe.overrides[i] = .init(phi: 0, psi: 0, omega: 0) }
    let folded = try recipe.geometry()
    precondition(!folded.clashes.isEmpty)

    for amino in ProteinRecipe.AminoEnd.allCases
    {
      for carboxyl in ProteinRecipe.CarboxylEnd.allCases
      {
        let end = ProteinRecipe(residues: ["PRO"], aminoEnd: amino, carboxylEnd: carboxyl)
        let g = try end.geometry()
        let expected = (amino == .charged ? 1 : 0) - (carboxyl == .charged ? 1 : 0)
        precondition(g.atoms.map(\.charge).reduce(0,+) == Double(expected))
        precondition(g.atoms.contains { $0.residue == "ACE" } == (amino == .acetyl))
        precondition(g.atoms.contains { $0.residue == "NH2" } == (carboxyl == .amide))
        let structure = try g.structure(document: document)
        precondition(structure.atomTreeController.flattenedLeafNodes().count == g.atoms.count)
        precondition(SequenceStripModel.residues(of: structure.atomTreeController, structure: structure).count == 1)
      }
    }
  }

  @MainActor static func checkPolymerArchive(_ structure: Structure) throws
  {
    let encoder = BinaryEncoder()
    encoder.encode(iRASPAObject(structure: structure))
    let copy = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self).object as! Structure
    for sample in [structure, copy]
    {
      let ribbon = sample.polymerRibbon!
      precondition(ribbon.backbone.chains.count == 1 && ribbon.backbone.nodeCount == 24)
      precondition(ribbon.backbone.tacticity.classification == .syndiotactic)
      precondition(ribbon.backbone.tacticity.racemoCount == 6)
      let units = ribbon.backbone.chains[0].monomers
      precondition(units.map(\.shortCode).joined() == "PEPEPEPEPEPE")
      precondition(!ribbon.ribbonMesh.vertices.isEmpty && !ribbon.ribbonMesh.indices.isEmpty)
      let translation = ribbon.backbone.chains[0].repeatTranslation!
      precondition(length(translation - sample.cell.unitCell[0]) < 1e-8)
      let vertices = ribbon.ribbonMesh.vertices
      let offset = SIMD4<Float>(Float(translation.x), Float(translation.y), Float(translation.z), 0)
      let width = ribbon.ribbonCrossSectionRingResolution + 1
      for (a, b) in zip(vertices.prefix(width), vertices.suffix(width))
      {
        precondition(length(a.position + offset - b.position) < 1e-4)
        precondition(length(a.normal - b.normal) < 1e-4)
      }
      precondition(sample.atomTreeController.flattenedLeafNodes().count == 90)
      precondition(sample.bondSetController.bonds.count == 90)
      let seam = sample.bondSetController.externalBonds.filter { $0.atom1.asymmetricParentAtom.backBoneAtom && $0.atom2.asymmetricParentAtom.backBoneAtom }
      precondition(seam.count == 1)
      let d = seam[0].atom1.position - seam[0].atom2.position
      precondition(abs(length(sample.cell.unitCell * (d - round(d))) - 1.54) < 1e-8)
    }
  }

  @MainActor static func checkPolymerLibrary(_ document: iRASPADocument) throws
  {
    typealias Monomer = PolymerRecipe.Monomer
    let entries = Monomer.allCases
    precondition(entries.count >= 308 && Set(entries.map(\.rawValue)).count == entries.count)
    precondition(Set(entries.map(\.code)).count == entries.count)
    precondition(Set(entries.map(\.family)) == ["Acrylics", "Amides", "Carbohydrates and Saccharides", "Dienes",
                                               "Esters", "Olefins", "Siloxanes", "Vinyls"])
    precondition(Monomer.matching("", family: "Acrylics").count >= 140)
    let hdda = Monomer.matching("hdda").first!
    precondition(hdda.rawValue == "1,6-Hexanediol diacrylate" && hdda.remainingSites == 1)
    precondition(Monomer.matching("C12H18O4").contains(hdda))
    precondition(Monomer.matching("TMPTA").first?.remainingSites == 2)
    let families = ["Acrylics", "Amides", "Carbohydrates and Saccharides", "Dienes",
                    "Esters", "Olefins", "Siloxanes", "Vinyls"]
    func lists(_ browser: PolymerMonomerBrowser) -> (NSTableView, NSTableView)
    {
      browser.view.layoutSubtreeIfNeeded()
      let tables = browser.view.allSubViewsOf(type: NSTableView.self)
      precondition(tables.count == 2)
      let groups = tables.first { $0.tableColumns.first?.title == "Family" }!
      let items = tables.first { $0.tableColumns.first?.title == "Code" }!
      precondition(groups.numberOfRows == families.count)
      precondition(groups.enclosingScrollView!.frame.maxX <= items.enclosingScrollView!.frame.minX)
      return (groups, items)
    }
    func cell(_ table: NSTableView, _ row: Int, _ column: Int) -> String
    {
      (table.view(atColumn: column, row: row, makeIfNecessary: true) as! NSTextField).stringValue
    }
    let browser = PolymerMonomerBrowser(current: .propylene, partner: nil)
    let (groups, items) = lists(browser)
    precondition(groups.selectedRow == families.firstIndex(of: "Olefins"))
    precondition(cell(items, items.selectedRow, 0) == "PP")
    let search = browser.view.allSubViewsOf(type: NSSearchField.self).first!
    let select = browser.view.allSubViewsOf(type: NSButton.self).first { $0.title == "Use Monomer" }!
    var picked: Monomer?
    browser.picked = { picked = $0 }
    for (row, family) in families.enumerated()
    {
      let expected = Monomer.matching("", family: family)
      precondition(cell(groups, row, 0) == family && cell(groups, row, 1) == String(expected.count))
      groups.selectRowIndexes([row], byExtendingSelection: false)
      precondition(items.numberOfRows == expected.count && picked == nil)
      precondition(cell(items, 0, 0) == expected[0].code && cell(items, 0, 1) == expected[0].rawValue)
    }
    func query(_ value: String)
    {
      search.stringValue = value
      browser.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
    }
    query("no-such-monomer")
    precondition(items.numberOfRows == 0 && !select.isEnabled && groups.selectedRow == -1)
    query("hdda")
    precondition(groups.selectedRow == 0 && cell(items, items.selectedRow, 0) == "HDDA")
    select.sendAction(select.action, to: select.target)
    precondition(picked == hdda)
    query("")
    groups.selectRowIndexes([6], byExtendingSelection: false)
    items.selectRowIndexes([1], byExtendingSelection: false)
    items.sendAction(items.doubleAction, to: items.target)
    precondition(picked == Monomer.matching("", family: "Siloxanes")[1])

    let compatible = PolymerMonomerBrowser(current: .ethylene, partner: hdda)
    let (partnerGroups, partnerList) = lists(compatible)
    precondition(cell(partnerList, partnerList.selectedRow, 0) == "PE")
    for (row, family) in families.enumerated()
    {
      let allowed = entries.filter { $0.family == family && $0.kind == hdda.kind && $0 != hdda }
      precondition(cell(partnerGroups, row, 1) == String(allowed.count))
      precondition(compatible.tableView(partnerGroups, shouldSelectRow: row) == !allowed.isEmpty)
      if allowed.isEmpty { continue }
      partnerGroups.selectRowIndexes([row], byExtendingSelection: false)
      precondition(partnerList.numberOfRows == allowed.count)
    }

    let expected: [Int: Double] = [1:1, 6:4, 7:3, 8:2, 9:1, 14:4, 17:1, 35:1]
    for item in entries where item.template != nil
    {
      let recipe = PolymerRecipe(first: item, count: 12)
      let saved = try JSONEncoder().encode(recipe)
      let decoded = try JSONDecoder().decode(PolymerRecipe.self, from: saved)
      precondition(decoded.first == item)
      let model = try decoded.geometry()
      let result = try model.structure(name: recipe.name, document: document)
      let units = result.polymerRibbon!.backbone.chains[0].monomers
      precondition(units.count == recipe.count && units.allSatisfy { $0.name == item.rawValue }, item.title)
      var valence = Array(repeating: 0.0, count: model.atoms.count)
      for bond in model.bonds
      {
        let a = model.atoms[bond.a], b = model.atoms[bond.b]
        let distance = simd_distance(a.position, b.position)
        precondition((0.8...2.25).contains(distance), item.title)
        let order: Double
        switch bond.type
        {
        case .single: order = 1
        case .partial_double: order = 1.5
        case .double: order = 2
        case .triple: order = 3
        @unknown default: fatalError()
        }
        valence[bond.a] += order
        valence[bond.b] += order
      }
      for (i, atom) in model.atoms.enumerated()
      {
        precondition(valence[i] == expected[atom.element] && simd_length(atom.position).isFinite, item.title)
      }
      if item == hdda
      {
        let counts = Dictionary(grouping: model.atoms, by: \.element).mapValues(\.count)
        precondition(counts == [6:144, 1:218, 8:48])
        let pendant = model.bonds.filter {
          $0.type == .double && model.atoms[$0.a].element == 6 && model.atoms[$0.b].element == 6
        }
        precondition(pendant.count == 12 && model.bonds.count == model.atoms.count - 1)
      }
    }
    let siloxane = Monomer.matching("PDMS").first!
    precondition((try? PolymerRecipe(first: siloxane, periodic: true).geometry()) == nil)
    precondition((try? PolymerRecipe(first: hdda, second: siloxane, sequence: .alternating).geometry()) == nil)
    let mixed = PolymerRecipe(first: hdda, second: Monomer.matching("HEMA").first!, sequence: .alternating, count: 6)
    let model = try mixed.geometry()
    let material = try model.structure(name: mixed.name, document: document)
    let names = material.polymerRibbon!.backbone.chains[0].monomers.map(\.name)
    let sequence = try mixed.units()
    precondition(names == sequence.map(\.rawValue))
  }

  @MainActor static func checkPolymerGrowth(_ document: iRASPADocument) throws
  {
    let hdda = PolymerRecipe.Monomer.matching("HDDA").first!
    func verify(_ model: PolymerGeometry)
    {
      var valence = Array(repeating: 0, count: model.atoms.count)
      for edge in model.bonds
      {
        var d = model.atoms[edge.a].position - model.atoms[edge.b].position
        if let cell = model.cell { d = cell.unitCell * (d - round(d)) }
        precondition((0.8...2.1).contains(length(d)))
        let order = edge.type == .double ? 2 : 1
        valence[edge.a] += order
        valence[edge.b] += order
      }
      for (i, atom) in model.atoms.enumerated()
      {
        precondition(valence[i] == [1:1, 6:4, 8:2, 16:2][atom.element])
      }
    }

    var recipe = PolymerRecipe(first: hdda, construction: .thiolMichael)
    let acceptors = PolymerRecipe.Monomer.allCases.filter { $0.template?.michael != nil }
    precondition(acceptors.count == 15)
    for acceptor in acceptors
    {
      let product = try PolymerRecipe(first: acceptor, count: 4, construction: .thiolMichael).geometry()
      let chain = try product.structure(name: acceptor.code, document: document)
      precondition(chain.polymerRibbon!.backbone.chains.first?.monomers.count == 9)
    }
    let step = try recipe.geometry()
    verify(step)
    // Each end retains an SH. No vinyl double bonds remain.
    let counts = Dictionary(grouping: step.atoms, by: \.element).mapValues(\.count)
    precondition(counts == [6:222, 1:398, 8:48, 16:26])
    precondition(step.bonds.count == step.atoms.count - 1 && step.remainingSites == 0)
    precondition(step.bonds.filter { edge in
      Set([step.atoms[edge.a].element, step.atoms[edge.b].element]) == [1,16]
    }.count == 2)
    let material = try step.structure(name: recipe.name, document: document)
    precondition(material.polymerRibbon!.backbone.chains[0].monomers.count == 25)
    recipe.first = .ethylene
    precondition((try? recipe.geometry()) == nil)
    recipe.construction = .network(PolymerNetwork())
    precondition((try? recipe.geometry()) == nil)
    recipe.first = hdda
    for periodic in [false, true]
    {
      recipe.periodic = periodic
      let network = try recipe.geometry()
      verify(network)
      let report = network.network!
      precondition(report.chains == 3 && report.sites == 36 && report.components == 1)
      precondition(report.loops > 0 && report.conversion <= 50)
      let remaining = network.bonds.filter { edge in
        edge.type == .double && network.atoms[edge.a].element == 6 && network.atoms[edge.b].element == 6
      }
      precondition(remaining.count == network.remainingSites && remaining.count + 2 * report.links.count == 36)
      for link in report.links
      {
        var d = network.atoms[link.a].position - network.atoms[link.b].position
        if let cell = network.cell { d = cell.unitCell * (d - round(d)) }
        precondition(abs(length(d) - 1.54) < 0.055)
      }
      let rebuilt = try JSONDecoder().decode(PolymerRecipe.self, from: JSONEncoder().encode(recipe)).geometry()
      precondition(rebuilt.previewPositions == network.previewPositions)
      let structure = try network.structure(name: recipe.name, document: document)
      var history = BuilderHistory(structure)
      history.append(recipe, signature: BuilderHistory.fingerprint(structure))
      history.write(to: structure)
      let encoder = BinaryEncoder()
      encoder.encode(iRASPAObject(structure: structure))
      let copy = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self).object as! Structure
      precondition(copy.polymerRibbon!.backbone.chains.count == 3)
      precondition(copy.bondSetController.bonds.count == network.bonds.count)
      precondition(BuilderHistory(copy).recipe(PolymerRecipe.self, matching: BuilderHistory.fingerprint(copy)) != nil)
    }

    recipe.periodic = false
    for settings in [PolymerNetwork(architecture: .branched, conversion: 100),
                     PolymerNetwork(conversion: 100, allowLoops: false)]
    {
      recipe.construction = .network(settings)
      let model = try recipe.geometry()
      precondition(model.network!.links.count == 2 && model.network!.loops == 0)
    }
    for settings in [PolymerNetwork(conversion: 0), PolymerNetwork(cutoff: 1)]
    {
      recipe.construction = .network(settings)
      let model = try recipe.geometry()
      precondition(model.network!.links.isEmpty && model.remainingSites == 36)
    }
    recipe.construction = .network(PolymerNetwork(chains: 0))
    precondition((try? recipe.geometry()) == nil)
    recipe.construction = .network(PolymerNetwork(conversion: 101))
    precondition((try? recipe.geometry()) == nil)
  }

  @MainActor static func checkPolymerGeometry(_ document: iRASPADocument) throws
  {
    for monomer in PolymerRecipe.Monomer.originals
    {
      for shape in PolymerRecipe.Shape.allCases
      {
        let recipe = PolymerRecipe(first: monomer, shape: shape)
        let model = try recipe.geometry()
        let structure = try model.structure(name: recipe.name, document: document)
        let ribbon = structure.polymerRibbon!
        precondition(ribbon.backbone.chains[0].monomers.count == 12)
        precondition(ribbon.backbone.chains[0].monomers.allSatisfy {
          $0.name.caseInsensitiveCompare(monomer.rawValue) == .orderedSame
        })
        precondition(ribbon.backbone.ringCount == (monomer == .styrene ? 12 : 0))
        precondition(ribbon.backbone.tacticity.classification == (monomer.substituted ? .isotactic : .achiral))
        var valence = Array(repeating: 0.0, count: model.atoms.count)
        for bond in model.bonds
        {
          let order: Double
          switch bond.type
          {
          case .single: order = 1
          case .partial_double: order = 1.5
          case .double: order = 2
          case .triple: order = 3
          @unknown default: fatalError()
          }
          valence[bond.a] += order
          valence[bond.b] += order
        }
        let expected = [1:1.0, 6:4, 7:3, 8:2, 9:1, 17:1]
        for (i, atom) in model.atoms.enumerated() { precondition(valence[i] == expected[atom.element]) }
        let carbon = model.atoms.filter(\.backbone).map(\.position)
        for i in 1..<(carbon.count - 1)
        {
          let a = carbon[i-1] - carbon[i], b = carbon[i+1] - carbon[i]
          precondition(abs(length(a) - recipe.length) < 1e-8 && abs(length(b) - recipe.length) < 1e-8)
          precondition(abs(dot(normalize(a), normalize(b)) - cos(recipe.angle * .pi / 180)) < 1e-8)
        }
      }
    }
    var recipe = PolymerRecipe(sequence: .block, count: 10, secondCount: 4)
    let blocks = try recipe.units()
    precondition(blocks == Array(repeating: .propylene, count: 6) + Array(repeating: .ethylene, count: 4))
    recipe.sequence = .random
    recipe.tacticity = .atactic
    recipe.shape = .coil
    let a = try recipe.geometry(), b = try recipe.geometry()
    let random = try recipe.units()
    precondition(a.previewPositions == b.previewPositions && random.filter { $0 == .ethylene }.count == 4)
    recipe.seed += 1
    let other = try recipe.geometry()
    precondition(other.previewPositions != a.previewPositions)
    recipe.periodic = true
    precondition((try? recipe.geometry()) == nil)
    recipe.shape = .helix
    precondition((try? recipe.geometry()) == nil)
    recipe.shape = .extended
    recipe.count = 0
    precondition((try? recipe.geometry()) == nil)
    recipe = PolymerRecipe(first: .styrene, sequence: .alternating, count: 5, periodic: true)
    precondition((try? recipe.geometry()) == nil)
    recipe = PolymerRecipe(first: .propylene, count: 5, tacticity: .syndiotactic, periodic: true)
    precondition((try? recipe.geometry()) == nil)
    recipe = PolymerRecipe(first: .propylene, count: 32, tacticity: .atactic)
    let atactic = try recipe.geometry().structure(name: recipe.name, document: document)
    precondition(atactic.polymerRibbon!.backbone.tacticity.classification == .atactic)
  }

  @MainActor static func main() throws
  {
    _ = NSApplication.shared
    let library = BuilderBlock.library
    for block in library
    {
      precondition(!block.atoms.isEmpty)
      for (i, port) in block.ports.enumerated()
      {
        precondition(block.atoms.indices.contains(port.atom))
        precondition(abs(simd_length(port.direction) - 1) < 1e-6)
        let moved = block.placed(at: .zero, port: i, toward: -port.direction, twist: 0.7)
        precondition(moved[port.atom].position == .zero)
        for (a,b) in block.bonds
        {
          let distance = simd_distance(block.atoms[a].position, block.atoms[b].position)
          precondition(abs(simd_distance(moved[a].position, moved[b].position) - distance) < 1e-6)
        }
      }
    }
    let encoded = try JSONEncoder().encode(library)
    let decoded = try JSONDecoder().decode([BuilderBlock].self, from: encoded)
    precondition(decoded.map(\.name) == library.map(\.name))
    func block(_ name: String) -> BuilderBlock { library.first { $0.name == name }! }
    let layer = BuilderTopology.squareLayer(linker: block("BDC"))
    precondition(layer.blocks.count == 12 && layer.wireframe().count == 8)
    let structure = Structure.crystal(name: "Layer")
    structure.cell = SKCell(unitCell: layer.cell)
    let molecule = Structure.molecule(name: "Molecule")
    let project = ProjectStructureNode(name: "Builder checks", sceneList: SceneList(frames: [iRASPAObject(structure: structure)]))
    let camera = RKCamera()
    project.renderCamera = camera
    project.setInitialSelectionIfNeeded()
    let proxy = ProjectTreeNode(representedObject: iRASPAProject(structureProject: project))
    // Scene and frame creation must initialize both sides of the ball-and-stick style.
    for addition in [StructureAddition.crystal, .molecule, .protein, .mof, .zeolite, .cell(layer, .mof)]
    {
      let empty = addition.make()
      precondition(empty.atomRepresentationType == .sticks_and_balls)
      precondition(empty.atomScaleFactor == 0.7 && empty.bondScaleFactor == 0.15)
    }
    let document = iRASPADocument()
    let testWindow = NSWindow(contentRect: NSRect(x:0, y:0, width:1211, height:600),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    let window = iRASPAWindowController(window: testWindow)
    let archive = try NSKeyedArchiver.archivedData(withRootObject: NSTabViewController(), requiringSecureCoding: false)
    let decoder = try NSKeyedUnarchiver(forReadingFrom: archive)
    decoder.requiresSecureCoding = false
    decoder.setClass(TestRenderer.self, forClassName: "NSTabViewController")
    let renderer = decoder.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as! TestRenderer
    decoder.finishDecoding()
    window.currentDocument = document
    renderer.windowController = window
    let host = RenderTabView(frame: NSRect(x: 0, y: 0, width: 680, height: 600))
    host.addSubview(renderer.tabView)
    renderer.testView.view = NSView(frame: host.bounds)
    renderer.testView.view.autoresizingMask = [.width, .height]
    host.addSubview(renderer.testView.view)
    renderer.view = host
    renderer.proxyProject = proxy

    final class TestDetailTabs: DetailTabViewController
    {
      weak var testRenderer: TestRenderer?
      override var renderViewController: RenderTabViewController? { testRenderer }
    }
    let detailTabs = TestDetailTabs()
    detailTabs.testRenderer = renderer
    let split = StructureViewController()
    split.splitView.isVertical = true
    split.splitView.frame = NSRect(x: 0, y: 0, width: 1211, height: 600)
    let storyboard = NSStoryboard(name: "StructureViewer", bundle: Bundle(for: StructureSidebarTabViewController.self))
    let sidebarTabs = storyboard.instantiateController(withIdentifier: "StructureSidebar") as! StructureSidebarTabViewController
    let item = NSSplitViewItem(viewController: sidebarTabs)
    item.canCollapse = true
    split.addSplitViewItem(NSSplitViewItem(viewController: renderer))
    split.addSplitViewItem(item)
    detailTabs.addTabViewItem(NSTabViewItem(viewController: split))
    detailTabs.selectedTabViewItemIndex = 0
    detailTabs.windowController = window
    testWindow.contentViewController = detailTabs
    testWindow.setContentSize(NSSize(width:1211, height:600))
    testWindow.layoutIfNeeded()
    precondition(sidebarTabs.tabStyle == .unspecified && sidebarTabs.tabView.tabViewType == .noTabsNoBorder)
    precondition(sidebarTabs.tabViewItems.count == 2 && sidebarTabs.selectedTabViewItemIndex == 0)
    let detailPages = detailTabs.structureDetailTabViewController!
    detailPages.selectedTabViewItemIndex = 1
    item.isCollapsed = true
    renderer.toggleBuilder(nil)
    split.view.layoutSubtreeIfNeeded()
    let builderTabs = sidebarTabs.builder!
    precondition(builderTabs.tabStyle == .unspecified && builderTabs.tabView.tabViewType == .noTabsNoBorder)
    precondition(builderTabs.tabViewItems.count == 11 && builderTabs.selectedTabViewItemIndex == 2)
    func selectBuilder(_ name: String)
    {
      let index = builderTabs.tabViewItems.firstIndex { $0.label == name }!
      if index != builderTabs.selectedTabViewItemIndex
      {
        let header = builderTabs.activeBuilder!.view.allSubViewsOf(type: BuilderHeader.self).first!
        let picker = header.tools
        let option = picker.itemArray.dropFirst().first { $0.tag == index }!
        picker.select(option)
        picker.sendAction(picker.action, to: picker.target)
      }
      precondition(builderTabs.selectedTabViewItemIndex == index, name)
      split.view.layoutSubtreeIfNeeded()
      precondition(host.builder === builderTabs.activeBuilder && host.allSubViewsOf(type: BuilderPreview.self).count == 1)
    }
    let crystal = builderTabs.activeBuilder as! CrystalBuilderViewController
    let undo = project.undoManager
    undo.groupsByEvent = false
    try checkCommonTools(builderTabs, project, document)
    let frame = project.sceneList.selectedScene!.selectedMovie!.selectedFrame!
    let originalCell = structure.cell
    let originalTree = structure.atomTreeController
    precondition(!crystal.supports(molecule) && crystal.supports(Structure.molecularCrystal()))
    precondition(!crystal.supports(Structure.proteinCrystal()))
    let modes = crystal.view.allSubViewsOf(type: NSSegmentedControl.self).first!
    func changeMode(_ index: Int)
    {
      modes.selectedSegment = index
      modes.sendAction(modes.action, to: modes.target)
      testWindow.layoutIfNeeded()
      for control in crystal.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
      {
        let bounds = control.convert(control.bounds, to: crystal.view)
        precondition(crystal.view.bounds.insetBy(dx: -1, dy: -1).contains(bounds), "Mode \(index) clips \(control)")
      }
    }
    changeMode(0)
    func press(_ title: String)
    {
      let button = crystal.view.allSubViewsOf(type: NSButton.self).first { $0.title == title }!
      precondition(button.isEnabled)
      undo.beginUndoGrouping()
      button.sendAction(button.action, to: button.target)
      undo.endUndoGrouping()
      builderTabs.modelChanged()
    }
    func field(_ label: String) -> NSTextField
    {
      crystal.view.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == label }!
    }
    let presets = crystal.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.contains("Cubic F") }!
    for index in 1..<presets.numberOfItems
    {
      presets.selectItem(at: index)
      presets.sendAction(presets.action, to: presets.target)
      press("Apply Lattice")
      precondition(structure.spaceGroupHallNumber != 1, "Preset \(index)")
      undo.undo()
      builderTabs.modelChanged()
      precondition(structure.cell.unitCell == originalCell.unitCell && structure.atomTreeController === originalTree)
    }
    precondition(CrystalGeometry.lattice([2,2,2,10,10,175], in: structure) == nil)
    precondition(CrystalGeometry.lattice([9999,9999,9999,90,90,90], in: structure) == nil)
    changeMode(1)
    let groups = crystal.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.numberOfItems > 500 }!
    groups.selectItem(withTag: 2)
    press("Apply Symmetry")
    precondition(structure.spaceGroupHallNumber == 2)
    changeMode(2)
    let wyckoff = crystal.view.allSubViewsOf(type: NSTextField.self).first { $0.stringValue.hasPrefix("Wyckoff position") }!
    precondition(wyckoff.stringValue.contains("1a"))
    press("Add Site")
    let special = structure.atomTreeController.rootNodes.first!.representedObject
    precondition(special.copies.filter { $0.type == .copy }.count == 1)
    undo.undo()
    builderTabs.modelChanged()
    field("x").stringValue = "1/4"
    field("Occupancy").stringValue = "0.75"
    press("Add Site")
    precondition(wyckoff.stringValue.contains("2i"))
    let first = structure.atomTreeController.rootNodes.first!
    precondition(first.representedObject.copies.count == 2 && first.representedObject.occupancy == 0.75)
    let duplicate = crystal.view.allSubViewsOf(type: NSButton.self).first { $0.title == "Add Site" }!
    duplicate.sendAction(duplicate.action, to: duplicate.target)
    precondition(structure.atomTreeController.rootNodes.count == 1)
    field("y").stringValue = "0.25"
    press("Update Selected Site")
    precondition(structure.atomTreeController.rootNodes[0].representedObject.position.y == 0.25)
    changeMode(3)
    let defects = crystal.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.contains("Vacancy") }!
    defects.selectItem(at: 1)
    defects.sendAction(defects.action, to: defects.target)
    field("Element").stringValue = "N"
    press("Create Defect")
    precondition(structure.atomTreeController.rootNodes[0].representedObject.elementIdentifier == 7)
    defects.selectItem(at: 0)
    defects.sendAction(defects.action, to: defects.target)
    press("Create Defect")
    precondition(structure.atomTreeController.rootNodes.isEmpty)
    undo.undo()
    undo.undo()
    undo.undo()
    builderTabs.modelChanged()
    precondition(structure.atomTreeController.rootNodes.first === first)
    changeMode(4)
    press("Make Supercell")
    precondition(structure.atomTreeController.rootNodes.count == 16 && structure.spaceGroupHallNumber == 1)
    undo.undo()
    precondition(structure.atomTreeController.rootNodes.first === first && structure.spaceGroupHallNumber == 2)
    undo.redo()
    precondition(structure.atomTreeController.rootNodes.count == 16)
    undo.undo()
    let angled = CrystalGeometry.supercell([1,1,0,-1,1,0,0,0,1], in: structure)!
    precondition(angled.atoms.rootNodes.count == 4 && abs(angled.cell.volume / originalCell.volume - 2) < 1e-8)
    precondition(CrystalGeometry.supercell([1,0,0,0,0,0,0,0,1], in: structure) == nil)
    undo.undo()
    undo.undo()
    precondition(structure.atomTreeController === originalTree && originalTree.rootNodes.isEmpty)
    let cartesian = Structure.molecularCrystal(name: "Cartesian")
    frame.object = cartesian
    builderTabs.modelChanged()
    precondition(builderTabs.activeBuilder is MolecularBuilderViewController)
    selectBuilder("Crystal Builder")
    changeMode(3)
    defects.selectItem(at: 2)
    defects.sendAction(defects.action, to: defects.target)
    field("x").stringValue = "1/2"
    field("y").stringValue = "0"
    field("z").stringValue = "0"
    press("Create Defect")
    let interstitial = cartesian.atomTreeController.rootNodes[0].representedObject
    precondition(abs(interstitial.position.x - cartesian.cell.a / 2) < 1e-8)
    let resized = CrystalGeometry.lattice([8,9,10,90,90,90], in: cartesian)!
    precondition(abs(resized.atoms.rootNodes[0].representedObject.position.x - 4) < 1e-8)
    undo.undo()
    let periodic = cartesian.periodicDomain
    cartesian.periodicDomain = nil
    builderTabs.modelChanged()
    precondition(builderTabs.activeBuilder == nil && builderTabs.activeStructure == nil && host.builder == nil)
    cartesian.periodicDomain = periodic
    frame.object = molecule
    builderTabs.modelChanged()
    let molecular = builderTabs.activeBuilder as! MolecularBuilderViewController
    let sidebar = builderTabs.view
    let palette = molecular.view.allSubViewsOf(type: BuilderPalette.self).first!
    let header = molecular.view.allSubViewsOf(type: BuilderHeader.self).first!
    precondition(header.title.stringValue == "Molecular Builder" && header.tools.isHidden)
    func checkBuilderLayout()
    {
      testWindow.layoutIfNeeded()
      let tab = sidebarTabs.tabView
      let frame = sidebar.convert(sidebar.bounds, to: tab)
      precondition(frame == tab.contentRect, "Builder \(frame) should fill \(tab.contentRect)")
      let page = builderTabs.activeBuilder!.view
      precondition(page.convert(page.bounds, to: builderTabs.tabView) == builderTabs.tabView.contentRect)
      let library = page.allSubViewsOf(type: BuilderPalette.self).first!
      precondition(library.convert(library.bounds, to: nil).minY == split.view.convert(split.view.bounds, to: nil).minY)
    }
    checkBuilderLayout()
    for height in [980, 510, 600]
    {
      testWindow.setContentSize(NSSize(width: 1211, height: height))
      checkBuilderLayout()
    }
    precondition(!item.isCollapsed && sidebarTabs.selectedTabViewItemIndex == 1)
    precondition(palette.blocks.contains { $0.name == "Methyl" } && !palette.blocks.contains(where: \.isFrameworkBlock))
    precondition(molecular.view.allSubViewsOf(type: NSSegmentedControl.self).first?.segmentCount == 2)
    precondition(!molecular.view.allSubViewsOf(type: NSPopUpButton.self).contains { $0.itemTitles.contains("Empty molecule") })
    precondition(detailTabs.structureDetailTabViewController === detailPages)
    precondition(renderer.builder === sidebarTabs.builder && sidebar.window === testWindow)
    precondition(host.allSubViewsOf(type: BuilderPalette.self).isEmpty)
    precondition(host.registeredDraggedTypes.contains(BuilderPalette.pasteboardType))
    precondition(!molecular.isPlacing && molecular.preview.placement == nil)
    let molecularSearch = palette.allSubViewsOf(type: NSSearchField.self).first!
    molecularSearch.stringValue = "Hydroxyl"
    palette.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: molecularSearch))
    palette.onSelect?(palette.blocks.firstIndex { $0.name == "Hydroxyl" }!)
    let done = sidebar.allSubViewsOf(type: NSButton.self).first { $0.title == "Done" }!
    done.sendAction(done.action, to: done.target)
    precondition(host.builder == nil && !host.registeredDraggedTypes.contains(BuilderPalette.pasteboardType))
    precondition(item.isCollapsed && sidebarTabs.selectedTabViewItemIndex == 0 && detailPages.selectedTabViewItemIndex == 1)
    item.isCollapsed = false
    split.view.layoutSubtreeIfNeeded()
    frame.object = structure
    func edit(_ structure: Structure, remove: [SKAtomTreeNode] = [], insert: [(String,[BuilderAtom])])
    {
      undo.beginUndoGrouping()
      precondition(renderer.applyBuilderEdit(to: structure, removing: remove, inserting: insert, actionName: "Test"))
      undo.endUndoGrouping()
    }
    func site(_ node: SKAtomTreeNode, _ structure: Structure) -> BuilderSite
    {
      let copy = node.representedObject.copies[0]
      return BuilderSite(structure: structure, position: BuilderSite.cartesian(copy.position, in: structure), node: node, copy: copy)
    }
    edit(structure, insert: layer.blocks)
    let tree = structure.atomTreeController
    let original = tree.rootNodes
    precondition(original.count == 12)
    let bonds = structure.bondSetController.bonds
    precondition(bonds.contains { $0.boundaryType == .external })
    precondition(BuilderSite.fragment(original[4].childNodes, in: structure)?.ports.count == 4)
    precondition(BuilderSite.fragment(tree.flattenedLeafNodes(), in: structure) == nil)
    let seam = Structure.crystal(name: "Across boundary")
    seam.cell = SKCell(unitCell: double3x3(diagonal: SIMD3<Double>(repeating: 10)))
    edit(seam, insert: [("Across boundary", [BuilderAtom(element: 6, position: SIMD3<Double>(9.3,5,5)),
                                            BuilderAtom(element: 6, position: SIMD3<Double>(0.8,5,5))])])
    let unwrapped = BuilderSite.fragment(seam.atomTreeController.flattenedLeafNodes(), in: seam)!
    precondition(abs(simd_distance(unwrapped.atoms[0].position,unwrapped.atoms[1].position) - 1.5) < 1e-6)
    undo.undo()
    let net = BuilderPreview()
    net.updateNet(structure)
    precondition(net.hasNet)
    camera.resetForNewBoundingBox(project.renderBoundingBox)
    camera.updateCameraForWindowResize(width: host.bounds.width, height: host.bounds.height)
    camera.resetCameraDistance()
    renderer.installSequenceStripIfNeeded()
    renderer.reloadSequenceStripNow()
    let viewingStrip = renderer.sequenceStripPanel!
    let atomStripVisible = !viewingStrip.isHidden
    precondition(atomStripVisible == renderer.showsSequenceStrip)
    let stripMenu = NSMenuItem(title: "", action: #selector(RenderTabViewController.toggleSequenceStrip(_:)), keyEquivalent: "")
    renderer.toggleBuilder(nil)
    precondition(viewingStrip.isHidden && !renderer.validateMenuItem(stripMenu))
    renderer.reloadSequenceStripNow()
    precondition(viewingStrip.isHidden && !builderTabs.commonTools.isHidden)
    // The same generic crystal now has recognizable framework groups.
    let builder = builderTabs.activeBuilder as! MOFBuilderViewController
    precondition(!builder.isPlacing)
    let blocks = builder.view.allSubViewsOf(type: BuilderPalette.self).first!
    split.view.layoutSubtreeIfNeeded()
    checkBuilderLayout()
    precondition(blocks !== palette && blocks.blocks.contains { $0.name == "Cu₂ paddlewheel" })
    precondition(!blocks.blocks.contains { $0.name == "Methyl" })
    precondition(Set((palette.blocks + blocks.blocks).map(\.name)).isSuperset(of: library.map(\.name)))
    let search = blocks.allSubViewsOf(type: NSSearchField.self).first!
    search.stringValue = "BDC"
    blocks.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
    blocks.onSelect?(blocks.blocks.firstIndex { $0.name == "NH₂-BDC" }!)
    precondition(sidebar.allSubViewsOf(type: NSTextField.self).contains { $0.stringValue == "NH₂-BDC" })
    renderer.pick = [1,0,0,8]
    let table = blocks.allSubViewsOf(type: NSTableView.self).first!
    let drag = TestDrag()
    drag.draggingSource = table
    drag.draggingLocation = host.convert(NSPoint(x: host.bounds.midX, y: host.bounds.midY), to: nil)
    let payload = blocks.tableView(table, pasteboardWriterForRow: table.selectedRow)!
    precondition(drag.draggingPasteboard.writeObjects([payload]))
    precondition(host.draggingEntered(drag) == .copy)
    precondition(builder.preview.placement?.block.name == "NH₂-BDC")
    host.draggingExited(drag)
    precondition(builder.preview.placement == nil && tree.rootNodes == original)
    precondition(host.draggingUpdated(drag) == .copy && host.performDragOperation(drag))
    drag.draggingPasteboard.releaseGlobally()
    split.view.layoutSubtreeIfNeeded()
    precondition(builder.preview.placement?.exchange == true && tree.rootNodes == original)
    let controls = sidebar.allSubViewsOf(type: NSSegmentedControl.self)
    let mode = controls.first { $0.segmentCount == 3 && $0.label(forSegment: 2) == "Net" }!
    precondition(mode.isEnabled(forSegment: 2))
    mode.selectedSegment = 2
    mode.sendAction(mode.action, to: mode.target)
    split.view.layoutSubtreeIfNeeded()
    precondition(builder.preview.showNet && builder.preview.placement == nil)
    let bridge = layer.wireframe()[0]
    let center = builder.preview.netPoint((bridge.0 + bridge.1) / 2, in: structure)
    builder.place(at: center)
    precondition(builder.preview.placement?.exchange == true)
    selectBuilder("Molecular Builder")
    checkBuilderLayout()
    precondition(builderTabs.activeBuilder === molecular && molecularSearch.stringValue == "Hydroxyl")
    precondition(builder.preview.superview == nil && builder.preview.placement == nil && !builder.preview.hasNet)
    precondition(molecular.preview.superview === host && !molecular.preview.showNet && tree.rootNodes == original)
    precondition(!molecular.isPlacing)
    palette.onSelect?(palette.blocks.firstIndex { $0.name == "Hydroxyl" }!)
    molecular.place(at: center)
    precondition(molecular.preview.placement?.block.name == "Hydroxyl" && molecular.preview.placement?.exchange == false)
    builderTabs.modelChanged()
    precondition(builderTabs.activeBuilder === molecular && molecular.preview.placement == nil)
    renderer.closeBuilder()
    renderer.toggleBuilder(nil)
    precondition(builderTabs.activeBuilder === builder)
    checkBuilderLayout()
    precondition(builderTabs.activeBuilder === builder && builder.preview.showNet && search.stringValue == "BDC")
    builder.place(at: center)
    precondition(builder.preview.placement?.exchange == true)
    renderer.closeBuilder()
    precondition(viewingStrip.isHidden != atomStripVisible && renderer.validateMenuItem(stripMenu))
    precondition(builderTabs.commonTools.superview == nil)
    precondition(builder.preview.placement == nil && builder.preview.sites.isEmpty && !builder.preview.hasNet)
    precondition(builder.preview.superview == nil && sidebarTabs.selectedTabViewItemIndex == 0 && !item.isCollapsed)
    // Simulate a saved block from another window without writing user preferences.
    let saved = BuilderBlock(name: "Other window", category: "My Blocks", atoms: block("Methane").atoms, ports: [])
    UserDefaults.standard.register(defaults: ["MaterialsBuilder.MyBlocks": try JSONEncoder().encode([saved])])
    renderer.toggleBuilder(nil)
    precondition(builderTabs.activeBuilder === builder && builder.preview.showNet && builder.preview.placement == nil)
    precondition(blocks.blocks.last?.name == saved.name && search.stringValue == "BDC")
    builder.place(at: center)
    precondition(builder.preview.placement?.exchange == true)
    split.view.layoutSubtreeIfNeeded()
    checkBuilderLayout()
    let boundaryBar = builder.view.allSubViewsOf(type: BuilderBoundary.self).first!
    let spaceBelowBar = boundaryBar.convert(boundaryBar.bounds, to: nil).minY - sidebar.convert(sidebar.bounds, to: nil).minY
    precondition(blocks.frame.width > 230 && abs(blocks.frame.height - spaceBelowBar) < 12)
    precondition(!boundaryBar.allSubViewsOf(type: NSPopUpButton.self).first!.isEnabled)
    precondition(builder.preview.frame == host.bounds)
    if let path = ProcessInfo.processInfo.environment["BUILDER_PREVIEW"]
    {
      sidebar.wantsLayer = true
      sidebar.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
      let rep = split.view.bitmapImageRepForCachingDisplay(in: split.view.bounds)!
      split.view.cacheDisplay(in: split.view.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
    let buttons = sidebar.allSubViewsOf(type: NSButton.self)
    let apply = buttons.first { $0.title == "Apply" }!
    let scope = buttons.first { $0.title == "All matching linkers" }!
    scope.state = .on
    scope.sendAction(scope.action, to: scope.target)
    precondition(builder.preview.placement?.groups.count == 8)
    undo.beginUndoGrouping()
    apply.sendAction(apply.action, to: apply.target)
    undo.endUndoGrouping()
    precondition(tree.rootNodes.filter { $0.displayName == "NH₂-BDC" }.count == 8)
    undo.undo()
    precondition(tree.rootNodes == original)

    let master = MasterTabViewController()
    let structureMaster = StructureMasterViewController()
    structureMaster.view = NSView()
    let tabs = NSTabViewController()
    // The command-line test bundle lacks the list icons.
    let icons = ["MovieSingleFrameIcon","MovieMultipleFramesIcon",
                 "CrystalIcon", "MolecularIcon", "MolecularCrystalIcon", "ProteinIcon", "ProteinCrystalIcon",
                 "EllipsoidIcon", "EllipsoidCrystalIcon", "CylinderIcon", "CylinderCrystalIcon",
                 "PrismIcon", "PrismCrystalIcon", "UnknownIcon"].map { name in
      let icon = NSImage(size: NSSize(width: 16, height: 16))
      icon.setName(name)
      return icon
    }
    let masterStoryboard = NSStoryboard(name: "Master", bundle: Bundle(for: MovieListViewController.self))
    let list = masterStoryboard.instantiateController(withIdentifier: "SceneList") as! MovieListViewController
    let frames = masterStoryboard.instantiateController(withIdentifier: "FrameList") as! FrameListViewController
    func addMenu(_ controller: NSViewController, action: Selector) -> NSMenu
    {
      let plus = controller.view.allSubViewsOf(type: NSButton.self).first { $0.action == action }!
      precondition(plus.target === controller)
      let menu = plus.menu!
      precondition(menu.item(withTitle: "Add Protein") != nil && menu.item(withTitle: "Add Polymer") != nil)
      precondition(menu.item(withTitle: "Add Molecular crystal") == nil && menu.item(withTitle: "Add Protein crystal") == nil)
      return menu
    }
    let menu = addMenu(list, action: #selector(MovieListViewController.showAddMenu(_:)))
    let frameMenu = addMenu(frames, action: #selector(FrameListViewController.showAddMenu(_:)))
    frames.proxyProject = proxy
    frames.windowController = window
    list.proxyProject = proxy
    list.windowController = window
    tabs.addTabViewItem(NSTabViewItem(viewController: list))
    structureMaster.addChild(tabs)
    master.addTabViewItem(NSTabViewItem(viewController: structureMaster))
    master.selectedTabViewItemIndex = 0
    master.windowController = window
    list.reloadData()
    frames.reloadData()
    func rightClick(_ table: NSTableView, row: Int) -> NSMenu
    {
      let bottom = table.numberOfRows == 0 ? 0 : table.rect(ofRow: table.numberOfRows - 1).maxY
      let y = row < 0 ? bottom + 10 : table.rect(ofRow: row).midY
      let point = table.convert(NSPoint(x: 12, y: y), to: nil)
      let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [],
                                     timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                                     clickCount: 1, pressure: 1)!
      return table.menu(for: event)!
    }
    func choose(_ menu: NSMenu, _ titles: String...)
    {
      defer { withExtendedLifetime(menu) {} }
      var submenu = menu
      for title in titles.dropLast() { submenu = submenu.item(withTitle: title)!.submenu! }
      let item = submenu.item(withTitle: titles.last!)!
      precondition(NSApp.sendAction(item.action!, to: item.target, from: item))
    }
    let movie = project.sceneList.selectedScene!.selectedMovie!
    frames.addStructurePreset(frameMenu.item(withTitle: "Add Polymer")!)
    let polymerFrame = movie.selectedFrame!
    precondition(movie.frames.count == 2 && movie.selectedFrames == [polymerFrame])
    precondition(builderTabs.activeBuilder is PolymerBuilderViewController && builderTabs.activeStructure === polymerFrame.object)
    let frameTable = frames.view.allSubViewsOf(type: NSTableView.self).first!
    let frameContext = rightClick(frameTable, row: 0)
    precondition(frameContext.item(withTitle: "Add Frame")?.submenu?.items.map(\.title) == frameMenu.items.map(\.title))
    precondition(movie.selectedFrame === polymerFrame)
    choose(frameContext, "Add Frame", "Add Protein")
    let insertedFrame = movie.selectedFrame!
    precondition(movie.frames == [frame, insertedFrame, polymerFrame] && builderTabs.activeBuilder is ProteinBuilderViewController)
    undo.undo()
    precondition(movie.selectedFrame === polymerFrame && movie.frames == [frame, polymerFrame])
    undo.redo()
    precondition(movie.selectedFrame === insertedFrame && movie.frames[1] === insertedFrame)
    undo.undo()
    frameTable.selectRowIndexes([0], byExtendingSelection: false)
    choose(rightClick(frameTable, row: -1), "Add Frame", "Add DNA / RNA")
    precondition(movie.frames.count == 3 && movie.frames.last === movie.selectedFrame && movie.frames[1] === polymerFrame)
    undo.undo()
    precondition(builderTabs.activeStructure === structure && builderTabs.activeBuilder === builder)
    frameTable.selectRowIndexes([1], byExtendingSelection: false)
    precondition(builderTabs.activeStructure === polymerFrame.object && builderTabs.activeBuilder is PolymerBuilderViewController)
    undo.undo()
    precondition(movie.frames == [frame] && movie.selectedFrame === frame && builderTabs.activeBuilder === builder)
    undo.redo()
    precondition(movie.selectedFrame === polymerFrame && builderTabs.activeBuilder is PolymerBuilderViewController)
    undo.undo()
    precondition(builderTabs.activeStructure === structure)
    func boundaryMenu() -> NSPopUpButton
    {
      let bar = builderTabs.activeBuilder!.view.allSubViewsOf(type: BuilderBoundary.self).first!
      return bar.allSubViewsOf(type: NSPopUpButton.self).first!
    }
    func selectBoundary(_ title: String)
    {
      let menu = boundaryMenu()
      precondition(menu.isEnabled && menu.itemTitles.contains(title))
      menu.selectItem(withTitle: title)
      menu.sendAction(menu.action, to: menu.target)
    }
    func checkBoxTransition(_ selected: Structure) throws
    {
      let builder = builderTabs.activeBuilder
      let frame = project.sceneList.selectedScene!.selectedMovie!.selectedFrame!
      let tree = selected.atomTreeController
      let bonds = selected.bondSetController
      let positions = tree.flattenedLeafNodes().map { $0.representedObject.position }
      precondition(boundaryMenu().title == "Non-periodic")
      selectBoundary("Periodic box")
      precondition(builderTabs.activeBuilder === builder && builderTabs.activeStructure === selected)
      precondition(frame.type == iRASPAObject(structure: selected).type && selected.spaceGroupHallNumber == 1)
      precondition(selected.drawUnitCell && !selected.isFractional && selected.atomTreeController === tree)
      precondition(selected.bondSetController === bonds && positions == tree.flattenedLeafNodes().map { $0.representedObject.position })
      let params: [Double] = [58, 60, 62, 90, 90, 110]
      precondition(CrystalGeometry.resizedCell([1, 1, 1, 170, 170, 170], in: selected) == nil)
      let cell = CrystalGeometry.resizedCell(params, in: selected)!
      let editor = BuilderBoxEditor()
      editor.configure(selected, editable: true) { renderer.changeBuilderBox($0, in: selected) }
      let fields = editor.view.allSubViewsOf(type: NSTextField.self).filter { $0.isEditable }
      precondition(fields.count == 6 && editor.preferredContentSize.width > 300)
      for (field, value) in zip(fields, params) { field.doubleValue = value }
      let save = editor.view.allSubViewsOf(type: NSButton.self).first { $0.title == "Set Unit Cell" }!
      save.sendAction(save.action, to: save.target)
      precondition(selected.cell.unitCell == cell.unitCell && selected.atomTreeController === tree)
      let encoder = BinaryEncoder()
      encoder.encode(frame)
      let copy = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self).object as! Structure
      precondition(copy.materialType == selected.materialType && copy.cell.unitCell == cell.unitCell)
      precondition(copy.chemicalMaterialType == selected.chemicalMaterialType)
      if let step = BuilderHistory(copy).steps.last
      {
        let rebuilt = try step.build(document: document)
        precondition(rebuilt.cell.unitCell == cell.unitCell && BuilderHistory.fingerprint(rebuilt) == step.signature)
      }
      selectBoundary("Non-periodic")
      precondition(selected.periodicDomain == nil && !selected.drawUnitCell)
      undo.undo()
      precondition(selected.cell.unitCell == cell.unitCell && boundaryMenu().title == "Periodic box")
      undo.redo()
      precondition(selected.periodicDomain == nil && boundaryMenu().title == "Non-periodic")
      undo.undo()
      undo.undo()
      undo.undo()
      precondition(selected.periodicDomain == nil && selected.atomTreeController === tree && selected.bondSetController === bonds)
    }

    func addPreset(_ name: String)
    {
      let options = menu.items.flatMap { $0.submenu?.items ?? [$0] }
      let option = options.first { $0.title == name }!
      precondition(option.target === list)
      list.addStructurePreset(option)
      testWindow.layoutIfNeeded()
    }
    func undoAddition()
    {
      while builderTabs.activeStructure !== structure && undo.canUndo
      {
        undo.undo()
        builderTabs.modelChanged()
      }
      precondition(builderTabs.activeStructure === structure)
    }
    renderer.closeBuilder()
    addPreset(layer.name)
    precondition(renderer.builder === builderTabs && builderTabs.activeBuilder === builder)
    let added = project.sceneList.selectedScene?.selectedMovie?.selectedFrame?.object as? Structure
    precondition(added !== structure && added?.atomTreeController.rootNodes.count == 12)
    undo.undo()
    precondition(project.sceneList.scenes.count == 1 && project.sceneList.selectedScene?.selectedMovie?.selectedFrame?.object === structure)
    undo.redo()
    precondition(added?.atomTreeController.rootNodes.count == 12)
    undo.undo()
    builderTabs.modelChanged()
    list.addCrystal(NSMenuItem())
    precondition(builderTabs.activeStructure !== structure && builderTabs.activeStructure?.atomTreeController.rootNodes.isEmpty == true)
    precondition(builderTabs.activeBuilder === crystal)
    let outline = list.view.allSubViewsOf(type: NSOutlineView.self).first!
    let crystalMovie = project.sceneList.selectedScene!.selectedMovie!
    let originalScene = project.sceneList.selectedScene!
    let sceneContext = rightClick(outline, row: outline.row(forItem: movie))
    precondition(sceneContext.item(withTitle: "Add Structure")?.submenu?.items.map(\.title) == menu.items.map(\.title))
    precondition(sceneContext.item(withTitle: "New Scene") == nil && originalScene.selectedMovie === crystalMovie)
    choose(sceneContext, "Add Structure", "Metal–Organic Frameworks", layer.name)
    let insertedMovie = originalScene.selectedMovie!
    precondition(originalScene.movies == [movie, insertedMovie, crystalMovie] && builderTabs.activeBuilder === builder)
    precondition(builderTabs.activeStructure?.atomTreeController.rootNodes.count == 12)
    undo.undo()
    precondition(originalScene.selectedMovie === crystalMovie && originalScene.movies == [movie, crystalMovie])
    choose(rightClick(outline, row: -1), "New Scene")
    let newScene = project.sceneList.selectedScene!
    precondition(newScene !== originalScene && newScene.movies.isEmpty && builderTabs.activeStructure == nil)
    undo.undo()
    precondition(project.sceneList.selectedScene === originalScene && originalScene.selectedMovie === crystalMovie)
    undo.redo()
    precondition(project.sceneList.selectedScene === newScene && builderTabs.activeStructure == nil)
    choose(rightClick(outline, row: outline.row(forItem: originalScene)), "Add Structure", "Add Molecule")
    precondition(project.sceneList.selectedScene === originalScene && originalScene.movies.count == 3)
    precondition(originalScene.movies.last === originalScene.selectedMovie && builderTabs.activeBuilder === molecular)
    try checkBoxTransition(builderTabs.activeStructure!)
    undo.undo()
    precondition(project.sceneList.selectedScene === newScene && builderTabs.activeStructure == nil)
    choose(rightClick(outline, row: -1), "Add Structure", "Add Protein")
    precondition(newScene.movies.count == 1 && builderTabs.activeBuilder is ProteinBuilderViewController)
    undo.undo()
    undo.undo()
    precondition(originalScene.selectedMovie === crystalMovie && project.sceneList.scenes == [originalScene])
    outline.selectRowIndexes(IndexSet(integer: outline.row(forItem: movie)), byExtendingSelection: false)
    precondition(builderTabs.activeBuilder === builder && builderTabs.activeStructure === structure)
    outline.selectRowIndexes(IndexSet(integer: outline.row(forItem: crystalMovie)), byExtendingSelection: false)
    precondition(builderTabs.activeBuilder === crystal && builderTabs.activeStructure === crystalMovie.selectedFrame?.object)
    selectBuilder("Molecular Builder")
    precondition(palette.blocks.last?.name == saved.name)
    undo.undo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === structure && builderTabs.activeBuilder === builder)
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeBuilder === crystal)
    undo.undo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeBuilder === builder)
    selectBuilder("Zeolite Builder")
    let zeolite = builderTabs.activeBuilder as! ZeoliteBuilderViewController

    let pages = zeolite.view.allSubViewsOf(type: NSSegmentedControl.self).first!
    func zeoliteAction(_ title: String, rejected: Bool = false)
    {
      let button = zeolite.view.allSubViewsOf(type: NSButton.self).first { $0.title == title }!
      precondition(button.isEnabled, title)
      if !rejected { undo.beginUndoGrouping() }
      button.sendAction(button.action, to: button.target)
      if !rejected { undo.endUndoGrouping() }
      builderTabs.modelChanged()
    }
    for (index, n) in [12, 24, 192].enumerated()
    {
      addPreset(BuilderTopology.zeolites[index].name)
      let sample = builderTabs.activeStructure!
      precondition(sample !== structure && builderTabs.activeBuilder === zeolite && zeolite.prefers(sample))
      let frameworkTree = sample.atomTreeController
      func charge() -> Double { frameworkTree.flattenedLeafNodes().reduce(0) { $0 + $1.representedObject.charge } }
      precondition(abs(charge()) < 1e-8)
      let bondCount = sample.bondSetController.bonds.count
      precondition(frameworkTree.flattenedLeafNodes().count == 3*n && bondCount == 4*n, "Framework \(index): \(bondCount) bonds")
      let framework = ZeoliteFramework(sample)!
      precondition(framework.total == n && framework.aluminumCount == 0 && framework.neighbors.allSatisfy { $0.count == 4 })
      let half = framework.candidates(limit: n / 2, enforceRule: true)
      precondition(half.count >= n/3 && framework.canAddAluminum(half), "Framework \(index) placed \(half.count) Al")
      if index == 1
      {
        let countField = zeolite.view.allSubViewsOf(type: NSTextField.self).first { $0.isEditable && $0.placeholderString == nil }!
        countField.stringValue = "8"
        zeoliteAction("Add Al Automatically")
        let substituted = ZeoliteFramework(sample)!
        precondition(substituted.aluminumCount == 8 && substituted.violations == 0 && abs(charge() + 8) < 1e-8)
        undo.undo()
        countField.stringValue = "1"
        precondition(ZeoliteFramework(sample)!.aluminumCount == 0 && abs(charge()) < 1e-8)
        // Alternating Si and Al across the square faces doubles the LTA repeat.
        let doubled = CrystalGeometry.supercell([2,0,0,0,2,0,0,0,2], in: sample)!
        let expanded = Structure.crystal(name: "LTA 2×2×2")
        expanded.cell = doubled.cell
        expanded.atomTreeController = doubled.atoms
        expanded.bondSetController = doubled.bonds
        let large = ZeoliteFramework(expanded)!
        let alternating = large.candidates(limit: 96, enforceRule: true)
        precondition(alternating.count == 96 && large.canAddAluminum(alternating))
      }
      else { precondition(half.count == n/2) }
      if index == 0
      {
        func showPage(_ index: Int)
        {
          pages.selectedSegment = index
          pages.sendAction(pages.action, to: pages.target)
          testWindow.layoutIfNeeded()
          for control in zeolite.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
          {
            let rect = control.convert(control.bounds, to: zeolite.view)
            precondition(zeolite.view.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Zeolite controls clip: \(control)")
          }
        }
        showPage(0)
        let first = framework.nodes[0]
        let adjacent = framework.nodes[framework.neighbors[0].first!]
        let rule = zeolite.view.allSubViewsOf(type: NSButton.self).first { $0.title.hasPrefix("Enforce") }!
        precondition(rule.state == .on)
        func select(_ nodes: Set<SKAtomTreeNode>)
        {
          frameworkTree.selectedTreeNodes = nodes
          builderTabs.modelChanged()
        }
        select([first, adjacent])
        zeoliteAction("Si → Al", rejected: true)
        precondition(ZeoliteFramework(sample)!.aluminumCount == 0)
        rule.state = .off
        zeoliteAction("Si → Al")
        precondition(ZeoliteFramework(sample)!.violations == 1)
        undo.undo()
        rule.state = .on
        select([first])
        zeoliteAction("Si → Al")
        precondition(ZeoliteFramework(sample)!.aluminumCount == 1)
        precondition(first.displayName == "Al" && abs(charge() + 1) < 1e-8)
        precondition(frameworkTree.flattenedLeafNodes().filter { $0.representedObject.uniqueForceFieldName == "Oa" }.count == 4)
        select([adjacent])
        zeoliteAction("Si → Al", rejected: true)
        precondition(ZeoliteFramework(sample)!.aluminumCount == 1)
        undo.undo()
        precondition(first.representedObject.elementIdentifier == 14 && first.displayName == "Si" && abs(charge()) < 1e-8)
        undo.redo()
        precondition(first.representedObject.elementIdentifier == 13 && abs(charge() + 1) < 1e-8)
        select([first])
        zeoliteAction("Al → Si")
        precondition(ZeoliteFramework(sample)!.aluminumCount == 0)
        zeoliteAction("Add Al Automatically")
        precondition(ZeoliteFramework(sample)!.aluminumCount == 1)
        showPage(1)
        zeoliteAction("Add Cation")
        precondition(ZeoliteFramework(sample)!.cationCharge == 1 && sample.bondSetController.bonds.count == bondCount)
        precondition(abs(charge()) < 1e-8)
        precondition(ZeoliteFramework.cation(0, at: SIMD3(1.0, 0, 0), in: sample) == nil)
        zeoliteAction("Add Cation", rejected: true)
        precondition(ZeoliteFramework(sample)!.cationCharge == 1)
        zeoliteAction("Remove Selected Cation")
        precondition(ZeoliteFramework(sample)!.cationCharge == 0)
        undo.undo()
        precondition(ZeoliteFramework(sample)!.cationCharge == 1)
        undo.undo()
        precondition(ZeoliteFramework(sample)!.cationCharge == 0)
        let ionPicker = zeolite.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.contains("Ca²⁺") }!
        ionPicker.selectItem(withTitle: "Ca²⁺")
        let x = zeolite.view.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == "x" }!
        x.stringValue = "1/0"
        zeoliteAction("Add Cation", rejected: true)
        precondition(ZeoliteFramework(sample)!.cationCharge == 0)
        x.stringValue = "1/1"
        zeoliteAction("Add Cation")
        precondition(ZeoliteFramework(sample)!.cationCharge == 2 && abs(charge() - 1) < 1e-8)
        undo.undo()
        undo.undo()
        undo.undo()
        undo.undo()
        precondition(ZeoliteFramework(sample)!.aluminumCount == 0)
        showPage(0)
      }
      undo.undo()
      builderTabs.modelChanged()
      precondition(builderTabs.activeStructure === structure && project.sceneList.scenes.count == 1)
    }
    // A single asymmetric Si in SOD has bridges to its own symmetry images.
    let symmetric = Structure.crystal(name: "Symmetric SOD", spaceGroupHallNumber: 513)
    let sod = BuilderTopology.zeolites[0]
    symmetric.structureMaterialType = SKStructure.MaterialType.zeolite.displayName
    symmetric.cell = SKCell(unitCell: sod.cell)
    let seeds = [14, 8].map { number in sod.blocks[0].atoms.first { $0.element == number }! }
    edit(symmetric, insert: [("SOD", seeds)])
    frame.object = symmetric
    builderTabs.modelChanged()
    precondition(builderTabs.activeBuilder === zeolite)
    let orbit = ZeoliteFramework(symmetric)!
    precondition(orbit.total == 12 && orbit.nodes.count == 1 && !orbit.canAddAluminum([0]))
    symmetric.atomTreeController.selectedTreeNodes = [orbit.nodes[0]]
    builderTabs.modelChanged()
    zeoliteAction("Si → Al", rejected: true)
    precondition(ZeoliteFramework(symmetric)!.aluminumCount == 0)
    zeoliteAction("Expand to P1")
    precondition(ZeoliteFramework(symmetric)!.nodes.count == 12 && symmetric.spaceGroupHallNumber == 1)
    undo.undo()
    precondition(symmetric.spaceGroupHallNumber == 513 && ZeoliteFramework(symmetric)!.nodes.count == 1)
    undo.undo()
    frame.object = structure
    builderTabs.modelChanged()
    selectBuilder("MOF Builder")
    addPreset("Add MOF")
    precondition(builderTabs.activeBuilder === builder && builderTabs.activeStructure!.atomTreeController.rootNodes.isEmpty)
    precondition(!builder.isPlacing && builder.preview.placement == nil && search.stringValue.isEmpty)
    undoAddition()
    addPreset("Add Zeolite")
    precondition(builderTabs.activeBuilder === zeolite && builderTabs.activeStructure!.atomTreeController.rootNodes.isEmpty)
    selectBuilder("Crystal Builder")
    changeMode(2)
    precondition(field("x").stringValue == "0" && field("Occupancy").doubleValue == 1)
    undoAddition()
    addPreset("Add Polymer")
    let polymerTarget = builderTabs.activeStructure!
    precondition(polymerTarget.atomTreeController.rootNodes.isEmpty)
    let polymerPage = builderTabs.activeBuilder as! PolymerBuilderViewController
    let controlsP = polymerPage.view.allSubViewsOf(type: NSButton.self)
    func hasError(_ page: NSViewController) -> Bool
    {
      page.view.allSubViewsOf(type: NSTextField.self).contains { $0.textColor == .systemRed && !$0.stringValue.isEmpty }
    }
    let polymerPreview = polymerPage.preview
    precondition(builderTabs.activeStructure!.numberOfAtoms == 0)
    let menusP = polymerPage.view.allSubViewsOf(type: NSPopUpButton.self)
    func choosePolymerOption(_ title: String)
    {
      let popup = menusP.first { $0.itemTitles.contains(title) }!
      popup.selectItem(withTitle: title)
      popup.sendAction(popup.action, to: popup.target)
    }
    func newPolymer() -> Structure
    {
      precondition(builderTabs.activeStructure!.numberOfAtoms > 0)
      builderTabs.modelChanged()
      let polymer = builderTabs.activeStructure!
      precondition(builderTabs.activeBuilder === polymerPage && polymerPage.prefers(polymer))
      precondition(polymer.chemicalMaterialType == .polymer && !RenderTabViewController.builderCanEdit(polymer))
      precondition(polymer.atomTreeController.rootNodes.first?.groupKind == .polymerChain)
      precondition(SequenceStripModel.residues(of: polymer.atomTreeController, structure: polymer).count == 12)
      return polymer
    }
    for height in [510, 750, 600]
    {
      testWindow.setContentSize(NSSize(width: 1211, height: height))
      testWindow.layoutIfNeeded()
      for control in polymerPage.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
      {
        let rect = control.convert(control.bounds, to: polymerPage.view)
        precondition(polymerPage.view.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Clipped polymer control \(control)")
      }
    }
    let unitsField = polymerPage.view.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == "Repeat units" }!
    func setCount(_ n: Int)
    {
      unitsField.stringValue = String(n)
      polymerPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: unitsField))
    }
    precondition(unitsField.stringValue.isEmpty)
    setCount(256)
    setCount(48)
    let deadline = Date().addingTimeInterval(5)
    while builderTabs.activeStructure!.numberOfAtoms == 0 && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    precondition(builderTabs.activeStructure!.numberOfAtoms > 0 && polymerPage.view.allSubViewsOf(type: NSTextField.self).contains { $0.stringValue.contains("48 units") })
    setCount(12)
    let pp = newPolymer()
    precondition(pp.periodicDomain == nil && pp.atomTreeController.flattenedLeafNodes().count == 110)
    precondition(pp.polymerRibbon!.backbone.tacticity.classification == .isotactic)
    undo.undo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === polymerTarget && pp === polymerTarget)
    precondition(SequenceStripModel.residues(of: pp.atomTreeController, structure: pp).count == 48)
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === pp && pp.bondSetController.bonds.count == 109)
    let hdda = PolymerRecipe.Monomer.matching("HDDA").first!
    polymerPage.chooseMonomer(hdda, primary: true)
    let hddaDeadline = Date().addingTimeInterval(10)
    while pp.numberOfAtoms != 410 && Date() < hddaDeadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    precondition(polymerPreview.reactive.count == 12 && polymerPreview.links.isEmpty && pp.atomTreeController.flattenedLeafNodes().count == 410)
    precondition(polymerPage.view.allSubViewsOf(type: NSTextField.self).contains { $0.stringValue.contains("12 unreacted") })
    let encodedHDDA = BinaryEncoder()
    encodedHDDA.encode(iRASPAObject(structure: pp))
    let decodedHDDA = try BinaryDecoder(data: encodedHDDA.data).decode(iRASPAObject.self).object as! Structure
    let hddaRecipe = BuilderHistory(decodedHDDA).recipe(PolymerRecipe.self, matching: BuilderHistory.fingerprint(decodedHDDA))
    precondition(hddaRecipe?.first == hdda && decodedHDDA.polymerRibbon!.backbone.chains[0].monomers.count == 12)
    func waitForPolymer(_ chains: Int, _ repeats: Int)
    {
      let end = Date().addingTimeInterval(15)
      while Date() < end && (pp.polymerRibbon?.backbone.chains.count != chains
        || pp.polymerRibbon?.backbone.chains.first?.monomers.count != repeats)
      { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
      precondition(pp.polymerRibbon!.backbone.chains.count == chains)
      precondition(pp.polymerRibbon!.backbone.chains.first!.monomers.count == repeats)
    }
    choosePolymerOption("Cross-linked")
    waitForPolymer(3, 12)
    precondition(polymerPreview.links.count == 9 && polymerPreview.reactive.count == 18)
    let networkTree = pp.atomTreeController
    for height in [510, 600]
    {
      testWindow.setContentSize(NSSize(width: 1211, height: height))
      testWindow.layoutIfNeeded()
      for control in polymerPage.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
      {
        let rect = control.convert(control.bounds, to: polymerPage.view)
        precondition(polymerPage.view.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Clipped network control \(control)")
      }
    }
    choosePolymerOption("Thiol–Michael")
    waitForPolymer(1, 25)
    precondition(pp.numberOfAtoms == 694 && polymerPreview.links.isEmpty && polymerPreview.reactive.isEmpty)
    precondition(polymerPreview.statistics.allSubViewsOf(type: NSTextField.self).contains {
      $0.stringValue.contains("C222H398O48S26")
    })
    undo.undo()
    builderTabs.modelChanged()
    waitForPolymer(3, 12)
    precondition(pp.atomTreeController === networkTree && menusP.contains { $0.title == "Cross-linked" })
    undo.undo()
    builderTabs.modelChanged()
    waitForPolymer(1, 12)
    precondition(pp.numberOfAtoms == 410)
    undo.undo()
    builderTabs.modelChanged()
    precondition(pp.atomTreeController.flattenedLeafNodes().count == 110 && controlsP.contains { $0.title == PolymerRecipe.Monomer.propylene.title })
    let protectedTree = pp.atomTreeController
    renderer.closeBuilder()
    renderer.toggleBuilder(nil)
    precondition(unitsField.integerValue == 12 && pp.atomTreeController === protectedTree)
    setCount(6)
    precondition(builderTabs.activeStructure === pp && SequenceStripModel.residues(of: pp.atomTreeController, structure: pp).count == 6)
    undo.undo()
    precondition(pp.atomTreeController === protectedTree && unitsField.integerValue == 12)
    addPreset("Add Polymer")
    precondition(unitsField.stringValue.isEmpty && builderTabs.activeStructure!.numberOfAtoms == 0)
    undo.undo()
    precondition(builderTabs.activeStructure === pp && unitsField.integerValue == 12)
    undoAddition()
    addPreset("Add Polymer")
    precondition(unitsField.stringValue.isEmpty)
    setCount(12)
    try checkBoxTransition(builderTabs.activeStructure!)
    selectBoundary("Periodic box")
    let boxedPolymer = newPolymer()
    precondition(boxedPolymer.materialType == .molecularCrystal && boxedPolymer.bondSetController.externalBonds.isEmpty)
    let polymerBox = boxedPolymer.cell.unitCell
    setCount(10)
    precondition(boxedPolymer.cell.unitCell == polymerBox && boxedPolymer.periodicDomain != nil)
    setCount(12)
    choosePolymerOption("Periodic chain · X")
    choosePolymerOption("Random coil")
    precondition(hasError(polymerPage) && builderTabs.activeStructure!.numberOfAtoms > 0)
    choosePolymerOption("Helical")
    choosePolymerOption("Syndiotactic")
    choosePolymerOption("Alternating")
    let periodicPP = newPolymer()
    precondition(periodicPP.spaceGroupHallNumber == 1 && periodicPP.bondSetController.externalBonds.count > 0)
    try checkPolymerArchive(periodicPP)
    selectBoundary("Periodic box")
    precondition(!periodicPP.isFractional && periodicPP.bondSetController.externalBonds.isEmpty)
    undo.undo()
    precondition(periodicPP.isFractional && boundaryMenu().title == "Periodic chain · X")
    undoAddition()
    try checkProteinGeometry(document)
    try checkProteinClashes(document)
    try checkImportedProtein(document)
    list.addProtein(NSMenuItem())
    let proteinTarget = builderTabs.activeStructure!
    precondition(proteinTarget.atomTreeController.rootNodes.isEmpty && proteinTarget.proteinRibbon != nil)
    let proteinPage = builderTabs.activeBuilder as! ProteinBuilderViewController
    let proteinButtons = proteinPage.view.allSubViewsOf(type: NSButton.self)
    precondition(!proteinButtons.contains { $0.title == "New Protein" })
    precondition(!proteinPage.view.allSubViewsOf(type: NSPopUpButton.self).contains { $0.itemTitles.contains("Build New") })
    let text = proteinPage.view.allSubViewsOf(type: NSTextView.self).first!
    func enterSequence(_ value: String)
    {
      text.string = value
      proteinPage.textDidChange(Notification(name: NSText.didChangeNotification, object: text))
    }
    func proteinOption(_ title: String)
    {
      let popup = proteinPage.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.contains(title) }!
      precondition(popup.isEnabled, title)
      popup.selectItem(withTitle: title)
      popup.sendAction(popup.action, to: popup.target)
    }
    renderer.testView.renderDataSource = project
    renderer.testView.renderCameraSource = project

    let sequenceView = text as! ProteinSequenceView
    let tiles = proteinPage.view.allSubViewsOf(type: ProteinResidueButton.self)
    precondition(tiles.count == 20 && Set(tiles.map(\.code)) == Set(ProteinRecipe.codes))
    func drop(_ code: String, at offset: Int, over length: Int = 0, cancel: Bool = false, pointer: NSPoint? = nil)
    {
      testWindow.layoutIfNeeded()
      precondition(sequenceView.registeredDraggedTypes.contains(ProteinResidueButton.type), "Missing drop registration for \(code) in \(text.string)")
      let drag = TestDrag()
      let tile = tiles.first { $0.code == code }!
      drag.draggingSource = tile
      drag.draggingPasteboard.setString(code, forType: ProteinResidueButton.type)
      let before = text.string
      let rect = sequenceView.firstRect(forCharacterRange: NSRange(location: offset, length: length), actualRange: nil)
      let x = length == 0 ? rect.minX + 0.1 : rect.midX
      drag.draggingLocation = testWindow.convertPoint(fromScreen: pointer ?? NSPoint(x: x, y: rect.midY))
      precondition(sequenceView.draggingEntered(drag) == .copy)
      let target = sequenceView.marker
      let targetRect: NSRect
      switch target
      {
      case let .insert(location, gap):
        targetRect = gap
        if let pointer
        {
          let point = sequenceView.convert(testWindow.convertPoint(fromScreen: pointer), from: nil)
          precondition(location == offset && gap.contains(point), "Misplaced wrap marker \(location) \(gap) for \(offset) \(point)")
        }
        precondition(length == 0 && gap.width >= 24 && gap.height > 0, "Unexpected gap for \(before) at \(offset)")
      case let .replace(_, highlight):
        targetRect = highlight
        precondition(length > 0 && highlight.width >= rect.width, "Unexpected replacement for \(before) at \(offset)")
      case nil: preconditionFailure("Missing residue drop target")
      }
      // Even a grab at a corner must leave the entire target row clear.
      for corner in [NSPoint(x: tile.bounds.minX, y: tile.bounds.minY), NSPoint(x: tile.bounds.maxX, y: tile.bounds.maxY)]
      {
        let start = tile.convert(corner, to: nil)
        let item = tile.draggingItem(at: start)
        let frame = tile.convert(item.draggingFrame, to: nil).offsetBy(
          dx: drag.draggingLocation.x - start.x, dy: drag.draggingLocation.y - start.y)
        precondition(frame.maxY < sequenceView.convert(targetRect, to: nil).minY && frame.minX > drag.draggingLocation.x)
      }
      sequenceView.displayIfNeeded()
      precondition(sequenceView.draggingUpdated(drag) == .copy && sequenceView.marker == target && text.string == before)
      if cancel
      {
        sequenceView.draggingExited(drag)
        precondition(text.string == before)
      }
      else
      {
        precondition(sequenceView.prepareForDragOperation(drag) && sequenceView.performDragOperation(drag))
        sequenceView.concludeDragOperation(drag)
      }
      precondition(sequenceView.marker == nil)
      drag.draggingPasteboard.releaseGlobally()
    }
    testWindow.layoutIfNeeded()
    precondition(text.string.isEmpty && text.isEditable)
    proteinTarget.isVisible = false
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure == nil && host.builder == nil && structure.isVisible)
    proteinTarget.isVisible = true
    builderTabs.modelChanged()
    precondition(builderTabs.activeBuilder === proteinPage && text.string.isEmpty)
    testWindow.layoutIfNeeded()
    drop("GLY", at: 0)
    precondition(proteinTarget.proteinRibbon?.backbone.alphaCarbonResidueCount == 1)
    func checkProteinRadii()
    {
      let atoms = proteinTarget.renderAtoms.filter { $0.position.w > 0 }
      let bonds = proteinTarget.renderInternalBonds.filter { $0.position1.w > 0 }
      precondition(!atoms.isEmpty && !bonds.isEmpty)
      let smallestAtom = atoms.map { Double($0.scale.x) * proteinTarget.atomScaleFactor }.min()!
      precondition(bonds.allSatisfy { Double($0.scale.y) * proteinTarget.bondScaleFactor < smallestAtom })
      for node in proteinTarget.atomTreeController.flattenedLeafNodes()
      {
        let atom = node.representedObject
        precondition(atom.drawRadius == proteinTarget.drawRadius(elementId: atom.elementIdentifier))
      }
    }
    checkProteinRadii()
    undo.undo()
    precondition(text.isEditable && text.string.isEmpty && proteinTarget.atomTreeController.rootNodes.isEmpty)
    undo.redo()
    precondition(text.isEditable && text.string == "GLY")
    checkProteinRadii()
    proteinTarget.atomRepresentationStyle = .custom
    proteinTarget.atomScaleFactor = 0.6
    proteinTarget.setBondScaleFactor(0.12)
    enterSequence("GLY SER")
    precondition(proteinTarget.proteinRibbon?.backbone.alphaCarbonResidueCount == 2)
    precondition(proteinTarget.atomScaleFactor == 0.6 && proteinTarget.bondScaleFactor == 0.12)
    checkProteinRadii()
    undo.undo()
    proteinTarget.setRepresentationStyle(style: .default)
    undo.undo()
    enterSequence(Array(repeating: "ALA", count: 12).joined(separator: " "))
    precondition(tiles.allSatisfy { $0.title == $0.code && $0.bounds.width >= $0.intrinsicContentSize.width })
    let sequenceScroll = sequenceView.enclosingScrollView!
    func checkSequenceHeight(scrolling: Bool) -> CGFloat
    {
      testWindow.layoutIfNeeded()
      let height = sequenceScroll.bounds.height
      let limit = proteinPage.view.bounds.height / 3
      precondition(height <= limit + 0.5 && (!scrolling || abs(height - limit) <= 0.5))
      precondition(sequenceScroll.verticalScroller?.isHidden == !scrolling)
      precondition((sequenceView.bounds.height > sequenceScroll.contentSize.height) == scrolling)
      return height
    }
    let twoRows = checkSequenceHeight(scrolling: false)
    let tileRects = tiles.map { $0.convert($0.bounds, to: proteinPage.view) }
    let editorRect = sequenceScroll.convert(sequenceScroll.bounds, to: proteinPage.view)
    let rows = Dictionary(grouping: tileRects, by: { $0.minY })
    precondition(rows.count == 2)
    for row in rows.values
    {
      let bounds = row.reduce(NSRect.null) { $0.union($1) }
      precondition(row.count == 10 && bounds.minX == editorRect.minX && bounds.maxX == editorRect.maxX)
    }
    enterSequence("")
    let oneRow = checkSequenceHeight(scrolling: false)
    precondition(abs(twoRows - oneRow - ProteinSequenceView.rowHeight) < 1)
    enterSequence("ALA\n")
    precondition(checkSequenceHeight(scrolling: false) == twoRows)
    enterSequence("")
    drop("VAL", at: 0)
    drop("GLY", at: 3)
    precondition(text.string == "VAL GLY")
    proteinOption("One-letter / FASTA")
    precondition(text.string == "VG")
    // Typing a new residue also chooses a side chain, while explicitly
    // choosing the original angle must restore the clash.
    enterSequence("AAAAAAAAAAA")
    enterSequence("AAAAAYAAAAAA")
    precondition(proteinPage.preview.clashPositions.isEmpty)
    proteinOption("−60°")
    precondition(!proteinPage.preview.clashPositions.isEmpty)
    precondition(proteinPage.preview.projectedClashes().count == proteinPage.preview.clashPositions.count)
    enterSequence("")
    precondition(proteinPage.preview.clashPositions.isEmpty)
    precondition(proteinTarget.atomTreeController.rootNodes.isEmpty)
    drop("GLY", at: 0)
    precondition(proteinTarget.proteinRibbon?.backbone.alphaCarbonResidueCount == 1)
    drop("VAL", at: 0)
    drop("PRO", at: 2)
    drop("THR", at: 1)
    precondition(text.string == "VTGP", text.string)
    precondition(proteinTarget.proteinRibbon?.backbone.chains.first?.residues.map(\.residueName) == ["VAL","THR","GLY","PRO"])
    precondition(renderer.testView.renderDataSource === project)
    precondition(builderTabs.activeStructure === proteinTarget)
    let selectedResidue = proteinPage.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles == ProteinRecipe.codes }!
    precondition(selectedResidue.titleOfSelectedItem == "THR")
    text.setSelectedRange(NSRange(location: 2, length: 0))
    tiles.first { $0.code == "TRP" }!.performClick(nil)
    precondition(text.string == "VTWGP")
    drop("SER", at: 2, cancel: true)
    drop("GLU", at: 1, over: 1, cancel: true)
    drop("LEU", at: 2, over: 1)
    precondition(text.string == "VTLGP" && selectedResidue.titleOfSelectedItem == "LEU")
    precondition(proteinTarget.proteinRibbon?.backbone.chains[0].residues[2].residueName == "LEU")
    enterSequence(">Title 🧬\nAS\nCA")
    drop("TYR", at: 2)
    precondition(text.string == ">Title 🧬\nYAS\nCA", text.string)
    drop("TRP", at: (text.string as NSString).range(of: "CA").location, over: 1)
    precondition(text.string == ">Title 🧬\nYAS\nWA", text.string)
    proteinOption("Three-letter")
    enterSequence("ALA-GLY,VAL")
    drop("MET", at: 4)
    precondition(text.string == "ALA-MET GLY,VAL", text.string)
    drop("ASN", at: 3)
    precondition(text.string == "ALA ASN-MET GLY,VAL", text.string)
    drop("GLN", at: 8, over: 3)
    precondition(text.string == "ALA ASN-GLN GLY,VAL" && selectedResidue.titleOfSelectedItem == "GLN")
    proteinOption("One-letter / FASTA")
    enterSequence("ASA")
    proteinOption("2")
    proteinOption("180°")
    drop("ALA", at: 0)
    proteinOption("3")
    precondition(proteinPage.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.contains("180°") }!.titleOfSelectedItem == "180°")
    enterSequence("")
    enterSequence("A?")
    precondition(proteinTarget.atomTreeController.rootNodes.isEmpty)
    // A soft wrap must preserve the sequence. The same insertion offset
    // can be targeted from either end of the two adjoining rows.
    let longSequence = String(repeating: "ACDEFGHIKLMNPQRSTVWY", count: 14)
    let initialPanelSize = proteinPage.view.bounds.size
    enterSequence(longSequence)
    let capped = checkSequenceHeight(scrolling: true)
    precondition(proteinPage.view.bounds.size == initialPanelSize)
    testWindow.setContentSize(NSSize(width: 1211, height: 750))
    precondition(checkSequenceHeight(scrolling: true) > capped)
    testWindow.setContentSize(NSSize(width: 1211, height: 510))
    testWindow.layoutIfNeeded()
    precondition(sequenceScroll.bounds.height <= proteinPage.view.bounds.height / 3 + 0.5)
    precondition(sequenceScroll.verticalScroller?.isHidden == false)
    precondition(proteinPage.preview.statistics.bounds.height > 0)
    testWindow.setContentSize(NSSize(width: 1211, height: 600))
    testWindow.layoutIfNeeded()
    sequenceView.scrollRangeToVisible(NSRange(location: 0, length: 1))
    precondition(sequenceView.font?.pointSize == 26 && !sequenceView.isHorizontallyResizable)
    func letterRect(_ index: Int) -> NSRect
    {
      sequenceView.firstRect(forCharacterRange: NSRange(location: index, length: 1), actualRange: nil)
    }
    let top = letterRect(0)
    guard let wrap = (1..<longSequence.count).first(where: { letterRect($0).midY < top.minY }) else
    { preconditionFailure("An uninterrupted sequence must wrap.") }
    let previous = letterRect(wrap - 1), next = letterRect(wrap)
    precondition(sequenceView.visibleRect.height >= 3 * top.height && text.string == longSequence)
    drop("PHE", at: wrap, cancel: true, pointer: NSPoint(x: previous.maxX - 0.1, y: previous.midY))
    drop("LEU", at: wrap, cancel: true, pointer: NSPoint(x: next.minX + 0.1, y: next.midY))
    drop("VAL", at: wrap, over: 1, cancel: true)
    drop("GLY", at: wrap, pointer: NSPoint(x: next.minX + 0.1, y: next.midY))
    precondition(text.string == longSequence.prefix(wrap) + "G" + longSequence.dropFirst(wrap))
    sequenceView.scrollRangeToVisible(NSRange(location: longSequence.count, length: 1))
    precondition(sequenceView.visibleRect.minY > 0)
    enterSequence(">Example\nAAAAAA\nAAAAAA")
    precondition(abs(checkSequenceHeight(scrolling: false) - twoRows - ProteinSequenceView.rowHeight) < 1)
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    let preview = proteinPage.preview
    precondition(proteinTarget.numberOfAtoms == 64 && !preview.selectedPositions.isEmpty)
    try checkBoxTransition(proteinTarget)
    proteinOption("2")
    proteinOption("SER")
    proteinOption("180°")
    precondition(text.string == ">Example\nASAAAA\nAAAAAA")
    proteinOption("Three-letter")
    precondition(text.string.hasPrefix("ALA SER ALA"))
    proteinOption("VAL")
    precondition(text.string.hasPrefix("ALA VAL ALA"))
    proteinOption("SER")
    proteinOption("One-letter / FASTA")
    precondition(text.string == ">Example\nASAAAAAAAAAA")
    let angleField = proteinPage.view.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == "ψ" }!
    angleField.stringValue = "181"
    proteinPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: angleField))
    precondition(hasError(proteinPage) && !proteinTarget.atomTreeController.rootNodes.isEmpty)
    let resetAngle = proteinButtons.first { $0.title == "Reset" }!
    resetAngle.sendAction(resetAngle.action, to: resetAngle.target)
    precondition(!hasError(proteinPage) && angleField.doubleValue == -47)
    proteinOption("Acetyl (ACE)")
    proteinOption("Amide (NH₂)")
    for height in [510, 750, 600]
    {
      testWindow.setContentSize(NSSize(width: 1211, height: height))
      testWindow.layoutIfNeeded()
      for control in proteinPage.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
      {
        let rect = control.convert(control.bounds, to: proteinPage.view)
        precondition(proteinPage.view.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Clipped protein control \(control)")
      }
      precondition(proteinPage.preview.statistics.bounds.height > 0)
    }
    let installedTree = proteinTarget.atomTreeController
    renderer.reloadSequenceStripNow()
    precondition(viewingStrip.isHidden && !builderTabs.commonTools.isHidden)
    renderer.closeBuilder()
    precondition(viewingStrip.isHidden != renderer.showsSequenceStrip)
    renderer.toggleBuilder(nil)
    precondition(viewingStrip.isHidden && builderTabs.commonTools.superview === host)
    precondition(builderTabs.activeStructure === proteinTarget && proteinTarget.atomTreeController === installedTree)
    let protein = builderTabs.activeStructure!
    precondition(builderTabs.activeBuilder === proteinPage && proteinPage.prefers(protein))
    precondition(protein.chemicalMaterialType == .protein && !RenderTabViewController.builderCanEdit(protein))
    let encoder = BinaryEncoder()
    encoder.encode(iRASPAObject(structure: protein))
    let decodedProtein = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self).object as! Structure
    for sample in [protein, decodedProtein]
    {
      let ribbon = sample.proteinRibbon!
      precondition(ribbon.backbone.chains[0].residues.map(\.residueName)[1] == "SER")
      precondition(!ribbon.ribbonMesh.vertices.isEmpty && !ribbon.ribbonMesh.indices.isEmpty)
      let strip = SequenceStripModel.residues(of: sample.atomTreeController, structure: sample)
      precondition(strip.map(\.letter).joined() == "ASAAAAAAAAAA")
      precondition(sample.bondSetController.bonds.count == sample.atomTreeController.flattenedLeafNodes().count - 1)
    }
    // Entering an existing protein must not feed its sequence back through
    // the ideal-chain generator. Each edit updates the document immediately.
    let originalProteinTree = protein.atomTreeController
    // Match the PDB importer. A side-chain edit alone leaves the ribbon in place.
    for node in originalProteinTree.flattenedLeafNodes() { node.representedObject.isVisible = false }
    let initialRibbon = protein.proteinRibbon!.ribbonMesh.vertices.map(\.position)
    func checkAtomsHidden()
    {
      precondition(!protein.renderAtoms.contains { $0.position.w > 0 })
      precondition(!protein.renderInternalBonds.contains { $0.position1.w > 0 })
    }
    checkAtomsHidden()
    func proteinPositions() -> [SIMD3<Double>]
    {
      protein.atomTreeController.flattenedLeafNodes().map(\.representedObject.position)
    }
    let originalPositions = originalProteinTree.flattenedLeafNodes().map { $0.representedObject.position }
    let initialCodes = "ALA SER" + String(repeating: " ALA", count: 10)
    precondition(!text.isEditable && text.string == initialCodes)
    precondition(checkSequenceHeight(scrolling: false) == twoRows)
    precondition(proteinPositions() == originalPositions)
    precondition(!proteinButtons.contains { $0.title == "Apply" || $0.title == "Revert" })

    text.setSelectedRange(NSRange(location: 5, length: 0))
    precondition(text.selectedRange() == NSRange(location: 4, length: 3) && selectedResidue.titleOfSelectedItem == "SER")
    proteinOption("One-letter / FASTA")
    precondition(checkSequenceHeight(scrolling: false) == oneRow)
    precondition(text.string == "ASAAAAAAAAAA" && text.selectedRange() == NSRange(location: 1, length: 1))
    precondition(protein.atomTreeController === originalProteinTree)
    proteinOption("2")
    precondition(abs(angleField.doubleValue + 47) < 0.01)
    let chiField = proteinPage.view.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == "χ" }!
    precondition(abs(chiField.doubleValue + 60) < 0.01, "SER χ₁ = \(chiField.stringValue)")
    angleField.stringValue = "8"
    proteinPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: angleField))
    let firstDigit = protein.atomTreeController
    precondition(firstDigit !== originalProteinTree && proteinPositions() != originalPositions)
    angleField.stringValue = "85"
    proteinPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: angleField))
    precondition(protein.atomTreeController === firstDigit)
    let lastDigitPositions = proteinPositions()
    precondition(firstDigit.flattenedLeafNodes().map { $0.representedObject.position } == lastDigitPositions)
    proteinPage.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: angleField))
    undo.undo()
    precondition(proteinPositions() == originalPositions && protein.atomTreeController === originalProteinTree)
    undo.redo()
    precondition(proteinPositions() == lastDigitPositions)
    undo.undo()
    let originalRender = protein.renderAtoms.map(\.position)
    var rendered: [SIMD4<Float>] = []
    renderer.onReload = { rendered = protein.renderAtoms.map(\.position) }
    chiField.stringValue = "30"
    proteinPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: chiField))
    let rotatedRender = proteinPositions().map { SIMD4<Float>(SIMD3<Float>($0), -1) }
    precondition(rendered == rotatedRender && rendered != originalRender)
    checkAtomsHidden()
    undo.undo()
    precondition(rendered == originalRender && protein.atomTreeController === originalProteinTree)
    undo.redo()
    precondition(rendered == rotatedRender)
    checkAtomsHidden()
    undo.undo()
    renderer.onReload = nil
    proteinOption("LYS")
    precondition(text.string == "AKAAAAAAAAAA")
    precondition(protein.proteinRibbon!.backbone.chains[0].residues[1].residueName == "LYS")
    let mutationPositions = proteinPositions()
    chiField.stringValue = "32"
    proteinPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: chiField))
    let rotatedSideChain = proteinPositions()
    angleField.stringValue = "82"
    proteinPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: angleField))
    let editedPositions = proteinPositions()
    precondition(originalProteinTree.flattenedLeafNodes().map { $0.representedObject.position } == originalPositions)
    checkAtomsHidden()
    precondition(builderTabs.activeStructure === protein && protein.atomTreeController !== originalProteinTree)
    precondition(protein.atomTreeController.flattenedLeafNodes().map { $0.representedObject.position } == editedPositions)
    precondition(protein.proteinRibbon!.backbone.chains[0].residues[1].residueName == "LYS")
    precondition(protein.proteinRibbon!.ribbonMesh.vertices.map(\.position) != initialRibbon)
    precondition(editedPositions.count > originalPositions.count)
    precondition(abs(chiField.doubleValue - 32) < 0.01 && abs(angleField.doubleValue - 82) < 0.01)
    precondition(protein.bondSetController.bonds.count == editedPositions.count - 1)
    undo.undo()
    precondition(proteinPositions() == rotatedSideChain)
    undo.undo()
    precondition(proteinPositions() == mutationPositions)
    undo.undo()
    precondition(protein.atomTreeController === originalProteinTree && text.string == "ASAAAAAAAAAA")
    checkAtomsHidden()
    precondition(protein.proteinRibbon!.ribbonMesh.vertices.map(\.position) == initialRibbon)
    for _ in 0..<3 { undo.redo() }
    precondition(text.string == "AKAAAAAAAAAA" && proteinPositions() == editedPositions)
    checkAtomsHidden()
    for _ in 0..<3 { undo.undo() }
    precondition(proteinPositions() == originalPositions)
    // Warnings must survive ribbon-only rendering and follow the current
    // camera. Undo and redo must clear and restore the RenderView markers.
    func clashWarning() -> Bool
    {
      proteinPage.view.allSubViewsOf(type: NSTextField.self).contains {
        $0.stringValue.contains("clash") && $0.textColor == .systemOrange
      }
    }
    drop("TYR", at: 5, over: 1)
    precondition(proteinPage.preview.clashPositions.isEmpty)
    chiField.stringValue = "-60"
    proteinPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: chiField))
    proteinPage.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: chiField))
    checkAtomsHidden()
    let marked = Set(preview.clashPositions)
    precondition(!marked.isEmpty && clashWarning())
    precondition(marked.isSubset(of: Set(proteinPositions())))
    let markers = proteinPage.preview.projectedClashes()
    precondition(markers.count == marked.count)
    let priorView = camera.worldRotation
    camera.worldRotation = simd_quatd(angle: 0.35, axis: [0, 1, 0]) * priorView
    precondition(proteinPage.preview.projectedClashes() != markers)
    camera.worldRotation = priorView
    undo.undo()
    precondition(!clashWarning() && proteinPage.preview.clashPositions.isEmpty)
    undo.redo()
    precondition(Set(preview.clashPositions) == marked && clashWarning())
    checkAtomsHidden()
    undo.undo()
    undo.undo()
    precondition(protein.atomTreeController === originalProteinTree && proteinPage.preview.clashPositions.isEmpty)
    // A center drop on a loaded chain must use the live mutation path.
    drop("PHE", at: 3, over: 1, cancel: true)
    precondition(protein.atomTreeController === originalProteinTree)
    drop("PHE", at: 3, over: 1)
    precondition(text.string == "ASAFAAAAAAAA" && selectedResidue.titleOfSelectedItem == "PHE")
    precondition(protein.proteinRibbon!.backbone.chains[0].residues[3].residueName == "PHE")
    undo.undo()
    precondition(text.string == "ASAAAAAAAAAA" && protein.atomTreeController === originalProteinTree)
    undo.redo()
    precondition(text.string == "ASAFAAAAAAAA")
    undo.undo()
    // Synthetic links on either side of the splice stay intact. The two
    // spanning it must be removed with the insertion, including their copies.
    let originalProteinBonds = protein.bondSetController
    let originalBondList = originalProteinBonds.arrangedObjects
    let sideChains = originalProteinTree.flattenedLeafNodes().map(\.representedObject).filter { $0.displayName == "CB" }
    func link(_ i: Int, _ j: Int) -> ProteinGeometry.Bond
    {
      let a = sideChains.first { $0.residueSequenceNumber == i }!
      let b = sideChains.first { $0.residueSequenceNumber == j }!
      var bond = ProteinGeometry.Bond(a, b)
      bond.copies = [SKBondNode(atom1: a.copies[0], atom2: b.copies[0], boundaryType: .internal)]
      return bond
    }
    func linkedResidues() -> Set<Set<Int>>
    {
      Set(protein.bondSetController.bonds.compactMap { bond -> Set<Int>? in
        let a = bond.atom1.asymmetricParentAtom!, b = bond.atom2.asymmetricParentAtom!
        guard a.displayName == "CB", b.displayName == "CB" else { return nil }
        return [a.residueSequenceNumber, b.residueSequenceNumber]
      })
    }
    func linkWarning() -> String?
    {
      proteinPage.view.allSubViewsOf(type: NSTextField.self).first {
        $0.stringValue.contains("cross-link")
      }?.stringValue
    }
    originalProteinBonds.arrangedObjects += [link(1,3), link(2,7), link(4,10), link(9,12)]
    originalProteinBonds.tag()
    let allLinks = linkedResidues()
    precondition(allLinks.count == 4)
    drop("GLY", at: 5)
    // The existing crystal and protein share the camera.
    precondition(simd_distance(camera.centerOfRotation, project.renderBoundingBox.center) < 1e-8)
    let cutTree = protein.atomTreeController
    precondition(text.string == "ASAAAGAAAAAAA" && linkedResidues() == [[1,3], [9,12]])
    let warning = linkWarning() ?? ""
    precondition(warning.contains("2 cross-links") && warning.contains("SER A2–ALA A7") &&
                 warning.contains("ALA A4–ALA A10") && warning.contains("⌘Z"), warning)
    undo.undo()
    precondition(protein.atomTreeController === originalProteinTree && protein.bondSetController === originalProteinBonds)
    precondition(linkedResidues() == allLinks && linkWarning() == nil && proteinPositions() == originalPositions)
    undo.redo()
    precondition(protein.atomTreeController === cutTree && linkedResidues() == [[1,3], [9,12]] && linkWarning() == warning)
    undo.undo()
    originalProteinBonds.arrangedObjects = originalBondList
    originalProteinBonds.tag()
    // Imported proteins keep the global atom switch on but hide the leaves.
    // The ribbon must update at either end and in the middle without sticks.
    func checkRibbonOnly()
    {
      checkAtomsHidden()
      let vertices = protein.proteinRibbon!.renderRibbonVertices
      precondition(!vertices.isEmpty && vertices.map(\.position) != initialRibbon)
    }
    // With only the protein visible, rotate about its world-space mass center.
    proteinOption("Three-letter")
    precondition(text.string == initialCodes)
    testWindow.layoutIfNeeded()
    sequenceView.scrollRangeToVisible(NSRange(location: 0, length: 3))
    let firstRow = letterRect(0)
    guard let nextRow = stride(from: 4, to: text.string.utf16.count, by: 4).first(where: { letterRect($0).midY < firstRow.minY }) else
    { preconditionFailure("Three-letter codes must wrap.") }
    precondition(letterRect(nextRow - 4).midY == letterRect(nextRow - 2).midY)
    drop("VAL", at: nextRow, over: 3, cancel: true)
    drop("GLY", at: nextRow)
    precondition((text.string as NSString).substring(with: NSRange(location: nextRow, length: 3)) == "GLY")
    undo.undo()
    precondition(text.string == initialCodes)
    structure.isVisible = false
    let originalOrientation = protein.orientation
    protein.orientation = simd_quatd(angle: 0.6, axis: [0, 1, 0])
    let rotation = simd_quatd(angle: 0.4, axis: [1, 0, 0])
    camera.worldRotation = rotation
    camera.updateCameraForWindowResize(width: 720, height: 480)
    camera.truck(x: 4, y: -3)
    drop("GLY", at: 0)
    precondition(camera.isOrthographic && camera.worldRotation.vector == rotation.vector)
    checkProteinCamera(camera, protein, project)
    checkRibbonOnly()
    precondition(linkWarning() == nil)
    precondition(protein.proteinRibbon!.backbone.chains[0].residues.count == 13)
    drop("VAL", at: text.string.utf16.count)
    checkRibbonOnly()
    camera.setCameraToPerspective()
    camera.updateCameraForWindowResize(width: 480, height: 720)
    drop("LYS", at: 8)
    precondition(!camera.isOrthographic && camera.worldRotation.vector == rotation.vector)
    checkProteinCamera(camera, protein, project)
    checkRibbonOnly()
    drop("THR", at: 8)
    checkRibbonOnly()
    precondition(text.string == "GLY ALA THR LYS SER" + String(repeating: " ALA", count: 10) + " VAL", text.string)
    precondition(protein.atomTreeController !== originalProteinTree)
    precondition(!preview.selectedPositions.isEmpty && Set(preview.selectedPositions).isSubset(of: Set(proteinPositions())))
    precondition(protein.proteinRibbon!.backbone.chains[0].residues.count == 16)
    precondition(protein.bondSetController.arrangedObjects.count == protein.atomTreeController.flattenedLeafNodes().count - 1)
    for bond in protein.bondSetController.arrangedObjects
    {
      precondition((0.93...2.0).contains(simd_distance(bond.atom1.position, bond.atom2.position)))
    }
    undo.undo()
    precondition(text.string == "GLY ALA LYS SER" + String(repeating: " ALA", count: 10) + " VAL")
    checkProteinCamera(camera, protein, project)
    checkRibbonOnly()
    undo.redo()
    checkProteinCamera(camera, protein, project)
    precondition(text.string == "GLY ALA THR LYS SER" + String(repeating: " ALA", count: 10) + " VAL")
    checkRibbonOnly()
    // A drop on a letter followed by a drop in the next gap used to
    // reveal the replacement and pass its visibility to the new residue.
    let previousEye = camera.eye
    drop("LEU", at: 8, over: 3)
    precondition(camera.eye == previousEye)
    precondition(text.string == "GLY ALA LEU LYS SER" + String(repeating: " ALA", count: 10) + " VAL")
    checkRibbonOnly()
    drop("GLY", at: 12)
    precondition(text.string == "GLY ALA LEU GLY LYS SER" + String(repeating: " ALA", count: 10) + " VAL")
    precondition(protein.proteinRibbon!.backbone.chains[0].residues.count == 17)
    checkRibbonOnly()
    undo.undo()
    checkRibbonOnly()
    undo.redo()
    checkRibbonOnly()
    for _ in 0..<6 { undo.undo() }
    checkProteinCamera(camera, protein, project)
    protein.orientation = originalOrientation
    structure.isVisible = true
    camera.setCameraToOrthographic()
    camera.updateCameraForWindowResize(width: host.bounds.width, height: host.bounds.height)
    camera.boundingBox = project.renderBoundingBox
    camera.resetCameraToDirection()
    precondition(text.string == initialCodes && protein.atomTreeController === originalProteinTree)
    undoAddition()
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === protein)
    undo.undo()
    builderTabs.modelChanged()
    try checkNucleicAcidGeometry(document)
    addPreset("Add DNA / RNA")
    let nucPage = builderTabs.activeBuilder as! NucleicAcidBuilderViewController
    let nucButtons = nucPage.view.allSubViewsOf(type: NSButton.self)
    let helixPreview = nucPage.preview
    let nucEditor = nucPage.view.allSubViewsOf(type: NSTextView.self).first!
    func enterBases(_ value: String)
    {
      nucEditor.string = value
      nucPage.textDidChange(Notification(name: NSText.didChangeNotification, object: nucEditor))
    }
    func helixOption(_ title: String)
    {
      let popup = nucPage.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.contains(title) }!
      popup.selectItem(withTitle: title)
      popup.sendAction(popup.action, to: popup.target)
    }
    precondition(nucEditor.string.isEmpty && builderTabs.activeStructure!.numberOfAtoms == 0)
    enterBases("AUG")
    precondition(builderTabs.activeStructure!.numberOfAtoms == 0)
    helixOption("A-RNA")
    precondition(builderTabs.activeStructure!.numberOfAtoms > 0)
    helixOption("Single-stranded")
    helixOption("Double-stranded")
    helixOption("3′ → 5′")
    let riseField = nucPage.view.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == "Rise" }!
    riseField.stringValue = "nan"
    nucPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: riseField))
    precondition(hasError(nucPage) && builderTabs.activeStructure!.numberOfAtoms > 0)
    let resetHelix = nucButtons.first { $0.title == "Reset Helix" }!
    resetHelix.sendAction(resetHelix.action, to: resetHelix.target)
    precondition(builderTabs.activeStructure!.numberOfAtoms > 0 && riseField.doubleValue == 2.8)
    enterBases(String(repeating: "A", count: 100))
    enterBases(">Example\nACGUAG")
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    precondition(builderTabs.activeStructure!.dnaRibbon!.backbone.nucleotideResidueCount == 12)
    for height in [510, 750, 600]
    {
      testWindow.setContentSize(NSSize(width: 1211, height: height))
      testWindow.layoutIfNeeded()
      for control in nucPage.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
      {
        let rect = control.convert(control.bounds, to: nucPage.view)
        precondition(nucPage.view.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Clipped helix control \(control)")
      }
      precondition(nucPage.preview.statistics.bounds.height > 0)
    }
    precondition(builderTabs.activeStructure!.numberOfAtoms > 0)

    builderTabs.modelChanged()
    let helix = builderTabs.activeStructure!
    precondition(builderTabs.activeBuilder === nucPage && nucPage.prefers(helix))
    precondition(!RenderTabViewController.builderCanEdit(helix))
    try checkBoxTransition(helix)
    selectBoundary("Periodic box")
    let helixCell = helix.cell.unitCell
    enterBases("AUG")
    precondition(helix.materialType == .dnaCrystal && helix.cell.unitCell == helixCell)
    undo.undo()
    undo.undo()
    let originalHelix = helix.atomTreeController
    addPreset("Add DNA / RNA")
    precondition(nucEditor.string.isEmpty && builderTabs.activeStructure!.numberOfAtoms == 0)
    undo.undo()
    precondition(nucEditor.string == ">Example\nACGUAG" && helix.atomTreeController === originalHelix)
    enterBases("")
    precondition(helix.atomTreeController.rootNodes.isEmpty && builderTabs.activeStructure!.numberOfAtoms == 0)
    undo.undo()
    precondition(nucEditor.string == ">Example\nACGUAG" && helix.atomTreeController === originalHelix)
    let dnaEncoder = BinaryEncoder()
    dnaEncoder.encode(iRASPAObject(structure: helix))
    let decodedHelix = try BinaryDecoder(data: dnaEncoder.data).decode(iRASPAObject.self).object as! Structure
    for sample in [helix, decodedHelix]
    {
      precondition(sample.chemicalMaterialType == .dnaRna)
      let ribbon = sample.dnaRibbon!
      precondition(ribbon.backbone.chains.count == 2 && ribbon.backbone.nucleotideResidueCount == 12)
      precondition(!ribbon.ribbonMesh.vertices.isEmpty && !ribbon.ribbonMesh.indices.isEmpty)
      let strip = SequenceStripModel.residues(of: sample.atomTreeController, structure: sample)
      precondition(strip.map(\.letter).joined() == "GAUGCAUGCAUC")
      precondition(sample.bondSetController.bonds.count == helix.bondSetController.bonds.count)
    }
    // Existing structures without a recipe use their own positions.
    func checkCoordinates(_ sample: Structure, page: NSViewController, preview: BuilderPreview)
    {
      let selected = project.sceneList.selectedScene!.selectedMovie!.selectedFrame!
      let previous = selected.object
      let tree = sample.atomTreeController
      let atoms = tree.flattenedLeafNodes().map(\.representedObject)
      let sites = atoms.map { sample.isFractional ? sample.cell.convertToCartesian($0.position) : $0.position }
      func coordinates() -> [SIMD3<Double>]
      {
        tree.flattenedLeafNodes().map { BuilderSite.cartesian($0.representedObject.position, in: sample) }
      }
      selected.object = sample
      builderTabs.modelChanged()
      precondition(builderTabs.activeBuilder === page && coordinates() == sites)
      let editor = page.view.allSubViewsOf(type: BuilderAtomEditor.self).first!
      precondition(!editor.isHiddenOrHasHiddenAncestor)
      let x = editor.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == "X" }!
      let leaves = tree.flattenedLeafNodes()
      for i in [1, 0]
      {
        tree.selectedTreeNodes = [leaves[i]]
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.RendererSelectionDidChangeNotification), object: window)
        precondition(preview.selectedPositions == [atoms[i].position] && abs(x.doubleValue - sites[i].x) < 1e-6)
      }
      x.doubleValue = sites[0].x + 0.1
      x.sendAction(x.action, to: x.target)
      precondition(sample.atomTreeController === tree && abs(coordinates()[0].x - sites[0].x - 0.1) < 1e-8)
      precondition(coordinates().dropFirst().elementsEqual(sites.dropFirst()))
      undo.undo()
      builderTabs.modelChanged()
      precondition(coordinates() == sites && sample.atomTreeController === tree)
      selected.object = previous
      builderTabs.modelChanged()
    }
    let savedHistory = BuilderHistory(decodedHelix)
    let restoredRecipe = savedHistory.recipe(NucleicAcidRecipe.self, matching: BuilderHistory.fingerprint(decodedHelix))
    precondition(restoredRecipe?.sequence == ">Example\nACGUAG")
    let regenerated = try savedHistory.steps.last!.build(document: document)
    precondition(BuilderHistory.fingerprint(regenerated) == BuilderHistory.fingerprint(decodedHelix))
    decodedHelix.builderData = ""
    checkCoordinates(decodedHelix, page: nucPage, preview: helixPreview)
    precondition(helix.atomTreeController === originalHelix && !nucEditor.isHiddenOrHasHiddenAncestor)
    undoAddition()
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === helix)
    undo.undo()
    builderTabs.modelChanged()
    try checkCarbonGeometry(document)
    addPreset("Add Carbon Nanostructure")
    let carbonPage = builderTabs.activeBuilder as! CarbonBuilderViewController
    let carbonPreview = carbonPage.preview
    precondition(builderTabs.activeStructure!.numberOfAtoms == 0 && builderTabs.activeStructure!.atomTreeController.rootNodes.isEmpty)
    func carbonOption(_ title: String)
    {
      let menu = carbonPage.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.contains(title) }!
      menu.selectItem(withTitle: title)
      menu.sendAction(menu.action, to: menu.target)
    }
    func waitForPreview()
    {
      let end = Date().addingTimeInterval(4)
      while carbonPage.view.allSubViewsOf(type: NSTextField.self).contains(where: { $0.stringValue == "Building the structure…" }) && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
      precondition(!hasError(carbonPage) && builderTabs.activeStructure!.numberOfAtoms > 0)
    }
    for kind in CarbonRecipe.Kind.allCases
    {
      carbonOption(kind.rawValue)
      waitForPreview()
      precondition((builderTabs.activeStructure!.periodicDomain == nil) == (kind == .cage))
      if kind.tubular { precondition(boundaryMenu().title == "Periodic axis · X") }
      for height in [510, 750, 600]
      {
        testWindow.setContentSize(NSSize(width: 1211, height: height))
        testWindow.layoutIfNeeded()
        for control in carbonPage.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
        {
          let rect = control.convert(control.bounds, to: carbonPage.view)
          precondition(carbonPage.view.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Clipped carbon control \(control)")
        }
        precondition(carbonPreview.statistics.bounds.height > 0)
      }
    }
    carbonOption("Graphite")
    carbonOption("Multi-wall nanotube")
    let mIndex = carbonPage.view.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == "Chiral index m" }!
    mIndex.stringValue = "7"
    carbonPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: mIndex))
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    precondition(hasError(carbonPage))
    mIndex.stringValue = "5"
    carbonPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: mIndex))
    waitForPreview()
    builderTabs.modelChanged()
    let carbon = builderTabs.activeStructure!
    precondition(builderTabs.activeBuilder === carbonPage && carbonPage.prefers(carbon) && !crystal.prefers(carbon))
    precondition(carbon.spaceGroupHallNumber == 1 && carbon.atomTreeController.rootNodes.count == 2)
    precondition(carbon.bondSetController.externalBonds.count > 0)
    undoAddition()
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === carbon)
    undo.undo()
    builderTabs.modelChanged()
    addPreset("Add Carbon Nanostructure")
    precondition(builderTabs.activeStructure!.numberOfAtoms == 0)
    carbonOption("Fullerene")
    carbonOption("C80")
    waitForPreview()
    builderTabs.modelChanged()
    let fullerene = builderTabs.activeStructure!
    precondition(fullerene.periodicDomain == nil && fullerene.bondSetController.bonds.count == 120)
    precondition(carbonPage.prefers(fullerene))
    selectBoundary("Periodic box")
    waitForPreview()
    precondition(fullerene.periodicDomain != nil && fullerene.bondSetController.externalBonds.isEmpty)
    selectBoundary("Non-periodic")
    waitForPreview()
    precondition(fullerene.periodicDomain == nil)
    let fullereneTree = fullerene.atomTreeController
    renderer.closeBuilder()
    renderer.toggleBuilder(nil)
    waitForPreview()
    precondition(fullerene.atomTreeController === fullereneTree && fullerene.numberOfAtoms == 80)
    let manualCarbon = CarbonRecipe()
    checkCoordinates(try manualCarbon.geometry().structure(document: document), page: carbonPage, preview: carbonPreview)
    checkCoordinates(try PolymerRecipe().geometry().structure(name: "Existing", document: document),
                     page: polymerPage, preview: polymerPreview)
    undoAddition()
    try checkSlabGeometry(document)
    let substrate = slabFixture()
    frame.object = substrate
    builderTabs.modelChanged()
    selectBuilder("Surface and Slab Builder")
    let slabPage = builderTabs.activeBuilder as! SlabBuilderViewController
    let slabButtons = slabPage.view.allSubViewsOf(type: NSButton.self)
    let createSlab = slabButtons.first { $0.title == "Extract Slab" }!
    let slabPreview = slabPage.preview
    func changeSlabField(_ title: String, _ value: String)
    {
      let field = slabPage.view.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == title }!
      field.stringValue = value
      slabPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
    }
    func waitForSlab()
    {
      let end = Date().addingTimeInterval(4)
      while !createSlab.isEnabled && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
      precondition(createSlab.isEnabled && slabPreview.product != nil)
    }
    waitForSlab()
    precondition(slabPreview.product?.elements.count == 20)
    precondition(builderTabs.commonTools.allSubViewsOf(type: NSButton.self).filter { $0.tag == 3 }.allSatisfy { !$0.isEnabled })
    let cutProject = slabPreview.productProject!
    precondition(renderer.testView.renderDataSource === cutProject && renderer.testView.renderCameraSource === cutProject)
    precondition((cutProject.renderStructures.first as? Structure)?.numberOfAtoms == 20)
    precondition(builderTabs.activeStructure === substrate && cutProject !== project)
    precondition(cutProject.renderCamera !== camera)
    precondition(renderer.documentImageRenderer?.renderDataSource === project)
    precondition(renderer.testView.renderDataSource === cutProject)
    let pivot = camera.centerOfRotation, orientation = camera.worldRotation
    let dragEvent = NSEvent.mouseEvent(with: .leftMouseDragged, location: .zero, modifierFlags: [],
      timestamp: 0, windowNumber: testWindow.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 0)!
    slabPreview.mouseDragged(with: dragEvent)
    precondition(camera.centerOfRotation == pivot && camera.worldRotation.vector == orientation.vector)
    let slabMenus = slabPage.view.allSubViewsOf(type: NSPopUpButton.self)
    let sizing = slabMenus.first { $0.itemTitles.contains("Minimum thickness") }!
    let bottom = slabMenus.first { $0.itemTitles.first?.contains("Na ") == true }!
    sizing.selectItem(at: 1)
    sizing.sendAction(sizing.action, to: sizing.target)
    bottom.selectItem(at: 1)
    bottom.sendAction(bottom.action, to: bottom.target)
    changeSlabField("Minimum thickness", "5.5")
    waitForSlab()
    precondition(slabPreview.product?.elements.count == 16 && slabPreview.product?.elements.first == 17)
    sizing.selectItem(at: 0)
    sizing.sendAction(sizing.action, to: sizing.target)
    changeSlabField("l", "0")
    precondition(!createSlab.isEnabled && slabPreview.product == nil)
    precondition(renderer.testView.renderDataSource === project && renderer.testView.renderCameraSource === project)
    changeSlabField("l", "1")
    changeSlabField("Layers", "4")
    changeSlabField("Frozen layers", "1")
    let matchingFaces = slabButtons.first { $0.title == "Symmetric faces" }!
    matchingFaces.state = .on
    matchingFaces.sendAction(matchingFaces.action, to: matchingFaces.target)
    waitForSlab()
    precondition(slabPreview.product?.elements.count == 20 && slabPreview.product?.highlighted.count == 4)
    precondition(sizing.titleOfSelectedItem == "Minimum layers")
    for height in [510, 750, 600]
    {
      testWindow.setContentSize(NSSize(width: 1211, height: height))
      testWindow.layoutIfNeeded()
      for control in slabPage.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
      {
        let rect = control.convert(control.bounds, to: slabPage.view)
        precondition(slabPage.view.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Clipped slab control \(control)")
      }
      precondition(slabPreview.superview === host && slabPreview.statistics.bounds.height > 0)
    }
    createSlab.sendAction(createSlab.action, to: createSlab.target)
    builderTabs.modelChanged()
    let newSlab = builderTabs.activeStructure!
    precondition(renderer.testView.renderDataSource === project && slabPreview.productProject == nil)
    precondition(newSlab !== substrate && newSlab.spaceGroupHallNumber == 1)
    precondition(newSlab.atomTreeController.rootNodes.count == 5 && substrate.atomTreeController.rootNodes.count == 2)
    undo.undo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === substrate)
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === newSlab)
    undo.undo()
    builderTabs.modelChanged()
    selectBuilder("Surface and Slab Builder")
    let periodicSlab = slabButtons.first { $0.title == "Periodic in plane" }!
    periodicSlab.state = .off
    periodicSlab.sendAction(periodicSlab.action, to: periodicSlab.target)
    waitForSlab()
    precondition(createSlab.title == "Extract Cluster")
    createSlab.sendAction(createSlab.action, to: createSlab.target)
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure?.periodicDomain == nil && builderTabs.activeStructure !== substrate)
    undo.undo()
    try checkNanoparticles(document)
    let particleSource = particleFixture()
    frame.object = particleSource
    builderTabs.modelChanged()
    selectBuilder("Nanoparticle Builder")
    let particlePage = builderTabs.activeBuilder as! NanoparticleBuilderViewController
    let particleButtons = particlePage.view.allSubViewsOf(type: NSButton.self)
    let makeParticle = particleButtons.first { $0.title == "Extract Particle" }!
    let particlePreview = particlePage.preview
    func waitForParticle()
    {
      let end = Date().addingTimeInterval(4)
      while !makeParticle.isEnabled && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
      precondition(makeParticle.isEnabled && particlePreview.product != nil)
    }
    func particleOption(_ title: String)
    {
      let menu = particlePage.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.contains(title) }!
      menu.selectItem(withTitle: title)
      menu.sendAction(menu.action, to: menu.target)
    }
    for kind in NanoparticleRecipe.Shape.allCases
    {
      particleOption(kind.rawValue)
      waitForParticle()
      for height in [510, 750, 600]
      {
        testWindow.setContentSize(NSSize(width: 1211, height: height))
        testWindow.layoutIfNeeded()
        for control in particlePage.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
        {
          let rect = control.convert(control.bounds, to: particlePage.view)
          precondition(particlePage.view.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Clipped particle control \(control)")
        }
        precondition(particlePreview.superview === host && particlePreview.statistics.bounds.height > 0)
      }
    }
    let facetText = particlePage.view.allSubViewsOf(type: NSTextView.self).first!
    func facetRows(_ input: String)
    {
      facetText.string = input
      particlePage.textDidChange(Notification(name: NSText.didChangeNotification, object: facetText))
    }
    facetRows("1 0 0 0")
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    precondition(!makeParticle.isEnabled && particlePreview.product == nil)
    facetRows("1 0 0 1\n0 1 0 1\n0 0 1 1")
    let box = particleButtons.first { $0.title == "Periodic box" }!
    box.state = .on
    box.sendAction(box.action, to: box.target)
    waitForParticle()
    particleOption("Coordination")
    precondition(particlePreview.product?.faces.count == 6 && particlePreview.product?.cell != nil)
    makeParticle.sendAction(makeParticle.action, to: makeParticle.target)
    builderTabs.modelChanged()
    let newParticle = builderTabs.activeStructure!
    precondition(newParticle !== particleSource && newParticle.spaceGroupHallNumber == 1)
    precondition(newParticle.bondSetController.externalBonds.isEmpty && particleSource.atomTreeController.rootNodes.count == 1)
    undo.undo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === particleSource)
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === newParticle)
    undo.undo()
    builderTabs.modelChanged()
    selectBuilder("Nanoparticle Builder")
    particleOption("Sphere")
    box.state = .off
    box.sendAction(box.action, to: box.target)
    waitForParticle()
    makeParticle.sendAction(makeParticle.action, to: makeParticle.target)
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure?.materialType == .molecule)
    undo.undo()
    builderTabs.modelChanged()
    checkPackingPanel(builderTabs, undo)
    try checkInterfaces(document)
    let interfaceBase = slabFixture()
    precondition(builderTabs.insertDerivedStructure(interfaceBase))
    builderTabs.modelChanged()
    selectBuilder("Interface and Heterostructure Builder")
    let interfacePage = builderTabs.activeBuilder as! InterfaceBuilderViewController
    let interfaceButtons = interfacePage.view.allSubViewsOf(type: NSButton.self)
    let makeInterface = interfaceButtons.first { $0.title == "Combine as Interface" }!
    let interfaceModel = interfacePage.preview
    func waitForInterface()
    {
      let end = Date().addingTimeInterval(4)
      while !makeInterface.isEnabled && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
      precondition(makeInterface.isEnabled && interfaceModel.product != nil)
    }
    func setInterface(_ title: String, _ value: String)
    {
      let field = interfacePage.view.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == title }!
      field.stringValue = value
      interfacePage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
    }
    waitForInterface()
    precondition(interfaceModel.product?.elements.count == 16 && interfaceModel.product?.elements.last == 29)
    for height in [510, 750, 600]
    {
      testWindow.setContentSize(NSSize(width: 1211, height: height))
      testWindow.layoutIfNeeded()
      for control in interfacePage.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
      {
        let rect = control.convert(control.bounds, to: interfacePage.view)
        precondition(interfacePage.view.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Clipped interface control \(control)")
      }
      precondition(interfaceModel.superview === host && interfaceModel.statistics.bounds.height > 0)
    }
    setInterface("Film l", "0")
    precondition(!makeInterface.isEnabled && interfaceModel.product == nil)
    setInterface("Film l", "1")
    setInterface("Interface gap", "0.5")
    let endOverlap = Date().addingTimeInterval(4)
    while interfaceModel.product == nil && Date() < endOverlap { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    precondition(!makeInterface.isEnabled && interfaceModel.product?.clashes.count == 1)
    let removeFilm = interfaceButtons.first { $0.title == "Remove overlapping film atoms" }!
    removeFilm.state = .on
    removeFilm.sendAction(removeFilm.action, to: removeFilm.target)
    waitForInterface()
    precondition(interfaceModel.product?.elements.count == 15)
    setInterface("Interface gap", "2")
    setInterface("Layer pairs", "2")
    setInterface("Film shift u", "1/4")
    let modeMenu = interfacePage.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.contains("Periodic stack") }!
    modeMenu.selectItem(at: 1)
    modeMenu.sendAction(modeMenu.action, to: modeMenu.target)
    waitForInterface()
    precondition(interfaceModel.product?.elements.count == 32)
    let tile = interfaceButtons.first { $0.title == "3 × 3 preview" }!
    tile.state = .on
    tile.sendAction(tile.action, to: tile.target)
    precondition(interfaceModel.product?.elements.count == 9 * 32)
    precondition(interfaceModel.statistics.allSubViewsOf(type: NSTextField.self).contains {
      $0.stringValue.contains("32 atoms") && $0.stringValue.contains("g/cm³")
    })
    makeInterface.sendAction(makeInterface.action, to: makeInterface.target)
    builderTabs.modelChanged()
    let interface = builderTabs.activeStructure!
    precondition(interface !== interfaceBase && interface !== particleSource && interface.spaceGroupHallNumber == 1)
    precondition(interface.atomTreeController.rootNodes.count == 14 && interface.cell.unitCell[2].z == 28)
    precondition(interface.atomTreeController.flattenedLeafNodes().count == 32)
    precondition(interfaceBase.atomTreeController.rootNodes.count == 2 && particleSource.atomTreeController.rootNodes.count == 1)
    undo.undo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === interfaceBase)
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === interface)
    undo.undo()
    undo.undo()
    frame.object = structure
    builderTabs.modelChanged()
    selectBuilder("MOF Builder")
    try checkPolymerGrowth(document)
    try checkPolymerLibrary(document)
    try checkPolymerGeometry(document)
    // The first addition in an empty project must create a scene and select
    // its frame in one undoable operation.
    let blank = ProjectStructureNode(name: "Empty", sceneList: SceneList())
    let blankProxy = ProjectTreeNode(representedObject: iRASPAProject(structureProject: blank))
    blank.undoManager.groupsByEvent = false
    renderer.proxyProject = blankProxy
    list.proxyProject = blankProxy
    frames.proxyProject = blankProxy
    list.reloadData()
    frames.reloadData()
    choose(rightClick(outline, row: -1), "New Scene")
    precondition(blank.sceneList.scenes.count == 1 && !list.collapsesSceneHeader)
    blank.undoManager.undo()
    precondition(blank.sceneList.scenes.isEmpty)
    let proteinItem = menu.item(withTitle: "Add Protein")!
    precondition(NSApp.sendAction(proteinItem.action!, to: proteinItem.target, from: proteinItem))
    precondition(blank.sceneList.scenes.count == 1 && builderTabs.activeBuilder === proteinPage && text.string.isEmpty)
    let emptyProtein = builderTabs.activeStructure!
    blank.undoManager.undo()
    precondition(blank.sceneList.scenes.isEmpty && builderTabs.activeStructure == nil && host.builder == nil)
    blank.undoManager.redo()
    precondition(builderTabs.activeStructure === emptyProtein && builderTabs.activeBuilder === proteinPage)
    withExtendedLifetime(blankProxy) {}
    withExtendedLifetime((master,icons)) {}
    renderer.proxyProject = nil
    precondition(renderer.builder == nil && !item.isCollapsed && sidebarTabs.selectedTabViewItemIndex == 0)
    precondition(detailTabs.structureDetailTabViewController === detailPages && detailPages.selectedTabViewItemIndex == 1)
    renderer.proxyProject = proxy
    let copperBonds = bonds.filter { $0.atom1.asymmetricParentAtom.elementIdentifier == 29 || $0.atom2.asymmetricParentAtom.elementIdentifier == 29 }
    precondition(copperBonds.filter { $0.atom1.asymmetricParentAtom.elementIdentifier == 8 || $0.atom2.asymmetricParentAtom.elementIdentifier == 8 }.count == 32)
    let linker = site(original[4].childNodes[0], structure)
    let amino = block("NH₂-BDC")
    precondition(linker.placement(amino, port: 0, twist: 0, length: nil)?.exchange == false)
    for all in [false,true]
    {
      let plan = linker.placement(amino, port: 1, twist: 0, length: nil, exchange: all ? .all : .single)!
      precondition(plan.exchange && plan.groups.count == (all ? 8 : 1))
      edit(structure, remove: plan.removed, insert: plan.groups.map { (amino.name,$0) })
      precondition(tree.rootNodes.count == 12 && tree.rootNodes.filter { $0.displayName == amino.name }.count == plan.groups.count)
      net.updateNet(structure)
      precondition(net.hasNet)
      undo.undo()
      precondition(tree.rootNodes == original && structure.bondSetController.bonds.count == bonds.count)
      undo.redo()
      precondition(tree.rootNodes.last?.displayName == amino.name)
      undo.undo()
    }
    let methyl = block("Methyl")
    edit(molecule, insert: [(methyl.name, methyl.placed(at: .zero, port: 0, toward: SIMD3<Double>(0,1,0), twist: 0.2))])
    let ports = BuilderSite.openPorts(in: molecule, library: library)
    precondition(ports.count == 1 && simd_distance(ports[0].direction!, SIMD3<Double>(0,1,0)) < 1e-6)
    let attachment = ports[0].placement(methyl, port: 0, twist: 0, length: 1.52)!
    edit(molecule, insert: [(methyl.name,attachment.groups[0])])
    precondition(BuilderSite.openPorts(in: molecule, library: library).isEmpty)
    precondition(molecule.bondSetController.bonds.count == 7)
    undo.undo()
    undo.undo()
    edit(molecule, insert: [("Methane",block("Methane").atoms)])
    let methane = molecule.atomTreeController.rootNodes[0]
    let hydrogen = methane.childNodes[1]
    let plan = site(hydrogen, molecule).placement(block("Hydroxyl"), port: 0, twist: 0.4, length: nil)!
    precondition(plan.removed == [hydrogen] && !plan.hasCloseContact())
    edit(molecule, remove: plan.removed, insert: [("Hydroxyl",plan.groups[0])])
    precondition(molecule.atomTreeController.flattenedLeafNodes().count == 6)
    precondition(molecule.bondSetController.bonds.count == 5)
    undo.undo()
    precondition(methane.childNodes[1] === hydrogen && molecule.bondSetController.bonds.count == 4)
    undo.redo()
    precondition(molecule.bondSetController.bonds.count == 5)
    print("Passed: RenderView builder overlays and statistics, bottom strip layout and visibility, builder toolbar, ordered geometry edits, named selections, packing, adsorption, assembly, interface candidates, archived construction history, Crystal edits and presets, Zeolite frameworks, Si/Al substitutions, cations, polymer generation, network connectivity and thiol–Michael chains, monomer library and valence, periodic cells, protein geometry, termini, residue drops, clash detection and placement, cross-link warnings, rotation, live rendering and undo, ribbon persistence, DNA/RNA helices, carbon nanostructures, surface cuts and terminations, nanoparticle shapes and coordination, interface matching and stacking, scene and frame menus, boundary transitions and Cartesian cells, contextual insertion, empty builders, recipe restoration and direct coordinate editing, sidebar and tab restoration, \(library.count) blocks, native drag/drop, ports, saved fragments, periodic layer, linker exchange, hydrogen substitution and undo/redo.")
    withExtendedLifetime((window,document,proxy,detailTabs)) {}
  }
}
