//
//  SKCellTests.swift
//  SymmetryKitTests
//
//  Regression tests for SKCell, SKBoundingBox, SKElement and SKAsymmetricAtom, the equivalents of the tests in
//  raspa3 (tests/raspa3-tests/symmetry_structure_fixes.cpp and tests/symmetrykit-tests/space_group_database.cpp).
//

import XCTest
import simd
import AppKit
import MathKit
@testable import SymmetryKit

final class SKCellTests: XCTestCase
{
  let degree: Double = Double.pi / 180.0

  // the cell of the lattice parameters in the canonical frame (a along x, b in the xy-plane)
  private func canonical(_ a: Double, _ b: Double, _ c: Double, _ alpha: Double, _ beta: Double, _ gamma: Double) -> double3x3
  {
    return SKCell(a: a, b: b, c: c, alpha: alpha, beta: beta, gamma: gamma).unitCell
  }

  func testSetBoxDividesTheBoxOverTheReplicas()
  {
    var cell: SKCell = SKCell(a: 10.0, b: 10.0, c: 10.0, alpha: 0.5 * Double.pi, beta: 0.5 * Double.pi, gamma: 0.5 * Double.pi)
    cell.maximumReplica = SIMD3<Int32>(1, 0, 0)  // two replicas along a
    cell.box = double3x3([SIMD3<Double>(30.0, 0.0, 0.0), SIMD3<Double>(0.0, 12.0, 0.0), SIMD3<Double>(0.0, 0.0, 14.0)])
    XCTAssertEqual(cell.unitCell[0][0], 15.0, accuracy: 1e-12)
    XCTAssertEqual(cell.unitCell[1][1], 12.0, accuracy: 1e-12)
    XCTAssertEqual(cell.inverseUnitCell[0][0], 1.0 / 15.0, accuracy: 1e-12)
    XCTAssertEqual(cell.box[0][0], 30.0, accuracy: 1e-12)
    XCTAssertEqual(cell.fullCell[2][2], 14.0, accuracy: 1e-12)
    XCTAssertEqual(cell.inverseFullCell[0][0], 1.0 / 30.0, accuracy: 1e-12)
  }

  func testAngleSettersKeepTheInverseUnitCell()
  {
    var cell: SKCell = SKCell(a: 10.0, b: 11.0, c: 12.0, alpha: 0.5 * Double.pi, beta: 0.5 * Double.pi, gamma: 0.5 * Double.pi)
    cell.alpha = 80.0 * degree
    let product: double3x3 = cell.unitCell * cell.inverseUnitCell
    XCTAssertEqual(product[0][0], 1.0, accuracy: 1e-12)
    XCTAssertEqual(product[1][2], 0.0, accuracy: 1e-12)
    XCTAssertEqual(product[2][2], 1.0, accuracy: 1e-12)
  }

  func testRightAnglesGiveExactZeros()
  {
    let cell: SKCell = SKCell(a: 10.0, b: 11.0, c: 12.0, alpha: 90.0 * degree, beta: 90.0 * degree, gamma: 90.0 * degree)
    XCTAssertEqual(cell.unitCell[1][0], 0.0)
    XCTAssertEqual(cell.unitCell[2][0], 0.0)
    XCTAssertEqual(cell.unitCell[2][1], 0.0)
    XCTAssertEqual(cell.unitCell[1][1], 11.0)
    XCTAssertEqual(cell.unitCell[2][2], 12.0)
  }

  func testLeftHandedCellsHavePositiveVolumeWidthsAndReplicas()
  {
    // the same box with c reversed: a negative determinant, but the volume, the distances between opposite faces
    // and the number of replicas needed for a cutoff are those of the right-handed box (they came out negative)
    let right: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(2.0, 12.0, 0.0), SIMD3<Double>(1.0, 3.0, 14.0)])
    let left: double3x3 = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(2.0, 12.0, 0.0), SIMD3<Double>(-1.0, -3.0, -14.0)])
    XCTAssertLessThan(left.determinant, 0.0)
    let rightCell: SKCell = SKCell(unitCell: right)
    let leftCell: SKCell = SKCell(unitCell: left)

    XCTAssertEqual(rightCell.volume, 10.0 * 12.0 * 14.0, accuracy: 1e-9)
    XCTAssertEqual(leftCell.volume, rightCell.volume, accuracy: 1e-9)
    XCTAssertEqual(leftCell.properties.volume, rightCell.volume, accuracy: 1e-9)

    let rightWidths: SIMD3<Double> = rightCell.perpendicularWidths
    let leftWidths: SIMD3<Double> = leftCell.perpendicularWidths
    XCTAssertGreaterThan(rightWidths.x, 0.0)
    XCTAssertEqual(leftWidths.x, rightWidths.x, accuracy: 1e-9)
    XCTAssertEqual(leftWidths.y, rightWidths.y, accuracy: 1e-9)
    XCTAssertEqual(leftWidths.z, rightWidths.z, accuracy: 1e-9)
    XCTAssertEqual(leftCell.properties.perpendicularWidths.z, rightWidths.z, accuracy: 1e-9)

    let rightReplicas: SIMD3<Int32> = rightCell.numberOfReplicas(forCutoff: 12.0)
    let leftReplicas: SIMD3<Int32> = leftCell.numberOfReplicas(forCutoff: 12.0)
    XCTAssertEqual(rightReplicas.x, 3)  // the width along a is 10, twice the cutoff is 24
    XCTAssertEqual(leftReplicas, rightReplicas)
  }

  func testNumberOfReplicasOfACellJustNarrowerThanTwiceTheCutoff()
  {
    // a width added to in the denominator gave one replica too few
    let cell: SKCell = SKCell(unitCell: double3x3([SIMD3<Double>(24.0 - 5.0e-7, 0.0, 0.0), SIMD3<Double>(0.0, 24.0, 0.0), SIMD3<Double>(0.0, 0.0, 30.0)]))
    XCTAssertEqual(cell.numberOfReplicas(forCutoff: 12.0), SIMD3<Int32>(2, 1, 1))
  }

  func testCellAnglesOfCollinearAxesAreNotNaN()
  {
    // parallel and antiparallel axes from their vectors: the cosine rounds to within an ulp of +-1 either way
    let overOne: Double = 1.0.nextUp
    let b: SIMD3<Double> = SIMD3<Double>(0.1 * 3.0, 0.2 * 3.0, 0.3 * 3.0)
    let c: SIMD3<Double> = SIMD3<Double>(0.1 * 3.0 * 10.0 * 0.37, 0.2 * 3.0 * 10.0 * 0.37, 0.3 * 3.0 * 10.0 * 0.37)
    let a: SIMD3<Double> = SIMD3<Double>(10.0, 0.0, 0.0)
    for axes in [double3x3([a, b, c]), double3x3([a, b, -c]), double3x3([a, -overOne * b, b])]
    {
      // (the initializer is not used: it would invert a singular matrix, which is of no concern here)
      var cell: SKCell = SKCell()
      cell.unitCell = axes
      XCTAssertFalse(cell.alpha.isNaN)
      XCTAssertFalse(cell.beta.isNaN)
      XCTAssertFalse(cell.gamma.isNaN)
      XCTAssertFalse(cell.latticeParameters.alpha.isNaN)
      XCTAssertFalse(cell.properties.angles.alpha.isNaN)
      XCTAssertTrue(cell.alpha < 1e-7 || fabs(cell.alpha - Double.pi) < 1e-7)
    }
  }

  func testAngleSettersKeepARotatedCellOrientedAndSettersUpdateTheBoundingBox()
  {
    // a monoclinic cell rotated by 30 degrees about z and then 40 degrees about x
    let canonicalCell: double3x3 = canonical(10.0, 11.0, 12.0, 80.0 * degree, 90.0 * degree, 90.0 * degree)
    let cz: Double = cos(30.0 * degree), sz: Double = sin(30.0 * degree)
    let cx: Double = cos(40.0 * degree), sx: Double = sin(40.0 * degree)
    let aboutZ: double3x3 = double3x3([SIMD3<Double>(cz, sz, 0.0), SIMD3<Double>(-sz, cz, 0.0), SIMD3<Double>(0.0, 0.0, 1.0)])
    let aboutX: double3x3 = double3x3([SIMD3<Double>(1.0, 0.0, 0.0), SIMD3<Double>(0.0, cx, sx), SIMD3<Double>(0.0, -sx, cx)])
    let rotation: double3x3 = aboutX * aboutZ
    let rotated: double3x3 = rotation * canonicalCell
    var cell: SKCell = SKCell(unitCell: rotated)

    // only alpha changes, and the a and b axes stay where they were
    cell.alpha = 70.0 * degree
    XCTAssertEqual(cell.a, 10.0, accuracy: 1e-10)
    XCTAssertEqual(cell.b, 11.0, accuracy: 1e-10)
    XCTAssertEqual(cell.c, 12.0, accuracy: 1e-10)
    XCTAssertEqual(cell.alpha, 70.0 * degree, accuracy: 1e-10)
    XCTAssertEqual(cell.beta, 90.0 * degree, accuracy: 1e-10)
    XCTAssertEqual(cell.gamma, 90.0 * degree, accuracy: 1e-10)
    XCTAssertEqual(length(cell.unitCell[0] - rotated[0]), 0.0, accuracy: 1e-10)
    XCTAssertEqual(length(cell.unitCell[1] - rotated[1]), 0.0, accuracy: 1e-10)

    // setting gamma rebuilds b and c; the cell is the rotated image of the cell with the new parameters
    cell.gamma = 100.0 * degree
    cell.beta = 85.0 * degree
    let expected: double3x3 = rotation * canonical(10.0, 11.0, 12.0, 70.0 * degree, 85.0 * degree, 100.0 * degree)
    for i in 0..<3
    {
      for j in 0..<3
      {
        XCTAssertEqual(cell.unitCell[i][j], expected[i][j], accuracy: 1e-9, "\(i) \(j)")
      }
    }
    XCTAssertEqual(length(cell.unitCell[0] - rotated[0]), 0.0, accuracy: 1e-10)

    // the length setters scale the axis where it is
    cell.b = 22.0
    XCTAssertEqual(length(cell.unitCell[1] - 2.0 * expected[1]), 0.0, accuracy: 1e-9)
    XCTAssertEqual(length(cell.unitCell[0] - expected[0]), 0.0, accuracy: 1e-9)
    XCTAssertEqual(length(cell.unitCell[2] - expected[2]), 0.0, accuracy: 1e-9)
    XCTAssertEqual(cell.gamma, 100.0 * degree, accuracy: 1e-10)

    // a cell in the canonical frame stays in it, with exact zeros
    var canonicalFrameCell: SKCell = SKCell(a: 10.0, b: 11.0, c: 12.0, alpha: 90.0 * degree, beta: 90.0 * degree, gamma: 90.0 * degree)
    canonicalFrameCell.alpha = 80.0 * degree
    XCTAssertEqual(canonicalFrameCell.unitCell[0][1], 0.0)
    XCTAssertEqual(canonicalFrameCell.unitCell[0][2], 0.0)
    XCTAssertEqual(canonicalFrameCell.unitCell[1][2], 0.0)
    XCTAssertEqual(canonicalFrameCell.alpha, 80.0 * degree, accuracy: 1e-12)

    // the bounding box followed no setter but the one of the lattice parameters: it encloses the full cell after each
    var box: SKCell = SKCell(a: 10.0, b: 10.0, c: 10.0, alpha: 90.0 * degree, beta: 90.0 * degree, gamma: 90.0 * degree)
    XCTAssertEqual(box.boundingBox.maximum.x, 10.0, accuracy: 1e-12)
    box.maximumReplica = SIMD3<Int32>(1, 0, 0)
    XCTAssertEqual(box.boundingBox.maximum.x, 20.0, accuracy: 1e-12)
    box.minimumReplicaY = -1
    XCTAssertEqual(box.boundingBox.minimum.y, -10.0, accuracy: 1e-12)
    box.a = 5.0
    XCTAssertEqual(box.boundingBox.maximum.x, 10.0, accuracy: 1e-12)
    box.c = 7.0
    XCTAssertEqual(box.boundingBox.maximum.z, 7.0, accuracy: 1e-12)
    box.gamma = 60.0 * degree
    XCTAssertEqual(box.boundingBox.maximum, box.enclosingBoundingBox.maximum)
    XCTAssertEqual(box.boundingBox.minimum, box.enclosingBoundingBox.minimum)
    box.unitCell = double3x3([SIMD3<Double>(3.0, 0.0, 0.0), SIMD3<Double>(0.0, 4.0, 0.0), SIMD3<Double>(0.0, 0.0, 5.0)])
    XCTAssertEqual(box.boundingBox.maximum.x, 6.0, accuracy: 1e-12)
    XCTAssertEqual(box.boundingBox.minimum.y, -4.0, accuracy: 1e-12)
    box.box = double3x3([SIMD3<Double>(8.0, 0.0, 0.0), SIMD3<Double>(0.0, 8.0, 0.0), SIMD3<Double>(0.0, 0.0, 8.0)])
    XCTAssertEqual(box.boundingBox.maximum.x, 8.0, accuracy: 1e-12)
    XCTAssertEqual(box.boundingBox.minimum.y, -4.0, accuracy: 1e-12)
  }

  // A triangular cell with a negative diagonal entry is not the canonical form: one turned 180 degrees about x, and a
  // left-handed one, keep their orientation and handedness when an angle is set.
  func testAngleSettersKeepFlippedAndLeftHandedTriangularCells()
  {
    for frame in [double3x3([SIMD3<Double>(1.0, 0.0, 0.0), SIMD3<Double>(0.0, -1.0, 0.0), SIMD3<Double>(0.0, 0.0, -1.0)]),
                  double3x3([SIMD3<Double>(1.0, 0.0, 0.0), SIMD3<Double>(0.0, 1.0, 0.0), SIMD3<Double>(0.0, 0.0, -1.0)])]
    {
      var cell: SKCell = SKCell(unitCell: frame * canonical(10.0, 11.0, 12.0, 90.0 * degree, 90.0 * degree, 90.0 * degree))
      cell.alpha = 70.0 * degree
      let expected: double3x3 = frame * canonical(10.0, 11.0, 12.0, 70.0 * degree, 90.0 * degree, 90.0 * degree)
      for i in 0..<3
      {
        for j in 0..<3
        {
          XCTAssertEqual(cell.unitCell[i][j], expected[i][j], accuracy: 1e-9, "\(i) \(j)")
        }
      }
      XCTAssertEqual(cell.alpha, 70.0 * degree, accuracy: 1e-10)
    }
  }

  func testCellSettersConstructorsAndReplicaIndicesStayConsistent()
  {
    // the full cell (unit cell times replicas) follows the length and angle setters
    var cell: SKCell = SKCell(a: 10.0, b: 10.0, c: 10.0, alpha: 0.5 * Double.pi, beta: 0.5 * Double.pi, gamma: 0.5 * Double.pi)
    cell.maximumReplica = SIMD3<Int32>(1, 2, 0)  // 2 x 3 x 1 replicas
    cell.a = 20.0
    XCTAssertEqual(cell.box[0][0], 40.0, accuracy: 1e-12)
    cell.alpha = Double.pi / 3.0
    // the b vector is scaled by 3 replicas, the c vector (one replica along z) is the unit cell's
    XCTAssertEqual(cell.box[1][1], 3.0 * cell.unitCell[1][1], accuracy: 1e-12)
    XCTAssertEqual(cell.box[2][1], cell.unitCell[2][1], accuracy: 1e-12)
    XCTAssertEqual(cell.box[2][2], cell.unitCell[2][2], accuracy: 1e-12)
    XCTAssertEqual((cell.box * cell.inverseFullCell)[0][0], 1.0, accuracy: 1e-12)
    XCTAssertEqual((cell.box * cell.inverseFullCell)[2][1], 0.0, accuracy: 1e-12)

    // the bounding-box and super-cell constructors left the bounding box at its default
    let fromBox: SKCell = SKCell(boundingBox: SKBoundingBox(minimum: SIMD3<Double>(0.0, 0.0, 0.0), maximum: SIMD3<Double>(5.0, 6.0, 7.0)))
    XCTAssertEqual(fromBox.boundingBox.maximum, SIMD3<Double>(5.0, 6.0, 7.0))
    XCTAssertEqual(fromBox.boundingBox.minimum, fromBox.enclosingBoundingBox.minimum)
    let superCell: SKCell = SKCell(superCell: cell)
    XCTAssertEqual(superCell.boundingBox.maximum, superCell.enclosingBoundingBox.maximum)
    XCTAssertEqual(superCell.boundingBox.minimum, superCell.enclosingBoundingBox.minimum)
    XCTAssertEqual(superCell.unitCell[0][0], 40.0, accuracy: 1e-12)
    let lengthCell: SKCell = SKCell(a: 3.0, b: 4.0, c: 5.0, alpha: 0.5 * Double.pi, beta: 0.5 * Double.pi, gamma: 0.5 * Double.pi)
    XCTAssertEqual(lengthCell.boundingBox.maximum, SIMD3<Double>(3.0, 4.0, 5.0))

    // the replica of an index: in this port the atoms are instanced with x slowest and z fastest
    var replicas: SKCell = SKCell(a: 10.0, b: 10.0, c: 10.0, alpha: 0.5 * Double.pi, beta: 0.5 * Double.pi, gamma: 0.5 * Double.pi)
    replicas.minimumReplica = SIMD3<Int32>(-1, 0, 0)
    replicas.maximumReplica = SIMD3<Int32>(0, 2, 3)  // 2 x 3 x 4
    XCTAssertEqual(replicas.totalNumberOfReplicas, 24)
    var index: Int = 0
    for k1 in replicas.minimumReplicaX...replicas.maximumReplicaX
    {
      for k2 in replicas.minimumReplicaY...replicas.maximumReplicaY
      {
        for k3 in replicas.minimumReplicaZ...replicas.maximumReplicaZ
        {
          XCTAssertEqual(replicas.replicaFromIndex(index), SIMD3<Int32>(Int32(k1), Int32(k2), Int32(k3)), "\(index)")
          // the index of an atom further on wraps to the same replica
          XCTAssertEqual(replicas.replicaFromIndex(index + 5 * 24), SIMD3<Int32>(Int32(k1), Int32(k2), Int32(k3)), "\(index)")
          index += 1
        }
      }
    }

    // a negative index is no negative remainder, and no replicas no division by zero
    XCTAssertEqual(replicas.replicaFromIndex(-1), SIMD3<Int32>(0, 2, 3))
    replicas.maximumReplica = SIMD3<Int32>(-2, 2, 3)
    XCTAssertEqual(replicas.replicaFromIndex(7), replicas.minimumReplica)
  }

  func testACellOfAFlatBoxHasAThicknessAndAnAxisOfNoLengthADirection()
  {
    // the box of a planar molecule: a cell without volume has no inverse
    let flat: SKCell = SKCell(boundingBox: SKBoundingBox(minimum: SIMD3<Double>(1.0, 2.0, 3.0), maximum: SIMD3<Double>(4.0, 6.0, 3.0)))
    XCTAssertEqual(flat.unitCell[2][2], 1.0e-6)
    XCTAssertTrue(flat.inverseUnitCell[2][2].isFinite)
    XCTAssertEqual(flat.unitCell[0][0], 3.0)

    // a box given with its corners the other way round has the same cell
    let reversed: SKCell = SKCell(boundingBox: SKBoundingBox(minimum: SIMD3<Double>(4.0, 6.0, 8.0), maximum: SIMD3<Double>(1.0, 2.0, 3.0)))
    XCTAssertEqual(reversed.unitCell[0][0], 3.0)
    XCTAssertEqual(reversed.unitCell[2][2], 5.0)

    // an axis of no length takes the direction of its canonical axis
    var cell: SKCell = SKCell()
    cell.unitCell = double3x3([SIMD3<Double>(10.0, 0.0, 0.0), SIMD3<Double>(0.0, 0.0, 0.0), SIMD3<Double>(0.0, 0.0, 10.0)])
    cell.b = 5.0
    XCTAssertEqual(cell.unitCell[1], SIMD3<Double>(0.0, 5.0, 0.0))
    XCTAssertTrue(cell.inverseUnitCell[1][1].isFinite)
  }

  func testLatticeParametersSetterRebuildsTheCellAndCarriesTheFullCellAndBoundingBox()
  {
    var cell: SKCell = SKCell(a: 10.0, b: 10.0, c: 10.0, alpha: 0.5 * Double.pi, beta: 0.5 * Double.pi, gamma: 0.5 * Double.pi)
    cell.maximumReplica = SIMD3<Int32>(1, 0, 0)
    cell.latticeParameters = (4.0, 5.0, 6.0, 0.5 * Double.pi, 0.5 * Double.pi, 0.5 * Double.pi)
    XCTAssertEqual(cell.unitCell[1][1], 5.0)
    XCTAssertEqual(cell.unitCell[1][0], 0.0)
    XCTAssertEqual(cell.fullCell[0][0], 8.0, accuracy: 1e-12)
    XCTAssertEqual(cell.inverseUnitCell[2][2], 1.0 / 6.0, accuracy: 1e-12)
    XCTAssertEqual(cell.boundingBox.maximum, SIMD3<Double>(8.0, 5.0, 6.0))
  }

  // The bounding box under a transformation: the translation (the fourth column) moves it, and was left out.
  func testBoundingBoxFollowsTheTranslation()
  {
    let box: SKBoundingBox = SKBoundingBox(minimum: SIMD3<Double>(0.0, 0.0, 0.0), maximum: SIMD3<Double>(2.0, 2.0, 2.0))
    var translation: double4x4 = matrix_identity_double4x4
    translation[3] = SIMD4<Double>(5.0, -1.0, 0.5, 1.0)
    let moved: SKBoundingBox = box.adjustForTransformation(translation)
    XCTAssertEqual(moved.minimum.x, 5.0, accuracy: 1e-12)
    XCTAssertEqual(moved.minimum.y, -1.0, accuracy: 1e-12)
    XCTAssertEqual(moved.maximum.z, 2.5, accuracy: 1e-12)

    // a rotation about the centre of the box (what the camera and the objects use) leaves the centre where it is
    let centred: SKBoundingBox = SKBoundingBox(minimum: SIMD3<Double>(1.0, 2.0, 3.0), maximum: SIMD3<Double>(5.0, 4.0, 9.0))
    let rotation: double4x4 = double4x4(transformation: double4x4(simd_quatd(angle: 0.7, axis: normalize(SIMD3<Double>(1.0, 2.0, 3.0)))), aroundPoint: centred.center)
    let rotatedBox: SKBoundingBox = centred.adjustForTransformation(rotation)
    XCTAssertEqual(length(rotatedBox.center - centred.center), 0.0, accuracy: 1e-12)
    XCTAssertGreaterThan(rotatedBox.widths.y, centred.widths.y)
  }

  func testElementPeriodsAndResidueTables()
  {
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet

    // beryllium is in period 2 and selenium in period 4 (both said 3)
    XCTAssertEqual(elements[4].chemicalSymbol, "Be")
    XCTAssertEqual(elements[4].period, 2)
    XCTAssertEqual(elements[34].chemicalSymbol, "Se")
    XCTAssertEqual(elements[34].period, 4)

    // the period of every element follows from its atomic number
    for element in elements.dropFirst()
    {
      let period: Int = [2, 10, 18, 36, 54, 86, 118].firstIndex(where: {element.atomicNumber <= $0})! + 1
      XCTAssertEqual(element.period, period, element.chemicalSymbol)
      XCTAssertEqual(SKElement.atomicNumber(forSymbol: element.chemicalSymbol), element.atomicNumber)
    }

    // the oxygen of water is oxygen
    XCTAssertEqual(SKElement.residueDefinitions["HOH+O"]?.element, "O")

    // PDB atom names in the bonded-atom table carry no padding, so exact lookups find them
    for (key, definition) in SKElement.residueDefinitions
    {
      XCTAssertEqual(key, key.trimmingCharacters(in: CharacterSet.whitespaces))
      for name in definition.bondedAtoms
      {
        XCTAssertEqual(name, name.trimmingCharacters(in: CharacterSet.whitespaces), key)
      }
    }
    XCTAssertEqual(SKElement.residueDefinitions["ALA+CA"]?.bondedAtoms, ["N", "CB", "C"])
  }

  func testTheCopyOfAnAsymmetricAtomKeepsItsDisplacementAndSymmetryType()
  {
    let atom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: "C1", elementId: 6, uniqueForceFieldName: "C", position: SIMD3<Double>(0.1, 0.2, 0.3), charge: 0.5, color: NSColor.black, drawRadius: 1.0, bondDistanceCriteria: 1.0, occupancy: 0.5)
    atom.asymmetricIndex2 = 7
    atom.tag = 3
    atom.symmetryType = .container
    atom.displacement = SIMD3<Double>(1.0, 2.0, 3.0)
    atom.potentialParameters = SIMD2<Double>(47.0, 3.4)
    atom.isVisible = false

    let copy: SKAsymmetricAtom = SKAsymmetricAtom(copy: atom)
    XCTAssertEqual(copy.asymmetricIndex2, 7)
    XCTAssertEqual(copy.tag, 3)
    XCTAssertEqual(copy.symmetryType, .container)
    XCTAssertEqual(copy.displacement, SIMD3<Double>(1.0, 2.0, 3.0))
    XCTAssertEqual(copy.potentialParameters, SIMD2<Double>(47.0, 3.4))
    XCTAssertFalse(copy.isVisible)
    XCTAssertEqual(copy.occupancy, 0.5)
    XCTAssertEqual(copy.elementIdentifier, 6)
  }
}
