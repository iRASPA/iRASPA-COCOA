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
  
  private func makeCubicCrystal(hallNumber: Int = 523) -> Structure
  {
    let crystal: Structure = Structure.crystal(name: "TestFCC", spaceGroupHallNumber: hallNumber)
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
  
  private func makeMolecularCrystal(hallNumber: Int = 523) -> Structure
  {
    let mc: Structure = Structure.molecularCrystal(name: "TestMolCrystal", spaceGroupHallNumber: hallNumber)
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
  
  private func makeWaterMolecule() -> Structure
  {
    let mol: Structure = Structure.molecule(name: "Water")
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
  
  // MARK: - 1. Protocol Capability Gating & Dynamic In-Place Composition
  
  func testCapabilityViewsDrivenByLiveComponents()
  {
    let crystal: Object = Structure.crystal(name: "C")
    let molCrystal: Object = Structure.molecularCrystal(name: "MC")
    let molecule: Object = Structure.molecule(name: "M")
    let protein: Object = Structure.protein(name: "P")
    let proteinCrystal: Object = Structure.proteinCrystal(name: "PC")
    let dna: Object = Structure.dna(name: "D")
    let dnaCrystal: Object = Structure.dnaCrystal(name: "DC")
    
    // Periodic crystals expose SpaceGroupEditor + UnitCellEditor + VolumetricDataEditor + RKRenderVolumetricDataSource
    for obj in [crystal, molCrystal, proteinCrystal, dnaCrystal]
    {
      XCTAssertNotNil(obj.spaceGroupEditor)
      XCTAssertNotNil(obj.unitCellEditor)
      XCTAssertNotNil(obj.volumetricDataEditor)
      XCTAssertNotNil(obj.volumetricDataViewer)
      XCTAssertNotNil(obj.rkVolumetricDataSource)
      XCTAssertNotNil((obj as? Structure)?.periodicDomain)
    }
    
    // Non-periodic structures do NOT expose SpaceGroupEditor, UnitCellEditor, VolumetricData, or PeriodicDomain
    for obj in [molecule, protein, dna]
    {
      XCTAssertNil(obj.spaceGroupEditor)
      XCTAssertNil(obj.unitCellEditor)
      XCTAssertNil(obj.volumetricDataViewer)
      XCTAssertNil(obj.rkVolumetricDataSource)
      XCTAssertNil((obj as? Structure)?.periodicDomain)
    }
    
    // Ribbon capability views
    XCTAssertNotNil(protein.proteinRibbonEditor)
    XCTAssertNotNil(protein.rkRibbonSource)
    XCTAssertNil(protein.dnaRibbonEditor)
    
    XCTAssertNotNil(proteinCrystal.proteinRibbonEditor)
    XCTAssertNotNil(proteinCrystal.rkRibbonSource)
    XCTAssertNil(crystal.proteinRibbonEditor)
    XCTAssertNil(crystal.rkRibbonSource)
    
    XCTAssertNotNil(dna.dnaRibbonEditor)
    XCTAssertNotNil(dna.rkRibbonSource)
    XCTAssertNil(dna.proteinRibbonEditor)
    
    XCTAssertNotNil(dnaCrystal.dnaRibbonEditor)
    XCTAssertNotNil(dnaCrystal.rkRibbonSource)
    XCTAssertNil(molecule.dnaRibbonEditor)
    
    // Primitive capability views gate strictly on (primitiveShape, isPeriodicPrimitive)
    let ellipsoid: Primitive = Primitive(name: "E", shape: .ellipsoid, isPeriodic: false)
    XCTAssertEqual(ellipsoid.rkPrimitiveObjectsSource?.rkPrimitiveShape, .ellipsoid)
    XCTAssertNil(ellipsoid.unitCellEditor)
    XCTAssertNil(ellipsoid.rkUnitCellSource)
    
    let cryCyl: Primitive = Primitive(name: "CC", shape: .cylinder, isPeriodic: true)
    XCTAssertEqual(cryCyl.rkPrimitiveObjectsSource?.rkPrimitiveShape, .cylinder)
    XCTAssertNotNil(cryCyl.unitCellEditor)
    XCTAssertNotNil(cryCyl.rkUnitCellSource)
    
    // Compiler-enforced separation: Structure and Primitive themselves do NOT statically conform to editor protocols
    XCTAssertFalse(crystal is SpaceGroupEditor)
    XCTAssertFalse(crystal is UnitCellEditor)
    XCTAssertFalse(crystal is VolumetricDataEditor)
    XCTAssertFalse(protein is ProteinRibbonStructureEditor)
    XCTAssertFalse(dna is DNARibbonStructureEditor)
    XCTAssertFalse(ellipsoid is UnitCellEditor)
    XCTAssertFalse(cryCyl is UnitCellEditor)
    
    // Capability views return the underlying components themselves (not the owning Structure)
    XCTAssertTrue(crystal.spaceGroupEditor === (crystal as? Structure)?.periodicDomain)
    XCTAssertTrue(crystal.unitCellEditor === (crystal as? Structure)?.periodicDomain)
    XCTAssertTrue(crystal.volumetricDataEditor === (crystal as? Structure)?.energyGrid)
    XCTAssertTrue(protein.proteinRibbonEditor === (protein as? Structure)?.proteinRibbon)
    XCTAssertTrue(dna.dnaRibbonEditor === (dna as? Structure)?.dnaRibbon)
    
    // Dynamic in-place composition: attaching PeriodicDomain to a Molecule promotes it to a Crystal live
    let dynamic: Structure = Structure.molecule(name: "Dynamic")
    XCTAssertEqual(dynamic.materialType, .molecule)
    XCTAssertNil(dynamic.spaceGroupEditor)
    dynamic.periodicDomain = PeriodicDomain(spaceGroup: SKSpacegroup(HallNumber: 523))
    XCTAssertEqual(dynamic.materialType, .crystal)
    XCTAssertNotNil(dynamic.spaceGroupEditor)
    XCTAssertNotNil(dynamic.rkVolumetricDataSource)
  }
  
  // MARK: - 2. PeriodicDomain Symmetry & Transformations
  
  func testFractionalAndCartesianSymmetryExpansionMatch()
  {
    let crystal: Structure = makeCubicCrystal(hallNumber: 523) // Fm-3m (FCC: 4 images of origin)
    let mc: Structure = makeMolecularCrystal(hallNumber: 523)
    
    let crystalCopies: [SKAtomCopy] = crystal.atomTreeController.flattenedLeafNodes().flatMap{$0.representedObject.copies}.filter{$0.type == .copy}
    let mcCopies: [SKAtomCopy] = mc.atomTreeController.flattenedLeafNodes().flatMap{$0.representedObject.copies}.filter{$0.type == .copy}
    
    XCTAssertEqual(crystalCopies.count, 4)
    XCTAssertEqual(mcCopies.count, 4)
    XCTAssertTrue(crystal.isFractional)
    XCTAssertFalse(mc.isFractional)
    XCTAssertTrue(crystal.canRemoveSymmetry)
    XCTAssertTrue(mc.canRemoveSymmetry)
    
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
    let crystal: Structure = makeCubicCrystal(hallNumber: 523)
    guard let spaceGroupEditor: SpaceGroupEditor = crystal.spaceGroupEditor else
    {
      XCTFail("Expected SpaceGroupEditor on crystal")
      return
    }
    let removed = spaceGroupEditor.removedSymmetry
    XCTAssertEqual(removed.spaceGroup.spaceGroupSetting.number, 1)
    XCTAssertEqual(removed.atoms.flattenedLeafNodes().count, 4)
    
    crystal.cell.maximumReplica = SIMD3<Int32>(1, 0, 0)
    let superResult = spaceGroupEditor.superCell
    XCTAssertEqual(superResult.atoms.flattenedLeafNodes().count, 8)
    XCTAssertEqual(crystal.renderAtoms.count, 8)
    XCTAssertEqual(crystal.renderUnitCellSpheres.count, 3 * 2 * 2)
    XCTAssertFalse(crystal.renderUnitCellCylinders.isEmpty)
    
    crystal.cell.maximumReplica = SIMD3<Int32>(0, 0, 0)
    let leaf: SKAsymmetricAtom = crystal.atomTreeController.flattenedLeafNodes()[0].representedObject
    leaf.position = SIMD3<Double>(1.25, -0.25, 2.5)
    leaf.copies[0].position = SIMD3<Double>(1.25, -0.25, 2.5)
    let wrapped = spaceGroupEditor.wrapAtomsToCell
    let wrappedPos: SIMD3<Double> = wrapped.atoms.flattenedLeafNodes()[0].representedObject.position
    XCTAssertEqual(wrappedPos.x, 0.25, accuracy: 1e-9)
    XCTAssertEqual(wrappedPos.y, 0.75, accuracy: 1e-9)
    XCTAssertEqual(wrappedPos.z, 0.50, accuracy: 1e-9)
  }
  
  func testMoleculeBondsAndMechanics()
  {
    let water: Structure = makeWaterMolecule()
    XCTAssertEqual(water.materialType, .molecule)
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
    let ellipsoid: Primitive = Primitive(name: "Ell", shape: .ellipsoid, isPeriodic: false)
    XCTAssertEqual(ellipsoid.materialType, .ellipsoidPrimitive)
    XCTAssertEqual(ellipsoid.renderPrimitiveObjects.count, 1)
    XCTAssertEqual(ellipsoid.primitiveShape, .ellipsoid)
    XCTAssertFalse(ellipsoid.isPeriodicPrimitive)
    XCTAssertGreaterThan(ellipsoid.boundingBox.widths.x, 0.0)
    
    let crystalCyl: Primitive = Primitive(name: "CryCyl", shape: .cylinder, isPeriodic: true)
    XCTAssertEqual(crystalCyl.materialType, .crystalCylinderPrimitive)
    crystalCyl.cell = SKCell(a: 10.0, b: 10.0, c: 10.0, alpha: Double.pi / 2.0, beta: Double.pi / 2.0, gamma: Double.pi / 2.0)
    crystalCyl.cell.maximumReplica = SIMD3<Int32>(1, 1, 0) // 2x2x1 = 4 replicas
    XCTAssertEqual(crystalCyl.renderPrimitiveObjects.count, 4)
    XCTAssertEqual(crystalCyl.primitiveShape, .cylinder)
    XCTAssertTrue(crystalCyl.isPeriodicPrimitive)
    XCTAssertEqual(crystalCyl.renderUnitCellSpheres.count, 3 * 3 * 2)
  }
  
  // MARK: - 4. Default "iRC2" Composed Archive Round-Trip (All Atomic + Primitives)
  
  func testDefaultComposedArchiveRoundTripAllAtomicTypes() throws
  {
    let crystal: Structure = makeCubicCrystal(hallNumber: 523)
    let mc: Structure = makeMolecularCrystal(hallNumber: 523)
    let mol: Structure = makeWaterMolecule()
    
    let protein: Structure = Structure.protein(name: "MyProtein")
    protein.proteinRibbon?.drawRibbon = false
    protein.proteinRibbon?.ribbonColorSet = .pymol
    protein.proteinRibbon?.ribbonEdgeCueing = .contoursAndHalos
    protein.proteinRibbon?.ribbonRepresentationStyle = .illustrative
    
    let proteinCrystal: Structure = Structure.proteinCrystal(name: "MyProteinCrystal", spaceGroupHallNumber: 19)
    proteinCrystal.proteinRibbon?.ribbonColorSet = .chimera
    proteinCrystal.proteinRibbon?.ribbonSecondaryStructureMethod = .dssp
    
    let dna: Structure = Structure.dna(name: "MyDNA")
    dna.dnaRibbon?.nucleicAcidBackboneStyle = .tube
    dna.dnaRibbon?.ribbonEdgeCueing = .contours
    dna.dnaRibbon?.drawRibbon = false
    
    let dnaCrystal: Structure = Structure.dnaCrystal(name: "MyDNACrystal", spaceGroupHallNumber: 4)
    dnaCrystal.dnaRibbon?.nucleicAcidBackboneStyle = .dumbbell
    dnaCrystal.dnaRibbon?.nucleicAcidRingMode = .off
    
    let samples: [iRASPAObject] = [
      iRASPAObject(structure: crystal),
      iRASPAObject(structure: mc),
      iRASPAObject(structure: mol),
      iRASPAObject(structure: protein),
      iRASPAObject(structure: proteinCrystal),
      iRASPAObject(structure: dna),
      iRASPAObject(structure: dnaCrystal)
    ]
    
    for original in samples
    {
      let encoder: BinaryEncoder = BinaryEncoder()
      encoder.encode(original)
      
      let peek: Int = try BinaryDecoder(data: encoder.data).decode(Int.self)
      XCTAssertEqual(peek, ComposedStructureArchive.envelopeMarker)
      
      let decoded: iRASPAObject = try BinaryDecoder(data: encoder.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, original.type)
      XCTAssertEqual(decoded.object.displayName, original.object.displayName)
      guard let s: Structure = decoded.object as? Structure else
      {
        XCTFail("Expected Structure for \(original.type)")
        continue
      }
      
      switch decoded.type
      {
      case .crystal:
        XCTAssertEqual(s.materialType, .crystal)
        XCTAssertEqual(s.spaceGroupHallNumber, 523)
        XCTAssertEqual(s.periodicDomain?.coordinateRepresentation, .fractional)
        XCTAssertEqual(s.renderAtoms.count, 4)
      case .molecularCrystal:
        XCTAssertEqual(s.materialType, .molecularCrystal)
        XCTAssertEqual(s.spaceGroupHallNumber, 523)
        XCTAssertEqual(s.periodicDomain?.coordinateRepresentation, .cartesian)
        XCTAssertEqual(s.renderAtoms.count, 4)
      case .molecule:
        XCTAssertEqual(s.materialType, .molecule)
        XCTAssertNil(s.periodicDomain)
        XCTAssertEqual(s.renderAtoms.count, 3)
      case .protein:
        XCTAssertEqual(s.materialType, .protein)
        XCTAssertNil(s.periodicDomain)
        XCTAssertEqual(s.proteinRibbon?.drawRibbon, false)
        XCTAssertEqual(s.proteinRibbon?.ribbonColorSet, .pymol)
        XCTAssertEqual(s.proteinRibbon?.ribbonEdgeCueing, .contoursAndHalos)
        XCTAssertEqual(s.proteinRibbon?.ribbonRepresentationStyle, .illustrative)
      case .proteinCrystal:
        XCTAssertEqual(s.materialType, .proteinCrystal)
        XCTAssertEqual(s.spaceGroupHallNumber, 19)
        XCTAssertEqual(s.proteinRibbon?.ribbonColorSet, .chimera)
        XCTAssertEqual(s.proteinRibbon?.ribbonSecondaryStructureMethod, .dssp)
      case .dna:
        XCTAssertEqual(s.materialType, .dna)
        XCTAssertNil(s.periodicDomain)
        XCTAssertEqual(s.dnaRibbon?.nucleicAcidBackboneStyle, .tube)
        XCTAssertEqual(s.dnaRibbon?.ribbonEdgeCueing, .contours)
        XCTAssertEqual(s.dnaRibbon?.drawRibbon, false)
      case .dnaCrystal:
        XCTAssertEqual(s.materialType, .dnaCrystal)
        XCTAssertEqual(s.spaceGroupHallNumber, 4)
        XCTAssertEqual(s.dnaRibbon?.nucleicAcidBackboneStyle, .dumbbell)
        XCTAssertEqual(s.dnaRibbon?.nucleicAcidRingMode, .off)
      default:
        XCTFail("Unexpected decoded type: \(decoded.type)")
      }
    }
  }
  
  func testDefaultComposedArchiveRoundTripAllPrimitives() throws
  {
    let primitives: [iRASPAObject] = [
      iRASPAObject(primitive: Primitive(name: "E", shape: .ellipsoid, isPeriodic: false)),
      iRASPAObject(primitive: Primitive(name: "C", shape: .cylinder, isPeriodic: false)),
      iRASPAObject(primitive: Primitive(name: "P", shape: .polygonalPrism, isPeriodic: false)),
      iRASPAObject(primitive: Primitive(name: "CE", shape: .ellipsoid, isPeriodic: true)),
      iRASPAObject(primitive: Primitive(name: "CC", shape: .cylinder, isPeriodic: true)),
      iRASPAObject(primitive: Primitive(name: "CP", shape: .polygonalPrism, isPeriodic: true))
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
      XCTAssertEqual(decodedPrim?.materialType, original.object.materialType)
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
      let crystal: Structure? = decoded.object as? Structure
      XCTAssertEqual(crystal?.materialType, .crystal)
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
      let mol: Structure? = decoded.object as? Structure
      XCTAssertEqual(mol?.materialType, .molecule)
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
      let migrated: Primitive? = decoded.object as? Primitive
      XCTAssertEqual(migrated?.displayName, "LegacyV1Ellipsoid")
      XCTAssertEqual(migrated?.isVisible, false)
      XCTAssertEqual(migrated?.drawUnitCell, true)
      XCTAssertEqual(migrated?.origin.x ?? 0.0, 1.5, accuracy: 1e-9)
      XCTAssertEqual(migrated?.primitiveShape, .ellipsoid)
      XCTAssertEqual(migrated?.isPeriodicPrimitive, false)
      XCTAssertEqual(migrated?.rkPrimitiveObjectsSource?.rkPrimitiveShape, .ellipsoid)
    }
    
    // Legacy Primitive v2 blob: kind(.crystalCylinderPrimitive) + version(2) + magic(0x6f6b6190) + Primitive
    do
    {
      let prim: Primitive = Primitive(name: "LegacyV2CryCyl", shape: .cylinder, isPeriodic: true)
      prim.primitiveOpacity = 0.55
      let enc: BinaryEncoder = BinaryEncoder()
      enc.encode(SKStructure.Kind.crystalCylinderPrimitive.rawValue)
      enc.encode(Int(2))
      enc.encode(Int(0x6f6b6190))
      enc.encode(prim)
      
      let decoded: iRASPAObject = try BinaryDecoder(data: enc.data).decode(iRASPAObject.self)
      XCTAssertEqual(decoded.type, .crystalCylinderPrimitive)
      let cyl: Primitive? = decoded.object as? Primitive
      XCTAssertEqual(cyl?.displayName, "LegacyV2CryCyl")
      XCTAssertEqual(cyl?.primitiveOpacity ?? 0.0, 0.55, accuracy: 1e-9)
      XCTAssertEqual(cyl?.primitiveShape, .cylinder)
      XCTAssertEqual(cyl?.isPeriodicPrimitive, true)
      XCTAssertEqual(cyl?.rkPrimitiveObjectsSource?.rkPrimitiveShape, .cylinder)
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
    
    let bytes: [UInt8] = [0, 51, 102, 153, 204, 255, 128, 64]
    let rawUint8: Data = Data(bytes)
    let raspa: VolumetricData = VolumetricData(name: "TestRASPA", dimensions: dims, spacing: spacing, cell: cell, data: rawUint8, dataType: .Uint8, sourceKind: .RASPAVolumetricData)
    XCTAssertEqual(raspa.materialType, .RASPAVolumetricData)
    XCTAssertNotNil(raspa.rkVolumetricDataSource)
    XCTAssertNotNil(raspa.unitCellEditor)
    XCTAssertEqual(raspa.encompassingPowerOfTwoCubicGridSize, 1)
    XCTAssertEqual(raspa.range.0, 0.0, accuracy: 1e-6)
    XCTAssertEqual(raspa.range.1, 1.0, accuracy: 1e-6)
    XCTAssertEqual(raspa.gridData.count, 8)
    XCTAssertEqual(raspa.gridValueAndGradientData.count, 8)
    XCTAssertEqual(raspa.renderUnitCellSpheres.count, 8)
    XCTAssertEqual(raspa.renderUnitCellCylinders.count, 12)
    
    let doubles: [Double] = [0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0]
    let rawDouble: Data = doubles.withUnsafeBufferPointer { Data(buffer: $0) }
    let vtk: VolumetricData = VolumetricData(name: "TestVTK", dimensions: dims, spacing: spacing, cell: cell, data: rawDouble, dataType: .Double, sourceKind: .VTKVolumetricData)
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
    
    let vasp: Structure = Structure.vaspVolumetric(name: "CHGCAR", dimensions: dims, spacing: spacing, cell: cell, data: floatData, range: (1.0, 8.0), average: 4.5, variance: 6.0, VASPType: .ELFCAR)
    vasp.drawUnitCell = true
    let atom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "Si1", elementId: 14, uniqueForceFieldName: "Si", position: SIMD3<Double>(0.25, 0.25, 0.25), charge: 0.0, color: .yellow, drawRadius: 1.1, bondDistanceCriteria: 1.2, occupancy: 1.0)
    let copy: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: atom, position: atom.position)
    copy.type = .copy
    atom.copies = [copy]
    vasp.atomTreeController.insertNode(SKAtomTreeNode(representedObject: atom), inItem: nil, atIndex: 0)
    
    XCTAssertEqual(vasp.materialType, .VASPVolumetricData)
    XCTAssertNil(vasp.spaceGroupEditor)
    XCTAssertNotNil(vasp.volumetricDataViewer)
    XCTAssertNil(vasp.volumetricDataEditor)
    XCTAssertNotNil(vasp.rkVolumetricDataSource)
    XCTAssertTrue(vasp.isFractional)
    XCTAssertTrue(vasp.clipBondsAtUnitCell)
    XCTAssertEqual(vasp.volumetricGrid?.vaspType, .ELFCAR)
    XCTAssertEqual(vasp.renderAtoms.count, 1)
    XCTAssertEqual(vasp.renderAtoms[0].position.x, 2.5, accuracy: 1e-4)
    XCTAssertEqual(vasp.renderUnitCellSpheres.count, 8)
    XCTAssertEqual(vasp.renderUnitCellCylinders.count, 12)
    XCTAssertEqual(vasp.rkVolumetricDataSource?.gridData.count, 8)
    XCTAssertEqual(vasp.rkVolumetricDataSource?.gridData[0] ?? 0.0, 1.0, accuracy: 1e-5)
    
    let cube: Structure = Structure.gaussianCubeVolumetric(name: "Cube", dimensions: dims, spacing: spacing, cell: cell, data: floatData, range: (1.0, 8.0), average: 4.5, variance: 6.0)
    XCTAssertEqual(cube.materialType, .GaussianCubeVolumetricData)
    XCTAssertNotNil(cube.unitCellViewer)
    XCTAssertNil(cube.unitCellEditor)
    cube.drawUnitCell = false
    let cAtom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "C1", elementId: 6, uniqueForceFieldName: "C", position: SIMD3<Double>(0.5, 0.5, 0.5), charge: 0.0, color: .gray, drawRadius: 1.0, bondDistanceCriteria: 1.0, occupancy: 1.0)
    let cCopy: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: cAtom, position: cAtom.position)
    cCopy.type = .copy
    cAtom.copies = [cCopy]
    cube.atomTreeController.insertNode(SKAtomTreeNode(representedObject: cAtom), inItem: nil, atIndex: 0)
    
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
    
    let raspa: VolumetricData = VolumetricData(name: "RASPA_RT", dimensions: dims, spacing: spacing, cell: cell, data: floatData, dataType: .Float, sourceKind: .RASPAVolumetricData)
    let vtk: VolumetricData = VolumetricData(name: "VTK_RT", dimensions: dims, spacing: spacing, cell: cell, data: floatData, dataType: .Float, sourceKind: .VTKVolumetricData)
    let vasp: Structure = Structure.vaspVolumetric(name: "VASP_RT", dimensions: dims, spacing: spacing, cell: cell, data: floatData, range: (0.5, 7.5), average: 4.0, variance: 6.0, VASPType: .LOCPOT)
    let cube: Structure = Structure.gaussianCubeVolumetric(name: "CUBE_RT", dimensions: dims, spacing: spacing, cell: cell, data: floatData, range: (0.5, 7.5), average: 4.0, variance: 6.0)
    
    let originals: [iRASPAObject] = [
      iRASPAObject(volumetricData: raspa),
      iRASPAObject(volumetricData: vtk),
      iRASPAObject(structure: vasp),
      iRASPAObject(structure: cube)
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
      XCTAssertEqual(decoded.object.materialType, original.object.materialType)
      
      switch decoded.type
      {
      case .RASPADensityVolume:
        let r: VolumetricData? = decoded.object as? VolumetricData
        XCTAssertEqual(r?.dimensions, dims)
        XCTAssertEqual(r?.gridData[7] ?? 0.0, 7.5, accuracy: 1e-5)
      case .VTKDensityVolume:
        let v: VolumetricData? = decoded.object as? VolumetricData
        XCTAssertEqual(v?.dimensions, dims)
        XCTAssertEqual(v?.gridData[0] ?? 0.0, 0.5, accuracy: 1e-5)
      case .VASPDensityVolume:
        let va: Structure? = decoded.object as? Structure
        XCTAssertEqual(va?.rkVolumetricDataSource?.dimensions, dims)
        XCTAssertEqual(va?.volumetricGrid?.vaspType, .LOCPOT)
        XCTAssertTrue(va?.isFractional ?? false)
        XCTAssertEqual(va?.rkVolumetricDataSource?.gridData[3] ?? 0.0, 3.5, accuracy: 1e-5)
      case .GaussianCubeVolume:
        let g: Structure? = decoded.object as? Structure
        XCTAssertEqual(g?.rkVolumetricDataSource?.dimensions, dims)
        XCTAssertTrue(g?.isFractional ?? false)
        XCTAssertEqual(g?.rkVolumetricDataSource?.gridData[4] ?? 0.0, 4.5, accuracy: 1e-5)
      default:
        XCTFail("Unexpected volumetric decoded type: \(decoded.type)")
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
    
    // Legacy RASPA v1 blob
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
      let raspa: VolumetricData? = decoded.object as? VolumetricData
      XCTAssertEqual(raspa?.materialType, .RASPAVolumetricData)
      XCTAssertEqual(raspa?.displayName, "LegacyRASPA")
      XCTAssertEqual(raspa?.dimensions, dims)
      XCTAssertEqual(raspa?.gridData[7] ?? 0.0, 8.0, accuracy: 1e-5)
    }
    
    // Legacy VTK v1 blob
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
      let vtk: VolumetricData? = decoded.object as? VolumetricData
      XCTAssertEqual(vtk?.materialType, .VTKVolumetricData)
      XCTAssertEqual(vtk?.displayName, "LegacyVTK")
      XCTAssertEqual(vtk?.dimensions, dims)
    }
    
    // Legacy VASP v1 blob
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
      let vasp: Structure? = decoded.object as? Structure
      XCTAssertEqual(vasp?.materialType, .VASPVolumetricData)
      XCTAssertEqual(vasp?.displayName, "LegacyVASP")
      XCTAssertEqual(vasp?.rkVolumetricDataSource?.dimensions, dims)
      XCTAssertTrue(vasp?.isFractional ?? false)
      XCTAssertEqual(vasp?.rkVolumetricDataSource?.gridData[0] ?? 0.0, 1.0, accuracy: 1e-5)
    }
    
    // Legacy GaussianCube v1 blob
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
      let cube: Structure? = decoded.object as? Structure
      XCTAssertEqual(cube?.materialType, .GaussianCubeVolumetricData)
      XCTAssertEqual(cube?.displayName, "LegacyCube")
      XCTAssertEqual(cube?.rkVolumetricDataSource?.dimensions, dims)
      XCTAssertTrue(cube?.isFractional ?? false)
      XCTAssertEqual(cube?.rkVolumetricDataSource?.gridData[7] ?? 0.0, 8.0, accuracy: 1e-5)
    }
  }
}
