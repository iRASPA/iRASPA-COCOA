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

  /// Preferred heteroatom coordinating donors in MOFs (O, N, S, P, Se, halogens).
  /// Carbon (Z=6) is only used as a fallback donor when a metal has fewer than 4 heteroatom ligands
  /// (e.g. cyanide/organometallic frameworks), preventing spurious carboxylate M···C bonds.
  private static let mofHeteroatomDonorAtomicNumbers: Set<Int> = [7, 8, 9, 15, 16, 17, 34, 35, 53]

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
      let z: Int = atom.asymmetricParentAtom.elementIdentifier
      let cov: Double = (z >= 0 && z < elements.count) ? elements[z].covalentRadius : 1.0
      return (stored > 0.1 && abs(stored - 1.0) > 1.0e-6) ? stored : cov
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

  /// Extracts metal coordination polyhedra (such as ZnO4 tetrahedra, CuO4/CuO5 paddlewheels, MgO5 square pyramids,
  /// FeO6/CrO6/AlO6/TiO6 octahedra, and ZrO8 square antiprisms) for MOFs and other metal-coordinated frameworks.
  ///
  /// Non-planar coordination spheres (`n >= 4`) are triangulated/faceted via an exact 3D supporting-plane convex hull
  /// that merges coplanar quad/polygonal faces; square-planar 4-coordinate sites (e.g. dehydrated Cu paddlewheels)
  /// are emitted as crisp double-sided quad plates.
  public static func computeMetalCoordinationPolyhedra(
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
    let isMetal: [Bool] = atomicNumbers.map{!nonmetals.contains($0)}
    let isHeteroDonor: [Bool] = atomicNumbers.map{mofHeteroatomDonorAtomicNumbers.contains($0)}
    let isCarbon: [Bool] = atomicNumbers.map{$0 == 6}

    let metalIndices: [Int] = (0..<atoms.count).filter{isMetal[$0]}
    let donorIndices: [Int] = (0..<atoms.count).filter{isHeteroDonor[$0]}
    guard !metalIndices.isEmpty else {return nil}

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

    let bondCriteria: [Double] = atoms.map{atom in
      let stored: Double = atom.asymmetricParentAtom.bondDistanceCriteria
      let z: Int = atom.asymmetricParentAtom.elementIdentifier
      let cov: Double = (z >= 0 && z < elements.count) ? elements[z].covalentRadius : 1.0
      return (stored > 0.1 && abs(stored - 1.0) > 1.0e-6) ? stored : cov
    }

    var heteroNeighbors: [[PeriodicNeighbor]] = Array(repeating: [], count: atoms.count)
    var seenHetero: [Set<PeriodicNeighbor>] = Array(repeating: [], count: atoms.count)
    var carbonNeighbors: [[PeriodicNeighbor]] = Array(repeating: [], count: atoms.count)
    var seenCarbon: [Set<PeriodicNeighbor>] = Array(repeating: [], count: atoms.count)

    func addMetalDonorLink(metal mIdx: Int, donor dIdx: Int, shift: SIMD3<Int32>)
    {
      let nbr: PeriodicNeighbor = PeriodicNeighbor(index: dIdx, shift: shift)
      if isHeteroDonor[dIdx]
      {
        if seenHetero[mIdx].insert(nbr).inserted {heteroNeighbors[mIdx].append(nbr)}
      }
      else if isCarbon[dIdx]
      {
        if seenCarbon[mIdx].insert(nbr).inserted {carbonNeighbors[mIdx].append(nbr)}
      }
    }

    let widths: SIMD3<Double> = cell.perpendicularWidths
    let dxRange: ClosedRange<Int32> = widths.x > 7.5 ? 0...0 : -1...1
    let dyRange: ClosedRange<Int32> = widths.y > 7.5 ? 0...0 : -1...1
    let dzRange: ClosedRange<Int32> = widths.z > 7.5 ? 0...0 : -1...1

    // 1. Collect metal–donor links from existing bonds across periodic images.
    for bond in bonds
    {
      guard let i1: Int = indexOfAtom[ObjectIdentifier(bond.atom1)],
            let i2: Int = indexOfAtom[ObjectIdentifier(bond.atom2)], i1 != i2 else {continue}
      let mIdx: Int
      let dIdx: Int
      if isMetal[i1] && (isHeteroDonor[i2] || isCarbon[i2])
      {
        mIdx = i1
        dIdx = i2
      }
      else if isMetal[i2] && (isHeteroDonor[i1] || isCarbon[i1])
      {
        mIdx = i2
        dIdx = i1
      }
      else
      {
        continue
      }

      let capDist: Double = (atomicNumbers[dIdx] == 6 || atomicNumbers[dIdx] == 7 || atomicNumbers[dIdx] == 8 || atomicNumbers[dIdx] == 9) ? 3.1 : 3.5
      let maxDist: Double = min(capDist, bondCriteria[mIdx] + bondCriteria[dIdx] + 0.50)
      let f1: SIMD3<Double> = fractionalPositions[mIdx]
      let f2: SIMD3<Double> = fractionalPositions[dIdx]
      let sep: SIMD3<Double> = f2 - f1
      let baseShift: SIMD3<Int32> = SIMD3<Int32>(Int32(-sep.x.rounded()), Int32(-sep.y.rounded()), Int32(-sep.z.rounded()))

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
              addMetalDonorLink(metal: mIdx, donor: dIdx, shift: s)
            }
          }
        }
      }
    }

    // 2. Fallback periodic search for metals with < 4 heteroatom neighbors (or when no bonds were supplied),
    // catching longer metal–O/N/S/halide bonds (e.g. Zr–O ~ 2.25 A, Ln–O ~ 2.55 A, Cu–O axial ~ 2.35 A).
    let needsFallback: [Int] = metalIndices.filter { mIdx in
      bonds.isEmpty || heteroNeighbors[mIdx].count < 4
    }
    if !needsFallback.isEmpty && !donorIndices.isEmpty
    {
      let invWidths: SIMD3<Double> = SIMD3<Double>(
        widths.x > 1.0e-6 ? 3.55 / widths.x : 1.0,
        widths.y > 1.0e-6 ? 3.55 / widths.y : 1.0,
        widths.z > 1.0e-6 ? 3.55 / widths.z : 1.0)
      for mIdx in needsFallback
      {
        let f1: SIMD3<Double> = fractionalPositions[mIdx]
        let r1: Double = bondCriteria[mIdx]
        for dIdx in donorIndices
        {
          let f2: SIMD3<Double> = fractionalPositions[dIdx]
          let sep: SIMD3<Double> = f2 - f1
          let baseShift: SIMD3<Int32> = SIMD3<Int32>(Int32(-sep.x.rounded()), Int32(-sep.y.rounded()), Int32(-sep.z.rounded()))
          let wrapped: SIMD3<Double> = sep + SIMD3<Double>(Double(baseShift.x), Double(baseShift.y), Double(baseShift.z))
          if abs(wrapped.x) > invWidths.x || abs(wrapped.y) > invWidths.y || abs(wrapped.z) > invWidths.z
          {
            continue
          }
          let capDist: Double = (atomicNumbers[dIdx] == 7 || atomicNumbers[dIdx] == 8 || atomicNumbers[dIdx] == 9) ? 3.05 : 3.5
          let margin: Double = r1 >= 1.40 ? 0.70 : 0.50
          let maxDist: Double = min(capDist, r1 + bondCriteria[dIdx] + margin)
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
                  addMetalDonorLink(metal: mIdx, donor: dIdx, shift: s)
                }
              }
            }
          }
        }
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
      let coordinationNumber: Int
      let centerFractional: SIMD3<Double>
      let faces: [Face]
      let volume: Double
      let averageBondLength: Double
      let asymmetricAtomIndices: [Int]
    }

    var rawPolyhedra: [RawPolyhedron] = []
    rawPolyhedra.reserveCapacity(metalIndices.count)

    for mIdx in metalIndices
    {
      var ligands: [PeriodicNeighbor] = heteroNeighbors[mIdx]
      if ligands.count < 4 && !carbonNeighbors[mIdx].isEmpty
      {
        ligands.append(contentsOf: carbonNeighbors[mIdx])
      }
      let coordNum: Int = ligands.count
      guard coordNum >= 4 && coordNum <= 16 else {continue}

      let rawCenterFrac: SIMD3<Double> = fractionalPositions[mIdx]
      let wrapShift: SIMD3<Double> = SIMD3<Double>(-floor(rawCenterFrac.x), -floor(rawCenterFrac.y), -floor(rawCenterFrac.z))
      let centerFrac: SIMD3<Double> = rawCenterFrac + wrapShift
      let centerCart: SIMD3<Double> = cell.convertToCartesian(centerFrac)

      var ligandFracs: [SIMD3<Double>] = []
      var ligandCarts: [SIMD3<Double>] = []
      var bondLengthSum: Double = 0.0
      var validLigands: Bool = true
      ligandFracs.reserveCapacity(coordNum)
      ligandCarts.reserveCapacity(coordNum)

      for nbr in ligands
      {
        let f: SIMD3<Double> = fractionalPositions[nbr.index]
          + SIMD3<Double>(Double(nbr.shift.x), Double(nbr.shift.y), Double(nbr.shift.z))
          + wrapShift
        let p: SIMD3<Double> = cell.convertToCartesian(f)
        let len: Double = simd_length(p - centerCart)
        guard len > 1.0e-6 else
        {
          validLigands = false
          break
        }
        ligandFracs.append(f)
        ligandCarts.append(p)
        bondLengthSum += len
      }
      guard validLigands else {continue}

      guard let hull: (faces: [Face], volume: Double) = buildConvexCoordinationHull(
              ligandCarts: ligandCarts,
              ligandFracs: ligandFracs,
              centerCart: centerCart,
              centerFrac: centerFrac,
              cell: cell) else {continue}

      var asymSet: Set<Int> = []
      if let mAsym: Int = indexOfAsymmetricAtom[ObjectIdentifier(atoms[mIdx].asymmetricParentAtom)]
      {
        asymSet.insert(mAsym)
      }
      for nbr in ligands
      {
        if let dAsym: Int = indexOfAsymmetricAtom[ObjectIdentifier(atoms[nbr.index].asymmetricParentAtom)]
        {
          asymSet.insert(dAsym)
        }
      }

      let label: String = compositionLabel(centerZ: atomicNumbers[mIdx], ligandZs: ligands.map{atomicNumbers[$0.index]})
      rawPolyhedra.append(RawPolyhedron(
        label: label,
        centerZ: atomicNumbers[mIdx],
        coordinationNumber: coordNum,
        centerFractional: centerFrac,
        faces: hull.faces,
        volume: hull.volume,
        averageBondLength: bondLengthSum / Double(coordNum),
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
          coordinationNumber: rp.coordinationNumber,
          asymmetricAtomIndices: rp.asymmetricAtomIndices
        ))
      }

      let rep: RawPolyhedron = rawPolyhedra[rawIndices[0]]
      polyhedronTypes.append(PolyhedronType(
        label: label,
        centerAtomicNumber: rep.centerZ,
        coordinationNumber: rep.coordinationNumber,
        countPerUnitCell: rawIndices.count,
        averageVolume: volSum / Double(rawIndices.count),
        averageBondLength: bondSum / Double(rawIndices.count),
        polyhedronIndices: typePolyIndices,
        asymmetricAtomIndices: typeAsymSet.sorted()
      ))
    }

    return MappedPolyhedra(polyhedronTypes: polyhedronTypes, polyhedra: polyhedra)
  }

  /// Builds outward-oriented convex hull faces for `n >= 4` ligand vertices in Cartesian space,
  /// returning faces in fractional coordinates plus the polyhedral volume (Å³).
  /// For square-planar 4-coordinate complexes (thickness < 0.45 Å), returns a double-sided quad plate.
  private static func buildConvexCoordinationHull(
    ligandCarts: [SIMD3<Double>],
    ligandFracs: [SIMD3<Double>],
    centerCart: SIMD3<Double>,
    centerFrac: SIMD3<Double>,
    cell: SKCell) -> (faces: [Face], volume: Double)?
  {
    let n: Int = ligandCarts.count
    guard n >= 4 else {return nil}

    var centroid: SIMD3<Double> = .zero
    for p in ligandCarts {centroid += p}
    centroid /= Double(n)

    // Measure out-of-plane thickness using the largest-area triangle normal.
    var bestNormal: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 1.0)
    var bestArea: Double = 0.0
    for i in 0..<(n - 2)
    {
      for j in (i + 1)..<(n - 1)
      {
        for k in (j + 1)..<n
        {
          let crossVec: SIMD3<Double> = simd_cross(ligandCarts[j] - ligandCarts[i], ligandCarts[k] - ligandCarts[i])
          let area: Double = simd_length(crossVec)
          if area > bestArea
          {
            bestArea = area
            bestNormal = crossVec / area
          }
        }
      }
    }
    guard bestArea > 1.0e-4 else {return nil}

    var minProj: Double = Double.greatestFiniteMagnitude
    var maxProj: Double = -Double.greatestFiniteMagnitude
    for p in ligandCarts
    {
      let proj: Double = simd_dot(p - centroid, bestNormal)
      minProj = min(minProj, proj)
      maxProj = max(maxProj, proj)
    }
    let thickness: Double = maxProj - minProj

    // Square-planar 4-coordinate site (e.g. dehydrated Cu2(COO)4 paddlewheel): emit a thin double-sided quad plate.
    if n == 4 && thickness < 0.45
    {
      let refDir: SIMD3<Double> = ligandCarts[0] - centroid
      let uRaw: SIMD3<Double> = refDir - simd_dot(refDir, bestNormal) * bestNormal
      let uLen: Double = simd_length(uRaw)
      guard uLen > 1.0e-5 else {return nil}
      let u: SIMD3<Double> = uRaw / uLen
      let v: SIMD3<Double> = simd_cross(bestNormal, u)

      let ordered: [Int] = (0..<4).sorted { a, b in
        let da: SIMD3<Double> = ligandCarts[a] - centroid
        let db: SIMD3<Double> = ligandCarts[b] - centroid
        return atan2(simd_dot(da, v), simd_dot(da, u)) < atan2(simd_dot(db, v), simd_dot(db, u))
      }
      let offsetFrac: SIMD3<Double> = cell.convertToFractional(centerCart + bestNormal * 0.035) - centerFrac
      let topFace: [SIMD3<Double>] = ordered.map{ligandFracs[$0] + offsetFrac}
      let bottomFace: [SIMD3<Double>] = ordered.reversed().map{ligandFracs[$0] - offsetFrac}
      return ([Face(fractionalVertices: topFace), Face(fractionalVertices: bottomFace)], 0.0)
    }

    guard thickness >= 0.45 else {return nil}

    // Exact 3D supporting-plane convex hull (merges coplanar quad/polygonal faces within planeEps).
    let planeEps: Double = 0.08
    var seenFaces: Set<[Int]> = []
    var faces: [Face] = []
    var volume6: Double = 0.0

    for i in 0..<(n - 2)
    {
      for j in (i + 1)..<(n - 1)
      {
        for k in (j + 1)..<n
        {
          let rawNormal: SIMD3<Double> = simd_cross(ligandCarts[j] - ligandCarts[i], ligandCarts[k] - ligandCarts[i])
          let nLen: Double = simd_length(rawNormal)
          guard nLen > 1.0e-5 else {continue}
          var normal: SIMD3<Double> = rawNormal / nLen
          var side: Double = simd_dot(normal, ligandCarts[i] - centroid)
          if side < 0.0
          {
            normal = -normal
            side = -side
          }
          guard side > 1.0e-5 else {continue}

          var isSupporting: Bool = true
          var onPlane: [Int] = []
          onPlane.reserveCapacity(4)
          for m in 0..<n
          {
            let d: Double = simd_dot(normal, ligandCarts[m] - ligandCarts[i])
            if d > planeEps
            {
              isSupporting = false
              break
            }
            if abs(d) <= planeEps
            {
              onPlane.append(m)
            }
          }
          guard isSupporting, onPlane.count >= 3 else {continue}

          let key: [Int] = onPlane.sorted()
          guard seenFaces.insert(key).inserted else {continue}

          var faceCenter: SIMD3<Double> = .zero
          for idx in key {faceCenter += ligandCarts[idx]}
          faceCenter /= Double(key.count)

          let firstRel: SIMD3<Double> = ligandCarts[key[0]] - faceCenter
          let uRaw: SIMD3<Double> = firstRel - simd_dot(firstRel, normal) * normal
          let uLen: Double = simd_length(uRaw)
          guard uLen > 1.0e-5 else {continue}
          let u: SIMD3<Double> = uRaw / uLen
          let v: SIMD3<Double> = simd_cross(normal, u)

          let ordered: [Int] = key.sorted { a, b in
            let da: SIMD3<Double> = ligandCarts[a] - faceCenter
            let db: SIMD3<Double> = ligandCarts[b] - faceCenter
            return atan2(simd_dot(da, v), simd_dot(da, u)) < atan2(simd_dot(db, v), simd_dot(db, u))
          }

          let v0: SIMD3<Double> = ligandCarts[ordered[0]] - centroid
          for t in 1..<(ordered.count - 1)
          {
            let va: SIMD3<Double> = ligandCarts[ordered[t]] - centroid
            let vb: SIMD3<Double> = ligandCarts[ordered[t + 1]] - centroid
            volume6 += abs(simd_dot(v0, simd_cross(va, vb)))
          }
          faces.append(Face(fractionalVertices: ordered.map{ligandFracs[$0]}))
        }
      }
    }

    guard faces.count >= 4 else {return nil}
    return (faces, volume6 / 6.0)
  }
}
