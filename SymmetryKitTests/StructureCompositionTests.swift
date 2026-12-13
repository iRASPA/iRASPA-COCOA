import XCTest
import simd
import MathKit
import SymmetryKit
import RenderKit
import BinaryCodable
import ZIPFoundation
import iRASPAKit

final class StructureCompositionTests: XCTestCase
{
  // MARK: - Helpers
  
  private func makeCubicCrystal(hallNumber: Int = 523) -> Crystal
  {
    let crystal: Crystal = Crystal(name: "TestFCC")
    crystal.cell = SKCell(a: 10.0, b: 10.0, c: 10.0, alpha: 90.0 * Double.pi / 180.0, beta: 90.0 * Double.pi / 180.0, gamma: 90.0 * Double.pi / 180.0)
    crystal.spaceGroup = SKSpacegroup(HallNumber: hallNumber)
    let atom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "Si1", elementId: 14, uniqueForceFieldName: "Si", position: SIMD3<Double>(0.0, 0.0, 0.0), charge: 0.0, color: .orange, drawRadius: 1.1, bondDistanceCriteria: 1.2, occupancy: 1.0)
    crystal.atomTreeController.appendNode(SKAtomTreeNode(representedObject: atom), atArrangedObjectIndexPath: [])
    crystal.expandSymmetry()
    crystal.reComputeBoundingBox()
    crystal.reComputeBonds()
    crystal.atomTreeController.tag()
    return crystal
  }
  
  private func makeMolecularCrystal(hallNumber: Int = 523) -> MolecularCrystal
  {
    let mc: MolecularCrystal = MolecularCrystal(name: "TestMolCrystal")
    mc.cell = SKCell(a: 10.0, b: 10.0, c: 10.0, alpha: 90.0 * Double.pi / 180.0, beta: 90.0 * Double.pi / 180.0, gamma: 90.0 * Double.pi / 180.0)
    mc.spaceGroup = SKSpacegroup(HallNumber: hallNumber)
    let atom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "C1", elementId: 6, uniqueForceFieldName: "C", position: SIMD3<Double>(0.0, 0.0, 0.0), charge: 0.0, color: .gray, drawRadius: 0.8, bondDistanceCriteria: 0.77, occupancy: 0.75)
    mc.atomTreeController.appendNode(SKAtomTreeNode(representedObject: atom), atArrangedObjectIndexPath: [])
    mc.expandSymmetry()
    mc.reComputeBoundingBox()
    mc.reComputeBonds()
    mc.atomTreeController.tag()
    return mc
  }
  
  private func makeWaterMolecule() -> Molecule
  {
    let mol: Molecule = Molecule(name: "Water")
    let o: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "O1", elementId: 8, uniqueForceFieldName: "O", position: SIMD3<Double>(0.0, 0.0, 0.0), charge: -0.8, color: .red, drawRadius: 0.7, bondDistanceCriteria: 0.66, occupancy: 1.0)
    let h1: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "H1", elementId: 1, uniqueForceFieldName: "H", position: SIMD3<Double>(0.757, 0.586, 0.0), charge: 0.4, color: .white, drawRadius: 0.4, bondDistanceCriteria: 0.31, occupancy: 1.0)
    let h2: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "H2", elementId: 1, uniqueForceFieldName: "H", position: SIMD3<Double>(-0.757, 0.586, 0.0), charge: 0.4, color: .white, drawRadius: 0.4, bondDistanceCriteria: 0.31, occupancy: 1.0)
    for atom in [o, h1, h2]
    {
      mol.atomTreeController.appendNode(SKAtomTreeNode(representedObject: atom), atArrangedObjectIndexPath: [])
    }
    mol.expandSymmetry()
    mol.reComputeBoundingBox()
    mol.reComputeBonds()
    mol.atomTreeController.tag()
    return mol
  }
  
  // MARK: - 1. Capability Gating & Composition Wiring
  
  func testCapabilityGatingMatchesSubclasses()
  {
    let crystal: Object = Crystal(name: "C")
    let molCrystal: Object = MolecularCrystal(name: "MC")
    let molecule: Object = Molecule(name: "M")
    let protein: Object = Protein(name: "P")
    let proteinCrystal: Object = ProteinCrystal(name: "PC")
    let dna: Object = DNA(name: "D")
    let dnaCrystal: Object = DNACrystal(name: "DC")
    
    // Periodic crystals expose SpaceGroupEditor + RKRenderVolumetricDataSource
    for obj in [crystal, molCrystal, proteinCrystal, dnaCrystal]
    {
      XCTAssertTrue(obj is SpaceGroupEditor)
      XCTAssertTrue(obj is UnitCellEditor)
      XCTAssertTrue(obj is RKRenderVolumetricDataSource)
      XCTAssertNotNil((obj as? Structure)?.periodicDomain)
    }
    
    // Non-periodic structures do NOT expose SpaceGroupEditor or PeriodicDomain
    for obj in [molecule, protein, dna]
    {
      XCTAssertFalse(obj is SpaceGroupEditor)
      XCTAssertNil((obj as? Structure)?.periodicDomain)
    }
    
    // Ribbon capability gating
    XCTAssertTrue(protein is ProteinRibbonStructureEditor && protein is RKRenderRibbonSource)
    XCTAssertTrue(proteinCrystal is ProteinRibbonStructureEditor && proteinCrystal is RKRenderRibbonSource)
    XCTAssertFalse(protein is DNARibbonStructureEditor)
    XCTAssertFalse(crystal is ProteinRibbonStructureEditor)
    
    XCTAssertTrue(dna is DNARibbonStructureEditor && dna is RKRenderRibbonSource)
    XCTAssertTrue(dnaCrystal is DNARibbonStructureEditor && dnaCrystal is RKRenderRibbonSource)
    XCTAssertFalse(dna is ProteinRibbonStructureEditor)
    XCTAssertFalse(molecule is DNARibbonStructureEditor)
  }
  
  // MARK: - 2. PeriodicDomain Symmetry & Transformations
  
  func testFractionalAndCartesianSymmetryExpansionMatch()
  {
    let crystal: Crystal = makeCubicCrystal(hallNumber: 523) // Fm-3m (FCC: 4 images of origin)
    let mc: MolecularCrystal = makeMolecularCrystal(hallNumber: 523)
    
    let crystalCopies: [SKAtomCopy] = crystal.atomTreeController.flattenedLeafNodes().flatMap{$0.representedObject.copies}.filter{$0.type == .copy}
    let mcCopies: [SKAtomCopy] = mc.atomTreeController.flattenedLeafNodes().flatMap{$0.representedObject.copies}.filter{$0.type == .copy}
    
    XCTAssertEqual(crystalCopies.count, 4)
    XCTAssertEqual(mcCopies.count, 4)
    XCTAssertTrue(crystal.isFractional)
    XCTAssertFalse(mc.isFractional)
    XCTAssertTrue(crystal.canRemoveSymmetry)
    XCTAssertTrue(mc.canRemoveSymmetry)
    
    // Render attributes must produce identical Cartesian positions (as a set) for both fractional & Cartesian periodic domains
    let crystalRender: [RKInPerInstanceAttributesAtoms] = crystal.renderAtoms
    let mcRender: [RKInPerInstanceAttributesAtoms] = mc.renderAtoms
    XCTAssertEqual(crystalRender.count, 4)
    XCTAssertEqual(mcRender.count, 4)
    
    let sortedCrystal: [SIMD3<Float>] = crystalRender.map{ SIMD3<Float>($0.position.x, $0.position.y, $0.position.z) }.sorted {
      ($0.x, $0.y, $0.z) < ($1.x, $1.y, $1.z)
    }
    let sortedMC: [SIMD3<Float>] = mcRender.map{ SIMD3<Float>($0.position.x, $0.position.y, $0.position.z) }.sorted {
      ($0.x, $0.y, $0.z) < ($1.x, $1.y, $1.z)
    }
    for i in 0..<4
    {
      XCTAssertEqual(sortedCrystal[i].x, sortedMC[i].x, accuracy: 1e-4)
      XCTAssertEqual(sortedCrystal[i].y, sortedMC[i].y, accuracy: 1e-4)
      XCTAssertEqual(sortedCrystal[i].z, sortedMC[i].z, accuracy: 1e-4)
    }
    
    // MolecularCrystal scales radius by occupancy (0.75) and tints diffuse white for partial occupancy
    XCTAssertEqual(mcRender[0].scale.x, Float(0.8 * 0.75), accuracy: 1e-4)
    XCTAssertEqual(mcRender[0].diffuse.x, 1.0, accuracy: 1e-4)
    XCTAssertEqual(mcRender[0].diffuse.y, 1.0, accuracy: 1e-4)
    XCTAssertEqual(mcRender[0].diffuse.z, 1.0, accuracy: 1e-4)
  }
  
  func testRemovedSymmetryWrapAndSuperCell()
  {
    let crystal: Crystal = makeCubicCrystal(hallNumber: 523)
    let removed = crystal.removedSymmetry
    XCTAssertEqual(removed.spaceGroup.spaceGroupSetting.number, 1)
    XCTAssertEqual(removed.atoms.flattenedLeafNodes().count, 4)
    
    // Supercell 2x1x1 doubles the 4 FCC copies to 8
    crystal.cell.maximumReplica = SIMD3<Int32>(1, 0, 0)
    let superResult = crystal.superCell
    XCTAssertEqual(superResult.atoms.flattenedLeafNodes().count, 8)
    XCTAssertEqual(crystal.renderAtoms.count, 8)
    XCTAssertEqual(crystal.renderUnitCellSpheres.count, 3 * 2 * 2) // (0...2) x (0...1) x (0...1)
    XCTAssertFalse(crystal.renderUnitCellCylinders.isEmpty)
    
    // Wrap out-of-cell fractional coordinate back into [0, 1)^3
    crystal.cell.maximumReplica = SIMD3<Int32>(0, 0, 0)
    let leaf: SKAsymmetricAtom = crystal.atomTreeController.flattenedLeafNodes()[0].representedObject
    leaf.position = SIMD3<Double>(1.25, -0.25, 2.5)
    leaf.copies[0].position = SIMD3<Double>(1.25, -0.25, 2.5)
    let wrapped = crystal.wrapAtomsToCell
    let wrappedPos: SIMD3<Double> = wrapped.atoms.flattenedLeafNodes()[0].representedObject.position
    XCTAssertEqual(wrappedPos.x, 0.25, accuracy: 1e-9)
    XCTAssertEqual(wrappedPos.y, 0.75, accuracy: 1e-9)
    XCTAssertEqual(wrappedPos.z, 0.50, accuracy: 1e-9)
  }
  
  func testMoleculeBondsAndMechanics()
  {
    let water: Molecule = makeWaterMolecule()
    XCTAssertEqual(water.renderAtoms.count, 3)
    XCTAssertEqual(water.bondSetController.bonds.count, 2)
    XCTAssertEqual(water.renderInternalBonds.count, 2)
    XCTAssertTrue(water.renderExternalBonds.isEmpty)
    
    let copies: [SKAtomCopy] = water.atomTreeController.flattenedLeafNodes().flatMap{$0.representedObject.copies}
    let com: SIMD3<Double> = water.centerOfMassOfSelection(atoms: copies)
    XCTAssertEqual(com.x, 0.0, accuracy: 1e-6)
    XCTAssertGreaterThan(com.y, 0.0)
    XCTAssertLessThan(com.y, 0.2)
  }
  
  // MARK: - 3. PrimitiveRenderBuilder
  
  func testPrimitiveRenderBuilderPeriodicAndNonPeriodic()
  {
    let ellipsoid: EllipsoidPrimitive = EllipsoidPrimitive(name: "Ell")
    XCTAssertEqual(ellipsoid.renderEllipsoidObjects.count, 1)
    XCTAssertEqual(ellipsoid.primitiveShape, .ellipsoid)
    XCTAssertFalse(ellipsoid.isPeriodicPrimitive)
    XCTAssertGreaterThan(ellipsoid.boundingBox.widths.x, 0.0)
    
    let crystalCyl: CrystalCylinderPrimitive = CrystalCylinderPrimitive(name: "CryCyl")
    crystalCyl.cell = SKCell(a: 10.0, b: 10.0, c: 10.0, alpha: Double.pi / 2.0, beta: Double.pi / 2.0, gamma: Double.pi / 2.0)
    crystalCyl.cell.maximumReplica = SIMD3<Int32>(1, 1, 0) // 2x2x1 = 4 replicas
    XCTAssertEqual(crystalCyl.renderCrystalCylinderObjects.count, 4)
    XCTAssertEqual(crystalCyl.primitiveShape, .cylinder)
    XCTAssertTrue(crystalCyl.isPeriodicPrimitive)
    XCTAssertEqual(crystalCyl.renderUnitCellSpheres.count, 3 * 3 * 2)
  }
  
  // MARK: - 4. Default "iRC2" Composed Archive Round-Trip (All 7 Atomic + 6 Primitives)
  
  func testDefaultComposedArchiveRoundTripAllAtomicTypes() throws
  {
    let crystal: Crystal = makeCubicCrystal(hallNumber: 523)
    let mc: MolecularCrystal = makeMolecularCrystal(hallNumber: 523)
    let mol: Molecule = makeWaterMolecule()
    
    let protein: Protein = Protein(name: "MyProtein")
    protein.drawRibbon = false
    protein.ribbonColorSet = .pymol
    protein.ribbonEdgeCueing = .contoursAndHalos
    protein.ribbonRepresentationStyle = .illustrative
    
    let proteinCrystal: ProteinCrystal = ProteinCrystal(name: "MyProteinCrystal")
    proteinCrystal.spaceGroup = SKSpacegroup(HallNumber: 19)
    proteinCrystal.ribbonColorSet = .chimera
    proteinCrystal.ribbonSecondaryStructureMethod = .dssp
    
    let dna: DNA = DNA(name: "MyDNA")
    dna.nucleicAcidBackboneStyle = .tube
    dna.ribbonEdgeCueing = .contours
    dna.drawRibbon = false
    
    let dnaCrystal: DNACrystal = DNACrystal(name: "MyDNACrystal")
    dnaCrystal.spaceGroup = SKSpacegroup(HallNumber: 4)
    dnaCrystal.nucleicAcidBackboneStyle = .dumbbell
    dnaCrystal.nucleicAcidRingMode = .off
    
    let samples: [iRASPAObject] = [
      iRASPAObject(crystal: crystal),
      iRASPAObject(molecularCrystal: mc),
      iRASPAObject(molecule: mol),
      iRASPAObject(protein: protein),
      iRASPAObject(proteinCrystal: proteinCrystal),
      iRASPAObject(dna: dna),
      iRASPAObject(dnaCrystal: dnaCrystal)
    ]
    
    for original in samples
    {
      let encoder: BinaryEncoder = BinaryEncoder()
      encoder.encode(original)
      
      // Verify default encoding starts with the "iRC2" composed envelope marker
      let peek: Int = try BinaryDecoder(data: encoder.data).decode(Int.self)
      XCTAssertEqual(peek, ComposedStructureArchive.envelopeMarker)
      
      let decoded: iRASPAObject = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, original.type)
      XCTAssertEqual(decoded.object.displayName, original.object.displayName)
      
      switch decoded.object
      {
      case let c as Crystal:
        XCTAssertEqual(c.spaceGroupHallNumber, 523)
        XCTAssertEqual(c.periodicDomain?.coordinateRepresentation, .fractional)
        XCTAssertEqual(c.renderAtoms.count, 4)
      case let m as MolecularCrystal:
        XCTAssertEqual(m.spaceGroupHallNumber, 523)
        XCTAssertEqual(m.periodicDomain?.coordinateRepresentation, .cartesian)
        XCTAssertEqual(m.renderAtoms.count, 4)
      case let m as Molecule:
        XCTAssertNil(m.periodicDomain)
        XCTAssertEqual(m.renderAtoms.count, 3)
      case let p as Protein:
        XCTAssertNil(p.periodicDomain)
        XCTAssertEqual(p.drawRibbon, false)
        XCTAssertEqual(p.ribbonColorSet, .pymol)
        XCTAssertEqual(p.ribbonEdgeCueing, .contoursAndHalos)
        XCTAssertEqual(p.ribbonRepresentationStyle, .illustrative)
      case let pc as ProteinCrystal:
        XCTAssertEqual(pc.spaceGroupHallNumber, 19)
        XCTAssertEqual(pc.ribbonColorSet, .chimera)
        XCTAssertEqual(pc.ribbonSecondaryStructureMethod, .dssp)
      case let d as DNA:
        XCTAssertNil(d.periodicDomain)
        XCTAssertEqual(d.nucleicAcidBackboneStyle, .tube)
        XCTAssertEqual(d.ribbonEdgeCueing, .contours)
        XCTAssertEqual(d.drawRibbon, false)
      case let dc as DNACrystal:
        XCTAssertEqual(dc.spaceGroupHallNumber, 4)
        XCTAssertEqual(dc.nucleicAcidBackboneStyle, .dumbbell)
        XCTAssertEqual(dc.nucleicAcidRingMode, .off)
      default:
        XCTFail("Unexpected decoded type: \(type(of: decoded.object))")
      }
    }
  }
  
  func testDefaultComposedArchiveRoundTripAllPrimitives() throws
  {
    let primitives: [iRASPAObject] = [
      iRASPAObject(ellipsoidPrimitive: EllipsoidPrimitive(name: "E")),
      iRASPAObject(cylinderPrimitive: CylinderPrimitive(name: "C")),
      iRASPAObject(polygonalPrismPrimitive: PolygonalPrismPrimitive(name: "P")),
      iRASPAObject(crystalEllipsoidPrimitive: CrystalEllipsoidPrimitive(name: "CE")),
      iRASPAObject(crystalCylinderPrimitive: CrystalCylinderPrimitive(name: "CC")),
      iRASPAObject(crystalPolygonalPrismPrimitive: CrystalPolygonalPrismPrimitive(name: "CP"))
    ]
    
    for original in primitives
    {
      (original.object as? Primitive)?.primitiveOpacity = 0.42
      (original.object as? Primitive)?.primitiveNumberOfSides = 8
      
      let encoder: BinaryEncoder = BinaryEncoder()
      encoder.encode(original)
      
      let peek: Int = try BinaryDecoder(data: encoder.data).decode(Int.self)
      XCTAssertEqual(peek, ComposedStructureArchive.envelopeMarker)
      
      let decoded: iRASPAObject = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, original.type)
      let decodedPrim: Primitive? = decoded.object as? Primitive
      XCTAssertNotNil(decodedPrim)
      XCTAssertEqual(decodedPrim?.displayName, original.object.displayName)
      XCTAssertEqual(decodedPrim?.primitiveOpacity ?? 0.0, 0.42, accuracy: 1e-9)
      XCTAssertEqual(decodedPrim?.primitiveNumberOfSides, 8)
    }
  }
  
  // MARK: - 5. Removable Legacy .irspdoc Decoder Adapter Tests (Synthesized Pre-"iRC2" Blobs)
  
  func testLegacyDecoderAdapterReadsPreIRC2Blobs() throws
  {
    // Legacy Crystal v2 blob: kind(.crystal) + version(2) + hall(523) + magic(0x6f6b6183) + Structure
    do
    {
      let base: Structure = makeCubicCrystal(hallNumber: 523)
      let enc: BinaryEncoder = BinaryEncoder()
      enc.encode(SKStructure.Kind.crystal.rawValue)
      enc.encode(Int(2))
      enc.encode(Int(523))
      enc.encode(Int(0x6f6b6183))
      enc.encode(base)
      
      let decoded: iRASPAObject = try BinaryDecoder(data: enc.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, .crystal)
      let crystal: Crystal? = decoded.object as? Crystal
      XCTAssertEqual(crystal?.spaceGroupHallNumber, 523)
      XCTAssertEqual(crystal?.renderAtoms.count, 4)
    }
    
    // Legacy Molecule v2 blob: kind(.molecule) + version(2) + magic(0x6f6b6186) + Structure
    do
    {
      let base: Structure = makeWaterMolecule()
      let enc: BinaryEncoder = BinaryEncoder()
      enc.encode(SKStructure.Kind.molecule.rawValue)
      enc.encode(Int(2))
      enc.encode(Int(0x6f6b6186))
      enc.encode(base)
      
      let decoded: iRASPAObject = try BinaryDecoder(data: enc.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, .molecule)
      let mol: Molecule? = decoded.object as? Molecule
      XCTAssertNil(mol?.periodicDomain)
      XCTAssertEqual(mol?.renderAtoms.count, 3)
    }
    
    // Legacy Primitive v1 blob: kind(.ellipsoidPrimitive) + version(1) + embedded Structure
    do
    {
      let legacyStruct: Structure = Structure(name: "LegacyV1Ellipsoid")
      legacyStruct.isVisible = false
      legacyStruct.drawUnitCell = true
      legacyStruct.origin = SIMD3<Double>(1.5, 2.5, 3.5)
      
      let enc: BinaryEncoder = BinaryEncoder()
      enc.encode(SKStructure.Kind.ellipsoidPrimitive.rawValue)
      enc.encode(Int(1))
      enc.encode(legacyStruct)
      
      let decoded: iRASPAObject = try BinaryDecoder(data: enc.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, .ellipsoidPrimitive)
      let migrated: EllipsoidPrimitive? = decoded.object as? EllipsoidPrimitive
      XCTAssertEqual(migrated?.displayName, "LegacyV1Ellipsoid")
      XCTAssertEqual(migrated?.isVisible, false)
      XCTAssertEqual(migrated?.drawUnitCell, true)
      XCTAssertEqual(migrated?.origin.x ?? 0.0, 1.5, accuracy: 1e-9)
      XCTAssertEqual(migrated?.primitiveShape, .ellipsoid)
      XCTAssertEqual(migrated?.isPeriodicPrimitive, false)
    }
    
    // Legacy Primitive v2 blob: kind(.crystalCylinderPrimitive) + version(2) + magic(0x6f6b6190) + Primitive
    do
    {
      let prim: CrystalCylinderPrimitive = CrystalCylinderPrimitive(name: "LegacyV2CryCyl")
      prim.primitiveOpacity = 0.55
      let enc: BinaryEncoder = BinaryEncoder()
      enc.encode(SKStructure.Kind.crystalCylinderPrimitive.rawValue)
      enc.encode(Int(2))
      enc.encode(Int(0x6f6b6190))
      enc.encode(prim)
      
      let decoded: iRASPAObject = try BinaryDecoder(data: enc.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, .crystalCylinderPrimitive)
      let cyl: CrystalCylinderPrimitive? = decoded.object as? CrystalCylinderPrimitive
      XCTAssertEqual(cyl?.displayName, "LegacyV2CryCyl")
      XCTAssertEqual(cyl?.primitiveOpacity ?? 0.0, 0.55, accuracy: 1e-9)
      XCTAssertEqual(cyl?.primitiveShape, .cylinder)
      XCTAssertEqual(cyl?.isPeriodicPrimitive, true)
    }
  }
  
  // MARK: - 6. Real Bundled Legacy Gallery.irspdoc Decoding
  
  func testDecodeRealBundledGalleryIrspdoc() throws
  {
    let galleryURL: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent("iRASPA/StructureDatabases/Gallery.irspdoc")
    guard FileManager.default.fileExists(atPath: galleryURL.path) else
    {
      XCTFail("Expected bundled Gallery.irspdoc at \(galleryURL.path)")
      return
    }
    
    let data: Data = try Data(contentsOf: galleryURL)
    guard let archive: Archive = Archive(data: data, accessMode: .read, preferredEncoding: .utf8),
          let projectEntry: Entry = archive["nl.darkwing.iRASPA_projectData"] else
    {
      XCTFail("Failed to open Gallery.irspdoc zip archive")
      return
    }
    
    var indexData: Data = Data(capacity: Int(projectEntry.uncompressedSize))
    _ = try archive.extract(projectEntry, consumer: { indexData.append($0) })
    let documentData: DocumentData = try BinaryDecoder(data: [UInt8](indexData)).decode(DocumentData.self)
    
    let entryMap: [String: Entry] = Dictionary(uniqueKeysWithValues: archive.map { ($0.path, $0) })
    var decodedProjectCount: Int = 0
    var decodedStructureCount: Int = 0
    var decodedTypes: Set<Object.ObjectType> = []
    
    for node in documentData.projectLocalRootNode.flattenedNodes()
    {
      if decodedProjectCount >= 10 { break }
      let key: String = "nl.darkwing.iRASPA_Project_" + node.representedObject.fileNameUUID
      guard let entry: Entry = entryMap[key], entry.uncompressedSize < 2_000_000 else { continue }
      var payload: Data = Data(capacity: Int(entry.uncompressedSize))
      _ = try archive.extract(entry, consumer: { payload.append($0) })
      node.representedObject.data = payload
      node.unwrapLazyLocalPresentedObjectIfNeeded()
      decodedProjectCount += 1
      
      if let projectStructure: ProjectStructureNode = node.representedObject.project as? ProjectStructureNode
      {
        for scene in projectStructure.sceneList.scenes
        {
          for movie in scene.movies
          {
            for frame in movie.frames
            {
              decodedStructureCount += 1
              decodedTypes.insert(frame.object.materialType)
              if let structure: Structure = frame.object as? Structure
              {
                // Exercise unified composed render builder on real legacy gallery structures
                _ = structure.renderAtoms
                _ = structure.renderInternalBonds
                _ = structure.boundingBox
              }
            }
          }
        }
      }
    }
    
    XCTAssertGreaterThan(decodedStructureCount, 0, "Gallery.irspdoc should decode legacy structures")
    XCTAssertFalse(decodedTypes.isEmpty)
  }
  
  // MARK: - 7. VolumetricData Composition, Grid Math, "iRC2" Round-Trip & Legacy Decoding
  
  func testVolumetricGridComponentRawIngestionAndGradients()
  {
    let dims: SIMD3<Int32> = SIMD3<Int32>(2, 2, 2)
    let spacing: SIMD3<Double> = SIMD3<Double>(1.0, 1.0, 1.0)
    let cell: SKCell = SKCell(a: 10.0, b: 10.0, c: 10.0, alpha: 90.0 * .pi / 180.0, beta: 90.0 * .pi / 180.0, gamma: 90.0 * .pi / 180.0)
    
    // UInt8 ingestion -> normalized [0, 1]
    let bytes: [UInt8] = [0, 51, 102, 153, 204, 255, 128, 64]
    let rawUint8: Data = Data(bytes)
    let raspa: RASPAVolumetricData = RASPAVolumetricData(name: "TestRASPA", dimensions: dims, spacing: spacing, cell: cell, data: rawUint8, dataType: .Uint8)
    XCTAssertEqual(raspa.materialType, .RASPAVolumetricData)
    XCTAssertEqual(raspa.encompassingPowerOfTwoCubicGridSize, 1) // 2^1 = 2
    XCTAssertEqual(raspa.range.0, 0.0, accuracy: 1e-6)
    XCTAssertEqual(raspa.range.1, 1.0, accuracy: 1e-6)
    XCTAssertEqual(raspa.gridData.count, 8)
    XCTAssertEqual(raspa.gridValueAndGradientData.count, 8)
    XCTAssertEqual(raspa.renderUnitCellSpheres.count, 8)
    XCTAssertEqual(raspa.renderUnitCellCylinders.count, 12)
    
    // Double ingestion on VTKVolumetricData
    let doubles: [Double] = [0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0]
    let rawDouble: Data = doubles.withUnsafeBufferPointer { Data(buffer: $0) }
    let vtk: VTKVolumetricData = VTKVolumetricData(name: "TestVTK", dimensions: dims, spacing: spacing, cell: cell, data: rawDouble, dataType: .Double)
    XCTAssertEqual(vtk.materialType, .VTKVolumetricData)
    XCTAssertEqual(vtk.range.0, 0.0, accuracy: 1e-6)
    XCTAssertEqual(vtk.range.1, 7.0, accuracy: 1e-6)
    XCTAssertEqual(vtk.average, 3.5, accuracy: 1e-6)
    XCTAssertEqual(vtk.gridData[7], 7.0, accuracy: 1e-5)
    XCTAssertEqual(vtk.gridValueAndGradientData[7].x, 1.0, accuracy: 1e-5)
  }
  
  func testVolumetricStructuresComposedAtomsAndGrid()
  {
    let dims: SIMD3<Int32> = SIMD3<Int32>(2, 2, 2)
    let spacing: SIMD3<Double> = SIMD3<Double>(0.5, 0.5, 0.5)
    let cell: SKCell = SKCell(a: 10.0, b: 10.0, c: 10.0, alpha: 90.0 * .pi / 180.0, beta: 90.0 * .pi / 180.0, gamma: 90.0 * .pi / 180.0)
    let floats: [Float] = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]
    let floatData: Data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
    
    let vasp: VASPVolumetricData = VASPVolumetricData(name: "CHGCAR", dimensions: dims, spacing: spacing, cell: cell, data: floatData, range: (1.0, 8.0), average: 4.5, variance: 6.0, VASPType: .ELFCAR)
    vasp.drawUnitCell = true
    let atom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "Si1", elementId: 14, uniqueForceFieldName: "Si", position: SIMD3<Double>(0.25, 0.25, 0.25), charge: 0.0, color: .yellow, drawRadius: 1.1, bondDistanceCriteria: 1.2, occupancy: 1.0)
    let copy: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: atom, position: atom.position)
    copy.type = .copy
    atom.copies = [copy]
    vasp.atomTreeController.insertNode(SKAtomTreeNode(representedObject: atom), inItem: nil, atIndex: 0)
    
    XCTAssertTrue(vasp.isFractional)
    XCTAssertTrue(vasp.clipBondsAtUnitCell)
    XCTAssertEqual(vasp.VASPType, .ELFCAR)
    XCTAssertEqual(vasp.renderAtoms.count, 1)
    XCTAssertEqual(vasp.renderAtoms[0].position.x, 2.5, accuracy: 1e-4)
    XCTAssertEqual(vasp.renderUnitCellSpheres.count, 8)
    XCTAssertEqual(vasp.renderUnitCellCylinders.count, 12)
    XCTAssertEqual(vasp.gridData.count, 8)
    XCTAssertEqual(vasp.gridData[0], 1.0, accuracy: 1e-5)
    
    let cube: GaussianCubeVolumetricData = GaussianCubeVolumetricData(name: "Cube", dimensions: dims, spacing: spacing, cell: cell, data: floatData, range: (1.0, 8.0), average: 4.5, variance: 6.0)
    cube.drawUnitCell = false
    let cAtom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "C1", elementId: 6, uniqueForceFieldName: "C", position: SIMD3<Double>(0.5, 0.5, 0.5), charge: 0.0, color: .gray, drawRadius: 1.0, bondDistanceCriteria: 1.0, occupancy: 1.0)
    let cCopy: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: cAtom, position: cAtom.position)
    cCopy.type = .copy
    cAtom.copies = [cCopy]
    cube.atomTreeController.insertNode(SKAtomTreeNode(representedObject: cAtom), inItem: nil, atIndex: 0)
    
    // With drawUnitCell == false, GaussianCube boundingBox tightly wraps atom +/- radius
    let atomBB: SKBoundingBox = cube.boundingBox
    XCTAssertEqual(atomBB.minimum.x, 4.0, accuracy: 1e-5)
    XCTAssertEqual(atomBB.maximum.x, 6.0, accuracy: 1e-5)
    cube.drawUnitCell = true
    let cellBB: SKBoundingBox = cube.boundingBox
    XCTAssertEqual(cellBB.minimum.x, 0.0, accuracy: 1e-5)
    XCTAssertEqual(cellBB.maximum.x, 10.0, accuracy: 1e-5)
  }
  
  func testDefaultComposedArchiveRoundTripAllVolumetrics() throws
  {
    let dims: SIMD3<Int32> = SIMD3<Int32>(2, 2, 2)
    let spacing: SIMD3<Double> = SIMD3<Double>(1.0, 1.0, 1.0)
    let cell: SKCell = SKCell(a: 8.0, b: 8.0, c: 8.0, alpha: 90.0 * .pi / 180.0, beta: 90.0 * .pi / 180.0, gamma: 90.0 * .pi / 180.0)
    let floats: [Float] = [0.5, 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5]
    let floatData: Data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
    
    let raspa: RASPAVolumetricData = RASPAVolumetricData(name: "RASPA_RT", dimensions: dims, spacing: spacing, cell: cell, data: floatData, dataType: .Float)
    let vtk: VTKVolumetricData = VTKVolumetricData(name: "VTK_RT", dimensions: dims, spacing: spacing, cell: cell, data: floatData, dataType: .Float)
    let vasp: VASPVolumetricData = VASPVolumetricData(name: "VASP_RT", dimensions: dims, spacing: spacing, cell: cell, data: floatData, range: (0.5, 7.5), average: 4.0, variance: 6.0, VASPType: .LOCPOT)
    let cube: GaussianCubeVolumetricData = GaussianCubeVolumetricData(name: "CUBE_RT", dimensions: dims, spacing: spacing, cell: cell, data: floatData, range: (0.5, 7.5), average: 4.0, variance: 6.0)
    
    let originals: [iRASPAObject] = [
      iRASPAObject(RASPADensityVolume: raspa),
      iRASPAObject(VTKDensityVolume: vtk),
      iRASPAObject(VASPDensityVolume: vasp),
      iRASPAObject(GaussianCubeVolume: cube)
    ]
    
    for original in originals
    {
      let encoder: BinaryEncoder = BinaryEncoder()
      encoder.encode(original)
      
      let peek: Int = try BinaryDecoder(data: encoder.data).decode(Int.self)
      XCTAssertEqual(peek, ComposedStructureArchive.envelopeMarker, "Volumetric \(original.type) must encode with iRC2 marker")
      
      let decoded: iRASPAObject = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, original.type)
      XCTAssertEqual(decoded.object.displayName, original.object.displayName)
      
      switch decoded.object
      {
      case let r as RASPAVolumetricData:
        XCTAssertEqual(r.dimensions, dims)
        XCTAssertEqual(r.gridData[7], 7.5, accuracy: 1e-5)
      case let v as VTKVolumetricData:
        XCTAssertEqual(v.dimensions, dims)
        XCTAssertEqual(v.gridData[0], 0.5, accuracy: 1e-5)
      case let va as VASPVolumetricData:
        XCTAssertEqual(va.dimensions, dims)
        XCTAssertEqual(va.VASPType, .LOCPOT)
        XCTAssertTrue(va.isFractional)
        XCTAssertEqual(va.gridData[3], 3.5, accuracy: 1e-5)
      case let g as GaussianCubeVolumetricData:
        XCTAssertEqual(g.dimensions, dims)
        XCTAssertTrue(g.isFractional)
        XCTAssertEqual(g.gridData[4], 4.5, accuracy: 1e-5)
      default:
        XCTFail("Unexpected volumetric decoded type: \(type(of: decoded.object))")
      }
    }
  }
  
  func testLegacyDecoderAdapterReadsPreIRC2VolumetricBlobs() throws
  {
    let dims: SIMD3<Int32> = SIMD3<Int32>(2, 2, 2)
    let spacing: SIMD3<Double> = SIMD3<Double>(1.0, 1.0, 1.0)
    let cell: SKCell = SKCell(a: 6.0, b: 6.0, c: 6.0, alpha: 90.0 * .pi / 180.0, beta: 90.0 * .pi / 180.0, gamma: 90.0 * .pi / 180.0)
    let floats: [Float] = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]
    let floatData: Data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
    
    // Legacy RASPA v1 blob: kind + version(1) + magic(0x6f6b6196) + VolumetricData
    do
    {
      let base: VolumetricData = VolumetricData(name: "LegacyRASPA", dimensions: dims, spacing: spacing, cell: cell, data: floatData, dataType: .Float)
      let enc: BinaryEncoder = BinaryEncoder()
      enc.encode(SKStructure.Kind.RASPADensityVolume.rawValue)
      enc.encode(Int(1))
      enc.encode(Int(0x6f6b6196))
      enc.encode(base)
      
      let decoded: iRASPAObject = try BinaryDecoder(data: enc.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, .RASPADensityVolume)
      let raspa: RASPAVolumetricData? = decoded.object as? RASPAVolumetricData
      XCTAssertEqual(raspa?.displayName, "LegacyRASPA")
      XCTAssertEqual(raspa?.dimensions, dims)
      XCTAssertEqual(raspa?.gridData[7] ?? 0.0, 8.0, accuracy: 1e-5)
    }
    
    // Legacy VTK v1 blob: kind + version(1) + magic(0x6f6b6197) + VolumetricData
    do
    {
      let base: VolumetricData = VolumetricData(name: "LegacyVTK", dimensions: dims, spacing: spacing, cell: cell, data: floatData, dataType: .Float)
      let enc: BinaryEncoder = BinaryEncoder()
      enc.encode(SKStructure.Kind.VTKDensityVolume.rawValue)
      enc.encode(Int(1))
      enc.encode(Int(0x6f6b6197))
      enc.encode(base)
      
      let decoded: iRASPAObject = try BinaryDecoder(data: enc.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, .VTKDensityVolume)
      let vtk: VTKVolumetricData? = decoded.object as? VTKVolumetricData
      XCTAssertEqual(vtk?.displayName, "LegacyVTK")
      XCTAssertEqual(vtk?.dimensions, dims)
    }
    
    // Legacy VASP v1 blob: kind + version(1) + grid fields + magic(0x6f6b6198) + Structure
    do
    {
      let base: Structure = Structure(name: "LegacyVASP")
      base.cell = cell
      base.encompassingPowerOfTwoCubicGridSize = 1
      let enc: BinaryEncoder = BinaryEncoder()
      enc.encode(SKStructure.Kind.VASPDensityVolume.rawValue)
      enc.encode(Int(1))
      enc.encode(dims)
      enc.encode(spacing)
      enc.encode(Double(1.0))
      enc.encode(Double(8.0))
      enc.encode(floatData)
      enc.encode(Double(4.5))
      enc.encode(Double(6.0))
      enc.encode(Int(0x6f6b6198))
      enc.encode(base)
      
      let decoded: iRASPAObject = try BinaryDecoder(data: enc.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, .VASPDensityVolume)
      let vasp: VASPVolumetricData? = decoded.object as? VASPVolumetricData
      XCTAssertEqual(vasp?.displayName, "LegacyVASP")
      XCTAssertEqual(vasp?.dimensions, dims)
      XCTAssertTrue(vasp?.isFractional ?? false)
      XCTAssertEqual(vasp?.gridData[0] ?? 0.0, 1.0, accuracy: 1e-5)
    }
    
    // Legacy GaussianCube v1 blob: kind + version(1) + grid fields + magic(0x6f6b6199) + Structure
    do
    {
      let base: Structure = Structure(name: "LegacyCube")
      base.cell = cell
      base.encompassingPowerOfTwoCubicGridSize = 1
      let enc: BinaryEncoder = BinaryEncoder()
      enc.encode(SKStructure.Kind.GaussianCubeVolume.rawValue)
      enc.encode(Int(1))
      enc.encode(dims)
      enc.encode(spacing)
      enc.encode(Double(1.0))
      enc.encode(Double(8.0))
      enc.encode(floatData)
      enc.encode(Double(4.5))
      enc.encode(Double(6.0))
      enc.encode(Int(0x6f6b6199))
      enc.encode(base)
      
      let decoded: iRASPAObject = try BinaryDecoder(data: enc.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, .GaussianCubeVolume)
      let cube: GaussianCubeVolumetricData? = decoded.object as? GaussianCubeVolumetricData
      XCTAssertEqual(cube?.displayName, "LegacyCube")
      XCTAssertEqual(cube?.dimensions, dims)
      XCTAssertTrue(cube?.isFractional ?? false)
      XCTAssertEqual(cube?.gridData[7] ?? 0.0, 8.0, accuracy: 1e-5)
    }
  }
}
