//
//  RingTests.swift
//  MathKitTests
//
//  Created by David Dubbeldam on 22/06/2021.
//  Copyright © 2021 David Dubbeldam. All rights reserved.
//

import XCTest
@testable import MathKit

class RingTests: XCTestCase
{
  func testExtendedGreatestCommonDivisor() throws
  {
    for _ in 0..<100000
    {
      let a = Int.random(in: -100...100)
      let b = Int.random(in: -100...100)
      let result = Ring.extendedGreatestCommonDivisor(a: a, b: b)
      XCTAssertEqual(result.0, result.1*a + result.2*b, "Error")
    }
  }
  
  // raspa3: ring_floor_division_and_modulo_round_down_and_accept_a_zero_divisor
  func testFloorDivisionAndModuloRoundDownAndAcceptAZeroDivisor() throws
  {
    XCTAssertEqual(try Int.floorDivision(a: 7, b: 2), 3)
    XCTAssertEqual(try Int.floorDivision(a: -7, b: 2), -4)
    XCTAssertEqual(try Int.floorDivision(a: 7, b: -2), -4)
    XCTAssertEqual(try Int.floorDivision(a: -7, b: -2), 3)
    XCTAssertEqual(try Int.floorDivision(a: -8, b: 2), -4)
    XCTAssertEqual(try Int.modulo(a: 7, b: 2), 1)
    XCTAssertEqual(try Int.modulo(a: -7, b: 2), 1)
    XCTAssertEqual(try Int.modulo(a: 7, b: -2), -1)
    XCTAssertEqual(try Int.modulo(a: -7, b: -2), -1)
    XCTAssertEqual(try Int.modulo(a: -8, b: 2), 0)
    
    // a zero divisor gives 0, as divisionModulo does
    XCTAssertEqual(try Int.floorDivision(a: 5, b: 0), 0)
    XCTAssertEqual(try Int.modulo(a: 5, b: 0), 0)
    let zero: (Int, Int) = try Int.divisionModulo(a: 5, b: 0)
    XCTAssertEqual(zero.0, 0)
    XCTAssertEqual(zero.1, 0)
    
    // exact in integer arithmetic: the quotient of two doubles is off above 2^53
    let large: Int = (1 << 62) + 1
    XCTAssertEqual(try Int.floorDivision(a: large, b: 1), large)
    XCTAssertEqual(try Int.floorDivision(a: -large, b: 2), -(1 << 61) - 1)
    XCTAssertEqual(try Int.modulo(a: -large, b: 2), 1)
    XCTAssertEqual(try Int.modulo(a: large, b: 3), large % 3)
    XCTAssertThrowsError(try Int.floorDivision(a: Int.min, b: -1))
    
    for _ in 0..<10000
    {
      let a = Int.random(in: -1000...1000)
      let b = Int.random(in: -30...30)
      if b == 0 { continue }
      let divmod: (Int, Int) = try Int.divisionModulo(a: a, b: b)
      XCTAssertEqual(divmod.0, Int(floor(Double(a) / Double(b))))
      XCTAssertEqual(a, b * divmod.0 + divmod.1)
      XCTAssertEqual(try Int.greatestCommonDivisor(a: a, b: b), Ring.greatestCommonDivisor(a: a, b: b))
    }
  }
}
