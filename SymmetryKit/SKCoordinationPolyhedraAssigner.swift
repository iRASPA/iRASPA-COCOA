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

/// Builds local coordination polyhedra (such as BX6 octahedra in perovskites) in periodic fractional coordinates
/// together with asymmetric-atom mappings for 3D rendering and strip selection.
public enum SKCoordinationPolyhedraAssigner
{
  /// One polygonal face of a coordination polyhedron, oriented CCW when viewed from outside (outward normal).
  public struct Face
  {
    /// Unwrapped periodic fractional coordinates of the face vertices.
    public let fractionalVertices: [SIMD3<Double>]

    public init(fractionalVertices: [SIMD3<Double>])
    {
      self.fractionalVertices = fractionalVertices
    }
  }

  /// One coordination polyhedron instance centered in the unit cell [0, 1)^3.
  public struct Polyhedron
  {
    /// Chemical composition label, e.g. "TiO6", "PbI6", "FeO6".
    public let label: String
    /// Index into `MappedPolyhedra.polyhedronTypes`.
    public let polyhedronTypeIndex: Int
    /// Fractional coordinate of the central atom wrapped into [0, 1)^3.
    public let centerFractional: SIMD3<Double>
    /// Outward-oriented faces bounding the coordination polyhedron.
    public let faces: [Face]
    /// Polyhedral volume (Angstrom^3).
    public let volume: Double
    /// Mean center-to-ligand bond length (Angstrom).
    public let averageBondLength: Double
    /// Coordination number (number of ligand vertices, e.g. 6 for an octahedron).
    public let coordinationNumber: Int
    /// Sorted indices into the caller's `asymmetricAtoms` array (central atom + coordinated ligands).
    public let asymmetricAtomIndices: [Int]
  }

  /// One distinct coordination polyhedron class grouped by composition (e.g. "TiO6", or "FeO6" and "MoO6").
  public struct PolyhedronType
  {
    public let label: String
    public let centerAtomicNumber: Int
    public let coordinationNumber: Int
    public let countPerUnitCell: Int
    public let averageVolume: Double
    public let averageBondLength: Double
    /// Indices into `MappedPolyhedra.polyhedra`.
    public let polyhedronIndices: [Int]
    /// Sorted indices into the caller's `asymmetricAtoms` across all instances of this type.
    public let asymmetricAtomIndices: [Int]
  }

  /// Complete set of coordination polyhedra in a unit cell, ready for 3D mesh generation and strip UI.
  public struct MappedPolyhedra
  {
    public let polyhedronTypes: [PolyhedronType]
    public let polyhedra: [Polyhedron]
  }

  /// Perovskite X-site anions: oxygen, halogens, and chalcogens (for chalcogenide perovskites such as BaZrS3).
  private static let perovskiteAnionAtomicNumbers: Set<Int> = [8, 9, 16, 17, 34, 35, 53]

  /// All 15 perfect matchings of 6 indices into 3 opposite (trans) pairs.
  private static let octahedralPairings: [[(Int, Int)]] = [
    [(0, 1), (2, 3), (4, 5)],
    [(0, 1), (2, 4), (3, 5)],
    [(0, 1), (2, 5), (3, 4)],
    [(0, 2), (1, 3), (4, 5)],
    [(0, 2), (1, 4), (3, 5)],
    [(0, 2), (1, 5), (3, 4)],
    [(0, 3), (1, 2), (4, 5)],
    [(0, 3), (1, 4), (2, 5)],
    [(0, 3), (1, 5), (2, 4)],
    [(0, 4), (1, 2), (3, 5)],
    [(0, 4), (1, 3), (2, 5)],
    [(0, 4), (1, 5), (2, 3)],
    [(0, 5), (1, 2), (3, 4)],
    [(0, 5), (1, 3), (2, 4)],
    [(0, 5), (1, 4), (2, 3)]
  ]

  /// Extracts corner-, edge-, or face-sharing BX6 coordination octahedra of a perovskite crystal.
  ///
  /// Each metal atom coordinated to 6 X-site anions (O, F, Cl, Br, I, S, Se) whose anions each bridge at most
  /// 2 octahedral B-sites is triangulated into its 8 outward-oriented octahedral faces by finding the optimal
  /// 3 trans-ligand axes.
  public static func computePerovskiteOctahedra(
    from asymmetricAtoms: [SKAsymmetricAtom],
    cell: SKCell,
    bonds: [SKBondNode],
    coordinates: SKBuildingBlockAssigner.Coordinates = .fractional) -> MappedPolyhedra?
  {
    if case .nonPeriodic = coordinates {return nil}
    let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
    guard !atoms.isEmpty else {return nil}

    var indexOfAsymmetricAtom: [ObjectIdentifier: Int] = [:]
    indexOfAsymmetricAtom.reserveCapacity(asymmetricAtoms.count)
    for (index, atom) in asymmetricAtoms.enumerated()
    {
      indexOfAsymmetricAtom[ObjectIdentifier(atom)] = index
    }

    var indexOfAtom: [ObjectIdentifier: Int] = [:]
    indexOfAtom.reserveCapacity(atoms.count)
    for (index, atom) in atoms.enumerated()
    {
      indexOfAtom[ObjectIdentifier(atom)] = index
    }

    struct PeriodicNeighbor: Hashable
    {
      let index: Int
      let shift: SIMD3<Int32>
    }

    let atomicNumbers: [Int] = atoms.map{$0.asymmetricParentAtom.elementIdentifier}
    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    let nonmetals: Set<Int> = SKBondGraph.nonmetalAtomicNumbers
    let isAnion: [Bool] = atomicNumbers.map{perovskiteAnionAtomicNumbers.contains($0)}
    let fractionalPositions: [SIMD3<Double>] = atoms.map{atom in
      switch coordinates
      {
      case .fractional:
        return atom.position
      case let .cartesian(c):
        return c.convertToFractional(atom.position)
      case .nonPeriodic:
        return atom.position
      }
    }

    // Build all periodic metal–anion neighbors across (-1...1)^3 so primitive 1-octahedron-wide cells
    // (e.g. cubic Pm-3m SrTiO3 or tetragonal P4mm BaTiO3, where one O copy sits at both +0.5 and -0.5)
    // and longer halide bonds (e.g. Pb–I ~ 3.15 A) find all 6 ligands reliably.
    let bondCriteria: [Double] = atoms.map{atom in
      let stored: Double = atom.asymmetricParentAtom.bondDistanceCriteria
      if stored > 0.1 {return stored}
      let z: Int = atom.asymmetricParentAtom.elementIdentifier
      return (z >= 0 && z < elements.count) ? elements[z].covalentRadius : 1.0
    }

    var rawNeighbors: [[PeriodicNeighbor]] = Array(repeating: [], count: atoms.count)
    var seenNeighbors: [Set<PeriodicNeighbor>] = Array(repeating: [], count: atoms.count)

    func addPeriodicLink(_ i1: Int, _ i2: Int, _ shift: SIMD3<Int32>)
    {
      let n12: PeriodicNeighbor = PeriodicNeighbor(index: i2, shift: shift)
      if seenNeighbors[i1].insert(n12).inserted
      {
        rawNeighbors[i1].append(n12)
      }
      let n21: PeriodicNeighbor = PeriodicNeighbor(index: i1, shift: SIMD3<Int32>(0, 0, 0) &- shift)
      if seenNeighbors[i2].insert(n21).inserted
      {
        rawNeighbors[i2].append(n21)
      }
    }

    let metalIndices: [Int] = (0..<atoms.count).filter{!nonmetals.contains(atomicNumbers[$0])}
    let anionIndices: [Int] = (0..<atoms.count).filter{isAnion[$0]}
    guard !metalIndices.isEmpty, !anionIndices.isEmpty else {return nil}

    let widths: SIMD3<Double> = cell.perpendicularWidths
    let dxRange: ClosedRange<Int32> = widths.x > 7.5 ? 0...0 : -1...1
    let dyRange: ClosedRange<Int32> = widths.y > 7.5 ? 0...0 : -1...1
    let dzRange: ClosedRange<Int32> = widths.z > 7.5 ? 0...0 : -1...1

    // First expand every existing metal–anion bond across periodic images within bond cutoff
    // (handles primitive 1-octahedron cells where the same anion copy bridges opposite sides of a B-site).
    for bond in bonds
    {
      guard let i1: Int = indexOfAtom[ObjectIdentifier(bond.atom1)],
            let i2: Int = indexOfAtom[ObjectIdentifier(bond.atom2)], i1 != i2 else {continue}
      guard (isAnion[i1] && !nonmetals.contains(atomicNumbers[i2])) || (isAnion[i2] && !nonmetals.contains(atomicNumbers[i1])) else {continue}
      let maxDist: Double = min(3.6, bondCriteria[i1] + bondCriteria[i2] + 0.55)
      let f1: SIMD3<Double> = fractionalPositions[i1]
      let f2: SIMD3<Double> = fractionalPositions[i2]
      let sep: SIMD3<Double> = f2 - f1
      let baseShift: SIMD3<Int32> = SIMD3<Int32>(
        Int32(-sep.x.rounded()),
        Int32(-sep.y.rounded()),
        Int32(-sep.z.rounded()))
      for dx: Int32 in dxRange
      {
        for dy: Int32 in dyRange
        {
          for dz: Int32 in dzRange
          {
            let s: SIMD3<Int32> = baseShift &+ SIMD3<Int32>(dx, dy, dz)
            let df: SIMD3<Double> = sep + SIMD3<Double>(Double(s.x), Double(s.y), Double(s.z))
            let dist: Double = simd_length(cell.convertToCartesian(df))
            if dist > 0.5 && dist <= maxDist
            {
              addPeriodicLink(i1, i2, s)
            }
          }
        }
      }
    }

    // Fallback periodic metal–anion search only when bonds might have missed longer B–X pairs
    // (e.g. halide perovskites such as Pb–I ~ 3.15 A exceeding SKBondSearch's 3.0 A cutoff,
    // or when the caller passed no bonds).
    let maxAnionRadius: Double = anionIndices.reduce(0.0) { max($0, bondCriteria[$1]) }
    let needsFallbackSearch: [Int] = metalIndices.filter { mIdx in
      rawNeighbors[mIdx].count < 6 && (bonds.isEmpty || bondCriteria[mIdx] + maxAnionRadius + 0.55 > 2.95)
    }
    if !needsFallbackSearch.isEmpty
    {
      let invWidths: SIMD3<Double> = SIMD3<Double>(
        widths.x > 1.0e-6 ? 3.65 / widths.x : 1.0,
        widths.y > 1.0e-6 ? 3.65 / widths.y : 1.0,
        widths.z > 1.0e-6 ? 3.65 / widths.z : 1.0)
      for mIdx in needsFallbackSearch
      {
        let f1: SIMD3<Double> = fractionalPositions[mIdx]
        let r1: Double = bondCriteria[mIdx]
        for xIdx in anionIndices
        {
          let f2: SIMD3<Double> = fractionalPositions[xIdx]
          let sep: SIMD3<Double> = f2 - f1
          let baseShift: SIMD3<Int32> = SIMD3<Int32>(
            Int32(-sep.x.rounded()),
            Int32(-sep.y.rounded()),
            Int32(-sep.z.rounded()))
          let wrapped: SIMD3<Double> = sep + SIMD3<Double>(Double(baseShift.x), Double(baseShift.y), Double(baseShift.z))
          if abs(wrapped.x) > invWidths.x || abs(wrapped.y) > invWidths.y || abs(wrapped.z) > invWidths.z
          {
            continue
          }
          let maxDist: Double = min(3.6, r1 + bondCriteria[xIdx] + 0.55)
          for dx: Int32 in dxRange
          {
            for dy: Int32 in dyRange
            {
              for dz: Int32 in dzRange
              {
                let s: SIMD3<Int32> = baseShift &+ SIMD3<Int32>(dx, dy, dz)
                let df: SIMD3<Double> = sep + SIMD3<Double>(Double(s.x), Double(s.y), Double(s.z))
                let dist: Double = simd_length(cell.convertToCartesian(df))
                if dist > 0.5 && dist <= maxDist
                {
                  addPeriodicLink(mIdx, xIdx, s)
                }
              }
            }
          }
        }
      }
    }

    // Identify octahedral B-site metals: 6 periodic X-site anion neighbors.
    var isOctahedralB: [Bool] = Array(repeating: false, count: atoms.count)
    var anionNeighborsOfB: [[PeriodicNeighbor]] = Array(repeating: [], count: atoms.count)
    for i in metalIndices
    {
      let xNbrs: [PeriodicNeighbor] = rawNeighbors[i].filter{isAnion[$0.index]}
      if xNbrs.count == 6
      {
        isOctahedralB[i] = true
        anionNeighborsOfB[i] = xNbrs
      }
    }
    guard isOctahedralB.contains(true) else {return nil}

    // Perovskite octahedra share anions between at most 2 periodic B-sites (rejects rocksalt/fluorite/dense oxides).
    for i in anionIndices
    {
      let bCount: Int = rawNeighbors[i].filter{isOctahedralB[$0.index]}.count
      if bCount > 2
      {
        return nil
      }
    }

    func symbol(for atomicNumber: Int) -> String
    {
      return (atomicNumber >= 0 && atomicNumber < elements.count) ? elements[atomicNumber].chemicalSymbol : "?"
    }

    func compositionLabel(centerZ: Int, ligandZs: [Int]) -> String
    {
      var counts: [String: Int] = [:]
      for z in ligandZs
      {
        counts[symbol(for: z), default: 0] += 1
      }
      let ligandPart: String = counts.keys.sorted().map{sym in
        let n: Int = counts[sym] ?? 0
        return n == 1 ? sym : "\(sym)\(n)"
      }.joined()
      return "\(symbol(for: centerZ))\(ligandPart)"
    }

    struct RawPolyhedron
    {
      let label: String
      let centerZ: Int
      let centerFractional: SIMD3<Double>
      let faces: [Face]
      let volume: Double
      let averageBondLength: Double
      let asymmetricAtomIndices: [Int]
    }

    var rawPolyhedra: [RawPolyhedron] = []
    for bIndex in 0..<atoms.count where isOctahedralB[bIndex]
    {
      let xNbrs: [PeriodicNeighbor] = anionNeighborsOfB[bIndex]
      let rawCenterFrac: SIMD3<Double> = fractionalPositions[bIndex]
      let wrapShift: SIMD3<Double> = SIMD3<Double>(-floor(rawCenterFrac.x), -floor(rawCenterFrac.y), -floor(rawCenterFrac.z))
      let centerFrac: SIMD3<Double> = rawCenterFrac + wrapShift
      let centerCart: SIMD3<Double> = cell.convertToCartesian(centerFrac)

      var ligandFracs: [SIMD3<Double>] = []
      var ligandCarts: [SIMD3<Double>] = []
      var unitDirs: [SIMD3<Double>] = []
      var bondLengthSum: Double = 0.0
      var validLigands: Bool = true
      ligandFracs.reserveCapacity(6)
      ligandCarts.reserveCapacity(6)
      unitDirs.reserveCapacity(6)

      for nbr in xNbrs
      {
        let f: SIMD3<Double> = fractionalPositions[nbr.index]
          + SIMD3<Double>(Double(nbr.shift.x), Double(nbr.shift.y), Double(nbr.shift.z))
          + wrapShift
        let p: SIMD3<Double> = cell.convertToCartesian(f)
        let d: SIMD3<Double> = p - centerCart
        let len: Double = simd_length(d)
        guard len > 1.0e-6 else
        {
          validLigands = false
          break
        }
        ligandFracs.append(f)
        ligandCarts.append(p)
        unitDirs.append(d / len)
        bondLengthSum += len
      }
      guard validLigands else {continue}

      // Find the globally optimal 3 trans-ligand pairs minimizing sum of opposite dot products.
      var bestPairing: [(Int, Int)] = octahedralPairings[0]
      var bestScore: Double = Double.greatestFiniteMagnitude
      for pairing in octahedralPairings
      {
        let score: Double = simd_dot(unitDirs[pairing[0].0], unitDirs[pairing[0].1])
          + simd_dot(unitDirs[pairing[1].0], unitDirs[pairing[1].1])
          + simd_dot(unitDirs[pairing[2].0], unitDirs[pairing[2].1])
        if score < bestScore
        {
          bestScore = score
          bestPairing = pairing
        }
      }

      // Every trans pair should be roughly opposite (angle > ~105 deg), rejecting flat or trigonal-prismatic clusters.
      let allTransOpposite: Bool = bestPairing.allSatisfy{simd_dot(unitDirs[$0.0], unitDirs[$0.1]) < -0.25}
      guard allTransOpposite else {continue}

      let axis0: [Int] = [bestPairing[0].0, bestPairing[0].1]
      let axis1: [Int] = [bestPairing[1].0, bestPairing[1].1]
      let axis2: [Int] = [bestPairing[2].0, bestPairing[2].1]

      var faces: [Face] = []
      faces.reserveCapacity(8)
      var volume6: Double = 0.0

      for i0 in axis0
      {
        for i1 in axis1
        {
          for i2 in axis2
          {
            let v0: SIMD3<Double> = ligandCarts[i0]
            var v1: SIMD3<Double> = ligandCarts[i1]
            var v2: SIMD3<Double> = ligandCarts[i2]
            var f1: SIMD3<Double> = ligandFracs[i1]
            var f2: SIMD3<Double> = ligandFracs[i2]
            let f0: SIMD3<Double> = ligandFracs[i0]

            let faceCenter: SIMD3<Double> = (v0 + v1 + v2) / 3.0
            let normal: SIMD3<Double> = simd_cross(v1 - v0, v2 - v0)
            if simd_dot(normal, faceCenter - centerCart) < 0.0
            {
              swap(&v1, &v2)
              swap(&f1, &f2)
            }
            volume6 += abs(simd_dot(v0 - centerCart, simd_cross(v1 - centerCart, v2 - centerCart)))
            faces.append(Face(fractionalVertices: [f0, f1, f2]))
          }
        }
      }

      var asymSet: Set<Int> = []
      if let bAsym: Int = indexOfAsymmetricAtom[ObjectIdentifier(atoms[bIndex].asymmetricParentAtom)]
      {
        asymSet.insert(bAsym)
      }
      for nbr in xNbrs
      {
        if let xAsym: Int = indexOfAsymmetricAtom[ObjectIdentifier(atoms[nbr.index].asymmetricParentAtom)]
        {
          asymSet.insert(xAsym)
        }
      }

      let label: String = compositionLabel(centerZ: atomicNumbers[bIndex], ligandZs: xNbrs.map{atomicNumbers[$0.index]})
      rawPolyhedra.append(RawPolyhedron(
        label: label,
        centerZ: atomicNumbers[bIndex],
        centerFractional: centerFrac,
        faces: faces,
        volume: volume6 / 6.0,
        averageBondLength: bondLengthSum / 6.0,
        asymmetricAtomIndices: asymSet.sorted()
      ))
    }

    guard !rawPolyhedra.isEmpty else {return nil}

    let grouped: [String: [Int]] = Dictionary(grouping: rawPolyhedra.indices, by: {rawPolyhedra[$0].label})
    let sortedLabels: [String] = grouped.keys.sorted()

    var polyhedra: [Polyhedron] = []
    polyhedra.reserveCapacity(rawPolyhedra.count)
    var polyhedronTypes: [PolyhedronType] = []
    polyhedronTypes.reserveCapacity(sortedLabels.count)

    for (typeIdx, label) in sortedLabels.enumerated()
    {
      let rawIndices: [Int] = grouped[label] ?? []
      var typePolyIndices: [Int] = []
      typePolyIndices.reserveCapacity(rawIndices.count)
      var typeAsymSet: Set<Int> = []
      var volSum: Double = 0.0
      var bondSum: Double = 0.0

      for rawIdx in rawIndices
      {
        let rp: RawPolyhedron = rawPolyhedra[rawIdx]
        let pIdx: Int = polyhedra.count
        typePolyIndices.append(pIdx)
        volSum += rp.volume
        bondSum += rp.averageBondLength
        typeAsymSet.formUnion(rp.asymmetricAtomIndices)

        polyhedra.append(Polyhedron(
          label: rp.label,
          polyhedronTypeIndex: typeIdx,
          centerFractional: rp.centerFractional,
          faces: rp.faces,
          volume: rp.volume,
          averageBondLength: rp.averageBondLength,
          coordinationNumber: 6,
          asymmetricAtomIndices: rp.asymmetricAtomIndices
        ))
      }

      let rep: RawPolyhedron = rawPolyhedra[rawIndices[0]]
      polyhedronTypes.append(PolyhedronType(
        label: label,
        centerAtomicNumber: rep.centerZ,
        coordinationNumber: 6,
        countPerUnitCell: rawIndices.count,
        averageVolume: volSum / Double(rawIndices.count),
        averageBondLength: bondSum / Double(rawIndices.count),
        polyhedronIndices: typePolyIndices,
        asymmetricAtomIndices: typeAsymSet.sorted()
      ))
    }

    return MappedPolyhedra(polyhedronTypes: polyhedronTypes, polyhedra: polyhedra)
  }
}
