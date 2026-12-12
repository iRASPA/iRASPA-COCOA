//
//  SKMaterialTypeTests.swift
//  SymmetryKitTests
//

import XCTest
import AppKit
import simd
@testable import SymmetryKit

final class SKMaterialTypeTests: XCTestCase
{
  func testDisplayNamesAndTypo()
  {
    XCTAssertEqual(SKStructure.MaterialType.allDisplayNames, [
      "Unspecified", "Molecule", "Protein", "DNA/RNA", "Molecular crystal",
      "Silica", "Aluminosilicate", "Aluminophosphate",
      "Metallophosphate", "Silicoaluminophosphate", "Zeolite", "MOF", "ZIF", "COF",
      "Carbon", "Oxide",
      "HOF", "PAF", "PIM", "Polymer", "Ionic liquid", "Clay", "Perovskite", "Alloy", "Glass"
    ])
    XCTAssertEqual(SKStructure.MaterialType.fromDisplayName("Silicialuminophosphate"), .silicoaluminophosphate)
    XCTAssertEqual(SKStructure.MaterialType.fromDisplayName("DNA/RNA"), .dnaRna)
    XCTAssertEqual(SKStructure.MaterialType.fromDisplayName("Ionic liquid"), .ionicLiquid)
    XCTAssertEqual(SKStructure.MaterialType.fromDisplayName("MOF"), .mof)
    XCTAssertNil(SKStructure.MaterialType.fromDisplayName("Unknown"))
  }
  
  func testAluminosilicateForceFieldMaterialTypes()
  {
    XCTAssertTrue(SKStructure.MaterialType.zeolite.usesAluminosilicateForceField)
    XCTAssertTrue(SKStructure.MaterialType.silica.usesAluminosilicateForceField)
    XCTAssertTrue(SKStructure.MaterialType.aluminosilicate.usesAluminosilicateForceField)
    XCTAssertTrue(SKStructure.MaterialType.aluminophosphate.usesAluminosilicateForceField)
    XCTAssertTrue(SKStructure.MaterialType.metallophosphate.usesAluminosilicateForceField)
    XCTAssertTrue(SKStructure.MaterialType.silicoaluminophosphate.usesAluminosilicateForceField)
    XCTAssertFalse(SKStructure.MaterialType.unspecified.usesAluminosilicateForceField)
    XCTAssertFalse(SKStructure.MaterialType.mof.usesAluminosilicateForceField)
    XCTAssertFalse(SKStructure.MaterialType.zif.usesAluminosilicateForceField)
    XCTAssertFalse(SKStructure.MaterialType.molecule.usesAluminosilicateForceField)
  }
  
  func testCaleroAuerbachChargeNeutrality()
  {
    let qO = -1.025
    let qOa = -1.2
    let qSi = 2.05
    let qAl = 1.75
    let qP = 2.35
    let qNa = 1.0
    let qCa = 2.0
    // All-silica SiO2
    XCTAssertEqual(qSi + 2.0 * qO, 0.0, accuracy: 1e-12)
    // One Al substitution + four Si–O–Al oxygens, compensated by Na+
    XCTAssertEqual(qAl - qSi + 4.0 * (qOa - qO) + qNa, 0.0, accuracy: 1e-12)
    // Two Al substitutions compensated by Ca2+
    XCTAssertEqual(2.0 * (qAl - qSi + 4.0 * (qOa - qO)) + qCa, 0.0, accuracy: 1e-12)
    // AlPO4 with uniform oxygen charge
    XCTAssertEqual(qAl + qP + 4.0 * qO, 0.0, accuracy: 1e-12)
  }
  
  func testAllSilicaZeolite()
  {
    XCTAssertEqual(infer([14, 8]), .zeolite)
    XCTAssertEqual(infer([14, 8, 1, 11]), .zeolite)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [14, 8], kind: .crystal, names: ["AFX_SI"]), .zeolite)
  }
  
  func testMesoporousSilica()
  {
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [14, 8], kind: .crystal, names: ["MCM-41"]), .silica)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [14, 8, 1], kind: .crystal, names: ["SBA-15"]), .silica)
  }
  
  func testAluminosilicate()
  {
    XCTAssertEqual(infer([14, 13, 8, 11]), .aluminosilicate)
  }
  
  func testAluminophosphateAndAsMadeTemplate()
  {
    XCTAssertEqual(infer([13, 15, 8]), .aluminophosphate)
    XCTAssertEqual(infer([13, 15, 8, 6, 7, 1]), .aluminophosphate)
  }
  
  func testSilicoaluminophosphate()
  {
    XCTAssertEqual(infer([14, 13, 15, 8]), .silicoaluminophosphate)
  }
  
  func testMetallophosphate()
  {
    XCTAssertEqual(infer([13, 15, 8, 26]), .metallophosphate)
  }
  
  func testZeoliteLeftover()
  {
    XCTAssertEqual(infer([14, 32, 8]), .zeolite)
    XCTAssertEqual(infer([32, 8]), .zeolite)
  }
  
  func testMOF()
  {
    XCTAssertEqual(infer([30, 6, 8]), .mof)
    XCTAssertEqual(infer([12, 6, 8]), .mof)
    XCTAssertEqual(infer([13, 6, 8]), .mof)
    XCTAssertEqual(infer([29, 6, 8, 1]), .mof)
  }
  
  func testZIF()
  {
    XCTAssertEqual(infer([30, 6, 7, 1]), .zif)
    XCTAssertEqual(infer([27, 6, 7]), .zif)
  }
  
  func testCOF()
  {
    XCTAssertEqual(infer([6, 7, 1]), .cof)
    XCTAssertEqual(infer([6, 5, 8, 1]), .cof)
  }
  
  func testKindBasedTypes()
  {
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [6, 1], kind: .protein), .protein)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [6, 1], kind: .proteinCrystal), .protein)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [6, 7, 8], kind: .dna), .dnaRna)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [6, 7, 8], kind: .dnaCrystal), .dnaRna)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [6, 1], kind: .molecule), .molecule)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [6, 1], kind: .molecularCrystal), .molecularCrystal)
  }
  
  func testCarbon()
  {
    XCTAssertEqual(infer([6, 6, 6]), .carbon)
    XCTAssertEqual(infer([6, 8]), .carbon)
  }
  
  func testMolecularCrystalFromComposition()
  {
    XCTAssertEqual(infer([6, 6, 6, 6, 6, 6, 1, 1, 1, 1, 1, 1]), .molecularCrystal)
    XCTAssertEqual(infer([8, 1, 1]), .molecularCrystal)
  }
  
  func testOxide()
  {
    XCTAssertEqual(infer([22, 8]), .oxide)
    XCTAssertEqual(infer([13, 8]), .oxide)
    XCTAssertEqual(infer([30, 8]), .oxide)
  }
  
  func testNameHintOnlyWhenUnspecified()
  {
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [16], kind: .crystal, names: ["IRMOF-1"]), .mof)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [14, 8], kind: .crystal, names: ["some MOF"]), .zeolite)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [16], kind: .crystal, names: ["ZIF-8"]), .zif)
  }
  
  func testCIFAllSilicaZeoliteMFI() throws
  {
    try assertCIF("SpglibTestData/zeolites/MFI-para.cif", equals: .zeolite)
  }
  
  func testCIFAluminosilicateSOD() throws
  {
    try assertCIF("SpglibTestData/zeolites/SOD.cif", equals: .aluminosilicate)
  }
  
  func testCIFAluminophosphate() throws
  {
    try assertCIF("SpglibTestData/zeolites/AlPO-17.cif", equals: .aluminophosphate)
  }
  
  func testCIFMOFs() throws
  {
    try assertCIF("SpglibTestData/mofs/IRMOF-1.cif", equals: .mof)
    try assertCIF("SpglibTestData/mofs/Cu-BTC.cif", equals: .mof)
    try assertCIF("SpglibTestData/mofs/MgMOF-74.cif", equals: .mof)
    try assertCIF("SpglibTestData/mofs/MIL-53(Cr)ht.cif", equals: .mof)
  }
  
  func testCIFZIF() throws
  {
    try assertCIF("SpglibTestData/zifs/ZIF-1.cif", equals: .zif)
  }
  
  func testCIFCOF() throws
  {
    try assertCIF("SpglibTestData/mofs/COF-300.cif", equals: .cof)
    try assertCIF("SpglibTestData/mofs/COF-102.cif", equals: .cof)
  }
  
  func testMMCIProtein() throws
  {
    guard let url = sampleURL("1D5H_sample.cif") ?? sampleURL("1D5H_sample.mmcif") else
    {
      throw XCTSkip("1D5H sample mmCIF not found under Scripts/")
    }
    let structure = try parse(url: url, asProtein: true)
    XCTAssertEqual(structure.kind, .protein)
    XCTAssertEqual(structure.materialType, .protein)
  }
  
  private func infer(_ elements: [Int]) -> SKStructure.MaterialType
  {
    return SKStructure.MaterialType.infer(elementIdentifiers: elements, kind: .crystal)
  }
  
  private func assertCIF(_ relativePath: String, equals expected: SKStructure.MaterialType) throws
  {
    guard let url = cifURL(relativePath) else
    {
      throw XCTSkip("Missing \(relativePath)")
    }
    let structure = try parse(url: url)
    XCTAssertEqual(structure.materialType, expected, relativePath)
  }
  
  private func parse(url: URL, asProtein: Bool = false) throws -> SKStructure
  {
    let data = try Data(contentsOf: url)
    let parser = try SKCIFParser(displayName: url.deletingPathExtension().lastPathComponent,
                                 data: data,
                                 onlyAsymmetricUnit: asProtein,
                                 asMolecule: false,
                                 asProtein: asProtein)
    try parser.startParsing()
    XCTAssertFalse(parser.scene.isEmpty)
    XCTAssertFalse(parser.scene[0].isEmpty)
    return parser.scene[0][0]
  }
  
  private func cifURL(_ relativePath: String) -> URL?
  {
    let bundle = Bundle(for: type(of: self))
    if let url = bundle.url(forResource: relativePath, withExtension: nil)
    {
      return url
    }
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(relativePath)
    if FileManager.default.fileExists(atPath: repo.path)
    {
      return repo
    }
    return nil
  }
  
  private func sampleURL(_ name: String) -> URL?
  {
    let candidates: [URL] = [
      URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Scripts").appendingPathComponent(name),
      URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Research/iRASPA-COCOA/Scripts/\(name)")
    ]
    return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
  }
  
  func testApplyInferredMaterialTypeOnStructure()
  {
    let structure = SKStructure()
    structure.kind = .molecule
    structure.displayName = "fragment"
    structure.atoms = [
      SKAsymmetricAtom(displayName: "C", elementId: 6, uniqueForceFieldName: "C", position: .zero, charge: 0.0, color: .black, drawRadius: 1.0, bondDistanceCriteria: 1.0, occupancy: 1.0)
    ]
    structure.applyInferredMaterialType()
    XCTAssertEqual(structure.materialType, .molecule)
    
    structure.kind = .crystal
    structure.applyInferredMaterialType()
    XCTAssertEqual(structure.materialType, .carbon)
    
    structure.atoms = [
      SKAsymmetricAtom(displayName: "Si", elementId: 14, uniqueForceFieldName: "Si", position: .zero, charge: 0.0, color: .black, drawRadius: 1.0, bondDistanceCriteria: 1.0, occupancy: 1.0),
      SKAsymmetricAtom(displayName: "O", elementId: 8, uniqueForceFieldName: "O", position: .zero, charge: 0.0, color: .black, drawRadius: 1.0, bondDistanceCriteria: 1.0, occupancy: 1.0)
    ]
    structure.displayName = "sample"
    structure.applyInferredMaterialType(extraNames: ["MCM-41"])
    XCTAssertEqual(structure.materialType, .silica)
    
    structure.kind = .molecularCrystal
    structure.atoms = [
      SKAsymmetricAtom(displayName: "Ti", elementId: 22, uniqueForceFieldName: "Ti", position: .zero, charge: 0.0, color: .black, drawRadius: 1.0, bondDistanceCriteria: 1.0, occupancy: 1.0),
      SKAsymmetricAtom(displayName: "O", elementId: 8, uniqueForceFieldName: "O", position: .zero, charge: 0.0, color: .black, drawRadius: 1.0, bondDistanceCriteria: 1.0, occupancy: 1.0)
    ]
    structure.applyInferredMaterialType(kind: .crystal)
    XCTAssertEqual(structure.materialType, .oxide)
  }
  
  func testXYZParserInfersMolecule() throws
  {
    let xyz = """
    3
    comment
    C 0.0 0.0 0.0
    H 1.0 0.0 0.0
    H 0.0 1.0 0.0
    """
    let parser = try SKXYZParser(displayName: "fragment", data: Data(xyz.utf8))
    try parser.startParsing()
    XCTAssertEqual(parser.scene[0][0].kind, .molecule)
    XCTAssertEqual(parser.scene[0][0].materialType, .molecule)
  }
  
  func testXYZParserInfersPeriodicComposition() throws
  {
    let graphite = """
    2
    Lattice="10 0 0 0 10 0 0 0 10"
    C 0.0 0.0 0.0
    C 1.4 0.0 0.0
    """
    let carbonParser = try SKXYZParser(displayName: "graphite", data: Data(graphite.utf8))
    try carbonParser.startParsing()
    XCTAssertEqual(carbonParser.scene[0][0].kind, .molecularCrystal)
    XCTAssertEqual(carbonParser.scene[0][0].materialType, .carbon)
    
    let titania = """
    2
    Lattice="5 0 0 0 5 0 0 0 5"
    Ti 0.0 0.0 0.0
    O 1.9 0.0 0.0
    """
    let oxideParser = try SKXYZParser(displayName: "tio2", data: Data(titania.utf8))
    try oxideParser.startParsing()
    XCTAssertEqual(oxideParser.scene[0][0].kind, .molecularCrystal)
    XCTAssertEqual(oxideParser.scene[0][0].materialType, .oxide)
  }
  
  func testPDBParserInfersMolecule() throws
  {
    let pdb = """
    HETATM    1  C   UNK     1       0.000   0.000   0.000  1.00  0.00           C
    HETATM    2  H   UNK     1       1.000   0.000   0.000  1.00  0.00           H
    END
    """
    let parser = try SKPDBParser(displayName: "ligand", data: Data(pdb.utf8),
                                 onlyAsymmetricUnitMolecule: true, asMolecule: true, asProtein: false)
    try parser.startParsing()
    XCTAssertEqual(parser.scene[0][0].kind, .molecule)
    XCTAssertEqual(parser.scene[0][0].materialType, .molecule)
  }
  
  func testPDBParserInfersProtein() throws
  {
    let pdb = """
    ATOM      1  N   ALA A   1       0.000   0.000   0.000  1.00  0.00           N
    ATOM      2  CA  ALA A   1       1.458   0.000   0.000  1.00  0.00           C
    ATOM      3  C   ALA A   1       1.958   1.400   0.000  1.00  0.00           C
    ATOM      4  N   ALA A   2       2.200   1.700   0.000  1.00  0.00           N
    ATOM      5  CA  ALA A   2       3.658   1.700   0.000  1.00  0.00           C
    ATOM      6  C   ALA A   2       4.158   3.100   0.000  1.00  0.00           C
    END
    """
    let parser = try SKPDBParser(displayName: "peptide", data: Data(pdb.utf8),
                                 onlyAsymmetricUnitMolecule: true, asMolecule: false, asProtein: true)
    try parser.startParsing()
    XCTAssertEqual(parser.scene[0][0].kind, .protein)
    XCTAssertEqual(parser.scene[0][0].materialType, .protein)
  }

  func testPDBParserInfersPeriodicZeoliteAndMOF() throws
  {
    let zeolitePDB = """
    CRYST1   10.000   10.000   10.000  90.00  90.00  90.00 P 1
    ATOM      1 Si   ZEO A   1       0.000   0.000   0.000  1.00  0.00          Si
    ATOM      2  O   ZEO A   1       1.600   0.000   0.000  1.00  0.00           O
    END
    """
    let zeoParser = try SKPDBParser(displayName: "zeolite_sample", data: Data(zeolitePDB.utf8),
                                    onlyAsymmetricUnitMolecule: false, asMolecule: false, asProtein: false)
    try zeoParser.startParsing()
    XCTAssertEqual(zeoParser.scene[0][0].materialType, .zeolite)

    let mofPDB = """
    CRYST1   15.000   15.000   15.000  90.00  90.00  90.00 P 1
    ATOM      1 Zn   MOF A   1       0.000   0.000   0.000  1.00  0.00          Zn
    ATOM      2  O   MOF A   1       1.950   0.000   0.000  1.00  0.00           O
    ATOM      3  C   MOF A   1       3.100   0.000   0.000  1.00  0.00           C
    END
    """
    let mofParser = try SKPDBParser(displayName: "mof_sample", data: Data(mofPDB.utf8),
                                    onlyAsymmetricUnitMolecule: false, asMolecule: false, asProtein: false)
    try mofParser.startParsing()
    XCTAssertEqual(mofParser.scene[0][0].materialType, .mof)
  }

  func testPOSCARCommentHintAndAlloy() throws
  {
    let poscarSilica = """
    MCM-41 mesoporous silica
    1.0
    10.0 0.0 0.0
    0.0 10.0 0.0
    0.0 0.0 10.0
    Si O
    1 2
    Direct
    0.0 0.0 0.0
    0.1 0.0 0.0
    0.0 0.1 0.0
    """
    let silicaParser = try SKVASPPOSCARParser(displayName: "POSCAR", data: Data(poscarSilica.utf8))
    try silicaParser.startParsing()
    XCTAssertEqual(silicaParser.scene[0][0].materialType, .silica)

    let poscarAlloy = """
    Ni3Al intermetallic
    1.0
    3.57 0.0 0.0
    0.0 3.57 0.0
    0.0 0.0 3.57
    Ni Al
    3 1
    Direct
    0.5 0.5 0.0
    0.5 0.0 0.5
    0.0 0.5 0.5
    0.0 0.0 0.0
    """
    let alloyParser = try SKVASPPOSCARParser(displayName: "POSCAR", data: Data(poscarAlloy.utf8))
    try alloyParser.startParsing()
    XCTAssertEqual(alloyParser.scene[0][0].materialType, .alloy)
  }

  func testWordBoundaryNameHintsAvoidFalsePositives()
  {
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [16], kind: .crystal, names: ["coffee_crystal"]), .unspecified)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [16], kind: .crystal, names: ["hoffman_clathrate"]), .unspecified)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [16], kind: .crystal, names: ["pimento"]), .unspecified)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [16], kind: .crystal, names: ["COF-103"]), .cof)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [16], kind: .crystal, names: ["HOF-1"]), .hof)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [16], kind: .crystal, names: ["PAF-1"]), .paf)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [16], kind: .crystal, names: ["PIM-1"]), .pim)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [16], kind: .crystal, names: ["BaTiO3 perovskite"]), .perovskite)
  }

  func testTopologyRefinementSeparatesCOFsMOFsZIFsZeolites() throws
  {
    func classifyWithBonds(_ relativePath: String, useNames: Bool = false) throws -> SKStructure.MaterialType
    {
      guard let url = cifURL(relativePath) else
      {
        throw XCTSkip("Missing \(relativePath)")
      }
      let structure = try parse(url: url)
      guard let cell: SKCell = structure.cell else
      {
        throw XCTSkip("Missing cell for \(relativePath)")
      }
      let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
      let spaceGroup: SKSpacegroup = SKSpacegroup(HallNumber: structure.spaceGroupHallNumber ?? 1)
      for atom in structure.atoms
      {
        if atom.elementIdentifier >= 0 && atom.elementIdentifier < elements.count
        {
          atom.bondDistanceCriteria = elements[atom.elementIdentifier].covalentRadius
        }
        var unique: [SIMD3<Double>] = []
        for image in spaceGroup.listOfSymmetricPositions(atom.position)
        {
          let wrapped: SIMD3<Double> = SIMD3<Double>(image.x - floor(image.x), image.y - floor(image.y), image.z - floor(image.z))
          if !unique.contains(where: { existing in
            let d: SIMD3<Double> = wrapped - existing
            return simd_length(SIMD3<Double>(d.x - d.x.rounded(), d.y - d.y.rounded(), d.z - d.z.rounded())) < 1e-3
          })
          {
            unique.append(wrapped)
          }
        }
        atom.copies = unique.map { pos in
          let c: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: atom, position: pos)
          c.type = .copy
          return c
        }
      }
      let bonds: [SKBondNode] = SKBondSearch.bonds(cell: cell, atoms: structure.atoms.flatMap(\.copies))
      let names: [String] = useNames ? ([structure.displayName].compactMap { $0 } + structure.materialTypeNameHints) : []
      return SKStructure.MaterialType.infer(from: structure.atoms, cell: cell, bonds: bonds, coordinates: .fractional, kind: .crystal, names: names)
    }

    // Borosilicate COFs with Si(C6H4)4 nodes: classified as COF even with NO name hints!
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/mofs/COF-103.cif"), .cof)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/mofs/COF-105.cif"), .cof)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/mofs/COF-202.cif"), .cof)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/mofs/COF-1.cif"), .cof)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/mofs/COF-300.cif"), .cof)

    // N-containing MOFs (not 2-bridged azolate ZIFs): classified as MOF even with NO name hints!
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/mofs/CAN-12.cif"), .mof)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/mofs/Co(2,6-NDP).cif"), .mof)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/mofs/MAF-X8.cif"), .mof)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/mofs/MIL-53(Cr)ht.cif"), .mof)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/mofs/MIL-100.cif"), .mof)

    // True ZIFs (including mixed-metal In/Zn ZIF-5 and O-functionalized ZIF-68/93): classified as ZIF!
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/zifs/ZIF-1.cif"), .zif)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/zifs/ZIF-5.cif"), .zif)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/zifs/ZIF-7.cif"), .zif)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/zifs/ZIF-68.cif"), .zif)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/zifs/ZIF-71.cif"), .zif)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/zifs/ZIF-93.cif"), .zif)

    // Zeolites remain zeolites/aluminosilicates/aluminophosphates!
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/zeolites/MFI-para.cif"), .zeolite)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/zeolites/SOD.cif"), .aluminosilicate)
    XCTAssertEqual(try classifyWithBonds("SpglibTestData/zeolites/AlPO-17.cif"), .aluminophosphate)
  }

  func testTopologyRefinementPerovskitePolymerMolecularCrystal()
  {
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    func makeAtom(_ z: Int, _ pos: SIMD3<Double>) -> SKAsymmetricAtom
    {
      let a: SKAsymmetricAtom = SKAsymmetricAtom(displayName: elements[z].chemicalSymbol, elementId: z, uniqueForceFieldName: elements[z].chemicalSymbol, position: pos, charge: 0.0, color: .white, drawRadius: 1.0, bondDistanceCriteria: elements[z].covalentRadius, occupancy: 1.0)
      let c: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: a, position: pos)
      c.type = .copy
      a.copies = [c]
      return a
    }

    // 1. Cubic SrTiO3 perovskite (no name hint!) -> .perovskite
    let aPerov: Double = 3.905
    let cellPerov: SKCell = SKCell(a: aPerov, b: aPerov, c: aPerov, alpha: .pi / 2, beta: .pi / 2, gamma: .pi / 2)
    let srTiO3: [SKAsymmetricAtom] = [
      makeAtom(38, SIMD3<Double>(0.0, 0.0, 0.0)),
      makeAtom(22, SIMD3<Double>(0.5, 0.5, 0.5)),
      makeAtom(8,  SIMD3<Double>(0.0, 0.5, 0.5)),
      makeAtom(8,  SIMD3<Double>(0.5, 0.0, 0.5)),
      makeAtom(8,  SIMD3<Double>(0.5, 0.5, 0.0))
    ]
    let srTiO3Bonds: [SKBondNode] = SKBondSearch.bonds(cell: cellPerov, atoms: srTiO3.flatMap(\.copies))
    XCTAssertEqual(SKStructure.MaterialType.infer(from: srTiO3, cell: cellPerov, bonds: srTiO3Bonds, coordinates: .fractional), .perovskite)

    // 2. Hybrid halide perovskite MAPbI3 (PbI6 + disconnected 0D CH3NH3+ A-site, no name hint!) -> .perovskite (not .mof!)
    let aMapbi: Double = 6.31
    let cellMapbi: SKCell = SKCell(a: aMapbi, b: aMapbi, c: aMapbi, alpha: .pi / 2, beta: .pi / 2, gamma: .pi / 2)
    let mapbi3: [SKAsymmetricAtom] = [
      makeAtom(82, SIMD3<Double>(0.5, 0.5, 0.5)), // Pb
      makeAtom(53, SIMD3<Double>(0.0, 0.5, 0.5)), // I1
      makeAtom(53, SIMD3<Double>(0.5, 0.0, 0.5)), // I2
      makeAtom(53, SIMD3<Double>(0.5, 0.5, 0.0)), // I3
      makeAtom(6,  SIMD3<Double>(0.0, 0.0, 0.0)), // C of MA+
      makeAtom(7,  SIMD3<Double>(0.23, 0.0, 0.0)) // N of MA+ (1.45 A from C)
    ]
    let mapbi3Bonds: [SKBondNode] = SKBondSearch.bonds(cell: cellMapbi, atoms: mapbi3.flatMap(\.copies))
    XCTAssertEqual(SKStructure.MaterialType.infer(from: mapbi3, cell: cellMapbi, bonds: mapbi3Bonds, coordinates: .fractional), .perovskite)

    // 3. Rocksalt MgO -> .oxide (not .perovskite!)
    let aMgO: Double = 4.212
    let cellMgO: SKCell = SKCell(a: aMgO, b: aMgO, c: aMgO, alpha: .pi / 2, beta: .pi / 2, gamma: .pi / 2)
    let mgO: [SKAsymmetricAtom] = [
      makeAtom(12, SIMD3<Double>(0.0, 0.0, 0.0)),
      makeAtom(12, SIMD3<Double>(0.5, 0.5, 0.0)),
      makeAtom(12, SIMD3<Double>(0.5, 0.0, 0.5)),
      makeAtom(12, SIMD3<Double>(0.0, 0.5, 0.5)),
      makeAtom(8,  SIMD3<Double>(0.5, 0.5, 0.5)),
      makeAtom(8,  SIMD3<Double>(0.0, 0.0, 0.5)),
      makeAtom(8,  SIMD3<Double>(0.0, 0.5, 0.0)),
      makeAtom(8,  SIMD3<Double>(0.5, 0.0, 0.0))
    ]
    let mgOBonds: [SKBondNode] = SKBondSearch.bonds(cell: cellMgO, atoms: mgO.flatMap(\.copies))
    XCTAssertEqual(SKStructure.MaterialType.infer(from: mgO, cell: cellMgO, bonds: mgOBonds, coordinates: .fractional), .oxide)

    // 4. 0D N-containing organic molecular crystal (urea CO(NH2)2) -> .molecularCrystal (NOT .cof!)
    let cellUrea: SKCell = SKCell(a: 10.0, b: 10.0, c: 10.0, alpha: .pi / 2, beta: .pi / 2, gamma: .pi / 2)
    let urea: [SKAsymmetricAtom] = [
      makeAtom(6, SIMD3<Double>(0.50, 0.50, 0.50)), // C
      makeAtom(8, SIMD3<Double>(0.50, 0.625, 0.50)), // O (1.25 A)
      makeAtom(7, SIMD3<Double>(0.385, 0.43, 0.50)), // N1 (1.35 A)
      makeAtom(7, SIMD3<Double>(0.615, 0.43, 0.50)), // N2 (1.35 A)
      makeAtom(1, SIMD3<Double>(0.30, 0.48, 0.50)),  // H
      makeAtom(1, SIMD3<Double>(0.70, 0.48, 0.50))   // H
    ]
    let ureaBonds: [SKBondNode] = SKBondSearch.bonds(cell: cellUrea, atoms: urea.flatMap(\.copies))
    XCTAssertEqual(SKStructure.MaterialType.infer(from: urea, cell: cellUrea, bonds: ureaBonds, coordinates: .fractional), .molecularCrystal)
    XCTAssertEqual(SKStructure.MaterialType.infer(from: urea, cell: cellUrea, bonds: ureaBonds, coordinates: .fractional, names: ["HOF-1"]), .hof)

    // 5. 1D crystalline polymer (periodic polyethylene chain along c, c = 2.54 A) -> .polymer!
    let cellPE: SKCell = SKCell(a: 10.0, b: 10.0, c: 2.54, alpha: .pi / 2, beta: .pi / 2, gamma: .pi / 2)
    let pe: [SKAsymmetricAtom] = [
      makeAtom(6, SIMD3<Double>(0.50, 0.46, 0.25)), // C1
      makeAtom(6, SIMD3<Double>(0.50, 0.54, 0.75)), // C2 (1.51 A across z & z+1)
      makeAtom(1, SIMD3<Double>(0.41, 0.41, 0.25)), // H
      makeAtom(1, SIMD3<Double>(0.59, 0.41, 0.25)), // H
      makeAtom(1, SIMD3<Double>(0.41, 0.59, 0.75)), // H
      makeAtom(1, SIMD3<Double>(0.59, 0.59, 0.75))  // H
    ]
    let peBonds: [SKBondNode] = SKBondSearch.bonds(cell: cellPE, atoms: pe.flatMap(\.copies))
    XCTAssertEqual(SKStructure.MaterialType.infer(from: pe, cell: cellPE, bonds: peBonds, coordinates: .fractional), .polymer)
  }

  func testDenseSilicaPolymorphsAmorphousPolymersAndIonicLiquids() throws
  {
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    func makeAtom(_ z: Int, _ pos: SIMD3<Double>) -> SKAsymmetricAtom
    {
      let a: SKAsymmetricAtom = SKAsymmetricAtom(displayName: elements[z].chemicalSymbol, elementId: z, uniqueForceFieldName: elements[z].chemicalSymbol, position: pos, charge: 0.0, color: .white, drawRadius: 1.0, bondDistanceCriteria: elements[z].covalentRadius, occupancy: 1.0)
      let c: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: a, position: pos)
      c.type = .copy
      a.copies = [c]
      return a
    }

    // 1. Dense alpha-quartz (P3121, a = 4.9134 A, c = 5.4052 A, FD = 26.5 T/1000 A^3, NO name hint!) -> .silica
    let quartzCIF = """
    data_alpha_sio2
    _cell_length_a 4.9134
    _cell_length_b 4.9134
    _cell_length_c 5.4052
    _cell_angle_alpha 90.0
    _cell_angle_beta 90.0
    _cell_angle_gamma 120.0
    _symmetry_Int_Tables_number 152
    loop_
    _atom_site_label
    _atom_site_type_symbol
    _atom_site_fract_x
    _atom_site_fract_y
    _atom_site_fract_z
    Si1 Si 0.4697 0.0000 0.33333
    O1  O  0.4135 0.2669 0.21420
    """
    let qParser = try SKCIFParser(displayName: "unknown_sio2", data: Data(quartzCIF.utf8), onlyAsymmetricUnit: false, asMolecule: false, asProtein: false)
    try qParser.startParsing()
    let qStruct = qParser.scene[0][0]
    let qCell = qStruct.cell!
    let qSG = SKSpacegroup(HallNumber: qStruct.spaceGroupHallNumber ?? 1)
    for atom in qStruct.atoms
    {
      atom.bondDistanceCriteria = elements[atom.elementIdentifier].covalentRadius
      var unique: [SIMD3<Double>] = []
      for img in qSG.listOfSymmetricPositions(atom.position)
      {
        let w = SIMD3<Double>(img.x - floor(img.x), img.y - floor(img.y), img.z - floor(img.z))
        if !unique.contains(where: { e in let d = w - e; return simd_length(SIMD3<Double>(d.x - d.x.rounded(), d.y - d.y.rounded(), d.z - d.z.rounded())) < 1e-3 })
        {
          unique.append(w)
        }
      }
      atom.copies = unique.map { p in let c = SKAtomCopy(asymmetricParentAtom: atom, position: p); c.type = .copy; return c }
    }
    let qBonds = SKBondSearch.bonds(cell: qCell, atoms: qStruct.atoms.flatMap(\.copies))
    XCTAssertNotNil(SKNaturalTilingAssigner.extractNet(from: qStruct.atoms, cell: qCell, bonds: qBonds), "alpha-quartz should be a valid tetrahedral Si-O-Si net")
    XCTAssertEqual(SKStructure.MaterialType.infer(from: qStruct.atoms, cell: qCell, bonds: qBonds, coordinates: .fractional, kind: .crystal, names: []), .silica)

    // 2. Non-periodic single polymer chain (C36H74 zigzag chain in Cartesian Angstroms, NO name hint!) -> .polymer
    //    vs. short decane molecule (C10H22) -> .molecule
    func makeAlkaneChain(carbons: Int) -> [SKAsymmetricAtom]
    {
      var list: [SKAsymmetricAtom] = []
      for i in 0..<carbons
      {
        let x: Double = Double(i) * 1.26
        let y: Double = (i % 2 == 0) ? 0.0 : 0.89
        list.append(makeAtom(6, SIMD3<Double>(x, y, 0.0)))
        let hy: Double = (i % 2 == 0) ? -0.63 : 1.52
        list.append(makeAtom(1, SIMD3<Double>(x, hy, 0.89)))
        list.append(makeAtom(1, SIMD3<Double>(x, hy, -0.89)))
      }
      return list
    }
    let longChain: [SKAsymmetricAtom] = makeAlkaneChain(carbons: 36)
    let longBox: SKBoundingBox = SKBoundingBox(minimum: SIMD3<Double>(-5, -5, -5), maximum: SIMD3<Double>(60, 10, 10))
    let longBonds: [SKBondNode] = SKBondSearch.bonds(boundingBox: longBox, atoms: longChain.flatMap(\.copies))
    XCTAssertEqual(SKStructure.MaterialType.infer(from: longChain, cell: SKCell(), bonds: longBonds, coordinates: .nonPeriodic, kind: .molecule, names: []), .polymer)

    let shortChain: [SKAsymmetricAtom] = makeAlkaneChain(carbons: 10)
    let shortBonds: [SKBondNode] = SKBondSearch.bonds(boundingBox: longBox, atoms: shortChain.flatMap(\.copies))
    XCTAssertEqual(SKStructure.MaterialType.infer(from: shortChain, cell: SKCell(), bonds: shortBonds, coordinates: .nonPeriodic, kind: .molecule, names: []), .molecule)
    XCTAssertEqual(SKStructure.MaterialType.infer(elementIdentifiers: [6, 1], kind: .molecule, names: ["polystyrene_oligomer"]), .polymer)

    // 3. Amorphous periodic polymer melt box (finite C36 chain not crossing PBC, big 80x20x20 cell) -> .polymer
    let meltCell: SKCell = SKCell(a: 80.0, b: 20.0, c: 20.0, alpha: .pi / 2, beta: .pi / 2, gamma: .pi / 2)
    let meltAtoms: [SKAsymmetricAtom] = makeAlkaneChain(carbons: 36).map { a in
      makeAtom(a.elementIdentifier, a.position + SIMD3<Double>(5.0, 5.0, 5.0))
    }
    let meltBonds: [SKBondNode] = SKBondSearch.bonds(cell: meltCell, cartesianAtoms: meltAtoms.flatMap(\.copies))
    XCTAssertEqual(SKStructure.MaterialType.infer(from: meltAtoms, cell: meltCell, bonds: meltBonds, coordinates: .cartesian(meltCell), kind: .crystal, names: []), .polymer)

    // 4. Ionic liquids (NO name hints!): [EMIM][BF4], [BMIM][Cl], and [BMIM][AlCl4]
    let ilCell: SKCell = SKCell(a: 20.0, b: 20.0, c: 20.0, alpha: .pi / 2, beta: .pi / 2, gamma: .pi / 2)
    func makeImidazoliumCation(origin: SIMD3<Double>) -> [SKAsymmetricAtom]
    {
      return [
        makeAtom(7, origin + SIMD3<Double>(0.0, 0.0, 0.0)),   // N1
        makeAtom(6, origin + SIMD3<Double>(1.33, 0.0, 0.0)),  // C2
        makeAtom(7, origin + SIMD3<Double>(1.74, 1.26, 0.0)), // N3
        makeAtom(6, origin + SIMD3<Double>(0.67, 2.04, 0.0)), // C4
        makeAtom(6, origin + SIMD3<Double>(-0.41, 1.26, 0.0)),// C5
        makeAtom(6, origin + SIMD3<Double>(-1.10, -0.95, 0.0))// methyl C on N1
      ]
    }
    // [EMIM][BF4]
    let bf4Origin: SIMD3<Double> = SIMD3<Double>(10.0, 10.0, 10.0)
    let emimBF4: [SKAsymmetricAtom] = makeImidazoliumCation(origin: SIMD3<Double>(2.0, 2.0, 2.0)) + [
      makeAtom(5, bf4Origin),
      makeAtom(9, bf4Origin + SIMD3<Double>(0.80, 0.80, 0.80)),
      makeAtom(9, bf4Origin + SIMD3<Double>(0.80, -0.80, -0.80)),
      makeAtom(9, bf4Origin + SIMD3<Double>(-0.80, 0.80, -0.80)),
      makeAtom(9, bf4Origin + SIMD3<Double>(-0.80, -0.80, 0.80))
    ]
    let bf4Bonds: [SKBondNode] = SKBondSearch.bonds(cell: ilCell, cartesianAtoms: emimBF4.flatMap(\.copies))
    XCTAssertEqual(SKStructure.MaterialType.infer(from: emimBF4, cell: ilCell, bonds: bf4Bonds, coordinates: .cartesian(ilCell), kind: .crystal, names: []), .ionicLiquid)

    // [BMIM][Cl] (monatomic halide counter-anion)
    let bmimCl: [SKAsymmetricAtom] = makeImidazoliumCation(origin: SIMD3<Double>(2.0, 2.0, 2.0)) + [
      makeAtom(17, SIMD3<Double>(10.0, 10.0, 10.0))
    ]
    let clBonds: [SKBondNode] = SKBondSearch.bonds(cell: ilCell, cartesianAtoms: bmimCl.flatMap(\.copies))
    XCTAssertEqual(SKStructure.MaterialType.infer(from: bmimCl, cell: ilCell, bonds: clBonds, coordinates: .cartesian(ilCell), kind: .crystal, names: []), .ionicLiquid)

    // [BMIM][AlCl4] (haloaluminate ionic liquid)
    let alOrigin: SIMD3<Double> = SIMD3<Double>(10.0, 10.0, 10.0)
    let bmimAlCl4: [SKAsymmetricAtom] = makeImidazoliumCation(origin: SIMD3<Double>(2.0, 2.0, 2.0)) + [
      makeAtom(13, alOrigin),
      makeAtom(17, alOrigin + SIMD3<Double>(1.23, 1.23, 1.23)),
      makeAtom(17, alOrigin + SIMD3<Double>(1.23, -1.23, -1.23)),
      makeAtom(17, alOrigin + SIMD3<Double>(-1.23, 1.23, -1.23)),
      makeAtom(17, alOrigin + SIMD3<Double>(-1.23, -1.23, 1.23))
    ]
    let alCl4Bonds: [SKBondNode] = SKBondSearch.bonds(cell: ilCell, cartesianAtoms: bmimAlCl4.flatMap(\.copies))
    XCTAssertEqual(SKStructure.MaterialType.infer(from: bmimAlCl4, cell: ilCell, bonds: alCl4Bonds, coordinates: .cartesian(ilCell), kind: .crystal, names: []), .ionicLiquid)

    // Neutral organic + water (NOT an ionic liquid!) -> .molecularCrystal
    let hydratedOrg: [SKAsymmetricAtom] = makeImidazoliumCation(origin: SIMD3<Double>(2.0, 2.0, 2.0)) + [
      makeAtom(8, SIMD3<Double>(10.0, 10.0, 10.0)),
      makeAtom(1, SIMD3<Double>(10.76, 10.58, 10.0)),
      makeAtom(1, SIMD3<Double>(9.24, 10.58, 10.0))
    ]
    let hydBonds: [SKBondNode] = SKBondSearch.bonds(cell: ilCell, cartesianAtoms: hydratedOrg.flatMap(\.copies))
    XCTAssertEqual(SKStructure.MaterialType.infer(from: hydratedOrg, cell: ilCell, bonds: hydBonds, coordinates: .cartesian(ilCell), kind: .crystal, names: []), .molecularCrystal)
  }
}
