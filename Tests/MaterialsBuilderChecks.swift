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
  override func reloadData() {}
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

  @MainActor static func checkPolymerGeometry(_ document: iRASPADocument) throws
  {
    for monomer in PolymerRecipe.Monomer.allCases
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

    let detailTabs = DetailTabViewController()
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
      let picker = builderTabs.activeBuilder!.view.allSubViewsOf(type: NSPopUpButton.self).first {
        $0.itemTitles == ["Molecular Builder", "MOF Builder", "Crystal Builder", "Zeolite Builder", "Polymer Builder", "Protein Builder", "Nucleic Acid Builder", "Carbon Nanostructure Builder", "Surface and Slab Builder", "Nanoparticle Builder", "Interface and Heterostructure Builder"]
      }!
      picker.selectItem(withTitle: name)
      picker.sendAction(picker.action, to: picker.target)
      split.view.layoutSubtreeIfNeeded()
      precondition(host.builder === builderTabs.activeBuilder && host.allSubViewsOf(type: BuilderPreview.self).count == 1)
    }
    let crystal = builderTabs.activeBuilder as! CrystalBuilderViewController
    let undo = project.undoManager
    undo.groupsByEvent = false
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
    precondition(builderTabs.activeBuilder is MolecularBuilderViewController)
    cartesian.periodicDomain = periodic
    frame.object = molecule
    builderTabs.modelChanged()
    let molecular = builderTabs.activeBuilder as! MolecularBuilderViewController
    let sidebar = builderTabs.view
    let palette = molecular.view.allSubViewsOf(type: BuilderPalette.self).first!
    let toolPicker = molecular.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.contains("Crystal Builder") }!
    precondition(!toolPicker.itemArray[1].isEnabled && !toolPicker.itemArray[2].isEnabled && !toolPicker.itemArray[3].isEnabled)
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
    let molecularNew = molecular.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.pullsDown }!
    precondition(molecularNew.itemTitles.contains("Empty molecule") && !molecularNew.itemTitles.contains(layer.name))
    precondition(detailTabs.structureDetailTabViewController === detailPages)
    precondition(renderer.builder === sidebarTabs.builder && sidebar.window === testWindow)
    precondition(host.allSubViewsOf(type: BuilderPalette.self).isEmpty)
    precondition(host.registeredDraggedTypes.contains(BuilderPalette.pasteboardType))
    precondition(molecular.isPlacing)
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
    renderer.toggleBuilder(nil)
    // The same generic crystal now has recognizable framework groups.
    let builder = builderTabs.activeBuilder as! MOFBuilderViewController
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
    molecular.place(at: center)
    precondition(molecular.preview.placement?.block.name == "Hydroxyl" && molecular.preview.placement?.exchange == false)
    builderTabs.modelChanged()
    precondition(builderTabs.activeBuilder === molecular && molecular.preview.placement == nil)
    renderer.closeBuilder()
    renderer.toggleBuilder(nil)
    precondition(builderTabs.activeBuilder === molecular)
    selectBuilder("MOF Builder")
    checkBuilderLayout()
    precondition(builderTabs.activeBuilder === builder && builder.preview.showNet && search.stringValue == "BDC")
    builder.place(at: center)
    precondition(builder.preview.placement?.exchange == true)
    renderer.closeBuilder()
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
    precondition(blocks.frame.width > 230 && blocks.frame.height > sidebar.bounds.height - 60)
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
    // The command-line test bundle lacks the three outline-view icons.
    let icons = ["MovieSingleFrameIcon","MovieMultipleFramesIcon","UnknownIcon"].map { name in
      let icon = NSImage(size: NSSize(width: 16, height: 16))
      icon.setName(name)
      return icon
    }
    let listArchive = try NSKeyedArchiver.archivedData(withRootObject: NSViewController(), requiringSecureCoding: false)
    let listDecoder = try NSKeyedUnarchiver(forReadingFrom: listArchive)
    listDecoder.requiresSecureCoding = false
    listDecoder.setClass(MovieListViewController.self, forClassName: "NSViewController")
    let list = listDecoder.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as! MovieListViewController
    listDecoder.finishDecoding()
    list.view = NSView()
    list.proxyProject = proxy
    tabs.addTabViewItem(NSTabViewItem(viewController: list))
    structureMaster.addChild(tabs)
    master.addTabViewItem(NSTabViewItem(viewController: structureMaster))
    master.selectedTabViewItemIndex = 0
    master.windowController = window
    let create = sidebar.allSubViewsOf(type: NSPopUpButton.self).first { $0.pullsDown }!
    precondition(!create.itemTitles.contains("Empty molecule") && create.itemTitles.contains(layer.name))
    create.selectItem(withTitle: layer.name)
    create.sendAction(create.action, to: create.target)
    let added = project.sceneList.selectedScene?.selectedMovie?.selectedFrame?.object as? Structure
    precondition(added !== structure && added?.atomTreeController.rootNodes.count == 12)
    undo.undo()
    precondition(project.sceneList.scenes.count == 1 && project.sceneList.selectedScene?.selectedMovie?.selectedFrame?.object === structure)
    undo.redo()
    precondition(added?.atomTreeController.rootNodes.count == 12)
    undo.undo()
    builderTabs.modelChanged()
    create.selectItem(withTitle: "Empty crystal")
    create.sendAction(create.action, to: create.target)
    precondition(builderTabs.activeStructure !== structure && builderTabs.activeStructure?.atomTreeController.rootNodes.isEmpty == true)
    precondition(builderTabs.activeBuilder === builder)
    selectBuilder("Molecular Builder")
    precondition(palette.blocks.last?.name == saved.name)
    undo.undo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === structure && builderTabs.activeBuilder === builder)
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeBuilder === molecular)
    undo.undo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeBuilder === builder)
    selectBuilder("Zeolite Builder")
    let zeolite = builderTabs.activeBuilder as! ZeoliteBuilderViewController
    let frameworkPicker = zeolite.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.first?.hasPrefix("SOD") == true }!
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
      frameworkPicker.selectItem(at: index)
      zeoliteAction("New Zeolite")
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
    selectBuilder("Polymer Builder")
    let polymerPage = builderTabs.activeBuilder as! PolymerBuilderViewController
    let controlsP = polymerPage.view.allSubViewsOf(type: NSButton.self)
    let addPolymer = controlsP.first { $0.title == "New Polymer" }!
    let periodicP = controlsP.first { $0.title == "Periodic chain" }!
    let menusP = polymerPage.view.allSubViewsOf(type: NSPopUpButton.self)
    func choosePolymerOption(_ title: String)
    {
      let popup = menusP.first { $0.itemTitles.contains(title) }!
      popup.selectItem(withTitle: title)
      popup.sendAction(popup.action, to: popup.target)
    }
    func newPolymer() -> Structure
    {
      precondition(addPolymer.isEnabled)
      addPolymer.sendAction(addPolymer.action, to: addPolymer.target)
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
    setCount(256)
    setCount(48)
    let deadline = Date().addingTimeInterval(5)
    while !addPolymer.isEnabled && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    precondition(addPolymer.isEnabled && polymerPage.view.allSubViewsOf(type: NSTextField.self).contains { $0.stringValue.contains("48 units") })
    setCount(12)
    let pp = newPolymer()
    precondition(pp.periodicDomain == nil && pp.atomTreeController.flattenedLeafNodes().count == 110)
    precondition(pp.polymerRibbon!.backbone.tacticity.classification == .isotactic)
    undo.undo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === structure)
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === pp && pp.bondSetController.bonds.count == 109)
    undo.undo()
    builderTabs.modelChanged()
    periodicP.state = .on
    periodicP.sendAction(periodicP.action, to: periodicP.target)
    choosePolymerOption("Random coil")
    precondition(!addPolymer.isEnabled)
    choosePolymerOption("Helical")
    choosePolymerOption("Syndiotactic")
    choosePolymerOption("Alternating")
    let periodicPP = newPolymer()
    precondition(periodicPP.spaceGroupHallNumber == 1 && periodicPP.bondSetController.externalBonds.count > 0)
    try checkPolymerArchive(periodicPP)
    undo.undo()
    builderTabs.modelChanged()
    try checkProteinGeometry(document)
    selectBuilder("Protein Builder")
    let proteinPage = builderTabs.activeBuilder as! ProteinBuilderViewController
    let proteinButtons = proteinPage.view.allSubViewsOf(type: NSButton.self)
    let addProtein = proteinButtons.first { $0.title == "New Protein" }!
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
    enterSequence("A?")
    precondition(!addProtein.isEnabled)
    enterSequence(String(repeating: "A", count: 128))
    enterSequence(">Example\nAAAAAA\nAAAAAA")
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    let preview = proteinPage.view.allSubViewsOf(type: ChainPreviewView.self).first!
    precondition(preview.chain?.atoms.count == 64)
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
    precondition(!addProtein.isEnabled && preview.chain == nil)
    let resetAngle = proteinButtons.first { $0.title == "Reset" }!
    resetAngle.sendAction(resetAngle.action, to: resetAngle.target)
    precondition(addProtein.isEnabled && angleField.doubleValue == -47)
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
      precondition(proteinPage.view.allSubViewsOf(type: ChainPreviewView.self).first!.bounds.height > 32)
    }
    precondition(addProtein.isEnabled)
    addProtein.sendAction(addProtein.action, to: addProtein.target)
    builderTabs.modelChanged()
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
    undo.undo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === structure)
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === protein)
    undo.undo()
    builderTabs.modelChanged()
    try checkNucleicAcidGeometry(document)
    selectBuilder("Nucleic Acid Builder")
    let nucPage = builderTabs.activeBuilder as! NucleicAcidBuilderViewController
    let nucButtons = nucPage.view.allSubViewsOf(type: NSButton.self)
    let addHelix = nucButtons.first { $0.title == "New DNA" }!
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
    enterBases("AUG")
    precondition(!addHelix.isEnabled)
    helixOption("A-RNA")
    precondition(addHelix.isEnabled && addHelix.title == "New RNA")
    helixOption("Single-stranded")
    helixOption("Double-stranded")
    helixOption("3′ → 5′")
    let riseField = nucPage.view.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == "Rise" }!
    riseField.stringValue = "nan"
    nucPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: riseField))
    precondition(!addHelix.isEnabled)
    let resetHelix = nucButtons.first { $0.title == "Reset Helix" }!
    resetHelix.sendAction(resetHelix.action, to: resetHelix.target)
    precondition(addHelix.isEnabled && riseField.doubleValue == 2.8)
    enterBases(String(repeating: "A", count: 100))
    enterBases(">Example\nACGUAG")
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    let helixPreview = nucPage.view.allSubViewsOf(type: ChainPreviewView.self).first!
    precondition(helixPreview.chain?.strands.map(\.count) == [35, 35])
    for height in [510, 750, 600]
    {
      testWindow.setContentSize(NSSize(width: 1211, height: height))
      testWindow.layoutIfNeeded()
      for control in nucPage.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
      {
        let rect = control.convert(control.bounds, to: nucPage.view)
        precondition(nucPage.view.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Clipped helix control \(control)")
      }
      precondition(nucPage.view.allSubViewsOf(type: ChainPreviewView.self).first!.bounds.height > 32)
    }
    precondition(addHelix.isEnabled)
    addHelix.sendAction(addHelix.action, to: addHelix.target)
    builderTabs.modelChanged()
    let helix = builderTabs.activeStructure!
    precondition(builderTabs.activeBuilder === nucPage && nucPage.prefers(helix))
    precondition(!RenderTabViewController.builderCanEdit(helix))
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
    undo.undo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === structure)
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === helix)
    undo.undo()
    builderTabs.modelChanged()
    try checkCarbonGeometry(document)
    selectBuilder("Carbon Nanostructure Builder")
    let carbonPage = builderTabs.activeBuilder as! CarbonBuilderViewController
    let carbonButtons = carbonPage.view.allSubViewsOf(type: NSButton.self)
    let addCarbon = carbonButtons.first { $0.title == "New Crystal" }!
    let carbonPreview = carbonPage.view.allSubViewsOf(type: ChainPreviewView.self).first!
    func carbonOption(_ title: String)
    {
      let menu = carbonPage.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.contains(title) }!
      menu.selectItem(withTitle: title)
      menu.sendAction(menu.action, to: menu.target)
    }
    func waitForPreview()
    {
      let end = Date().addingTimeInterval(4)
      while !addCarbon.isEnabled && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
      precondition(addCarbon.isEnabled && carbonPreview.chain != nil)
    }
    for kind in CarbonRecipe.Kind.allCases
    {
      carbonOption(kind.rawValue)
      waitForPreview()
      for height in [510, 750, 600]
      {
        testWindow.setContentSize(NSSize(width: 1211, height: height))
        testWindow.layoutIfNeeded()
        for control in carbonPage.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
        {
          let rect = control.convert(control.bounds, to: carbonPage.view)
          precondition(carbonPage.view.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Clipped carbon control \(control)")
        }
        precondition(carbonPreview.bounds.height > 32)
      }
    }
    carbonOption("Graphite")
    carbonOption("Multi-wall nanotube")
    let mIndex = carbonPage.view.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == "Chiral index m" }!
    mIndex.stringValue = "7"
    carbonPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: mIndex))
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    precondition(!addCarbon.isEnabled && carbonPreview.chain == nil)
    mIndex.stringValue = "5"
    carbonPage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: mIndex))
    waitForPreview()
    addCarbon.sendAction(addCarbon.action, to: addCarbon.target)
    builderTabs.modelChanged()
    let carbon = builderTabs.activeStructure!
    precondition(builderTabs.activeBuilder === carbonPage && carbonPage.prefers(carbon) && !crystal.prefers(carbon))
    precondition(carbon.spaceGroupHallNumber == 1 && carbon.atomTreeController.rootNodes.count == 2)
    precondition(carbon.bondSetController.externalBonds.count > 0)
    undo.undo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === structure)
    undo.redo()
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure === carbon)
    undo.undo()
    builderTabs.modelChanged()
    carbonOption("Fullerene")
    carbonOption("C80")
    let periodicCarbon = carbonButtons.first { $0.title == "Periodic box" }!
    periodicCarbon.state = .off
    periodicCarbon.sendAction(periodicCarbon.action, to: periodicCarbon.target)
    waitForPreview()
    precondition(addCarbon.title == "New Molecule")
    addCarbon.sendAction(addCarbon.action, to: addCarbon.target)
    builderTabs.modelChanged()
    let fullerene = builderTabs.activeStructure!
    precondition(fullerene.periodicDomain == nil && fullerene.bondSetController.bonds.count == 120)
    precondition(carbonPage.prefers(fullerene))
    undo.undo()
    builderTabs.modelChanged()
    try checkSlabGeometry(document)
    let substrate = slabFixture()
    frame.object = substrate
    builderTabs.modelChanged()
    selectBuilder("Surface and Slab Builder")
    let slabPage = builderTabs.activeBuilder as! SlabBuilderViewController
    let slabButtons = slabPage.view.allSubViewsOf(type: NSButton.self)
    let createSlab = slabButtons.first { $0.title == "New Slab" }!
    let slabPreview = slabPage.view.allSubViewsOf(type: ChainPreviewView.self).first!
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
      precondition(createSlab.isEnabled && slabPreview.chain != nil)
    }
    waitForSlab()
    precondition(slabPreview.chain?.atoms.count == 20)
    let slabMenus = slabPage.view.allSubViewsOf(type: NSPopUpButton.self)
    let sizing = slabMenus.first { $0.itemTitles.contains("Minimum thickness") }!
    let bottom = slabMenus.first { $0.itemTitles.first?.contains("Na ") == true }!
    sizing.selectItem(at: 1)
    sizing.sendAction(sizing.action, to: sizing.target)
    bottom.selectItem(at: 1)
    bottom.sendAction(bottom.action, to: bottom.target)
    changeSlabField("Minimum thickness", "5.5")
    waitForSlab()
    precondition(slabPreview.chain?.atoms.count == 16 && slabPreview.chain?.atoms.first?.element == 17)
    sizing.selectItem(at: 0)
    sizing.sendAction(sizing.action, to: sizing.target)
    changeSlabField("l", "0")
    precondition(!createSlab.isEnabled && slabPreview.chain == nil)
    changeSlabField("l", "1")
    changeSlabField("Layers", "4")
    changeSlabField("Frozen layers", "1")
    let matchingFaces = slabButtons.first { $0.title == "Symmetric faces" }!
    matchingFaces.state = .on
    matchingFaces.sendAction(matchingFaces.action, to: matchingFaces.target)
    waitForSlab()
    precondition(slabPreview.chain?.atoms.count == 20 && slabPreview.chain?.highlighted.count == 4)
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
      precondition(slabPreview.bounds.height > 32)
    }
    createSlab.sendAction(createSlab.action, to: createSlab.target)
    builderTabs.modelChanged()
    let newSlab = builderTabs.activeStructure!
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
    let periodicSlab = slabButtons.first { $0.title == "Periodic in plane" }!
    periodicSlab.state = .off
    periodicSlab.sendAction(periodicSlab.action, to: periodicSlab.target)
    waitForSlab()
    precondition(createSlab.title == "New Cluster")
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
    let makeParticle = particleButtons.first { $0.title == "New Particle" }!
    let particlePreview = particlePage.view.allSubViewsOf(type: ChainPreviewView.self).first!
    func waitForParticle()
    {
      let end = Date().addingTimeInterval(4)
      while !makeParticle.isEnabled && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
      precondition(makeParticle.isEnabled && particlePreview.chain != nil)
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
        precondition(particlePreview.bounds.height > 32)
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
    precondition(!makeParticle.isEnabled && particlePreview.chain == nil)
    facetRows("1 0 0 1\n0 1 0 1\n0 0 1 1")
    let box = particleButtons.first { $0.title == "Periodic box" }!
    box.state = .on
    box.sendAction(box.action, to: box.target)
    waitForParticle()
    particleOption("Coordination")
    precondition(particlePreview.chain?.faces.count == 6 && particlePreview.chain?.cell != nil)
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
    particleOption("Sphere")
    box.state = .off
    box.sendAction(box.action, to: box.target)
    waitForParticle()
    makeParticle.sendAction(makeParticle.action, to: makeParticle.target)
    builderTabs.modelChanged()
    precondition(builderTabs.activeStructure?.materialType == .molecule)
    undo.undo()
    builderTabs.modelChanged()
    try checkInterfaces(document)
    let interfaceBase = slabFixture()
    precondition(builderTabs.insertStructure(interfaceBase))
    builderTabs.modelChanged()
    selectBuilder("Interface and Heterostructure Builder")
    let interfacePage = builderTabs.activeBuilder as! InterfaceBuilderViewController
    let interfaceButtons = interfacePage.view.allSubViewsOf(type: NSButton.self)
    let makeInterface = interfaceButtons.first { $0.title == "New Interface" }!
    let interfaceModel = interfacePage.view.allSubViewsOf(type: ChainPreviewView.self).first!
    func waitForInterface()
    {
      let end = Date().addingTimeInterval(4)
      while !makeInterface.isEnabled && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
      precondition(makeInterface.isEnabled && interfaceModel.chain != nil)
    }
    func setInterface(_ title: String, _ value: String)
    {
      let field = interfacePage.view.allSubViewsOf(type: NSTextField.self).first { $0.placeholderString == title }!
      field.stringValue = value
      interfacePage.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
    }
    waitForInterface()
    precondition(interfaceModel.chain?.atoms.count == 16 && interfaceModel.chain?.atoms.last?.element == 29)
    for height in [510, 750, 600]
    {
      testWindow.setContentSize(NSSize(width: 1211, height: height))
      testWindow.layoutIfNeeded()
      for control in interfacePage.view.allSubViewsOf(type: NSControl.self) where !control.isHiddenOrHasHiddenAncestor
      {
        let rect = control.convert(control.bounds, to: interfacePage.view)
        precondition(interfacePage.view.bounds.insetBy(dx: -1, dy: -1).contains(rect), "Clipped interface control \(control)")
      }
      precondition(interfaceModel.bounds.height > 32)
    }
    setInterface("Film l", "0")
    precondition(!makeInterface.isEnabled && interfaceModel.chain == nil)
    setInterface("Film l", "1")
    setInterface("Interface gap", "0.5")
    let endOverlap = Date().addingTimeInterval(4)
    while interfaceModel.chain == nil && Date() < endOverlap { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    precondition(!makeInterface.isEnabled && interfaceModel.chain?.clashes.count == 1)
    let removeFilm = interfaceButtons.first { $0.title == "Remove overlapping film atoms" }!
    removeFilm.state = .on
    removeFilm.sendAction(removeFilm.action, to: removeFilm.target)
    waitForInterface()
    precondition(interfaceModel.chain?.atoms.count == 15)
    setInterface("Interface gap", "2")
    setInterface("Layer pairs", "2")
    setInterface("Film shift u", "1/4")
    let modeMenu = interfacePage.view.allSubViewsOf(type: NSPopUpButton.self).first { $0.itemTitles.contains("Periodic stack") }!
    modeMenu.selectItem(at: 1)
    modeMenu.sendAction(modeMenu.action, to: modeMenu.target)
    waitForInterface()
    precondition(interfaceModel.chain?.atoms.count == 32)
    let tile = interfaceButtons.first { $0.title == "3 × 3 preview" }!
    tile.state = .on
    tile.sendAction(tile.action, to: tile.target)
    precondition(interfaceModel.chain?.atoms.count == 9 * 32)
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
    try checkPolymerGeometry(document)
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
    print("Passed: Crystal edits and presets, Zeolite frameworks, Si/Al substitutions, cations, polymer generation, periodic cells, protein geometry and termini, ribbon persistence, DNA/RNA helices, carbon nanostructures, surface cuts and terminations, nanoparticle shapes and coordination, interface matching and stacking, eleven-way builder switching, sidebar and tab restoration, \(library.count) blocks, native drag/drop, ports, saved fragments, periodic layer, New, Apply, linker exchange, hydrogen substitution and undo/redo.")
    withExtendedLifetime((window,document,proxy,detailTabs)) {}
  }
}
