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

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import simd
import MathKit


// By tradition, the ATOM keyword is used to identify proteins or nucleic acid atoms, and keyword HETATM is used to identify atoms in small molecules
// Protein and nucleic acid chains are specified by the TER keyword, as well as a one-letter designation in the coordinate records. The chains are included one after another in the file, separated by a TER record to indicate that the chains are not physically connected to each other. Most molecular graphics programs look for this TER record so that they don't draw a bond to connect different chains.
// PDB format files use the MODEL keyword to indicate multiple molecules in a single file. This was initially created to archive coordinate sets that include several different models of the same structure, like the structural ensembles obtained in NMR analysis. When you view these files, you will see dozens of similar molecules all superimposed. The MODEL keyword is now also used in biological assembly files to separate the many symmetrical copies of the molecule that are generated from the asymmetric unit
// http://pdb101.rcsb.org/learn/guide-to-understanding-pdb-data/biological-assemblies

// A Movie consists of a list of frames
// MODEL    1
// ... -> frame
// ENDMDL

public final class SKPDBParser: SKParser, ProgressReporting
{
  var displayName: String
  let rawData: Data
  
  var periodic: Bool = false
  var onlyAsymmetricUnitMolecule: Bool = false
  var asMolecule: Bool = false
  var asProtein: Bool = false
  var preview: Bool = false
  /// PDB TER records end a polymer chain. When false (default), TER is ignored so
  /// every chain stays in one structure; when true, each TER starts a new movie.
  var separatePolymerChains: Bool = false
  
  var spaceGroup: SKSpacegroup = SKSpacegroup()
  var scaleMatrixDefined: [Bool] = [false, false, false]
  var scaleMatrix: double3x3 = double3x3(1.0)
  var translation: SIMD3<Double> = SIMD3<Double>(0.0,0.0,0.0)
  var a: Double = 20.0
  var b: Double = 20.0
  var c: Double = 20.0
  var alpha: Double = 90.0
  var beta: Double = 90.0
  var gamma: Double = 90.0
  
  var cell: SKCell = SKCell(a: 20.0, b: 20.0, c: 20.0, alpha: 90.0*Double.pi/180.0, beta: 90.0*Double.pi/180.0, gamma: 90.0*Double.pi/180.0)
  
  var atoms: [SKAsymmetricAtom] = []
  
  var currentMovie: Int = 0
  var currentFrame: Int = 0
  
  var numberOfAminoAcidAtoms: Int = 0
  var numberOfNucleicAcidAtoms: Int = 0
  var ligandAtoms: Int = 0
  var numberOfSolventAtoms: Int = 0
  var numberOfAtoms: Int = 0
  
  var proteinDetected: Bool = false
  var dnaDetected: Bool = false
  /// An entry solved in solution or in the microscope carries a placeholder cell.
  var experimentIsNonPeriodic: Bool = false
  
  private struct ResidueKey: Hashable
  {
    let chain: Character
    let sequence: Int
  }
  
  private struct ResidueRecord
  {
    var name: String = ""
    var hasNitrogen: Bool = false
    var hasAlphaCarbon: Bool = false
    var hasCarbonyl: Bool = false
    var water: Bool = false
    var nucleotide: Bool = false
    var nitrogen: SIMD3<Double> = .zero
    var carbonyl: SIMD3<Double> = .zero
  }
  
  private struct CachedResidueLookup
  {
    let isAminoAcid: Bool
    let isBackbone: Bool
    let isNucleotide: Bool
    let elementIdentifier: Int
    let elementSymbol: String
  }

  private var polymerChains: Set<Character> = []
  private var modifiedResidues: Set<String> = []
  private var residues: [ResidueKey: ResidueRecord] = [:]
  private var titleHints: [String] = []
  private var internedStrings4: [UInt32: String] = [:]
  private var internedTrimmed4: [UInt32: String] = [:]
  private var residueLookupCache: [UInt64: CachedResidueLookup] = [:]
  private var element2Cache: [UInt16: Int] = [:]
  private let asciiChars: [Character] = (0..<128).map { Character(UnicodeScalar($0)!) }
  
  public var progress: Progress
  let totalProgressCount: Int
  var currentProgressCount: Double = 0.0
  let percentageFinishedStep: Double
  
  private static func isWaterResidue(_ residueName: String) -> Bool
  {
    switch residueName
    {
    case "HOH", "DOD", "WAT", "H2O": return true
    default: return false
    }
  }
  
  private static func isSolventAgentResidue(_ residueName: String) -> Bool
  {
    let agents: Set<String> = [
      "SO4", "PO4", "GOL", "EDO", "MPD", "PEG", "PG4", "ACT", "ACY", "DMS",
      "TRS", "MES", "EPE", "IMD", "FMT", "NA", "K", "MG", "CA", "ZN",
      "MN", "FE", "NI", "CU", "CD", "CL", "BR", "IOD", "F", "CO"
    ]
    return agents.contains(residueName)
  }
  
  /// A cell of 1 Å on a side with right angles is the PDB placeholder when there is no crystal.
  private static func isPlaceholderCell(a: Double, b: Double, c: Double, alpha: Double, beta: Double, gamma: Double) -> Bool
  {
    let isOne: (Double) -> Bool = { abs($0 - 1.0) < 1.0e-3 }
    let isRight: (Double) -> Bool = { abs($0 - 90.0) < 1.0e-3 }
    return isOne(a) && isOne(b) && isOne(c) && isRight(alpha) && isRight(beta) && isRight(gamma)
  }
  
  private func noteResidueAtom(_ atom: SKAsymmetricAtom)
  {
    let residueName: String = atom.residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    guard !residueName.isEmpty else {return}
    
    let key = ResidueKey(chain: atom.chainIdentifier, sequence: atom.residueSequenceNumber)
    var residue: ResidueRecord = residues[key] ?? ResidueRecord()
    residue.name = residueName
    residue.water = Self.isWaterResidue(residueName)
    residue.nucleotide = SKNucleotide.isNucleotideResidueName(residueName)
    
    let atomName: String = atom.displayName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if atomName == "N"
    {
      residue.hasNitrogen = true
      residue.nitrogen = atom.position
    }
    else if atomName == "CA"
    {
      residue.hasAlphaCarbon = true
    }
    else if atomName == "C"
    {
      residue.hasCarbonyl = true
      residue.carbonyl = atom.position
    }
    residues[key] = residue
  }
  
  private func parseSeqres(_ line: String)
  {
    guard line.count >= 19 else {return}
    let chainField = pdbField(line, 11, 1)
    guard let chainIdentifier = chainField.first else {return}
    var start = 19
    while start + 3 <= line.count
    {
      let residueName = pdbField(line, start, 3).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
      start += 4
      guard !residueName.isEmpty, !Self.isWaterResidue(residueName) else {continue}
      if SKElement.knownAminoAcidResidueCodes.contains(residueName) || SKNucleotide.isNucleotideResidueName(residueName)
      {
        polymerChains.insert(chainIdentifier)
        return
      }
    }
  }
  
  private func parseModres(_ line: String)
  {
    guard line.count >= 15 else {return}
    let residueName = pdbField(line, 12, 3).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if !residueName.isEmpty
    {
      modifiedResidues.insert(residueName)
    }
  }
  
  private func kindOfCurrentPart() -> SKStructure.Kind
  {
    var peptideResidues = 0
    var nucleicResidues = 0
    var waterResidues = 0
    var otherResidues = 0
    
    let sortedResidues = residues.sorted
    {
      if $0.key.chain != $1.key.chain {return $0.key.chain < $1.key.chain}
      return $0.key.sequence < $1.key.sequence
    }
    
    for (key, residue) in sortedResidues
    {
      let declaredPolymer = polymerChains.contains(key.chain) &&
        (modifiedResidues.contains(residue.name) ||
         SKElement.knownAminoAcidResidueCodes.contains(residue.name) ||
         SKNucleotide.isNucleotideResidueName(residue.name))
      
      if residue.water
      {
        waterResidues += 1
      }
      else if residue.nucleotide || (declaredPolymer && SKNucleotide.isNucleotideResidueName(residue.name))
      {
        nucleicResidues += 1
      }
      else if (residue.hasNitrogen && residue.hasAlphaCarbon && residue.hasCarbonyl) ||
              (declaredPolymer && !Self.isWaterResidue(residue.name) && !SKNucleotide.isNucleotideResidueName(residue.name))
      {
        peptideResidues += 1
      }
      else
      {
        otherResidues += 1
      }
    }
    
    var peptideBonds = 0
    var previous: ResidueRecord?
    var previousChain: Character?
    for (key, residue) in sortedResidues
    {
      if let previous, let previousChain, key.chain == previousChain,
         previous.hasCarbonyl, residue.hasNitrogen
      {
        if simd_length(previous.carbonyl - residue.nitrogen) < 2.0
        {
          peptideBonds += 1
        }
      }
      previous = residue
      previousChain = key.chain
    }
    
    let isProtein = peptideResidues >= 2 && peptideBonds >= 1 && peptideResidues > otherResidues
    if isProtein
    {
      proteinDetected = true
      return (periodic && !asProtein) ? .proteinCrystal : .protein
    }
    
    let isDNA = nucleicResidues >= 2 && nucleicResidues > otherResidues && nucleicResidues >= peptideResidues
    if isDNA
    {
      dnaDetected = true
      return (periodic && !asProtein && !asMolecule) ? .dnaCrystal : .dna
    }
    
    // Fallback: atom-fraction heuristics for sparse residue metadata
    if numberOfAtoms > 0
    {
      if Double(numberOfAminoAcidAtoms) / Double(numberOfAtoms) > 0.5
      {
        proteinDetected = true
        return (periodic && !asProtein) ? .proteinCrystal : .protein
      }
      if Double(numberOfNucleicAcidAtoms) / Double(numberOfAtoms) > 0.5
      {
        dnaDetected = true
        return (periodic && !asProtein && !asMolecule) ? .dnaCrystal : .dna
      }
    }
    
    var onlySolvent = waterResidues > 0 && peptideResidues == 0 && nucleicResidues == 0
    if onlySolvent
    {
      for (_, residue) in residues
      {
        if !residue.water && !Self.isSolventAgentResidue(residue.name)
        {
          onlySolvent = false
          break
        }
      }
    }
    
    if proteinDetected && onlySolvent
    {
      return (periodic && !asProtein) ? .proteinCrystalSolvent : .molecule
    }
    if dnaDetected && onlySolvent
    {
      return (periodic && !asProtein && !asMolecule) ? .dnaCrystal : .dna
    }
    
    return (periodic && !asMolecule) ? .molecularCrystal : .molecule
  }
  
  private func addFrameToStructure()
  {
    guard !atoms.isEmpty else {return}
    while (currentMovie >= scene.count)
    {
      scene.append([SKStructure]())
    }
    
    while (currentFrame >= scene[currentMovie].count)
    {
      let structure: SKStructure = SKStructure()
      scene[currentMovie].append(structure)
    }
    
    let kind = kindOfCurrentPart()
    scene[currentMovie][currentFrame].kind = kind
    
    switch kind
    {
    case .proteinCrystal, .proteinCrystalSolvent, .dnaCrystal:
      scene[currentMovie][currentFrame].drawUnitCell = !onlyAsymmetricUnitMolecule
      scene[currentMovie][currentFrame].spaceGroupHallNumber = onlyAsymmetricUnitMolecule ? 1 : self.spaceGroup.spaceGroupSetting.number
    case .molecularCrystal:
      scene[currentMovie][currentFrame].drawUnitCell = true
      scene[currentMovie][currentFrame].spaceGroupHallNumber = self.spaceGroup.spaceGroupSetting.number
    default:
      scene[currentMovie][currentFrame].drawUnitCell = false
      scene[currentMovie][currentFrame].spaceGroupHallNumber = 1
    }
    
    scene[currentMovie][currentFrame].cell = cell
    scene[currentMovie][currentFrame].displayName = self.displayName
    scene[currentMovie][currentFrame].atoms = atoms
    scene[currentMovie][currentFrame].unknownAtoms = unknownAtoms
    // A periodic non-protein, non-DNA PDB (with CRYST1) can be a zeolite, MOF, ZIF, perovskite, etc.,
    // not only a molecular crystal — infer its chemical material type as a periodic crystal.
    scene[currentMovie][currentFrame].applyInferredMaterialType(extraNames: titleHints, kind: kind == .molecularCrystal ? .crystal : nil)
    
    atoms = []
    numberOfAminoAcidAtoms = 0
    numberOfNucleicAcidAtoms = 0
    numberOfSolventAtoms = 0
    numberOfAtoms = 0
    residues.removeAll(keepingCapacity: true)
  }
  
  public init(displayName: String, data: Data, onlyAsymmetricUnitMolecule: Bool, asMolecule: Bool, asProtein: Bool, preview: Bool = false, separatePolymerChains: Bool = false) throws
  {
    self.displayName = displayName
    self.onlyAsymmetricUnitMolecule = onlyAsymmetricUnitMolecule
    self.asMolecule = asMolecule
    self.asProtein = asProtein
    self.preview = preview
    self.separatePolymerChains = separatePolymerChains
    
    // Validate decodability on a small prefix (or full data if small) without allocating 800k Strings.
    let probeLength: Int = min(data.count, 65536)
    let probeData: Data = data.prefix(probeLength)
    if String(data: probeData, encoding: .utf8) == nil && String(data: probeData, encoding: .ascii) == nil
    {
      throw SKParserError.failedDecoding
    }
    self.rawData = data
    
    progress = Progress()
    progress.totalUnitCount = 10
    
    totalProgressCount = max(data.count, 1)
    percentageFinishedStep = 10.0 / Double(totalProgressCount)
    
    atoms.reserveCapacity(min(max(data.count / 80, 256), 200_000))
    internedStrings4.reserveCapacity(128)
    internedTrimmed4.reserveCapacity(128)
    residueLookupCache.reserveCapacity(512)
    element2Cache.reserveCapacity(128)
  }
  
  private func pdbField(_ line: String, _ location: Int, _ length: Int) -> String
  {
    guard line.count > location else { return "" }
    let start: String.Index = line.index(line.startIndex, offsetBy: location)
    let clampedLength: Int = min(length, line.count - location)
    let end: String.Index = line.index(start, offsetBy: clampedLength)
    return String(line[start..<end])
  }

  @inline(__always)
  private func asciiCharacter(_ byte: UInt8) -> Character
  {
    return byte < 128 ? asciiChars[Int(byte)] : Character(" ")
  }

  @inline(__always)
  private func isASCIIWhitespace(_ byte: UInt8) -> Bool
  {
    return byte == 32 || byte == 9 || byte == 13 || byte == 10
  }

  @inline(__always)
  private func pack4Bytes(_ ptr: UnsafePointer<UInt8>, start: Int, count: Int) -> UInt32
  {
    var key: UInt32 = 0
    for i in 0..<4
    {
      let b: UInt8 = (i < count) ? ptr[start + i] : 32
      key = (key << 8) | UInt32(b)
    }
    return key
  }

  @inline(__always)
  private func internedString(_ ptr: UnsafePointer<UInt8>, start: Int, count: Int) -> String
  {
    let key: UInt32 = pack4Bytes(ptr, start: start, count: count)
    if let cached: String = internedStrings4[key] { return cached }
    let s: String = String(decoding: UnsafeBufferPointer(start: ptr + start, count: count), as: UTF8.self)
    internedStrings4[key] = s
    return s
  }

  @inline(__always)
  private func internedTrimmedString(_ ptr: UnsafePointer<UInt8>, start: Int, count: Int) -> String
  {
    let key: UInt32 = pack4Bytes(ptr, start: start, count: count)
    if let cached: String = internedTrimmed4[key] { return cached }
    var lo: Int = start
    var hi: Int = start + count
    while lo < hi && isASCIIWhitespace(ptr[lo]) { lo += 1 }
    while hi > lo && isASCIIWhitespace(ptr[hi - 1]) { hi -= 1 }
    let s: String = (hi > lo) ? String(decoding: UnsafeBufferPointer(start: ptr + lo, count: hi - lo), as: UTF8.self) : ""
    internedTrimmed4[key] = s
    return s
  }

  @inline(__always)
  private func parseASCIIInt(_ ptr: UnsafePointer<UInt8>, start: Int, length: Int) -> Int?
  {
    var i: Int = start
    let end: Int = start + length
    while i < end && isASCIIWhitespace(ptr[i]) { i += 1 }
    guard i < end else { return nil }
    var sign: Int = 1
    if ptr[i] == 45 { sign = -1; i += 1 }
    else if ptr[i] == 43 { i += 1 }
    var value: Int = 0
    var hasDigit: Bool = false
    while i < end
    {
      let b: UInt8 = ptr[i]
      if b >= 48 && b <= 57
      {
        value = value &* 10 &+ Int(b - 48)
        hasDigit = true
        i += 1
      }
      else if isASCIIWhitespace(b)
      {
        break
      }
      else
      {
        return nil
      }
    }
    return hasDigit ? (sign * value) : nil
  }

  @inline(__always)
  private func parseASCIIDouble(_ ptr: UnsafePointer<UInt8>, start: Int, length: Int) -> Double?
  {
    var i: Int = start
    let end: Int = start + length
    while i < end && isASCIIWhitespace(ptr[i]) { i += 1 }
    guard i < end else { return nil }
    var sign: Double = 1.0
    if ptr[i] == 45 { sign = -1.0; i += 1 }
    else if ptr[i] == 43 { i += 1 }

    var intPart: UInt64 = 0
    var fracPart: UInt64 = 0
    var fracDiv: Double = 1.0
    var hasDigit: Bool = false
    var inFrac: Bool = false

    while i < end
    {
      let b: UInt8 = ptr[i]
      if b >= 48 && b <= 57
      {
        hasDigit = true
        let d: UInt64 = UInt64(b - 48)
        if !inFrac
        {
          if intPart < 1_000_000_000_000_000
          {
            intPart = intPart &* 10 &+ d
          }
          else
          {
            // Fallback for unusually long numbers
            return Double(String(decoding: UnsafeBufferPointer(start: ptr + start, count: length), as: UTF8.self).trimmingCharacters(in: .whitespaces))
          }
        }
        else if fracDiv < 1.0e15
        {
          fracPart = fracPart &* 10 &+ d
          fracDiv *= 10.0
        }
        i += 1
      }
      else if b == 46 && !inFrac // '.'
      {
        inFrac = true
        i += 1
      }
      else if b == 101 || b == 69 // 'e' or 'E' scientific notation
      {
        return Double(String(decoding: UnsafeBufferPointer(start: ptr + start, count: length), as: UTF8.self).trimmingCharacters(in: .whitespaces))
      }
      else if isASCIIWhitespace(b)
      {
        break
      }
      else
      {
        return nil
      }
    }
    guard hasDigit else { return nil }
    return sign * (Double(intPart) + Double(fracPart) / fracDiv)
  }

  @inline(__always)
  private func cachedElementFrom2Bytes(_ ptr: UnsafePointer<UInt8>, start: Int, count: Int) -> Int
  {
    let b0: UInt8 = count >= 1 ? ptr[start] : 32
    let b1: UInt8 = count >= 2 ? ptr[start + 1] : 32
    let key: UInt16 = (UInt16(b0) << 8) | UInt16(b1)
    if let cached: Int = element2Cache[key] { return cached }
    let s: String = internedTrimmedString(ptr, start: start, count: count)
    let atomicNumber: Int = SKElement.atomicNumber(forSymbol: s) ?? 0
    element2Cache[key] = atomicNumber
    return atomicNumber
  }

  private func updateParseProgress(_ byteOffset: Int)
  {
    let nextStep: Int = Int(Double(byteOffset) * percentageFinishedStep)
    let prevStep: Int = Int(currentProgressCount * percentageFinishedStep)
    currentProgressCount = Double(byteOffset)
    if nextStep > prevStep
    {
      progress.completedUnitCount = Int64(min(nextStep, 10))
    }
  }

  private func parseAndAppendAtomRecord(ptr: UnsafePointer<UInt8>, lineStart: Int, lineLength: Int, isHetatm: Bool, elementSet: [SKElement])
  {
    numberOfAtoms += 1
    if isHetatm { numberOfSolventAtoms += 1 }
    guard lineLength >= 11 else { return }

    let atom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "new", elementId: 0, uniqueForceFieldName: "C", position: SIMD3<Double>(0.0, 0.0, 0.0), charge: 0.0, color: NSColor.black, drawRadius: 1.0, bondDistanceCriteria: 1.0, occupancy: 1.0)
    atom.solvent = isHetatm

    if let serial: Int = parseASCIIInt(ptr, start: lineStart + 6, length: min(5, lineLength - 6))
    {
      atom.serialNumber = serial
    }
    guard lineLength >= 17 else { return }

    let nameStart: Int = lineStart + 12
    let nameLen: Int = min(4, lineLength - 12)
    let atomDisplayName: String = internedTrimmedString(ptr, start: nameStart, count: nameLen)
    atom.displayName = atomDisplayName
    if nameLen >= 3 { atom.remotenessIndicator = asciiCharacter(ptr[nameStart + 2]) }
    if nameLen >= 4 { atom.branchDesignator = asciiCharacter(ptr[nameStart + 3]) }

    if nameLen >= 2
    {
      let b0: UInt8 = ptr[nameStart]
      let b1: UInt8 = ptr[nameStart + 1]
      // Standard PDB 4-char hydrogen names place a digit in column 13 and 'H' in column 14 (e.g. "1HG1", "2HE1").
      if b0 >= 48 && b0 <= 57 && (b1 == 72 || b1 == 104)
      {
        atom.elementIdentifier = 1
        atom.uniqueForceFieldName = elementSet[1].chemicalSymbol
      }
      else
      {
        let atomicNumber: Int = cachedElementFrom2Bytes(ptr, start: nameStart, count: 2)
        if atomicNumber > 0
        {
          atom.elementIdentifier = atomicNumber
          atom.uniqueForceFieldName = elementSet[atomicNumber].chemicalSymbol
        }
        else
        {
          let atomName: String = internedString(ptr, start: nameStart, count: nameLen)
          let letters: CharacterSet = CharacterSet.letters
          let symbolFromName: String = String(atomName.unicodeScalars.filter { letters.contains($0) })
          if let z: Int = SKElement.atomicNumber(forSymbol: symbolFromName), z > 0
          {
            atom.elementIdentifier = z
            atom.uniqueForceFieldName = elementSet[z].chemicalSymbol
          }
          else if let firstLetter: Character = symbolFromName.first,
                  let z: Int = SKElement.atomicNumber(forSymbol: String(firstLetter)), z > 0
          {
            atom.elementIdentifier = z
            atom.uniqueForceFieldName = elementSet[z].chemicalSymbol
          }
        }
      }
    }

    guard lineLength >= 18 else { return }
    atom.alternateLocationIndicator = asciiCharacter(ptr[lineStart + 16])

    guard lineLength >= 21 else { return }
    let resStart: Int = lineStart + 17
    let resLen: Int = min(3, lineLength - 17)
    let residueName: String = internedString(ptr, start: resStart, count: resLen)
    atom.residueName = residueName

    let resKey: UInt32 = pack4Bytes(ptr, start: resStart, count: resLen)
    let atomKey: UInt32 = pack4Bytes(ptr, start: nameStart, count: nameLen)
    let combinedKey: UInt64 = (UInt64(resKey) << 32) | UInt64(atomKey)
    let lookup: CachedResidueLookup
    if let cached: CachedResidueLookup = residueLookupCache[combinedKey]
    {
      lookup = cached
    }
    else
    {
      if let residueData: SKResidueAtomDefinition = SKElement.residueDefinitions[residueName.uppercased() + "+" + atomDisplayName.uppercased()]
      {
        let z: Int = SKElement.atomicNumber(forSymbol: residueData.element) ?? 0
        let sym: String = (z > 0 && z < elementSet.count) ? elementSet[z].chemicalSymbol : ""
        lookup = CachedResidueLookup(isAminoAcid: true,
                                     isBackbone: SKElement.isBackboneAtomType(residueData.type),
                                     isNucleotide: false,
                                     elementIdentifier: z,
                                     elementSymbol: sym)
      }
      else
      {
        lookup = CachedResidueLookup(isAminoAcid: false,
                                     isBackbone: false,
                                     isNucleotide: SKNucleotide.isNucleotideResidueName(residueName),
                                     elementIdentifier: 0,
                                     elementSymbol: "")
      }
      residueLookupCache[combinedKey] = lookup
    }

    if lookup.isAminoAcid
    {
      numberOfAminoAcidAtoms += 1
      atom.backBoneAtom = lookup.isBackbone
      if lookup.elementIdentifier > 0
      {
        atom.elementIdentifier = lookup.elementIdentifier
        atom.uniqueForceFieldName = lookup.elementSymbol
      }
    }
    else if lookup.isNucleotide
    {
      numberOfNucleicAcidAtoms += 1
    }

    guard lineLength >= 23 else { return }
    atom.chainIdentifier = asciiCharacter(ptr[lineStart + 21])

    guard lineLength >= 27 else { return }
    if let residueSequenceNumber: Int = parseASCIIInt(ptr, start: lineStart + 22, length: min(4, lineLength - 22))
    {
      atom.residueSequenceNumber = residueSequenceNumber
    }

    guard lineLength >= 28 else { return }
    atom.codeForInsertionOfResidues = asciiCharacter(ptr[lineStart + 26])

    guard lineLength >= 54 else { return }
    if let x: Double = parseASCIIDouble(ptr, start: lineStart + 30, length: 8),
       let y: Double = parseASCIIDouble(ptr, start: lineStart + 38, length: 8),
       let z: Double = parseASCIIDouble(ptr, start: lineStart + 46, length: 8)
    {
      atom.fractional = false
      atom.position = SIMD3<Double>(x: x, y: y, z: z)
    }

    if lineLength >= 60,
       let occupancy: Double = parseASCIIDouble(ptr, start: lineStart + 54, length: 6)
    {
      atom.occupancy = occupancy
    }

    if lineLength >= 66,
       let temperatureFactor: Double = parseASCIIDouble(ptr, start: lineStart + 60, length: 6)
    {
      atom.temperaturefactor = temperatureFactor
    }

    if lineLength >= 77
    {
      let elemLen: Int = min(2, lineLength - 76)
      let z: Int = cachedElementFrom2Bytes(ptr, start: lineStart + 76, count: elemLen)
      if z > 0
      {
        atom.elementIdentifier = z
        atom.uniqueForceFieldName = elementSet[z].chemicalSymbol
      }
    }

    if lineLength >= 79
    {
      let chgLen: Int = min(2, lineLength - 78)
      let b0: UInt8 = ptr[lineStart + 78]
      let b1: UInt8 = chgLen >= 2 ? ptr[lineStart + 79] : 32
      if !(isASCIIWhitespace(b0) && isASCIIWhitespace(b1))
      {
        let chargeToken: String = internedTrimmedString(ptr, start: lineStart + 78, count: chgLen)
        if let chargeValue: Double = Double(chargeToken)
        {
          atom.charge = chargeValue
        }
        else if chargeToken.hasSuffix("+")
        {
          atom.charge = Double(chargeToken.dropLast()) ?? 1.0
        }
        else if chargeToken.hasSuffix("-")
        {
          atom.charge = -(Double(chargeToken.dropLast()) ?? 1.0)
        }
      }
    }

    if atom.elementIdentifier == 0
    {
      unknownAtoms.insert(atom.displayName)
    }

    noteResidueAtom(atom)
    atoms.append(atom)
  }

  public override func startParsing() throws
  {
    let elementSet: [SKElement] = PredefinedElements.sharedInstance.elementSet
    let byteCount: Int = rawData.count
    guard byteCount > 0 else { return }

    rawData.withUnsafeBytes
    { rawBuffer in
      guard let basePtr: UnsafePointer<UInt8> = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }

      var offset: Int = 0
      var lineCounter: Int = 0

      while offset < byteCount
      {
        let lineStart: Int = offset
        while offset < byteCount && basePtr[offset] != 10 && basePtr[offset] != 13
        {
          offset += 1
        }
        let lineLength: Int = offset - lineStart
        if offset < byteCount && basePtr[offset] == 13 { offset += 1 }
        if offset < byteCount && basePtr[offset] == 10 { offset += 1 }

        lineCounter += 1
        if (lineCounter & 4095) == 0
        {
          updateParseProgress(offset)
        }

        guard lineLength >= 3 else { continue }
        let b0: UInt8 = basePtr[lineStart]
        let b1: UInt8 = basePtr[lineStart + 1]
        let b2: UInt8 = basePtr[lineStart + 2]

        // Hot path 1: "ATOM  "
        if lineLength >= 6 && b0 == 65 && b1 == 84 && b2 == 79 && basePtr[lineStart + 3] == 77 && basePtr[lineStart + 4] == 32 && basePtr[lineStart + 5] == 32
        {
          parseAndAppendAtomRecord(ptr: basePtr, lineStart: lineStart, lineLength: lineLength, isHetatm: false, elementSet: elementSet)
          continue
        }
        // Hot path 2: "HETATM"
        if lineLength >= 6 && b0 == 72 && b1 == 69 && b2 == 84 && basePtr[lineStart + 3] == 65 && basePtr[lineStart + 4] == 84 && basePtr[lineStart + 5] == 77
        {
          parseAndAppendAtomRecord(ptr: basePtr, lineStart: lineStart, lineLength: lineLength, isHetatm: true, elementSet: elementSet)
          continue
        }
        // Hot path 3: "TER"
        if b0 == 84 && b1 == 69 && b2 == 82
        {
          if separatePolymerChains, atoms.count > 0
          {
            addFrameToStructure()
            currentMovie += 1
            if preview
            {
              return
            }
          }
          continue
        }
        guard lineLength >= 6 else { continue }
        let b3: UInt8 = basePtr[lineStart + 3]
        let b4: UInt8 = basePtr[lineStart + 4]
        let b5: UInt8 = basePtr[lineStart + 5]

        // Hot path 4: "MODEL "
        if b0 == 77 && b1 == 79 && b2 == 68 && b3 == 69 && b4 == 76 && b5 == 32
        {
          if !atoms.isEmpty
          {
            addFrameToStructure()
            currentFrame += 1
          }
          currentMovie = 0
          currentFrame = (currentMovie < scene.count) ? scene[currentMovie].count : 0
          continue
        }
        // Hot path 5: "ENDMDL"
        if b0 == 69 && b1 == 78 && b2 == 68 && b3 == 77 && b4 == 68 && b5 == 76
        {
          if !atoms.isEmpty
          {
            addFrameToStructure()
            currentFrame += 1
          }
          continue
        }
        // Skip very common ignored records without creating Strings ("REMARK", "CONECT", "ANISOU", "MASTER", "END   ")
        if (b0 == 82 && b1 == 69 && b2 == 77 && b3 == 65 && b4 == 82 && b5 == 75) ||
           (b0 == 67 && b1 == 79 && b2 == 78 && b3 == 69 && b4 == 67 && b5 == 84) ||
           (b0 == 65 && b1 == 78 && b2 == 73 && b3 == 83 && b4 == 79 && b5 == 85) ||
           (b0 == 77 && b1 == 65 && b2 == 83 && b3 == 84 && b4 == 69 && b5 == 82)
        {
          continue
        }

        // Rare header / cell / metadata records: decode just this line to String.
        let line: String = String(decoding: UnsafeBufferPointer(start: basePtr + lineStart, count: lineLength), as: UTF8.self)
        let scannedLine: NSString = line as NSString
        let keyword: String = scannedLine.substring(with: NSRange(location: 0, length: 6))
        let length: Int = scannedLine.length

        switch(keyword)
        {
      case "HEADER", "TITLE ", "COMPND":
        let text: String = scannedLine.substring(from: 6).trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty
        {
          titleHints.append(text)
        }
      case "AUTHOR":
        break
      case "REVDAT":
        break
      case "JRNL  ":
        break
      case "REMARK":
        break
      case "EXPDTA":
        let experiment = scannedLine.substring(from: 6).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if experiment.contains("NMR") || experiment.contains("ELECTRON MICROSCOPY") ||
           experiment.contains("SOLUTION SCATTERING") || experiment.contains("THEORETICAL MODEL")
        {
          experimentIsNonPeriodic = true
          periodic = false
        }
      case "SEQRES":
        parseSeqres(line)
      case "MODRES":
        parseModres(line)
        case "SCALE1":
          guard (length > 20) else
          {
            break
          }
          let scaleAXString: String = scannedLine.substring(with: NSRange(location: 10, length: 10)).trimmingCharacters(in: .whitespaces)
          if let doubleValue = Double(scaleAXString)
          {
            scaleMatrix[0][0] = doubleValue
          }
        
          guard (length > 30) else
          {
            break
          }
          let scaleAYString: String = scannedLine.substring(with: NSRange(location: 20, length: 10)).trimmingCharacters(in: .whitespaces)
          if let doubleValue = Double(scaleAYString)
          {
            scaleMatrix[1][0] = doubleValue
          }
          guard (length > 40) else
          {
            break
          }
          let scaleAZString: String = scannedLine.substring(with: NSRange(location: 30, length: 10)).trimmingCharacters(in: .whitespaces)
          if let doubleValue = Double(scaleAZString)
          {
            scaleMatrix[2][0] = doubleValue
            scaleMatrixDefined[0] = true
          }
          guard (length >= 55) else
          {
            break
          }
          let scaleATString: String = scannedLine.substring(with: NSRange(location: 45, length: 10)).trimmingCharacters(in: .whitespaces)
          if let doubleValue = Double(scaleATString)
          {
            translation[0] = doubleValue
          }
          break
        case "SCALE2":
          guard (length > 20) else
          {
            break
          }
          let scaleAXString: String = scannedLine.substring(with: NSRange(location: 10, length: 10)).trimmingCharacters(in: .whitespaces)
          if let doubleValue = Double(scaleAXString)
          {
            scaleMatrix[0][1] = doubleValue
          }
          guard (length > 30) else
          {
            break
          }
          let scaleAYString: String = scannedLine.substring(with: NSRange(location: 20, length: 10)).trimmingCharacters(in: .whitespaces)
          if let doubleValue = Double(scaleAYString)
          {
            scaleMatrix[1][1] = doubleValue
          }
          guard (length > 40) else
          {
            break
          }
          let scaleAZString: String = scannedLine.substring(with: NSRange(location: 30, length: 10)).trimmingCharacters(in: .whitespaces)
          if let doubleValue = Double(scaleAZString)
          {
            scaleMatrix[2][1] = doubleValue
            scaleMatrixDefined[1] = true
          }
          guard (length >= 55) else
          {
            break
          }
          let scaleATString: String = scannedLine.substring(with: NSRange(location: 45, length: 10)).trimmingCharacters(in: .whitespaces)
          if let doubleValue = Double(scaleATString)
          {
            translation[1] = doubleValue
          }
        case "SCALE3":
          guard (length > 20) else
          {
            break
          }
          let scaleAXString: String = scannedLine.substring(with: NSRange(location: 10, length: 10)).trimmingCharacters(in: .whitespaces)
          if let doubleValue = Double(scaleAXString)
          {
            scaleMatrix[0][2] = doubleValue
          }
          guard (length > 30) else
          {
            break
          }
          let scaleAYString: String = scannedLine.substring(with: NSRange(location: 20, length: 10)).trimmingCharacters(in: .whitespaces)
          if let doubleValue = Double(scaleAYString)
          {
            scaleMatrix[1][2] = doubleValue
          }
          guard (length > 40) else
          {
            break
          }
          let scaleAZString: String = scannedLine.substring(with: NSRange(location: 30, length: 10)).trimmingCharacters(in: .whitespaces)
          if let doubleValue = Double(scaleAZString)
          {
            scaleMatrix[2][2] = doubleValue
            scaleMatrixDefined[2] = true
          }
          guard (length >= 55) else
          {
            break
          }
          let scaleATString: String = scannedLine.substring(with: NSRange(location: 45, length: 10)).trimmingCharacters(in: .whitespaces)
          if let doubleValue = Double(scaleATString)
          {
            translation[2] = doubleValue
          }
        
        case "CRYST1":
          let length = scannedLine.length
        
          guard (length >= 16) else
          {
            let cellAString: String = scannedLine.substring(from: 6).trimmingCharacters(in: .whitespaces)
            if let doubleValue: Double = Double(cellAString)
            {
              a = doubleValue
            }
            break
          }
          let cellAString: String = scannedLine.substring(with: NSRange(location: 6, length: 9)).trimmingCharacters(in: .whitespaces)
          if let doubleValue: Double = Double(cellAString)
          {
            a = doubleValue
          }
          guard (length >= 25) else
          {
            let cellBString: String = scannedLine.substring(from: 15).trimmingCharacters(in: .whitespaces)
            if let doubleValue: Double = Double(cellBString)
            {
              b = doubleValue
            }
            break
          }
          let cellBString: String = scannedLine.substring(with: NSRange(location: 15, length: 9)).trimmingCharacters(in: .whitespaces)
          if let doubleValue: Double = Double(cellBString)
          {
            b = doubleValue
          }
          guard (length >= 34) else
          {
            let cellCString: String = scannedLine.substring(from: 24).trimmingCharacters(in: .whitespaces)
            if let doubleValue: Double = Double(cellCString)
            {
              c = doubleValue
            }
            let cellIsReal = a > 0.0 && b > 0.0 && c > 0.0 &&
              !Self.isPlaceholderCell(a: a, b: b, c: c, alpha: alpha, beta: beta, gamma: gamma)
            periodic = cellIsReal && !experimentIsNonPeriodic
            break
          }
          let cellCString: String = scannedLine.substring(with: NSRange(location: 24, length: 9)).trimmingCharacters(in: .whitespaces)
          if let doubleValue: Double = Double(cellCString)
          {
            c = doubleValue
          }
        
          guard (length >= 41) else
          {
            let cellAlphaString: String = scannedLine.substring(from: 33).trimmingCharacters(in: .whitespaces)
            if let doubleValue: Double = Double(cellAlphaString)
            {
              alpha = doubleValue
            }
            let cellIsReal = a > 0.0 && b > 0.0 && c > 0.0 &&
              !Self.isPlaceholderCell(a: a, b: b, c: c, alpha: alpha, beta: beta, gamma: gamma)
            periodic = cellIsReal && !experimentIsNonPeriodic
            break
          }
          let cellAlphaString: String = scannedLine.substring(with: NSRange(location: 33, length: 7)).trimmingCharacters(in: .whitespaces)
          if let doubleValue: Double = Double(cellAlphaString)
          {
            alpha = doubleValue
          }
          guard (length >= 48) else
          {
            let cellBetaString: String = scannedLine.substring(from: 40).trimmingCharacters(in: .whitespaces)
            if let doubleValue: Double = Double(cellBetaString)
            {
              beta = doubleValue
            }
            let cellIsReal = a > 0.0 && b > 0.0 && c > 0.0 &&
              !Self.isPlaceholderCell(a: a, b: b, c: c, alpha: alpha, beta: beta, gamma: gamma)
            periodic = cellIsReal && !experimentIsNonPeriodic
            break
          }
          let cellBetaString: String = scannedLine.substring(with: NSRange(location: 40, length: 7)).trimmingCharacters(in: .whitespaces)
          if let doubleValue: Double = Double(cellBetaString)
          {
            beta = doubleValue
          }
          guard (length >= 55) else
          {
            let cellGammaString: String = scannedLine.substring(from: 47).trimmingCharacters(in: .whitespaces)
            if let doubleValue: Double = Double(cellGammaString)
            {
              gamma = doubleValue
              self.cell = SKCell(a: a, b: b, c: c, alpha: alpha*Double.pi/180.0, beta: beta*Double.pi/180.0, gamma: gamma*Double.pi/180.0)
            }
            let cellIsReal = a > 0.0 && b > 0.0 && c > 0.0 &&
              !Self.isPlaceholderCell(a: a, b: b, c: c, alpha: alpha, beta: beta, gamma: gamma)
            periodic = cellIsReal && !experimentIsNonPeriodic
            break
          }
          let cellGammaString: String = scannedLine.substring(with: NSRange(location: 47, length: 7)).trimmingCharacters(in: .whitespaces)
          if let doubleValue: Double = Double(cellGammaString)
          {
            gamma = doubleValue
        
            self.cell = SKCell(a: a, b: b, c: c, alpha: alpha*Double.pi/180.0, beta: beta*Double.pi/180.0, gamma: gamma*Double.pi/180.0)
          }
          let cellIsReal = a > 0.0 && b > 0.0 && c > 0.0 &&
            !Self.isPlaceholderCell(a: a, b: b, c: c, alpha: alpha, beta: beta, gamma: gamma)
          periodic = cellIsReal && !experimentIsNonPeriodic
        
          guard (length >= 67) else
          {
            let spaceGroupString: String = scannedLine.substring(from: 55).trimmingCharacters(in: NSCharacterSet.whitespaces).lowercased().capitalizeFirst
            if (self.spaceGroup.number == 1)
            {
              if let spaceGroup = SKSpacegroup(H_M: spaceGroupString)
              {
                self.spaceGroup = spaceGroup
              }
            }
            break
          }
          let spaceGroupString: String = (scannedLine.substring(with: NSRange(location: 55, length: 11)).trimmingCharacters(in:   NSCharacterSet.whitespaces).lowercased().capitalizeFirst)
        
          if let spaceGroup = SKSpacegroup(H_M: spaceGroupString)
          {
            self.spaceGroup = spaceGroup
          }
          guard (length >= 70) else
          {
            break
          }
          let zValueString: String = scannedLine.substring(with: NSRange(location: 66, length: 4)).trimmingCharacters(in: .whitespaces)
          if let zValue: Int = Int(zValueString)
          {
            self.cell.zValue = zValue
          }
        case "ORIGX1":
          break
        case "ORIGX2":
          break
        case "ORIGX3":
          break
        default:
          break
        }
      }
    }
    progress.completedUnitCount = 10
    
    if atoms.count > 0
    {
      addFrameToStructure()
    }
  }
  
}



