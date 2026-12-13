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

/// Base `NumberFormatter` that displays a fixed-precision short string while editing at full precision.
open class DualPrecisionNumberFormatter: NumberFormatter, @unchecked Sendable
{
  public struct Configuration
  {
    public let maximumIntegerDigits: Int
    public let fractionDigits: Int
    public let maximumSignificantDigits: Int
    public let padBeforePrefix: Bool
    public let suffix: String?
    public let showPlusSign: Bool
    
    public init(maximumIntegerDigits: Int,
                fractionDigits: Int,
                maximumSignificantDigits: Int = 16,
                padBeforePrefix: Bool = true,
                suffix: String? = nil,
                showPlusSign: Bool = false)
    {
      self.maximumIntegerDigits = maximumIntegerDigits
      self.fractionDigits = fractionDigits
      self.maximumSignificantDigits = maximumSignificantDigits
      self.padBeforePrefix = padBeforePrefix
      self.suffix = suffix
      self.showPlusSign = showPlusSign
    }
  }
  
  private let config: Configuration
  private let shortFormatter: NumberFormatter
  private let longFormatter: NumberFormatter
  
  open class var configuration: Configuration
  {
    return Configuration(maximumIntegerDigits: 4, fractionDigits: 3)
  }
  
  private static func makeShortFormatter(from config: Configuration) -> NumberFormatter
  {
    let formatter: NumberFormatter = NumberFormatter()
    formatter.numberStyle = .decimal
    if config.padBeforePrefix
    {
      formatter.paddingPosition = .beforePrefix
    }
    formatter.minimumIntegerDigits = 1
    formatter.minimumFractionDigits = config.fractionDigits
    formatter.maximumFractionDigits = config.fractionDigits
    if let suffix: String = config.suffix
    {
      formatter.positiveSuffix = suffix
      formatter.negativeSuffix = suffix
    }
    if config.showPlusSign
    {
      formatter.positivePrefix = formatter.plusSign
    }
    return formatter
  }
  
  private static func makeLongFormatter(from config: Configuration) -> NumberFormatter
  {
    let formatter: NumberFormatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.usesSignificantDigits = true
    formatter.maximumSignificantDigits = config.maximumSignificantDigits
    return formatter
  }
  
  private func configureSelf(from config: Configuration)
  {
    self.numberStyle = .decimal
    self.usesSignificantDigits = true
    self.maximumSignificantDigits = config.maximumSignificantDigits
  }
  
  public override init()
  {
    let config: Configuration = type(of: self).configuration
    self.config = config
    self.shortFormatter = DualPrecisionNumberFormatter.makeShortFormatter(from: config)
    self.longFormatter = DualPrecisionNumberFormatter.makeLongFormatter(from: config)
    super.init()
    configureSelf(from: config)
  }
  
  public required init?(coder aDecoder: NSCoder)
  {
    let config: Configuration = type(of: self).configuration
    self.config = config
    self.shortFormatter = DualPrecisionNumberFormatter.makeShortFormatter(from: config)
    self.longFormatter = DualPrecisionNumberFormatter.makeLongFormatter(from: config)
    super.init(coder: aDecoder)
    configureSelf(from: config)
  }
  
  public override func string(for obj: Any?) -> String?
  {
    if let number: NSNumber = obj as? NSNumber
    {
      return shortFormatter.string(from: number)
    }
    return super.string(for: obj)
  }
  
  public override func editingString(for obj: Any) -> String?
  {
    if let number: NSNumber = obj as? NSNumber
    {
      return longFormatter.string(from: number)
    }
    return nil
  }

  public override func getObjectValue(_ obj: AutoreleasingUnsafeMutablePointer<AnyObject?>?,
                                      for string: String,
                                      errorDescription error: AutoreleasingUnsafeMutablePointer<NSString?>?) -> Bool
  {
    if super.getObjectValue(obj, for: string, errorDescription: nil)
    {
      return true
    }

    var normalized: String = string.trimmingCharacters(in: .whitespacesAndNewlines)
    if let suffix: String = config.suffix, !suffix.isEmpty, normalized.hasSuffix(suffix)
    {
      normalized = String(normalized.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
    }
    let plus: String = self.plusSign ?? "+"
    if !plus.isEmpty && normalized.hasPrefix(plus)
    {
      normalized = String(normalized.dropFirst(plus.count)).trimmingCharacters(in: .whitespaces)
    }

    if normalized != string, super.getObjectValue(obj, for: normalized, errorDescription: nil)
    {
      return true
    }
    return super.getObjectValue(obj, for: string, errorDescription: error)
  }
}

public class AngleNumberFormatter: DualPrecisionNumberFormatter, @unchecked Sendable
{
  public override class var configuration: Configuration
  {
    return Configuration(maximumIntegerDigits: 3, fractionDigits: 3, suffix: "°")
  }
}

public class CartesianNumberFormatter: DualPrecisionNumberFormatter, @unchecked Sendable
{
  public override class var configuration: Configuration
  {
    return Configuration(maximumIntegerDigits: 4, fractionDigits: 3)
  }
}

public class ChargeNumberFormatter: DualPrecisionNumberFormatter, @unchecked Sendable
{
  public override class var configuration: Configuration
  {
    return Configuration(maximumIntegerDigits: 2, fractionDigits: 3, padBeforePrefix: false, showPlusSign: true)
  }
}

public class FractionalNumberFormatter: DualPrecisionNumberFormatter, @unchecked Sendable
{
  public override class var configuration: Configuration
  {
    return Configuration(maximumIntegerDigits: 2, fractionDigits: 5)
  }
}

public class OccupancyNumberFormatter: DualPrecisionNumberFormatter, @unchecked Sendable
{
  public override class var configuration: Configuration
  {
    return Configuration(maximumIntegerDigits: 1, fractionDigits: 2, maximumSignificantDigits: 5)
  }
}

public class FullPrecisionNumberFormatter: NumberFormatter, @unchecked Sendable
{
  public override init()
  {
    super.init()
    self.numberStyle = .decimal
    self.usesSignificantDigits = true
    self.maximumSignificantDigits = 16
  }
  
  public required init?(coder aDecoder: NSCoder)
  {
    super.init(coder: aDecoder)
    self.numberStyle = .decimal
    self.usesSignificantDigits = true
    self.maximumSignificantDigits = 16
  }
}
