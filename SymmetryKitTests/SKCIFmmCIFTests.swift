//
//  SKCIFmmCIFTests.swift
//  SymmetryKitTests
//

import XCTest
@testable import SymmetryKit

final class SKCIFmmCIFTests: XCTestCase
{
  private func sampleURL(_ name: String) -> URL?
  {
    let candidates: [URL] = [
      URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Scripts").appendingPathComponent(name),
      URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Research/iRASPA-COCOA/Scripts/\(name)")
    ]
    return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
  }
  
  func testMMCIReadsProteinLikePDB() throws
  {
    guard let url = sampleURL("1D5H_sample.cif") ?? sampleURL("1D5H_sample.mmcif") else
    {
      throw XCTSkip("1D5H sample mmCIF not found under Scripts/")
    }
    
    let data = try Data(contentsOf: url)
    let parser = try SKCIFParser(displayName: "1D5H", data: data, onlyAsymmetricUnit: true, asMolecule: false, asProtein: true)
    try parser.startParsing()
    
    XCTAssertFalse(parser.scene.isEmpty)
    XCTAssertFalse(parser.scene[0].isEmpty)
    let structure = parser.scene[0][0]
    XCTAssertEqual(structure.kind, .protein)
    XCTAssertGreaterThan(structure.atoms.count, 100)
    XCTAssertTrue(structure.atoms.contains { $0.residueName == "SET" })
    XCTAssertTrue(structure.atoms.contains { $0.solvent && ($0.residueName == "HOH" || $0.residueName == "SO4") })
    XCTAssertTrue(structure.atoms.contains { !$0.solvent && $0.residueName == "LYS" && $0.displayName == "N" })
  }
  
  func testMaterialsCIFStillCrystal() throws
  {
    guard let url = sampleURL("materials_sample.cif") else
    {
      throw XCTSkip("materials sample CIF not found under Scripts/")
    }
    
    let data = try Data(contentsOf: url)
    let parser = try SKCIFParser(displayName: "materials", data: data, onlyAsymmetricUnit: false, asMolecule: false, asProtein: true)
    try parser.startParsing()
    
    let structure = parser.scene[0][0]
    XCTAssertEqual(structure.kind, .crystal)
    XCTAssertGreaterThan(structure.atoms.count, 0)
  }

  func testCIFWithoutTypeSymbolAndInternalApostropheQuotes() throws
  {
    let cif = """
    data_quartz_cod
    _chemical_name_mineral 'Quartz'
    _publ_author_name 'O'Keeffe, M.'
    _cell_length_a 4.9134(2)
    _cell_length_b 4.9134
    _cell_length_c 5.4052
    _cell_angle_alpha ?
    _cell_angle_beta 90.0
    _cell_angle_gamma 120.0
    _space_group.IT_number 152
    loop_
    _atom_site_label
    _atom_site_fract_x
    _atom_site_fract_y
    _atom_site_fract_z
    Si1 0.4697 0.0000 0.33333
    O1  0.4135 0.2669 0.21420
    """
    let parser = try SKCIFParser(displayName: "cod_sample", data: Data(cif.utf8))
    try parser.startParsing()
    XCTAssertEqual(parser.scene.count, 1)
    let structure = parser.scene[0][0]
    XCTAssertEqual(structure.atoms.count, 2)
    XCTAssertEqual(structure.atoms[0].elementIdentifier, 14) // Si
    XCTAssertEqual(structure.atoms[1].elementIdentifier, 8)  // O
    XCTAssertEqual(structure.cell!.alpha * 180.0 / .pi, 90.0, accuracy: 1e-4)
    XCTAssertEqual(structure.materialType, .silica)
    XCTAssertEqual(structure.spaceGroupHallNumber, SKSpacegroup(number: 152)!.spaceGroupSetting.number)
  }

  func testMultiDataBlockCIFAndMultiModelNMRmmCIF() throws
  {
    let multiBlock = """
    data_block_one
    _cell_length_a 5.0
    _cell_length_b 5.0
    _cell_length_c 5.0
    loop_
    _atom_site_label
    _atom_site_type_symbol
    _atom_site_fract_x
    _atom_site_fract_y
    _atom_site_fract_z
    Cu1 Cu 0.0 0.0 0.0

    data_block_two
    _cell_length_a 6.0
    _cell_length_b 6.0
    _cell_length_c 6.0
    loop_
    _atom_site_label
    _atom_site_type_symbol
    _atom_site_fract_x
    _atom_site_fract_y
    _atom_site_fract_z
    Fe1 Fe 0.0 0.0 0.0
    O1  O  0.5 0.0 0.0
    """
    let mbParser = try SKCIFParser(displayName: "multi", data: Data(multiBlock.utf8))
    try mbParser.startParsing()
    XCTAssertEqual(mbParser.scene.count, 2)
    XCTAssertEqual(mbParser.scene[0][0].displayName, "block_one")
    XCTAssertEqual(mbParser.scene[0][0].atoms.count, 1)
    XCTAssertEqual(mbParser.scene[0][0].atoms[0].elementIdentifier, 29)
    XCTAssertEqual(mbParser.scene[1][0].displayName, "block_two")
    XCTAssertEqual(mbParser.scene[1][0].atoms.count, 2)
    XCTAssertEqual(mbParser.scene[1][0].cell!.a, 6.0, accuracy: 1e-4)

    let nmrMMCIF = """
    data_nmr_test
    _exptl.method 'SOLUTION NMR'
    _cell.length_a 1.000
    _cell.length_b 1.000
    _cell.length_c 1.000
    _cell.angle_alpha 90.0
    _cell.angle_beta 90.0
    _cell.angle_gamma 90.0
    loop_
    _atom_site.group_PDB
    _atom_site.id
    _atom_site.type_symbol
    _atom_site.label_atom_id
    _atom_site.label_alt_id
    _atom_site.label_comp_id
    _atom_site.label_asym_id
    _atom_site.label_seq_id
    _atom_site.Cartn_x
    _atom_site.Cartn_y
    _atom_site.Cartn_z
    _atom_site.pdbx_PDB_model_num
    ATOM 1 N  N  A ALA A 1 0.000 0.000 0.000 1
    ATOM 2 C  CA A ALA A 1 1.458 0.000 0.000 1
    ATOM 3 C  C  A ALA A 1 1.958 1.400 0.000 1
    ATOM 4 N  N  A ALA A 2 2.200 1.700 0.000 1
    ATOM 5 C  CA A ALA A 2 3.658 1.700 0.000 1
    ATOM 6 C  C  A ALA A 2 4.158 3.100 0.000 1
    ATOM 1 N  N  B ALA A 1 0.100 0.000 0.000 2
    ATOM 2 C  CA B ALA A 1 1.558 0.000 0.000 2
    ATOM 3 C  C  B ALA A 1 2.058 1.400 0.000 2
    ATOM 4 N  N  B ALA A 2 2.300 1.700 0.000 2
    ATOM 5 C  CA B ALA A 2 3.758 1.700 0.000 2
    ATOM 6 C  C  B ALA A 2 4.258 3.100 0.000 2
    """
    let nmrParser = try SKCIFParser(displayName: "nmr", data: Data(nmrMMCIF.utf8), onlyAsymmetricUnit: true, asMolecule: false, asProtein: false)
    try nmrParser.startParsing()
    XCTAssertEqual(nmrParser.scene.count, 1)
    XCTAssertEqual(nmrParser.scene[0].count, 2)
    XCTAssertEqual(nmrParser.scene[0][0].kind, .protein)
    XCTAssertEqual(nmrParser.scene[0][0].periodic, false)
    XCTAssertEqual(nmrParser.scene[0][0].atoms.count, 6)
    XCTAssertEqual(nmrParser.scene[0][0].atoms[0].alternateLocationIndicator, Character("A"))
    XCTAssertEqual(nmrParser.scene[0][1].atoms[0].alternateLocationIndicator, Character("B"))

    // Cartesian-only CIF without unit cell -> non-periodic .molecule
    let cartCIF = """
    data_water_mol
    loop_
    _atom_site.type_symbol
    _atom_site.Cartn_x
    _atom_site.Cartn_y
    _atom_site.Cartn_z
    O 0.0 0.0 0.0
    H 0.76 0.58 0.0
    H -0.76 0.58 0.0
    """
    let cartParser = try SKCIFParser(displayName: "water", data: Data(cartCIF.utf8))
    try cartParser.startParsing()
    XCTAssertEqual(cartParser.scene[0][0].kind, .molecule)
    XCTAssertEqual(cartParser.scene[0][0].periodic, false)
  }

  func testPDBSerialNumberTrimmedElementHydrogenNamingTitleAndModels() throws
  {
    // Note: line 1 has trimmed col-77 element (77 chars, no trailing space),
    // lines 2 & 3 have 4-char PDB hydrogens "1HG1" and "2HE1" without col 77-78 (must NOT become Hg/He!),
    // and non-contiguous MODEL 10 / MODEL 20 without empty blank frames.
    let pdb = """
    TITLE     POLYSTYRENE SAMPLE
    MODEL       10
    ATOM      1  C1  LIG A   1       0.000   0.000   0.000  1.00  0.00           C
    ATOM      2 1HG1 LIG A   1       1.090   0.000   0.000  1.00  0.00
    ATOM      3 2HE1 LIG A   1       0.000   1.090   0.000  1.00  0.00
    ENDMDL
    MODEL       20
    ATOM      1  O1  LIG A   1       0.000   0.000   0.000  1.00  0.00           O
    ENDMDL
    """
    let parser = try SKPDBParser(displayName: "sample", data: Data(pdb.utf8), onlyAsymmetricUnitMolecule: true, asMolecule: true, asProtein: false)
    try parser.startParsing()
    XCTAssertEqual(parser.scene.count, 1)
    XCTAssertEqual(parser.scene[0].count, 2, "Non-contiguous MODEL 10 / 20 should yield 2 frames with no blank frames")
    let f0 = parser.scene[0][0]
    XCTAssertEqual(f0.atoms.count, 3)
    XCTAssertEqual(f0.atoms[0].serialNumber, 1)
    XCTAssertEqual(f0.atoms[0].elementIdentifier, 6)  // C from trimmed col-77
    XCTAssertEqual(f0.atoms[1].elementIdentifier, 1)  // H (not Hg!)
    XCTAssertEqual(f0.atoms[2].elementIdentifier, 1)  // H (not He!)
    XCTAssertEqual(f0.materialType, .polymer, "TITLE POLYSTYRENE hint should classify as .polymer")
    XCTAssertEqual(parser.scene[0][1].atoms[0].elementIdentifier, 8)
  }
}
