import XCTest
import simd
import MathKit
@testable import SymmetryKit

final class SKWyckoffPositionTests: XCTestCase
{
  func testEqualMultiplicityAndPeriodicImages()
  {
    let group = SKSpacegroup(HallNumber: 523) // F m -3 m
    let origin = group.wyckoffPosition(at: .zero)
    XCTAssertEqual(origin?.symbol, "4a")
    XCTAssertEqual(origin?.stabilizerOrder, 48)
    XCTAssertEqual(origin?.siteSymmetry, "m-3m")
    XCTAssertEqual(group.wyckoffPosition(at: SIMD3(1, -0.5, 2.5)), origin)
    XCTAssertEqual(group.wyckoffPosition(at: SIMD3(0.5, 0, 0))?.symbol, "4b")
    XCTAssertEqual(group.wyckoffPosition(at: SIMD3(repeating: 0.25))?.symbol, "8c")
    XCTAssertEqual(group.wyckoffPosition(at: SIMD3(0, 0.143, 0))?.symbol, "24e")
  }

  func testHallSettingAndGreekAlpha()
  {
    XCTAssertEqual(SKSpacegroup(HallNumber: 426).wyckoffLetter(at: .zero), "a")
    XCTAssertEqual(SKSpacegroup(HallNumber: 426).wyckoffLetter(at: SIMD3(0, 0, 0.5)), "b")
    let diamond1 = SKSpacegroup(HallNumber: 525)
    let diamond2 = SKSpacegroup(HallNumber: 526)
    XCTAssertEqual(diamond1.wyckoffPosition(at: .zero)?.symbol, "8a")
    XCTAssertEqual(diamond2.wyckoffPosition(at: .zero)?.symbol, "16c")
    XCTAssertEqual(diamond2.wyckoffPosition(at: SIMD3(repeating: 0.125))?.symbol, "8a")
    XCTAssertEqual(SKSpacegroup(HallNumber: 433).wyckoffPosition(at: SIMD3(0, 0, 0.13))?.symbol, "3a")
    XCTAssertEqual(SKSpacegroup(HallNumber: 434).wyckoffPosition(at: SIMD3(repeating: 0.13))?.symbol, "1a")
    XCTAssertEqual(SKSpacegroup(HallNumber: 227).wyckoffLetter(at: SIMD3(0.13, 0.24, 0.31)), "α")
  }

  // Independent Volume A representatives for disputed assignments and
  // the additional monoclinic differences found in the complete comparison.
  func testInternationalTablesAssignments()
  {
    func check(_ hall: Int, _ letters: String, _ points: SIMD3<Double>...)
    {
      let group = SKSpacegroup(HallNumber: hall)
      XCTAssertEqual(points.count, letters.count)
      for (letter, point) in zip(letters, points)
      {
        XCTAssertEqual(group.wyckoffLetter(at: point), String(letter), "Hall \(hall) at \(point)")
      }
    }

    check(64, "cd", .init(0.5, 0, 0.5), .init(0.5, 0.5, 0.5))
    check(65, "cde", .init(0.5, 0, 0), .init(0.5, 0.5, 0), .init(0.75, 0.25, 0.75))
    check(65, "f", .init(0.25, 0.25, 0.75))
    check(67, "cd", .init(0.5, 0.5, 0), .init(0.5, 0.5, 0.5))
    check(68, "cde", .init(0, 0.5, 0), .init(0, 0.5, 0.5), .init(0.75, 0.75, 0.25))
    check(68, "f", .init(0.75, 0.25, 0.25))
    check(70, "cd", .init(0, 0.5, 0.5), .init(0.5, 0.5, 0.5))
    check(71, "cde", .init(0, 0, 0.5), .init(0.5, 0, 0.5), .init(0.25, 0.75, 0.75))
    check(71, "f", .init(0.25, 0.75, 0.25))
    check(73, "ef", .init(0.75, 0.25831, 0.75), .init(0.75, 0.25831, 0.25))
    check(76, "ef", .init(0.75, 0.75, 0.39471), .init(0.25, 0.75, 0.39471))
    check(79, "ef", .init(0.25831, 0.75, 0.75), .init(0.25831, 0.25, 0.75))
    check(82, "bd", .init(0, 0, 0.5), .init(0.5, 0, 0))
    check(83, "bd", .init(0.5, 0, 0.5), .init(0, 0, 0.5))
    check(85, "bd", .init(0.5, 0, 0), .init(0, 0.5, 0))
    check(86, "bd", .init(0.5, 0.5, 0), .init(0.5, 0, 0))
    check(88, "bd", .init(0, 0.5, 0), .init(0, 0, 0.5))
    check(89, "bd", .init(0, 0.5, 0.5), .init(0, 0.5, 0))
    check(91, "cd", .init(0, 0.25, 0.25), .init(0.5, 0.25, 0.75))
    check(92, "cd", .init(0.75, 0.25, 0.75), .init(0.25, 0.25, 0.75))
    check(93, "cd", .init(0, 0.75, 0.25), .init(0.5, 0.75, 0.25))
    check(94, "abc", .init(0, 0, 0), .init(0, 0.5, 0), .init(0.25, 0.75, 0))
    check(94, "d", .init(0.75, 0.75, 0.5))
    check(95, "cd", .init(0.75, 0.75, 0.75), .init(0.75, 0.75, 0.25))
    check(97, "cd", .init(0.25, 0, 0.25), .init(0.75, 0.5, 0.25))
    check(98, "cd", .init(0.75, 0.75, 0.25), .init(0.75, 0.25, 0.25))
    check(99, "cd", .init(0.25, 0, 0.75), .init(0.25, 0.5, 0.75))
    check(100, "cd", .init(0, 0.25, 0.75), .init(0.5, 0.75, 0.75))
    check(101, "cd", .init(0.75, 0.75, 0.75), .init(0.25, 0.75, 0.75))
    check(103, "cd", .init(0.25, 0.25, 0), .init(0.25, 0.75, 0.5))
    check(104, "cd", .init(0.25, 0.75, 0.75), .init(0.25, 0.75, 0.25))
    check(105, "cd", .init(0.75, 0.25, 0), .init(0.75, 0.25, 0.5))
    check(106, "cd", .init(0.75, 0, 0.25), .init(0.75, 0.5, 0.75))
    check(107, "cd", .init(0.75, 0.75, 0.75), .init(0.75, 0.25, 0.75))
    check(317, "cde", .init(0, 0, 0), .init(0, 0, 0.5), .init(0.25, 0.25, 0))
    check(317, "fhi", .init(0.25, 0.25, 0.5), .init(0, 0.13729, 0), .init(0, 0.13729, 0.5))
    check(317, "jkm", .init(0.25831, 0.25, 0), .init(0.25831, 0.25, 0.5), .init(0.25831, 0, 0.60529))
    check(317, "n", .init(0.25, 0.13729, 0.60529))
    check(324, "cde", .init(0, 0.25, 0.75), .init(0.25, 0, 0.75), .init(0, 0.13729, 0))
    check(324, "f", .init(0.25831, 0, 0))
    check(325, "cde", .init(0.75, 0.25, 0), .init(0, 0, 0), .init(0.25, 0.13729, 0.75))
    check(325, "f", .init(0.25831, 0, 0.75))
    check(328, "cde", .init(0.75, 0, 0.25), .init(0.75, 0.25, 0), .init(0, 0, 0.13729))
    check(328, "f", .init(0, 0.25831, 0))
    check(329, "ab", .init(0.75, 0.25, 0), .init(0.25, 0.25, 0))
    check(332, "cde", .init(0.25, 0.75, 0), .init(0, 0.75, 0.25), .init(0.13729, 0, 0))
    check(332, "f", .init(0, 0, 0.25831))
    check(333, "ab", .init(0, 0.75, 0.25), .init(0, 0.25, 0.25))
    check(342, "abc", .init(0, 0, 0), .init(0.25, 0.25, 0.75), .init(0, 0.13729, 0.75))
    check(342, "d", .init(0.25831, 0.25, 0))
    check(344, "abc", .init(0, 0, 0), .init(0, 0, 0.5), .init(0.25, 0.25, 0.75))
    check(344, "dfg", .init(0.25, 0.25, 0.25), .init(0, 0.13729, 0), .init(0.25831, 0.25, 0.75))
    check(344, "hi", .init(0.25831, 0, 0.60529), .init(0.25, 0.13729, 0.60529))
    check(346, "cd", .init(0.75, 0.25, 0.25), .init(0.25, 0.25, 0.25))
    check(348, "cd", .init(0.25, 0.75, 0.25), .init(0.25, 0.25, 0.25))
    check(416, "efk", .init(0.25, 0.25, 0.25), .init(0.75, 0.75, 0.75), .init(0.13729, 0.63729, 0.25))
    check(416, "l", .init(0.13729, 0.63729, 0.75))
    check(420, "ab", .init(0, 0, 0), .init(0, 0, 0.5))
    check(422, "cdg", .init(0.25, 0.25, 0.25), .init(0.25, 0.25, 0.75), .init(0.13729, 0.13729, 0.25))
    check(422, "h", .init(0.13729, 0.13729, 0.75))
    check(495, "bc", .init(0.25, 0.25, 0.25), .init(0.75, 0.75, 0.75))
    check(521, "ij", .init(0.25, 0.25831, 0.24169), .init(0.25, 0.25831, 0.75831))
    check(522, "ij", .init(0.5, 0.25831, 0.75831), .init(0.5, 0.25831, 0.74169))
  }

  // Volume A (2016), preface, Part 2 (iv)(a). The sixth edition reordered
  // equivalent triplets for these families to align the H and R settings.
  func testRhombohedralFamiliesReorderedInVolumeA()
  {
    let settings = [(437, ["3d", "3e"]), (445, ["3d", "3e"]), (451, ["3b"]),
                    (459, ["3d", "3e", "6h"]), (461, ["6d"])]
    let samples = [SIMD3(0.13729, 0.25831, 0.39471), SIMD3(0.21613, 0.35281, 0.46573)]
    for (hall, symbols) in settings
    {
      let hexagonal = SKSpacegroup(HallNumber: hall - 1)
      let rhombohedral = SKSpacegroup(HallNumber: hall)
      let change = rhombohedral.spaceGroupSetting.transformationMatrix.int3x3
      for symbol in symbols
      {
        guard let position = SKSpacegroup.wyckoffPositions[hall - 1].first(where: { $0.letter == String(symbol.suffix(1)) }),
              let expected = Int(symbol.dropLast()) else
        {
          XCTFail("Missing hexagonal counterpart for Hall \(hall) \(symbol)")
          continue
        }
        XCTAssertEqual(position.multiplicity, 3 * expected)
        for parameters in samples
        {
          let point = position.fractionalPosition(parameters: parameters)
          var distinct: [SIMD3<Double>] = []
          for image in hexagonal.listOfSymmetricPositions(point)
          {
            var mapped = SIMD3<Double>.zero
            for column in 0..<3
            {
              mapped += SIMD3<Double>(change[column]) * image[column]
            }
            XCTAssertEqual(rhombohedral.wyckoffPosition(at: mapped)?.symbol, symbol, "Hall \(hall)")
            if !distinct.contains(where: { simd_length(mapped - $0 - round(mapped - $0)) < 1e-7 })
            {
              distinct.append(mapped)
            }
          }
          XCTAssertEqual(distinct.count, expected, "Hall \(hall) \(symbol)")
        }
      }
    }
  }

  func testToleranceAndCIFOperations()
  {
    var group = SKSpacegroup(HallNumber: 2)
    let near = SIMD3(1.0 - 1e-6, 0, 0)
    XCTAssertEqual(group.wyckoffLetter(at: near, tolerance: 1e-5), "a")
    XCTAssertEqual(group.wyckoffLetter(at: near, tolerance: 1e-7), "i")
    XCTAssertNil(group.wyckoffLetter(at: SIMD3(.nan, 0, 0)))
    XCTAssertNil(group.wyckoffLetter(at: .zero, tolerance: 0))
    XCTAssertNil(SKSpacegroup(HallNumber: 0).wyckoffLetter(at: .zero))
    group.cifSymmetryOperations = group.spaceGroupSetting.fullSeitzMatrices.operations.reversed()
    XCTAssertEqual(group.wyckoffLetter(at: .zero), "a")
    group.cifSymmetryOperations = SKSpacegroup(HallNumber: 1).spaceGroupSetting.fullSeitzMatrices.operations
    XCTAssertNil(group.wyckoffLetter(at: .zero))
  }

  func testEveryWyckoffPositionAndItsOrbit()
  {
    // Distinct free parameters keep the sample off higher-symmetry subspaces.
    let parameters = SIMD3(0.13729, 0.25831, 0.39471)
    var count = 0
    for hall in 1...530
    {
      let group = SKSpacegroup(HallNumber: hall)
      let entries = SKSpacegroup.wyckoffPositions[hall]
      XCTAssertFalse(entries.isEmpty, "Missing Hall \(hall)")
      for entry in entries
      {
        count += 1
        let point = entry.fractionalPosition(parameters: parameters)
        let label = "Hall \(hall) \(entry.symbol) at \(point)"
        let order = group.siteSymmetryFractionalProjector(at: point, tolerance: 1e-7).stabilizerOrder
        XCTAssertEqual(order, entry.stabilizerOrder, label)
        let rotations = group.operationSet().compactMap { operation -> SKRotationMatrix? in
          let d = operation * point - point
          return simd_length(d - round(d)) < 1e-7 ? operation.rotation : nil
        }
        let symmetry = SKPointSymmetrySet(rotations: OrderedSet(sequence: rotations))
        XCTAssertEqual(SKPointGroup(pointSymmetry: symmetry)?.number, entry.pointGroupNumber, label)
        for image in group.listOfSymmetricPositions(point)
        {
          if group.wyckoffPosition(at: image) != entry
          {
            XCTFail("\(label) mapped to \(image), found \(group.wyckoffPosition(at: image)?.symbol ?? "nil")")
            break
          }
        }
      }
    }
    XCTAssertEqual(count, 3467)
  }
}
