//
//  SymmetryFixesTests.swift
//  SymmetryKitTests
//
//  Regression tests for the symmetry fixes ported from raspa3 (tests/symmetrykit-tests/niggli_reduction.cpp,
//  cif_symmetry.cpp and the symmetry tests of tests/raspa3-tests/symmetry_structure_fixes.cpp).
//

import XCTest
@testable import SymmetryKit
import MathKit
import simd

typealias SymmetryTestAtom = (fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)

/// The operations of a tabulated setting, as a CIF would list them (translations in fractions of the cell)
func operationsOfSetting(_ hallNumber: Int, noise: Double = 0.0) -> [SKSeitzMatrix]
{
  return SKSpacegroup(HallNumber: hallNumber).spaceGroupSetting.fullSeitzMatrices.operations.map{
    SKSeitzMatrix(rotation: $0.rotation, translation: SIMD3<Double>(Double($0.translation.x) / 24.0 + noise, Double($0.translation.y) / 24.0 + noise, Double($0.translation.z) / 24.0 + noise))}
}

/// The distinct images of a site under the operations of a setting
func orbitOfSetting(_ hallNumber: Int, site: SIMD3<Double>, type: Int = 1, occupancy: Double = 1.0) -> [SymmetryTestAtom]
{
  var atoms: [SymmetryTestAtom] = []
  for m in SKSpacegroup(HallNumber: hallNumber).spaceGroupSetting.fullSeitzMatrices.operations
  {
    let position: SIMD3<Double> = SKSymmetryCell.fractWrapped(m * site)
    if !atoms.contains(where: {
      let d: SIMD3<Double> = $0.fractionalPosition - position
      return length_squared(d - rint(d)) < 1e-12})
    {
      atoms.append((position, type, occupancy))
    }
  }
  return atoms
}

func testCell(_ a: Double, _ b: Double, _ c: Double, _ alpha: Double, _ beta: Double, _ gamma: Double) -> double3x3
{
  let ca: Double = cos(alpha), cb: Double = cos(beta), cg: Double = cos(gamma), sg: Double = sin(gamma)
  let v: Double = sqrt(1.0 - ca * ca - cb * cb - cg * cg + 2.0 * ca * cb * cg)
  return double3x3([SIMD3<Double>(a, 0.0, 0.0), SIMD3<Double>(b * cg, b * sg, 0.0), SIMD3<Double>(c * cb, c * (ca - cb * cg) / sg, c * v / sg)])
}

func latticeOfSetting(_ number: Int) -> double3x3
{
  let pi: Double = Double.pi
  if number <= 2 {return testCell(5.0, 6.0, 7.0, 0.4 * pi, 0.45 * pi, 0.55 * pi)}
  if number <= 15 {return testCell(5.0, 6.0, 7.0, 0.5 * pi, 0.6 * pi, 0.5 * pi)}
  if number <= 74 {return testCell(5.0, 6.0, 7.0, 0.5 * pi, 0.5 * pi, 0.5 * pi)}
  if number <= 142 {return testCell(5.0, 5.0, 7.0, 0.5 * pi, 0.5 * pi, 0.5 * pi)}
  if number <= 194 {return testCell(5.0, 5.0, 7.0, 0.5 * pi, 0.5 * pi, 2.0 * pi / 3.0)}
  return testCell(5.0, 5.0, 5.0, 0.5 * pi, 0.5 * pi, 0.5 * pi)
}

let cubicTestCell: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(0.0, 10.0, 0.0), SIMD3<Double>(0.0, 0.0, 10.0)])


// MARK: niggli_reduction.cpp

class NiggliReductionTests: XCTestCase
{
  let radiansToDegrees: Double = 180.0 / Double.pi

  // An integer, determinant +1 change of basis. Re-expressing a lattice through it yields a different (skewed)
  // presentation of the same lattice, whose Niggli-reduced cell must therefore be identical.
  let unimodularSkew: double3x3 = double3x3([SIMD3<Double>(1.0, 0.0, 0.0), SIMD3<Double>(1.0, 1.0, 0.0), SIMD3<Double>(0.0, 1.0, 1.0)])

  func expectReducedCell(_ input: SKSymmetryCell, _ a: Double, _ b: Double, _ c: Double, _ alphaDegrees: Double, _ betaDegrees: Double, _ gammaDegrees: Double, tolerance: Double = 1.0e-6, line: UInt = #line)
  {
    guard let result = input.computeReducedNiggliCellAndChangeOfBasisMatrix else {XCTFail("no reduced cell", line: line); return}
    let reduced: SKSymmetryCell = result.cell

    XCTAssertEqual(reduced.a, a, accuracy: tolerance, line: line)
    XCTAssertEqual(reduced.b, b, accuracy: tolerance, line: line)
    XCTAssertEqual(reduced.c, c, accuracy: tolerance, line: line)
    XCTAssertEqual(reduced.alpha * radiansToDegrees, alphaDegrees, accuracy: tolerance, line: line)
    XCTAssertEqual(reduced.beta * radiansToDegrees, betaDegrees, accuracy: tolerance, line: line)
    XCTAssertEqual(reduced.gamma * radiansToDegrees, gammaDegrees, accuracy: tolerance, line: line)

    // The returned change-of-basis matrix must map the input lattice onto the reduced cell.
    let reducedLattice: double3x3 = input.unitCell * result.changeOfBasis
    let fromLattice: SKSymmetryCell = SKSymmetryCell(unitCell: reducedLattice)
    XCTAssertEqual(fromLattice.a, reduced.a, accuracy: tolerance, line: line)
    XCTAssertEqual(fromLattice.b, reduced.b, accuracy: tolerance, line: line)
    XCTAssertEqual(fromLattice.c, reduced.c, accuracy: tolerance, line: line)
    XCTAssertEqual(fromLattice.alpha, reduced.alpha, accuracy: tolerance, line: line)
    XCTAssertEqual(fromLattice.beta, reduced.beta, accuracy: tolerance, line: line)
    XCTAssertEqual(fromLattice.gamma, reduced.gamma, accuracy: tolerance, line: line)
  }

  let fcc: double3x3 = double3x3([SIMD3<Double>(0.0, 0.5, 0.5), SIMD3<Double>(0.5, 0.0, 0.5), SIMD3<Double>(0.5, 0.5, 0.0)])
  let bcc: double3x3 = double3x3([SIMD3<Double>(-0.5, 0.5, 0.5), SIMD3<Double>(0.5, -0.5, 0.5), SIMD3<Double>(0.5, 0.5, -0.5)])

  func testSkewedSimpleCubicReducesToCube()
  {
    let cubic: double3x3 = double3x3(1.0)
    expectReducedCell(SKSymmetryCell(unitCell: cubic * unimodularSkew), 1.0, 1.0, 1.0, 90.0, 90.0, 90.0)
  }

  func testSkewedFccReducesToRhombohedral60()
  {
    let edge: Double = sqrt(0.5)
    expectReducedCell(SKSymmetryCell(unitCell: fcc * unimodularSkew), edge, edge, edge, 60.0, 60.0, 60.0)
  }

  func testSkewedBccReducesToRhombohedral109()
  {
    let edge: Double = sqrt(3.0) / 2.0
    let angle: Double = acos(-1.0 / 3.0) * radiansToDegrees
    expectReducedCell(SKSymmetryCell(unitCell: bcc * unimodularSkew), edge, edge, edge, angle, angle, angle)
  }

  func testAlreadyReducedIsIdempotent()
  {
    expectReducedCell(SKSymmetryCell(a: 3.0, b: 4.0, c: 5.0, alpha: 80.0, beta: 85.0, gamma: 88.0), 3.0, 4.0, 5.0, 80.0, 85.0, 88.0)
  }

  // The reduction must be scale invariant: this exercises the relative-tolerance behaviour that the fixed absolute
  // epsilon would otherwise break for large or small cells.
  func testIsScaleInvariant()
  {
    let skewed: double3x3 = fcc * unimodularSkew
    for scale in [1.0e-3, 1.0, 1.0e3]
    {
      let cell: SKSymmetryCell = SKSymmetryCell(unitCell: scale * skewed)
      guard let result = cell.computeReducedNiggliCellAndChangeOfBasisMatrix else {XCTFail("scale \(scale)"); continue}
      let reduced: SKSymmetryCell = result.cell
      XCTAssertEqual(reduced.a, scale * sqrt(0.5), accuracy: 1.0e-9 * scale, "scale \(scale)")
      XCTAssertEqual(reduced.b, scale * sqrt(0.5), accuracy: 1.0e-9 * scale, "scale \(scale)")
      XCTAssertEqual(reduced.c, scale * sqrt(0.5), accuracy: 1.0e-9 * scale, "scale \(scale)")
      XCTAssertEqual(reduced.alpha * radiansToDegrees, 60.0, accuracy: 1.0e-6, "scale \(scale)")
      XCTAssertEqual(reduced.beta * radiansToDegrees, 60.0, accuracy: 1.0e-6, "scale \(scale)")
      XCTAssertEqual(reduced.gamma * radiansToDegrees, 60.0, accuracy: 1.0e-6, "scale \(scale)")
    }
  }

  func testInvariantUnderUnimodularBasisChange()
  {
    guard let reducedPrimitive = SKSymmetryCell(unitCell: bcc).computeReducedNiggliCellAndChangeOfBasisMatrix,
          let reducedSkewed = SKSymmetryCell(unitCell: bcc * unimodularSkew).computeReducedNiggliCellAndChangeOfBasisMatrix else {XCTFail(); return}
    XCTAssertEqual(reducedPrimitive.cell.a, reducedSkewed.cell.a, accuracy: 1.0e-9)
    XCTAssertEqual(reducedPrimitive.cell.b, reducedSkewed.cell.b, accuracy: 1.0e-9)
    XCTAssertEqual(reducedPrimitive.cell.c, reducedSkewed.cell.c, accuracy: 1.0e-9)
    XCTAssertEqual(reducedPrimitive.cell.alpha, reducedSkewed.cell.alpha, accuracy: 1.0e-9)
    XCTAssertEqual(reducedPrimitive.cell.beta, reducedSkewed.cell.beta, accuracy: 1.0e-9)
    XCTAssertEqual(reducedPrimitive.cell.gamma, reducedSkewed.cell.gamma, accuracy: 1.0e-9)
  }
}


// MARK: cif_symmetry.cpp

class CIFSymmetryTests: XCTestCase
{
  func testParsesBasicSymmetryOperation()
  {
    guard let identity = SKSpacegroup.parseCifSymmetryOperation("'+x,+y,+z'") else {XCTFail(); return}
    XCTAssertEqual(identity.rotation, SKRotationMatrix.identity)
    XCTAssertEqual(identity.translation.x, 0.0)
    XCTAssertEqual(identity.translation.y, 0.0)
    XCTAssertEqual(identity.translation.z, 0.0)

    guard let translated = SKSpacegroup.parseCifSymmetryOperation("'+x,1/2+y,1/2+z'") else {XCTFail(); return}
    XCTAssertEqual(translated.translation.x, 0.0)
    XCTAssertEqual(translated.translation.y, 0.5)
    XCTAssertEqual(translated.translation.z, 0.5)
  }

  // (raspa3 reads the 192 operations from testdata/LTN_symmetry.cif; here they are the operations of the setting
  // written out as CIF strings and parsed back)
  func testIdentifiesFd3mFromSymmetryOperationStrings()
  {
    let strings: [String] = SKSpacegroup(HallNumber: 526).spaceGroupSetting.fullSeitzMatrices.operations.map{
      let s = $0.asString
      return "'" + s.0 + "," + s.1 + "," + s.2 + "'"}
    XCTAssertEqual(strings.count, 192)

    var operations: [SKSeitzMatrix] = []
    for string in strings
    {
      guard let operation = SKSpacegroup.parseCifSymmetryOperation(string) else {XCTFail(string); return}
      operations.append(operation)
    }
    let hallNumber: Int? = SKSpacegroup.HallNumberFromSymmetryOperations(operations, lattice: 35.622 * double3x3(1.0), centering: .face, internationalNumber: 227)
    XCTAssertEqual(hallNumber, 526)
    XCTAssertTrue(SKSpacegroup(HallNumber: hallNumber ?? 1).spaceGroupSetting.standard)
  }

  func testCentringFromHMSymbol()
  {
    XCTAssertEqual(SKSpacegroup.centringFromHMString("'F d -3 m'"), .face)
    XCTAssertEqual(SKSpacegroup.centringFromHMString("P 1"), .primitive)
    XCTAssertEqual(SKSpacegroup.centringFromHMString("Ia-3d"), .body)
  }

  // The operations of every setting, as a CIF lists them with translations rounded a little up or down, are read as
  // that setting and not as another setting of the group.
  func testRoundedTranslationsKeepTheSettingOfTheOperations()
  {
    for noise in [0.0, 1.0e-5, -1.0e-5]
    {
      for hallNumber in 1...530
      {
        let setting: SKSpaceGroupSetting = SKSpacegroup(HallNumber: hallNumber).spaceGroupSetting
        guard let found: Int = SKSpacegroup.HallNumberFromSymmetryOperations(operationsOfSetting(hallNumber, noise: noise), lattice: latticeOfSetting(setting.spaceGroupNumber), centering: setting.centring, internationalNumber: setting.spaceGroupNumber, symmetryPrecision: 1.0e-3) else
        {
          XCTFail("Hall number \(hallNumber) not found with noise \(noise)")
          continue
        }
        if found != hallNumber
        {
          // only another name for the same operations
          XCTAssertEqual(Set(SKSpacegroup(HallNumber: found).spaceGroupSetting.fullSeitzMatrices.operations), Set(setting.fullSeitzMatrices.operations), "Hall number \(hallNumber) read as \(found) with noise \(noise)")
        }
      }
    }
  }

  // One operation is P 1 only when it is the identity.
  func testASingleOperationThatIsNotTheIdentityIsNoGroup()
  {
    func hallNumberOf(_ operation: String) -> Int?
    {
      return SKSpacegroup.HallNumberFromSymmetryOperations([SKSpacegroup.parseCifSymmetryOperation(operation)!], lattice: latticeOfSetting(1), centering: .primitive, internationalNumber: nil)
    }
    XCTAssertEqual(hallNumberOf("x,y,z"), 1)
    XCTAssertEqual(hallNumberOf("x+1,y,z"), 1)
    XCTAssertNil(hallNumberOf("-x,-y,-z"))
    XCTAssertNil(hallNumberOf("x,-y,z+1/2"))
    XCTAssertNil(hallNumberOf("x+1/2,y,z"))
  }

  // The H-prefixed symbols of the hexagonal-axes settings are read without spaces as they are with them.
  func testCompactHexagonalAxesSymbols()
  {
    for (compact, spaced) in [("H-3m", "H -3 m"), ("H3m", "H 3 m"), ("H-3c", "H -3 c"), ("H3c", "H 3 c"), ("H32", "H 3 2"), ("H-3", "H -3"), ("H3", "H 3")]
    {
      guard let found: Int = SKSpacegroup.HallNumberFromHMString(compact) else {XCTFail(compact); continue}
      XCTAssertEqual(found, SKSpacegroup.HallNumberFromHMString(spaced), compact)
      XCTAssertEqual(SKSpacegroup(HallNumber: found).spaceGroupSetting.qualifier, "H", compact)
    }
  }

  // What is no symmetry operation is refused, and nothing is thrown.
  func testMalformedSymmetryOperationsAreRefused()
  {
    for expression in ["xx,y,z", "x1/2,y,z", "x,x,x", "x,y,z,", "99999999999/2+x,y,z", "1/99999999999+x,y,z", "x,y", "x,,z", "2x,y,z", "", ",,"]
    {
      XCTAssertNil(SKSpacegroup.parseCifSymmetryOperation(expression), expression)
      XCTAssertThrowsError(try SKCIFSymmetryOperationParser.parse(expression), expression)
    }
    for expression in ["x,y,z", "-x,1/2+y,-z+1/2", "x-y,x,z+0.33333", "'-y, x-y, z+2/3'", "y+3/4,x+1/4,-z+.75"]
    {
      XCTAssertNotNil(SKSpacegroup.parseCifSymmetryOperation(expression), expression)
      XCTAssertNoThrow(try SKCIFSymmetryOperationParser.parse(expression), expression)
    }
    // decimals are read as the twenty-fourths they round
    XCTAssertEqual((try? SKCIFSymmetryOperationParser.parse("x-y,x,z+0.33333"))?.translation, SIMD3<Int32>(0, 0, 8))
  }

  // The refinement of a translation on no atoms is the translation (it was 0 / 0).
  func testRefinedTranslationOnNoAtoms()
  {
    let refined: SIMD3<Double>? = SKSymmetryCell.refinedTranslation(translationVector: SIMD3<Double>(0.25, 0.5, 0.0), rotationMatrix: SKRotationMatrix.identity, atoms: [], unitCell: latticeOfSetting(200), allowPartialOccupancies: false, tolerance: 1.0e-2)
    XCTAssertEqual(refined, SIMD3<Double>(0.25, 0.5, 0.0))
  }

  // An atom that lies just inside the far face of the cell, on a site at the origin, is symmetrized to the origin
  // and not to 1.
  func testSymmetrizedPositionsStayInTheCell()
  {
    let operations: SKIntegerSymmetryOperationSet = SKSpacegroup(HallNumber: 2).spaceGroupSetting.fullSeitzMatrices  // P -1
    let symmetrized = operations.symmetrize(lattice: latticeOfSetting(1), atoms: [(SIMD3<Double>(0.9999, 0.0, 0.0), 1, 1.0), (SIMD3<Double>(0.5, 0.9999, 0.5), 1, 1.0)], symmetryPrecision: 1.0e-2)
    XCTAssertEqual(symmetrized.count, 2)
    for atom in symmetrized
    {
      for coordinate in [atom.fractionalPosition.x, atom.fractionalPosition.y, atom.fractionalPosition.z]
      {
        XCTAssertGreaterThanOrEqual(coordinate, 0.0)
        XCTAssertLessThan(coordinate, 1.0)
      }
    }
    XCTAssertEqual(symmetrized[0].fractionalPosition.x, 0.0)
    XCTAssertEqual(symmetrized[1].fractionalPosition.y, 0.0)
  }

  // Two sites closer than the precision give every operation twice, a translation apart that the precision allows;
  // kept apart by a fixed fractional tolerance in a small cell, the two identities left no point group.
  func testSplitSitesInASmallCellHaveASpaceGroup()
  {
    let lattice: double3x3 = 3.0 * double3x3(1.0)
    let atoms: [SymmetryTestAtom] = [(SIMD3<Double>(0.0, 0.0, 0.0), 1, 0.5), (SIMD3<Double>(0.007, 0.0, 0.0), 2, 0.5)]
    XCTAssertNotNil(SKSpacegroup.SKFindSpaceGroupAtPrecision(unitCell: lattice, atoms: atoms, allowPartialOccupancies: true, symmetryPrecision: 0.05))
  }
}


// MARK: symmetry_structure_fixes.cpp (the symmetry tests)

class SymmetryStructureFixesTests: XCTestCase
{
  // a small deterministic generator (the C++ test uses std::mt19937 with a normal distribution)
  struct Generator
  {
    var state: UInt64
    mutating func uniform() -> Double
    {
      state &+= 0x9E3779B97F4A7C15
      var z: UInt64 = state
      z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
      z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
      z = z ^ (z >> 31)
      return Double(z >> 11) / Double(UInt64(1) << 53)
    }
    mutating func normal(_ sigma: Double) -> Double
    {
      let u1: Double = max(uniform(), 1e-300)
      let u2: Double = uniform()
      return sigma * sqrt(-2.0 * log(u1)) * cos(2.0 * Double.pi * u2)
    }
  }

  func testFindPrimitiveTrimsAtThePrecisionTheGroupWasFoundAt()
  {
    let requested: Double = 0.02

    // a P m -3 m orbit with noise of a quarter of the requested precision, which makes the search shrink its precision
    // and settle on P 1, and a second orbit of the same type displaced from the first by 0.018 with the same noise:
    // distinct at the precision the group was found at, coincident at the requested one. The trim into the primitive
    // cell used the requested precision and merged each pair. Seeds are tried until the shrink lands below the
    // displacement (and, the generator here not being the one of the C++ test, on P 1 rather than a subgroup).
    let displacement: Double = 0.9 * requested
    var atoms: [SymmetryTestAtom] = []
    var foundPrecision: Double? = nil
    var foundHall: Int = 0
    for seed in 1...50
    {
      var rng: Generator = Generator(state: UInt64(seed))
      atoms = []
      for m in SKSpacegroup(HallNumber: 517).spaceGroupSetting.fullSeitzMatrices.operations
      {
        let position: SIMD3<Double> = SKSymmetryCell.fractWrapped(m * SIMD3<Double>(0.12, 0.23, 0.31) + SIMD3<Double>(rng.normal(0.25 * requested / 10.0), rng.normal(0.25 * requested / 10.0), rng.normal(0.25 * requested / 10.0)))
        atoms.append((position, 1, 1.0))
        atoms.append((SKSymmetryCell.fractWrapped(position + SIMD3<Double>(displacement / 10.0, 0.0, 0.0)), 1, 1.0))
      }
      if let found = SKSpacegroup.SKFindSpaceGroupWithPrecision(unitCell: cubicTestCell, atoms: atoms, allowPartialOccupancies: false, symmetryPrecision: requested),
         found.symmetryPrecision < displacement && found.found.atoms.count == atoms.count && found.found.hall == 1
      {
        foundPrecision = found.symmetryPrecision
        foundHall = found.found.hall
        break
      }
    }
    guard let foundPrecision = foundPrecision else {XCTFail("no seed made the search shrink its precision below the displacement"); return}
    XCTAssertEqual(foundHall, 1)

    guard let primitive = SKSpacegroup.SKFindPrimitive(unitCell: cubicTestCell, atoms: atoms, allowPartialOccupancies: false, symmetryPrecision: requested) else {XCTFail(); return}
    // P 1: the primitive cell is the cell itself and holds all 96 atoms
    XCTAssertEqual(abs(primitive.cell.unitCell.determinant), abs(cubicTestCell.determinant), accuracy: 1e-6)
    XCTAssertEqual(primitive.primitiveAtoms.count, atoms.count, "found precision \(foundPrecision)")
  }

  func testSymmetrizeWithoutOperationsLeavesTheAtomsAlone()
  {
    let atoms: [SymmetryTestAtom] = [(SIMD3<Double>(0.1, 0.2, 0.3), 1, 1.0), (SIMD3<Double>(0.6, 0.7, 0.8), 2, 0.5)]

    // an empty set has no operation that maps an atom onto itself; the average over none was 0/0
    let unchanged = SKIntegerSymmetryOperationSet(operations: []).symmetrize(lattice: cubicTestCell, atoms: atoms, symmetryPrecision: 1e-2)
    XCTAssertEqual(unchanged.count, atoms.count)
    for i in 0..<min(atoms.count, unchanged.count)
    {
      XCTAssertFalse(unchanged[i].fractionalPosition.x.isNaN)
      XCTAssertEqual(unchanged[i].fractionalPosition, atoms[i].fractionalPosition)
      XCTAssertEqual(unchanged[i].type, atoms[i].type)
      XCTAssertEqual(unchanged[i].occupancy, atoms[i].occupancy)
    }
    XCTAssertEqual(SKIntegerSymmetryOperationSet(operations: []).symmetrizedPosition(position: SIMD3<Double>(0.1, 0.2, 0.3), lattice: cubicTestCell), SIMD3<Double>(0.1, 0.2, 0.3))

    // with a group the identity always matches, so a general position is returned as it is and a position just off a
    // mirror of P m -3 m is put onto it
    let operations: SKIntegerSymmetryOperationSet = SKSpacegroup(HallNumber: 517).spaceGroupSetting.fullSeitzMatrices
    let general = operations.symmetrize(lattice: cubicTestCell, atoms: [(SIMD3<Double>(0.1, 0.2, 0.3), 1, 1.0)], symmetryPrecision: 1e-2)
    XCTAssertEqual(length(general[0].fractionalPosition - SIMD3<Double>(0.1, 0.2, 0.3)), 0.0, accuracy: 1e-12)
    let onMirror = operations.symmetrize(lattice: cubicTestCell, atoms: [(SIMD3<Double>(0.5004, 0.2, 0.3), 1, 1.0)], symmetryPrecision: 1e-2)
    XCTAssertEqual(onMirror[0].fractionalPosition.x, 0.5, accuracy: 1e-12)
    XCTAssertEqual(onMirror[0].fractionalPosition.y, 0.2, accuracy: 1e-12)
  }

  func testEqualSeitzMatricesHashEqually()
  {
    let a = SKSeitzIntegerMatrix(rotation: SKRotationMatrix.identity, translation: SIMD3<Int32>(1, 2, 3))
    let b = SKSeitzIntegerMatrix(rotation: SKRotationMatrix.identity, translation: SIMD3<Int32>(25, 26, 27))
    XCTAssertEqual(a, b)
    XCTAssertEqual(a.hashValue, b.hashValue)

    // a negative translation (a product with -1 rotation entries) is the same operation as its positive image
    let negative = SKSeitzIntegerMatrix(rotation: SKRotationMatrix.identity, translation: SIMD3<Int32>(-6, -1, 23))
    let positive = SKSeitzIntegerMatrix(rotation: SKRotationMatrix.identity, translation: SIMD3<Int32>(18, 23, -1))
    XCTAssertEqual(negative, positive)
    XCTAssertEqual(negative.hashValue, positive.hashValue)
    XCTAssertEqual(negative.translation.modulo(24), SIMD3<Int32>(18, 23, 23))
    XCTAssertNotEqual(negative, SKSeitzIntegerMatrix(rotation: SKRotationMatrix.identity, translation: SIMD3<Int32>(6, 1, 23)))
  }

  func testOperationSetsOfASettingHoldItsOperationsOnce()
  {
    // the encoding holds all operations of a setting, the inversions included: nothing is appended for a
    // centrosymmetric group (an inverted copy of every operation used to be, with a translation that was not the
    // inversion's)
    for hallNumber in [2, 90, 517, 525, 526]
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup(HallNumber: hallNumber).spaceGroupSetting
      let full: Set<SKSeitzIntegerMatrix> = Set(setting.fullSeitzMatrices.operations)
      XCTAssertEqual(full.count, setting.order, "Hall \(hallNumber)")
      let withInversion: [SKSeitzIntegerMatrix] = SKIntegerSymmetryOperationSet(spaceGroupSetting: setting, centroSymmetric: true).operations
      XCTAssertEqual(withInversion.count, setting.order, "Hall \(hallNumber)")
      XCTAssertEqual(Set(withInversion), full, "Hall \(hallNumber)")
      XCTAssertEqual(Set(SKSeitzIntegerMatrix.SeitzMatrices(encoding: setting.encodedSeitz, centroSymmetric: true, inversionCenter: setting.inversionCenter)), full, "Hall \(hallNumber)")
      // the inversion among the search generators is an operation of the group
      for generator in SKSpacegroup(HallNumber: hallNumber).searchGenerators
      {
        XCTAssertTrue(full.contains(generator), "Hall \(hallNumber)")
      }
    }
  }

  func testSpaceGroupSearchWithoutAtomsFindsNothing()
  {
    XCTAssertNil(SKSpacegroup.SKFindSpaceGroup(unitCell: cubicTestCell, atoms: [], allowPartialOccupancies: false, symmetryPrecision: 1e-2))
    XCTAssertNil(SKSpacegroup.SKFindNiggli(unitCell: cubicTestCell, atoms: [], allowPartialOccupancies: false, symmetryPrecision: 1e-2))
    XCTAssertNil(SKPointGroup.findPointGroup(unitCell: cubicTestCell, atoms: [], allowPartialOccupancies: false, symmetryPrecision: 1e-2))
  }

  func testTriclinicStructuresAreFoundInTheirNiggliCell()
  {
    // a P 1 structure given in a basis that is not reduced (b has a large component along a): the found cell is the
    // Niggli cell of the lattice, the one the triclinic branch changes the basis to
    let unreduced: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(12.0, 11.0, 0.0), SIMD3<Double>(0.5, 1.5, 12.0)])
    let atoms: [SymmetryTestAtom] = [(SIMD3<Double>(0.1, 0.2, 0.3), 1, 1.0), (SIMD3<Double>(0.4, 0.7, 0.9), 2, 1.0), (SIMD3<Double>(0.8, 0.1, 0.6), 3, 1.0)]
    guard let found = SKSpacegroup.SKFindSpaceGroup(unitCell: unreduced, atoms: atoms, allowPartialOccupancies: false, symmetryPrecision: 1e-2) else {XCTFail(); return}
    XCTAssertEqual(found.hall, 1)

    guard let niggli = SKSymmetryCell(unitCell: unreduced).computeReducedNiggliCellAndChangeOfBasisMatrix else {XCTFail(); return}
    let foundLengths: [Double] = [found.cell.a, found.cell.b, found.cell.c].sorted()
    let niggliLengths: [Double] = [niggli.cell.a, niggli.cell.b, niggli.cell.c].sorted()
    for i in 0..<3
    {
      XCTAssertEqual(foundLengths[i], niggliLengths[i], accuracy: 1e-6)
    }
    XCTAssertEqual(abs(found.cell.unitCell.determinant), abs(unreduced.determinant), accuracy: 1e-6)
    XCTAssertLessThan(found.cell.b, length(unreduced[1]))  // reduced: shorter than the b it was given
    XCTAssertEqual(found.atoms.count, 3)
  }

  func testOverlapTestKeepsTheSignsOfTheFractionalDifference()
  {
    // a sheared cell: the Cartesian distance of a fractional difference depends on the relative signs of its components
    let lattice: double3x3 = double3x3([SIMD3<Double>(10.0, -10.0, 0.0), SIMD3<Double>(-10.0, 20.0, 0.0), SIMD3<Double>(0.0, 0.0, 10.0)])
    let precision: Double = 0.15

    // the difference (0.01, -0.99, 0) wraps to (0.01, 0.01, 0), at 0.1 from each other; the absolute value before
    // the wrap gave (0.01, -0.01, 0), at 0.36, and missed the overlap
    let a = SIMD3<Double>(0.5, 0.005, 0.5), b = SIMD3<Double>(0.49, 0.995, 0.5)
    XCTAssertTrue(SKSymmetryCell.isOverlap(a: a, b: b, lattice: lattice, symmetryPrecision: precision))
    // the difference (0.01, -0.01, 0) is at 0.36; the absolute value made it (0.01, 0.01, 0), a false overlap
    let c = SIMD3<Double>(0.5, 0.5, 0.5), d = SIMD3<Double>(0.49, 0.51, 0.5)
    XCTAssertFalse(SKSymmetryCell.isOverlap(a: c, b: d, lattice: lattice, symmetryPrecision: precision))

    // trim merges the first pair and keeps the second
    XCTAssertEqual(SKSymmetryCell.trim(atoms: [(a, 1, 1.0), (b, 1, 1.0)], from: lattice, to: lattice, allowPartialOccupancies: false, symmetryPrecision: precision).count, 1)
    XCTAssertEqual(SKSymmetryCell.trim(atoms: [(c, 1, 1.0), (d, 1, 1.0)], from: lattice, to: lattice, allowPartialOccupancies: false, symmetryPrecision: precision).count, 2)
  }

  func testHCentringAddsTheTwoABPlaneTranslations()
  {
    // the third H-centring shift was (0, 2/3, 1/3), its components shifted by one slot out of the ab-plane
    let identity = SKSymmetryOperationSet(operations: [SKSeitzMatrix(rotation: SKRotationMatrix.identity, translation: SIMD3<Double>(0.0, 0.0, 0.0))])
    let centred = identity.addingCenteringOperations(centering: .h)
    XCTAssertEqual(centred.operations.count, 3)
    let expected: [SIMD3<Double>] = [SIMD3<Double>(0.0, 0.0, 0.0), SIMD3<Double>(2.0 / 3.0, 1.0 / 3.0, 0.0), SIMD3<Double>(1.0 / 3.0, 2.0 / 3.0, 0.0)]
    for i in 0..<min(3, centred.operations.count)
    {
      XCTAssertEqual(length(centred.operations[i].translation - expected[i]), 0.0, accuracy: 1e-12, "shift \(i)")
    }
    let integerCentred = SKIntegerSymmetryOperationSet(operations: [SKSeitzIntegerMatrix(rotation: SKRotationMatrix.identity, translation: SIMD3<Int32>(0, 0, 0))]).addingCenteringOperations(centering: .h)
    XCTAssertEqual(integerCentred.operations.map{$0.translation}, [SIMD3<Int32>(0, 0, 0), SIMD3<Int32>(16, 8, 0), SIMD3<Int32>(8, 16, 0)])
  }

  func testHallNumberSearchRequiresTheOrderAndPrefersTheListedSetting()
  {
    let orthorhombic: double3x3 = double3x3([SIMD3<Double>(5.0, 0.0, 0.0), SIMD3<Double>(0.0, 6.0, 0.0), SIMD3<Double>(0.0, 0.0, 7.0)])

    // P -1 (Hall 2) without an international number: P 1 has no generators and used to match every primitive group
    let pBar1 = operationsOfSetting(2)
    XCTAssertEqual(pBar1.count, 2)
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(pBar1, lattice: cubicTestCell, centering: .primitive), 2)

    // F d -3 m: origin choice 1 (Hall 525) and 2 (Hall 526) differ by an origin shift; the listed one is returned
    let origin1 = operationsOfSetting(525)
    let origin2 = operationsOfSetting(526)
    XCTAssertEqual(origin1.count, 192)
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(origin1, lattice: cubicTestCell, centering: .face), 525)
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(origin2, lattice: cubicTestCell, centering: .face), 526)
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(origin1, lattice: cubicTestCell, centering: .face, internationalNumber: 227), 525)

    // the generators of F d -3 (227's subgroup 203) are among the operations of F d -3 m, but the order differs
    XCTAssertNil(SKSpacegroup.HallNumberFromSymmetryOperations(origin2, lattice: cubicTestCell, centering: .face, internationalNumber: 203))

    // P b n m (Hall 294) is P n m a (Hall 292, standard) in another axis setting: the listed setting is returned
    let pbnm = operationsOfSetting(294)
    XCTAssertEqual(pbnm.count, 8)
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(pbnm, lattice: orthorhombic, centering: .primitive), 294)
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(pbnm, lattice: orthorhombic, centering: .primitive, internationalNumber: 62), 294)
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(operationsOfSetting(292), lattice: orthorhombic, centering: .primitive), 292)
  }

  func testMonoclinicChangeOfBasisRelabelsCAndICentrings()
  {
    // space group 5: C 1 2 1 (Hall 9, C-centred) and I 1 2 1 (Hall 11, I-centred) are the same group in two of the
    // monoclinic bases; the centring of a transformed setting used to stay C or I, so neither matched the other
    let cCentred = operationsOfSetting(9)
    let iCentred = operationsOfSetting(11)
    XCTAssertEqual(cCentred.count, 4)
    XCTAssertEqual(iCentred.count, 4)
    let bases = SKRotationalChangeOfBasis.changeOfMonoclinicCentering
    func shift(_ hall: Int, _ centring: SKSpacegroup.Centring, _ basis: SKRotationalChangeOfBasis, _ operations: [SKSeitzMatrix]) -> SIMD3<Double>?
    {
      return (try? SKSpacegroup.getOriginShift(HallNumber: hall, centering: centring, changeOfBasis: basis, seitzMatrices: operations, symmetryPrecision: 1e-2)) ?? nil
    }

    XCTAssertNil(shift(9, .body, SKRotationalChangeOfBasis.identity, iCentred))
    XCTAssertTrue(bases.contains(where: {shift(9, .body, $0, iCentred) != nil}))
    XCTAssertTrue(bases.contains(where: {shift(11, .c_face, $0, cCentred) != nil}))

    // each setting is still identified as listed
    let monoclinic: double3x3 = double3x3([SIMD3<Double>(5.0, 0.0, 0.0), SIMD3<Double>(0.0, 6.0, 0.0), SIMD3<Double>(-1.5, 0.0, 7.0)])
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(iCentred, lattice: monoclinic, centering: .body, internationalNumber: 5), 11)
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(cCentred, lattice: monoclinic, centering: .c_face, internationalNumber: 5), 9)
  }

  func testLatticeTranslationAndInversionCentreStringsAreInTwentyFourths()
  {
    XCTAssertEqual(SKSpacegroup.LatticeTranslationStrings(HallNumber: 526), ["(0,0,0)", "(0,1/2,1/2)", "(1/2,0,1/2)", "(1/2,1/2,0)"])
    XCTAssertEqual(SKSpacegroup.LatticeTranslationStrings(HallNumber: 436), ["(0,0,0)", "(2/3,1/3,1/3)", "(1/3,2/3,2/3)", ""])
    XCTAssertEqual(SKSpacegroup.InversionCenterString(HallNumber: 525), "(1/8,1/8,1/8)")
    XCTAssertEqual(SKSpacegroup.InversionCenterString(HallNumber: 526), "(0,0,0)")
  }

  func testAsymmetricUnitBoundsAreOpenAtOneAndMayLieBelowMinusOneHalf()
  {
    // bounds in 1/48 with an odd value for an open boundary: {24, 49} is [1/2, 1); 49 used to be read as 49/48
    let upperHalf = SKAsymmetricUnit(a: (24, 49), b: (0, 24), c: (0, 24))
    XCTAssertTrue(upperHalf.contains(SIMD3<Double>(0.5, 0.1, 0.1)))
    XCTAssertTrue(upperHalf.contains(SIMD3<Double>(0.999, 0.1, 0.1)))
    XCTAssertFalse(upperHalf.contains(SIMD3<Double>(1.0, 0.1, 0.1)))
    XCTAssertFalse(upperHalf.contains(SIMD3<Double>(0.0, 0.1, 0.1)))
    XCTAssertFalse(upperHalf.contains(SIMD3<Double>(0.49, 0.1, 0.1)))

    // {-48, 0} is [-1, 0], the whole cell: points whose image lies below -1/2 used to be rejected
    let wholeCell = SKAsymmetricUnit(a: (-48, 0), b: (0, 24), c: (0, 24))
    for x in [0.1, 0.25, 0.5, 0.75, -0.75, 1.3]
    {
      XCTAssertTrue(wholeCell.contains(SIMD3<Double>(x, 0.1, 0.1)), "\(x)")
    }

    // {-32, 8} is [-2/3, 1/6]
    let skewed = SKAsymmetricUnit(a: (-32, 8), b: (0, 24), c: (0, 24))
    XCTAssertTrue(skewed.contains(SIMD3<Double>(0.5, 0.1, 0.1)))   // image -1/2
    XCTAssertTrue(skewed.contains(SIMD3<Double>(0.4, 0.1, 0.1)))   // image -0.6
    XCTAssertTrue(skewed.contains(SIMD3<Double>(0.1, 0.1, 0.1)))   // itself
    XCTAssertFalse(skewed.contains(SIMD3<Double>(0.3, 0.1, 0.1)))  // 0.3 > 1/6 and -0.7 < -2/3
    XCTAssertFalse(skewed.contains(SIMD3<Double>(0.2, 0.1, 0.1)))
  }

  func testFoundSpaceGroupCarriesItsChangeOfBasisAndWrappedAtoms()
  {
    // P m -3 m from one atom at the origin, and P a -3 (the special case of the search) from its 8c site (x, x, x)
    for number in [221, 205]
    {
      let hallNumber: Int = SKSpacegroup.HallNumberFromSpaceGroupNumber(number)!
      let site: SIMD3<Double> = number == 221 ? SIMD3<Double>(0.0, 0.0, 0.0) : SIMD3<Double>(0.1, 0.1, 0.1)
      guard let found = SKSpacegroup.SKFindSpaceGroup(unitCell: cubicTestCell, atoms: orbitOfSetting(hallNumber, site: site), allowPartialOccupancies: false, symmetryPrecision: 1e-2) else {XCTFail("\(number)"); continue}
      XCTAssertEqual(SKSpacegroup(HallNumber: found.hall).spaceGroupSetting.spaceGroupNumber, number)
      // a change of basis is a rotation with an inverse
      XCTAssertEqual(found.changeOfBasis.rotationMatrix * found.changeOfBasis.inverseRotationMatrix, SKRotationMatrix.identity, "\(number)")
      for atom in found.atoms
      {
        let p: SIMD3<Double> = atom.fractionalPosition
        XCTAssertTrue(p.x >= -1e-2 && p.x < 1.0 + 1e-2 && p.y >= -1e-2 && p.y < 1.0 + 1e-2 && p.z >= -1e-2 && p.z < 1.0 + 1e-2, "\(number) \(p)")
      }
    }
  }

  func testLatticeSymmetryCountsFollowTheMetric()
  {
    // the holohedry of each lattice at a precision of 1e-2: cubic 48, tetragonal 16, orthorhombic 8, triclinic 2
    let tetragonal: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(0.0, 10.0, 0.0), SIMD3<Double>(0.0, 0.0, 12.0)])
    let orthorhombic: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(0.0, 11.0, 0.0), SIMD3<Double>(0.0, 0.0, 12.0)])
    let triclinic: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(1.0, 11.0, 0.0), SIMD3<Double>(0.5, 1.5, 12.0)])
    XCTAssertEqual(SKSymmetryCell.findLatticeSymmetry(unitCell: cubicTestCell, symmetryPrecision: 1e-2).rotations.count, 48)
    XCTAssertEqual(SKSymmetryCell.findLatticeSymmetry(unitCell: tetragonal, symmetryPrecision: 1e-2).rotations.count, 16)
    XCTAssertEqual(SKSymmetryCell.findLatticeSymmetry(unitCell: orthorhombic, symmetryPrecision: 1e-2).rotations.count, 8)
    XCTAssertEqual(SKSymmetryCell.findLatticeSymmetry(unitCell: triclinic, symmetryPrecision: 1e-2).rotations.count, 2)
  }

  func testSmallestPrimitiveCellOfLeftHandedAndSmallCells()
  {
    // a 2 x 1 x 1 supercell of a simple cubic lattice: two atoms, the primitive cell has half the volume
    let atoms: [SymmetryTestAtom] = [(SIMD3<Double>(0.0, 0.0, 0.0), 1, 1.0), (SIMD3<Double>(0.5, 0.0, 0.0), 1, 1.0)]

    // left-handed basis (negative determinant): the signed volume made every candidate "larger" than the minimum
    let leftHanded: double3x3 = double3x3([SIMD3<Double>(20.0, 0.0, 0.0), SIMD3<Double>(0.0, 10.0, 0.0), SIMD3<Double>(0.0, 0.0, -10.0)])
    XCTAssertEqual(abs(SKSymmetryCell.findSmallestPrimitiveCell(reducedAtoms: atoms, atoms: atoms, unitCell: leftHanded, allowPartialOccupancies: false, symmetryPrecision: 1e-2).determinant), 1000.0, accuracy: 1e-6)

    // a cell of two cubic Angstrom: the primitive cell of one cubic Angstrom fell under the absolute threshold of one
    let small: double3x3 = double3x3([SIMD3<Double>(2.0, 0.0, 0.0), SIMD3<Double>(0.0, 1.0, 0.0), SIMD3<Double>(0.0, 0.0, 1.0)])
    XCTAssertEqual(abs(SKSymmetryCell.findSmallestPrimitiveCell(reducedAtoms: atoms, atoms: atoms, unitCell: small, allowPartialOccupancies: false, symmetryPrecision: 1e-2).determinant), 1.0, accuracy: 1e-9)

    // the ordinary case is unchanged
    let cell: double3x3 = double3x3([SIMD3<Double>(20.0, 0.0, 0.0), SIMD3<Double>(0.0, 10.0, 0.0), SIMD3<Double>(0.0, 0.0, 10.0)])
    XCTAssertEqual(abs(SKSymmetryCell.findSmallestPrimitiveCell(reducedAtoms: atoms, atoms: atoms, unitCell: cell, allowPartialOccupancies: false, symmetryPrecision: 1e-2).determinant), 1000.0, accuracy: 1e-6)
  }

  func testCellAnglesOfCollinearAxesAreNotNaN()
  {
    // round-off can put the cosine a little beyond +-1 for (nearly) collinear axes, where acos gives NaN
    let v: SIMD3<Double> = SIMD3<Double>(0.1, 0.2, 0.3)
    let collinear: double3x3 = double3x3([v, 3.0 * v, SIMD3<Double>(0.0, 0.0, 1.0)])
    let cell = SKSymmetryCell(unitCell: collinear)
    XCTAssertFalse(cell.alpha.isNaN || cell.beta.isNaN || cell.gamma.isNaN)
    XCTAssertEqual(cell.gamma, 0.0, accuracy: 1e-6)
    let metricCell = SKSymmetryCell(metricTensor: collinear.transpose * collinear)
    XCTAssertFalse(metricCell.alpha.isNaN || metricCell.beta.isNaN || metricCell.gamma.isNaN)
    XCTAssertFalse(cell.volume.isNaN)
  }

  func testDelaunayReductionSortsNearEqualLengthsSafely()
  {
    // a cubic cell: all seven candidate vectors have the same length up to rounding
    guard let reducedCubic = SKSymmetryCell.computeDelaunayReducedCell(unitCell: cubicTestCell, symmetryPrecision: 1e-2) else {XCTFail(); return}
    XCTAssertEqual(reducedCubic.determinant, 1000.0, accuracy: 1e-9)
    for i in 0..<3
    {
      XCTAssertEqual(length(reducedCubic[i]), 10.0, accuracy: 1e-9)
    }

    // a skewed cell reduces to one of the same volume whose edges are no longer than the originals
    let skewed: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(9.0, 1.0, 0.0), SIMD3<Double>(0.0, 0.0, 10.0)])
    guard let reducedSkewed = SKSymmetryCell.computeDelaunayReducedCell(unitCell: skewed, symmetryPrecision: 1e-2) else {XCTFail(); return}
    XCTAssertEqual(abs(reducedSkewed.determinant), 100.0, accuracy: 1e-9)
    for i in 0..<3
    {
      XCTAssertLessThanOrEqual(length(reducedSkewed[i]), 10.0 + 1e-9)
    }

    // the two-dimensional reduction (the b axis kept) of the same cell
    guard let reduced2D = SKSymmetryCell.computeDelaunayReducedCell2D(unitCell: cubicTestCell, symmetryPrecision: 1e-2) else {XCTFail(); return}
    XCTAssertEqual(abs(reduced2D.determinant), 1000.0, accuracy: 1e-9)

    // lengths in steps smaller than the tolerance: sorted by group, the vectors of a group in the order given
    let vectors: [SIMD3<Double>] = [SIMD3<Double>(2.0, 0, 0), SIMD3<Double>(0, 1.0 + 0.8e-10, 0), SIMD3<Double>(0, 0, 1.0 + 0.4e-10), SIMD3<Double>(1.0, 0, 0)]
    let sorted = SKSymmetryCell.sortedByLengthWithinTolerance(vectors)
    XCTAssertEqual(sorted, [vectors[1], vectors[2], vectors[3], vectors[0]])
  }

  func testOrthogonalAxisDirectionsOfLowRotationOrdersTerminate()
  {
    let r_2_100 = SKRotationMatrix([SIMD3<Int32>(1, 0, 0), SIMD3<Int32>(0, -1, 0), SIMD3<Int32>(0, 0, -1)])
    // orders zero and one sum no further powers of the rotation, so the identity alone annihilates no axis
    XCTAssertTrue(r_2_100.orthogonalToAxisDirection(rotationOrder: 0).isEmpty)
    XCTAssertTrue(r_2_100.orthogonalToAxisDirection(rotationOrder: 1).isEmpty)

    // for the two-fold rotation about x the axes annihilated by 1 + R are the directions perpendicular to x
    let perpendicular = r_2_100.orthogonalToAxisDirection(rotationOrder: 2)
    XCTAssertFalse(perpendicular.isEmpty)
    for axis in perpendicular
    {
      XCTAssertEqual(axis.x, 0)
    }
  }

  func testRotationAxisOfImproperRotations()
  {
    // the axis of a rotoinversion or a mirror is that of its proper rotation
    let r_4_001 = SKRotationMatrix([SIMD3<Int32>(0, 1, 0), SIMD3<Int32>(-1, 0, 0), SIMD3<Int32>(0, 0, 1)])
    XCTAssertEqual(r_4_001.rotationAxis, SIMD3<Int32>(0, 0, 1))
    XCTAssertEqual((-r_4_001).rotationAxis, SIMD3<Int32>(0, 0, 1))
    let mirrorZ = SKRotationMatrix([SIMD3<Int32>(1, 0, 0), SIMD3<Int32>(0, 1, 0), SIMD3<Int32>(0, 0, -1)])
    XCTAssertEqual(mirrorZ.rotationAxis, SIMD3<Int32>(0, 0, 1))
  }

  func testCentringOfASkewedBasis()
  {
    let pointGroup = SKPointGroup(number: 5)
    // the A-centred basis with the columns (0, 1, 0), (1, 1, 0), (1, 1, 2), which the row tests took for body centred
    XCTAssertEqual(pointGroup.computeCentering(of: SKTransformationMatrix([SIMD3<Int32>(0, 1, 0), SIMD3<Int32>(1, 1, 0), SIMD3<Int32>(1, 1, 2)])), .a_face)
    XCTAssertEqual(pointGroup.computeCentering(of: SKTransformationMatrix.primitiveToACentered), .a_face)
    XCTAssertEqual(pointGroup.computeCentering(of: SKTransformationMatrix.primitiveToBCentered), .b_face)
    XCTAssertEqual(pointGroup.computeCentering(of: SKTransformationMatrix.primitiveToCCentered), .c_face)
    XCTAssertEqual(pointGroup.computeCentering(of: SKTransformationMatrix.primitiveToBodyCentered), .body)
    XCTAssertEqual(pointGroup.computeCentering(of: SKTransformationMatrix.primitiveToFaceCentered), .face)
    XCTAssertEqual(pointGroup.computeCentering(of: SKTransformationMatrix.identity), .primitive)
    // a basis that doubles a single axis is no centring
    XCTAssertEqual(pointGroup.computeCentering(of: SKTransformationMatrix([SIMD3<Int32>(2, 0, 0), SIMD3<Int32>(0, 1, 0), SIMD3<Int32>(0, 0, 1)])), SKSpacegroup.Centring.none)
  }

  func testSpaceGroupSymbolsMatchWithTheirSpacesRemoved()
  {
    for hallNumber in [9, 81, 526]
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      for (symbol, isHall) in [(setting.HM, false), (setting.Hall, true)]
      {
        let lookup: (String) -> Int? = isHall ? SKSpacegroup.HallNumber : SKSpacegroup.HallNumberFromHMString
        let stripped: String = symbol.replacingOccurrences(of: " ", with: "")
        XCTAssertNotEqual(stripped, symbol)
        let found: Int? = lookup(symbol)
        XCTAssertNotNil(found, symbol)
        XCTAssertEqual(lookup(stripped), found, stripped)
      }
    }
    XCTAssertNil(SKSpacegroup.HallNumberFromHMString("not a symbol"))
    XCTAssertNil(SKSpacegroup(H_M: "not a symbol"))
    XCTAssertEqual(SKSpacegroup(H_M: "Fm-3m")?.spaceGroupSetting.spaceGroupNumber, 225)
    XCTAssertEqual(SKSpacegroup(Hall: "' P 1'")?.spaceGroupSetting.number, 1)
    XCTAssertEqual(SKSpacegroup().spaceGroupSetting.number, 1)
  }

  func testCifSymmetryOperationsAcceptDecimalTranslations()
  {
    guard let decimal = SKSpacegroup.parseCifSymmetryOperation("0.5+x, 0.25+y, -z+0.75") else {XCTFail(); return}
    XCTAssertEqual(decimal.translation, SIMD3<Double>(0.5, 0.25, 0.75))
    XCTAssertEqual(decimal.rotation[2][2], -1)

    guard let third = SKSpacegroup.parseCifSymmetryOperation("0.33333+x, .5+y, z") else {XCTFail(); return}
    XCTAssertEqual(third.translation.x, 1.0 / 3.0, accuracy: 1e-5)
    XCTAssertEqual(third.translation.y, 0.5)

    // fractions and integers still parse, and a lone '.' does not
    guard let fraction = SKSpacegroup.parseCifSymmetryOperation("x+1/2, y-1, z") else {XCTFail(); return}
    XCTAssertEqual(fraction.translation.x, 0.5)
    XCTAssertEqual(fraction.translation.y, -1.0)
    XCTAssertNil(SKSpacegroup.parseCifSymmetryOperation("x+., y, z"))
  }

  func testAsymmetricAtomsLieInTheUnit()
  {
    let hallNumber: Int = SKSpacegroup.HallNumberFromSpaceGroupNumber(221)!  // P m -3 m
    let setting: SKSpaceGroupSetting = SKSpacegroup(HallNumber: hallNumber).spaceGroupSetting
    let integerSet: SKIntegerSymmetryOperationSet = setting.fullSeitzMatrices
    XCTAssertEqual(integerSet.operations.count, setting.order)

    // the orbit of (0.9, 0.9, 0.9) in P m -3 m is one asymmetric atom; its representative is moved into the
    // asymmetric unit of the setting
    let atoms: [SymmetryTestAtom] = orbitOfSetting(hallNumber, site: SIMD3<Double>(0.9, 0.9, 0.9))
    XCTAssertEqual(atoms.count, 8)
    for asymmetric in [integerSet.asymmetricAtoms(asymmetricUnit: setting.asymmetricUnit, atoms: atoms, lattice: cubicTestCell, allowPartialOccupancies: false, symmetryPrecision: 1e-2),
                       integerSet.asymmetricAtoms(HallNumber: hallNumber, atoms: atoms, lattice: cubicTestCell, allowPartialOccupancies: false, symmetryPrecision: 1e-2)]
    {
      XCTAssertEqual(asymmetric.count, 1)
      guard let first = asymmetric.first else {continue}
      XCTAssertTrue(setting.asymmetricUnit.contains(first.fractionalPosition))
      XCTAssertEqual(length(first.fractionalPosition - SIMD3<Double>(0.1, 0.1, 0.1)), 0.0, accuracy: 1e-12)
    }
    // a Hall number beyond the table has no unit to move the representatives into
    XCTAssertEqual(integerSet.asymmetricAtoms(HallNumber: 531, atoms: atoms, lattice: cubicTestCell, allowPartialOccupancies: false, symmetryPrecision: 1e-2).count, 1)
  }

  func testHermannMauguinLookupHonoursSettingQualifiers()
  {
    XCTAssertEqual(SKSpacegroup.HallNumberFromHMString("F d -3 m :2"), 526)
    XCTAssertEqual(SKSpacegroup.HallNumberFromHMString("F d -3 m :1"), 525)
    XCTAssertEqual(SKSpacegroup.HallNumberFromHMString("Fd-3m:1"), 525)
    XCTAssertEqual(SKSpacegroup.HallNumberFromHMString("'F d -3 m :1'"), 525)
    XCTAssertEqual(SKSpacegroup.HallNumberFromHMString("F d -3 m"), 526)
    XCTAssertEqual(SKSpacegroup.HallNumberFromHMString("R -3 m :R"), 459)
    XCTAssertEqual(SKSpacegroup.HallNumberFromHMString("R -3 m :H"), 458)
    XCTAssertEqual(SKSpacegroup.HallNumberFromHMString("R -3 m"), 458)
    XCTAssertNil(SKSpacegroup.HallNumberFromHMString("F d -3 m :3"))
    // an axis-setting qualifier selects that setting: P b n m is P n m a in the "cab" setting (Hall 294)
    XCTAssertEqual(SKSpacegroup.HallNumberFromHMString("P b n m :cab"), 294)
    XCTAssertEqual(SKSpacegroup.HallNumberFromHMString("P b n m"), 294)
    XCTAssertEqual(SKSpacegroup(H_M: "F d -3 m :1")?.spaceGroupSetting.number, 525)
  }

  func testCentringFromSymbolFollowsTheDatabaseForRhombohedralSettings()
  {
    XCTAssertEqual(SKSpacegroup.centringFromHMString("R -3 m"), .r)
    XCTAssertEqual(SKSpacegroup.centringFromHMString("R -3 m :H"), .r)
    XCTAssertEqual(SKSpacegroup.centringFromHMString("'R -3 m :R'"), .primitive)
    XCTAssertEqual(SKSpacegroup.centringFromHMString("H -3 m"), .r)
    XCTAssertEqual(SKSpacegroup.centringFromHMString("F d -3 m :2"), .face)
    for hallNumber in [434, 437, 445, 451, 453, 459, 461]
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      XCTAssertEqual(SKSpacegroup.centringFromHMString(setting.HM + " :" + setting.qualifier), setting.centring, "\(hallNumber)")
    }

    // so that the operations of R -3 m on rhombohedral axes are identified with the centring the symbol gives
    let rhombohedral: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(-5.0, 8.66, 0.0), SIMD3<Double>(0.0, 0.0, 10.0)])
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(operationsOfSetting(459), lattice: rhombohedral, centering: SKSpacegroup.centringFromHMString("R -3 m :R"), internationalNumber: 166), 459)
  }

  func testHexagonalCentringTransformationsKeepTheCAxis()
  {
    XCTAssertEqual(SKTransformationMatrix.primitiveToHexagonal.determinant, 3)
    let product: double3x3 = SKTransformationMatrix.hexagonalToPrimitive * SKTransformationMatrix.primitiveToHexagonal
    for i in 0..<3
    {
      for j in 0..<3
      {
        XCTAssertEqual(product[i][j], i == j ? 1.0 : 0.0, accuracy: 1e-12)
      }
    }
    XCTAssertEqual(SKTransformationMatrix.hexagonalToPrimitive.determinant, 1.0 / 3.0, accuracy: 1e-12)
  }

  func testReverseHexagonalCellIsThreeRhombohedralCells()
  {
    XCTAssertEqual(SKTransformationMatrix.rhombohedralHexagonalToReverse.determinant, 3)
    XCTAssertEqual(SKTransformationMatrix.rhombohedralReverseToPrimitive.determinant, 1.0 / 3.0, accuracy: 1e-12)
    let product: double3x3 = SKTransformationMatrix.rhombohedralReverseToPrimitive * SKTransformationMatrix.rhombohedralHexagonalToReverse
    for i in 0..<3
    {
      for j in 0..<3
      {
        XCTAssertEqual(product[i][j], i == j ? 1.0 : 0.0, accuracy: 1e-12)
      }
    }

    // a rhombohedral cell (a = 5, alpha = 70 degrees) taken to the hexagonal cell: a_H = b_H at 120 degrees, c_H
    // perpendicular to both, three times the volume
    let alpha: Double = 70.0 * Double.pi / 180.0
    let a: Double = 5.0
    let aR = SIMD3<Double>(a, 0.0, 0.0)
    let bR = SIMD3<Double>(a * cos(alpha), a * sin(alpha), 0.0)
    let cx: Double = a * cos(alpha)
    let cy: Double = a * (cos(alpha) - cos(alpha) * cos(alpha)) / sin(alpha)
    let cR = SIMD3<Double>(cx, cy, sqrt(a * a - cx * cx - cy * cy))
    let rhombohedral: double3x3 = double3x3([aR, bR, cR])
    let hexagonal: double3x3 = rhombohedral * SKTransformationMatrix.rhombohedralHexagonalToReverse
    XCTAssertEqual(length(hexagonal[0]), length(hexagonal[1]), accuracy: 1e-12)
    XCTAssertEqual(dot(hexagonal[0], hexagonal[1]), -0.5 * length_squared(hexagonal[0]), accuracy: 1e-10)
    XCTAssertEqual(dot(hexagonal[0], hexagonal[2]), 0.0, accuracy: 1e-10)
    XCTAssertEqual(dot(hexagonal[1], hexagonal[2]), 0.0, accuracy: 1e-10)
    XCTAssertEqual(hexagonal.determinant, 3.0 * rhombohedral.determinant, accuracy: 1e-10)

    // and it is the reverse setting: a_R sits at (1/3, 2/3, 1/3) of the hexagonal cell
    let aRInHexagonal: SIMD3<Double> = hexagonal.inverse * aR
    XCTAssertEqual(length(aRInHexagonal - SIMD3<Double>(1.0 / 3.0, 2.0 / 3.0, 1.0 / 3.0)), 0.0, accuracy: 1e-12)
  }

  func testNiggliCellSearchIdentifiesCentredGroupsAndAShortPrincipalAxis()
  {
    // F d -3 m from its 8a site (origin choice 2): a centred group, which the former direct match of the primitive
    // Niggli cell against primitive settings could not reach
    let diamond: [SymmetryTestAtom] = orbitOfSetting(526, site: SIMD3<Double>(0.125, 0.125, 0.125))
    XCTAssertEqual(diamond.count, 8)
    guard let fcc = SKSpacegroup.SKFindNiggli(unitCell: cubicTestCell, atoms: diamond, allowPartialOccupancies: false, symmetryPrecision: 1e-2) else {XCTFail(); return}
    XCTAssertEqual(SKSpacegroup(HallNumber: fcc.HallNumber).spaceGroupSetting.spaceGroupNumber, 227)
    XCTAssertEqual(fcc.asymmetricAtoms.count, 1)

    // one atom in a tetragonal cell whose c axis is the shortest: P 4/m m m, with the Niggli order putting the
    // four-fold axis first rather than third
    let tetragonal: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(0.0, 10.0, 0.0), SIMD3<Double>(0.0, 0.0, 6.0)])
    guard let primitive = SKSpacegroup.SKFindNiggli(unitCell: tetragonal, atoms: [(SIMD3<Double>(0.0, 0.0, 0.0), 1, 1.0)], allowPartialOccupancies: false, symmetryPrecision: 1e-2) else {XCTFail(); return}
    XCTAssertEqual(SKSpacegroup(HallNumber: primitive.HallNumber).spaceGroupSetting.spaceGroupNumber, 123)
    XCTAssertEqual(primitive.cell.c, 6.0, accuracy: 1e-9)
  }

  func testSymmetryOperationsInAReverseOrPermutedSettingAreIdentified()
  {
    // R -3 m on hexagonal axes (Hall 458) with its operations rewritten in the reverse setting, a rotation by 180
    // degrees about c; the matcher tried the identity basis only for trigonal groups and found nothing
    let obverse = operationsOfSetting(458)
    let reverse = SKSymmetryOperationSet(operations: obverse).changedBasis(transformationMatrix: SKTransformationMatrix([SIMD3<Int32>(-1, 0, 0), SIMD3<Int32>(0, -1, 0), SIMD3<Int32>(0, 0, 1)])).operations
    let hexagonal: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(-5.0, 8.6602540378, 0.0), SIMD3<Double>(0.0, 0.0, 12.0)])
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(obverse, lattice: hexagonal, centering: .r, internationalNumber: 166), 458)
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(reverse, lattice: hexagonal, centering: .r, internationalNumber: 166), 458)

    // P 4/m m m with its four-fold axis along a instead of c
    let p4mmm: Int = SKSpacegroup.HallNumberFromSpaceGroupNumber(123)!
    let permuted = SKSymmetryOperationSet(operations: operationsOfSetting(p4mmm)).changedBasis(transformationMatrix: SKTransformationMatrix([SIMD3<Int32>(0, 1, 0), SIMD3<Int32>(0, 0, 1), SIMD3<Int32>(1, 0, 0)])).operations
    let tetragonal: double3x3 = double3x3([SIMD3<Double>(6.0, 0.0, 0.0), SIMD3<Double>(0.0, 10.0, 0.0), SIMD3<Double>(0.0, 0.0, 10.0)])
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(permuted, lattice: tetragonal, centering: .primitive, internationalNumber: 123), p4mmm)
    XCTAssertEqual(SKSpacegroup.HallNumberFromSymmetryOperations(permuted, lattice: tetragonal, centering: .primitive), p4mmm)
  }

  func testPartialOccupanciesKeepEveryElementOnASharedSite()
  {
    // two elements sharing one site (substitutional disorder): the primitive cell keeps both
    let shared: [SymmetryTestAtom] = [(SIMD3<Double>(0.25, 0.25, 0.25), 1, 0.5), (SIMD3<Double>(0.25, 0.25, 0.25), 2, 0.5)]
    XCTAssertEqual(SKSymmetryCell.trim(atoms: shared, from: cubicTestCell, to: cubicTestCell, allowPartialOccupancies: true, symmetryPrecision: 1e-2).count, 2)
    XCTAssertEqual(SKSymmetryCell.trim(atoms: shared, from: cubicTestCell, to: cubicTestCell, allowPartialOccupancies: false, symmetryPrecision: 1e-2).count, 2)
    // a lattice translation copy of the same type is still trimmed away
    let copies: [SymmetryTestAtom] = [(SIMD3<Double>(0.25, 0.25, 0.25), 1, 1.0), (SIMD3<Double>(0.75, 0.25, 0.25), 1, 1.0)]
    let halved: double3x3 = double3x3([SIMD3<Double>(5.0, 0.0, 0.0), SIMD3<Double>(0.0, 10.0, 0.0), SIMD3<Double>(0.0, 0.0, 10.0)])
    XCTAssertEqual(SKSymmetryCell.trim(atoms: copies, from: cubicTestCell, to: halved, allowPartialOccupancies: true, symmetryPrecision: 1e-2).count, 1)

    // two elements related by the inversion of P m -3 m: one asymmetric atom per element
    let setting: SKSpaceGroupSetting = SKSpacegroup(number: 221)!.spaceGroupSetting
    let operations: SKIntegerSymmetryOperationSet = setting.fullSeitzMatrices
    let related: [SymmetryTestAtom] = [(SIMD3<Double>(0.1, 0.1, 0.1), 1, 0.5), (SIMD3<Double>(0.9, 0.9, 0.9), 2, 0.5)]
    for allowPartialOccupancies in [true, false]
    {
      let asymmetric = operations.asymmetricAtoms(asymmetricUnit: setting.asymmetricUnit, atoms: related, lattice: cubicTestCell, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: 1e-2)
      XCTAssertEqual(asymmetric.map{$0.type}, [1, 2])
    }
    // the same element on both sites is one orbit
    let sameType: [SymmetryTestAtom] = [(SIMD3<Double>(0.1, 0.1, 0.1), 1, 1.0), (SIMD3<Double>(0.9, 0.9, 0.9), 1, 1.0)]
    XCTAssertEqual(operations.asymmetricAtoms(asymmetricUnit: setting.asymmetricUnit, atoms: sameType, lattice: cubicTestCell, allowPartialOccupancies: true, symmetryPrecision: 1e-2).count, 1)

    // the symmetry search itself still merges the elements of a shared site when partial occupancies are allowed
    let mixed: [SymmetryTestAtom] = [(SIMD3<Double>(0.25, 0.25, 0.25), 1, 0.5), (SIMD3<Double>(0.75, 0.25, 0.25), 2, 0.5)]
    XCTAssertTrue(SKSymmetryCell.testTranslationalSymmetry(of: SIMD3<Double>(0.5, 0.0, 0.0), on: mixed, and: cubicTestCell, allowPartialOccupancies: true, with: 1e-2))
    XCTAssertFalse(SKSymmetryCell.testTranslationalSymmetry(of: SIMD3<Double>(0.5, 0.0, 0.0), on: mixed, and: cubicTestCell, allowPartialOccupancies: false, with: 1e-2))
  }

  func testAsymmetricUnitImagesKeepTheirShiftAndTolerateRoundOff()
  {
    // {12, 60} is [1/4, 5/4]: the image of 0.1 inside it is 1.1, not 0.1 wrapped into the cell
    let shifted = SKAsymmetricUnit(a: (12, 60), b: (0, 24), c: (0, 24))
    guard let image = shifted.imageInside(SIMD3<Double>(0.1, 0.1, 0.1)) else {XCTFail(); return}
    XCTAssertEqual(image.x, 1.1, accuracy: 1e-12)
    XCTAssertEqual(image.y, 0.1, accuracy: 1e-12)

    // round-off below a closed bound at 0 used to expel the point from [0, 1/2]
    let half = SKAsymmetricUnit(a: (0, 24), b: (0, 24), c: (0, 24))
    XCTAssertTrue(half.contains(SIMD3<Double>(-1e-17, 0.1, 0.1)))
    XCTAssertTrue(half.contains(SIMD3<Double>(0.5 + 1e-12, 0.1, 0.1)))
    XCTAssertFalse(half.contains(SIMD3<Double>(0.51, 0.1, 0.1)))
    // an open bound stays exact
    let open = SKAsymmetricUnit(a: (24, 49), b: (0, 24), c: (0, 24))
    XCTAssertFalse(open.contains(SIMD3<Double>(1.0, 0.1, 0.1)))
    XCTAssertTrue(open.contains(SIMD3<Double>(1.0 - 1e-9, 0.1, 0.1)))

    // A 1 2 1 (Hall 10) has an asymmetric unit with z in [-1/2, 0]: the representative keeps a z in that range
    let setting: SKSpaceGroupSetting = SKSpacegroup(HallNumber: 10).spaceGroupSetting
    XCTAssertEqual(setting.asymmetricUnit.c.0, -24)
    XCTAssertEqual(setting.asymmetricUnit.c.1, 0)
    let cell: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(0.0, 11.0, 0.0), SIMD3<Double>(0.0, 0.0, 12.0)])
    let atoms: [SymmetryTestAtom] = orbitOfSetting(10, site: SIMD3<Double>(0.3, 0.2, 0.1))
    let asymmetric = setting.fullSeitzMatrices.asymmetricAtoms(asymmetricUnit: setting.asymmetricUnit, atoms: atoms, lattice: cell, allowPartialOccupancies: false, symmetryPrecision: 1e-2)
    XCTAssertEqual(asymmetric.count, 1)
    guard let representative = asymmetric.first?.fractionalPosition else {return}
    XCTAssertTrue(setting.asymmetricUnit.contains(representative))
    XCTAssertLessThanOrEqual(representative.z, 0.0 + 1e-8)
    XCTAssertGreaterThanOrEqual(representative.z, -0.5 - 1e-8)
  }

  func testAsymmetricUnitKeepsAPointThatIsAlreadyInside()
  {
    // a unit one cell wide holds both images of a point on its boundary; the image below used to win over the point
    let symmetric = SKAsymmetricUnit(a: (-24, 24), b: (0, 24), c: (0, 24))
    XCTAssertEqual(symmetric.imageInside(SIMD3<Double>(0.5, 0.1, 0.1))?.x ?? .nan, 0.5, accuracy: 1e-12)
    XCTAssertEqual(symmetric.imageInside(SIMD3<Double>(-0.5, 0.1, 0.1))?.x ?? .nan, -0.5, accuracy: 1e-12)

    let wholeCell = SKAsymmetricUnit(a: (-48, 0), b: (0, 24), c: (0, 24))
    XCTAssertEqual(wholeCell.imageInside(SIMD3<Double>(0.0, 0.1, 0.1))?.x ?? .nan, 0.0, accuracy: 1e-12)

    // [-1/2, 1) (Hall 14, 17, ...) holds 0.75 itself; it used to come back as its centred image -0.25
    let wide = SKAsymmetricUnit(a: (-24, 49), b: (0, 24), c: (0, 24))
    XCTAssertEqual(wide.imageInside(SIMD3<Double>(0.75, 0.1, 0.1))?.x ?? .nan, 0.75, accuracy: 1e-12)
    XCTAssertEqual(wide.imageInside(SIMD3<Double>(0.3, 0.1, 0.1))?.x ?? .nan, 0.3, accuracy: 1e-12)
    // [-1, 1) (Hall 22, 25, ...): points in [0, 1) stay where they are
    let twoCells = SKAsymmetricUnit(a: (-48, 49), b: (0, 24), c: (0, 24))
    XCTAssertEqual(twoCells.imageInside(SIMD3<Double>(0.9, 0.1, 0.1))?.x ?? .nan, 0.9, accuracy: 1e-12)

    // a point outside the unit still comes back as the image that is inside
    XCTAssertEqual(wide.imageInside(SIMD3<Double>(1.25, 0.1, 0.1))?.x ?? .nan, 0.25, accuracy: 1e-12)
    XCTAssertEqual(wide.imageInside(SIMD3<Double>(-0.75, 0.1, 0.1))?.x ?? .nan, 0.25, accuracy: 1e-12)

    // the representative of an atom already in a one-cell-wide unit is not moved by asymmetricAtoms (I 1 2 1, Hall 14)
    let setting: SKSpaceGroupSetting = SKSpacegroup(HallNumber: 14).spaceGroupSetting
    XCTAssertEqual(setting.asymmetricUnit.a.0, -24)
    XCTAssertEqual(setting.asymmetricUnit.a.1, 49)
    let cell: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(0.0, 11.0, 0.0), SIMD3<Double>(0.0, 0.0, 12.0)])
    let start = SIMD3<Double>(0.75, 0.1, 0.2)
    XCTAssertTrue(setting.asymmetricUnit.contains(start))
    let asymmetric = setting.fullSeitzMatrices.asymmetricAtoms(asymmetricUnit: setting.asymmetricUnit, atoms: [(start, 1, 1.0)], lattice: cell, allowPartialOccupancies: false, symmetryPrecision: 1e-2)
    XCTAssertEqual(asymmetric.count, 1)
    XCTAssertEqual(asymmetric.first?.fractionalPosition.x ?? .nan, 0.75, accuracy: 1e-12)
  }

  func testExactSymbolMatchesTakePrecedenceOverSpaceStrippedOnes()
  {
    // " P 3 2" (Hall 438, P 3 1 2) and " P 32" (Hall 432, P 3_2) strip to the same "p32"
    XCTAssertEqual(SKSpacegroup.HallNumber(" P 3 2"), 438)
    XCTAssertEqual(SKSpacegroup.HallNumber(" P 32"), 432)
    XCTAssertEqual(SKSpacegroup.HallNumber(" P 6 2"), 471)
    XCTAssertEqual(SKSpacegroup.HallNumber(" P 62"), 465)
    XCTAssertEqual(SKSpacegroup(Hall: " P 3 2")?.spaceGroupSetting.number, 438)
    // Hermann-Mauguin: "P 3 1 2" (group 149) and "P 31 1 2" (group 151) strip to the same "p3112"
    XCTAssertEqual(SKSpacegroup(H_M: "P 3 1 2")?.spaceGroupSetting.spaceGroupNumber, 149)
    XCTAssertEqual(SKSpacegroup(H_M: "P 31 1 2")?.spaceGroupSetting.spaceGroupNumber, 151)
  }

  func testSharedHallSymbolsOfGroup68AreReachedThroughTheSettingQualifier()
  {
    for (first, second, symbol, qualifier) in [(322, 324, " C 2 2 -1ac", "ba-c"), (326, 328, " A 2 2 -1ab", "-cba"), (330, 332, " B 2 2 -1ab", "a-cb")]
    {
      let one: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[first]
      let other: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[second]
      XCTAssertEqual(one.Hall, other.Hall)
      XCTAssertEqual(one.encodedSeitz, other.encodedSeitz)
      XCTAssertEqual(SKSpacegroup.HallNumber(symbol), first)
      XCTAssertEqual(SKSpacegroup.HallNumber(symbol + " :" + qualifier), second)
      XCTAssertEqual(SKSpacegroup.HallNumber(symbol + " :" + one.qualifier), first)
    }
    // an origin choice as qualifier works for Hall symbols too
    XCTAssertEqual(SKSpacegroup.HallNumber("-F 4vw 2vw 3 :2"), 526)
    XCTAssertNil(SKSpacegroup.HallNumber("-F 4vw 2vw 3 :1"))
  }

  func testRotationsMatchingNoPointGroupGiveNoPointGroup()
  {
    // the identity with a four-fold rotation but without its square is no group
    let r_4_001 = SKRotationMatrix([SIMD3<Int32>(0, 1, 0), SIMD3<Int32>(-1, 0, 0), SIMD3<Int32>(0, 0, 1)])
    XCTAssertNil(SKPointGroup(pointSymmetry: SKPointSymmetrySet(rotations: OrderedSet(sequence: [SKRotationMatrix.identity, r_4_001]))))
    // no rotations at all match the placeholder numbered 0, which is no point group
    XCTAssertNil(SKPointGroup(pointSymmetry: SKPointSymmetrySet(rotations: OrderedSet(sequence: [SKRotationMatrix]()))))

    // the identity and the inversion form point group -1 (number 2)
    XCTAssertEqual(SKPointGroup(pointSymmetry: SKPointSymmetrySet(rotations: OrderedSet(sequence: [SKRotationMatrix.identity, SKRotationMatrix.inversionIdentity])))?.number, 2)
  }

  func testHallNumbersBeyondTheTableAreNotReadPastItsEnd()
  {
    // the table has 531 entries; index 531 used to be read past its end. The initializer cannot fail and gives P 1,
    // the strings are those of the placeholder
    XCTAssertEqual(SKSpacegroup(HallNumber: 530).spaceGroupSetting.number, 530)
    XCTAssertEqual(SKSpacegroup(HallNumber: 531).spaceGroupSetting.number, 1)
    XCTAssertEqual(SKSpacegroup(HallNumber: -1).spaceGroupSetting.number, 1)
    XCTAssertEqual(SKSpacegroup.LatticeTranslationStrings(HallNumber: 531).count, 4)
    XCTAssertEqual(SKSpacegroup.InversionCenterString(HallNumber: 10000), "(0,0,0)")
    XCTAssertEqual(SKSpacegroup.LatticeTranslationStrings(HallNumber: 530).count, 4)
    XCTAssertNil(SKSpacegroup(number: 231))
    XCTAssertNil(SKSpacegroup(number: 0))
    XCTAssertNil(SKSpacegroup.matchSpaceGroup(HallNumber: 531, lattice: cubicTestCell, centering: .primitive, seitzMatrices: operationsOfSetting(1)))
  }

  func testConstructAxesIsIndependentOfTheOrderOfTheRotations()
  {
    // the axes of an orthorhombic or cubic group went through a Set, whose order differs from run to run
    for hallNumber in [SKSpacegroup.HallNumberFromSpaceGroupNumber(47)!, SKSpacegroup.HallNumberFromSpaceGroupNumber(200)!, SKSpacegroup.HallNumberFromSpaceGroupNumber(221)!]
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup(HallNumber: hallNumber).spaceGroupSetting
      let rotations: [SKRotationMatrix] = setting.fullSeitzMatrices.operations.map{$0.rotation.proper}
      let pointGroup = SKPointGroup(number: setting.pointGroupNumber)
      let axes: SKTransformationMatrix? = pointGroup.constructAxes(using: rotations)
      XCTAssertNotNil(axes)
      XCTAssertEqual(axes, pointGroup.constructAxes(using: rotations.reversed()))
      XCTAssertEqual(axes, SKTransformationMatrix.identity)
    }
    // no two-fold rotation: no axes for a monoclinic Laue class
    XCTAssertNil(SKPointGroup(number: 5).constructAxes(using: [SKRotationMatrix.identity]))
  }
}
