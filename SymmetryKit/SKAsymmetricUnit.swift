//
//  SKAsymmetricUnit.swift
//  SymmetryKit
//
//  Created by David Dubbeldam on 22/07/2021.
//  Copyright © 2021 David Dubbeldam. All rights reserved.
//

import Foundation
import simd
import MathKit

/// A fractional-coordinate box intersected with closed half-spaces.
/// Axis bounds use 48ths with the low bit marking an open endpoint.
public struct SKAsymmetricUnit: CustomStringConvertible
{
  /// The allowed side of a plane satisfies normal · point <= offset / 24.
  public struct Plane: Equatable, CustomStringConvertible
  {
    public let normal: SIMD3<Int32>
    public let offset: Int32

    public init(_ a: Int32, _ b: Int32, _ c: Int32, _ offset: Int32)
    {
      self.normal = SIMD3(a, b, c)
      self.offset = offset
    }

    fileprivate func contains(_ point: SIMD3<Double>, tolerance: Double) -> Bool
    {
      let n = SIMD3<Double>(normal)
      // Allow the same per-coordinate round-off as the axial bounds.
      let slack = tolerance * (abs(n.x) + abs(n.y) + abs(n.z))
      return simd_dot(n, point) <= Double(offset) / 24.0 + slack
    }

    public var description: String
    {
      var lhs = ""
      for (coefficient, variable) in [(normal.x, "x"), (normal.y, "y"), (normal.z, "z")] where coefficient != 0
      {
        if coefficient < 0 { lhs += "-" }
        else if !lhs.isEmpty { lhs += "+" }
        if coefficient.magnitude != 1 { lhs += String(coefficient.magnitude) }
        lhs += variable
      }
      return (lhs.isEmpty ? "0" : lhs) + "<=" + Fraction(Int(offset), 24).description
    }
  }

  public let a: (Int, Int)
  public let b: (Int, Int)
  public let c: (Int, Int)
  public let planes: [Plane]

  public init(a: (Int, Int), b: (Int, Int), c: (Int, Int), planes: [Plane] = [])
  {
    self.a = a
    self.b = b
    self.c = c
    self.planes = planes
  }

  public var description: String
  {
    func interval(_ limits: (Int, Int), _ variable: String) -> String
    {
      let lower = Fraction(limits.0 / 2, 24).description
      let upper = Fraction(limits.1 / 2, 24).description
      return lower + (limits.0 % 2 == 0 ? "<=" : "<") + variable + (limits.1 % 2 == 0 ? "<=" : "<") + upper
    }

    let box = [interval(a, "x"), interval(b, "y"), interval(c, "z")]
    return (box + planes.map(\.description)).joined(separator: "; ")
  }

  /// Whether a whole-cell translation of the point lies in the asymmetric unit.
  public func contains(_ point: SIMD3<Double>, tolerance: Double = 1e-8) -> Bool
  {
    return imageInside(point, tolerance: tolerance) != nil
  }

  /// Preserve the input image when possible. A representative can lie outside
  /// [0, 1), e.g. x in [1/4, 5/4] for Hall 461. Closed faces include a
  /// tolerance for round-off. Points on shared faces can have several images.
  public func imageInside(_ point: SIMD3<Double>, tolerance: Double = 1e-8) -> SIMD3<Double>?
  {
    let x = Interval(a, tolerance: tolerance)
    let y = Interval(b, tolerance: tolerance)
    let z = Interval(c, tolerance: tolerance)
    guard let u = x.image(point.x), let v = y.image(point.y), let w = z.image(point.z) else { return nil }

    let first = SIMD3(u, v, w)
    if planes.isEmpty || planes.allSatisfy({ $0.contains(first, tolerance: tolerance) }) { return first }

    // On a full-width interval either endpoint can represent the same
    // periodic coordinate. Test the alternatives jointly against every plane.
    for i in [0.0, -1.0, 1.0] where x.contains(u + i)
    {
      for j in [0.0, -1.0, 1.0] where y.contains(v + j)
      {
        for k in [0.0, -1.0, 1.0] where z.contains(w + k)
        {
          if i == 0 && j == 0 && k == 0 { continue }
          let candidate = SIMD3(u + i, v + j, w + k)
          if planes.allSatisfy({ $0.contains(candidate, tolerance: tolerance) }) { return candidate }
        }
      }
    }
    return nil
  }

  private struct Interval
  {
    let lower: Double
    let upper: Double
    let openLeft: Bool
    let openRight: Bool

    init(_ range: (Int, Int), tolerance: Double)
    {
      openLeft = range.0 % 2 != 0
      openRight = range.1 % 2 != 0
      lower = Double(range.0 - abs(range.0 % 2)) / 48.0 - (openLeft ? 0 : tolerance)
      upper = Double(range.1 - abs(range.1 % 2)) / 48.0 + (openRight ? 0 : tolerance)
    }

    func contains(_ value: Double) -> Bool
    {
      return (openLeft ? lower < value : lower <= value) && (openRight ? value < upper : value <= upper)
    }

    func image(_ value: Double) -> Double?
    {
      if contains(value) { return value }
      let centred = value - rint(value)
      if contains(centred) { return centred }
      if contains(centred + 1) { return centred + 1 }
      if contains(centred - 1) { return centred - 1 }
      return nil
    }
  }

  /// Use the standard Hall setting for this International space-group number.
  public static func isInsideIUCAsymmetricUnitCell(number: Int, point: SIMD3<Double>, precision eps: Double = 1e-2) -> Bool
  {
    guard let hall = SKSpacegroup.HallNumberFromSpaceGroupNumber(number) else { return false }
    return SKSpacegroup.spaceGroupData[hall].asymmetricUnit.contains(point, tolerance: eps)
  }
}
