//
//  GeneratedSpaceGroupTests.swift
//  SymmetryKitTests
//
//  The generator approach of raspa3's tests/symmetrykit-tests/generated_spacegroups.cpp: structures are generated
//  from the settings table, expanded, and found again. raspa3 reads 10600 structures (twenty per Hall setting, the
//  hardest of a hundred candidates each) from CIF files written by a separate generator program; here one structure
//  per Hall setting is generated in the test itself, with a fixed seed: two orbits (three in the triclinic groups) of random general positions,
//  each of a different element, in a cell whose metric is a random one symmetrised over the rotations of the
//  setting (two generic orbits of different elements only share the group's own operations). The noisy structures
//  displace every atom by up to a tenth of a symmetry precision of 0.05 Angstrom and are identified at that
//  precision.
//

import XCTest
@testable import SymmetryKit
import MathKit
import simd

class GeneratedSpaceGroupTests: XCTestCase
{
  typealias Atom = (fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)

  struct Generator
  {
    var state: UInt64
    mutating func next() -> UInt64
    {
      state &+= 0x9E3779B97F4A7C15
      var z: UInt64 = state
      z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
      z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
      return z ^ (z >> 31)
    }
    mutating func uniform(_ low: Double = 0.0, _ high: Double = 1.0) -> Double
    {
      return low + (high - low) * Double(next() >> 11) / Double(UInt64(1) << 53)
    }
  }

  struct Structure
  {
    var hallNumber: Int
    var spaceGroupNumber: Int
    var pointGroupNumber: Int
    var latticePoints: Int
    var cell: double3x3
    var atoms: [Atom]
    var precision: Double
    var lengthTolerance: Double
    var volumeTolerance: Double
  }

  /// A structure whose symmetry is that of the setting, or nil when the random draw is not usable (an orbit that
  /// comes close to itself, or a lattice more symmetric than the crystal family)
  func candidate(hallNumber: Int, noisy: Bool, rng: inout Generator) -> Structure?
  {
    let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
    let operations: [SKSeitzIntegerMatrix] = setting.fullSeitzMatrices.operations
    let precision: Double = noisy ? 0.05 : 1.0e-5

    // a random metric symmetrised over the rotations of the setting: G' = sum R^T G R
    let random: double3x3 = double3x3([SIMD3<Double>(rng.uniform(8.0, 11.0), 0.0, 0.0),
                                       SIMD3<Double>(rng.uniform(-1.5, 1.5), rng.uniform(9.0, 12.0), 0.0),
                                       SIMD3<Double>(rng.uniform(-1.5, 1.5), rng.uniform(-1.5, 1.5), rng.uniform(10.0, 13.0))])
    let metric: double3x3 = random.transpose * random
    var symmetrised: double3x3 = double3x3(0.0)
    for operation in operations
    {
      let rotation: double3x3 = double3x3(rotationMatrix: operation.rotation)
      symmetrised += rotation.transpose * metric * rotation
    }
    symmetrised = (1.0 / Double(operations.count)) * symmetrised
    let cell: double3x3 = SKSymmetryCell(metricTensor: symmetrised).unitCell

    // the lattice has the symmetry of the crystal family and no more
    let holohedryOrder: Int
    switch(setting.pointGroup.holohedry)
    {
    case .triclinic: holohedryOrder = 2
    case .monoclinic: holohedryOrder = 4
    case .orthorhombic: holohedryOrder = 8
    case .tetragonal: holohedryOrder = 16
    case .trigonal: holohedryOrder = (setting.centring == .r || setting.qualifier == "R") ? 12 : 24
    case .hexagonal: holohedryOrder = 24
    case .cubic: holohedryOrder = 48
    case .none: return nil
    }
    guard let delaunay: double3x3 = SKSymmetryCell.computeDelaunayReducedCell(unitCell: cell * primitiveTransformation(setting.centring), symmetryPrecision: 1.0e-5),
          SKSymmetryCell.findLatticeSymmetry(unitCell: delaunay, symmetryPrecision: max(precision, 1.0e-4)).rotations.count == holohedryOrder else {return nil}

    var atoms: [Atom] = []
    // (three orbits for the triclinic groups: two points, their elements ignored as with partial occupancies, always
    // have a centre of inversion between them)
    for type in 0..<(setting.spaceGroupNumber <= 2 ? 3 : 2)
    {
      let site: SIMD3<Double> = SIMD3<Double>(rng.uniform(), rng.uniform(), rng.uniform())
      var images: [SIMD3<Double>] = []
      for operation in operations
      {
        let position: SIMD3<Double> = SKSymmetryCell.fractWrapped(operation * site)
        // a general position, with its images well apart
        for image in images
        {
          var dr: SIMD3<Double> = image - position
          dr -= rint(dr)
          if length(cell * dr) < 0.7 {return nil}
        }
        images.append(position)
      }
      atoms += images.map{($0, type, 1.0)}
    }

    if noisy
    {
      // The exact structure must not be close to a higher symmetry: two orbits of a polar group whose heights
      // differ by nearly a quarter of the axis, say, have a mirror plane within the tolerance. The exact structure is
      // therefore required to be its own group at four times the precision; what the test then checks is that the
      // displaced atoms are still identified, at the precision.
      for allowPartialOccupancies in [false, true]
      {
        guard let found = SKSpacegroup.SKFindSpaceGroupAtPrecision(unitCell: cell, atoms: atoms, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: 4.0 * precision),
              SKSpacegroup.spaceGroupData[found.hall].spaceGroupNumber == setting.spaceGroupNumber else {return nil}
      }
      let inverse: double3x3 = cell.inverse
      atoms = atoms.map{(SKSymmetryCell.fractWrapped($0.fractionalPosition + inverse * SIMD3<Double>(rng.uniform(-precision / 10.0, precision / 10.0), rng.uniform(-precision / 10.0, precision / 10.0), rng.uniform(-precision / 10.0, precision / 10.0))), $0.type, $0.occupancy)}
    }

    return Structure(hallNumber: hallNumber, spaceGroupNumber: setting.spaceGroupNumber, pointGroupNumber: setting.pointGroupNumber, latticePoints: setting.latticeTranslations.count, cell: cell, atoms: atoms, precision: precision, lengthTolerance: noisy ? 10.0 * precision : 1.0e-5, volumeTolerance: noisy ? 0.02 : 1.0e-6)
  }

  func primitiveTransformation(_ centring: SKSpacegroup.Centring) -> double3x3
  {
    switch(centring)
    {
    case .body: return SKTransformationMatrix.bodyCenteredToPrimitive
    case .face: return SKTransformationMatrix.faceCenteredToPrimitive
    case .a_face: return SKTransformationMatrix.ACenteredToPrimitive
    case .b_face: return SKTransformationMatrix.BCenteredToPrimitive
    case .c_face: return SKTransformationMatrix.CCenteredToPrimitive
    case .r: return SKTransformationMatrix.rhombohedralToPrimitive
    default: return double3x3(1.0)
    }
  }

  /// The generated structure of a setting: the first usable candidate of a sequence that depends on the setting only
  func structure(hallNumber: Int, noisy: Bool = false) -> Structure?
  {
    var rng: Generator = Generator(state: UInt64(hallNumber) &* 7919 &+ (noisy ? 104729 : 0))
    for _ in 0..<1000
    {
      if let structure: Structure = candidate(hallNumber: hallNumber, noisy: noisy, rng: &rng)
      {
        return structure
      }
    }
    XCTFail("no structure generated for Hall number \(hallNumber)")
    return nil
  }

  /// The atoms shifted by a random vector: the origin is not where the setting puts it
  func shifted(_ structure: Structure, _ rng: inout Generator) -> [Atom]
  {
    let shift: SIMD3<Double> = SIMD3<Double>(rng.uniform(-0.5, 0.5), rng.uniform(-0.5, 0.5), rng.uniform(-0.5, 0.5))
    return structure.atoms.map{($0.fractionalPosition + shift, $0.type, $0.occupancy)}
  }

  func standardHallNumbers(_ first: Int, _ last: Int) -> [Int]
  {
    return (first...last).compactMap{SKSpacegroup.HallNumberFromSpaceGroupNumber($0)}
  }

  func allHallNumbers(_ first: Int, _ last: Int) -> [Int]
  {
    return (1...530).filter{(first...last).contains(SKSpacegroup.spaceGroupData[$0].spaceGroupNumber)}
  }

  func histogram(_ atoms: [Atom]) -> [Int: Int]
  {
    var counts: [Int: Int] = [:]
    for atom in atoms
    {
      counts[atom.type, default: 0] += 1
    }
    return counts
  }

  // every structure is identified as its space group and point group, with and without partial occupancies allowed
  func checkGroups(_ hallNumbers: [Int], noisy: Bool = false)
  {
    var rng: Generator = Generator(state: 12345)
    for hallNumber in hallNumbers
    {
      guard let structure: Structure = structure(hallNumber: hallNumber, noisy: noisy) else {continue}
      let atoms: [Atom] = shifted(structure, &rng)
      for allowPartialOccupancies in [false, true]
      {
        let found = SKSpacegroup.SKFindSpaceGroup(unitCell: structure.cell, atoms: atoms, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: structure.precision)
        XCTAssertEqual(found.map{SKSpacegroup(HallNumber: $0.hall).spaceGroupSetting.spaceGroupNumber}, structure.spaceGroupNumber, "Hall \(hallNumber) partial \(allowPartialOccupancies)")
        let pointGroup: SKPointGroup? = SKPointGroup.findPointGroup(unitCell: structure.cell, atoms: atoms, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: structure.precision)
        XCTAssertEqual(pointGroup?.number, structure.pointGroupNumber, "Hall \(hallNumber) partial \(allowPartialOccupancies)")
      }
    }
  }

  // the smallest primitive cell has the volume of the conventional cell over the centring translations, its vectors
  // are translations of the structure, and the Delaunay reduction keeps the volume; the found conventional cell,
  // rotation and transformation reproduce the original cell, and the rotation is proper; the primitive cell holds
  // every type count over the number of centring translations and still has the symmetry of the group; the Niggli
  // search identifies the group and returns one asymmetric atom per orbit
  func checkCells(_ hallNumbers: [Int])
  {
    var rng: Generator = Generator(state: 23456)
    for hallNumber in hallNumbers
    {
      guard let structure: Structure = structure(hallNumber: hallNumber) else {continue}
      let atoms: [Atom] = shifted(structure, &rng)
      let primitiveVolume: Double = abs(structure.cell.determinant) / Double(structure.latticePoints)

      for allowPartialOccupancies in [false, true]
      {
        let message: String = "Hall \(hallNumber) partial \(allowPartialOccupancies)"
        let primitive: double3x3 = SKSymmetryCell.findSmallestPrimitiveCell(reducedAtoms: SKSpacegroup.reducedAtoms(of: atoms, allowPartialOccupancies: allowPartialOccupancies), atoms: atoms, unitCell: structure.cell, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: structure.precision)
        XCTAssertEqual(abs(primitive.determinant) / primitiveVolume, 1.0, accuracy: structure.volumeTolerance, message)
        for i in 0..<3
        {
          let translation: SIMD3<Double> = structure.cell.inverse * primitive[i]
          XCTAssertTrue(SKSymmetryCell.testTranslationalSymmetry(of: translation, on: atoms, and: structure.cell, allowPartialOccupancies: allowPartialOccupancies, with: structure.precision), message)
        }
        if let delaunay: double3x3 = SKSymmetryCell.computeDelaunayReducedCell(unitCell: primitive, symmetryPrecision: structure.precision)
        {
          XCTAssertEqual(delaunay.determinant / primitiveVolume, 1.0, accuracy: structure.volumeTolerance, message)  // right-handed
        }
        else
        {
          XCTFail(message)
        }

        if let found = SKSpacegroup.SKFindPrimitive(unitCell: structure.cell, atoms: atoms, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: structure.precision)
        {
          XCTAssertEqual(abs(found.cell.unitCell.determinant) / primitiveVolume, 1.0, accuracy: structure.volumeTolerance, message)
          XCTAssertEqual(found.primitiveAtoms.count * structure.latticePoints, atoms.count, message)
          let primitiveCounts: [Int: Int] = histogram(found.primitiveAtoms)
          for (type, count) in histogram(atoms)
          {
            XCTAssertEqual((primitiveCounts[type] ?? 0) * structure.latticePoints, count, message)
          }
          let again = SKSpacegroup.SKFindSpaceGroup(unitCell: found.cell.unitCell, atoms: found.primitiveAtoms, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: structure.precision)
          XCTAssertEqual(again.map{SKSpacegroup(HallNumber: $0.hall).spaceGroupSetting.spaceGroupNumber}, structure.spaceGroupNumber, message)
        }
        else
        {
          XCTFail(message)
        }

        if let niggli = SKSpacegroup.SKFindNiggli(unitCell: structure.cell, atoms: atoms, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: structure.precision)
        {
          let foundSetting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[niggli.HallNumber]
          XCTAssertEqual(foundSetting.spaceGroupNumber, structure.spaceGroupNumber, message)
          XCTAssertEqual(abs(niggli.cell.unitCell.determinant) / (primitiveVolume * Double(foundSetting.latticeTranslations.count)), 1.0, accuracy: structure.volumeTolerance, message)
          XCTAssertEqual(niggli.asymmetricAtoms.count, histogram(atoms).count, message)
        }
        else
        {
          XCTFail(message)
        }
      }

      if let found = SKSpacegroup.SKFindSpaceGroup(unitCell: structure.cell, atoms: atoms, allowPartialOccupancies: false, symmetryPrecision: structure.precision)
      {
        let reconstructed: double3x3 = found.rotationMatrix * found.cell.unitCell * found.transformationMatrix
        let orthogonality: double3x3 = found.rotationMatrix.transpose * found.rotationMatrix
        for i in 0..<3
        {
          for j in 0..<3
          {
            XCTAssertEqual(reconstructed[i][j], structure.cell[i][j], accuracy: structure.lengthTolerance, "Hall \(hallNumber)")
            XCTAssertEqual(orthogonality[i][j], i == j ? 1.0 : 0.0, accuracy: structure.volumeTolerance, "Hall \(hallNumber)")
          }
        }
        XCTAssertEqual(found.rotationMatrix.determinant, 1.0, accuracy: structure.volumeTolerance, "Hall \(hallNumber)")
        // the asymmetric atoms lie in the asymmetric unit of the setting found, one per orbit
        let foundSetting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[found.hall]
        XCTAssertEqual(found.asymmetricAtoms.count, histogram(atoms).count, "Hall \(hallNumber)")
        for atom in found.asymmetricAtoms
        {
          XCTAssertTrue(foundSetting.asymmetricUnit.contains(atom.fractionalPosition), "Hall \(hallNumber)")
        }
      }
      else
      {
        XCTFail("Hall \(hallNumber)")
      }
    }
  }

  // the structure in a skewed (possibly left-handed) basis and as a supercell: the group and the primitive volume do
  // not depend on the presentation
  func checkArbitraryBases(_ hallNumbers: [Int])
  {
    var rng: Generator = Generator(state: 78901)
    for hallNumber in hallNumbers
    {
      guard let structure: Structure = structure(hallNumber: hallNumber) else {continue}
      let atoms: [Atom] = shifted(structure, &rng)
      let primitiveVolume: Double = abs(structure.cell.determinant) / Double(structure.latticePoints)

      // a random integer basis change of determinant +1 or -1: a product of elementary shears and a possible swap
      var unimodular: double3x3 = double3x3(1.0)
      for _ in 0..<4
      {
        let from: Int = Int(rng.next() % 3), to: Int = Int(rng.next() % 3)
        let shear: Double = Double(Int(rng.next() % 5) - 2)
        if from == to {continue}
        var elementary: double3x3 = double3x3(1.0)
        elementary[to][from] = shear
        unimodular = unimodular * elementary
      }
      if rng.next() % 2 == 1  // a mirror: the left-handed cell has to work too
      {
        let first: SIMD3<Double> = unimodular[0]
        unimodular[0] = unimodular[1]
        unimodular[1] = first
      }
      let skewed: double3x3 = structure.cell * unimodular
      let inverseUnimodular: double3x3 = unimodular.inverse
      let skewedAtoms: [Atom] = atoms.map{(inverseUnimodular * $0.fractionalPosition, $0.type, $0.occupancy)}

      // supercell: one random axis doubled, the atoms repeated along it
      let axis: Int = Int(rng.next() % 3)
      var supercell: double3x3 = structure.cell
      supercell[axis] = 2.0 * supercell[axis]
      var supercellAtoms: [Atom] = []
      for atom in atoms
      {
        for i in 0..<2
        {
          var position: SIMD3<Double> = atom.fractionalPosition
          position[axis] = (position[axis] + Double(i)) / 2.0
          supercellAtoms.append((position, atom.type, atom.occupancy))
        }
      }

      for (name, cell, cellAtoms) in [("skewed", skewed, skewedAtoms), ("supercell", supercell, supercellAtoms)]
      {
        let message: String = "Hall \(hallNumber) \(name)"
        guard let found = SKSpacegroup.SKFindSpaceGroup(unitCell: cell, atoms: cellAtoms, allowPartialOccupancies: false, symmetryPrecision: structure.precision) else {XCTFail(message); continue}
        let foundSetting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[found.hall]
        XCTAssertEqual(foundSetting.spaceGroupNumber, structure.spaceGroupNumber, message)
        XCTAssertEqual(abs(found.cell.unitCell.determinant) / (primitiveVolume * Double(foundSetting.latticeTranslations.count)), 1.0, accuracy: structure.volumeTolerance, message)
        let reconstructed: double3x3 = found.rotationMatrix * found.cell.unitCell * found.transformationMatrix
        for i in 0..<3
        {
          for j in 0..<3
          {
            XCTAssertEqual(reconstructed[i][j], cell[i][j], accuracy: structure.lengthTolerance * abs(cell.determinant) / primitiveVolume, message)
          }
        }
        XCTAssertEqual(SKPointGroup.findPointGroup(unitCell: cell, atoms: cellAtoms, allowPartialOccupancies: false, symmetryPrecision: structure.precision)?.number, structure.pointGroupNumber, message)
      }
    }
  }

  // at a precision below the noise of a noisy structure some operations are found and others not; the search then
  // shrinks the precision until the operations it finds form a group, and returns that group (a subgroup of the true
  // one, at worst P 1) with the precision it was found at, rather than nothing
  func checkShrinkingFallback(_ hallNumbers: [Int])
  {
    func pointGroupOrder(_ hallNumber: Int) -> Int
    {
      let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[hallNumber]
      return setting.order / setting.latticeTranslations.count
    }
    var rng: Generator = Generator(state: 89012)
    for hallNumber in hallNumbers
    {
      guard let structure: Structure = structure(hallNumber: hallNumber, noisy: true) else {continue}
      let atoms: [Atom] = shifted(structure, &rng)
      for requested in [structure.precision / 2.5, structure.precision / 5.0]
      {
        let message: String = "Hall \(hallNumber) at \(requested)"
        guard let found = SKSpacegroup.SKFindSpaceGroupWithPrecision(unitCell: structure.cell, atoms: atoms, allowPartialOccupancies: false, symmetryPrecision: requested) else {XCTFail(message); continue}
        XCTAssertLessThanOrEqual(found.symmetryPrecision, requested * (1.0 + 1.0e-12), message)
        XCTAssertGreaterThanOrEqual(found.symmetryPrecision, requested * pow(0.95, 30.0), message)
        XCTAssertEqual(pointGroupOrder(hallNumber) % pointGroupOrder(found.found.hall), 0, message + " found Hall \(found.found.hall)")
        XCTAssertNotNil(SKPointGroup.findPointGroup(unitCell: structure.cell, atoms: atoms, allowPartialOccupancies: false, symmetryPrecision: requested), message)
      }
    }
  }

  // every Hall setting
  func testGroupsTriclinicAndMonoclinic() { checkGroups(allHallNumbers(1, 15)) }
  func testGroupsOrthorhombic() { checkGroups(allHallNumbers(16, 74)) }
  func testGroupsTetragonal() { checkGroups(allHallNumbers(75, 142)) }
  func testGroupsTrigonalAndHexagonal() { checkGroups(allHallNumbers(143, 194)) }
  func testGroupsCubic() { checkGroups(allHallNumbers(195, 230)) }

  // the standard setting of every space group
  func testCellsTriclinicAndMonoclinic() { checkCells(standardHallNumbers(1, 15)) }
  func testCellsOrthorhombic() { checkCells(standardHallNumbers(16, 74)) }
  func testCellsTetragonal() { checkCells(standardHallNumbers(75, 142)) }
  func testCellsTrigonalAndHexagonal() { checkCells(standardHallNumbers(143, 194)) }
  func testCellsCubic() { checkCells(standardHallNumbers(195, 230)) }

  func testArbitraryBasesLowSymmetry() { checkArbitraryBases(standardHallNumbers(1, 74)) }
  func testArbitraryBasesHighSymmetry() { checkArbitraryBases(standardHallNumbers(75, 230)) }

  // noisy coordinates, identified at a precision of 0.05 Angstrom
  // (a representative subset: every second space group)
  func testNoisyGroupsLowSymmetry() { checkGroups(standardHallNumbers(1, 74).enumerated().filter{$0.offset % 2 == 0}.map{$0.element}, noisy: true) }
  func testNoisyGroupsHighSymmetry() { checkGroups(standardHallNumbers(75, 230).enumerated().filter{$0.offset % 2 == 0}.map{$0.element}, noisy: true) }

  // a representative subset: every fifth space group
  func testShrinkingFallback() { checkShrinkingFallback(standardHallNumbers(1, 230).enumerated().filter{$0.offset % 5 == 0}.map{$0.element}) }
}
