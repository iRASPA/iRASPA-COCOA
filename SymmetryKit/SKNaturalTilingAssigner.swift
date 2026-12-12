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

// Computes the space-filling 3-periodic natural tiling (Blatov, Delgado-Friedrichs, O'Keeffe & Proserpio,
// Acta Cryst. A 63, 418-425, 2007) for any 3- or 4-connected periodic zeolite/zeotype net, completely template-free.
//
// Algorithm overview:
//   1. Branch-mask BFS from each T-atom enumerates candidate antipodally shortest rings (lazily extending beyond
//      12-rings to 14-, 18-, and 20-rings only when an extra-large-pore channel remains open).
//   2. Two-stage GF(2) cycle-space elimination (with O(L) shared-edge fast rejection) filters candidates down to
//      strong rings — cycles that cannot be expressed as a Z2-sum of strictly shorter cycles.
//   3. Orbit-aware 3D ring-intersection filtering (Blatov Rule 4): smaller rings defeat intersecting larger rings;
//      self-intersecting symmetry orbits are removed before cross-orbit equal-size conflicts.
//   4. Cyclic dihedral-angle sorting around every periodic edge followed by oriented half-face shell traversal
//      constructs every closed polyhedral tile (Euler characteristic chi = V - E + F = 2) and the periodic dual graph
//      connecting adjacent tiles across their shared window faces.

public enum SKNaturalTilingAssigner
{
  public typealias Link = SKSecondaryBuildingUnitAssigner.Link

  /// A T-atom vertex in a specific periodic unit cell
  public struct Site: Hashable
  {
    public let vertex: Int
    public let cell: SIMD3<Int32>

    public init(vertex: Int, cell: SIMD3<Int32>)
    {
      self.vertex = vertex
      self.cell = cell
    }

    func shifted(_ delta: SIMD3<Int32>) -> Site
    {
      return Site(vertex: vertex, cell: cell &+ delta)
    }

    func precedes(_ other: Site) -> Bool
    {
      if vertex != other.vertex {return vertex < other.vertex}
      if cell.x != other.cell.x {return cell.x < other.cell.x}
      if cell.y != other.cell.y {return cell.y < other.cell.y}
      return cell.z < other.cell.z
    }
  }

  /// One polygonal face (ring window) of a natural tile, oriented outward from the tile interior
  public struct Face
  {
    public let sites: [Site]
    public let vertices: [Int]
    public let size: Int
    public let centerCartesian: SIMD3<Double>
  }

  /// One space-filling polyhedral cage/cavity instance centered in the unit cell [0, 1)^3
  public struct Tile
  {
    /// standard face symbol, e.g. "[4^3.5^12.6.8^3]" or "[4^6.6^8]"
    public let faceSymbol: String
    /// index into `NaturalTiling.tileTypes`
    public let tileTypeIndex: Int
    /// unique unwrapped periodic T-atom sites forming this tile
    public let sites: [Site]
    /// unit-cell T-atom vertex indices participating in this tile
    public let vertices: [Int]
    /// outward-oriented polygonal faces bounding this tile
    public let faces: [Face]
    /// centroid in fractional coordinates wrapped into [0, 1)^3
    public let centerFractional: SIMD3<Double>
    /// centroid in Cartesian coordinates (Angstrom)
    public let centerCartesian: SIMD3<Double>
    /// polyhedral volume computed from the triangulated face shell (Angstrom^3)
    public let volume: Double
  }

  /// One distinct topological tile type in the natural tiling
  public struct TileType
  {
    /// standard face symbol, e.g. "[4^3.5^6.6]"
    public let faceSymbol: String
    /// well-known IZA CBU/tile code if recognized from its face symbol (e.g. "ddr", "mtn", "sod", "t-fau"), or nil
    public let knownCode: String?
    /// ring-size -> face count dictionary, e.g. [4: 3, 5: 6, 6: 1]
    public let faceCounts: [Int: Int]
    public let vertexCount: Int
    public let edgeCount: Int
    public let faceCount: Int
    /// number of tiles of this type per unit cell
    public let countPerUnitCell: Int
    /// mean polyhedral volume across instances of this type (Angstrom^3)
    public let averageVolume: Double
    /// indices into `NaturalTiling.tiles`
    public let tileIndices: [Int]
  }

  /// An edge of the periodic dual graph: two adjacent tiles sharing a ring window
  public struct DualEdge
  {
    public let tile1: Int
    public let tile2: Int
    /// lattice shift from tile1 to tile2
    public let shift: SIMD3<Int32>
    /// ring size of the shared window face
    public let windowSize: Int
  }

  /// Complete space-filling 3-periodic natural tiling of a zeolite net
  public struct NaturalTiling
  {
    public let tileTypes: [TileType]
    public let tiles: [Tile]
    public let dualEdges: [DualEdge]
    /// reduced IZA/Blatov tiling signature, e.g. "2[4^3.5^6.6] + 3[5^12] + 2[4^3.5^12.6.8^3]"
    public let signature: String
    public let totalVertices: Int
    public let totalEdges: Int
    public let totalFaces: Int
    /// true when every tile has Euler characteristic chi = 2 and the 3-torus balance V - E + F - T = 0 holds
    public let isSpaceFilling: Bool
    /// topological transitivity [p, q, r, s] = (vertex classes, edge classes, face orbits, tile types)
    public let transitivity: SIMD4<Int>
  }

  // MARK: Well-known IZA CBU / Natural Tile Labels (convenience display metadata only)
  // ==================================================================================

  private static let knownCodeByFaceSymbol: [String: String] = [
    "[3^2.4^3]": "d3r",
    "[4^3]": "t-nat",
    "[4^6]": "d4r",
    "[5^4]": "mor",
    "[3.4^3.5^3]": "mei",
    "[4^2.5^4]": "bre",
    "[4^5.5^2]": "d5r",
    "[6^4]": "jbw",
    "[6^5]": "afi",
    "[4^6.6^2]": "d6r",
    "[4^4.5^4]": "rth",
    "[4.5^6]": "stf",
    "[4^2.6^2.8^2]": "abw",
    "[4^6.6^3]": "bph",
    "[5^8]": "mfi",
    "[4^2.5^4.6^2]": "mtw",
    "[4^3.5^6]": "sgt",
    "[4.5^8]": "non",
    "[4^4.6^2.8^2]": "afr",
    "[4^6.6^4]": "aww",
    "[4^8.8^2]": "d8r",
    "[4^3.5^6.6]": "ddr",
    "[4^3.5^12.6.8^3]": "t-ddr",
    "[5^4.6^4]": "imf",
    "[4^4.5^4.6^2]": "rte",
    "[4^6.6^5]": "can",
    "[4^6.8^4]": "gis",
    "[5^12]": "mtn",
    "[5^12.6^2]": "t-mep",
    "[5^12.6^4]": "t-mtn",
    "[5^12.6^8]": "doh",
    "[4^8.6^4.8^2]": "atn",
    "[4^9.6^2.8^3]": "gme",
    "[3^8.8^6]": "obw",
    "[4^7.8^5]": "phi",
    "[4^6.6^8]": "sod",
    "[4^4.5^6.6^5.8]": "rut",
    "[4^9.6^5.8^3]": "lev",
    "[4^6.6^11]": "los",
    "[4^6.6^2.8^6]": "mwf",
    "[4^6.6^12]": "ast",
    "[4^8.6^8.8^2]": "clo",
    "[4^12.8^6]": "pau",
    "[4^12.6^2.8^6]": "cha",
    "[4^9.6^8.8^3]": "eab",
    "[4^12.6^5.8^6]": "eri",
    "[4^6.6^17]": "lio",
    "[4^15.6^2.8^9]": "aft",
    "[4^18.8^6.12^2]": "afy",
    "[4^12.6^8.8^6]": "lta",
    "[4^18.6^4.12^4]": "t-fau",
    "[4^48.6^32.20^6]": "t-clo"
  ]

  /// Elements on the tetrahedral sites of zeolites and zeotypes
  private static let tetrahedralAtomicNumbers: Set<Int> = [4, 5, 12, 13, 14, 15, 22, 25, 26, 27, 30, 31, 32, 33]

  // MARK: Internal Periodic Graph Types
  // ===================================

  private struct Neighbor
  {
    let vertex: Int
    let shift: SIMD3<Int32>
  }

  private struct UndirectedEdge: Hashable
  {
    let a: Site
    let b: Site

    init(_ p: Site, _ q: Site)
    {
      if p.precedes(q) {self.a = p; self.b = q}
      else {self.a = q; self.b = p}
    }
  }

  /// Periodic undirected edge shifted so its lexicographically smaller endpoint sits at cell (0, 0, 0)
  private struct CanonicalEdge: Hashable
  {
    let aVertex: Int32
    let bVertex: Int32
    let shift: SIMD3<Int32>
  }

  private struct PeriodicNet
  {
    let numberOfVertices: Int
    let fractionalPositions: [SIMD3<Double>]
    let cell: SKCell
    let neighbors: [[Neighbor]]

    func cartesian(_ site: Site) -> SIMD3<Double>
    {
      let frac: SIMD3<Double> = fractionalPositions[site.vertex] + SIMD3<Double>(Double(site.cell.x), Double(site.cell.y), Double(site.cell.z))
      return cell.convertToCartesian(frac)
    }
  }

  private static func canonicalEdge(_ s1: Site, _ s2: Site) -> (edge: CanonicalEdge, origin: SIMD3<Int32>, forward: Bool)
  {
    if s1.precedes(s2)
    {
      return (CanonicalEdge(aVertex: Int32(s1.vertex), bVertex: Int32(s2.vertex), shift: s2.cell &- s1.cell), s1.cell, true)
    }
    else
    {
      return (CanonicalEdge(aVertex: Int32(s2.vertex), bVertex: Int32(s1.vertex), shift: s1.cell &- s2.cell), s2.cell, false)
    }
  }

  private static func canonicalizeRing(_ ring: [Site]) -> (sites: [Site], key: [Int32])
  {
    let count: Int = ring.count
    var bestIndex: Int = 0
    for i in 1..<count
    {
      if ring[i].precedes(ring[bestIndex]) {bestIndex = i}
    }
    let origin: SIMD3<Int32> = ring[bestIndex].cell
    let negOrigin: SIMD3<Int32> = SIMD3<Int32>(0, 0, 0) &- origin
    let forward: [Site] = (0..<count).map{ring[(bestIndex + $0) % count].shifted(negOrigin)}
    let reverse: [Site] = (0..<count).map{ring[(bestIndex - $0 + count) % count].shifted(negOrigin)}
    let chosen: [Site] = reverse[1].precedes(forward[1]) ? reverse : forward
    var key: [Int32] = []
    key.reserveCapacity(4 * count)
    for site in chosen
    {
      key.append(Int32(site.vertex))
      key.append(site.cell.x)
      key.append(site.cell.y)
      key.append(site.cell.z)
    }
    return (chosen, key)
  }

  private static func formatFaceSymbol(_ faceCounts: [Int: Int]) -> String
  {
    let body: String = faceCounts.keys.sorted().map{size in
      let count: Int = faceCounts[size] ?? 0
      return count == 1 ? "\(size)" : "\(size)^\(count)"
    }.joined(separator: ".")
    return "[\(body)]"
  }

  private static func greatestCommonDivisor(_ a: Int, _ b: Int) -> Int
  {
    var x: Int = abs(a)
    var y: Int = abs(b)
    while y != 0
    {
      let rem: Int = x % y
      x = y
      y = rem
    }
    return x
  }

  // MARK: Step 1 — Candidate Ring Enumeration (Branch-Mask BFS)
  // ===========================================================

  private static func enumerateCandidateRings(net: PeriodicNet, roots: [Int], minLength: Int, maxLength: Int, cancelHandler: () -> Bool) -> [Int: [[Site]]]
  {
    let maxDepth: Int = maxLength / 2
    guard maxDepth >= 1 else {return [:]}
    var seen: Set<[Int32]> = []
    var byLength: [Int: [[Site]]] = [:]
    let pathCap: Int = maxDepth >= 7 ? 16 : 256

    for root in roots
    {
      if cancelHandler() {return [:]}
      let rootSite: Site = Site(vertex: root, cell: SIMD3<Int32>(0, 0, 0))
      var distance: [Site: Int] = [rootSite: 0]
      var parents: [Site: [Site]] = [rootSite: []]
      var branchMask: [Site: UInt16] = [rootSite: 0]
      var layers: [[Site]] = [[rootSite]]

      var layer1: [Site] = []
      for (branchIndex, nb) in net.neighbors[root].enumerated()
      {
        let nextSite: Site = Site(vertex: nb.vertex, cell: nb.shift)
        let bit: UInt16 = branchIndex < 16 ? (UInt16(1) << UInt16(branchIndex)) : 0
        if distance[nextSite] == nil
        {
          distance[nextSite] = 1
          parents[nextSite] = [rootSite]
          branchMask[nextSite] = bit
          layer1.append(nextSite)
        }
        else
        {
          branchMask[nextSite, default: 0] |= bit
        }
      }
      layers.append(layer1)

      if maxDepth >= 2
      {
        for depth in 2...maxDepth
        {
          var nextLayer: [Site] = []
          for current in layers[depth - 1]
          {
            let currentMask: UInt16 = branchMask[current] ?? 0
            for nb in net.neighbors[current.vertex]
            {
              let nextSite: Site = Site(vertex: nb.vertex, cell: current.cell &+ nb.shift)
              if let existing: Int = distance[nextSite]
              {
                if existing == depth
                {
                  parents[nextSite, default: []].append(current)
                  branchMask[nextSite, default: 0] |= currentMask
                }
              }
              else
              {
                distance[nextSite] = depth
                parents[nextSite] = [current]
                branchMask[nextSite] = currentMask
                nextLayer.append(nextSite)
              }
            }
          }
          layers.append(nextLayer)
        }
      }

      var pathCache: [Site: [[Site]]] = [rootSite: [[rootSite]]]
      func allPaths(to site: Site) -> [[Site]]
      {
        if let cached: [[Site]] = pathCache[site] {return cached}
        var paths: [[Site]] = []
        for parent in parents[site] ?? []
        {
          for sub in allPaths(to: parent)
          {
            var extended: [Site] = sub
            extended.append(site)
            paths.append(extended)
            if paths.count >= pathCap
            {
              pathCache[site] = paths
              return paths
            }
          }
        }
        pathCache[site] = paths
        return paths
      }

      // Even rings of length 2 * depth
      if maxDepth >= 2
      {
        for depth in 2...maxDepth where 2 * depth >= minLength && 2 * depth <= maxLength
        {
          for site in layers[depth]
          {
            guard (branchMask[site] ?? 0).nonzeroBitCount >= 2 else {continue}
            let paths: [[Site]] = allPaths(to: site)
            for i in 0..<paths.count
            {
              let p1: [Site] = paths[i]
              let b1: Site = p1[1]
              for j in (i + 1)..<paths.count
              {
                let p2: [Site] = paths[j]
                if b1 == p2[1] {continue}
                var disjoint: Bool = true
                if depth > 2
                {
                  for a in 2..<depth
                  {
                    for b in 2..<depth
                    {
                      if p1[a] == p2[b] {disjoint = false; break}
                    }
                    if !disjoint {break}
                  }
                }
                if disjoint
                {
                  var cycle: [Site] = p1
                  cycle.reserveCapacity(2 * depth)
                  for k in stride(from: depth - 1, through: 1, by: -1) {cycle.append(p2[k])}
                  let (canonical, key) = canonicalizeRing(cycle)
                  if seen.insert(key).inserted
                  {
                    byLength[canonical.count, default: []].append(canonical)
                  }
                }
              }
            }
          }
        }
      }

      // Odd rings of length 2 * depth + 1
      for depth in 1...maxDepth where 2 * depth + 1 >= minLength && 2 * depth + 1 <= maxLength
      {
        let layerSet: Set<Site> = Set(layers[depth])
        for u in layers[depth]
        {
          let maskU: UInt16 = branchMask[u] ?? 0
          for nb in net.neighbors[u.vertex]
          {
            let v: Site = Site(vertex: nb.vertex, cell: u.cell &+ nb.shift)
            guard layerSet.contains(v), u.precedes(v) else {continue}
            let maskV: UInt16 = branchMask[v] ?? 0
            if maskU == maskV && maskU.nonzeroBitCount == 1 {continue}
            let pathsU: [[Site]] = allPaths(to: u)
            let pathsV: [[Site]] = allPaths(to: v)
            for p1 in pathsU
            {
              let b1: Site = p1[1]
              for p2 in pathsV
              {
                if b1 == p2[1] {continue}
                var disjoint: Bool = true
                if depth >= 2
                {
                  for a in 2...depth
                  {
                    for b in 2...depth
                    {
                      if p1[a] == p2[b] {disjoint = false; break}
                    }
                    if !disjoint {break}
                  }
                }
                if disjoint
                {
                  var cycle: [Site] = p1
                  cycle.reserveCapacity(2 * depth + 1)
                  for k in stride(from: depth, through: 1, by: -1) {cycle.append(p2[k])}
                  let (canonical, key) = canonicalizeRing(cycle)
                  if seen.insert(key).inserted
                  {
                    byLength[canonical.count, default: []].append(canonical)
                  }
                }
              }
            }
          }
        }
      }
    }
    return byLength
  }

  // MARK: Step 2 — GF(2) Strong-Ring Sieve
  // ======================================

  private static func appendStrongRings(
    net: PeriodicNet,
    candidatesByLength: [Int: [[Site]]],
    existingStrong: inout [[Site]],
    ringsThroughVertex: inout [[(ringIndex: Int, vertexCell: SIMD3<Int32>)]],
    ringsThroughEdge: inout [CanonicalEdge: [(ringIndex: Int, ringShift: SIMD3<Int32>)]],
    cancelHandler: () -> Bool
  )
  {
    func edgesOf(_ ring: [Site]) -> [UndirectedEdge]
    {
      let n: Int = ring.count
      return (0..<n).map{UndirectedEdge(ring[$0], ring[($0 + 1) % n])}
    }

    func isInGF2Span(targetEdges: [UndirectedEdge], localRingEdges: [[UndirectedEdge]]) -> Bool
    {
      if localRingEdges.isEmpty {return false}
      var edgeIdentifier: [UndirectedEdge: Int] = [:]
      edgeIdentifier.reserveCapacity(targetEdges.count + localRingEdges.count * 4)
      for edge in targetEdges
      {
        if edgeIdentifier[edge] == nil {edgeIdentifier[edge] = edgeIdentifier.count}
      }
      for edgeList in localRingEdges
      {
        for edge in edgeList
        {
          if edgeIdentifier[edge] == nil {edgeIdentifier[edge] = edgeIdentifier.count}
        }
      }
      let wordCount: Int = (edgeIdentifier.count + 63) / 64

      func bitVector(_ edges: [UndirectedEdge]) -> [UInt64]
      {
        var words: [UInt64] = Array(repeating: 0, count: wordCount)
        for edge in edges
        {
          let id: Int = edgeIdentifier[edge]!
          words[id >> 6] ^= (UInt64(1) << (id & 63))
        }
        return words
      }

      var basis: [Int: [UInt64]] = [:]
      func reduce(_ rowIn: [UInt64]) -> (reduced: [UInt64], pivot: Int)
      {
        var row: [UInt64] = rowIn
        for word in 0..<wordCount
        {
          while row[word] != 0
          {
            let bit: Int = (word << 6) + row[word].trailingZeroBitCount
            if let basisRow: [UInt64] = basis[bit]
            {
              for k in word..<wordCount {row[k] ^= basisRow[k]}
            }
            else
            {
              return (row, bit)
            }
          }
        }
        return (row, -1)
      }

      for edgeList in localRingEdges
      {
        let (reduced, pivot) = reduce(bitVector(edgeList))
        if pivot >= 0 {basis[pivot] = reduced}
      }
      return reduce(bitVector(targetEdges)).pivot < 0
    }

    for length in candidatesByLength.keys.sorted()
    {
      if cancelHandler() {return}
      let group: [[Site]] = candidatesByLength[length] ?? []
      var acceptedThisLength: [[Site]] = []

      for ring in group
      {
        if existingStrong.isEmpty
        {
          acceptedThisLength.append(ring)
          continue
        }

        let targetEdges: [UndirectedEdge] = edgesOf(ring)

        // O(L) exact shortcut: sharing > k/2 edges with any single shorter strong ring of length k < L implies weak
        var sharedCount: [SIMD4<Int32>: Int] = [:]
        var fastWeak: Bool = false
        for k in 0..<length
        {
          let (ce, origin, _) = canonicalEdge(ring[k], ring[(k + 1) % length])
          if let list: [(ringIndex: Int, ringShift: SIMD3<Int32>)] = ringsThroughEdge[ce]
          {
            for entry in list
            {
              let rShift: SIMD3<Int32> = entry.ringShift &+ origin
              let key: SIMD4<Int32> = SIMD4<Int32>(Int32(entry.ringIndex), rShift.x, rShift.y, rShift.z)
              let count: Int = (sharedCount[key] ?? 0) + 1
              if count * 2 > existingStrong[entry.ringIndex].count
              {
                fastWeak = true
                break
              }
              sharedCount[key] = count
            }
          }
          if fastWeak {break}
        }
        if fastWeak {continue}

        // Two-stage local-ball GF(2) test: radius 1 first, then full bounded radius
        let fullRadius: Int = min(4, max(1, (length - 1) / 2))
        let radii: [Int] = fullRadius > 1 ? [1, fullRadius] : [1]
        var isWeak: Bool = false
        var ball: Set<Site> = Set(ring)
        var frontier: [Site] = ring
        var currentRadius: Int = 0
        var seenLocal: Set<SIMD4<Int32>> = []
        var localRingEdges: [[UndirectedEdge]] = []

        for targetRadius in radii
        {
          while currentRadius < targetRadius
          {
            var nextFrontier: [Site] = []
            for site in frontier
            {
              for nb in net.neighbors[site.vertex]
              {
                let nextSite: Site = Site(vertex: nb.vertex, cell: site.cell &+ nb.shift)
                if ball.insert(nextSite).inserted {nextFrontier.append(nextSite)}
              }
            }
            frontier = nextFrontier
            currentRadius += 1
          }

          for site in ball
          {
            for entry in ringsThroughVertex[site.vertex]
            {
              let shift: SIMD3<Int32> = site.cell &- entry.vertexCell
              let key: SIMD4<Int32> = SIMD4<Int32>(Int32(entry.ringIndex), shift.x, shift.y, shift.z)
              if seenLocal.contains(key) {continue}
              let sr: [Site] = existingStrong[entry.ringIndex]
              var allInside: Bool = true
              for s in sr
              {
                if !ball.contains(s.shifted(shift)) {allInside = false; break}
              }
              if allInside
              {
                seenLocal.insert(key)
                localRingEdges.append(edgesOf(sr.map{$0.shifted(shift)}))
              }
            }
          }

          if isInGF2Span(targetEdges: targetEdges, localRingEdges: localRingEdges)
          {
            isWeak = true
            break
          }
        }

        if !isWeak
        {
          acceptedThisLength.append(ring)
        }
      }

      for ring in acceptedThisLength
      {
        let idx: Int = existingStrong.count
        existingStrong.append(ring)
        for site in ring
        {
          ringsThroughVertex[site.vertex].append((idx, site.cell))
        }
        let n: Int = ring.count
        for k in 0..<n
        {
          let (ce, origin, _) = canonicalEdge(ring[k], ring[(k + 1) % n])
          ringsThroughEdge[ce, default: []].append((idx, SIMD3<Int32>(0, 0, 0) &- origin))
        }
      }
    }
  }

  // MARK: Step 3 — Orbit-Aware 3D Ring Intersection Filtering
  // =========================================================

  /// Intersects segment p0->p1 with fan triangle (cent, b, c) strictly inside the polygon (excluding outer edge u+v == 1).
  /// When `includeP0` is true (interior spokes centA -> a_i), t == 0 is included so coincident-centroid crossings are caught.
  private static func segmentIntersectsFanTriangle(_ p0: SIMD3<Double>, _ p1: SIMD3<Double>, includeP0: Bool, _ cent: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>) -> Bool
  {
    let e1: SIMD3<Double> = b - cent
    let e2: SIMD3<Double> = c - cent
    let dir: SIMD3<Double> = p1 - p0
    let h: SIMD3<Double> = simd_cross(dir, e2)
    let det: Double = simd_dot(e1, h)
    if abs(det) < 1e-9 {return false}
    let invDet: Double = 1.0 / det
    let s: SIMD3<Double> = p0 - cent
    let u: Double = invDet * simd_dot(s, h)
    if u < -1e-5 || u >= 1.0 - 1e-3 {return false}
    let q: SIMD3<Double> = simd_cross(s, e1)
    let v: Double = invDet * simd_dot(dir, q)
    if v < -1e-5 || u + v >= 1.0 - 1e-3 {return false}
    let t: Double = invDet * simd_dot(e2, q)
    let tMin: Double = includeP0 ? -1e-5 : 1e-3
    return t > tMin && t < 1.0 - 1e-3
  }

  private static func ringsIntersect3D(_ ptsA: [SIMD3<Double>], _ centA: SIMD3<Double>, _ ptsB: [SIMD3<Double>], _ centB: SIMD3<Double>) -> Bool
  {
    if simd_length(centA - centB) < 0.25 {return true}
    let na: Int = ptsA.count
    let nb: Int = ptsB.count
    for i in 0..<na
    {
      let a0: SIMD3<Double> = ptsA[i]
      let a1: SIMD3<Double> = ptsA[(i + 1) % na]
      for j in 0..<nb
      {
        let b0: SIMD3<Double> = ptsB[j]
        let b1: SIMD3<Double> = ptsB[(j + 1) % nb]
        if segmentIntersectsFanTriangle(a0, a1, includeP0: false, centB, b0, b1) {return true}
        if segmentIntersectsFanTriangle(centA, a0, includeP0: true, centB, b0, b1) {return true}
      }
    }
    for j in 0..<nb
    {
      let b0: SIMD3<Double> = ptsB[j]
      let b1: SIMD3<Double> = ptsB[(j + 1) % nb]
      for i in 0..<na
      {
        let a0: SIMD3<Double> = ptsA[i]
        let a1: SIMD3<Double> = ptsA[(i + 1) % na]
        if segmentIntersectsFanTriangle(b0, b1, includeP0: false, centA, a0, a1) {return true}
        if segmentIntersectsFanTriangle(centB, b0, includeP0: true, centA, a0, a1) {return true}
      }
    }
    return false
  }

  /// Groups strong rings into topological/geometric symmetry orbits (independent of CIF space-group labels).
  private static func ringOrbitClasses(net: PeriodicNet, strongRings: [[Site]], ringPts: [[SIMD3<Double>]], ringCents: [SIMD3<Double>]) -> (ringOrbits: [Int], vertexClassCount: Int, edgeClassCount: Int)
  {
    var edgeRingSizes: [CanonicalEdge: [Int]] = [:]
    for ring in strongRings
    {
      let n: Int = ring.count
      for k in 0..<n
      {
        let (ce, _, _) = canonicalEdge(ring[k], ring[(k + 1) % n])
        edgeRingSizes[ce, default: []].append(n)
      }
    }
    for ce in edgeRingSizes.keys {edgeRingSizes[ce]?.sort()}

    var vertexProfile: [[Int]] = Array(repeating: [], count: net.numberOfVertices)
    for ring in strongRings
    {
      for site in ring {vertexProfile[site.vertex].append(ring.count)}
    }
    for v in 0..<net.numberOfVertices {vertexProfile[v].sort()}

    // Weisfeiler-Lehman count of topological vertex and edge classes for transitivity [p, q, r, s]
    let vertexClassCount: Int = Set(vertexProfile).count
    let edgeClassCount: Int = Set(edgeRingSizes.values).count

    var signatureMap: [[Int]: Int] = [:]
    let orbits: [Int] = strongRings.indices.map{i in
      let ring: [Site] = strongRings[i]
      let n: Int = ring.count
      var sig: [Int] = [n]
      let edgeSigs: [[Int]] = (0..<n).map{k in
        let (ce, _, _) = canonicalEdge(ring[k], ring[(k + 1) % n])
        return edgeRingSizes[ce] ?? []
      }.sorted{$0.lexicographicallyPrecedes($1)}
      for es in edgeSigs {sig.append(-1); sig.append(contentsOf: es)}
      let vertSigs: [[Int]] = ring.map{vertexProfile[$0.vertex]}.sorted{$0.lexicographicallyPrecedes($1)}
      for vs in vertSigs {sig.append(-2); sig.append(contentsOf: vs)}

      let pts: [SIMD3<Double>] = ringPts[i]
      let cent: SIMD3<Double> = ringCents[i]
      let avgRadius: Double = pts.map{simd_length($0 - cent)}.reduce(0.0, +) / Double(n)
      var areaVec: SIMD3<Double> = SIMD3<Double>(0, 0, 0)
      for k in 0..<n {areaVec += simd_cross(pts[k] - cent, pts[(k + 1) % n] - cent)}
      let projectedArea: Double = 0.5 * simd_length(areaVec)
      sig.append(-3)
      sig.append(Int((avgRadius * 5.0).rounded()))
      sig.append(Int((projectedArea * 2.0).rounded()))

      if let existing: Int = signatureMap[sig] {return existing}
      let newId: Int = signatureMap.count
      signatureMap[sig] = newId
      return newId
    }
    return (orbits, vertexClassCount, edgeClassCount)
  }

  // MARK: Step 4 — Dihedral Half-Face Shell Builder
  // ===============================================

  private struct TilingBuildResult
  {
    let tiling: NaturalTiling
    let badTiles: Int
    let uncoveredEdges: Int
    let badVertices: Set<Int>
  }

  private static func buildTiling(net: PeriodicNet, strongRings: [[Site]], cancelHandler: () -> Bool) -> TilingBuildResult
  {
    struct FaceRef: Hashable
    {
      let ringIndex: Int
      let shift: SIMD3<Int32>
    }
    struct HalfFace: Hashable
    {
      let face: FaceRef
      let side: Int8
    }

    let ringPts: [[SIMD3<Double>]] = strongRings.map{$0.map{net.cartesian($0)}}
    let ringCents: [SIMD3<Double>] = ringPts.map{pts in pts.reduce(SIMD3<Double>(0, 0, 0), +) / Double(pts.count)}
    let ringRadii: [Double] = zip(ringPts, ringCents).map{pts, cent in pts.map{simd_length($0 - cent)}.max() ?? 0.0}
    let (orbitOf, vertexClassCount, edgeClassCount) = ringOrbitClasses(net: net, strongRings: strongRings, ringPts: ringPts, ringCents: ringCents)

    // Filter intersecting strong rings (Blatov Rule 4):
    // Phase 1: smaller ring beats intersecting larger ring.
    // Phase 2: self-intersecting orbits (equal-size rings crossing within their own orbit) are removed first.
    // Phase 3: remaining equal-size cross-orbit conflicts remove the higher-conflict orbit (or both on tie).
    var ringActive: [Bool] = Array(repeating: true, count: strongRings.count)
    var crossPairs: [(Int, Int)] = []
    var selfIntersectingOrbits: Set<Int> = []

    let dxMax: Int32 = net.cell.a < 7.0 ? 2 : 1
    let dyMax: Int32 = net.cell.b < 7.0 ? 2 : 1
    let dzMax: Int32 = net.cell.c < 7.0 ? 2 : 1

    for i in 0..<strongRings.count
    {
      if cancelHandler() {break}
      let ptsA: [SIMD3<Double>] = ringPts[i]
      let centA: SIMD3<Double> = ringCents[i]
      let radA: Double = ringRadii[i]
      let lenA: Int = strongRings[i].count
      for j in i..<strongRings.count
      {
        let radSum: Double = radA + ringRadii[j] + 0.1
        let lenB: Int = strongRings[j].count
        var hit: Bool = false
        for dx in -dxMax...dxMax
        {
          for dy in -dyMax...dyMax
          {
            for dz in -dzMax...dzMax
            {
              if i == j && dx == 0 && dy == 0 && dz == 0 {continue}
              let dCart: SIMD3<Double> = net.cell.convertToCartesian(SIMD3<Double>(Double(dx), Double(dy), Double(dz)))
              let centB: SIMD3<Double> = ringCents[j] + dCart
              if simd_length(centB - centA) > radSum {continue}
              let ptsB: [SIMD3<Double>] = ringPts[j].map{$0 + dCart}
              if ringsIntersect3D(ptsA, centA, ptsB, centB) {hit = true; break}
            }
            if hit {break}
          }
          if hit {break}
        }
        if hit
        {
          if lenA < lenB {ringActive[j] = false}
          else if lenB < lenA {ringActive[i] = false}
          else
          {
            if orbitOf[i] == orbitOf[j] {selfIntersectingOrbits.insert(orbitOf[i])}
            crossPairs.append((i, j))
          }
        }
      }
    }

    for i in 0..<strongRings.count where selfIntersectingOrbits.contains(orbitOf[i])
    {
      ringActive[i] = false
    }

    var remainingPairs: [(Int, Int)] = crossPairs.filter{ringActive[$0.0] && ringActive[$0.1]}
    while !remainingPairs.isEmpty
    {
      var degree: [Int: Int] = [:]
      for (a, b) in remainingPairs
      {
        degree[a, default: 0] += 1
        degree[b, default: 0] += 1
      }
      var orbitDegree: [Int: Int] = [:]
      for (r, d) in degree {orbitDegree[orbitOf[r]] = max(orbitDegree[orbitOf[r]] ?? 0, d)}
      var orbitsToDisable: Set<Int> = []
      for (a, b) in remainingPairs
      {
        let oa: Int = orbitOf[a]
        let ob: Int = orbitOf[b]
        let da: Int = orbitDegree[oa] ?? 0
        let db: Int = orbitDegree[ob] ?? 0
        if da > db {orbitsToDisable.insert(oa)}
        else if db > da {orbitsToDisable.insert(ob)}
        else {orbitsToDisable.insert(oa); orbitsToDisable.insert(ob)}
      }
      for i in 0..<strongRings.count where orbitsToDisable.contains(orbitOf[i]) {ringActive[i] = false}
      remainingPairs = remainingPairs.filter{ringActive[$0.0] && ringActive[$0.1]}
    }

    // Build cyclic angular fan around every canonical periodic edge
    struct EdgeFaceEntry
    {
      let ringIndex: Int
      let ringShift: SIMD3<Int32>
      let edgeMatchesRingDir: Bool
      let angle: Double
    }

    var edgeIncidence: [CanonicalEdge: [EdgeFaceEntry]] = [:]
    for (rIdx, ring) in strongRings.enumerated() where ringActive[rIdx]
    {
      let n: Int = ring.count
      for k in 0..<n
      {
        let (ce, origin, forward) = canonicalEdge(ring[k], ring[(k + 1) % n])
        let rShift: SIMD3<Int32> = SIMD3<Int32>(0, 0, 0) &- origin
        let pA: SIMD3<Double> = net.cartesian(Site(vertex: Int(ce.aVertex), cell: SIMD3<Int32>(0, 0, 0)))
        let pB: SIMD3<Double> = net.cartesian(Site(vertex: Int(ce.bVertex), cell: ce.shift))
        let axis: SIMD3<Double> = simd_normalize(pB - pA)
        let refVec: SIMD3<Double> = abs(axis.x) < 0.9 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 1, 0)
        let e1: SIMD3<Double> = simd_normalize(simd_cross(axis, refVec))
        let e2: SIMD3<Double> = simd_cross(axis, e1)
        let dCart: SIMD3<Double> = net.cell.convertToCartesian(SIMD3<Double>(Double(rShift.x), Double(rShift.y), Double(rShift.z)))
        let cent: SIMD3<Double> = ringCents[rIdx] + dCart
        let mid: SIMD3<Double> = 0.5 * (pA + pB)
        let dir: SIMD3<Double> = cent - mid
        let perp: SIMD3<Double> = dir - simd_dot(dir, axis) * axis
        let angle: Double = atan2(simd_dot(perp, e2), simd_dot(perp, e1))
        edgeIncidence[ce, default: []].append(EdgeFaceEntry(ringIndex: rIdx, ringShift: rShift, edgeMatchesRingDir: forward, angle: angle))
      }
    }
    for ce in edgeIncidence.keys
    {
      edgeIncidence[ce]?.sort{$0.angle < $1.angle}
    }
    let uncoveredEdges: Int = edgeIncidence.values.filter{$0.count < 2}.count

    // Oriented half-face shell traversal -> closed tiles
    struct RawTile
    {
      let faceSymbol: String
      let faceCounts: [Int: Int]
      let vertexCount: Int
      let edgeCount: Int
      let sites: [Site]
      let vertices: [Int]
      let faces: [Face]
      let centerFractional: SIMD3<Double>
      let centerCartesian: SIMD3<Double>
      let volume: Double
      let halfFacesCentered: [HalfFace]
    }

    var visited: Set<HalfFace> = []
    var rawTiles: [RawTile] = []
    var badTiles: Int = 0
    var badVertices: Set<Int> = []

    for rIdx in 0..<strongRings.count where ringActive[rIdx]
    {
      for side: Int8 in [1, -1]
      {
        let start: HalfFace = HalfFace(face: FaceRef(ringIndex: rIdx, shift: SIMD3<Int32>(0, 0, 0)), side: side)
        if visited.contains(start) {continue}

        var queue: [HalfFace] = [start]
        var tileSet: Set<HalfFace> = [start]
        var head: Int = 0
        var aborted: Bool = false

        while head < queue.count
        {
          if tileSet.count > 250 {aborted = true; break}
          let cur: HalfFace = queue[head]
          head += 1
          let ring: [Site] = strongRings[cur.face.ringIndex]
          let n: Int = ring.count
          for k in 0..<n
          {
            let s1: Site = ring[k].shifted(cur.face.shift)
            let s2: Site = ring[(k + 1) % n].shifted(cur.face.shift)
            let (ce, origin, _) = canonicalEdge(s1, s2)
            guard let fan: [EdgeFaceEntry] = edgeIncidence[ce], fan.count >= 2 else {aborted = true; break}
            let targetShift: SIMD3<Int32> = cur.face.shift &- origin
            guard let idx: Int = fan.firstIndex(where: {$0.ringIndex == cur.face.ringIndex && $0.ringShift == targetShift}) else {aborted = true; break}
            let entry: EdgeFaceEntry = fan[idx]
            let step: Int = entry.edgeMatchesRingDir ? Int(cur.side) : -Int(cur.side)
            let nextIdx: Int = (idx + step + fan.count) % fan.count
            let nextEntry: EdgeFaceEntry = fan[nextIdx]
            let nextSide: Int8 = nextEntry.edgeMatchesRingDir ? Int8(-step) : Int8(step)
            let nextHF: HalfFace = HalfFace(face: FaceRef(ringIndex: nextEntry.ringIndex, shift: nextEntry.ringShift &+ origin), side: nextSide)
            if tileSet.insert(nextHF).inserted
            {
              queue.append(nextHF)
            }
          }
          if aborted {break}
        }

        for hf in tileSet
        {
          visited.insert(HalfFace(face: FaceRef(ringIndex: hf.face.ringIndex, shift: SIMD3<Int32>(0, 0, 0)), side: hf.side))
        }

        if aborted
        {
          badTiles += 1
          for hf in tileSet
          {
            for site in strongRings[hf.face.ringIndex] {badVertices.insert(site.vertex)}
          }
          continue
        }

        var verts: Set<Site> = []
        var edges: Set<UndirectedEdge> = []
        var faceCounts: [Int: Int] = [:]
        for hf in tileSet
        {
          let ring: [Site] = strongRings[hf.face.ringIndex]
          faceCounts[ring.count, default: 0] += 1
          for k in 0..<ring.count
          {
            let a: Site = ring[k].shifted(hf.face.shift)
            let b: Site = ring[(k + 1) % ring.count].shifted(hf.face.shift)
            verts.insert(a)
            edges.insert(UndirectedEdge(a, b))
          }
        }

        let chi: Int = verts.count - edges.count + tileSet.count
        if chi != 2
        {
          badTiles += 1
          for s in verts {badVertices.insert(s.vertex)}
          continue
        }

        // Shift tile so its fractional centroid sits cleanly inside [0, 1)^3
        var rawCenterFrac: SIMD3<Double> = SIMD3<Double>(0, 0, 0)
        for s in verts
        {
          rawCenterFrac += net.fractionalPositions[s.vertex] + SIMD3<Double>(Double(s.cell.x), Double(s.cell.y), Double(s.cell.z))
        }
        rawCenterFrac /= Double(verts.count)
        let recenterShift: SIMD3<Int32> = SIMD3<Int32>(-Int32(floor(rawCenterFrac.x)), -Int32(floor(rawCenterFrac.y)), -Int32(floor(rawCenterFrac.z)))
        let centerFrac: SIMD3<Double> = rawCenterFrac + SIMD3<Double>(Double(recenterShift.x), Double(recenterShift.y), Double(recenterShift.z))
        let centerCart: SIMD3<Double> = net.cell.convertToCartesian(centerFrac)

        let centeredSites: [Site] = verts.map{$0.shifted(recenterShift)}.sorted{$0.precedes($1)}
        let centeredVertices: [Int] = Array(Set(centeredSites.map{$0.vertex})).sorted()

        // Orient faces consistently using `hf.side` and compute signed polyhedral volume; flip all if negative so normals face outward.
        let orderedHFs: [HalfFace] = queue.map{HalfFace(face: FaceRef(ringIndex: $0.face.ringIndex, shift: $0.face.shift &+ recenterShift), side: $0.side)}
        var orientedFaceSites: [[Site]] = []
        var faceCentroids: [SIMD3<Double>] = []
        orientedFaceSites.reserveCapacity(orderedHFs.count)
        faceCentroids.reserveCapacity(orderedHFs.count)
        var signedVolume6: Double = 0.0

        for hf in orderedHFs
        {
          let baseRing: [Site] = strongRings[hf.face.ringIndex].map{$0.shifted(hf.face.shift)}
          let faceSites: [Site] = hf.side > 0 ? baseRing : Array(baseRing.reversed())
          let pts: [SIMD3<Double>] = faceSites.map{net.cartesian($0)}
          let fCent: SIMD3<Double> = pts.reduce(SIMD3<Double>(0, 0, 0), +) / Double(pts.count)
          let fCount: Int = pts.count
          for k in 0..<fCount
          {
            let a: SIMD3<Double> = fCent - centerCart
            let b: SIMD3<Double> = pts[k] - centerCart
            let c: SIMD3<Double> = pts[(k + 1) % fCount] - centerCart
            signedVolume6 += simd_dot(a, simd_cross(b, c))
          }
          orientedFaceSites.append(faceSites)
          faceCentroids.append(fCent)
        }

        let flipOutward: Bool = signedVolume6 < 0.0
        let volume: Double = abs(signedVolume6) / 6.0
        var faces: [Face] = []
        faces.reserveCapacity(orientedFaceSites.count)
        for i in 0..<orientedFaceSites.count
        {
          let fSites: [Site] = flipOutward ? Array(orientedFaceSites[i].reversed()) : orientedFaceSites[i]
          faces.append(Face(sites: fSites, vertices: fSites.map{$0.vertex}, size: fSites.count, centerCartesian: faceCentroids[i]))
        }

        rawTiles.append(RawTile(
          faceSymbol: formatFaceSymbol(faceCounts),
          faceCounts: faceCounts,
          vertexCount: verts.count,
          edgeCount: edges.count,
          sites: centeredSites,
          vertices: centeredVertices,
          faces: faces,
          centerFractional: centerFrac,
          centerCartesian: centerCart,
          volume: volume,
          halfFacesCentered: orderedHFs
        ))
      }
    }

    // Group raw tiles into canonical TileTypes (sorted by faceCount ascending, then vertexCount, then faceSymbol)
    let grouped: [String: [Int]] = Dictionary(grouping: rawTiles.indices, by: {rawTiles[$0].faceSymbol})
    let sortedSymbols: [String] = grouped.keys.sorted{lhs, rhs in
      let lFirst: RawTile = rawTiles[grouped[lhs]![0]]
      let rFirst: RawTile = rawTiles[grouped[rhs]![0]]
      if lFirst.faces.count != rFirst.faces.count {return lFirst.faces.count < rFirst.faces.count}
      if lFirst.vertexCount != rFirst.vertexCount {return lFirst.vertexCount < rFirst.vertexCount}
      return lhs < rhs
    }

    var tiles: [Tile] = []
    var tileTypes: [TileType] = []
    var oldToNewTileIndex: [Int] = Array(repeating: -1, count: rawTiles.count)
    tiles.reserveCapacity(rawTiles.count)
    tileTypes.reserveCapacity(sortedSymbols.count)

    for (typeIdx, symbol) in sortedSymbols.enumerated()
    {
      let rawIndices: [Int] = grouped[symbol]!
      var newIndices: [Int] = []
      newIndices.reserveCapacity(rawIndices.count)
      var volumeSum: Double = 0.0
      for rawIdx in rawIndices
      {
        let rt: RawTile = rawTiles[rawIdx]
        let newIdx: Int = tiles.count
        oldToNewTileIndex[rawIdx] = newIdx
        newIndices.append(newIdx)
        volumeSum += rt.volume
        tiles.append(Tile(
          faceSymbol: rt.faceSymbol,
          tileTypeIndex: typeIdx,
          sites: rt.sites,
          vertices: rt.vertices,
          faces: rt.faces,
          centerFractional: rt.centerFractional,
          centerCartesian: rt.centerCartesian,
          volume: rt.volume
        ))
      }
      let rep: RawTile = rawTiles[rawIndices[0]]
      tileTypes.append(TileType(
        faceSymbol: symbol,
        knownCode: knownCodeByFaceSymbol[symbol],
        faceCounts: rep.faceCounts,
        vertexCount: rep.vertexCount,
        edgeCount: rep.edgeCount,
        faceCount: rep.faces.count,
        countPerUnitCell: rawIndices.count,
        averageVolume: volumeSum / Double(rawIndices.count),
        tileIndices: newIndices
      ))
    }

    // Build periodic dual edges: every active strong ring links the tile on side +1 to the tile on side -1
    var ownerByHalfFace: [HalfFace: (tileIndex: Int, faceShift: SIMD3<Int32>)] = [:]
    for (rawIdx, rt) in rawTiles.enumerated()
    {
      let tileIdx: Int = oldToNewTileIndex[rawIdx]
      for hf in rt.halfFacesCentered
      {
        let key: HalfFace = HalfFace(face: FaceRef(ringIndex: hf.face.ringIndex, shift: SIMD3<Int32>(0, 0, 0)), side: hf.side)
        ownerByHalfFace[key] = (tileIdx, hf.face.shift)
      }
    }

    var dualEdges: [DualEdge] = []
    for rIdx in 0..<strongRings.count where ringActive[rIdx]
    {
      let posKey: HalfFace = HalfFace(face: FaceRef(ringIndex: rIdx, shift: SIMD3<Int32>(0, 0, 0)), side: 1)
      let negKey: HalfFace = HalfFace(face: FaceRef(ringIndex: rIdx, shift: SIMD3<Int32>(0, 0, 0)), side: -1)
      if let owner1 = ownerByHalfFace[posKey], let owner2 = ownerByHalfFace[negKey]
      {
        // Tile1 sees ring at `owner1.faceShift`, Tile2 sees ring at `owner2.faceShift`; shifting Tile2 by
        // `owner1.faceShift - owner2.faceShift` aligns the shared face!
        let shift: SIMD3<Int32> = owner1.faceShift &- owner2.faceShift
        dualEdges.append(DualEdge(tile1: owner1.tileIndex, tile2: owner2.tileIndex, shift: shift, windowSize: strongRings[rIdx].count))
      }
    }

    // Compute reduced signature (divide multiplicities by their GCD)
    let countGCD: Int = tileTypes.map{$0.countPerUnitCell}.reduce(0, greatestCommonDivisor)
    let divisor: Int = max(1, countGCD)
    let signature: String = tileTypes.map{tt in
      let mult: Int = tt.countPerUnitCell / divisor
      return mult == 1 ? tt.faceSymbol : "\(mult)\(tt.faceSymbol)"
    }.joined(separator: " + ")

    let activeFaceCount: Int = ringActive.filter{$0}.count
    let activeFaceOrbitCount: Int = Set((0..<strongRings.count).filter{ringActive[$0]}.map{orbitOf[$0]}).count
    let totalEdges: Int = net.neighbors.reduce(0) {$0 + $1.count} / 2
    let isSpaceFilling: Bool = badTiles == 0 && uncoveredEdges == 0 && !tiles.isEmpty && (net.numberOfVertices - totalEdges + activeFaceCount - tiles.count == 0)

    let tiling: NaturalTiling = NaturalTiling(
      tileTypes: tileTypes,
      tiles: tiles,
      dualEdges: dualEdges,
      signature: signature,
      totalVertices: net.numberOfVertices,
      totalEdges: totalEdges,
      totalFaces: activeFaceCount,
      isSpaceFilling: isSpaceFilling,
      transitivity: SIMD4<Int>(vertexClassCount, edgeClassCount, activeFaceOrbitCount, tileTypes.count)
    )
    return TilingBuildResult(tiling: tiling, badTiles: badTiles, uncoveredEdges: uncoveredEdges, badVertices: badVertices)
  }

  // MARK: Public API
  // ================

  /// Computes the space-filling 3-periodic natural tiling of a periodic T-atom net.
  public static func compute(fractionalPositions: [SIMD3<Double>], cell: SKCell, links: [Link], maximumRingSize: Int = 20, cancelHandler: () -> Bool = {return false}) -> NaturalTiling?
  {
    let nV: Int = fractionalPositions.count
    guard nV > 0 else {return nil}

    var neighbors: [[Neighbor]] = Array(repeating: [], count: nV)
    for link in links
    {
      if !neighbors[link.vertex1].contains(where: {$0.vertex == link.vertex2 && $0.shift == link.shift})
      {
        neighbors[link.vertex1].append(Neighbor(vertex: link.vertex2, shift: link.shift))
      }
      let rev: SIMD3<Int32> = SIMD3<Int32>(0, 0, 0) &- link.shift
      if !neighbors[link.vertex2].contains(where: {$0.vertex == link.vertex1 && $0.shift == rev})
      {
        neighbors[link.vertex2].append(Neighbor(vertex: link.vertex1, shift: rev))
      }
    }
    guard neighbors.allSatisfy({$0.count >= 3}) else {return nil}

    let net: PeriodicNet = PeriodicNet(numberOfVertices: nV, fractionalPositions: fractionalPositions, cell: cell, neighbors: neighbors)
    var strongRings: [[Site]] = []
    var ringsThroughVertex: [[(ringIndex: Int, vertexCell: SIMD3<Int32>)]] = Array(repeating: [], count: nV)
    var ringsThroughEdge: [CanonicalEdge: [(ringIndex: Int, ringShift: SIMD3<Int32>)]] = [:]

    let initialMax: Int = min(12, maximumRingSize)
    let candidates12: [Int: [[Site]]] = enumerateCandidateRings(net: net, roots: Array(0..<nV), minLength: 3, maxLength: initialMax, cancelHandler: cancelHandler)
    if cancelHandler() {return nil}
    appendStrongRings(net: net, candidatesByLength: candidates12, existingStrong: &strongRings, ringsThroughVertex: &ringsThroughVertex, ringsThroughEdge: &ringsThroughEdge, cancelHandler: cancelHandler)
    if cancelHandler() {return nil}

    var result: TilingBuildResult = buildTiling(net: net, strongRings: strongRings, cancelHandler: cancelHandler)
    if cancelHandler() {return nil}

    // Lazily search larger rings (14, 18, 20) only on vertices bordering an open extra-large-pore channel
    let extensionBands: [(Int, Int)] = [(13, 14), (15, 18), (19, 20)]
    for (lo, hi) in extensionBands where lo <= maximumRingSize
    {
      if result.tiling.isSpaceFilling {break}
      let upper: Int = min(hi, maximumRingSize)
      let roots: [Int] = result.badVertices.isEmpty ? Array(0..<nV) : Array(result.badVertices).sorted()
      let extraCandidates: [Int: [[Site]]] = enumerateCandidateRings(net: net, roots: roots, minLength: lo, maxLength: upper, cancelHandler: cancelHandler)
      if cancelHandler() {return nil}
      if !extraCandidates.isEmpty
      {
        let previousCount: Int = strongRings.count
        appendStrongRings(net: net, candidatesByLength: extraCandidates, existingStrong: &strongRings, ringsThroughVertex: &ringsThroughVertex, ringsThroughEdge: &ringsThroughEdge, cancelHandler: cancelHandler)
        if cancelHandler() {return nil}
        if strongRings.count > previousCount
        {
          result = buildTiling(net: net, strongRings: strongRings, cancelHandler: cancelHandler)
          if cancelHandler() {return nil}
        }
      }
    }

    return result.tiling.tiles.isEmpty ? nil : result.tiling
  }

  /// Thread-safe value snapshot of a periodic 3D net (zeolite T–O–T or ZIF M–linker–M) extracted from a crystal's
  /// asymmetric atoms and bonds, preserving the mapping back to asymmetric atom indices for UI selection.
  public struct ExtractedNet
  {
    public let fractionalPositions: [SIMD3<Double>]
    public let cell: SKCell
    public let links: [Link]
    /// index into the caller's `asymmetricAtoms` array for each net vertex (T-atom or ZIF metal)
    public let asymmetricAtomIndexOfVertex: [Int]
    /// indices into the caller's `asymmetricAtoms` array for each link's bridging atom(s) (O in zeolites, linker fragment in ZIFs)
    public let asymmetricAtomIndicesOfLink: [[Int]]
  }

  /// Natural tiling paired with the asymmetric atom indices (nodes + cage-edge bridging atoms/linkers) of each tile and tile type.
  public struct MappedTiling
  {
    public let tiling: NaturalTiling
    /// fractional positions of each vertex in the extracted net, matching `Site.vertex`
    public let fractionalPositions: [SIMD3<Double>]
    /// per tile in `tiling.tiles`: sorted indices into `asymmetricAtoms` (nodes + cage-edge bridges)
    public let tileAsymmetricAtomIndices: [[Int]]
    /// per tile type in `tiling.tileTypes`: sorted indices into `asymmetricAtoms` across all instances of that type
    public let tileTypeAsymmetricAtomIndices: [[Int]]
  }

  private struct PeriodicBondContext
  {
    let atoms: [SKAtomCopy]
    let atomicNumbers: [Int]
    let rawNeighbors: [[(index: Int, shift: SIMD3<Int32>)]]
    let indexOfAsymmetricAtom: [ObjectIdentifier: Int]
  }

  private static func buildPeriodicBondContext(from asymmetricAtoms: [SKAsymmetricAtom], bonds: [SKBondNode], coordinates: SKBuildingBlockAssigner.Coordinates) -> PeriodicBondContext?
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

    var rawNeighbors: [[(index: Int, shift: SIMD3<Int32>)]] = Array(repeating: [], count: atoms.count)
    for bond in bonds
    {
      guard let i1: Int = indexOfAtom[ObjectIdentifier(bond.atom1)],
            let i2: Int = indexOfAtom[ObjectIdentifier(bond.atom2)], i1 != i2 else {continue}
      let shift: SIMD3<Int32>
      switch coordinates
      {
      case .fractional:
        let sep: SIMD3<Double> = atoms[i2].position - atoms[i1].position
        shift = SIMD3<Int32>(Int32(-sep.x.rounded()), Int32(-sep.y.rounded()), Int32(-sep.z.rounded()))
      case let .cartesian(c):
        let sep: SIMD3<Double> = c.convertToFractional(atoms[i2].position - atoms[i1].position)
        shift = SIMD3<Int32>(Int32(-sep.x.rounded()), Int32(-sep.y.rounded()), Int32(-sep.z.rounded()))
      case .nonPeriodic:
        return nil
      }
      rawNeighbors[i1].append((i2, shift))
      rawNeighbors[i2].append((i1, SIMD3<Int32>(0, 0, 0) &- shift))
    }

    let atomicNumbers: [Int] = atoms.map{$0.asymmetricParentAtom.elementIdentifier}
    return PeriodicBondContext(atoms: atoms, atomicNumbers: atomicNumbers, rawNeighbors: rawNeighbors, indexOfAsymmetricAtom: indexOfAsymmetricAtom)
  }

  /// Extracts a thread-safe zeolite T-atom net snapshot from a crystal's asymmetric atoms, unit cell, and bonds.
  public static func extractNet(from asymmetricAtoms: [SKAsymmetricAtom], cell: SKCell, bonds: [SKBondNode], coordinates: SKBuildingBlockAssigner.Coordinates = .fractional) -> ExtractedNet?
  {
    guard let ctx: PeriodicBondContext = buildPeriodicBondContext(from: asymmetricAtoms, bonds: bonds, coordinates: coordinates) else {return nil}
    let atoms: [SKAtomCopy] = ctx.atoms
    let atomicNumbers: [Int] = ctx.atomicNumbers
    let rawNeighbors: [[(index: Int, shift: SIMD3<Int32>)]] = ctx.rawNeighbors
    let isOxygen: [Bool] = atomicNumbers.map{$0 == 8}

    var vertexOfAtom: [Int] = Array(repeating: -1, count: atomicNumbers.count)
    var atomOfVertex: [Int] = []
    for index in atomicNumbers.indices where tetrahedralAtomicNumbers.contains(atomicNumbers[index])
    {
      let heavyNeighbors: [Int] = rawNeighbors[index].map{$0.index}.filter{atomicNumbers[$0] != 1}
      let numberOfOxygens: Int = heavyNeighbors.filter{isOxygen[$0]}.count
      if heavyNeighbors.count <= 4 && numberOfOxygens >= 3
      {
        vertexOfAtom[index] = atomOfVertex.count
        atomOfVertex.append(index)
      }
      else if numberOfOxygens > 0
      {
        return nil
      }
    }
    guard !atomOfVertex.isEmpty else {return nil}

    var links: [Link] = []
    var asymmetricAtomIndicesOfLink: [[Int]] = []
    var degree: [Int] = Array(repeating: 0, count: atomOfVertex.count)
    for oxygen in atomicNumbers.indices where isOxygen[oxygen]
    {
      let bridged: [(index: Int, shift: SIMD3<Int32>)] = rawNeighbors[oxygen].filter{vertexOfAtom[$0.index] >= 0}
      guard bridged.count <= 2 else {return nil}
      guard bridged.count == 2 else {continue}
      let v1: Int = vertexOfAtom[bridged[0].index]
      let v2: Int = vertexOfAtom[bridged[1].index]
      links.append(Link(vertex1: v1, vertex2: v2, shift: bridged[1].shift &- bridged[0].shift, symmetryClass: 0))
      if let asymIdx: Int = ctx.indexOfAsymmetricAtom[ObjectIdentifier(atoms[oxygen].asymmetricParentAtom)]
      {
        asymmetricAtomIndicesOfLink.append([asymIdx])
      }
      else
      {
        asymmetricAtomIndicesOfLink.append([])
      }
      degree[v1] += 1
      degree[v2] += 1
    }
    guard degree.allSatisfy({$0 >= 3}) else {return nil}

    let fractionalPositions: [SIMD3<Double>] = atomOfVertex.map{index in
      switch coordinates
      {
      case .fractional:
        return atoms[index].position
      case let .cartesian(c):
        return c.convertToFractional(atoms[index].position)
      case .nonPeriodic:
        return atoms[index].position
      }
    }
    let asymmetricAtomIndexOfVertex: [Int] = atomOfVertex.map{ctx.indexOfAsymmetricAtom[ObjectIdentifier(atoms[$0].asymmetricParentAtom)] ?? -1}

    return ExtractedNet(
      fractionalPositions: fractionalPositions,
      cell: SKCell(cell: cell),
      links: links,
      asymmetricAtomIndexOfVertex: asymmetricAtomIndexOfVertex,
      asymmetricAtomIndicesOfLink: asymmetricAtomIndicesOfLink
    )
  }

  /// Extracts a thread-safe ZIF metal–linker–metal net snapshot from a crystal's asymmetric atoms, unit cell, and bonds.
  ///
  /// Framework metal nodes (e.g. Zn, Co, Cu, Cd, In, Li, B) coordinated to >= 3 nitrogens become net vertices, and each
  /// connected organic fragment (imidazolate, benzimidazolate, purinate, etc.) bridging exactly two periodic metal sites
  /// becomes a net link carrying all of its constituent asymmetric atom indices.
  public static func extractZIFNet(from asymmetricAtoms: [SKAsymmetricAtom], cell: SKCell, bonds: [SKBondNode], coordinates: SKBuildingBlockAssigner.Coordinates = .fractional) -> ExtractedNet?
  {
    guard let ctx: PeriodicBondContext = buildPeriodicBondContext(from: asymmetricAtoms, bonds: bonds, coordinates: coordinates) else {return nil}
    let atoms: [SKAtomCopy] = ctx.atoms
    let atomicNumbers: [Int] = ctx.atomicNumbers
    let rawNeighbors: [[(index: Int, shift: SIMD3<Int32>)]] = ctx.rawNeighbors
    let nonmetals: Set<Int> = SKBondGraph.nonmetalAtomicNumbers

    var vertexOfAtom: [Int] = Array(repeating: -1, count: atomicNumbers.count)
    var atomOfVertex: [Int] = []
    for index in atomicNumbers.indices
    {
      let z: Int = atomicNumbers[index]
      // Metal nodes (Zn, Co, In, Cd, Cu, Li, ...) plus boron in boron imidazolate frameworks (BIFs).
      guard !nonmetals.contains(z) || z == 5 else {continue}
      let heavyNeighbors: [Int] = rawNeighbors[index].map{$0.index}.filter{atomicNumbers[$0] != 1}
      let numberOfNitrogens: Int = heavyNeighbors.filter{atomicNumbers[$0] == 7}.count
      if numberOfNitrogens >= 3 && heavyNeighbors.count <= 6
      {
        vertexOfAtom[index] = atomOfVertex.count
        atomOfVertex.append(index)
      }
    }
    guard !atomOfVertex.isEmpty else {return nil}

    // Partition all non-vertex atoms into connected organic fragments, unwrapping periodic cell offsets along each fragment.
    var visited: [Bool] = Array(repeating: false, count: atomicNumbers.count)
    var cellOffset: [SIMD3<Int32>] = Array(repeating: SIMD3<Int32>(0, 0, 0), count: atomicNumbers.count)
    var links: [Link] = []
    var asymmetricAtomIndicesOfLink: [[Int]] = []
    var seenCanonicalLinks: Set<CanonicalEdge> = []
    var degree: [Int] = Array(repeating: 0, count: atomOfVertex.count)

    for seed in atomicNumbers.indices where vertexOfAtom[seed] < 0 && !visited[seed]
    {
      visited[seed] = true
      cellOffset[seed] = SIMD3<Int32>(0, 0, 0)
      var queue: [Int] = [seed]
      var endpoints: [Site] = []
      var endpointSet: Set<Site> = []
      var fragmentAsymIndices: Set<Int> = []
      var head: Int = 0

      while head < queue.count
      {
        let u: Int = queue[head]
        head += 1
        if let asymIdx: Int = ctx.indexOfAsymmetricAtom[ObjectIdentifier(atoms[u].asymmetricParentAtom)]
        {
          fragmentAsymIndices.insert(asymIdx)
        }
        let uCell: SIMD3<Int32> = cellOffset[u]
        for (nbr, shift) in rawNeighbors[u]
        {
          let vIdx: Int = vertexOfAtom[nbr]
          if vIdx >= 0
          {
            let site: Site = Site(vertex: vIdx, cell: uCell &+ shift)
            if endpointSet.insert(site).inserted
            {
              endpoints.append(site)
            }
          }
          else if !visited[nbr]
          {
            visited[nbr] = true
            cellOffset[nbr] = uCell &+ shift
            queue.append(nbr)
          }
        }
      }

      if endpoints.count > 2
      {
        // Multi-topic organic linker (not a simple ZIF bridge)
        return nil
      }
      guard endpoints.count == 2 else {continue}

      let s0: Site = endpoints[0]
      let s1: Site = endpoints[1]
      let shift: SIMD3<Int32> = s1.cell &- s0.cell
      let (ce, _, _) = canonicalEdge(Site(vertex: s0.vertex, cell: SIMD3<Int32>(0, 0, 0)), Site(vertex: s1.vertex, cell: shift))
      guard seenCanonicalLinks.insert(ce).inserted else {continue}

      links.append(Link(vertex1: s0.vertex, vertex2: s1.vertex, shift: shift, symmetryClass: 0))
      asymmetricAtomIndicesOfLink.append(fragmentAsymIndices.sorted())
      degree[s0.vertex] += 1
      degree[s1.vertex] += 1
    }

    guard !links.isEmpty, degree.allSatisfy({$0 >= 3}) else {return nil}

    let fractionalPositions: [SIMD3<Double>] = atomOfVertex.map{index in
      switch coordinates
      {
      case .fractional:
        return atoms[index].position
      case let .cartesian(c):
        return c.convertToFractional(atoms[index].position)
      case .nonPeriodic:
        return atoms[index].position
      }
    }
    let asymmetricAtomIndexOfVertex: [Int] = atomOfVertex.map{ctx.indexOfAsymmetricAtom[ObjectIdentifier(atoms[$0].asymmetricParentAtom)] ?? -1}

    return ExtractedNet(
      fractionalPositions: fractionalPositions,
      cell: SKCell(cell: cell),
      links: links,
      asymmetricAtomIndexOfVertex: asymmetricAtomIndexOfVertex,
      asymmetricAtomIndicesOfLink: asymmetricAtomIndicesOfLink
    )
  }

  /// Computes the natural tiling from an extracted net snapshot together with the asymmetric atom indices
  /// (nodes and cage-edge bridging atoms/linkers) belonging to each tile and tile type.
  public static func compute(extractedNet: ExtractedNet, maximumRingSize: Int = 20, cancelHandler: () -> Bool = {return false}) -> MappedTiling?
  {
    guard let tiling: NaturalTiling = compute(fractionalPositions: extractedNet.fractionalPositions, cell: extractedNet.cell, links: extractedNet.links, maximumRingSize: maximumRingSize, cancelHandler: cancelHandler) else
    {
      return nil
    }

    // Index bridging atom/linker asymmetric atom indices by canonical periodic edge
    var bridgeAsymByEdge: [CanonicalEdge: [Int]] = [:]
    for (linkIndex, link) in extractedNet.links.enumerated()
    {
      let asymList: [Int] = extractedNet.asymmetricAtomIndicesOfLink[linkIndex]
      guard !asymList.isEmpty else {continue}
      let (ce, _, _) = canonicalEdge(Site(vertex: link.vertex1, cell: SIMD3<Int32>(0, 0, 0)), Site(vertex: link.vertex2, cell: link.shift))
      bridgeAsymByEdge[ce, default: []].append(contentsOf: asymList)
    }

    var tileAsymIndices: [[Int]] = []
    tileAsymIndices.reserveCapacity(tiling.tiles.count)
    for tile in tiling.tiles
    {
      var indices: Set<Int> = []
      for vertex in tile.vertices
      {
        let asymIdx: Int = extractedNet.asymmetricAtomIndexOfVertex[vertex]
        if asymIdx >= 0 {indices.insert(asymIdx)}
      }
      for face in tile.faces
      {
        let count: Int = face.sites.count
        for k in 0..<count
        {
          let (ce, _, _) = canonicalEdge(face.sites[k], face.sites[(k + 1) % count])
          if let bridgeIndices: [Int] = bridgeAsymByEdge[ce]
          {
            for bIdx in bridgeIndices where bIdx >= 0 {indices.insert(bIdx)}
          }
        }
      }
      tileAsymIndices.append(indices.sorted())
    }

    let tileTypeAsymIndices: [[Int]] = tiling.tileTypes.map{tileType in
      var union: Set<Int> = []
      for tileIndex in tileType.tileIndices
      {
        union.formUnion(tileAsymIndices[tileIndex])
      }
      return union.sorted()
    }

    return MappedTiling(
      tiling: tiling,
      fractionalPositions: extractedNet.fractionalPositions,
      tileAsymmetricAtomIndices: tileAsymIndices,
      tileTypeAsymmetricAtomIndices: tileTypeAsymIndices)
  }

  /// Extracts the zeolite T-atom net from a crystal's asymmetric atoms, unit cell, and bonds and computes its natural tiling.
  public static func compute(from asymmetricAtoms: [SKAsymmetricAtom], cell: SKCell, bonds: [SKBondNode], coordinates: SKBuildingBlockAssigner.Coordinates = .fractional, maximumRingSize: Int = 20, cancelHandler: () -> Bool = {return false}) -> NaturalTiling?
  {
    guard let extracted: ExtractedNet = extractNet(from: asymmetricAtoms, cell: cell, bonds: bonds, coordinates: coordinates) else {return nil}
    return compute(fractionalPositions: extracted.fractionalPositions, cell: extracted.cell, links: extracted.links, maximumRingSize: maximumRingSize, cancelHandler: cancelHandler)
  }
}
