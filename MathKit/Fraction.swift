//  Fraction.swift
//  Fraction
//
//  Created by Noah Wilder on 2018-11-27.
//  Copyright © 2018 Noah Wilder. All rights reserved.
//

// Fraction class by Wildchild9
// https://github.com/Wildchild9/SwiftFractions/blob/master/Fraction/Fraction.swift


import Foundation

// Precedence of exponent operator
precedencegroup ExponentPrecedence {
    
    associativity: left
    higherThan: MultiplicationPrecedence
    lowerThan: BitwiseShiftPrecedence
    assignment: false
    
}


// Declaration of exponent operators
infix operator **: ExponentPrecedence
infix operator **=: AssignmentPrecedence


/// A fraction consisting of a `numerator` and a `denominator`
public struct Fraction {
    
    // Private stored properties
    private var _numerator:   Int
    private var _denominator: Int
    
    // Stored property accessors
    public var numerator:   Int {
        get {
            return _numerator
        }
        set {
            _numerator = newValue
            _adjustFraction()
        }
        
    }
    public var denominator: Int {
        get {
            return _denominator
        }
        set {
            precondition(newValue != 0, "Cannot divide by 0")
            _denominator = newValue
            _adjustFraction()
        }
    }
    
    public private(set) var signum: Int = 1
    
    // Initializers
    public init(num: Int, den: Int) {
        
        precondition(den != 0, "Cannot divide by 0")
        
        self._numerator = num
        self._denominator = den
        
        _adjustFraction()
    }
    public init(numerator: Int, denominator: Int) {
        self.init(num: numerator, den: denominator)
    }
    public init(_ numerator: Int, _ denominator: Int) {
        self.init(num: numerator, den: denominator)
    }
    public init(_ n: Int) {
        self.init(num: n, den: 1)
    }
    public init(_ n: Double) {
        let components = Fraction.rationalComponents(from: n)
        self.init(num: components.numerator, den: components.denominator)
    }
    public init(_ n: Float) {
        self.init(Double(n))
    }
    
    private static func rationalComponents(from value: Double) -> (numerator: Int, denominator: Int)
    {
        if value == 0 || value.isNaN
        {
            return (0, 1)
        }
        precondition(value.isFinite, "Cannot convert non-finite Double to Fraction")
        
        let sign = value < 0 ? -1 : 1
        let absValue = abs(value)
        
        var intPart: Double = 0
        let fractionalPart = modf(absValue, &intPart)
        
        if fractionalPart == 0, let integerValue = Int(exactly: intPart)
        {
            return (sign * integerValue, 1)
        }
        
        let scale = 1_000_000_000.0
        var numerator = Int(round(absValue * scale))
        var denominator = Int(scale)
        let divisor = gcd(numerator, denominator)
        numerator /= divisor
        denominator /= divisor
        return (sign * numerator, denominator)
    }
    
    private static func gcd(_ a: Int, _ b: Int) -> Int
    {
        var a = abs(a)
        var b = abs(b)
        while b != 0
        {
            (a, b) = (b, a % b)
        }
        return a
    }
    
    // Constants
    public static let max = Int.max
    public static let min = Int.min
    public static let zero = Fraction(num: 0, den: 1)
    
    // Computed properties
    public var decimal: Double {
        return Double(numerator) / Double(denominator)
    }
    public var isWholeNumber: Bool {
        return denominator == 1 || numerator == 0
    }
    
    // Binary arithmetic operators
    
    // Private functions
    private mutating func _adjustFraction() {
        self._setSignum()
        self._simplifyFraction()
    }
    private mutating func _simplifyFraction()  {
        if self._numerator == 0 {
            self._denominator = 1
            return
        }
        guard abs(self._numerator) != 1 && self._denominator != 1 else { return }
        
        for n in (2...Swift.min(abs(self._numerator), abs(self._denominator))).reversed() {
            if self._numerator % n == 0 && self._denominator % n == 0 {
                self._numerator /= n
                self._denominator /= n
                return
            }
        }
        
    }
    private mutating func _setSignum() {
        
        guard _numerator != 0 else {
            _denominator = 1
            signum = 0
            return
        }
        
        switch _denominator.signum() + _numerator.signum() {
        case -2:
            _denominator = abs(_denominator)
            _numerator = abs(_numerator)
            signum = 1
        case 0:
            signum = -1
            if _numerator.signum() == 1 {
                _numerator   *= -1
                _denominator *= -1
            }
            
        case 2:
            signum = 1
            
        default: break
            
        }
        
    }
    
}

// Protocol Conformances
extension Fraction: CustomStringConvertible {
    public var description: String {
        
        guard denominator != 1 && numerator != 0 else { return "\(numerator)" }
        
        return "\(numerator)/\(denominator)"
    }
}
extension Fraction: Equatable {
    public static func == (lhs: Fraction, rhs: Fraction) -> Bool {
        return lhs.numerator == rhs.numerator && lhs.denominator == rhs.denominator
    }
}
extension Fraction: Comparable {
    public static func < (lhs: Fraction, rhs: Fraction) -> Bool {
        return Double(lhs.numerator) / Double(lhs.denominator) < Double(rhs.numerator) / Double(rhs.denominator)
    }
}
extension Fraction: ExpressibleByIntegerLiteral {
    
    public typealias IntegerLiteralType = Int
    
    public init(integerLiteral value: Int) {
        self.init(num: value, den: 1)
    }
    
}
extension Fraction: ExpressibleByFloatLiteral {
    
    public typealias FloatLiteralType = Double
    
    public init(floatLiteral value: Double) {
        let components = Fraction.rationalComponents(from: value)
        self.init(num: components.numerator, den: components.denominator)
    }
    
}
extension Fraction: Numeric {
    
    public var magnitude: Fraction {
        return self * self.signum
    }
    
    public typealias Magnitude = Fraction
    
    public init?<T>(exactly source: T) where T : BinaryInteger {
        
        guard let n = Int(exactly: source) else { return nil }
        
        self.init(num: n, den: 1)
    }
    
    // Binary arithmetic operators
    public static func +  (lhs: Fraction, rhs: Fraction) -> Fraction {
        
        return Fraction(num: (lhs.numerator * rhs.denominator) + (rhs.numerator * lhs.denominator),
                        den: lhs.denominator * rhs.denominator)
    }
    public static func -  (lhs: Fraction, rhs: Fraction) -> Fraction {
        
        return Fraction(num: lhs.numerator * rhs.denominator - rhs.numerator * lhs.denominator,
                        den: lhs.denominator * rhs.denominator)
    }
    public static func *  (lhs: Fraction, rhs: Fraction) -> Fraction {
        
        return Fraction(num: lhs.numerator * rhs.numerator,
                        den: lhs.denominator * rhs.denominator)
    }
    public static func /  (lhs: Fraction, rhs: Fraction) -> Fraction {
        precondition(rhs.numerator != 0, "Cannot divide by 0")
        
        return Fraction(num: lhs.numerator * rhs.denominator,
                        den: lhs.denominator * rhs.numerator)
    }
    public static func ** (lhs: Fraction, rhs: Fraction) -> Fraction {
        
        return Fraction(num: Int(pow(Double(lhs.numerator),   rhs.decimal)),
                        den: Int(pow(Double(lhs.denominator), rhs.decimal)))
        
    }
    
    // Compound assignment operators
    public static func +=  (lhs: inout Fraction, rhs: Fraction) {
        lhs = lhs + rhs
    }
    public static func -=  (lhs: inout Fraction, rhs: Fraction) {
        lhs = lhs - rhs
    }
    public static func *=  (lhs: inout Fraction, rhs: Fraction) {
        lhs = lhs * rhs
    }
    public static func /=  (lhs: inout Fraction, rhs: Fraction) {
        lhs = lhs / rhs
    }
    public static func **= (lhs: inout Fraction, rhs: Fraction) {
        lhs = lhs ** rhs
    }
    
}
extension Fraction: SignedNumeric {
    public mutating func negate() {
        self.numerator = -self.numerator
    }
}
extension Fraction: Strideable {
    public typealias Stride = Fraction
    
    public func distance(to other: Fraction) -> Fraction {
        return other - self
    }
    
    public func advanced(by n: Fraction) -> Fraction {
        return self + n
    }
}

// The comparisons of a Fraction with a floating-point value are generic over BinaryFloatingPoint on purpose.
// Fraction is expressible by a float literal, and while these were concrete (Double, Fraction) overloads the
// type checker read `x < 1.0e-12`, for a Double x, as Double < Fraction in every file that imports MathKit.
// A Fraction made from a literal keeps nine decimals, so a tolerance below a billionth was compared as zero
// (and each such comparison paid for a rational conversion). A generic overload ranks below the standard
// library's Double comparison, so a literal next to a Double is a Double again, as written.
// Additional Operators (equality, comparison, arithmetic)
extension Fraction {
    
    // Equality operators with Int, Double, and Float
    public static func == <T: BinaryFloatingPoint>(lhs: Fraction, rhs: T) -> Bool {
        return T(lhs.decimal) == rhs
    }
    public static func == (lhs: Fraction, rhs: Int)    -> Bool {
        return (lhs.numerator == 0 && rhs == 0) || (lhs.denominator == 1 && lhs.numerator == rhs)
    }
    
    public static func == <T: BinaryFloatingPoint>(lhs: T, rhs: Fraction) -> Bool {
        return lhs == T(rhs.decimal)
    }
    public static func == (lhs: Int,    rhs: Fraction) -> Bool {
        return (rhs.numerator == 0 && lhs == 0) || (rhs.denominator == 1 && rhs.numerator == lhs)
    }
    
    // Comparison operators with Double
    public static func < <T: BinaryFloatingPoint>(lhs: Fraction, rhs: T) -> Bool {
        let rhs = Double(rhs)
        return lhs.decimal < rhs
    }
    public static func > <T: BinaryFloatingPoint>(lhs: Fraction, rhs: T) -> Bool {
        let rhs = Double(rhs)
        return !(lhs <= rhs)
    }
    public static func <= <T: BinaryFloatingPoint>(lhs: Fraction, rhs: T) -> Bool {
        let rhs = Double(rhs)
        return lhs < rhs || lhs == rhs
    }
    public static func >= <T: BinaryFloatingPoint>(lhs: Fraction, rhs: T) -> Bool {
        let rhs = Double(rhs)
        return !(lhs < rhs)
    }
    
    public static func < <T: BinaryFloatingPoint>(lhs: T, rhs: Fraction) -> Bool {
        let lhs = Double(lhs)
        return lhs < rhs.decimal
    }
    public static func > <T: BinaryFloatingPoint>(lhs: T, rhs: Fraction) -> Bool {
        let lhs = Double(lhs)
        return !(lhs <= rhs)
    }
    public static func <= <T: BinaryFloatingPoint>(lhs: T, rhs: Fraction) -> Bool {
        let lhs = Double(lhs)
        return lhs < rhs || lhs == rhs
    }
    public static func >= <T: BinaryFloatingPoint>(lhs: T, rhs: Fraction) -> Bool {
        let lhs = Double(lhs)
        return !(lhs < rhs)
    }
    
    // Comparison operators with Int
    public static func <  (lhs: Fraction, rhs: Int) -> Bool {
        return lhs.decimal < Double(rhs)
    }
    public static func >  (lhs: Fraction, rhs: Int) -> Bool {
        return !(lhs <= rhs)
    }
    public static func <= (lhs: Fraction, rhs: Int) -> Bool {
        return lhs < rhs || lhs == rhs
    }
    public static func >= (lhs: Fraction, rhs: Int) -> Bool {
        return !(lhs < rhs)
    }
    
    public static func <  (lhs: Int, rhs: Fraction) -> Bool {
        return Double(lhs) < rhs.decimal
    }
    public static func >  (lhs: Int, rhs: Fraction) -> Bool {
        return !(lhs <= rhs)
    }
    public static func <= (lhs: Int, rhs: Fraction) -> Bool {
        return lhs < rhs || lhs == rhs
    }
    public static func >= (lhs: Int, rhs: Fraction) -> Bool {
        return !(lhs < rhs)
    }
    
    // Comparison operators with Float
    
    
    // Arithmetic operators with Int
    public static func +  (lhs: Fraction, rhs: Int) -> Fraction {
        
        return Fraction(num: lhs.numerator + (rhs * lhs.denominator),
                        den: lhs.denominator)
        
    }
    public static func -  (lhs: Fraction, rhs: Int) -> Fraction {
        
        return Fraction(num: lhs.numerator - rhs * lhs.denominator,
                        den: lhs.denominator)
        
    }
    public static func *  (lhs: Fraction, rhs: Int) -> Fraction {
        
        return Fraction(num: lhs.numerator * rhs,
                        den: lhs.denominator)
        
    }
    public static func /  (lhs: Fraction, rhs: Int) -> Fraction {
        precondition(rhs != 0, "Cannot divide by 0")
        
        return Fraction(num: lhs.numerator,
                        den: lhs.denominator * rhs)
        
    }
    public static func ** (lhs: Fraction, rhs: Int) -> Fraction {
        return Fraction(num: Int(pow(Double(lhs.numerator), Double(rhs))),
                        den: Int(pow(Double(lhs.denominator), Double(rhs))))
    }
    
    public static func +  (lhs: Int, rhs: Fraction) -> Fraction {
        
        return Fraction(num: lhs * rhs.denominator + rhs.numerator,
                        den: rhs.denominator)
        
    }
    public static func -  (lhs: Int, rhs: Fraction) -> Fraction {
        
        return Fraction(num: lhs * rhs.denominator - rhs.numerator,
                        den: rhs.denominator)
        
    }
    public static func *  (lhs: Int, rhs: Fraction) -> Fraction {
        
        return Fraction(num: lhs * rhs.numerator,
                        den: rhs.denominator)
        
    }
    public static func /  (lhs: Int, rhs: Fraction) -> Fraction {
        precondition(rhs.numerator != 0, "Cannot divide by 0")
        
        return Fraction(num: lhs * rhs.denominator,
                        den: rhs.numerator)
    }
    
    public static func +=  (lhs: inout Fraction, rhs: Int) {
        lhs = lhs + rhs
    }
    public static func -=  (lhs: inout Fraction, rhs: Int) {
        lhs = lhs - rhs
    }
    public static func *=  (lhs: inout Fraction, rhs: Int) {
        lhs = lhs * rhs
    }
    public static func /=  (lhs: inout Fraction, rhs: Int) {
        lhs = lhs / rhs
    }
    public static func **= (lhs: inout Fraction, rhs: Int) {
        return lhs = lhs ** rhs
    }
    
    // Arithmetic operators with Double
    public static func +  (lhs: Fraction, rhs: Double) -> Fraction {
        
        return lhs + Fraction(rhs)
        
    }
    public static func -  (lhs: Fraction, rhs: Double) -> Fraction {
        
        return lhs - Fraction(rhs)
        
    }
    public static func *  (lhs: Fraction, rhs: Double) -> Fraction {
        
        return lhs * Fraction(rhs)
        
    }
    public static func /  (lhs: Fraction, rhs: Double) -> Fraction {
        precondition(rhs != 0.0, "Cannot divide by 0")
        
        return lhs / Fraction(rhs)
        
    }
    public static func ** (lhs: Fraction, rhs: Double) -> Fraction {
        return Fraction(num: Int(pow(Double(lhs.numerator), rhs)),
                        den: Int(pow(Double(lhs.denominator), rhs)))
    }
    
    public static func +  (lhs: Double, rhs: Fraction) -> Fraction {
        
        return Fraction(lhs) + rhs
        
    }
    public static func -  (lhs: Double, rhs: Fraction) -> Fraction {
        
        return Fraction(lhs) - rhs
        
    }
    public static func *  (lhs: Double, rhs: Fraction) -> Fraction {
        
        return Fraction(lhs) * rhs
        
    }
    public static func /  (lhs: Double, rhs: Fraction) -> Fraction {
        precondition(rhs.numerator != 0, "Cannot divide by 0")
        
        return Fraction(lhs) / rhs
    }
    
    public static func +=  (lhs: inout Fraction, rhs: Double) {
        lhs = lhs + rhs
    }
    public static func -=  (lhs: inout Fraction, rhs: Double) {
        lhs = lhs - rhs
    }
    public static func *=  (lhs: inout Fraction, rhs: Double) {
        lhs = lhs * rhs
    }
    public static func /=  (lhs: inout Fraction, rhs: Double) {
        lhs = lhs / rhs
    }
    public static func **= (lhs: inout Fraction, rhs: Double) {
        return lhs = lhs ** rhs
    }
    
    // Arithmetic operators with Float
    public static func +  (lhs: Fraction, rhs: Float) -> Fraction {
        
        return lhs + Fraction(rhs)
        
    }
    public static func -  (lhs: Fraction, rhs: Float) -> Fraction {
        
        return lhs - Fraction(rhs)
        
    }
    public static func *  (lhs: Fraction, rhs: Float) -> Fraction {
        
        return lhs * Fraction(rhs)
        
    }
    public static func /  (lhs: Fraction, rhs: Float) -> Fraction {
        precondition(rhs != 0.0, "Cannot divide by 0")
        
        return lhs / Fraction(rhs)
        
    }
    public static func ** (lhs: Fraction, rhs: Float) -> Fraction {
        return Fraction(num: Int(pow(Double(lhs.numerator), Double(rhs))),
                        den: Int(pow(Double(lhs.denominator), Double(rhs))))
    }
    
    public static func +  (lhs: Float, rhs: Fraction) -> Fraction {
        
        return Fraction(lhs) + rhs
        
    }
    public static func -  (lhs: Float, rhs: Fraction) -> Fraction {
        
        return Fraction(lhs) - rhs
        
    }
    public static func *  (lhs: Float, rhs: Fraction) -> Fraction {
        
        return Fraction(lhs) * rhs
        
    }
    public static func /  (lhs: Float, rhs: Fraction) -> Fraction {
        precondition(rhs.numerator != 0, "Cannot divide by 0")
        
        return Fraction(lhs) / rhs
    }
    
    public static func +=  (lhs: inout Fraction, rhs: Float) {
        lhs = lhs + rhs
    }
    public static func -=  (lhs: inout Fraction, rhs: Float) {
        lhs = lhs - rhs
    }
    public static func *=  (lhs: inout Fraction, rhs: Float) {
        lhs = lhs * rhs
    }
    public static func /=  (lhs: inout Fraction, rhs: Float) {
        lhs = lhs / rhs
    }
    public static func **= (lhs: inout Fraction, rhs: Float) {
        return lhs = lhs ** rhs
    }
    
}

// Extensions of numeric types to integrate Fraction
public extension Int {
    init (_ fraction: Fraction) {
        self = fraction.numerator / fraction.denominator
    }
}
public extension Double {
    init (_ fraction: Fraction) {
        self = Double(fraction.numerator) / Double(fraction.denominator)
    }
    
    static func +=  (lhs: inout Double, rhs: Fraction) {
        lhs = lhs + rhs.decimal
    }
    static func -=  (lhs: inout Double, rhs: Fraction) {
        lhs = lhs - rhs.decimal
    }
    static func *=  (lhs: inout Double, rhs: Fraction) {
        lhs = lhs * rhs.decimal
    }
    static func /=  (lhs: inout Double, rhs: Fraction) {
        lhs = lhs / rhs.decimal
    }
    
}
public extension Float {
    init (_ fraction: Fraction) {
        self = Float(fraction.numerator) / Float(fraction.denominator)
    }
}

