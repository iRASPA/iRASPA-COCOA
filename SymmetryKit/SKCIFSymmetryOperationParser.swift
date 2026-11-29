/*************************************************************************************************************
 The MIT License
 
 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.
 *************************************************************************************************************/

import Foundation
import simd
import MathKit

public enum SKCIFSymmetryOperationParserError: Error
{
  case invalidFormat(String)
  case invalidCoefficient(String)
}

/// Parses CIF symmetry strings such as `'+x,+y,+z'` or `'1/2+x,1/2+y,+z'` into `SKSeitzIntegerMatrix`.
public enum SKCIFSymmetryOperationParser
{
  /// The operation of a CIF symmetry string, with its translation in 24ths wrapped into the cell.
  ///
  /// The expression is read by SKSpacegroup.parseCifSymmetryOperation: terms are joined by a sign ("xx" was read as
  /// 2x, "x1/2" as x+1/2), the number of fields is three ("x,y,z," has four), a number that does not fit is refused
  /// (it trapped), and the rotation part has determinant +-1 ("x,x,x" and "2x,y,z" are no symmetry operations).
  public static func parse(_ xyz: String) throws -> SKSeitzIntegerMatrix
  {
    guard let operation: SKSeitzMatrix = SKSpacegroup.parseCifSymmetryOperation(xyz) else
    {
      throw SKCIFSymmetryOperationParserError.invalidFormat(xyz)
    }
    return SKSeitzIntegerMatrix(rotation: operation.rotation, translation: operation.translation)
  }
  
  public static func parseOperations(_ xyzStrings: [String]) throws -> [SKSeitzIntegerMatrix]
  {
    var operations: [SKSeitzIntegerMatrix] = []
    operations.reserveCapacity(xyzStrings.count)
    for xyz in xyzStrings
    {
      operations.append(try parse(xyz))
    }
    return operations
  }
}
