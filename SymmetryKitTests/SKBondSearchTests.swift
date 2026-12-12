//
//  SKBondSearchTests.swift
//  SymmetryKitTests
//

import XCTest
import AppKit
import simd
@testable import SymmetryKit

final class SKBondSearchTests: XCTestCase
{
  /// the copies of an atom do not keep the atom itself alive
  private var asymmetricAtoms: [SKAsymmetricAtom] = []

  private func makeAtoms(_ positions: [SIMD3<Double>]) -> [SKAtomCopy]
  {
    return positions.map{position in
      let asymmetricAtom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "C", elementId: 6, uniqueForceFieldName: "C", position: position, charge: 0.0,
                                                              color: NSColor.black, drawRadius: 1.0, bondDistanceCriteria: 0.7, occupancy: 1.0)
      let copy: SKAtomCopy = SKAtomCopy(asymmetricParentAtom: asymmetricAtom, position: position)
      copy.type = .copy
      asymmetricAtom.copies = [copy]
      asymmetricAtoms.append(asymmetricAtom)
      return copy
    }
  }

  /// Positions that are the same for every run
  private func scatteredPositions(count: Int) -> [SIMD3<Double>]
  {
    var state: UInt64 = 0x2545F4914F6CDD1D
    func next() -> Double
    {
      state = state &* 6364136223846793005 &+ 1442695040888963407
      return Double(state >> 11) / Double(UInt64(1) << 53)
    }
    return (0..<count).map{_ in SIMD3<Double>(next(), next(), next())}
  }

  // Cartesian positions along x in a cubic cell of 12 Angstrom: 0-1 are bonded in the cell, 0-2 through the cell boundary
  private let chain: [SIMD3<Double>] = [SIMD3<Double>(0.6, 6.0, 6.0), SIMD3<Double>(2.0, 6.0, 6.0), SIMD3<Double>(11.2, 6.0, 6.0), SIMD3<Double>(6.0, 1.0, 1.0)]

  func testFractionalPositions()
  {
    let cell: SKCell = SKCell(a: 12.0, b: 12.0, c: 12.0, alpha: 90.0 * Double.pi / 180.0, beta: 90.0 * Double.pi / 180.0, gamma: 90.0 * Double.pi / 180.0)
    XCTAssertEqual(cell.convertToCartesian(SIMD3<Double>(1.0, 0.0, 0.0)).x, 12.0, accuracy: 1e-8, "the cell angles are in radians")

    let atoms: [SKAtomCopy] = makeAtoms(chain.map{cell.convertToFractional($0)})
    let bonds: [SKBondNode] = SKBondSearch.bonds(cell: cell, atoms: atoms)
    XCTAssertEqual(bonds.count, 2)
    XCTAssertEqual(bonds.filter{$0.boundaryType == .internal}.count, 1)
    XCTAssertEqual(bonds.filter{$0.boundaryType == .external}.count, 1)
  }

  func testCartesianPositionsInACell()
  {
    let cell: SKCell = SKCell(a: 12.0, b: 12.0, c: 12.0, alpha: 90.0 * Double.pi / 180.0, beta: 90.0 * Double.pi / 180.0, gamma: 90.0 * Double.pi / 180.0)

    // an atom at 0.5 Angstrom of the last one is not bonded to it, an atom on top of the first one is a duplicate
    let atoms: [SKAtomCopy] = makeAtoms(chain + [SIMD3<Double>(6.5, 1.0, 1.0), SIMD3<Double>(0.62, 6.0, 6.0)])
    let bonds: [SKBondNode] = SKBondSearch.bonds(cell: cell, cartesianAtoms: atoms)
    XCTAssertEqual(atoms.filter{$0.type == .duplicate}.count, 1)
    XCTAssertEqual(bonds.count, 2)
    XCTAssertEqual(bonds.filter{$0.boundaryType == .external}.count, 1)
  }

  func testNoPeriodicity()
  {
    let boundingBox: SKBoundingBox = SKBoundingBox(minimum: SIMD3<Double>(0.0, 0.0, 0.0), maximum: SIMD3<Double>(12.0, 12.0, 12.0))
    let atoms: [SKAtomCopy] = makeAtoms(chain + [SIMD3<Double>(6.5, 1.0, 1.0)])
    let bonds: [SKBondNode] = SKBondSearch.bonds(boundingBox: boundingBox, atoms: atoms)
    XCTAssertEqual(bonds.count, 1)
    XCTAssertEqual(bonds.first?.boundaryType, .internal)
  }

  /// The cell list finds the pairs that a search over all pairs finds, also in a skewed cell
  func testCellListAgainstAllPairs()
  {
    let cell: SKCell = SKCell(a: 15.0, b: 13.0, c: 14.0, alpha: 80.0 * Double.pi / 180.0, beta: 105.0 * Double.pi / 180.0, gamma: 70.0 * Double.pi / 180.0)
    let fractionalPositions: [SIMD3<Double>] = scatteredPositions(count: 400)
    let cartesianPositions: [SIMD3<Double>] = fractionalPositions.map{cell.convertToCartesian($0)}

    func numberOfPairs(from minimum: Double, periodic: Bool) -> Int
    {
      var count: Int = 0
      for i in 0..<cartesianPositions.count
      {
        for j in i+1..<cartesianPositions.count
        {
          let separation: SIMD3<Double> = cartesianPositions[i] - cartesianPositions[j]
          let distance: Double = length(periodic ? cell.applyUnitCellBoundaryCondition(separation) : separation)
          if distance >= minimum && distance < 1.8
          {
            count += 1
          }
        }
      }
      return count
    }
    XCTAssertEqual(numberOfPairs(from: 0.0, periodic: true), numberOfPairs(from: 0.1, periodic: true), "no atoms on top of each other in this test")
    XCTAssertGreaterThan(numberOfPairs(from: 0.8, periodic: true), numberOfPairs(from: 0.8, periodic: false))

    XCTAssertEqual(SKBondSearch.bonds(cell: cell, atoms: makeAtoms(fractionalPositions)).count, numberOfPairs(from: 0.1, periodic: true))
    XCTAssertEqual(SKBondSearch.bonds(cell: cell, cartesianAtoms: makeAtoms(cartesianPositions)).count, numberOfPairs(from: 0.8, periodic: true))

    var boundingBox: SKBoundingBox = SKBoundingBox(minimum: cartesianPositions[0], maximum: cartesianPositions[0])
    for position in cartesianPositions
    {
      boundingBox.minimum = simd_min(boundingBox.minimum, position)
      boundingBox.maximum = simd_max(boundingBox.maximum, position)
    }
    XCTAssertEqual(SKBondSearch.bonds(boundingBox: boundingBox, atoms: makeAtoms(cartesianPositions)).count, numberOfPairs(from: 0.8, periodic: false))
  }
}
