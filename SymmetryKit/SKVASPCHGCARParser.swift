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

public final class SKVASPCHGCARParser: SKParser, ProgressReporting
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
 
  var dimensions: SIMD3<Int32> = SIMD3<Int32>()
  var gridData: [Float] = []
  var range: (Double, Double) = (0.0,0.0)
  var average: Double = 0.0
  var variance: Double = 0.0
  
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
  
    var scannedLine: String?
  
    // scan line
  
    // update progress
    currentProgressCount += 1.0
    if( Int(currentProgressCount * percentageFinishedStep) > Int((currentProgressCount-1.0) * percentageFinishedStep))
    {
      progress.completedUnitCount += 1
    }
  
    // skip commentline
    guard !scanner.isAtEnd else
    {
      throw SKParserError.containsNoData
    }
    scanner.charactersToBeSkipped = nil
    scannedLine = scanner.scanUpToCharacters(from: newLineChararterSet)
    if !scanner.isAtEnd && scanner.string[scanner.currentIndex].isNewline
    {
      scanner.currentIndex = scanner.string.index(after: scanner.currentIndex)
    }
    scanner.charactersToBeSkipped = CharacterSet.whitespacesAndNewlines
  
    // the structure: the scaling factor, the lattice vectors, the species and the atoms (as a POSCAR)
    let structure: (cell: SKCell, atoms: [SKAsymmetricAtom]) = try SKVASPPOSCARParser.readStructure(scanner: scanner)
    cell = structure.cell
    a = cell.unitCell[0]
    b = cell.unitCell[1]
    c = cell.unitCell[2]
    let atoms: [SKAsymmetricAtom] = structure.atoms
    
    scannedLine = scanner.scanUpToCharacters(from: newLineChararterSet)
    if let words: [String] = scannedLine?.components(separatedBy: CharacterSet.whitespaces).filter({!$0.isEmpty}),
       words.count >= 3
    {
      if let x: Int32 = Int32(words[0]), let y: Int32 = Int32(words[1]), let z: Int32 = Int32(words[2])
      {
        dimensions = SIMD3<Int32>(x, y, z)
      }
      else
      {
        throw SKParserError.VTKMissingDimensions
      }
    }
    
    var sum: Double = 0.0
    var sumSquared: Double = 0.0
    var max: Float = -Float.greatestFiniteMagnitude
    var min: Float = Float.greatestFiniteMagnitude
    let inverseVolume: Float = Float(1.0/cell.volume)
    let numberOfValues: Int = Int(dimensions.x * dimensions.y * dimensions.z)
    gridData = Array<Float>(repeating: 0.0, count: numberOfValues)
    for z: Int32 in 0..<dimensions.z  // Z is the outer loop
    {
      for y: Int32 in 0..<dimensions.y  // Y is the middle loop
      {
        for x: Int32 in 0..<dimensions.x  // X is the inner loop
        {
          scannedLine = scanner.scanUpToCharacters(from: whiteSpacesAndNewlines)
          if let words: [String] = scannedLine?.components(separatedBy: CharacterSet.whitespaces).filter({!$0.isEmpty}),
             words.count >= 1
          {
            if let value: Float = Float(words[0])
            {
              let index: Int = Int(x+dimensions.x*y+z*dimensions.x*dimensions.y)
              let dataPoint: Float = value * inverseVolume
              
              let doublePoint: Double = Double(dataPoint)
              sum += doublePoint
              sumSquared += doublePoint * doublePoint
              
              gridData[index] = dataPoint
              if(dataPoint > max)
              {
                max = dataPoint
              }
              if(dataPoint < min)
              {
                min = dataPoint
              }
            }
          }
        }
      }
    }
    let totalGridSize: Int = Int(dimensions.x * dimensions.y * dimensions.z)
    self.average = totalGridSize > 0 ? (sum / Double(totalGridSize)) : 0.0
    self.variance = totalGridSize > 0 ? ((sumSquared - (sum * sum) / Double(totalGridSize)) / Double(Swift.max(1, totalGridSize - 1))) : 0.0
    self.range = (Double(min), Double(max))
    
    addFrameToStructure(atoms: atoms, periodic: periodic)
    currentFrame += 1
  }
  
  private func addFrameToStructure(atoms: [SKAsymmetricAtom], periodic: Bool)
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
  
        scene[currentMovie][currentFrame].kind = .VASPDensityVolume
        scene[currentMovie][currentFrame].VASPType = .CHGCAR
  
        scene[currentMovie][currentFrame].cell = cell
        scene[currentMovie][currentFrame].periodic = true
        scene[currentMovie][currentFrame].displayName = self.displayName
  
        scene[currentMovie][currentFrame].atoms = atoms
        scene[currentMovie][currentFrame].spaceGroupHallNumber = 1
  
        scene[currentMovie][currentFrame].dimensions = self.dimensions
        scene[currentMovie][currentFrame].range = self.range
        scene[currentMovie][currentFrame].average = self.average
        scene[currentMovie][currentFrame].variance = self.variance
        scene[currentMovie][currentFrame].gridData = self.gridData.withUnsafeBufferPointer({Data(buffer: $0)})
        scene[currentMovie][currentFrame].dataType = .Float
      }
    }
  }
}

