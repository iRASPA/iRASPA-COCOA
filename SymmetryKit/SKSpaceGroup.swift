/*************************************************************************************************************
 The MIT License
 
 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.
 
 D.Dubbeldam@uva.nl      http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 J.Vreede@uva.nl      https://www.uva.nl/en/profile/v/r/j.vreede/j.vreede.html
 S.Calero@tue.nl         https://www.tue.nl/en/research/researchers/sofia-calero/
 t.j.h.vlugt@tudelft.nl  http://homepage.tudelft.nl/v9k6y
 
 Permission is hereby granted, free of charge, to any person
 obtaining a copy of this software and associated documentation
 files (the "Software"), to deal in the Software without
 restriction, including without limitation the rights to use,
 copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the
 Software is furnished to do so, subject to the following
 conditions:
 
 The above copyright notice and this permission notice shall be
 included in all copies or substantial portions of the Software.
 
 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
 OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
 NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
 HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
 OTHER DEALINGS IN THE SOFTWARE.
 *************************************************************************************************************/

import Foundation
import simd
import MathKit


// Spacegroup determination
// ======================================================================================
//
// Assumption
// ----------
// The configuration in question is originally described using some basis B with basis vectors a, b, and c. The atoms of the configuration are
// described by triplets of fractional coordinates with respect to the basis B. This basis B is purely descriptive and does not follow the 
// crystallographic conventions; in particular, there may exist additional translational symmetries.
//
//
// Step 1
// ------
// In order to reach a standard description of the structure, a primitive cell must be obtained as a first step. Since we cannot assume that 
// the initial cell constants reflect the lattice symmetry as for a conventional unit cell, we cannot use standard crystallographic methods
// (e.g. cell reduction) for this purpose. Instead, the full translational symmetry has to be obtained from the translations of the configuration.
// If one uses a non- primitive cell [e.g. exhibiting trivial symmetries such as  (x +1/2, y, z]), it is not guaranteed that all symmetries
// will be found, one might end up with only a subgroup of the space group (R. Hundt, "Determination of symmetries and idealized cell parameters
// for simulated structures", J. Appl. Cryst., 32, 413-416, 1999)
//
// Step 2
// ------
// The symmetry elements of the lattice are determined.
//
// Step 3
// ------
// The symmetry elements of the actual configuration are determined by eleminating lattice symmetries that do not hold for the atomic positions.





extension String
{
  func replace(_ string:String, replacement:String) -> String
  {
    return self.replacingOccurrences(of: string, with: replacement, options: NSString.CompareOptions.literal, range: nil)
  }
  
  func removeWhitespace() -> String
  {
    return self.replace(" ", replacement: "")
  }
}




public struct SKSpacegroup
{
  public var spaceGroupSetting: SKSpaceGroupSetting
  /// When set, symmetry expansion uses the CIF `_symmetry_equiv_pos_as_xyz` operations instead of the database encoding.
  public var cifSymmetryOperations: [SKSeitzIntegerMatrix]? = nil
  var angleTolerance: Double = -1.0
  
  
  public enum Centring: Int
  {
    case none = 0
    case primitive = 1 // primitive (multiplicity: 1)
    case body = 2      // body centred (multiplicity: 2)
    case face = 3      // All-face centred (multiplicity: 4)
    case a_face = 4    // A-face centred (multiplicity: 2)
    case b_face = 5    // B-face centred (multiplicity: 2)
    case c_face = 6    // C-face centred (multiplicity: 2)
    case base = 7      // I,A,B,C
    
    case r = 8         // Rhombohedrally centred (hexagonal axes, multiplicity: 3) or Primitive (rhombohedral axes, multiplicity: 1)
    case h = 9         // Hexagonally centred (multiplicity: 3)
    case d = 10        // Rhombohedrally centred (multiplicity: 3)
  }
  
  enum monoclinicConvention: Int
  {
    case b = 0           // a(b)c
    case b_minus = 1     // c(-b)a
    case c = 2           // ab(c)
    case c_minus = 3     // ba(-c)
    case a = 4           // (a)bc
    case a_minus = 5     // (-a)cb
  }
  
  enum monoclinicCellConvention: Int
  {
    case cell_1 = 0
    case cell_2 = 1
    case cell_3 = 2
  }

  enum orthorhombicConvention: Int
  {
    case abc = 0          // abc
    case ba_c = 1         // ba-c
    case cab = 2          // cab
    case _cba = 3         // -cba
    case bca = 4          // bca
    case a_cb = 5         // a-cb
  }
  
  
  enum originConvention: Int
  {
    case first = 0
    case second = 1
  }

  enum axesConvention: Int
  {
    case hexagonal = 0
    case rhombohedral = 1
  }
  
  public init?(Hall: String)
  {
    guard let HallNumber: Int = SKSpacegroup.HallNumber(Hall) else {return nil}
    self.spaceGroupSetting = SKSpacegroup.spaceGroupData[HallNumber]
  }
  
  public init?(H_M: String)
  {
    guard let HallNumber: Int = SKSpacegroup.HallNumberFromHMString(H_M) else {return nil}
    self.spaceGroupSetting = SKSpacegroup.spaceGroupData[HallNumber]
  }
  
  public init()
  {
    self.spaceGroupSetting = SKSpacegroup.spaceGroupData[1]
  }
  
  /// The setting numbered 'HallNumber'. The table holds the settings 1..530 (and a placeholder at 0); a number
  /// beyond it used to be read past the end of the table (after an assert that a release build drops) and now gives
  /// P 1, an initializer that cannot fail being what the callers rely on.
  public init(HallNumber: Int, cifSymmetryOperations: [SKSeitzIntegerMatrix]? = nil)
  {
    self.spaceGroupSetting = (HallNumber >= 0 && HallNumber < SKSpacegroup.spaceGroupData.count) ? SKSpacegroup.spaceGroupData[HallNumber] : SKSpacegroup.spaceGroupData[1]
    self.cifSymmetryOperations = cifSymmetryOperations
  }
  
  public init?(number: Int)
  {
    guard let HallNumber: Int = SKSpacegroup.HallNumberFromSpaceGroupNumber(number) else {return nil}
    self.spaceGroupSetting = SKSpacegroup.spaceGroupData[HallNumber]
  }
  
  /// The setting numbered 'HallNumber', or the placeholder "unknown" for a number outside the table.
  static func checkedSetting(_ HallNumber: Int) -> SKSpaceGroupSetting
  {
    return (HallNumber >= 0 && HallNumber < SKSpacegroup.spaceGroupData.count) ? SKSpacegroup.spaceGroupData[HallNumber] : SKSpacegroup.spaceGroupData[0]
  }
  
  // MARK: symbol lookups
  
  private static func simplified(_ string: String) -> String
  {
    return string.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
  }
  
  private static func matchSpacegroup(_ spaceSearchGroupString: String, _ storedSpaceGroupString: String) -> Bool
  {
    return storedSpaceGroupString == spaceSearchGroupString ||
           "'" + storedSpaceGroupString + "'" == spaceSearchGroupString ||
           "\"" + storedSpaceGroupString + "\"" == spaceSearchGroupString
  }
  
  /// Whether 'qualifier' (lower case, as "ba-c", "2" or "r") names this setting: its axis qualifier, or its origin
  /// choice (stored as the number 1 or 2)
  private static func settingHasQualifier(_ setting: SKSpaceGroupSetting, _ qualifier: String) -> Bool
  {
    if setting.qualifier.lowercased() == qualifier {return true}
    let ext: UInt8 = setting.ext
    if ext == 0 {return false}
    let extQualifier: String = (ext > 0 && ext < 10) ? String(Int(ext)) : String(UnicodeScalar(ext)).lowercased()
    // A double glide can give two axis settings the same name. Accept
    // both the origin and axis qualifier together, e.g. Ccce:2ba-c.
    return extQualifier == qualifier || extQualifier + setting.qualifier.lowercased() == qualifier
  }
  
  /// Splits a trailing ":qualifier" off a (lower-case, simplified) symbol; a quoted symbol closes after the qualifier
  private static func splitQualifier(_ symbol: inout String) -> String
  {
    var qualifier: String = ""
    if let colon: String.Index = symbol.lastIndex(of: ":")
    {
      qualifier = simplified(String(symbol[symbol.index(after: colon)...]))
      symbol = simplified(String(symbol[..<colon]))
      if let last: Character = qualifier.last, (last == "'" || last == "\""), symbol.first == last
      {
        symbol.append(last)
        qualifier.removeLast()
        qualifier = simplified(qualifier)
      }
    }
    return qualifier
  }
  
  /// The number of the setting with the given Hall symbol.
  ///
  /// Three pairs of origin-choice-1 settings of group 68 (C c c e, A e a a, B b e b)
  /// share a Hall symbol, their operations being identical; the bare symbol gives the first of a pair, and a
  /// setting qualifier after a colon ("C 2 2 -1ac :ba-c") selects the other, as for the Hermann-Mauguin symbols.
  public static func HallNumber(_ string: String) -> Int?
  {
    var spaceSearchGroupString: String = simplified(string).lowercased()
    let qualifier: String = splitQualifier(&spaceSearchGroupString)
    let spaceStrippedSearchString: String = spaceSearchGroupString.removeWhitespace()
    
    // Every symbol is compared as written before any is compared with its spaces removed: the stripped forms collide
    // (" P 3 2" of P 3 1 2 and " P 32" of P 3_2 both become "p32"), so a stripped match of an earlier setting must not
    // pre-empt an exact match of a later one. The stripped pass serves symbols written like "P21/c".
    for stripped in [false, true]
    {
      // entry 0 is the placeholder "unknown", which has no operations: matched, it expanded every atom to none
      for i in 1...530
      {
        let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[i]
        if !qualifier.isEmpty && !settingHasQualifier(setting, qualifier) {continue}
        var storedSpaceGroupString: String = simplified(setting.Hall).lowercased()
        if stripped {storedSpaceGroupString = storedSpaceGroupString.removeWhitespace()}
        if matchSpacegroup(stripped ? spaceStrippedSearchString : spaceSearchGroupString, storedSpaceGroupString)
        {
          return i
        }
      }
    }
    return nil
  }
  
  /// The number of the setting with the given Hermann-Mauguin symbol.
  ///
  /// The symbol may carry a setting qualifier after a colon, as in "F d -3 m :2" or "R -3 m :R"; several settings
  /// share a bare symbol (the two origin choices, the hexagonal and rhombohedral axes, the axis permutations), so
  /// the qualifier selects among them and, without one, the standard setting is preferred.
  public static func HallNumberFromHMString(_ string: String) -> Int?
  {
    var spaceSearchGroupString: String = simplified(string).lowercased()
    let qualifier: String = splitQualifier(&spaceSearchGroupString)
    let spaceStrippedSearchString: String = spaceSearchGroupString.removeWhitespace()
    
    // Two passes, as in HallNumber: the symbols as written first, and only when none matches, with the spaces removed
    // (the stripped forms collide, "P 3 1 2" and "P 31 1 2" both becoming "p312")
    for stripped in [false, true]
    {
      var firstMatch: Int? = nil
      for i in 1...530
      {
        let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[i]
        var storedSpaceGroupString: String = simplified(setting.HM).lowercased()
        if stripped {storedSpaceGroupString = storedSpaceGroupString.removeWhitespace()}
        let searchString: String = stripped ? spaceStrippedSearchString : spaceSearchGroupString
        
        var matches: Bool = matchSpacegroup(searchString, storedSpaceGroupString)
        if !matches, let legacy = setting.legacyHM
        {
          let alias = legacy.lowercased()
          matches = matchSpacegroup(searchString, stripped ? alias.removeWhitespace() : alias)
        }
        // the H-prefixed symbol of the hexagonal-axes setting ("H -3 m", and without spaces "H-3m")
        if !matches && setting.qualifier == "H" && !storedSpaceGroupString.isEmpty
        {
          matches = matchSpacegroup(searchString, "h" + storedSpaceGroupString.dropFirst())
        }
        if !matches {continue}
        
        if !qualifier.isEmpty
        {
          if settingHasQualifier(setting, qualifier) {return i}
          continue
        }
        if setting.standard {return i}
        if firstMatch == nil {firstMatch = i}
      }
      if let firstMatch: Int = firstMatch {return firstMatch}
    }
    return nil
  }
  
  public static func HallNumberFromSpaceGroupNumber(_ number: Int) -> Int?
  {
    if number > 0 && number <= 230
    {
      return SKSpacegroup.spaceGroupHallData[number]?.first
    }
    return nil
  }
  
  /// The centring as the database stores it for the setting the symbol names: a rhombohedral group on rhombohedral
  /// axes ("R -3 m :R") is a primitive lattice there, and an H-prefixed symbol is its hexagonal-axes setting (as
  /// HallNumberFromHMString reads it), which the database stores as an R lattice; no setting is H-centred
  public static func centringFromHMString(_ string: String) -> Centring
  {
    var hmString: String = String(string.filter{!($0 == "'" || $0 == "\"" || $0.isWhitespace)})
    if hmString.isEmpty {return .primitive}
    
    var qualifier: String = ""
    if let colon: String.Index = hmString.lastIndex(of: ":")
    {
      qualifier = String(hmString[hmString.index(after: colon)...]).lowercased()
      hmString = String(hmString[..<colon])
    }
    guard let first: Character = hmString.uppercased().first else {return .primitive}
    
    switch(first)
    {
    case "P":
      return .primitive
    case "I":
      return .body
    case "F":
      return .face
    case "A":
      return .a_face
    case "B":
      return .b_face
    case "C":
      return .c_face
    case "R":
      return qualifier == "r" ? .primitive : .r
    case "H":
      return .r
    default:
      return .primitive
    }
  }
  
  // MARK: symmetry operations as listed in a CIF
  
  /// A number in a CIF symmetry operation: an integer, a fraction "1/2", or a decimal "0.5" or ".5"
  private static func parseCifRational(_ expression: [UInt8], _ position: inout Int) -> Double?
  {
    func isDigit(_ c: UInt8) -> Bool {return c >= 48 && c <= 57}
    
    let start: Int = position
    while position < expression.count && isDigit(expression[position])
    {
      position += 1
    }
    if position < expression.count && expression[position] == UInt8(ascii: ".")
    {
      position += 1
      let fractionStart: Int = position
      while position < expression.count && isDigit(expression[position])
      {
        position += 1
      }
      if position == start + 1 && position == fractionStart
      {
        return nil  // a lone '.'
      }
      // a number that does not fit is no number
      guard let value: Double = Double(String(decoding: expression[start..<position], as: UTF8.self)), value.isFinite else {return nil}
      return value
    }
    if position == start
    {
      return nil
    }
    
    // (an integer that does not fit in 32 bits is no number)
    guard let numerator: Int32 = Int32(String(decoding: expression[start..<position], as: UTF8.self)) else {return nil}
    if position < expression.count && expression[position] == UInt8(ascii: "/")
    {
      position += 1
      let denominatorStart: Int = position
      while position < expression.count && isDigit(expression[position])
      {
        position += 1
      }
      if position == denominatorStart
      {
        return nil
      }
      guard let denominator: Int32 = Int32(String(decoding: expression[denominatorStart..<position], as: UTF8.self)) else {return nil}
      if denominator == 0
      {
        return nil
      }
      return Double(numerator) / Double(denominator)
    }
    
    return Double(numerator)
  }
  
  private static func parseCifCoordinateExpression(_ string: String) -> (coefficients: SIMD3<Int32>, translation: Double)?
  {
    let expression: [UInt8] = [UInt8](string.filter{!$0.isWhitespace}.utf8)
    if expression.isEmpty
    {
      return nil
    }
    
    var coefficients: SIMD3<Int32> = SIMD3<Int32>(0, 0, 0)
    var translation: Double = 0.0
    var position: Int = 0
    while position < expression.count
    {
      var sign: Int32 = 1
      if expression[position] == UInt8(ascii: "+")
      {
        position += 1
      }
      else if expression[position] == UInt8(ascii: "-")
      {
        sign = -1
        position += 1
      }
      else if position > 0
      {
        // terms are joined by a sign: "xx" was read as 2x and "x1/2" as x+1/2
        return nil
      }
      
      if position >= expression.count
      {
        return nil
      }
      
      if (expression[position] >= 48 && expression[position] <= 57) || expression[position] == UInt8(ascii: ".")
      {
        guard let value: Double = parseCifRational(expression, &position) else {return nil}
        translation += Double(sign) * value
        continue
      }
      
      switch(expression[position])
      {
      case UInt8(ascii: "x"), UInt8(ascii: "X"):
        coefficients.x += sign
      case UInt8(ascii: "y"), UInt8(ascii: "Y"):
        coefficients.y += sign
      case UInt8(ascii: "z"), UInt8(ascii: "Z"):
        coefficients.z += sign
      default:
        return nil
      }
      position += 1
    }
    
    return (coefficients, translation)
  }
  
  /// The operation that a CIF lists as, e.g., '-x,1/2+y,-z+0.25', or nil for what is no symmetry operation
  /// (a malformed expression, or a rotation part that does not map the lattice onto itself). Nothing is thrown.
  public static func parseCifSymmetryOperation(_ string: String) -> SKSeitzMatrix?
  {
    var expression: String = String(string.filter{!$0.isWhitespace})
    if expression.count >= 2,
       let first: Character = expression.first, let last: Character = expression.last,
       (first == "'" && last == "'") || (first == "\"" && last == "\"")
    {
      expression = String(expression.dropFirst().dropLast())
    }
    
    // the last field also when it is empty: "x,y,z," has four fields
    let coordinates: [String] = expression.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    if coordinates.count != 3
    {
      return nil
    }
    
    var parsed: [(coefficients: SIMD3<Int32>, translation: Double)] = []
    for coordinate in coordinates
    {
      guard let parsedCoordinate = parseCifCoordinateExpression(coordinate) else {return nil}
      parsed.append(parsedCoordinate)
    }
    
    let rotation: SKRotationMatrix = SKRotationMatrix([SIMD3<Int32>(parsed[0].coefficients.x, parsed[1].coefficients.x, parsed[2].coefficients.x),
                                                       SIMD3<Int32>(parsed[0].coefficients.y, parsed[1].coefficients.y, parsed[2].coefficients.y),
                                                       SIMD3<Int32>(parsed[0].coefficients.z, parsed[1].coefficients.z, parsed[2].coefficients.z)])
    // a symmetry operation maps the lattice onto itself: "x,x,x" (determinant 0) and "2x,y,z" are none
    if abs(rotation.determinant) != 1
    {
      return nil
    }
    return SKSeitzMatrix(rotation: rotation, translation: SIMD3<Double>(parsed[0].translation, parsed[1].translation, parsed[2].translation))
  }
  
  /// The setting of the group that the listed operations form, up to an origin shift and a change of basis.
  ///
  /// Preference among the settings that match (origin choice 1 and 2, or the axis permutations of a monoclinic or
  /// orthorhombic group, all match): the setting that reproduces the operations as listed, with no origin shift in
  /// the given basis; otherwise the standard setting; otherwise the first match.
  public static func HallNumberFromSymmetryOperations(_ operations: [SKSeitzMatrix], lattice: double3x3, centering: Centring, internationalNumber: Int? = nil, symmetryPrecision: Double = 1e-2) -> Int?
  {
    if operations.isEmpty
    {
      return nil
    }
    
    var hallNumbers: [Int] = []
    if let internationalNumber: Int = internationalNumber, internationalNumber > 0 && internationalNumber <= 230
    {
      hallNumbers = SKSpacegroup.spaceGroupHallData[internationalNumber] ?? []
    }
    else
    {
      for internationalTableNumber in 1...230
      {
        hallNumbers += SKSpacegroup.spaceGroupHallData[internationalTableNumber] ?? []
      }
    }
    
    var standardMatch: Int? = nil
    var firstMatch: Int? = nil
    for hallNumber in hallNumbers
    {
      // (listed operations: the precision is a tolerance on their fractional translations, the rounding of "0.3333")
      if matchSpaceGroup(HallNumber: hallNumber, lattice: lattice, centering: centering, seitzMatrices: operations, symmetryPrecision: symmetryPrecision, fractionalPrecision: true) == nil
      {
        continue
      }
      
      if let shift: SIMD3<Double> = ((try? getOriginShift(HallNumber: hallNumber, centering: centering, changeOfBasis: SKRotationalChangeOfBasis.identity, seitzMatrices: operations, metric: double3x3(1.0), symmetryPrecision: symmetryPrecision)) ?? nil),
         abs(shift.x - rint(shift.x)) < symmetryPrecision && abs(shift.y - rint(shift.y)) < symmetryPrecision && abs(shift.z - rint(shift.z)) < symmetryPrecision
      {
        return hallNumber
      }
      
      if firstMatch == nil {firstMatch = hallNumber}
      if standardMatch == nil && SKSpacegroup.spaceGroupData[hallNumber].standard
      {
        standardMatch = hallNumber
      }
    }
    
    return standardMatch ?? firstMatch
  }
  
  public var number: Int
  {
    get
    {
      return Int(self.spaceGroupSetting.spaceGroupNumber)
    }
  }
  
  
  public var searchGenerators: [SKSeitzIntegerMatrix]
  {
    let symmetryOperationsSet: SKIntegerSymmetryOperationSet = SKIntegerSymmetryOperationSet(spaceGroupSetting: self.spaceGroupSetting, centroSymmetric: false)
    
    let holedry: SKPointGroup.Holohedry = self.spaceGroupSetting.pointGroup.holohedry
    

    if let generatorSet: (required: [SKRotationMatrix], optional: [SKRotationMatrix]) = SKRotationMatrix.generators[holedry]
    {
      var generatorList: [SKSeitzIntegerMatrix] = []
        
      for generator in generatorSet.required
      {
        let requiredRotationMatrices: [SKSeitzIntegerMatrix] = symmetryOperationsSet.operations.filter{$0.rotation.proper == generator}
        if requiredRotationMatrices.isEmpty
        {
          continue
        }
        generatorList.append(requiredRotationMatrices.first!)
        
        for generator in generatorSet.optional
        {
          let foundRotationMatrices: [SKSeitzIntegerMatrix] = symmetryOperationsSet.operations.filter{$0.rotation.proper == generator}
          if !foundRotationMatrices.isEmpty
          {
            generatorList.append(foundRotationMatrices.first!)
          }
        }
        
        if generatorList.isEmpty
        {
          continue
        }
        
        
        let centroSymmetric: Bool = SKPointGroup.pointGroupData[spaceGroupSetting.pointGroupNumber].centrosymmetric
        
        if centroSymmetric
        {
          let symmetryOperationsSet: SKIntegerSymmetryOperationSet = SKIntegerSymmetryOperationSet(spaceGroupSetting: self.spaceGroupSetting, centroSymmetric: true)
          let inversionMatrices: [SKSeitzIntegerMatrix] = symmetryOperationsSet.operations.filter{$0.rotation == SKRotationMatrix.inversionIdentity}
          if !inversionMatrices.isEmpty
          {
            generatorList.append(inversionMatrices.first!)
          }
        }
      
        return generatorList
      }
    }
    
    return []
  }
  
  public func listOfSymmetricPositions(_ pos: SIMD3<Double>) -> [SIMD3<Double>]
  {
    let seitzMatrices: SKIntegerSymmetryOperationSet
    if let cifSymmetryOperations = self.cifSymmetryOperations
    {
      seitzMatrices = SKIntegerSymmetryOperationSet(operations: cifSymmetryOperations)
    }
    else
    {
      seitzMatrices = self.spaceGroupSetting.fullSeitzMatrices
    }
    let m: Int = seitzMatrices.operations.count
    
    var positions: [SIMD3<Double>] = [SIMD3<Double>](repeating: SIMD3<Double>(), count: m)
    
    for (i, seitzMatrix) in seitzMatrices.operations.enumerated()
    {
      positions[i] = seitzMatrix * SIMD3<Double>(x: pos.x, y: pos.y, z: pos.z)
    }
    return positions
  }

  /// True when the spacegroup has only the identity operation (P1).
  public var isP1: Bool
  {
    if let cifOps: [SKSeitzIntegerMatrix] = self.cifSymmetryOperations
    {
      return cifOps.count <= 1
    }
    return self.spaceGroupSetting.fullSeitzMatrices.operations.count <= 1
  }

  private static let allHallOperationSets: [Set<SKSeitzIntegerMatrix>] = {
    return SKSpacegroup.spaceGroupData.enumerated().map { (index, setting) in
      if index == 0 { return Set<SKSeitzIntegerMatrix>() }
      return Set(setting.fullSeitzMatrices.operations)
    }
  }()

  private static let subgroupCacheLock: NSLock = NSLock()
  private static var compatibleSubgroupCache: [Int: Set<Int>] = [:]

  /// Exact set of Seitz integer operations defining this spacegroup.
  public func operationSet() -> Set<SKSeitzIntegerMatrix>
  {
    if let cifOps: [SKSeitzIntegerMatrix] = self.cifSymmetryOperations
    {
      return Set(cifOps)
    }
    let hall: Int = self.spaceGroupSetting.number
    if hall > 0 && hall < Self.allHallOperationSets.count
    {
      return Self.allHallOperationSets[hall]
    }
    return Set(self.spaceGroupSetting.fullSeitzMatrices.operations)
  }

  /// True when every symmetry operation of `self` is contained in `parent` (exact same-cell subgroup `H <= G`).
  public func isSubgroup(of parent: SKSpacegroup) -> Bool
  {
    let childOps: Set<SKSeitzIntegerMatrix> = self.operationSet()
    let parentOps: Set<SKSeitzIntegerMatrix> = parent.operationSet()
    guard !childOps.isEmpty, parentOps.count >= childOps.count, parentOps.count % childOps.count == 0 else
    {
      return false
    }
    return childOps.isSubset(of: parentOps)
  }

  /// Returns all Hall numbers (1...530) whose spacegroups are exact subgroups of `self` in the same cell setting
  /// (`ops(H) ⊆ ops(G)`), so reducing symmetry to any of them preserves the exact same atomic positions.
  public func compatibleSubgroupHallNumbers() -> Set<Int>
  {
    let hallNumber: Int = self.spaceGroupSetting.number
    if self.cifSymmetryOperations == nil && hallNumber > 0 && hallNumber < Self.allHallOperationSets.count
    {
      Self.subgroupCacheLock.lock()
      if let cached: Set<Int> = Self.compatibleSubgroupCache[hallNumber]
      {
        Self.subgroupCacheLock.unlock()
        return cached
      }
      Self.subgroupCacheLock.unlock()
    }

    let parentOps: Set<SKSeitzIntegerMatrix> = self.operationSet()
    let parentOrder: Int = parentOps.count
    var compatible: Set<Int> = []
    if parentOrder > 0
    {
      for h in 1..<Self.allHallOperationSets.count
      {
        let candidateOps: Set<SKSeitzIntegerMatrix> = Self.allHallOperationSets[h]
        let candidateOrder: Int = candidateOps.count
        if candidateOrder > 0 && candidateOrder <= parentOrder && parentOrder % candidateOrder == 0
        {
          if candidateOps.isSubset(of: parentOps)
          {
            compatible.insert(h)
          }
        }
      }
    }

    if self.cifSymmetryOperations == nil && hallNumber > 0 && hallNumber < Self.allHallOperationSets.count
    {
      Self.subgroupCacheLock.lock()
      Self.compatibleSubgroupCache[hallNumber] = compatible
      Self.subgroupCacheLock.unlock()
    }
    return compatible
  }

  /// Returns the IT spacegroup numbers (1...230) that have at least one Hall setting in `compatibleHallNumbers`.
  public static func compatibleSpaceGroupNumbers(from compatibleHallNumbers: Set<Int>) -> Set<Int>
  {
    var numbers: Set<Int> = []
    for h in compatibleHallNumbers where h > 0 && h < SKSpacegroup.spaceGroupData.count
    {
      numbers.insert(SKSpacegroup.spaceGroupData[h].spaceGroupNumber)
    }
    return numbers
  }

  /// Returns the conventional Hall setting for `spaceGroupNumber` if it is compatible, otherwise the first
  /// compatible Hall setting for that spacegroup number, falling back to the conventional setting if none are compatible.
  public static func preferredCompatibleHallNumber(forSpaceGroupNumber number: Int, compatibleHallNumbers: Set<Int>) -> Int
  {
    let conventional: Int = SKSpacegroup.HallSymbolForConventionalSpaceGroupNumber(number)
    if compatibleHallNumbers.contains(conventional)
    {
      return conventional
    }
    let base: Int = SKSpacegroup.BaseHallSymbolForSpaceGroupNumber(number)
    let count: Int = SKSpacegroup.spacegroupQualifiers(number: number).count
    if base > 0 && count > 0
    {
      for offset in 0..<count
      {
        let h: Int = base + offset
        if compatibleHallNumbers.contains(h)
        {
          return h
        }
      }
    }
    return conventional
  }

  /// Returns all spacegroup symmetry operations `(R_frac, t_frac)` in fractional coordinates,
  /// using the same operation set as `listOfSymmetricPositions(_:)`.
  public func symmetryOperationsFractional() -> [(rotation: double3x3, translation: SIMD3<Double>)]
  {
    let operations: [SKSeitzIntegerMatrix]
    if let cifOps: [SKSeitzIntegerMatrix] = self.cifSymmetryOperations
    {
      operations = cifOps
    }
    else
    {
      operations = self.spaceGroupSetting.fullSeitzMatrices.operations
    }

    var result: [(rotation: double3x3, translation: SIMD3<Double>)] = []
    result.reserveCapacity(operations.count)
    for op in operations
    {
      let r: SKRotationMatrix = op.rotation
      let c0: SIMD3<Double> = SIMD3<Double>(Double(r[0][0]), Double(r[0][1]), Double(r[0][2]))
      let c1: SIMD3<Double> = SIMD3<Double>(Double(r[1][0]), Double(r[1][1]), Double(r[1][2]))
      let c2: SIMD3<Double> = SIMD3<Double>(Double(r[2][0]), Double(r[2][1]), Double(r[2][2]))
      let rot: double3x3 = double3x3(columns: (c0, c1, c2))
      let trans: SIMD3<Double> = SIMD3<Double>(
        Double(op.translation.x) / 24.0,
        Double(op.translation.y) / 24.0,
        Double(op.translation.z) / 24.0
      )
      result.append((rot, trans))
    }
    return result
  }

  /// Computes the site-symmetry projector in fractional coordinates for an atom at `fractionalPosition`.
  /// All spacegroup operations `(R, t)` leaving `fractionalPosition` invariant modulo Z^3 (within `tolerance`)
  /// form the site-symmetry stabilizer `G_x`; `projector = (1 / |G_x|) * sum(R)` projects fractional displacements
  /// onto the Wyckoff subspace that preserves multiplicity.
  public func siteSymmetryFractionalProjector(at fractionalPosition: SIMD3<Double>,
                                              tolerance: Double = 1e-3) -> (projector: double3x3, stabilizerOrder: Int)
  {
    let operations: [SKSeitzIntegerMatrix]
    if let cifOps: [SKSeitzIntegerMatrix] = self.cifSymmetryOperations
    {
      operations = cifOps
    }
    else
    {
      operations = self.spaceGroupSetting.fullSeitzMatrices.operations
    }

    if operations.count <= 1
    {
      return (double3x3(diagonal: SIMD3<Double>(1.0, 1.0, 1.0)), 1)
    }

    var sumR: double3x3 = double3x3(0.0)
    var count: Int = 0
    for op in operations
    {
      let mapped: SIMD3<Double> = op * fractionalPosition
      var diff: SIMD3<Double> = mapped - fractionalPosition
      diff -= round(diff)
      if max(abs(diff.x), max(abs(diff.y), abs(diff.z))) < tolerance
      {
        let r: SKRotationMatrix = op.rotation
        let c0: SIMD3<Double> = SIMD3<Double>(Double(r[0][0]), Double(r[0][1]), Double(r[0][2]))
        let c1: SIMD3<Double> = SIMD3<Double>(Double(r[1][0]), Double(r[1][1]), Double(r[1][2]))
        let c2: SIMD3<Double> = SIMD3<Double>(Double(r[2][0]), Double(r[2][1]), Double(r[2][2]))
        sumR += double3x3(columns: (c0, c1, c2))
        count += 1
      }
    }

    if count <= 1
    {
      return (double3x3(diagonal: SIMD3<Double>(1.0, 1.0, 1.0)), 1)
    }

    let invCount: Double = 1.0 / Double(count)
    let proj: double3x3 = double3x3(columns: (
      sumR.columns.0 * invCount,
      sumR.columns.1 * invCount,
      sumR.columns.2 * invCount
    ))
    return (proj, count)
  }
  
  
  public static func listOfTranslationVectors(_ setting: SKSpaceGroupSetting) -> [SIMD3<Int32>]
  {
    guard setting.Hall.count >= 2 else { return [SIMD3<Int32>(0,0,0)] }
    let index = setting.Hall.index(setting.Hall.startIndex, offsetBy: 1)
   
    switch(setting.Hall[index])
    {
    case "A":
      return [SIMD3<Int32>(0,0,0),SIMD3<Int32>(0,12,12)]
    case "B":
      return [SIMD3<Int32>(0,0,0),SIMD3<Int32>(12,0,12)]
    case "C":
      return [SIMD3<Int32>(0,0,0),SIMD3<Int32>(12,12,0)]
    case "I":
      return [SIMD3<Int32>(0,0,0),SIMD3<Int32>(12,12,12)]
    case "P":
      return [SIMD3<Int32>(0,0,0)]
    case "R":
      return [SIMD3<Int32>(0,0,0),SIMD3<Int32>(16,8,8),SIMD3<Int32>(8,16,16)]
    case "F":
      return [SIMD3<Int32>(0,0,0),SIMD3<Int32>(0,12,12),SIMD3<Int32>(12,0,12),SIMD3<Int32>(12,12,0)]
    default:
      return [SIMD3<Int32>(0,0,0)]
    }
  }
  
  public func expand(atoms: [(fractionalPosition: SIMD3<Double>, type: Int)], unitCell: double3x3, symmetryPrecision: Double = 1e-2) -> [(fractionalPosition: SIMD3<Double>, type: Int)]
  {
    var expandedAtoms: [(fractionalPosition: SIMD3<Double>, type: Int)] = []
    expandedAtoms.reserveCapacity(atoms.count * 192)
    
    for atom in atoms
    {
      let images: [SIMD3<Double>] = self.listOfSymmetricPositions(atom.fractionalPosition)
    
      for image in images
      {
        let symmetryAtom: (SIMD3<Double>, Int) = (fract(image), atom.type)
        expandedAtoms.append(symmetryAtom)
      }
    }
    return expandedAtoms
  }
  
  public func duplicatesRemoved(unitCell: double3x3, atoms2: [(fractionalPosition: SIMD3<Double>, type: Int)]) -> [(fractionalPosition: SIMD3<Double>, type: Int)]
  {
    let cutoff: Double = 3.0
    let offsets: [[Int]] = [[0,0,0],[1,0,0],[1,1,0],[0,1,0],[-1,1,0],[0,0,1],[1,0,1],[1,1,1],[0,1,1],[-1,1,1],[-1,0,1],[-1,-1,1],[0,-1,1],[1,-1,1]]
    
    let structureCell: SKCell = SKCell(unitCell: unitCell)
    let perpendicularWidths: SIMD3<Double> = structureCell.perpendicularWidths
    guard perpendicularWidths.x > 0.0001 && perpendicularWidths.y > 0.0001 && perpendicularWidths.z > 0.0001 else {return []}
        
    let numberOfCells: [Int] = [Int(perpendicularWidths.x/cutoff),Int(perpendicularWidths.y/cutoff),Int(perpendicularWidths.z/cutoff)]
    let totalNumberOfCells: Int = numberOfCells[0] * numberOfCells[1] * numberOfCells[2]
    
    var extendedAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, copy: Bool)] = atoms2.map{($0.fractionalPosition, $0.type, false)}
    
    if (numberOfCells[0]>=3 && numberOfCells[1]>=3 && numberOfCells[2]>=3)
    {
      let epsilon: Double = 1e-4
      let cutoffVector: SIMD3<Double> = SIMD3<Double>(x: epsilon+perpendicularWidths.x/Double(numberOfCells[0]), y: epsilon+perpendicularWidths.y/Double(numberOfCells[1]), z: epsilon+perpendicularWidths.z/Double(numberOfCells[2]))
      
      var head: [Int] = [Int](repeating: -1, count: totalNumberOfCells)
      var list: [Int] = [Int](repeating: -1, count: extendedAtoms.count)
      
      // create cell-list based on the bond-cutoff
      for i in 0..<extendedAtoms.count
      {
        extendedAtoms[i].copy  = true
        
        let position: SIMD3<Double> = perpendicularWidths * fract(extendedAtoms[i].fractionalPosition)
        
        let icell: Int = Int((position.x) / cutoffVector.x) +
          Int((position.y) / cutoffVector.y) * numberOfCells[0] +
          Int((position.z) / cutoffVector.z) * numberOfCells[1] * numberOfCells[0]
        
        list[i] = head[icell]
        head[icell] = i
      }
            
      for k1 in 0..<numberOfCells[0]
      {
        for k2 in 0..<numberOfCells[1]
        {
          for k3 in 0..<numberOfCells[2]
          {
            let icell_i: Int = k1 + k2 * numberOfCells[0] + k3 * numberOfCells[1] * numberOfCells[0]
            
            var i: Int = head[icell_i]
            while(i >= 0)
            {
              let posA: SIMD3<Double> = structureCell.convertToCartesian(extendedAtoms[i].fractionalPosition)
              
              // loop over neighboring cells
              for offset in offsets
              {
                let off: [Int] = [(k1 + offset[0]+numberOfCells[0]) % numberOfCells[0],
                                  (k2 + offset[1]+numberOfCells[1]) % numberOfCells[1],
                                  (k3 + offset[2]+numberOfCells[2]) % numberOfCells[2]]
                let icell_j: Int = off[0] + off[1] * numberOfCells[0] + off[2] * numberOfCells[1] * numberOfCells[0]
                
                var j: Int = head[icell_j]
                while(j >= 0)
                {
                  if((i < j) || (icell_i != icell_j))
                  {
                    let posB: SIMD3<Double> = structureCell.convertToCartesian(extendedAtoms[j].fractionalPosition)
                    let separationVector: SIMD3<Double> = posA - posB
                    let periodicSeparationVector: SIMD3<Double> = structureCell.applyUnitCellBoundaryCondition(separationVector)
                                        
                    let distance: Double = length(periodicSeparationVector)
                   
                    // Type atom as 'Double'
                    if (distance < 0.1)
                    {
                      extendedAtoms[i].copy = false
                    }
                  }
                  j=list[j]
                }
              }
              i=list[i]
            }
          }
        }
      }
    }
    else
    {
      for i in 0..<extendedAtoms.count
      {
        extendedAtoms[i].copy = true
        
        let posA: SIMD3<Double> = structureCell.convertToCartesian(extendedAtoms[i].fractionalPosition)
        
        for j in i+1..<extendedAtoms.count
        {
          let posB: SIMD3<Double> = structureCell.convertToCartesian(extendedAtoms[j].fractionalPosition)
          
          let separationVector: SIMD3<Double> = posA - posB
          let periodicSeparationVector: SIMD3<Double> = structureCell.applyUnitCellBoundaryCondition(separationVector)
          let distance: Double = length(periodicSeparationVector)
         
          // Type atom as 'Double'
          if (distance < 0.1)
          {
            extendedAtoms[i].copy = false
          }
        }
        
      }
    }
    
    return extendedAtoms.filter{$0.copy}.map{($0.fractionalPosition, $0.type)}
  }
  
  
  
  public static var HallSymbols: [String]
  {
    return SKSpacegroup.spaceGroupData.compactMap{String($0.number) + " " + $0.Hall}
  }
  
  public static var numbers: [String]
  {
    return Array(0...230).map{String(describing: $0)}
  }
  
  
  public static func spacegroupQualifiers(number: Int) -> [String]
  {
    return SKSpacegroup.spaceGroupData.filter{$0.spaceGroupNumber == number}.map{(($0.ext > 0) ? (String(describing: $0.ext) + ":") : "") + $0.qualifier}
  }
  
  // Note the starting space in the Hall-symbol. This is so Hall[1] is the cell type.
  // Generated using cctbx, run as: 'cctbx_build/bin/cctbx.python script.py'
  //
  // from cctbx import sgtbx
  // import sm_dict
  // def encode_xyz(xyz):
  //   return "".join(chr(sm_dict.keys.index(t)+ord('0')) for t in xyz.split(","))
  // for s in sgtbx.space_group_symbol_iterator():
  //   ext_ = s.extension()
  //   ext = ("'%s'" % ext_ if (ext_ and ext_ != '\0') else "0")
  //   qualif = '"%s"' % s.qualifier()
  //   hm = '"%s",' % s.hermann_mauguin()
  //   hall = '"%s"' % s.hall().replace('"', r'\"')
  //   sm = '""'.join(encode_xyz(m.as_xyz())
  //   for m in sgtbx.space_group(s.hall()).smx()
  //     if not m.is_unit_mx())
  //       print '{ %3d, %3s, %6s, %-13s %-17s,\n  "%s" },' % (
  //       s.number(), ext, qualif, hm, hall, sm)
  public static let spaceGroupData: [SKSpaceGroupSetting] =
  [
     SKSpaceGroupSetting.spaceGroupHall0,
     SKSpaceGroupSetting.spaceGroupHall1,
     SKSpaceGroupSetting.spaceGroupHall2,
     SKSpaceGroupSetting.spaceGroupHall3,
     SKSpaceGroupSetting.spaceGroupHall4,
     SKSpaceGroupSetting.spaceGroupHall5,
     SKSpaceGroupSetting.spaceGroupHall6,
     SKSpaceGroupSetting.spaceGroupHall7,
     SKSpaceGroupSetting.spaceGroupHall8,
     SKSpaceGroupSetting.spaceGroupHall9,
     SKSpaceGroupSetting.spaceGroupHall10,
     SKSpaceGroupSetting.spaceGroupHall11,
     SKSpaceGroupSetting.spaceGroupHall12,
     SKSpaceGroupSetting.spaceGroupHall13,
     SKSpaceGroupSetting.spaceGroupHall14,
     SKSpaceGroupSetting.spaceGroupHall15,
     SKSpaceGroupSetting.spaceGroupHall16,
     SKSpaceGroupSetting.spaceGroupHall17,
     SKSpaceGroupSetting.spaceGroupHall18,
     SKSpaceGroupSetting.spaceGroupHall19,
     SKSpaceGroupSetting.spaceGroupHall20,
     SKSpaceGroupSetting.spaceGroupHall21,
     SKSpaceGroupSetting.spaceGroupHall22,
     SKSpaceGroupSetting.spaceGroupHall23,
     SKSpaceGroupSetting.spaceGroupHall24,
     SKSpaceGroupSetting.spaceGroupHall25,
     SKSpaceGroupSetting.spaceGroupHall26,
     SKSpaceGroupSetting.spaceGroupHall27,
     SKSpaceGroupSetting.spaceGroupHall28,
     SKSpaceGroupSetting.spaceGroupHall29,
     SKSpaceGroupSetting.spaceGroupHall30,
     SKSpaceGroupSetting.spaceGroupHall31,
     SKSpaceGroupSetting.spaceGroupHall32,
     SKSpaceGroupSetting.spaceGroupHall33,
     SKSpaceGroupSetting.spaceGroupHall34,
     SKSpaceGroupSetting.spaceGroupHall35,
     SKSpaceGroupSetting.spaceGroupHall36,
     SKSpaceGroupSetting.spaceGroupHall37,
     SKSpaceGroupSetting.spaceGroupHall38,
     SKSpaceGroupSetting.spaceGroupHall39,
     SKSpaceGroupSetting.spaceGroupHall40,
     SKSpaceGroupSetting.spaceGroupHall41,
     SKSpaceGroupSetting.spaceGroupHall42,
     SKSpaceGroupSetting.spaceGroupHall43,
     SKSpaceGroupSetting.spaceGroupHall44,
     SKSpaceGroupSetting.spaceGroupHall45,
     SKSpaceGroupSetting.spaceGroupHall46,
     SKSpaceGroupSetting.spaceGroupHall47,
     SKSpaceGroupSetting.spaceGroupHall48,
     SKSpaceGroupSetting.spaceGroupHall49,
     SKSpaceGroupSetting.spaceGroupHall50,
     SKSpaceGroupSetting.spaceGroupHall51,
     SKSpaceGroupSetting.spaceGroupHall52,
     SKSpaceGroupSetting.spaceGroupHall53,
     SKSpaceGroupSetting.spaceGroupHall54,
     SKSpaceGroupSetting.spaceGroupHall55,
     SKSpaceGroupSetting.spaceGroupHall56,
     SKSpaceGroupSetting.spaceGroupHall57,
     SKSpaceGroupSetting.spaceGroupHall58,
     SKSpaceGroupSetting.spaceGroupHall59,
     SKSpaceGroupSetting.spaceGroupHall60,
     SKSpaceGroupSetting.spaceGroupHall61,
     SKSpaceGroupSetting.spaceGroupHall62,
     SKSpaceGroupSetting.spaceGroupHall63,
     SKSpaceGroupSetting.spaceGroupHall64,
     SKSpaceGroupSetting.spaceGroupHall65,
     SKSpaceGroupSetting.spaceGroupHall66,
     SKSpaceGroupSetting.spaceGroupHall67,
     SKSpaceGroupSetting.spaceGroupHall68,
     SKSpaceGroupSetting.spaceGroupHall69,
     SKSpaceGroupSetting.spaceGroupHall70,
     SKSpaceGroupSetting.spaceGroupHall71,
     SKSpaceGroupSetting.spaceGroupHall72,
     SKSpaceGroupSetting.spaceGroupHall73,
     SKSpaceGroupSetting.spaceGroupHall74,
     SKSpaceGroupSetting.spaceGroupHall75,
     SKSpaceGroupSetting.spaceGroupHall76,
     SKSpaceGroupSetting.spaceGroupHall77,
     SKSpaceGroupSetting.spaceGroupHall78,
     SKSpaceGroupSetting.spaceGroupHall79,
     SKSpaceGroupSetting.spaceGroupHall80,
     SKSpaceGroupSetting.spaceGroupHall81,
     SKSpaceGroupSetting.spaceGroupHall82,
     SKSpaceGroupSetting.spaceGroupHall83,
     SKSpaceGroupSetting.spaceGroupHall84,
     SKSpaceGroupSetting.spaceGroupHall85,
     SKSpaceGroupSetting.spaceGroupHall86,
     SKSpaceGroupSetting.spaceGroupHall87,
     SKSpaceGroupSetting.spaceGroupHall88,
     SKSpaceGroupSetting.spaceGroupHall89,
     SKSpaceGroupSetting.spaceGroupHall90,
     SKSpaceGroupSetting.spaceGroupHall91,
     SKSpaceGroupSetting.spaceGroupHall92,
     SKSpaceGroupSetting.spaceGroupHall93,
     SKSpaceGroupSetting.spaceGroupHall94,
     SKSpaceGroupSetting.spaceGroupHall95,
     SKSpaceGroupSetting.spaceGroupHall96,
     SKSpaceGroupSetting.spaceGroupHall97,
     SKSpaceGroupSetting.spaceGroupHall98,
     SKSpaceGroupSetting.spaceGroupHall99,
     SKSpaceGroupSetting.spaceGroupHall100,
     SKSpaceGroupSetting.spaceGroupHall101,
     SKSpaceGroupSetting.spaceGroupHall102,
     SKSpaceGroupSetting.spaceGroupHall103,
     SKSpaceGroupSetting.spaceGroupHall104,
     SKSpaceGroupSetting.spaceGroupHall105,
     SKSpaceGroupSetting.spaceGroupHall106,
     SKSpaceGroupSetting.spaceGroupHall107,
     SKSpaceGroupSetting.spaceGroupHall108,
     SKSpaceGroupSetting.spaceGroupHall109,
     SKSpaceGroupSetting.spaceGroupHall110,
     SKSpaceGroupSetting.spaceGroupHall111,
     SKSpaceGroupSetting.spaceGroupHall112,
     SKSpaceGroupSetting.spaceGroupHall113,
     SKSpaceGroupSetting.spaceGroupHall114,
     SKSpaceGroupSetting.spaceGroupHall115,
     SKSpaceGroupSetting.spaceGroupHall116,
     SKSpaceGroupSetting.spaceGroupHall117,
     SKSpaceGroupSetting.spaceGroupHall118,
     SKSpaceGroupSetting.spaceGroupHall119,
     SKSpaceGroupSetting.spaceGroupHall120,
     SKSpaceGroupSetting.spaceGroupHall121,
     SKSpaceGroupSetting.spaceGroupHall122,
     SKSpaceGroupSetting.spaceGroupHall123,
     SKSpaceGroupSetting.spaceGroupHall124,
     SKSpaceGroupSetting.spaceGroupHall125,
     SKSpaceGroupSetting.spaceGroupHall126,
     SKSpaceGroupSetting.spaceGroupHall127,
     SKSpaceGroupSetting.spaceGroupHall128,
     SKSpaceGroupSetting.spaceGroupHall129,
     SKSpaceGroupSetting.spaceGroupHall130,
     SKSpaceGroupSetting.spaceGroupHall131,
     SKSpaceGroupSetting.spaceGroupHall132,
     SKSpaceGroupSetting.spaceGroupHall133,
     SKSpaceGroupSetting.spaceGroupHall134,
     SKSpaceGroupSetting.spaceGroupHall135,
     SKSpaceGroupSetting.spaceGroupHall136,
     SKSpaceGroupSetting.spaceGroupHall137,
     SKSpaceGroupSetting.spaceGroupHall138,
     SKSpaceGroupSetting.spaceGroupHall139,
     SKSpaceGroupSetting.spaceGroupHall140,
     SKSpaceGroupSetting.spaceGroupHall141,
     SKSpaceGroupSetting.spaceGroupHall142,
     SKSpaceGroupSetting.spaceGroupHall143,
     SKSpaceGroupSetting.spaceGroupHall144,
     SKSpaceGroupSetting.spaceGroupHall145,
     SKSpaceGroupSetting.spaceGroupHall146,
     SKSpaceGroupSetting.spaceGroupHall147,
     SKSpaceGroupSetting.spaceGroupHall148,
     SKSpaceGroupSetting.spaceGroupHall149,
     SKSpaceGroupSetting.spaceGroupHall150,
     SKSpaceGroupSetting.spaceGroupHall151,
     SKSpaceGroupSetting.spaceGroupHall152,
     SKSpaceGroupSetting.spaceGroupHall153,
     SKSpaceGroupSetting.spaceGroupHall154,
     SKSpaceGroupSetting.spaceGroupHall155,
     SKSpaceGroupSetting.spaceGroupHall156,
     SKSpaceGroupSetting.spaceGroupHall157,
     SKSpaceGroupSetting.spaceGroupHall158,
     SKSpaceGroupSetting.spaceGroupHall159,
     SKSpaceGroupSetting.spaceGroupHall160,
     SKSpaceGroupSetting.spaceGroupHall161,
     SKSpaceGroupSetting.spaceGroupHall162,
     SKSpaceGroupSetting.spaceGroupHall163,
     SKSpaceGroupSetting.spaceGroupHall164,
     SKSpaceGroupSetting.spaceGroupHall165,
     SKSpaceGroupSetting.spaceGroupHall166,
     SKSpaceGroupSetting.spaceGroupHall167,
     SKSpaceGroupSetting.spaceGroupHall168,
     SKSpaceGroupSetting.spaceGroupHall169,
     SKSpaceGroupSetting.spaceGroupHall170,
     SKSpaceGroupSetting.spaceGroupHall171,
     SKSpaceGroupSetting.spaceGroupHall172,
     SKSpaceGroupSetting.spaceGroupHall173,
     SKSpaceGroupSetting.spaceGroupHall174,
     SKSpaceGroupSetting.spaceGroupHall175,
     SKSpaceGroupSetting.spaceGroupHall176,
     SKSpaceGroupSetting.spaceGroupHall177,
     SKSpaceGroupSetting.spaceGroupHall178,
     SKSpaceGroupSetting.spaceGroupHall179,
     SKSpaceGroupSetting.spaceGroupHall180,
     SKSpaceGroupSetting.spaceGroupHall181,
     SKSpaceGroupSetting.spaceGroupHall182,
     SKSpaceGroupSetting.spaceGroupHall183,
     SKSpaceGroupSetting.spaceGroupHall184,
     SKSpaceGroupSetting.spaceGroupHall185,
     SKSpaceGroupSetting.spaceGroupHall186,
     SKSpaceGroupSetting.spaceGroupHall187,
     SKSpaceGroupSetting.spaceGroupHall188,
     SKSpaceGroupSetting.spaceGroupHall189,
     SKSpaceGroupSetting.spaceGroupHall190,
     SKSpaceGroupSetting.spaceGroupHall191,
     SKSpaceGroupSetting.spaceGroupHall192,
     SKSpaceGroupSetting.spaceGroupHall193,
     SKSpaceGroupSetting.spaceGroupHall194,
     SKSpaceGroupSetting.spaceGroupHall195,
     SKSpaceGroupSetting.spaceGroupHall196,
     SKSpaceGroupSetting.spaceGroupHall197,
     SKSpaceGroupSetting.spaceGroupHall198,
     SKSpaceGroupSetting.spaceGroupHall199,
     SKSpaceGroupSetting.spaceGroupHall200,
     SKSpaceGroupSetting.spaceGroupHall201,
     SKSpaceGroupSetting.spaceGroupHall202,
     SKSpaceGroupSetting.spaceGroupHall203,
     SKSpaceGroupSetting.spaceGroupHall204,
     SKSpaceGroupSetting.spaceGroupHall205,
     SKSpaceGroupSetting.spaceGroupHall206,
     SKSpaceGroupSetting.spaceGroupHall207,
     SKSpaceGroupSetting.spaceGroupHall208,
     SKSpaceGroupSetting.spaceGroupHall209,
     SKSpaceGroupSetting.spaceGroupHall210,
     SKSpaceGroupSetting.spaceGroupHall211,
     SKSpaceGroupSetting.spaceGroupHall212,
     SKSpaceGroupSetting.spaceGroupHall213,
     SKSpaceGroupSetting.spaceGroupHall214,
     SKSpaceGroupSetting.spaceGroupHall215,
     SKSpaceGroupSetting.spaceGroupHall216,
     SKSpaceGroupSetting.spaceGroupHall217,
     SKSpaceGroupSetting.spaceGroupHall218,
     SKSpaceGroupSetting.spaceGroupHall219,
     SKSpaceGroupSetting.spaceGroupHall220,
     SKSpaceGroupSetting.spaceGroupHall221,
     SKSpaceGroupSetting.spaceGroupHall222,
     SKSpaceGroupSetting.spaceGroupHall223,
     SKSpaceGroupSetting.spaceGroupHall224,
     SKSpaceGroupSetting.spaceGroupHall225,
     SKSpaceGroupSetting.spaceGroupHall226,
     SKSpaceGroupSetting.spaceGroupHall227,
     SKSpaceGroupSetting.spaceGroupHall228,
     SKSpaceGroupSetting.spaceGroupHall229,
     SKSpaceGroupSetting.spaceGroupHall230,
     SKSpaceGroupSetting.spaceGroupHall231,
     SKSpaceGroupSetting.spaceGroupHall232,
     SKSpaceGroupSetting.spaceGroupHall233,
     SKSpaceGroupSetting.spaceGroupHall234,
     SKSpaceGroupSetting.spaceGroupHall235,
     SKSpaceGroupSetting.spaceGroupHall236,
     SKSpaceGroupSetting.spaceGroupHall237,
     SKSpaceGroupSetting.spaceGroupHall238,
     SKSpaceGroupSetting.spaceGroupHall239,
     SKSpaceGroupSetting.spaceGroupHall240,
     SKSpaceGroupSetting.spaceGroupHall241,
     SKSpaceGroupSetting.spaceGroupHall242,
     SKSpaceGroupSetting.spaceGroupHall243,
     SKSpaceGroupSetting.spaceGroupHall244,
     SKSpaceGroupSetting.spaceGroupHall245,
     SKSpaceGroupSetting.spaceGroupHall246,
     SKSpaceGroupSetting.spaceGroupHall247,
     SKSpaceGroupSetting.spaceGroupHall248,
     SKSpaceGroupSetting.spaceGroupHall249,
     SKSpaceGroupSetting.spaceGroupHall250,
     SKSpaceGroupSetting.spaceGroupHall251,
     SKSpaceGroupSetting.spaceGroupHall252,
     SKSpaceGroupSetting.spaceGroupHall253,
     SKSpaceGroupSetting.spaceGroupHall254,
     SKSpaceGroupSetting.spaceGroupHall255,
     SKSpaceGroupSetting.spaceGroupHall256,
     SKSpaceGroupSetting.spaceGroupHall257,
     SKSpaceGroupSetting.spaceGroupHall258,
     SKSpaceGroupSetting.spaceGroupHall259,
     SKSpaceGroupSetting.spaceGroupHall260,
     SKSpaceGroupSetting.spaceGroupHall261,
     SKSpaceGroupSetting.spaceGroupHall262,
     SKSpaceGroupSetting.spaceGroupHall263,
     SKSpaceGroupSetting.spaceGroupHall264,
     SKSpaceGroupSetting.spaceGroupHall265,
     SKSpaceGroupSetting.spaceGroupHall266,
     SKSpaceGroupSetting.spaceGroupHall267,
     SKSpaceGroupSetting.spaceGroupHall268,
     SKSpaceGroupSetting.spaceGroupHall269,
     SKSpaceGroupSetting.spaceGroupHall270,
     SKSpaceGroupSetting.spaceGroupHall271,
     SKSpaceGroupSetting.spaceGroupHall272,
     SKSpaceGroupSetting.spaceGroupHall273,
     SKSpaceGroupSetting.spaceGroupHall274,
     SKSpaceGroupSetting.spaceGroupHall275,
     SKSpaceGroupSetting.spaceGroupHall276,
     SKSpaceGroupSetting.spaceGroupHall277,
     SKSpaceGroupSetting.spaceGroupHall278,
     SKSpaceGroupSetting.spaceGroupHall279,
     SKSpaceGroupSetting.spaceGroupHall280,
     SKSpaceGroupSetting.spaceGroupHall281,
     SKSpaceGroupSetting.spaceGroupHall282,
     SKSpaceGroupSetting.spaceGroupHall283,
     SKSpaceGroupSetting.spaceGroupHall284,
     SKSpaceGroupSetting.spaceGroupHall285,
     SKSpaceGroupSetting.spaceGroupHall286,
     SKSpaceGroupSetting.spaceGroupHall287,
     SKSpaceGroupSetting.spaceGroupHall288,
     SKSpaceGroupSetting.spaceGroupHall289,
     SKSpaceGroupSetting.spaceGroupHall290,
     SKSpaceGroupSetting.spaceGroupHall291,
     SKSpaceGroupSetting.spaceGroupHall292,
     SKSpaceGroupSetting.spaceGroupHall293,
     SKSpaceGroupSetting.spaceGroupHall294,
     SKSpaceGroupSetting.spaceGroupHall295,
     SKSpaceGroupSetting.spaceGroupHall296,
     SKSpaceGroupSetting.spaceGroupHall297,
     SKSpaceGroupSetting.spaceGroupHall298,
     SKSpaceGroupSetting.spaceGroupHall299,
     SKSpaceGroupSetting.spaceGroupHall300,
     SKSpaceGroupSetting.spaceGroupHall301,
     SKSpaceGroupSetting.spaceGroupHall302,
     SKSpaceGroupSetting.spaceGroupHall303,
     SKSpaceGroupSetting.spaceGroupHall304,
     SKSpaceGroupSetting.spaceGroupHall305,
     SKSpaceGroupSetting.spaceGroupHall306,
     SKSpaceGroupSetting.spaceGroupHall307,
     SKSpaceGroupSetting.spaceGroupHall308,
     SKSpaceGroupSetting.spaceGroupHall309,
     SKSpaceGroupSetting.spaceGroupHall310,
     SKSpaceGroupSetting.spaceGroupHall311,
     SKSpaceGroupSetting.spaceGroupHall312,
     SKSpaceGroupSetting.spaceGroupHall313,
     SKSpaceGroupSetting.spaceGroupHall314,
     SKSpaceGroupSetting.spaceGroupHall315,
     SKSpaceGroupSetting.spaceGroupHall316,
     SKSpaceGroupSetting.spaceGroupHall317,
     SKSpaceGroupSetting.spaceGroupHall318,
     SKSpaceGroupSetting.spaceGroupHall319,
     SKSpaceGroupSetting.spaceGroupHall320,
     SKSpaceGroupSetting.spaceGroupHall321,
     SKSpaceGroupSetting.spaceGroupHall322,
     SKSpaceGroupSetting.spaceGroupHall323,
     SKSpaceGroupSetting.spaceGroupHall324,
     SKSpaceGroupSetting.spaceGroupHall325,
     SKSpaceGroupSetting.spaceGroupHall326,
     SKSpaceGroupSetting.spaceGroupHall327,
     SKSpaceGroupSetting.spaceGroupHall328,
     SKSpaceGroupSetting.spaceGroupHall329,
     SKSpaceGroupSetting.spaceGroupHall330,
     SKSpaceGroupSetting.spaceGroupHall331,
     SKSpaceGroupSetting.spaceGroupHall332,
     SKSpaceGroupSetting.spaceGroupHall333,
     SKSpaceGroupSetting.spaceGroupHall334,
     SKSpaceGroupSetting.spaceGroupHall335,
     SKSpaceGroupSetting.spaceGroupHall336,
     SKSpaceGroupSetting.spaceGroupHall337,
     SKSpaceGroupSetting.spaceGroupHall338,
     SKSpaceGroupSetting.spaceGroupHall339,
     SKSpaceGroupSetting.spaceGroupHall340,
     SKSpaceGroupSetting.spaceGroupHall341,
     SKSpaceGroupSetting.spaceGroupHall342,
     SKSpaceGroupSetting.spaceGroupHall343,
     SKSpaceGroupSetting.spaceGroupHall344,
     SKSpaceGroupSetting.spaceGroupHall345,
     SKSpaceGroupSetting.spaceGroupHall346,
     SKSpaceGroupSetting.spaceGroupHall347,
     SKSpaceGroupSetting.spaceGroupHall348,
     SKSpaceGroupSetting.spaceGroupHall349,
     SKSpaceGroupSetting.spaceGroupHall350,
     SKSpaceGroupSetting.spaceGroupHall351,
     SKSpaceGroupSetting.spaceGroupHall352,
     SKSpaceGroupSetting.spaceGroupHall353,
     SKSpaceGroupSetting.spaceGroupHall354,
     SKSpaceGroupSetting.spaceGroupHall355,
     SKSpaceGroupSetting.spaceGroupHall356,
     SKSpaceGroupSetting.spaceGroupHall357,
     SKSpaceGroupSetting.spaceGroupHall358,
     SKSpaceGroupSetting.spaceGroupHall359,
     SKSpaceGroupSetting.spaceGroupHall360,
     SKSpaceGroupSetting.spaceGroupHall361,
     SKSpaceGroupSetting.spaceGroupHall362,
     SKSpaceGroupSetting.spaceGroupHall363,
     SKSpaceGroupSetting.spaceGroupHall364,
     SKSpaceGroupSetting.spaceGroupHall365,
     SKSpaceGroupSetting.spaceGroupHall366,
     SKSpaceGroupSetting.spaceGroupHall367,
     SKSpaceGroupSetting.spaceGroupHall368,
     SKSpaceGroupSetting.spaceGroupHall369,
     SKSpaceGroupSetting.spaceGroupHall370,
     SKSpaceGroupSetting.spaceGroupHall371,
     SKSpaceGroupSetting.spaceGroupHall372,
     SKSpaceGroupSetting.spaceGroupHall373,
     SKSpaceGroupSetting.spaceGroupHall374,
     SKSpaceGroupSetting.spaceGroupHall375,
     SKSpaceGroupSetting.spaceGroupHall376,
     SKSpaceGroupSetting.spaceGroupHall377,
     SKSpaceGroupSetting.spaceGroupHall378,
     SKSpaceGroupSetting.spaceGroupHall379,
     SKSpaceGroupSetting.spaceGroupHall380,
     SKSpaceGroupSetting.spaceGroupHall381,
     SKSpaceGroupSetting.spaceGroupHall382,
     SKSpaceGroupSetting.spaceGroupHall383,
     SKSpaceGroupSetting.spaceGroupHall384,
     SKSpaceGroupSetting.spaceGroupHall385,
     SKSpaceGroupSetting.spaceGroupHall386,
     SKSpaceGroupSetting.spaceGroupHall387,
     SKSpaceGroupSetting.spaceGroupHall388,
     SKSpaceGroupSetting.spaceGroupHall389,
     SKSpaceGroupSetting.spaceGroupHall390,
     SKSpaceGroupSetting.spaceGroupHall391,
     SKSpaceGroupSetting.spaceGroupHall392,
     SKSpaceGroupSetting.spaceGroupHall393,
     SKSpaceGroupSetting.spaceGroupHall394,
     SKSpaceGroupSetting.spaceGroupHall395,
     SKSpaceGroupSetting.spaceGroupHall396,
     SKSpaceGroupSetting.spaceGroupHall397,
     SKSpaceGroupSetting.spaceGroupHall398,
     SKSpaceGroupSetting.spaceGroupHall399,
     SKSpaceGroupSetting.spaceGroupHall400,
     SKSpaceGroupSetting.spaceGroupHall401,
     SKSpaceGroupSetting.spaceGroupHall402,
     SKSpaceGroupSetting.spaceGroupHall403,
     SKSpaceGroupSetting.spaceGroupHall404,
     SKSpaceGroupSetting.spaceGroupHall405,
     SKSpaceGroupSetting.spaceGroupHall406,
     SKSpaceGroupSetting.spaceGroupHall407,
     SKSpaceGroupSetting.spaceGroupHall408,
     SKSpaceGroupSetting.spaceGroupHall409,
     SKSpaceGroupSetting.spaceGroupHall410,
     SKSpaceGroupSetting.spaceGroupHall411,
     SKSpaceGroupSetting.spaceGroupHall412,
     SKSpaceGroupSetting.spaceGroupHall413,
     SKSpaceGroupSetting.spaceGroupHall414,
     SKSpaceGroupSetting.spaceGroupHall415,
     SKSpaceGroupSetting.spaceGroupHall416,
     SKSpaceGroupSetting.spaceGroupHall417,
     SKSpaceGroupSetting.spaceGroupHall418,
     SKSpaceGroupSetting.spaceGroupHall419,
     SKSpaceGroupSetting.spaceGroupHall420,
     SKSpaceGroupSetting.spaceGroupHall421,
     SKSpaceGroupSetting.spaceGroupHall422,
     SKSpaceGroupSetting.spaceGroupHall423,
     SKSpaceGroupSetting.spaceGroupHall424,
     SKSpaceGroupSetting.spaceGroupHall425,
     SKSpaceGroupSetting.spaceGroupHall426,
     SKSpaceGroupSetting.spaceGroupHall427,
     SKSpaceGroupSetting.spaceGroupHall428,
     SKSpaceGroupSetting.spaceGroupHall429,
     SKSpaceGroupSetting.spaceGroupHall430,
     SKSpaceGroupSetting.spaceGroupHall431,
     SKSpaceGroupSetting.spaceGroupHall432,
     SKSpaceGroupSetting.spaceGroupHall433,
     SKSpaceGroupSetting.spaceGroupHall434,
     SKSpaceGroupSetting.spaceGroupHall435,
     SKSpaceGroupSetting.spaceGroupHall436,
     SKSpaceGroupSetting.spaceGroupHall437,
     SKSpaceGroupSetting.spaceGroupHall438,
     SKSpaceGroupSetting.spaceGroupHall439,
     SKSpaceGroupSetting.spaceGroupHall440,
     SKSpaceGroupSetting.spaceGroupHall441,
     SKSpaceGroupSetting.spaceGroupHall442,
     SKSpaceGroupSetting.spaceGroupHall443,
     SKSpaceGroupSetting.spaceGroupHall444,
     SKSpaceGroupSetting.spaceGroupHall445,
     SKSpaceGroupSetting.spaceGroupHall446,
     SKSpaceGroupSetting.spaceGroupHall447,
     SKSpaceGroupSetting.spaceGroupHall448,
     SKSpaceGroupSetting.spaceGroupHall449,
     SKSpaceGroupSetting.spaceGroupHall450,
     SKSpaceGroupSetting.spaceGroupHall451,
     SKSpaceGroupSetting.spaceGroupHall452,
     SKSpaceGroupSetting.spaceGroupHall453,
     SKSpaceGroupSetting.spaceGroupHall454,
     SKSpaceGroupSetting.spaceGroupHall455,
     SKSpaceGroupSetting.spaceGroupHall456,
     SKSpaceGroupSetting.spaceGroupHall457,
     SKSpaceGroupSetting.spaceGroupHall458,
     SKSpaceGroupSetting.spaceGroupHall459,
     SKSpaceGroupSetting.spaceGroupHall460,
     SKSpaceGroupSetting.spaceGroupHall461,
     SKSpaceGroupSetting.spaceGroupHall462,
     SKSpaceGroupSetting.spaceGroupHall463,
     SKSpaceGroupSetting.spaceGroupHall464,
     SKSpaceGroupSetting.spaceGroupHall465,
     SKSpaceGroupSetting.spaceGroupHall466,
     SKSpaceGroupSetting.spaceGroupHall467,
     SKSpaceGroupSetting.spaceGroupHall468,
     SKSpaceGroupSetting.spaceGroupHall469,
     SKSpaceGroupSetting.spaceGroupHall470,
     SKSpaceGroupSetting.spaceGroupHall471,
     SKSpaceGroupSetting.spaceGroupHall472,
     SKSpaceGroupSetting.spaceGroupHall473,
     SKSpaceGroupSetting.spaceGroupHall474,
     SKSpaceGroupSetting.spaceGroupHall475,
     SKSpaceGroupSetting.spaceGroupHall476,
     SKSpaceGroupSetting.spaceGroupHall477,
     SKSpaceGroupSetting.spaceGroupHall478,
     SKSpaceGroupSetting.spaceGroupHall479,
     SKSpaceGroupSetting.spaceGroupHall480,
     SKSpaceGroupSetting.spaceGroupHall481,
     SKSpaceGroupSetting.spaceGroupHall482,
     SKSpaceGroupSetting.spaceGroupHall483,
     SKSpaceGroupSetting.spaceGroupHall484,
     SKSpaceGroupSetting.spaceGroupHall485,
     SKSpaceGroupSetting.spaceGroupHall486,
     SKSpaceGroupSetting.spaceGroupHall487,
     SKSpaceGroupSetting.spaceGroupHall488,
     SKSpaceGroupSetting.spaceGroupHall489,
     SKSpaceGroupSetting.spaceGroupHall490,
     SKSpaceGroupSetting.spaceGroupHall491,
     SKSpaceGroupSetting.spaceGroupHall492,
     SKSpaceGroupSetting.spaceGroupHall493,
     SKSpaceGroupSetting.spaceGroupHall494,
     SKSpaceGroupSetting.spaceGroupHall495,
     SKSpaceGroupSetting.spaceGroupHall496,
     SKSpaceGroupSetting.spaceGroupHall497,
     SKSpaceGroupSetting.spaceGroupHall498,
     SKSpaceGroupSetting.spaceGroupHall499,
     SKSpaceGroupSetting.spaceGroupHall500,
     SKSpaceGroupSetting.spaceGroupHall501,
     SKSpaceGroupSetting.spaceGroupHall502,
     SKSpaceGroupSetting.spaceGroupHall503,
     SKSpaceGroupSetting.spaceGroupHall504,
     SKSpaceGroupSetting.spaceGroupHall505,
     SKSpaceGroupSetting.spaceGroupHall506,
     SKSpaceGroupSetting.spaceGroupHall507,
     SKSpaceGroupSetting.spaceGroupHall508,
     SKSpaceGroupSetting.spaceGroupHall509,
     SKSpaceGroupSetting.spaceGroupHall510,
     SKSpaceGroupSetting.spaceGroupHall511,
     SKSpaceGroupSetting.spaceGroupHall512,
     SKSpaceGroupSetting.spaceGroupHall513,
     SKSpaceGroupSetting.spaceGroupHall514,
     SKSpaceGroupSetting.spaceGroupHall515,
     SKSpaceGroupSetting.spaceGroupHall516,
     SKSpaceGroupSetting.spaceGroupHall517,
     SKSpaceGroupSetting.spaceGroupHall518,
     SKSpaceGroupSetting.spaceGroupHall519,
     SKSpaceGroupSetting.spaceGroupHall520,
     SKSpaceGroupSetting.spaceGroupHall521,
     SKSpaceGroupSetting.spaceGroupHall522,
     SKSpaceGroupSetting.spaceGroupHall523,
     SKSpaceGroupSetting.spaceGroupHall524,
     SKSpaceGroupSetting.spaceGroupHall525,
     SKSpaceGroupSetting.spaceGroupHall526,
     SKSpaceGroupSetting.spaceGroupHall527,
     SKSpaceGroupSetting.spaceGroupHall528,
     SKSpaceGroupSetting.spaceGroupHall529,
     SKSpaceGroupSetting.spaceGroupHall530
  ]
  
  public static func BaseHallSymbolForSpaceGroupNumber(_ number: Int) -> Int
  {
    return SKSpacegroup.spaceGroupData.filter{$0.spaceGroupNumber == number}.first?.number ?? 0
  }
  
  public static func HallSymbolForConventionalSpaceGroupNumber(_ number: Int) -> Int
  {
    return spaceGroupHallData[number]?.first ?? 0
  }
  
  public static func SpaceGroupNumberForHallNumber(_ number: Int) -> Int
  {
    return checkedSetting(number).spaceGroupNumber
  }
  
  
  
  public static func SpaceGroupQualifierForHallNumber(_ HallNumber: Int) -> Int
  {
    let spaceGroupNumber: Int = checkedSetting(HallNumber).spaceGroupNumber
    return HallNumber - (SKSpacegroup.spaceGroupData.filter{$0.spaceGroupNumber == spaceGroupNumber}.first?.number ?? 0)
  }
  
  public static func SchoenfliesString(HallNumber: Int) -> String
  {
    return checkedSetting(HallNumber).schoenflies
  }
  
  public static func PointGroupString(HallNumber: Int) -> String
  {
    return checkedSetting(HallNumber).pointGroup.symbol
  }
  
  public static func CentrosymmetricString(HallNumber: Int) -> String
  {
    return checkedSetting(HallNumber).pointGroup.centrosymmetric ? "yes" : "no"
  }
  
  public static func EnantionmorphicString(HallNumber: Int) -> String
  {
    return checkedSetting(HallNumber).pointGroup.enantiomorphic ? "yes" : "no"
  }
  
  public static func SymmorphicityString(HallNumber: Int) -> String
  {
    switch(checkedSetting(HallNumber).symmorphicity)
    {
    case .asymmorphic:
      return "asymmorphic"
    case .symmorphic:
      return "symmorphic"
    case .hemisymmorphic:
      return "hemisymmorphic"
    }
  }
  
  public static func hasInversion(HallNumber: Int) -> Bool
  {
    return checkedSetting(HallNumber).pointGroup.centrosymmetric
  }
  
  public static func hasInversionString(HallNumber: Int) -> String
  {
    return checkedSetting(HallNumber).pointGroup.centrosymmetric ? "yes" : "no"
  }
  
  public static func InversionCenterString(HallNumber: Int) -> String
  {
    let vector: SIMD3<Int32> = checkedSetting(HallNumber).inversionCenter
    let gcdx: Int32 = Int32.greatestCommonDivisor(a: vector.x,b: 24)
    let gcdy: Int32 = Int32.greatestCommonDivisor(a: vector.y,b: 24)
    let gcdz: Int32 = Int32.greatestCommonDivisor(a: vector.z,b: 24)
    let x: String = vector.x == 0 ? "0" : "\(vector.x/gcdx)/\(24/gcdx)"
    let y: String = vector.y == 0 ? "0" : "\(vector.y/gcdy)/\(24/gcdy)"
    let z: String = vector.z == 0 ? "0" : "\(vector.z/gcdz)/\(24/gcdz)"
    return  "(" + x + "," + y + "," + z + ")"
  }
  
  public static func NumberOfElementsString(HallNumber: Int) -> String
  {
    return String(describing: checkedSetting(HallNumber).order)
  }
  
  public static func LaueGroupString(HallNumber: Int) -> String
  {
    switch(checkedSetting(HallNumber).pointGroup.laue)
    {
    case .none:
      return "none"
    case .laue_1:
      return "1"
    case .laue_2m:
      return "2m"
    case .laue_mmm:
      return "mmm"
    case .laue_4m:
      return "4m"
    case .laue_4mmm:
      return "4mmm"
    case .laue_3:
      return "3"
    case .laue_3m:
      return "3m"
    case .laue_6m:
      return "6m"
    case .laue_6mmm:
      return "6mmm"
    case .laue_m3:
      return "m3"
    case .laue_m3m:
      return "m3m"
    }
  }
  
  public static func HolohedryString(HallNumber: Int) -> String
  {
    switch(checkedSetting(HallNumber).pointGroup.holohedry)
    {
    case .none:
      return "none"
    case .triclinic:
      return "triclinic"
    case .monoclinic:
      return "monoclinic"
    case .orthorhombic:
      return "orthorhombic"
    case .tetragonal:
      return "tetragonal"
    case .trigonal:
      return "trigonal"
    case .hexagonal:
      return "hexagonal"
    case .cubic:
      return "cubic"
    }

  }

  public static func CentringString(HallNumber: Int) -> String
  {
    switch(checkedSetting(HallNumber).centring)
    {
    case .none:
      return "none"
    case .primitive: // primitive (multiplicity: 1)
      return "primitive"
    case .body:      // body centred (multiplicity: 2)
      return "body"
    case .a_face:    // A-face centred (multiplicity: 2)
      return "a-face"
    case .b_face:    // B-face centred (multiplicity: 2)
      return "b-face"
    case .c_face:    // C-face centred (multiplicity: 2)
      return "c-face"
    case .face:      // All-face centred (multiplicity: 4)
      return "face"
    case .base:      // I,A,B,C
      return "base"
    case .r:         // Rhombohedrally centred (hexagonal axes, multiplicity: 3) or Primitive (rhombohedral axes, multiplicity: 1)
      return "R"
    case .h:         // Hexagonally centred (multiplicity: 3)
      return "H"
    case .d:        // Rhombohedrally centred (multiplicity: 3)
      return "D"
    }

  }
  
  
  public static func LatticeTranslationStrings(HallNumber: Int) -> [String]
  {
    var latticeTranslationStrings: [String] = ["","","",""]
    for i in 0..<checkedSetting(HallNumber).latticeTranslations.count
    {
      let vector: SIMD3<Int32> = checkedSetting(HallNumber).latticeTranslations[i]
      let gcdx: Int32 = Int32.greatestCommonDivisor(a: vector.x,b: 24)
      let gcdy: Int32 = Int32.greatestCommonDivisor(a: vector.y,b: 24)
      let gcdz: Int32 = Int32.greatestCommonDivisor(a: vector.z,b: 24)
      let x: String = vector.x == 0 ? "0" : "\(vector.x/gcdx)/\(24/gcdx)"
      let y: String = vector.y == 0 ? "0" : "\(vector.y/gcdy)/\(24/gcdy)"
      let z: String = vector.z == 0 ? "0" : "\(vector.z/gcdz)/\(24/gcdz)"
      latticeTranslationStrings[i] = "(" + x + "," + y + "," + z + ")"
    }
    return latticeTranslationStrings
  }
  
  static let spaceGroupHallData: [Int: [Int]] =
  [
    0: [0],
    1: [1],
    2: [2],
    3: [3, 4, 5],
    4: [6, 7, 8],
    5: [9, 10, 11, 12, 13, 14, 15, 16, 17],
    6: [18, 19, 20],
    7: [21, 22, 23, 24, 25, 26, 27, 28, 29],
    8: [30, 31, 32, 33, 34, 35, 36, 37, 38],
    9: [39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56],
    10: [57, 58, 59],
    11: [60, 61, 62],
    12: [63, 64, 65, 66, 67, 68, 69, 70, 71],
    13: [72, 73, 74, 75, 76, 77, 78, 79, 80],
    14: [81, 82, 83, 84, 85, 86, 87, 88, 89],
    15: [90, 91, 92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107],
    16: [108],
    17: [109, 110, 111],
    18: [112, 113, 114],
    19: [115],
    20: [116, 117, 118],
    21: [119, 120, 121],
    22: [122],
    23: [123],
    24: [124],
    25: [125, 126, 127],
    26: [128, 129, 130, 131, 132, 133],
    27: [134, 135, 136],
    28: [137, 138, 139, 140, 141, 142],
    29: [143, 144, 145, 146, 147, 148],
    30: [149, 150, 151, 152, 153, 154],
    31: [155, 156, 157, 158, 159, 160],
    32: [161, 162, 163],
    33: [164, 165, 166, 167, 168, 169],
    34: [170, 171, 172],
    35: [173, 174, 175],
    36: [176, 177, 178, 179, 180, 181],
    37: [182, 183, 184],
    38: [185, 186, 187, 188, 189, 190],
    39: [191, 192, 193, 194, 195, 196],
    40: [197, 198, 199, 200, 201, 202],
    41: [203, 204, 205, 206, 207, 208],
    42: [209, 210, 211],
    43: [212, 213, 214],
    44: [215, 216, 217],
    45: [218, 219, 220],
    46: [221, 222, 223, 224, 225, 226],
    47: [227],
    48: [229, 228], // second origin as default
    49: [230, 231, 232],
    50: [234, 233, 236, 235, 238, 237], // second origin as default
    51: [239, 240, 241, 242, 243, 244],
    52: [245, 246, 247, 248, 249, 250],
    53: [251, 252, 253, 254, 255, 256],
    54: [257, 258, 259, 260, 261, 262],
    55: [263, 264, 265],
    56: [266, 267, 268],
    57: [269, 270, 271, 272, 273, 274],
    58: [275, 276, 277],
    59: [279, 278, 281, 280, 283, 282], // second origin as default
    60: [284, 285, 286, 287, 288, 289],
    61: [290, 291],
    62: [292, 293, 294, 295, 296, 297],
    63: [298, 299, 300, 301, 302, 303],
    64: [304, 305, 306, 307, 308, 309],
    65: [310, 311, 312],
    66: [313, 314, 315],
    67: [316, 317, 318, 319, 320, 321],
    68: [323, 322, 325, 324, 327, 326, 329, 328, 331, 330, 333, 332], // second origin as default
    69: [334],
    70: [336, 335], // second origin as default
    71: [337],
    72: [338, 339, 340],
    73: [341, 342],
    74: [343, 344, 345, 346, 347, 348],
    75: [349],
    76: [350],
    77: [351],
    78: [352],
    79: [353],
    80: [354],
    81: [355],
    82: [356],
    83: [357],
    84: [358],
    85: [360, 359], // second origin as default
    86: [362, 361], // second origin as default
    87: [363],
    88: [365, 364], // second origin as default
    89: [366],
    90: [367],
    91: [368],
    92: [369],
    93: [370],
    94: [371],
    95: [372],
    96: [373],
    97: [374],
    98: [375],
    99: [376],
    100: [377],
    101: [378],
    102: [379],
    103: [380],
    104: [381],
    105: [382],
    106: [383],
    107: [384],
    108: [385],
    109: [386],
    110: [387],
    111: [388],
    112: [389],
    113: [390],
    114: [391],
    115: [392],
    116: [393],
    117: [394],
    118: [395],
    119: [396],
    120: [397],
    121: [398],
    122: [399],
    123: [400],
    124: [401],
    125: [403, 402], // second origin as default
    126: [405, 404], // second origin as default
    127: [406],
    128: [407],
    129: [409, 408], // second origin as default
    130: [411, 410], // second origin as default
    131: [412],
    132: [413],
    133: [415, 414], // second origin as default
    134: [417, 416], // second origin as default
    135: [418],
    136: [419],
    137: [421, 420], // second origin as default
    138: [423, 422], // second origin as default
    139: [424],
    140: [425],
    141: [427, 426], // second origin as default
    142: [429, 428], // second origin as default
    143: [430],
    144: [431],
    145: [432],
    146: [433, 434],
    147: [435],
    148: [436, 437],
    149: [438],
    150: [439],
    151: [440],
    152: [441],
    153: [442],
    154: [443],
    155: [444, 445],
    156: [446],
    157: [447],
    158: [448],
    159: [449],
    160: [450, 451],
    161: [452, 453],
    162: [454],
    163: [455],
    164: [456],
    165: [457],
    166: [458, 459],
    167: [460, 461],
    168: [462],
    169: [463],
    170: [464],
    171: [465],
    172: [466],
    173: [467],
    174: [468],
    175: [469],
    176: [470],
    177: [471],
    178: [472],
    179: [473],
    180: [474],
    181: [475],
    182: [476],
    183: [477],
    184: [478],
    185: [479],
    186: [480],
    187: [481],
    188: [482],
    189: [483],
    190: [484],
    191: [485],
    192: [486],
    193: [487],
    194: [488],
    195: [489],
    196: [490],
    197: [491],
    198: [492],
    199: [493],
    200: [494],
    201: [496, 495], // second origin as default
    202: [497],
    203: [499, 498], // second origin as default
    204: [500],
    205: [501],
    206: [502],
    207: [503],
    208: [504],
    209: [505],
    210: [506],
    211: [507],
    212: [508],
    213: [509],
    214: [510],
    215: [511],
    216: [512],
    217: [513],
    218: [514],
    219: [515],
    220: [516],
    221: [517],
    222: [519, 518], // second origin as default
    223: [520],
    224: [522, 521], // second origin as default
    225: [523],
    226: [524],
    227: [526, 525],  // second origin as default
    228: [528, 527], // second origin as default
    229: [529],
    230: [530]
  ]
}













