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

// See: R.W. Grosse-Kunstleve, Acta Cryst., A55, 383-395, 1999.
//
// Mathematica-code to obtain A=Q.(1/D)^T.P, the origin-shift is then A.t where t is the translation
// ExtendedSmithForm[M] gives, for an integral matrix M, {D, {P,Q}} where
// D is in Smith normal form and P and Q are matrices such that P M Q = D.
//

// Standard (default) Choices for the Space Group Settings
// ========================================================================================================
// The default choices for the standard (default) settings of the space groups are:
// unique axis b (cell choice 1) for space groups within the monoclinic system.
// obverse triple hexagonal unit cell for R space groups.
// the origin choice two - inversion center at (0,0,0) - for the centrosymmetric space groups for which there are two origin choices, within the orthorhombic, tetragonal and cubic systems.
// orthorhombic: |a| < |b| < |c|; this implies the use of A-, B-and C-centrings in the case of one-face centred cells.
// monoclinic: |a| <= |c| <= |a + c|; a, c, a + c being shortest in the net perpendicular to b.


extension SKSpacegroup
{
  /// The atoms the search for translations starts from: all of them when partial occupancies are allowed, otherwise
  /// the atoms of the type that occurs least (of the lowest type number among those that occur equally often: the
  /// minimum over a Dictionary depended on its order, which differs from run to run).
  static func reducedAtoms(of atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], allowPartialOccupancies: Bool) -> [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)]
  {
    if allowPartialOccupancies
    {
      return atoms
    }
    
    var histogram:[Int:Int] = [:]
    for atom in atoms
    {
      histogram[atom.type] = (histogram[atom.type] ?? 0) + 1
    }
    
    // Find least occurent element
    guard let minType: Int = histogram.min(by: {a, b in (a.value, a.key) < (b.value, b.key)})?.key else {return []}
    
    return atoms.filter{$0.type == minType}
  }
  
  /// Find the space group of a list of fractional atom positions/types and a given unitcell
  ///
  /// - parameter unitCell:                the unitcell
  /// - parameter fractionalPositions:     the fractional position and type of the atoms
  /// - parameter allowPartialOccupancies: whether to allow different type of atoms to occupy the same location.
  /// - parameter symmetryPrecision:       the precision of the symmetry determination
  ///
  /// - returns: a tuple of the Hall-space group number, the origin shift, the conventional lattice, the change-of-basis, the tranformation matrix, the rotation matrix, the fractional position and type of the atoms in the conventional cell and in the asymmetric cell.
  /// - note: unitCell = tuple.rotationMatrix * tuple.cell.unitCell * tuple.transformationMatrix
  ///
  /// The transformation matrix can be a non-integer matrix if the structure has a centring.
  ///
  /// The search at the requested precision and, when that finds no consistent group, at a precision shrunk by five
  /// percent at a time, up to thirty times, as spglib does. Coordinates whose errors are around the precision give some
  /// rotations a translation and others none; the operations then do not close into a group, match no setting, and the
  /// search came back with nothing. At a smaller precision the doubtful operations drop out and the group the structure
  /// does support is found, at worst P 1.
  public static func SKFindSpaceGroup(unitCell: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], allowPartialOccupancies: Bool, symmetryPrecision: Double = 1e-2) -> (hall: Int, origin: SIMD3<Double>, cell: SKSymmetryCell, changeOfBasis: SKRotationalChangeOfBasis, transformationMatrix: double3x3, rotationMatrix: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], asymmetricAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)])?
  {
    return SKFindSpaceGroupWithPrecision(unitCell: unitCell, atoms: atoms, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: symmetryPrecision)?.found
  }
  
  /// As SKFindSpaceGroup, with the precision the group was found at: the requested one, or a shrunken one.
  public static func SKFindSpaceGroupWithPrecision(unitCell: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], allowPartialOccupancies: Bool, symmetryPrecision: Double = 1e-2) -> (found: (hall: Int, origin: SIMD3<Double>, cell: SKSymmetryCell, changeOfBasis: SKRotationalChangeOfBasis, transformationMatrix: double3x3, rotationMatrix: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], asymmetricAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)]), symmetryPrecision: Double)?
  {
    var precision: Double = symmetryPrecision
    for _ in 0..<30
    {
      if let found: (hall: Int, origin: SIMD3<Double>, cell: SKSymmetryCell, changeOfBasis: SKRotationalChangeOfBasis, transformationMatrix: double3x3, rotationMatrix: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], asymmetricAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)]) = SKFindSpaceGroupAtPrecision(unitCell: unitCell, atoms: atoms, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: precision)
      {
        return (found, precision)
      }
      precision *= 0.95
    }
    return nil
  }
  
  public static func SKFindSpaceGroupAtPrecision(unitCell: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], allowPartialOccupancies: Bool, symmetryPrecision: Double) -> (hall: Int, origin: SIMD3<Double>, cell: SKSymmetryCell, changeOfBasis: SKRotationalChangeOfBasis, transformationMatrix: double3x3, rotationMatrix: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], asymmetricAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)])?
  {
    // without atoms there is no least-occurring atom type to start from
    if atoms.isEmpty {return nil}
    
    let reducedAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)] = SKSpacegroup.reducedAtoms(of: atoms, allowPartialOccupancies: allowPartialOccupancies)
    
    // search for a primitive cell based on the positions of the atoms
    let primitiveUnitCell: double3x3 = SKSymmetryCell.findSmallestPrimitiveCell(reducedAtoms: reducedAtoms, atoms: atoms, unitCell: unitCell, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: symmetryPrecision)
  
    // convert the unit cell to a reduced Delaunay cell
    guard let DelaunayUnitCell: double3x3 = SKSymmetryCell.computeDelaunayReducedCell(unitCell: primitiveUnitCell, symmetryPrecision: symmetryPrecision) else {return nil}
    
    // find the rotational symmetry of the reduced Delaunay cell
    let latticeSymmetries: SKPointSymmetrySet = SKSymmetryCell.findLatticeSymmetry(unitCell: DelaunayUnitCell, symmetryPrecision: symmetryPrecision)
    
    // adjust the input positions to the reduced Delaunay cell (possibly trimming it, reducing the number of atoms)
    let positionInDelaunayCell: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)] = SKSymmetryCell.trim(atoms: atoms, from: unitCell, to: DelaunayUnitCell, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: symmetryPrecision)
    
    // find the rotational and translational symmetries for the atoms in the reduced Delaunay cell (based on the symmetries of the lattice, omtting the ones that are not compatible)
    // the point group of the lattice cannot be lower than the point group of the crystal
    let spaceGroupSymmetries: SKSymmetryOperationSet = SKSpacegroup.findSpaceGroupSymmetry(unitCell: DelaunayUnitCell, reducedAtoms: positionInDelaunayCell, atoms: positionInDelaunayCell, latticeSymmetries: latticeSymmetries, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: symmetryPrecision)
        
    // create the point symmetry set
    let pointSymmetry: SKPointSymmetrySet = SKPointSymmetrySet(rotations: spaceGroupSymmetries.rotations)
    
    // get the point group from the point symmetry set
    guard let pointGroup: SKPointGroup = SKPointGroup(pointSymmetry: pointSymmetry) else {return nil}
    
    // Use the axes directions of the Laue group-specific symmetry as a new basis
    guard var Mprime: SKTransformationMatrix = pointGroup.constructAxes(using: spaceGroupSymmetries.operations.map{$0.rotation.proper}) else {return nil}
    
    // adjustment of (M',0) to (M,0) for certain combination of Laue and centring types
    switch(pointGroup.laue)
    {
    case .laue_1:
      // change the basis to the Niggli cell. The reduction's change of basis is relative to the cell it was given,
      // M', so it composes with M' (which is the identity for this Laue class, so the assignment that replaced M'
      // happened to be right)
      guard let symmetryCell: (cell: SKSymmetryCell, changeOfBasis: SKTransformationMatrix) = SKSymmetryCell(unitCell: DelaunayUnitCell * Mprime).computeReducedNiggliCellAndChangeOfBasisMatrix else {return nil}
      Mprime = Mprime * symmetryCell.changeOfBasis
    case .laue_2m:
      // Change the basis for this monoclinic centrosymmetric point group using Delaunay reduction in 2D (algorithm of Atsushi Togo used)
      // The unique axis is chosen as b, choose shortest a, c lattice vectors (|a| < |c|)
      guard let computedDelaunayReducedCell2D: double3x3 = SKSymmetryCell.computeDelaunayReducedCell2D(unitCell: DelaunayUnitCell * Mprime, symmetryPrecision: symmetryPrecision) else {return nil}
      Mprime = SKTransformationMatrix(DelaunayUnitCell.inverse * computedDelaunayReducedCell2D)
    default:
      break
    }
    
    var centering: SKSpacegroup.Centring = pointGroup.computeCentering(of: Mprime)
    let correctedBasis: SKTransformationMatrix = pointGroup.computeBasisCorrection(of: Mprime, withCentering: &centering)
          
    let primitiveLattice: double3x3 = DelaunayUnitCell * correctedBasis
    
    // transform the symmetries (rotation and translation) from the primtive cell to the conventional cell
    // the centering is used to add the additional translations
    let symmetryInConventionalCell: SKSymmetryOperationSet = spaceGroupSymmetries.changedBasis(transformationMatrix: correctedBasis).addingCenteringOperations(centering: centering)
    
    func result(HallNumber: Int, origin: SIMD3<Double>, changeOfBasis: SKRotationalChangeOfBasis) -> (hall: Int, origin: SIMD3<Double>, cell: SKSymmetryCell, changeOfBasis: SKRotationalChangeOfBasis, transformationMatrix: double3x3, rotationMatrix: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], asymmetricAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)])
    {
      let conventionalBravaisLattice: double3x3 = primitiveLattice * changeOfBasis.inverseRotationMatrix
      
      let transformationMatrix: double3x3 = conventionalBravaisLattice.inverse * unitCell
      
      let spaceGroup: SKSpacegroup = SKSpacegroup(HallNumber: HallNumber)
      
      let dataBaseSpaceGroupSymmetries: SKIntegerSymmetryOperationSet = spaceGroup.spaceGroupSetting.fullSeitzMatrices
      
      let transform: double3x3 = conventionalBravaisLattice.inverse * DelaunayUnitCell
      let atomsInConventionalCell: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)] = positionInDelaunayCell.map{(SKSymmetryCell.fractWrapped(transform*($0.fractionalPosition) + origin),$0.type,$0.occupancy)}
      
      let symmetrizedAtomsInConventionalCell: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)] = dataBaseSpaceGroupSymmetries.symmetrize(lattice: conventionalBravaisLattice, atoms: atomsInConventionalCell, symmetryPrecision: symmetryPrecision)
      
      let asymmetricAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)] = dataBaseSpaceGroupSymmetries.asymmetricAtoms(asymmetricUnit: spaceGroup.spaceGroupSetting.asymmetricUnit, atoms: symmetrizedAtomsInConventionalCell, lattice: conventionalBravaisLattice, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: symmetryPrecision)
      
      let cell: SKSymmetryCell = SKSymmetryCell(unitCell: conventionalBravaisLattice).idealized(spaceGroup: spaceGroup)
      
      // (must be a rigid rotation)
      let rotationMatrix: double3x3 = conventionalBravaisLattice * cell.unitCell.inverse
      
      return (HallNumber, origin, cell, changeOfBasis, transformationMatrix, rotationMatrix, symmetrizedAtomsInConventionalCell, asymmetricAtoms)
    }
    
    for spaceGroupNumber in 1...230
    {
      if let HallNumber: Int = spaceGroupHallData[spaceGroupNumber]?.first,
         SKSpacegroup.spaceGroupData[HallNumber].pointGroupNumber == pointGroup.number,
         let value: (origin: SIMD3<Double>, changeOfBasis: SKRotationalChangeOfBasis) = SKSpacegroup.matchSpaceGroup(HallNumber: HallNumber, lattice: primitiveLattice, centering: centering, seitzMatrices: symmetryInConventionalCell.operations, symmetryPrecision: symmetryPrecision)
      {
        return result(HallNumber: HallNumber, origin: value.origin, changeOfBasis: value.changeOfBasis)
      }
    }
    
    // special cases
    // Gross-Kunstleve: special case Pa-3 (205) hallSymbol 501
    // (with the centring found, the change of basis that is matched also returned, and the atoms wrapped into the cell)
    if let HallNumber: Int = spaceGroupHallData[205]?.first,
       SKSpacegroup.spaceGroupData[HallNumber].pointGroupNumber == pointGroup.number
    {
      let changeOfBasis: SKRotationalChangeOfBasis = SKRotationalChangeOfBasis(rotation: SKRotationMatrix([SIMD3<Int32>(0,0, 1),SIMD3<Int32>(0,-1,0),SIMD3<Int32>(1,0,0)]))
      if let origin: SIMD3<Double> = ((try? getOriginShift(HallNumber: HallNumber, centering: centering, changeOfBasis: changeOfBasis, seitzMatrices: symmetryInConventionalCell.operations, metric: primitiveLattice, symmetryPrecision: symmetryPrecision)) ?? nil)
      {
        return result(HallNumber: HallNumber, origin: origin, changeOfBasis: changeOfBasis)
      }
    }
    return nil
  }
  
  
  public static func SKFindPrimitive(unitCell: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], allowPartialOccupancies: Bool, symmetryPrecision: Double = 1e-2) -> (cell: SKSymmetryCell, primitiveAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)])?
  {
    if let foundSpaceGroup: (found: (hall: Int, origin: SIMD3<Double>, cell: SKSymmetryCell, changeOfBasis: SKRotationalChangeOfBasis, transformationMatrix: double3x3, rotationMatrix: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], asymmetricAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)]), symmetryPrecision: Double) = SKFindSpaceGroupWithPrecision(unitCell: unitCell, atoms: atoms, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: symmetryPrecision)
    {
      let spaceGroupData: (hall: Int, origin: SIMD3<Double>, cell: SKSymmetryCell, changeOfBasis: SKRotationalChangeOfBasis, transformationMatrix: double3x3, rotationMatrix: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], asymmetricAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)]) = foundSpaceGroup.found
      let centring: Centring = SKSpacegroup(HallNumber: spaceGroupData.hall).spaceGroupSetting.centring

      let transformation: double3x3
      switch(centring)
      {
      case .primitive:
        transformation = double3x3(1.0)
      case .body:
        transformation = SKTransformationMatrix.bodyCenteredToPrimitive
      case .face:
        transformation = SKTransformationMatrix.faceCenteredToPrimitive
      case .a_face:
        transformation = SKTransformationMatrix.ACenteredToPrimitive
      case .b_face:
        transformation = SKTransformationMatrix.BCenteredToPrimitive
      case .c_face:
        transformation = SKTransformationMatrix.CCenteredToPrimitive
      case .r:
        transformation = SKTransformationMatrix.rhombohedralToPrimitive
      case .h:
        transformation = SKTransformationMatrix.hexagonalToPrimitive
      default:
        transformation = double3x3(1.0)
      }
      
      let primitiveUnitCell: double3x3 = spaceGroupData.cell.unitCell * transformation
      let cell: SKSymmetryCell = SKSymmetryCell(unitCell: primitiveUnitCell)
      
      // at the precision the group was found at: the requested one merged atoms that the shrunken search had kept apart
      let positionInPrimitiveCell: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)] = SKSymmetryCell.trim(atoms: spaceGroupData.atoms, from: spaceGroupData.cell.unitCell, to: primitiveUnitCell, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: foundSpaceGroup.symmetryPrecision)
      
      return (cell: cell, primitiveAtoms: positionInPrimitiveCell)
    }
    return nil
  }
  
  public static func SKFindNiggli(unitCell: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], allowPartialOccupancies: Bool, symmetryPrecision: Double = 1e-2) -> (HallNumber: Int, cell: SKSymmetryCell, asymmetricAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)])?
  {
    // without atoms there is no least-occurring atom type to start from
    if atoms.isEmpty {return nil}
    
    let reducedAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)] = SKSpacegroup.reducedAtoms(of: atoms, allowPartialOccupancies: allowPartialOccupancies)
    
    // search for a primitive cell based on the positions of the atoms
    let smallestUnitCell: double3x3 = SKSymmetryCell.findSmallestPrimitiveCell(reducedAtoms: reducedAtoms, atoms: atoms, unitCell: unitCell, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: symmetryPrecision)
  
    // convert the unit cell to a reduced Delaunay cell
    guard let primitiveDelaunayUnitCell: double3x3 = SKSymmetryCell.computeDelaunayReducedCell(unitCell: smallestUnitCell, symmetryPrecision: symmetryPrecision) else {return nil}
    
    // adjust the input positions to the reduced Delaunay cell (possibly trimming it, reducing the number of atoms)
    let positionInPrimitiveDelaunayCell: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)] = SKSymmetryCell.trim(atoms: atoms, from: unitCell, to: primitiveDelaunayUnitCell, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: symmetryPrecision)
    
    // convert the reduced Delaunay cell to a reduced Niggli cell
    guard let NiggliSymmetryCell: (cell: SKSymmetryCell, changeOfBasis: SKTransformationMatrix) =  SKSymmetryCell(unitCell: primitiveDelaunayUnitCell).computeReducedNiggliCellAndChangeOfBasisMatrix else {return nil}
    
    let NiggliUnitCell: double3x3 = NiggliSymmetryCell.cell.unitCell
    let inverseChangeOfBasis: double3x3 = double3x3(int3x3: NiggliSymmetryCell.changeOfBasis.int3x3).inverse
    let positionInNiggliCell: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)] = positionInPrimitiveDelaunayCell.map{(inverseChangeOfBasis * $0.fractionalPosition, $0.type, $0.occupancy)}
    
    // Identify the space group of the Niggli cell with the procedure of SKFindSpaceGroup: point group, conventional
    // basis, centring translations, origin shift. Matching the operations of the primitive Niggli cell directly
    // against the settings, with the identity basis and a primitive centring, could reach none of the 112 centred
    // groups and missed a primitive group whenever the Niggli order put its principal axis along a or b.
    if let found: (hall: Int, origin: SIMD3<Double>, cell: SKSymmetryCell, changeOfBasis: SKRotationalChangeOfBasis, transformationMatrix: double3x3, rotationMatrix: double3x3, atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], asymmetricAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)]) = SKFindSpaceGroup(unitCell: NiggliUnitCell, atoms: positionInNiggliCell, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: symmetryPrecision)
    {
      return (found.hall, found.cell, found.asymmetricAtoms)
    }
    return nil
  }
  
  
  /// Find the symmetry elements of the atomic configuration
  ///
  /// - parameter fractionalPositions: the fractional positions of the atoms
  /// - parameter latticeSymmetries: the symmetry elements of the lattice
  /// - parameter symmetryPrecision: the precision of the search (default: 1e-2)
  ///
  /// - returns: the symmetry operations, i.e. a list of (integer rotation matrix, translation vector)
  public static func findSpaceGroupSymmetry(unitCell: double3x3, reducedAtoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], atoms: [(fractionalPosition: SIMD3<Double>, type: Int, occupancy: Double)], latticeSymmetries: SKPointSymmetrySet, allowPartialOccupancies: Bool, symmetryPrecision: Double = 1e-2) -> SKSymmetryOperationSet
  {
    var spaceGroupSymmetries: [SKSeitzMatrix] = []
    
    for rotationMatrix in latticeSymmetries.rotations
    {
      let translations: [SIMD3<Double>] = SKSymmetryCell.primitiveTranslationVectors(unitCell: unitCell, reducedAtoms: reducedAtoms, atoms: atoms, rotationMatrix: rotationMatrix, allowPartialOccupancies: allowPartialOccupancies, symmetryPrecision: symmetryPrecision)
      
      for translation in translations
      {
        // avoid duplicate Seitz-matrices: the same rotation with a translation within the precision, as a distance.
        // The translations are accepted within that distance, so two of one operation can be that far apart; kept
        // both, a small cell had two identities and no point group
        let isDuplicate: Bool = spaceGroupSymmetries.contains(where: { other in
          if !(other.rotation == rotationMatrix) {return false}
          var dr: SIMD3<Double> = other.translation - translation
          dr = dr - rint(dr)
          return length_squared(unitCell * dr) < symmetryPrecision * symmetryPrecision
        })
        if !isDuplicate
        {
          spaceGroupSymmetries.append(SKSeitzMatrix(rotation: rotationMatrix, translation: translation))
        }
      }
    }
    return SKSymmetryOperationSet(operations: spaceGroupSymmetries)
  }
  
  
  /// The origin shift that takes the given operations onto the setting numbered 'HallNumber' in the given change of
  /// basis, or nil when they are not that group.
  ///
  /// 'metric' is the lattice the residual translations are measured with, as a distance against the precision: the
  /// lattice of the given operations for a precision in Angstrom (operations found from the coordinates), the
  /// identity (the default) for a tolerance on the fractional translations themselves (operations listed in a file).
  /// The fractional residuals used to be compared with the precision in Angstrom directly: at a precision of 0.2 the
  /// screw translation 1/6 of P 6_1 passed for none, whatever the length of the axis.
  public static func getOriginShift(HallNumber: Int, centering: SKSpacegroup.Centring, changeOfBasis: SKRotationalChangeOfBasis, seitzMatrices: [SKSeitzMatrix], metric: double3x3 = double3x3(1.0), symmetryPrecision: Double = 1e-2) throws -> SIMD3<Double>?
  {
    var translationsnew: double3x3 = double3x3()
    
    if HallNumber < 0 || HallNumber >= SKSpacegroup.spaceGroupData.count {return nil}
    let setting: SKSpaceGroupSetting = SKSpacegroup.spaceGroupData[HallNumber]
    
    // the operations must have the order of the candidate: its generators are found in every supergroup as well, and
    // the empty generator list of P 1 in every group; the operations may be listed with the centring translations
    // (the full order) or without them
    let order: Int = setting.order
    let centringTranslations: Int = max(1, setting.latticeTranslations.count)
    if seitzMatrices.count != order && seitzMatrices.count * centringTranslations != order
    {
      return nil
    }
    
    if setting.encodedGenerators.isEmpty
    {
      if centering != setting.centring
      {
        return nil
      }
      // P 1 has no generators to compare, and its one operation is the identity: any single operation, an inversion
      // or a glide listed alone, used to pass for it
      for given in seitzMatrices
      {
        let translation: SIMD3<Double> = given.translation - rint(given.translation)
        if !(given.rotation == SKRotationMatrix.identity) || length(metric * translation) > symmetryPrecision
        {
          return nil
        }
      }
      return SIMD3<Double>(0, 0, 0)
    }
    
    var dataBaseSpaceGroupGenerators = SKSeitzIntegerMatrix.SeitzMatrices(generatorEncoding: setting.encodedGenerators)
    
    // apply change-of-basis to generators
    for i in 0..<dataBaseSpaceGroupGenerators.count
    {
      dataBaseSpaceGroupGenerators[i] = changeOfBasis * dataBaseSpaceGroupGenerators[i]
    }
    
    // apply change-of-basis to lattice translations
    var spaceGroupLatticeTranslations = setting.latticeTranslations
    for i in 0..<spaceGroupLatticeTranslations.count
    {
      spaceGroupLatticeTranslations[i] = changeOfBasis * spaceGroupLatticeTranslations[i]
    }
    
    // apply change-of-basis to centring: the transformed second lattice translation names it. A zero component is
    // the face the translation lies in, and three non-zero components are a body centring: the monoclinic changes of
    // basis turn a C centring into an I centring and back, which used to be left labelled as C (and I as I)
    var dataBaseSpaceGroupCentering = setting.centring
    switch(dataBaseSpaceGroupCentering)
    {
    case .a_face, .b_face, .c_face, .body:
      if spaceGroupLatticeTranslations.count > 1
      {
        let translation: SIMD3<Int32> = spaceGroupLatticeTranslations[1]
        let x: Bool = translation.x % 24 != 0
        let y: Bool = translation.y % 24 != 0
        let z: Bool = translation.z % 24 != 0
        if x && y && z
        {
          dataBaseSpaceGroupCentering = .body
        }
        else if !x
        {
          dataBaseSpaceGroupCentering = .a_face
        }
        else if !y
        {
          dataBaseSpaceGroupCentering = .b_face
        }
        else
        {
          dataBaseSpaceGroupCentering = .c_face
        }
      }
    default:
      break
    }
    
    // return if the centring is not equal to the spacegroup one
    if centering != dataBaseSpaceGroupCentering
    {
      return nil
    }
    
    for i in 0..<dataBaseSpaceGroupGenerators.count
    {
      // match the rotational part of the generator with the Seitz-matrices, and then take the translation part
      guard let index: Int = seitzMatrices.firstIndex(where: {$0.rotation == dataBaseSpaceGroupGenerators[i].rotation}) else {return nil}
      translationsnew[i] = seitzMatrices[index].translation
    }
    
    var transformation: SKTransformationMatrix = SKTransformationMatrix.identity
    switch(dataBaseSpaceGroupCentering)
    {
    case .primitive:
      transformation = SKTransformationMatrix.identity
    case .body:
      transformation = SKTransformationMatrix.primitiveToBodyCentered
    case .face:
      transformation = SKTransformationMatrix.primitiveToFaceCentered
    case .a_face:
      transformation = SKTransformationMatrix.primitiveToACentered
    case .b_face:
      transformation = SKTransformationMatrix.primitiveToBCentered
    case .c_face:
      transformation = SKTransformationMatrix.primitiveToCCentered
    case .r:
      transformation = SKTransformationMatrix.primitiveToRhombohedral
    case .h:
      transformation = SKTransformationMatrix.primitiveToHexagonal
    default:
      break
    }
    
    if dataBaseSpaceGroupCentering == .r || dataBaseSpaceGroupCentering == .h
    {
      // the primitive cell of the setting's rhombohedral lattice, in the given basis: a rotation by 180 degrees about
      // c turns the obverse lattice into the reverse one, a different lattice, so the primitive cell has to follow the
      // change of basis (the face and body centrings are the same lattice in every permutation, so theirs need not).
      // The matrix holds the conventional basis in primitive coordinates, so the rotation multiplies from the right.
      transformation = SKTransformationMatrix(transformation.int3x3 * changeOfBasis.rotationMatrix.int3x3)
    }
    
    let changeToPrimitive: SKIntegerChangeOfBasis = SKIntegerChangeOfBasis(inversionTransformation: transformation)
    
    let r1: SKRotationMatrix = dataBaseSpaceGroupGenerators[0].rotation
    let r2: SKRotationMatrix = dataBaseSpaceGroupGenerators.count > 1 ? dataBaseSpaceGroupGenerators[1].rotation : SKRotationMatrix.identity
    let r3: SKRotationMatrix = dataBaseSpaceGroupGenerators.count > 2 ? dataBaseSpaceGroupGenerators[2].rotation : SKRotationMatrix.identity
    
    let t1: SKTransformationMatrix = changeToPrimitive * SKTransformationMatrix(r1 - SKRotationMatrix.identity)
    let t2: SKTransformationMatrix = changeToPrimitive * SKTransformationMatrix(r2 - SKRotationMatrix.identity)
    let t3: SKTransformationMatrix = changeToPrimitive * SKTransformationMatrix(r3 - SKRotationMatrix.identity)
    
    
    // m is a 9x3 matrix
    let m: RingMatrix = RingMatrix(Int3x3: [t1.int3x3,t2.int3x3,t3.int3x3])
    
    // The system M * cp = b (mod Z) can be solved by computing the Smith normal form D = PMQ.
    // b is the translation difference, cp the origin shift
    // D is a matrix in diagonal form with diagonal entries d1, . . . , dn.
    // P is square, 9x9, invertible matrix
    // Q is square, 3x3, invertible matrix
    let sol:  (P: RingMatrix, Q: RingMatrix, D: RingMatrix) = try m.SmithNormalForm()
    
    var b: Matrix = Matrix(rows: 9, columns: 1, repeatedValue: 0.0)
    for i in 0..<dataBaseSpaceGroupGenerators.count
    {
      let transPrimitive: SIMD3<Double> = changeToPrimitive * translationsnew[i]
      
      let dataBaseTranslation: SIMD3<Int32>  = changeToPrimitive * dataBaseSpaceGroupGenerators[i].translation
      
      // the difference modulo the lattice as the residue nearest to zero. Wrapped into [0, 1) instead, a difference
      // of zero that the rounding of the listed translations left just below it ("0.24999" for 1/4) became 0.99999,
      // and the division by the invariant factors of the Smith normal form below turned that into a shift of 1/2 or
      // 1/3: a shift of the normaliser, so still a solution, but not the zero shift by which the setting that the
      // operations are listed in is told from the other settings of the group
      var translationDifference: SIMD3<Double> = transPrimitive - SIMD3<Double>(dataBaseTranslation) / 24.0
      translationDifference = translationDifference - rint(translationDifference)
      b[3*i,0] = translationDifference.x
      b[3*i+1,0] = translationDifference.y
      b[3*i+2,0] = translationDifference.z
    }
    
    // v (9x1) =  P (9x9) x b (9,1)
    let v: Matrix = sol.P <*> b
    
    // The system P * b = v, v = [v1,...,vn] has solutions(mod Z) if and only if vi==0 whenever di=0.
    // The entries of v are dimensionless and the precision is a distance in the units of 'metric': it is taken to the
    // largest residual of each v_k that translations within the precision leave, through the inverse lattice (a
    // displacement d of length <= precision has the fractional components |r_l| <= precision |row_l(metric^-1)|), the
    // change to the primitive basis and the rows of P. (The raw entries were compared with the precision in Angstrom;
    // the comparison of every operation below, with the metric, is the one that decides.)
    let inverseMetric: double3x3 = metric.inverse
    let fractionalBound: [Double] = [
      symmetryPrecision * sqrt(inverseMetric[0][0] * inverseMetric[0][0] + inverseMetric[1][0] * inverseMetric[1][0] + inverseMetric[2][0] * inverseMetric[2][0]),
      symmetryPrecision * sqrt(inverseMetric[0][1] * inverseMetric[0][1] + inverseMetric[1][1] * inverseMetric[1][1] + inverseMetric[2][1] * inverseMetric[2][1]),
      symmetryPrecision * sqrt(inverseMetric[0][2] * inverseMetric[0][2] + inverseMetric[1][2] * inverseMetric[1][2] + inverseMetric[2][2] * inverseMetric[2][2])]
    let primitiveColumns: [SIMD3<Double>] = [changeToPrimitive * SIMD3<Double>(1.0, 0.0, 0.0),
                                             changeToPrimitive * SIMD3<Double>(0.0, 1.0, 0.0),
                                             changeToPrimitive * SIMD3<Double>(0.0, 0.0, 1.0)]
    var primitiveBound: [Double] = [0.0, 0.0, 0.0]
    for l in 0..<3
    {
      primitiveBound[0] += abs(primitiveColumns[l].x) * fractionalBound[l]
      primitiveBound[1] += abs(primitiveColumns[l].y) * fractionalBound[l]
      primitiveBound[2] += abs(primitiveColumns[l].z) * fractionalBound[l]
    }
    func residualTolerance(_ k: Int) -> Double
    {
      var tolerance: Double = 0.0
      for j in 0..<9
      {
        tolerance += abs(Double(sol.P[k,j])) * primitiveBound[j % 3]
      }
      return tolerance
    }
    if (sol.D[0,0] == 0 && abs(v[0,0] - rint(v[0,0])) > residualTolerance(0)) ||
       (sol.D[1,1] == 0 && abs(v[1,0] - rint(v[1,0])) > residualTolerance(1)) ||
       (sol.D[2,2] == 0 && abs(v[2,0] - rint(v[2,0])) > residualTolerance(2))
    {
      return nil
    }
    for i in 3..<9
    {
      if abs(v[i,0] - rint(v[i,0])) > residualTolerance(i)
      {
        return nil
      }
    }
    
    var Dinv: Matrix = Matrix(rows: 3, columns: 9, repeatedValue: 0.0)
    for i in 0..<3
    {
      if (sol.D[i,i] != 0)
      {
        Dinv[i,i] = 1.0 / Double(sol.D[i,i])
      }
    }

    // sol.Q (3x3), T (3x9), sol.P (9x9), bm (9x1) -> (3x1)
    let cp: Matrix = (sol.Q <*> Dinv <*> sol.P) <*> b
    
    // the residue nearest to zero here as well: a shift just below zero in the primitive basis, wrapped to just below
    // one, is taken by the centring to a centring translation of the conventional basis, (1/2, 1/2, 0) for no shift
    var originShift: SIMD3<Double> = SIMD3<Double>(cp[0], cp[1], cp[2])
    originShift = originShift - rint(originShift)
    let basis: SKIntegerChangeOfBasis = SKIntegerChangeOfBasis(inverse: changeToPrimitive)
    // the shift in the basis of the given operations, and (the returned value) in the basis of the candidate setting
    let shift: SIMD3<Double> = SKSymmetryCell.fractWrapped(basis * originShift)
    let shiftInSettingBasis: SIMD3<Double> = SKSymmetryCell.fractWrapped(changeOfBasis.inverse * shift)
    
    // The generators and a consistent shift are also found in a supergroup, and a centred subgroup has the same
    // order as a primitive group with as many operations: the groups are equal only when every operation of the
    // one is an operation of the other. An operation is compared by its rotation and by where it takes a probe
    // point, modulo lattice translations; the candidate's operation m acts in the given coordinates as
    // x -> m(x + s) - s with the origin shift s.
    let probe: SIMD3<Double> = SIMD3<Double>(0.1234, 0.2345, 0.3456)
    var candidateOperations: [(rotation: SKRotationMatrix, image: SIMD3<Double>)] = []
    for operation in SKSeitzIntegerMatrix.SeitzMatrices(fullEncoding: setting.encodedSeitz)
    {
      // (the change of basis without the wrap of the translation into 24ths, which is a wrap modulo the lattice)
      let transformed: SKSeitzIntegerMatrix = changeOfBasis * operation
      candidateOperations.append((transformed.rotation, transformed * (probe + shift) - shift))
    }
    func sameOperation(_ candidate: (rotation: SKRotationMatrix, image: SIMD3<Double>), _ given: SKSeitzMatrix) -> Bool
    {
      if !(candidate.rotation == given.rotation) {return false}
      let difference: SIMD3<Double> = candidate.image - (given.rotation * probe + given.translation)
      return length(metric * (difference - rint(difference))) < symmetryPrecision
    }
    if seitzMatrices.count == order
    {
      // the full groups: every operation of the candidate is given
      for candidate in candidateOperations
      {
        if !seitzMatrices.contains(where: {sameOperation(candidate, $0)})
        {
          return nil
        }
      }
    }
    else
    {
      // the operations are given without the centring translations: every given operation is in the candidate,
      // which then is the given operations combined with its centring
      for given in seitzMatrices
      {
        if !candidateOperations.contains(where: {sameOperation($0, given)})
        {
          return nil
        }
      }
    }
    return shiftInSettingBasis
  }
  
  
  /// The origin shift and change of basis that take the given operations (in the basis of 'lattice') onto the
  /// setting numbered 'HallNumber'. The precision is a distance in 'lattice', or, with 'fractionalPrecision', a
  /// tolerance on the fractional translations (operations as listed in a file).
  public static func matchSpaceGroup(HallNumber: Int, lattice: double3x3, centering: SKSpacegroup.Centring, seitzMatrices: [SKSeitzMatrix], symmetryPrecision: Double = 1e-2, fractionalPrecision: Bool = false)  -> (origin: SIMD3<Double>, changeOfBasis: SKRotationalChangeOfBasis)?
  {
    if HallNumber < 0 || HallNumber >= SKSpacegroup.spaceGroupData.count {return nil}
    
    // the operations are in the basis of 'lattice': a precision in Angstrom is a distance in that lattice
    let metric: double3x3 = fractionalPrecision ? double3x3(1.0) : lattice
    
    func originShift(_ changeOfBasis: SKRotationalChangeOfBasis) -> SIMD3<Double>?
    {
      return (try? getOriginShift(HallNumber: HallNumber, centering: centering, changeOfBasis: changeOfBasis, seitzMatrices: seitzMatrices, metric: metric, symmetryPrecision: symmetryPrecision)) ?? nil
    }
    
    let pointGroupNumber = SKSpacegroup.spaceGroupData[HallNumber].pointGroupNumber
    switch(SKPointGroup.pointGroupData[pointGroupNumber].holohedry)
    {
    case .none:
      break
    case .triclinic:
      let identity: SKRotationalChangeOfBasis = SKRotationalChangeOfBasis(rotation: SKRotationMatrix.identity)
      if let shift: SIMD3<Double> = originShift(identity)
      {
        return (shift, identity)
      }
    case .trigonal, .hexagonal:
      // the identity, and the rotation by 180 degrees about c that takes the obverse rhombohedral setting into the
      // reverse one (operations listed in a reverse setting used to match nothing)
      let changesOfHexagonalSetting: [SKRotationalChangeOfBasis] = [
        SKRotationalChangeOfBasis(rotation: SKRotationMatrix.identity),
        SKRotationalChangeOfBasis(rotation: SKRotationMatrix([SIMD3<Int32>(-1,0,0),SIMD3<Int32>(0,-1,0),SIMD3<Int32>(0,0,1)]))]
      for changeOfBasis in changesOfHexagonalSetting
      {
        if let shift: SIMD3<Double> = originShift(changeOfBasis)
        {
          return (shift, changeOfBasis)
        }
      }
    case .tetragonal, .cubic:
      // the identity first, then the permutations of the axes, for operations listed with the principal axis along
      // a or b (which used to match nothing)
      for changeOfBasis in SKRotationalChangeOfBasis.changeOfOrthorhombicCentering
      {
        if let shift: SIMD3<Double> = originShift(changeOfBasis)
        {
          return (shift, changeOfBasis)
        }
      }
    case .monoclinic:
      var solutions: [(origin: SIMD3<Double>, changeOfBasis: SKRotationalChangeOfBasis, key: Double)] = []
      for changeOfMonoclinicCentering in SKRotationalChangeOfBasis.changeOfMonoclinicCentering
      {
        if let shift: SIMD3<Double> = originShift(changeOfMonoclinicCentering)
        {
          let cell: SKSymmetryCell = SKSymmetryCell(unitCell: lattice * changeOfMonoclinicCentering.inverseRotationMatrix)
          solutions.append((shift, changeOfMonoclinicCentering, cell.a + cell.c))
        }
      }
      // the solution with the shortest a + c; the first of those that tie
      if let best = solutions.enumerated().min(by: {($0.element.key, $0.offset) < ($1.element.key, $1.offset)})?.element
      {
        return (best.origin, best.changeOfBasis)
      }
    case .orthorhombic:
      // try six orthorhombic orientations
      var solutions: [(origin: SIMD3<Double>, changeOfBasis: SKRotationalChangeOfBasis, a: Double, b: Double)] = []
      for changeOfOrthorhombicCentering in SKRotationalChangeOfBasis.changeOfOrthorhombicCentering
      {
        if let shift: SIMD3<Double> = originShift(changeOfOrthorhombicCentering)
        {
          let cell: SKSymmetryCell = SKSymmetryCell(unitCell: lattice * changeOfOrthorhombicCentering.inverseRotationMatrix)
          solutions.append((shift, changeOfOrthorhombicCentering, cell.a, cell.b))
        }
      }
      
      // return the solution that is most like a<b<c; the first of those that tie
      if let best = solutions.enumerated().min(by: {($0.element.a, $0.element.b, $0.offset) < ($1.element.a, $1.element.b, $1.offset)})?.element
      {
        return (best.origin, best.changeOfBasis)
      }
    }
    
    return nil
  }
}
