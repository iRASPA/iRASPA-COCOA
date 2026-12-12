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
import LogViewKit

public final class SKVASPPOSCARParser: SKParser, ProgressReporting
{
  var cellFormulaUnitsZ: Int = 0
  var scanner: Scanner
  let letterSet: CharacterSet
  let nonLetterSet: CharacterSet
  let whiteSpacesAndNewlines: CharacterSet
  let keywordSet: CharacterSet
  let newLineChararterSet: CharacterSet
  
  var a: SIMD3<Double> = SIMD3<Double>(20.0,0.0,0.0)
  var b: SIMD3<Double> = SIMD3<Double>(0.0,20.0,0.0)
  var c: SIMD3<Double> = SIMD3<Double>(0.0,0.0,20.0)
  var cell: SKCell = SKCell(a: 20.0, b: 20.0, c: 20.0, alpha: 90.0*Double.pi/180.0, beta: 90.0*Double.pi/180.0, gamma: 90.0*Double.pi/180.0)
  
  var displayName: String = ""
  
  var currentMovie: Int = 0
  var currentFrame: Int = 0
  
  public var progress: Progress
  let totalProgressCount: Int
  var currentProgressCount: Double = 0.0
  let percentageFinishedStep: Double
  
  public init(displayName: String, data: Data) throws
  {
    self.displayName = displayName
    
    guard let string: String = String(data: data, encoding: String.Encoding.utf8) ?? String(data: data, encoding: String.Encoding.ascii) else
    {
      throw SKParserError.failedDecoding
    }
    
    self.scanner = Scanner(string: string)
    self.scanner.charactersToBeSkipped = CharacterSet.whitespacesAndNewlines
    
    let mutableletterSet: CharacterSet = CharacterSet(charactersIn: "\"#$\'_;[]")
    letterSet = mutableletterSet as CharacterSet
    nonLetterSet = letterSet.inverted
    
    whiteSpacesAndNewlines = CharacterSet.whitespacesAndNewlines
    keywordSet = CharacterSet.whitespacesAndNewlines.inverted
    
    newLineChararterSet = CharacterSet.newlines
    
    // report progress in steps of 10% (updating faster makes Progress/updating slow)
    progress = Progress()
    progress.totalUnitCount = 10
    
    // work is defined in terms of the number of lines to parse
    totalProgressCount = string.components(separatedBy: newLineChararterSet).count
    percentageFinishedStep = 10.0/Double(max(totalProgressCount - 1,1))
  }
  
  public override func startParsing() throws
  {
    let periodic = true
    
    // update progress
    currentProgressCount += 1.0
    if( Int(currentProgressCount * percentageFinishedStep) > Int((currentProgressCount-1.0) * percentageFinishedStep))
    {
      progress.completedUnitCount += 1
    }
    
    // read comment line (often carries the structure/material name, e.g. "MFI", "BaTiO3", "ZIF-8")
    guard !scanner.isAtEnd else
    {
      throw SKParserError.containsNoData
    }
    scanner.charactersToBeSkipped = nil
    let commentLine: String? = scanner.scanUpToCharacters(from: newLineChararterSet)?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
    if !scanner.isAtEnd && scanner.string[scanner.currentIndex].isNewline
    {
      scanner.currentIndex = scanner.string.index(after: scanner.currentIndex)
    }
    scanner.charactersToBeSkipped = CharacterSet.whitespacesAndNewlines
    
    // the structure: the scaling factor, the lattice vectors, the species and the atoms
    let structure: (cell: SKCell, atoms: [SKAsymmetricAtom]) = try SKVASPPOSCARParser.readStructure(scanner: scanner)
    cell = structure.cell
    a = cell.unitCell[0]
    b = cell.unitCell[1]
    c = cell.unitCell[2]
    
    addFrameToStructure(atoms: structure.atoms, periodic: periodic, commentLine: commentLine)
    currentFrame += 1
  }
  
  
  // MARK: -
  // MARK: The structure part of a POSCAR (shared with the CHGCAR, LOCPOT, ELFCAR and XDATCAR parsers)
  
  static func parseError(_ message: String) -> NSError
  {
    return NSError(domain: SKParserError.domain, code: SKParserError.code.containsNoData.rawValue, userInfo: [NSLocalizedDescriptionKey : "POSCAR parse error: " + message])
  }
  
  // A number of a POSCAR, the whole token: digits with an optional sign, point and exponent, the exponent also with
  // the 'D' that Fortran writes ("0.5D-01" was refused by Double), and finite ("nan" and "inf" were numbers that
  // passed every check on the scaling factor and the cell).
  static func parseNumber(_ token: String, context: String) throws -> Double
  {
    var text: String = ""
    var wellFormed: Bool = !token.isEmpty
    var hasNonZeroMantissaDigit: Bool = false
    var inExponent: Bool = false
    for character in token
    {
      var current: Character = character
      if current == "D" || current == "d"
      {
        current = "e"
      }
      if !(current.isASCII && (current.isNumber || current == "+" || current == "-" || current == "." || current == "e" || current == "E"))
      {
        wellFormed = false
      }
      if current == "e" || current == "E"
      {
        inExponent = true
      }
      else if !inExponent, current.isASCII, let digit = current.wholeNumberValue, digit != 0
      {
        hasNonZeroMantissaDigit = true
      }
      text.append(current)
    }
    // one leading plus sign is taken off; a second sign is no number
    if wellFormed && text.hasPrefix("+")
    {
      text.removeFirst()
      if text.hasPrefix("+") || text.hasPrefix("-")
      {
        wellFormed = false
      }
    }
    // finite, and no number too small to represent read as zero
    if wellFormed, let value: Double = Double(text), value.isFinite, !(value == 0.0 && hasNonZeroMantissaDigit)
    {
      return value
    }
    throw parseError("'\(token)' is not a number in \(context)")
  }
  
  static func splitTokens(_ line: String) -> [String]
  {
    return line.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter({!$0.isEmpty})
  }
  
  static func isIntegerToken(_ token: String) -> Bool
  {
    var digits: Substring = Substring(token)
    if let first = digits.first, first == "+" || first == "-"
    {
      digits = digits.dropFirst()
    }
    return !digits.isEmpty && digits.allSatisfy({$0.isASCII && $0.isNumber})
  }
  
  // The next line with content; blank lines are skipped by the scanner, and a line holding only a comment is skipped
  // here. '#' and '!' both start a comment (VASP input uses either).
  static func readLine(scanner: Scanner) -> String?
  {
    while let scannedLine: String = scanner.scanUpToCharacters(from: CharacterSet.newlines)
    {
      var line: Substring = Substring(scannedLine)
      if let commentPosition = line.firstIndex(where: {$0 == "#" || $0 == "!"})
      {
        line = line[..<commentPosition]
      }
      let trimmed: String = line.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
      if !trimmed.isEmpty
      {
        return trimmed
      }
    }
    return nil
  }
  
  static func readRequiredLine(scanner: Scanner, context: String) throws -> String
  {
    guard let line: String = readLine(scanner: scanner) else
    {
      throw parseError(context)
    }
    return line
  }
  
  // The universal scaling factor and the three lattice vectors, scaled. A negative scaling factor is the volume of
  // the cell: the lattice vectors are scaled to it. A zero scaling factor or a cell without volume gave infinite
  // or NaN coordinates instead of an error.
  static func readLattice(scanner: Scanner) throws -> (unitCell: double3x3, scale: Double)
  {
    guard let scaleLine: String = readLine(scanner: scanner),
          let scaleToken: String = splitTokens(scaleLine).first else
    {
      throw SKParserError.VASPMissingScaleFactor
    }
    let scaleFactor: Double = try parseNumber(scaleToken, context: "the universal scaling factor")
    
    var vectors: [SIMD3<Double>] = []
    for vectorIndex in 0..<3
    {
      guard let line: String = readLine(scanner: scanner) else
      {
        throw SKParserError.MissingCellParameters
      }
      let tokens: [String] = splitTokens(line)
      guard tokens.count >= 3 else
      {
        throw SKParserError.MissingCellParameters
      }
      let context: String = "lattice vector \(vectorIndex + 1)"
      vectors.append(SIMD3<Double>(try parseNumber(tokens[0], context: context),
                                   try parseNumber(tokens[1], context: context),
                                   try parseNumber(tokens[2], context: context)))
    }
    let rawUnitCell: double3x3 = double3x3([vectors[0], vectors[1], vectors[2]])
    
    if scaleFactor == 0.0
    {
      throw parseError("the universal scaling factor is zero")
    }
    let rawVolume: Double = fabs(rawUnitCell.determinant)
    if !(rawVolume > 0.0)
    {
      throw parseError("the lattice vectors do not span a cell (zero volume)")
    }
    let scale: Double = scaleFactor < 0.0 ? cbrt(-scaleFactor / rawVolume) : scaleFactor
    return (scale * rawUnitCell, scale)
  }
  
  static func parseSpeciesCounts(_ tokens: [String], context: String) throws -> [Int]
  {
    if tokens.isEmpty
    {
      throw parseError(context)
    }
    var counts: [Int] = []
    for token in tokens
    {
      guard isIntegerToken(token), let count: Int = Int(token) else
      {
        throw parseError("expected species count in \(context)")
      }
      // a negative count would be summed into the number of atoms
      if count < 0
      {
        throw parseError("negative species count \(count) in \(context)")
      }
      counts.append(count)
    }
    return counts
  }
  
  // The line of element symbols (VASP 5; absent in VASP 4) and the line of species counts.
  static func readSpeciesLines(scanner: Scanner) throws -> (labels: [String], counts: [Int])
  {
    let firstSpeciesLine: String = try readRequiredLine(scanner: scanner, context: "missing element symbols or species counts")
    let firstTokens: [String] = splitTokens(firstSpeciesLine)
    
    if !firstTokens.isEmpty && firstTokens.allSatisfy({isIntegerToken($0)})
    {
      return ([], try parseSpeciesCounts(firstTokens, context: "species counts line"))
    }
    
    let countsLine: String = try readRequiredLine(scanner: scanner, context: "missing species counts after element symbols")
    let counts: [Int] = try parseSpeciesCounts(splitTokens(countsLine), context: "species counts line")
    
    if firstTokens.count != counts.count
    {
      throw parseError("number of element symbols (\(firstTokens.count)) does not match number of species counts (\(counts.count))")
    }
    return (firstTokens, counts)
  }
  
  // The optional "Selective dynamics" line and the coordinate mode. VASP reads the first character of the mode line
  // alone: 'C', 'c', 'K' or 'k' is Cartesian, 'D' or 'd' direct.
  static func readCoordinateMode(scanner: Scanner) throws -> (fractional: Bool, hasSelectiveDynamics: Bool)
  {
    var hasSelectiveDynamics: Bool = false
    var line: String = try readRequiredLine(scanner: scanner, context: "missing coordinate mode or selective dynamics flag")
    if line.lowercased().hasPrefix("selective")
    {
      hasSelectiveDynamics = true
      line = try readRequiredLine(scanner: scanner, context: "missing coordinate mode after selective dynamics flag")
    }
    
    guard let mode: String = splitTokens(line).first, let first: Character = mode.lowercased().first else
    {
      throw parseError("missing Direct/Cartesian coordinate mode")
    }
    if first == "d"
    {
      return (true, hasSelectiveDynamics)
    }
    if first == "c" || first == "k"
    {
      return (false, hasSelectiveDynamics)
    }
    throw parseError("expected Direct or Cartesian coordinate mode, got '\(mode)'")
  }
  
  // The selective-dynamics flags of an atom line: 'T' lets the atom move along that lattice vector, 'F' holds it.
  // VASP reads a Fortran logical: T or F, also written .TRUE. and .FALSE.
  static func parseFixedFlags(_ tokens: [String]) throws -> Bool3
  {
    var fixed: [Bool] = [false, false, false]
    for i in 0..<3
    {
      let flag: String = tokens[3 + i].uppercased()
      var letter: Character = flag.first ?? " "
      if letter == ".", flag.count > 1
      {
        letter = flag[flag.index(after: flag.startIndex)]
      }
      if letter != "T" && letter != "F"
      {
        throw parseError("expected a selective dynamics flag T or F, got '\(tokens[3 + i])'")
      }
      fixed[i] = (letter == "F")
    }
    return Bool3(fixed[0], fixed[1], fixed[2])
  }
  
  // The element of a species. A VASP species label carries its POTCAR variant ('Fe_pv', 'O_s', 'Fe_pv/5ae3c0' in
  // VASP 5.4 and later): the element is the part before it. An unnamed species (VASP 4) takes its number in the
  // file for an element; past the table there is none.
  static func atomicNumber(forSpeciesLabel label: String?, speciesIndex: Int) -> Int
  {
    if let label = label
    {
      let element: String = String(label.prefix(while: {$0 != "_" && $0 != "/"}))
      if let atomicNumber: Int = SKElement.atomicNumber(forSymbol: element), atomicNumber > 0
      {
        return atomicNumber
      }
    }
    return speciesIndex + 1 < PredefinedElements.sharedInstance.elementSet.count ? speciesIndex + 1 : 0
  }
  
  // Reads the scaling factor, the lattice vectors, the species lines, the coordinate mode and the atoms; the
  // scanner must be past the comment line and is left after the last atom line. Cartesian positions are scaled by
  // the scaling factor like the lattice vectors, and stay Cartesian ('fractional' is false on the atoms).
  static func readStructure(scanner: Scanner) throws -> (cell: SKCell, atoms: [SKAsymmetricAtom])
  {
    let lattice: (unitCell: double3x3, scale: Double) = try readLattice(scanner: scanner)
    let species: (labels: [String], counts: [Int]) = try readSpeciesLines(scanner: scanner)
    let mode: (fractional: Bool, hasSelectiveDynamics: Bool) = try readCoordinateMode(scanner: scanner)
    
    let cell: SKCell = SKCell(unitCell: lattice.unitCell)
    var atoms: [SKAsymmetricAtom] = []
    
    for (speciesIndex, numberOfAtoms) in species.counts.enumerated()
    {
      let atomicNumber: Int = SKVASPPOSCARParser.atomicNumber(forSpeciesLabel: speciesIndex < species.labels.count ? species.labels[speciesIndex] : nil, speciesIndex: speciesIndex)
      let chemicalElement: String = PredefinedElements.sharedInstance.elementSet[atomicNumber].chemicalSymbol
      
      for _ in 0..<numberOfAtoms
      {
        let atomLine: String = try readRequiredLine(scanner: scanner, context: "unexpected end of file while reading atom positions")
        let tokens: [String] = splitTokens(atomLine)
        if tokens.count < (mode.hasSelectiveDynamics ? 6 : 3)
        {
          throw parseError("incomplete atom coordinate line")
        }
        let rawPosition: SIMD3<Double> = SIMD3<Double>(x: try parseNumber(tokens[0], context: "an atom coordinate line"),
                                                       y: try parseNumber(tokens[1], context: "an atom coordinate line"),
                                                       z: try parseNumber(tokens[2], context: "an atom coordinate line"))
        
        let atom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "new", elementId: 0, uniqueForceFieldName: chemicalElement, position: SIMD3<Double>(0.0,0.0,0.0), charge: 0.0, color: NSColor.black, drawRadius: 1.0, bondDistanceCriteria: 1.0, occupancy: 1.0)
        
        atom.elementIdentifier = atomicNumber
        atom.displayName = chemicalElement
        atom.uniqueForceFieldName = chemicalElement
        atom.position = mode.fractional ? rawPosition : lattice.scale * rawPosition
        atom.fractional = mode.fractional
        if mode.hasSelectiveDynamics
        {
          atom.isFixed = try parseFixedFlags(tokens)
        }
        
        atoms.append(atom)
      }
    }
    
    return (cell, atoms)
  }
  
  private func addFrameToStructure(atoms: [SKAsymmetricAtom], periodic: Bool, commentLine: String? = nil)
  {
    
    if (atoms.count > 0)
    {
      if (currentMovie >= scene.count)
      {
        scene.append([SKStructure]())
      }
      
      if (currentFrame >= scene[currentMovie].count)
      {
        scene[currentMovie].append(SKStructure())
      
        scene[currentMovie][currentFrame].kind = .crystal
        
        scene[currentMovie][currentFrame].cell = cell
        scene[currentMovie][currentFrame].periodic = true
        scene[currentMovie][currentFrame].displayName = self.displayName
        
        scene[currentMovie][currentFrame].atoms = atoms
        scene[currentMovie][currentFrame].spaceGroupHallNumber = 1
        let hints: [String] = commentLine.flatMap { $0.isEmpty ? nil : [$0] } ?? []
        scene[currentMovie][currentFrame].applyInferredMaterialType(extraNames: hints)
      }
    }
  }
}

