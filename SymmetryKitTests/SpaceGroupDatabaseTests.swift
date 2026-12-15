//
//  SpaceGroupDatabaseTests.swift
//  SymmetryKitTests
//
//  Invariants of the space-group settings table (SKSpaceGroupSetting.spaceGroupHall0...530) and the
//  point-group table. The symmetry operations of every setting are held as a string, three characters
//  per operation and one character per row of the Seitz matrix; a string of the wrong length yields the
//  wrong number of operations and garbage for every operation after the damage.
//

import XCTest
import simd
import MathKit
@testable import SymmetryKit

final class SpaceGroupDatabaseTests: XCTestCase
{
  // spaceGroupData[0] is a placeholder; the settings proper are 1 through 530.
  private let firstHallNumber: Int = 1
  private let lastHallNumber: Int = 530

  private struct OperationKey: Hashable
  {
    let values: [Int32]
  }

  // Translations are stored with a denominator of 24. Composition can drive a component negative, so reduce
  // into [0, 24) before comparing.
  private func keyOf(_ matrix: SKSeitzIntegerMatrix) -> OperationKey
  {
    let wrap: (Int32) -> Int32 = { (($0 % 24) + 24) % 24 }
    let r: SKRotationMatrix = matrix.rotation
    let t: SIMD3<Int32> = matrix.translation
    return OperationKey(values: [r[0][0], r[0][1], r[0][2], r[1][0], r[1][1], r[1][2], r[2][0], r[2][1], r[2][2],
                                 wrap(t.x), wrap(t.y), wrap(t.z)])
  }

  private func describe(_ hallNumber: Int) -> String
  {
    let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
    return "Hall \(hallNumber) (space group \(setting.spaceGroupNumber), '\(setting.HM)', Hall symbol '\(setting.Hall)', qualifier '\(setting.qualifier)')"
  }

  private let inversion: SKRotationMatrix = SKRotationMatrix([SIMD3<Int32>(-1, 0, 0), SIMD3<Int32>(0, -1, 0), SIMD3<Int32>(0, 0, -1)])

  func testTableIsIndexedByHallNumber()
  {
    XCTAssertEqual(SKSpacegroup.spaceGroupData.count, 531)
    for hallNumber in 0...lastHallNumber
    {
      XCTAssertEqual(SKSpacegroup.spaceGroupData[hallNumber].number, hallNumber)
    }
  }

  func testDoubleGlideNamesAndFormerSymbols()
  {
    let names = [191: "A e m 2", 203: "A e a 2", 304: "C m c e", 316: "C m m e", 323: "C c c e"]
    for (hall, name) in names
    {
      XCTAssertEqual(SKSpacegroup.spaceGroupData[hall].HM, name)
      XCTAssertEqual(SKSpacegroup.HallNumberFromHMString(name), hall)
    }

    let changed = SKSpacegroup.spaceGroupData.filter { $0.legacyHM != nil }
    XCTAssertEqual(changed.count, 36)
    for setting in changed
    {
      let origin = setting.ext == 0 ? "" : String(setting.ext)
      let alias = setting.legacyHM!.replacingOccurrences(of: " ", with: "")
      let oldName = origin.isEmpty ? alias : alias + ":" + origin
      let qualified = setting.HM + ":" + origin + setting.qualifier
      XCTAssertEqual(SKSpacegroup.HallNumberFromHMString(oldName), setting.number, oldName)
      XCTAssertEqual(SKSpacegroup.HallNumberFromHMString(qualified), setting.number, qualified)
    }
    XCTAssertEqual(SKSpacegroup.candidateHallNumbers(spaceGroupITNumber: 0, declaredHallNumber: nil,
                                                     declaredHMSymbol: "Cccb"), [324, 325])
    XCTAssertEqual(SKSpacegroup.candidateHallNumbers(spaceGroupITNumber: 0, declaredHallNumber: nil,
                                                     declaredHMSymbol: "Ccce"), [322, 323, 324, 325])
  }

  func testStandardToSettingTransformations()
  {
    let settings = SKSpacegroup.spaceGroupData.dropFirst()
    let standard = Dictionary(uniqueKeysWithValues: settings.filter { $0.standard }.map { ($0.spaceGroupNumber, $0) })
    XCTAssertEqual(standard.count, 230)
    for target in settings
    {
      let source = standard[target.spaceGroupNumber]!
      let matrix = target.transformationMatrix
      let label = describe(target.number)
      XCTAssertEqual(matrix.determinant, target.qualifier == "R" ? 3 : 1, label)
      if target.standard { XCTAssertEqual(matrix, .identity, label) }

      // T G_source = G_target T also works when the H cell maps three-to-one onto R.
      let change = SKSeitzIntegerMatrix(rotation: matrix.int3x3, translation: matrix.translation)
      let mapped = Set(source.fullSeitzMatrices.operations.map { keyOf(change * $0) })
      let expected = Set(target.fullSeitzMatrices.operations.map { keyOf($0 * change) })
      XCTAssertEqual(mapped, expected, label)

      // A different choice of equivalent origin can permute equal-multiplicity sites.
      let group = SKSpacegroup(HallNumber: target.number)
      for site in SKSpacegroup.wyckoffPositions[source.number]
      {
        let point = site.fractionalPosition(parameters: SIMD3(0.13729, 0.25831, 0.39471))
        XCTAssertEqual(group.wyckoffLetter(at: change * point), site.letter, "\(label) \(site.symbol)")
      }
    }
  }

  func testVolumeABoundingLimits()
  {
    func check(_ hall: Int, _ limits: [Int])
    {
      let box = SKSpacegroup.spaceGroupData[hall].asymmetricUnit
      XCTAssertEqual([box.a.0, box.a.1, box.b.0, box.b.1, box.c.0, box.c.1], limits, describe(hall))
    }

    // Monoclinic cell choices and signed permutations of the unique axis.
    check(10, [0, 24, 0, 24, 0, 49])
    check(73, [0, 49, 0, 49, 0, 12])
    check(91, [0, 24, 0, 49, 0, 12])
    check(94, [0, 12, -48, 0, 0, 24])
    // Both origins of No. 68 with axes (b, a, -c).
    check(324, [0, 24, 0, 12, -24, 0])
    check(325, [0, 12, 0, 24, -24, 0])
    check(426, [0, 24, 0, 24, 0, 6])
    check(527, [0, 24, 0, 6, -6, 6])
    // No. 167 on rhombohedral axes has upper x and y bounds of 5/4.
    check(461, [12, 60, 12, 60, 12, 36])
    let rhombohedral = SKSpacegroup.spaceGroupData[461].asymmetricUnit
    // At x = 9/8 the diagonal x + z <= 3/2 limits z to 3/8.
    XCTAssertEqual(rhombohedral.imageInside(SIMD3(0.125, 0.125, 0.375)), SIMD3(1.125, 1.125, 0.375))
    XCTAssertNil(rhombohedral.imageInside(SIMD3(0.125, 0.125, 0.5)))
  }

  func testAsymmetricUnitPlanesAndPeriodicBoundaries()
  {
    let tetragonal = SKSpacegroup.spaceGroupData[376].asymmetricUnit
    XCTAssertEqual(tetragonal.planes, [.init(1, -1, 0, 0)])
    XCTAssertTrue(tetragonal.description.contains("x-y<=0"))
    XCTAssertTrue(tetragonal.contains(SIMD3(0.25, 0.25, 0.1)))
    XCTAssertFalse(tetragonal.contains(SIMD3(0.3, 0.2, 0.1)))
    XCTAssertTrue(tetragonal.contains(SIMD3(0.25 + 1e-10, 0.25, 0.1)))
    XCTAssertFalse(tetragonal.contains(SIMD3(0.25 + 1e-10, 0.25, 0.1), tolerance: 0))

    // The skew face 2x - y <= 1 excludes this point even though x+y < 1.
    let trigonal = SKSpacegroup.spaceGroupData[430].asymmetricUnit
    XCTAssertFalse(trigonal.contains(SIMD3(0.625, 0.125, 0.5)))
    XCTAssertTrue(trigonal.contains(SIMD3(0.625, 0.25, 0.5)))

    // For z <= y <= x on R axes, two coordinates must change image together.
    let rhombohedral = SKSpacegroup.spaceGroupData[451].asymmetricUnit
    XCTAssertEqual(rhombohedral.imageInside(SIMD3(0, 0, 0.25)), SIMD3(1, 1, 0.25))
    XCTAssertFalse(rhombohedral.contains(SIMD3(0.2, 0.4, 0.1)))

    let outside = SIMD3(0.125, 0.25, 0.375)
    XCTAssertFalse(SKAsymmetricUnit.isInsideIUCAsymmetricUnitCell(number: 221, point: outside))
    XCTAssertTrue(SKAsymmetricUnit.isInsideIUCAsymmetricUnitCell(number: 221, point: SIMD3(0.375, 0.25, 0.125)))
    XCTAssertFalse(SKAsymmetricUnit.isInsideIUCAsymmetricUnitCell(number: 0, point: .zero))
  }

  func testOneGenericImagePerAsymmetricUnit()
  {
    let settings = SKSpacegroup.spaceGroupData.dropFirst()
    XCTAssertEqual(settings.filter { !$0.asymmetricUnit.planes.isEmpty }.count, 114)
    XCTAssertEqual(settings.reduce(0) { $0 + $1.asymmetricUnit.planes.count }, 309)
    for setting in settings
    {
      let unit = setting.asymmetricUnit
      for point in [SIMD3(0.13729, 0.25831, 0.39471), SIMD3(0.82173, 0.06423, 0.55179)]
      {
        let images = setting.fullSeitzMatrices.operations.compactMap { unit.imageInside($0 * point) }
        XCTAssertEqual(images.count, 1, describe(setting.number))
        if let inside = images.first
        {
          XCTAssertEqual(unit.imageInside(inside), inside, describe(setting.number))
        }
      }
    }
  }

  func testAsymmetricUnitCoversEveryWyckoffFamily()
  {
    let group = SKSpacegroup(HallNumber: 521)
    let point = SIMD3(0.0, 0.0, 0.5)
    XCTAssertEqual(group.wyckoffPosition(at: point)?.symbol, "6d")
    XCTAssertTrue(group.listOfSymmetricPositions(point).contains { group.spaceGroupSetting.asymmetricUnit.contains($0) })
    for hall in firstHallNumber...lastHallNumber
    {
      let setting = SKSpacegroup.spaceGroupData[hall]
      let operations = setting.fullSeitzMatrices.operations
      for site in SKSpacegroup.wyckoffPositions[hall]
      {
        let sample = site.fractionalPosition(parameters: SIMD3(0.13729, 0.25831, 0.39471))
        XCTAssertTrue(operations.contains { setting.asymmetricUnit.contains($0 * sample) },
                      "\(describe(hall)) \(site.symbol)")
      }
    }
  }

  func testEncodedSeitzStringHoldsThreeCharactersPerOperation()
  {
    for hallNumber in firstHallNumber...lastHallNumber
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      XCTAssertEqual(setting.encodedSeitz.count, 3 * setting.order, describe(hallNumber))
    }
  }

  func testEncodedSeitzStringUsesOnlyKnownRows()
  {
    let rows: Int = SKSeitzIntegerMatrix.SeitzData.count
    let reference: Int = Int(UInt8(ascii: "0"))
    for hallNumber in firstHallNumber...lastHallNumber
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      for character in setting.encodedSeitz + setting.encodedGenerators
      {
        let index: Int = Int(character) - reference
        XCTAssertGreaterThanOrEqual(index, 0, "\(describe(hallNumber)), character \(character)")
        XCTAssertLessThan(index, rows, "\(describe(hallNumber)), character \(character)")
      }
    }
  }

  func testEverySettingExpandsToAGroupOfItsDeclaredOrder()
  {
    for hallNumber in firstHallNumber...lastHallNumber
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      let location: String = describe(hallNumber)
      guard setting.encodedSeitz.count % 3 == 0 else { XCTFail(location); continue }

      let elements: [SKSeitzIntegerMatrix] = setting.fullSeitzMatrices.operations
      XCTAssertEqual(elements.count, setting.order, location)

      var present: Set<OperationKey> = []
      for element in elements
      {
        present.insert(keyOf(element))
      }
      XCTAssertEqual(present.count, setting.order, "\(location): operations are not distinct modulo a lattice vector")

      // Every element is a proper crystallographic rotation.
      for element in elements
      {
        XCTAssertEqual(abs(element.rotation.determinant), 1, "\(location): rotation with a determinant that is not +-1")
      }

      XCTAssertTrue(present.contains(keyOf(SKSeitzIntegerMatrix(rotation: SKRotationMatrix.identity, translation: SIMD3<Int32>(0, 0, 0)))), "\(location): the identity is missing")

      // Closed under composition. Report the first failure rather than one per pair.
      var closed: Bool = true
      outer: for a in elements
      {
        for b in elements
        {
          if !present.contains(keyOf(a * b))
          {
            closed = false
            break outer
          }
        }
      }
      XCTAssertTrue(closed, "\(location): the operations are not closed under composition")
    }
  }

  func testHexagonalSettingsOfRhombohedralGroupsCarryTheirCentringTranslations()
  {
    // These seven are the only settings whose encoded string needs the row '-x+y+1/3', which is a single
    // backslash, so they are the ones an escaping slip in the source silently corrupts.
    let hexagonalSettings: [(hallNumber: Int, order: Int)] = [(433, 9), (436, 18), (444, 18), (450, 18), (452, 18), (458, 36), (460, 36)]

    // (2/3, 1/3, 1/3) and (1/3, 2/3, 2/3), with a denominator of 24.
    let centringTranslations: [SIMD3<Int32>] = [SIMD3<Int32>(16, 8, 8), SIMD3<Int32>(8, 16, 16)]

    for (hallNumber, expectedOrder) in hexagonalSettings
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      let location: String = describe(hallNumber)

      XCTAssertEqual(setting.qualifier, "H", location)
      XCTAssertEqual(setting.centring, SKSpacegroup.Centring.r, location)
      XCTAssertEqual(setting.order, expectedOrder, location)

      let operations: [SKSeitzIntegerMatrix] = setting.fullSeitzMatrices.operations
      XCTAssertEqual(operations.count, expectedOrder, location)

      let present: Set<OperationKey> = Set(operations.map{keyOf($0)})
      for translation in centringTranslations
      {
        XCTAssertTrue(present.contains(keyOf(SKSeitzIntegerMatrix(rotation: SKRotationMatrix.identity, translation: translation))),
                      "\(location): the R-centring translation \(translation)/24 is not among the operations")
      }
    }
  }

  func testExpandingAGeneralPositionGivesOneImagePerOperation()
  {
    // A point in general position has as many distinct images as the group has operations.
    let generalPosition: SIMD3<Double> = SIMD3<Double>(0.7267, 0.0511, 0.07)

    for hallNumber in firstHallNumber...lastHallNumber
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      let positions: [SIMD3<Double>] = SKSpacegroup(HallNumber: hallNumber).listOfSymmetricPositions(generalPosition)
      XCTAssertEqual(positions.count, setting.order, describe(hallNumber))

      // distinct modulo the lattice
      var distinct: [SIMD3<Double>] = []
      for position in positions
      {
        let wrapped: SIMD3<Double> = position - floor(position)
        let duplicate: Bool = distinct.contains(where: {
          var d: SIMD3<Double> = $0 - wrapped
          d -= rint(d)
          return abs(d.x) < 1e-6 && abs(d.y) < 1e-6 && abs(d.z) < 1e-6
        })
        if !duplicate { distinct.append(wrapped) }
      }
      XCTAssertEqual(distinct.count, setting.order, describe(hallNumber))
    }
  }

  // raspa3: b_centred_settings_are_b_face_centred
  func testBCentredSettingsAreBFaceCentred()
  {
    XCTAssertEqual(SKSpacegroup.spaceGroupData[13].centring, SKSpacegroup.Centring.b_face)
    XCTAssertEqual(SKSpacegroup.spaceGroupData[15].centring, SKSpacegroup.Centring.b_face)

    // every setting's centring agrees with the lattice letter of its Hermann-Mauguin symbol; 38 B settings were
    // stored as primitive. R is left out: in rhombohedral axes an R lattice is primitive.
    let letters: [Character: SKSpacegroup.Centring] = ["P": .primitive, "A": .a_face, "B": .b_face, "C": .c_face, "I": .body, "F": .face]
    let translationCount: [SKSpacegroup.Centring: Int] = [.primitive: 1, .a_face: 2, .b_face: 2, .c_face: 2, .body: 2, .face: 4, .r: 3]
    var bSettings: Int = 0
    for hallNumber in firstHallNumber...lastHallNumber
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      XCTAssertEqual(setting.latticeTranslations.count, translationCount[setting.centring], describe(hallNumber))
      guard let letter: Character = setting.HM.first, let centring: SKSpacegroup.Centring = letters[letter] else { continue }
      XCTAssertEqual(setting.centring, centring, describe(hallNumber))
      if letter == "B" { bSettings += 1 }
    }
    XCTAssertEqual(bSettings, 40)
  }

  // raspa3: stored_inversion_centres_match_the_inversion_operation
  func testStoredInversionCentresMatchTheInversionOperation()
  {
    // inversion through c is the operation (-1, 2c): every centrosymmetric setting must list an operation with the
    // inversion rotation whose translation is twice the stored centre, modulo lattice translations (units of 1/24)
    for hallNumber in firstHallNumber...lastHallNumber
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      let centre: SIMD3<Int32> = setting.inversionCenter
      let operations: [SKSeitzIntegerMatrix] = setting.fullSeitzMatrices.operations
      let centrosymmetric: Bool = operations.contains(where: {$0.rotation == inversion})
      if !centrosymmetric
      {
        XCTAssertEqual(centre, SIMD3<Int32>(0, 0, 0), describe(hallNumber))
        continue
      }
      XCTAssertTrue(setting.pointGroup.centrosymmetric, describe(hallNumber))
      let present: Set<OperationKey> = Set(operations.map{keyOf($0)})
      var found: Bool = false
      for translation in setting.latticeTranslations
      {
        let shifted: SKSeitzIntegerMatrix = SKSeitzIntegerMatrix(rotation: inversion, translation: SIMD3<Int32>(2 * centre.x, 2 * centre.y, 2 * centre.z) &+ translation)
        found = found || present.contains(keyOf(shifted))
      }
      XCTAssertTrue(found, "\(describe(hallNumber)): centre \(centre)")
    }
  }

  // raspa3: database_flags_agree_with_the_operations_and_settings_are_consistent
  func testDatabaseFlagsAgreeWithTheOperationsAndSettingsAreConsistent()
  {
    var schoenfliesOfGroup: [Int: String] = [:]
    for hallNumber in firstHallNumber...lastHallNumber
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      let location: String = describe(hallNumber)
      let operations: [SKSeitzIntegerMatrix] = setting.fullSeitzMatrices.operations
      let lattice: Set<OperationKey> = Set(setting.latticeTranslations.map{keyOf(SKSeitzIntegerMatrix(rotation: SKRotationMatrix.identity, translation: $0))})
      let isLatticeTranslation: (SKSeitzIntegerMatrix) -> Bool = { m in
        return lattice.contains(self.keyOf(SKSeitzIntegerMatrix(rotation: SKRotationMatrix.identity, translation: m.translation)))
      }

      // inversion at the origin: the operation (-1, 0) is listed (P -1 and P m m m said false, three
      // non-centrosymmetric groups said true)
      let inversionAtOrigin: Bool = operations.contains(where: {$0.rotation == inversion && isLatticeTranslation($0)})
      XCTAssertEqual(setting.inversionAtOrigin, inversionAtOrigin, location)

      // symmorphic: every operation's translation is a lattice translation (P -3 1 c and P -3 m 1 were swapped)
      let symmorphic: Bool = operations.allSatisfy(isLatticeTranslation)
      XCTAssertEqual(setting.symmorphicity == .symmorphic, symmorphic, location)

      // the settings of one group share the Schoenflies symbol, which is never empty
      XCTAssertFalse(setting.schoenflies.isEmpty, location)
      if let symbol: String = schoenfliesOfGroup[setting.spaceGroupNumber]
      {
        XCTAssertEqual(symbol, setting.schoenflies, location)
      }
      else
      {
        schoenfliesOfGroup[setting.spaceGroupNumber] = setting.schoenflies
      }

      // the Schoenflies symbol of the setting starts with that of its point group
      XCTAssertEqual(String(setting.schoenflies.prefix(while: {$0 != "^"})), setting.pointGroup.schoenflies, location)

      // a change of basis has a non-zero determinant (seven rhombohedral-axes settings had a zero column)
      XCTAssertNotEqual(setting.transformationMatrix.determinant, 0, location)

      // the asymmetric unit lies within the cell and its images: no bound beyond 1 + 1/4 (three said 2)
      let unit: SKAsymmetricUnit = setting.asymmetricUnit
      for range in [unit.a, unit.b, unit.c]
      {
        XCTAssertLessThanOrEqual(range.1, 60, location)
        XCTAssertGreaterThanOrEqual(range.0, -48, location)
      }
    }
    XCTAssertEqual(SKSpacegroup.spaceGroupData[1].schoenflies, "C1^1")
    XCTAssertEqual(SKSpacegroup.spaceGroupData[2].schoenflies, "Ci^1")
    XCTAssertEqual(SKSpacegroup.spaceGroupData[3].schoenflies, "C2^1")

    // the first Hall number listed for a group is its standard setting (group 228 listed origin choice 1 first),
    // and the lists partition the Hall numbers by space-group number
    var listed: [Int] = []
    for number in 1...230
    {
      guard let hallNumbers: [Int] = SKSpacegroup.spaceGroupHallData[number], let first: Int = hallNumbers.first else
      {
        XCTFail("group \(number)")
        continue
      }
      XCTAssertTrue(SKSpacegroup.spaceGroupData[first].standard, "group \(number)")
      XCTAssertEqual(hallNumbers.filter{SKSpacegroup.spaceGroupData[$0].standard}.count, 1, "group \(number)")
      for hallNumber in hallNumbers
      {
        XCTAssertEqual(SKSpacegroup.spaceGroupData[hallNumber].spaceGroupNumber, number, "Hall \(hallNumber)")
      }
      listed += hallNumbers
    }
    XCTAssertEqual(listed.sorted(), Array(firstHallNumber...lastHallNumber))
  }

  // raspa3: seitz_matrices_without_translation_are_the_distinct_rotations
  func testSeitzMatricesWithoutTranslationAreTheDistinctRotations()
  {
    // P -1 (Hall 2), C 1 2/c 1 (Hall 90) and F d -3 m in both origin choices (Hall 525, 526): the rotation parts,
    // each once and without translation, as many as the order divided by the centring translations. The function
    // used to return the full operations with appended inverted copies for centrosymmetric point groups.
    for hallNumber in [2, 90, 525, 526]
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup(HallNumber: hallNumber).spaceGroupSetting
      let rotations: [SKSeitzIntegerMatrix] = setting.SeitzMatricesWithoutTranslation
      let full: [SKSeitzIntegerMatrix] = setting.fullSeitzMatrices.operations
      XCTAssertEqual(full.count, setting.order, "Hall \(hallNumber)")
      XCTAssertEqual(rotations.count, setting.order / setting.latticeTranslations.count, "Hall \(hallNumber)")
      for i in 0..<rotations.count
      {
        XCTAssertEqual(rotations[i].translation, SIMD3<Int32>(0, 0, 0), "Hall \(hallNumber)")
        for j in (i + 1)..<rotations.count
        {
          XCTAssertFalse(rotations[i].rotation == rotations[j].rotation, "Hall \(hallNumber)")
        }
        XCTAssertTrue(full.contains(where: {$0.rotation == rotations[i].rotation}), "Hall \(hallNumber)")
      }
    }

    // for every setting: the order of the point group
    for hallNumber in firstHallNumber...lastHallNumber
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      XCTAssertEqual(setting.SeitzMatricesWithoutTranslation.count, setting.order / setting.latticeTranslations.count, describe(hallNumber))
    }
  }

  // raspa3: point_group_symbol_element_periods_and_residue_tables (the point-group part)
  func testPointGroupTable()
  {
    // D3h is -6m2, not -6m
    XCTAssertEqual(SKPointGroup.pointGroupData[26].symbol, "-6m2")

    XCTAssertEqual(SKPointGroup.pointGroupData.count, 33)
    for (index, pointGroup) in SKPointGroup.pointGroupData.enumerated()
    {
      XCTAssertEqual(pointGroup.number, index)
    }

    // the rotation types of every setting's operations are those tabulated for its point group
    for hallNumber in firstHallNumber...lastHallNumber
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      var rotations: OrderedSet<SKRotationMatrix> = OrderedSet()
      for operation in setting.SeitzMatricesWithoutTranslation
      {
        rotations.append(operation.rotation)
      }
      let pointGroup: SKPointGroup? = SKPointGroup(pointSymmetry: SKPointSymmetrySet(rotations: rotations))
      XCTAssertEqual(pointGroup?.number, setting.pointGroupNumber, describe(hallNumber))
    }
  }
}
