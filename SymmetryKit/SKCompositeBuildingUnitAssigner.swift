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

// Detects and partitions zeolite nets into official IZA-SC Composite Building Units (CBUs).
// Unlike Secondary Building Units (SBUs), CBUs include larger polyhedral cages, cavities, double rings, and open
// structural subunits (5 to 48 T-atoms, lowercase 3-character IZA codes such as `d4r`, `d6r`, `sod`, `can`, `mtn`,
// `lta`, `mor`, `cas`), are not required to be achiral, and are not required to partition the entire framework by a
// single unit type. They are therefore well-suited for complex, multi-SBU, post-2007 IZA, and hypothetical zeolites.
//
// Two operations are provided:
//   - `detect`: finds all official IZA CBUs present in the periodic T-atom net (using fast ring-size pre-filtering and
//     maximum-back-degree vertex ordering so even 48-T cages match in milliseconds).
//   - `assign`: partitions the T-atoms into disjoint CBUs for building-block grouping — first checking whether a single
//     CBU type gives a symmetry-respecting exact cover, and otherwise performing iterative symmetry-consistent maximal
//     disjoint packing of characteristic CBUs plus any remaining linking T-atoms.

public enum SKCompositeBuildingUnitAssigner
{
  public typealias Link = SKSecondaryBuildingUnitAssigner.Link

  /// An official IZA Composite Building Unit detected in the net
  public struct DetectedUnit
  {
    /// official lowercase 3-character IZA code, like "d6r", "sod", "mtn", "mor"
    public let symbol: String
    /// IZA face symbol for closed cages/cavities, like "[4^6.6^8]" or "[5^12]", or empty for open CBUs
    public let faceSymbol: String
    /// human-readable description, like "sodalite cage [4^6.6^8]"
    public let unitDescription: String
    /// number of T-atoms in the unit
    public let size: Int
    /// every distinct occurrence in the unit cell (vertex indices)
    public let occurrences: [[Int]]
  }

  /// One kind of CBU in a disjoint building-block partition
  public struct UnitGroup
  {
    public let symbol: String
    public let unitDescription: String
    public let units: [[Int]]
  }

  /// A disjoint partition of a zeolite net into Composite Building Units (plus any remaining linking T-atoms)
  public struct Assignment
  {
    public let groups: [UnitGroup]
    /// vertices not covered by any chosen CBU (e.g. linking T-atoms between cages)
    public let linkingVertices: [Int]
    /// per link, in the order they were given: the (group, unit) it is inside of, or nil if bridging
    public let unitOfLink: [(group: Int, unit: Int)?]
  }

  // MARK: Official IZA Composite Building Units (53 verified topologies)
  // =====================================================================

  private struct Template
  {
    let symbol: String
    let faceSymbol: String
    let unitDescription: String
    let size: Int
    let isClosedCage: Bool
    let adjacency: [[Bool]]
    /// for each vertex i in search order, all earlier vertices j < i adjacent to i
    let backNeighbors: [[Int]]
    /// bitmask of backNeighbors[i] (bit j set iff j < i and adjacency[j][i])
    let backNeighborMask: [UInt64]
    /// degree of each vertex i in the template
    let vertexDegree: [Int]
    /// bitmask of face sizes <= 8 containing vertex i (bit s set iff i lies on an s-ring face)
    let vertexRingMask: [UInt16]
    /// shortest-path distance constraints (earlier < i, exact graph distance >= 2) from faces containing both
    let faceDistanceChecks: [[(earlier: Int, distance: Int)]]
    /// fundamental rings/faces in the reordered vertex indexing
    let faces: [[Int]]
    /// distinct ring sizes appearing in `faces` (used for O(1) pre-filtering)
    let requiredRingSizes: Set<Int>
    /// largest face size (determines required BFS depth)
    let maximumFaceSize: Int

    init(symbol: String, faceSymbol: String, description: String, size: Int, links: [(Int, Int)], faces: [[Int]], isClosedCage: Bool)
    {
      precondition(size <= 63, "CBU template \(symbol) exceeds 63-vertex bitmask capacity")
      self.symbol = symbol
      self.faceSymbol = faceSymbol
      self.unitDescription = description
      self.size = size
      self.isClosedCage = isClosedCage

      var rawNeighbors: [Set<Int>] = Array(repeating: [], count: size)
      for (u, v) in links
      {
        rawNeighbors[u].insert(v)
        rawNeighbors[v].insert(u)
      }

      var rawFacesOfVertex: [[Int]] = Array(repeating: [], count: size)
      for (faceIndex, face) in faces.enumerated()
      {
        for v in face {rawFacesOfVertex[v].append(faceIndex)}
      }

      // Order vertices starting from the smallest face, then greedily pick the unplaced vertex that maximizes
      // already-placed neighbors and closes the smallest partially-placed face earliest.
      var permutation: [Int] = []
      permutation.reserveCapacity(size)
      var isPlaced: [Bool] = Array(repeating: false, count: size)
      if let seedFace: [Int] = faces.min(by: {$0.count < $1.count})
      {
        for vertex in seedFace where !isPlaced[vertex]
        {
          permutation.append(vertex)
          isPlaced[vertex] = true
        }
      }
      else
      {
        permutation.append(0)
        isPlaced[0] = true
      }

      while permutation.count < size
      {
        var bestVertex: Int = -1
        var bestBackCount: Int = -1
        var bestFaceRemaining: Int = Int.max
        var bestFaceSize: Int = Int.max
        var bestDegree: Int = -1
        for vertex in 0..<size where !isPlaced[vertex]
        {
          let backCount: Int = rawNeighbors[vertex].filter{isPlaced[$0]}.count
          guard backCount > 0 else {continue}

          var minRemaining: Int = Int.max
          var minFaceSize: Int = Int.max
          for faceIndex in rawFacesOfVertex[vertex]
          {
            let face: [Int] = faces[faceIndex]
            var remaining: Int = 0
            for v in face where !isPlaced[v] {remaining += 1}
            if remaining < face.count
            {
              if remaining < minRemaining || (remaining == minRemaining && face.count < minFaceSize)
              {
                minRemaining = remaining
                minFaceSize = face.count
              }
            }
          }

          let degree: Int = rawNeighbors[vertex].count
          let isBetter: Bool
          if backCount != bestBackCount {isBetter = backCount > bestBackCount}
          else if minRemaining != bestFaceRemaining {isBetter = minRemaining < bestFaceRemaining}
          else if minFaceSize != bestFaceSize {isBetter = minFaceSize < bestFaceSize}
          else {isBetter = degree > bestDegree}

          if isBetter
          {
            bestBackCount = backCount
            bestFaceRemaining = minRemaining
            bestFaceSize = minFaceSize
            bestDegree = degree
            bestVertex = vertex
          }
        }
        precondition(bestVertex >= 0, "CBU template \(symbol) is disconnected")
        permutation.append(bestVertex)
        isPlaced[bestVertex] = true
      }

      var inverse: [Int] = Array(repeating: 0, count: size)
      for (newIndex, oldIndex) in permutation.enumerated()
      {
        inverse[oldIndex] = newIndex
      }

      var adjacency: [[Bool]] = Array(repeating: Array(repeating: false, count: size), count: size)
      for (u, v) in links
      {
        let nu: Int = inverse[u]
        let nv: Int = inverse[v]
        adjacency[nu][nv] = true
        adjacency[nv][nu] = true
      }
      self.adjacency = adjacency

      let backNeighbors: [[Int]] = (0..<size).map{index in (0..<index).filter{adjacency[$0][index]}}
      self.backNeighbors = backNeighbors
      self.backNeighborMask = backNeighbors.map{backs in
        var mask: UInt64 = 0
        for earlier in backs {mask |= (UInt64(1) << earlier)}
        return mask
      }
      self.vertexDegree = (0..<size).map{index in adjacency[index].filter{$0}.count}

      let reorderedFaces: [[Int]] = faces.map{$0.map{inverse[$0]}}
      self.faces = reorderedFaces

      var vRingMask: [UInt16] = Array(repeating: 0, count: size)
      var distCheckSets: [Set<SIMD2<Int>>] = Array(repeating: [], count: size)
      for face in reorderedFaces
      {
        let faceSize: Int = face.count
        if faceSize <= 8
        {
          let bit: UInt16 = UInt16(1) << faceSize
          for v in face {vRingMask[v] |= bit}
        }
        for i in 0..<faceSize
        {
          for j in (i + 1)..<faceSize
          {
            let along: Int = min(j - i, faceSize - (j - i))
            guard along >= 2 else {continue}
            let a: Int = face[i]
            let b: Int = face[j]
            if a < b {distCheckSets[b].insert(SIMD2<Int>(a, along))}
            else {distCheckSets[a].insert(SIMD2<Int>(b, along))}
          }
        }
      }
      self.vertexRingMask = vRingMask
      self.faceDistanceChecks = distCheckSets.map{set in
        set.map{(earlier: $0.x, distance: $0.y)}.sorted{
          if $0.earlier != $1.earlier {return $0.earlier < $1.earlier}
          return $0.distance < $1.distance
        }
      }
      self.requiredRingSizes = Set(faces.map{$0.count})
      self.maximumFaceSize = faces.map{$0.count}.max() ?? 0
    }
  }

  private static let templates: [Template] = [
    Template(symbol: "d3r", faceSymbol: "[3^2.4^3]", description: "double 3-ring [3^2.4^3]", size: 6, links: [(0, 1), (1, 2), (2, 0), (3, 4), (4, 5), (5, 3), (0, 3), (1, 4), (2, 5)], faces: [[0, 1, 2], [3, 4, 5], [0, 1, 4, 3], [1, 2, 5, 4], [2, 0, 3, 5]], isClosedCage: true),
    Template(symbol: "d4r", faceSymbol: "[4^6]", description: "double 4-ring [4^6]", size: 8, links: [(0, 3), (0, 5), (0, 4), (1, 6), (1, 4), (1, 5), (2, 5), (2, 6), (2, 3), (3, 7), (4, 7), (6, 7)], faces: [[0, 3, 2, 5], [0, 3, 7, 4], [6, 2, 3, 7], [1, 6, 2, 5], [0, 5, 1, 4], [4, 7, 6, 1]], isClosedCage: true),
    Template(symbol: "mor", faceSymbol: "[5^4]", description: "mordenite unit [5^4]", size: 8, links: [(0, 4), (0, 1), (0, 3), (1, 7), (1, 5), (2, 7), (2, 4), (2, 6), (3, 6), (5, 6)], faces: [[7, 2, 4, 0, 1], [7, 2, 6, 5, 1], [5, 1, 0, 3, 6], [4, 2, 6, 3, 0]], isClosedCage: true),
    Template(symbol: "bre", faceSymbol: "[4^2.5^4]", description: "brewsterite unit [4^2.5^4]", size: 10, links: [(0, 1), (0, 7), (0, 9), (1, 3), (2, 8), (2, 3), (2, 9), (3, 5), (4, 7), (4, 9), (4, 6), (5, 8), (5, 7), (6, 8)], faces: [[8, 2, 3, 5], [8, 6, 4, 9, 2], [8, 6, 4, 7, 5], [0, 1, 3, 2, 9], [0, 1, 3, 5, 7], [0, 7, 4, 9]], isClosedCage: true),
    Template(symbol: "d5r", faceSymbol: "[4^5.5^2]", description: "double 5-ring [4^5.5^2]", size: 10, links: [(0, 3), (0, 2), (0, 4), (1, 2), (1, 7), (1, 9), (2, 5), (3, 8), (3, 7), (4, 5), (4, 8), (5, 9), (6, 8), (6, 9), (6, 7)], faces: [[3, 8, 6, 7], [3, 8, 4, 0], [5, 9, 6, 8, 4], [7, 1, 9, 6], [5, 2, 0, 4], [3, 7, 1, 2, 0], [5, 2, 1, 9]], isClosedCage: true),
    Template(symbol: "jbw", faceSymbol: "[6^4]", description: "JBW unit [6^4]", size: 10, links: [(0, 3), (0, 2), (1, 4), (1, 2), (2, 5), (3, 9), (3, 6), (4, 8), (4, 6), (5, 7), (7, 9), (7, 8)], faces: [[9, 3, 0, 2, 5, 7], [9, 3, 6, 4, 8, 7], [0, 3, 6, 4, 1, 2], [8, 4, 1, 2, 5, 7]], isClosedCage: true),
    Template(symbol: "afi", faceSymbol: "[6^5]", description: "AFI unit [6^5]", size: 12, links: [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 0), (6, 7), (7, 8), (8, 9), (9, 10), (10, 11), (11, 6), (0, 6), (2, 8), (4, 10)], faces: [[0, 1, 2, 3, 4, 5], [6, 7, 8, 9, 10, 11], [0, 1, 2, 8, 7, 6], [2, 3, 4, 10, 9, 8], [4, 5, 0, 6, 11, 10]], isClosedCage: true),
    Template(symbol: "ats", faceSymbol: "[4^2.6^4]", description: "ATS unit [4^2.6^4]", size: 12, links: [(0, 5), (0, 9), (1, 11), (1, 6), (1, 2), (2, 3), (2, 4), (3, 9), (4, 5), (4, 6), (5, 10), (6, 10), (7, 8), (7, 11), (7, 9), (8, 10)], faces: [[10, 6, 4, 5], [10, 8, 7, 11, 1, 6], [10, 8, 7, 9, 0, 5], [4, 2, 3, 9, 0, 5], [1, 11, 7, 9, 3, 2], [1, 6, 4, 2]], isClosedCage: true),
    Template(symbol: "d6r", faceSymbol: "[4^6.6^2]", description: "double 6-ring [4^6.6^2]", size: 12, links: [(0, 8), (0, 4), (0, 10), (1, 6), (1, 7), (1, 3), (2, 11), (2, 10), (2, 9), (3, 9), (3, 11), (4, 7), (4, 6), (5, 10), (5, 8), (5, 11), (6, 9), (7, 8)], faces: [[4, 7, 1, 6], [4, 7, 8, 0], [7, 1, 3, 11, 5, 8], [3, 9, 6, 1], [4, 0, 10, 2, 9, 6], [10, 5, 8, 0], [3, 9, 2, 11], [10, 5, 11, 2]], isClosedCage: true),
    Template(symbol: "lau", faceSymbol: "[4^2.6^4]", description: "laumontite unit [4^2.6^4]", size: 12, links: [(0, 4), (0, 5), (1, 3), (1, 8), (1, 4), (2, 7), (2, 11), (2, 9), (3, 9), (4, 6), (5, 11), (5, 9), (6, 10), (6, 8), (7, 8), (10, 11)], faces: [[11, 5, 9, 2], [6, 10, 11, 5, 0, 4], [6, 10, 11, 2, 7, 8], [8, 7, 2, 9, 3, 1], [6, 4, 1, 8], [1, 3, 9, 5, 0, 4]], isClosedCage: true),
    Template(symbol: "rth", faceSymbol: "[4^4.5^4]", description: "RTH cage [4^4.5^4]", size: 12, links: [(0, 10), (0, 8), (0, 11), (1, 6), (1, 11), (1, 3), (2, 3), (2, 9), (2, 5), (3, 7), (4, 10), (4, 5), (4, 8), (5, 6), (6, 8), (7, 11), (7, 9), (9, 10)], faces: [[10, 0, 8, 4], [10, 9, 7, 11, 0], [10, 9, 2, 5, 4], [6, 8, 4, 5], [1, 6, 5, 2, 3], [1, 6, 8, 0, 11], [1, 11, 7, 3], [9, 7, 3, 2]], isClosedCage: true),
    Template(symbol: "stf", faceSymbol: "[4.5^6]", description: "STF cage [4.5^6]", size: 12, links: [(0, 1), (0, 7), (0, 2), (1, 4), (1, 3), (2, 4), (2, 6), (3, 8), (3, 10), (4, 9), (5, 6), (5, 9), (5, 8), (6, 11), (7, 8), (7, 11), (9, 10)], faces: [[0, 1, 4, 2], [3, 1, 0, 7, 8], [11, 7, 0, 2, 6], [6, 2, 4, 9, 5], [11, 7, 8, 5, 6], [3, 8, 5, 9, 10], [3, 1, 4, 9, 10]], isClosedCage: true),
    Template(symbol: "abw", faceSymbol: "[4^2.6^2.8^2]", description: "ABW unit [4^2.6^2.8^2]", size: 14, links: [(0, 10), (0, 13), (0, 5), (1, 9), (1, 8), (2, 4), (2, 8), (2, 7), (3, 8), (3, 4), (3, 13), (4, 6), (5, 12), (6, 7), (6, 10), (7, 11), (9, 11), (9, 12)], faces: [[0, 10, 6, 4, 3, 13], [9, 11, 7, 6, 10, 0, 5, 12], [6, 7, 2, 4], [3, 8, 2, 4], [9, 1, 8, 3, 13, 0, 5, 12], [9, 1, 8, 2, 7, 11]], isClosedCage: true),
    Template(symbol: "bph", faceSymbol: "[4^6.6^3]", description: "BPH cage [4^6.6^3]", size: 14, links: [(0, 2), (0, 12), (0, 5), (1, 7), (1, 9), (1, 11), (2, 8), (2, 10), (3, 13), (3, 6), (3, 8), (4, 12), (4, 5), (4, 11), (5, 10), (6, 11), (6, 9), (7, 13), (7, 10), (8, 12), (9, 13)], faces: [[2, 8, 12, 0], [2, 8, 3, 13, 7, 10], [2, 0, 5, 10], [1, 7, 10, 5, 4, 11], [12, 4, 5, 0], [12, 4, 11, 6, 3, 8], [1, 9, 6, 11], [1, 7, 13, 9], [13, 3, 6, 9]], isClosedCage: true),
    Template(symbol: "mfi", faceSymbol: "[5^8]", description: "pentasil cage [5^8]", size: 14, links: [(0, 1), (0, 6), (1, 9), (1, 2), (2, 10), (2, 12), (3, 10), (3, 8), (3, 7), (4, 12), (4, 9), (4, 11), (5, 6), (5, 8), (5, 9), (6, 10), (7, 13), (7, 12), (8, 11), (11, 13)], faces: [[1, 0, 6, 10, 2], [1, 0, 6, 5, 9], [1, 9, 4, 12, 2], [3, 10, 6, 5, 8], [3, 10, 2, 12, 7], [3, 8, 11, 13, 7], [8, 5, 9, 4, 11], [13, 11, 4, 12, 7]], isClosedCage: true),
    Template(symbol: "mtw", faceSymbol: "[4^2.5^4.6^2]", description: "MTW unit [4^2.5^4.6^2]", size: 14, links: [(0, 4), (0, 9), (0, 8), (1, 12), (1, 4), (1, 2), (2, 6), (3, 8), (3, 6), (3, 4), (5, 7), (5, 6), (5, 12), (7, 13), (7, 10), (8, 10), (9, 13), (9, 11), (10, 11), (12, 13)], faces: [[13, 12, 5, 7], [13, 12, 1, 4, 0, 9], [13, 9, 11, 10, 7], [5, 7, 10, 8, 3, 6], [5, 6, 2, 1, 12], [3, 6, 2, 1, 4], [0, 4, 3, 8], [0, 9, 11, 10, 8]], isClosedCage: true),
    Template(symbol: "sgt", faceSymbol: "[4^3.5^6]", description: "sigma-2 cage [4^3.5^6]", size: 14, links: [(0, 5), (0, 12), (0, 6), (1, 3), (1, 8), (1, 10), (2, 12), (2, 13), (2, 4), (3, 9), (3, 4), (4, 8), (5, 13), (5, 11), (6, 7), (6, 10), (7, 8), (7, 12), (9, 13), (9, 11), (10, 11)], faces: [[0, 12, 7, 6], [0, 5, 13, 2, 12], [7, 8, 4, 2, 12], [0, 5, 11, 10, 6], [5, 13, 9, 11], [9, 3, 1, 10, 11], [6, 7, 8, 1, 10], [8, 1, 3, 4], [9, 3, 4, 2, 13]], isClosedCage: true),
    Template(symbol: "non", faceSymbol: "[4.5^8]", description: "nonasil cage [4.5^8]", size: 15, links: [(0, 7), (0, 1), (0, 3), (1, 6), (1, 12), (2, 9), (2, 12), (2, 6), (3, 5), (3, 8), (4, 9), (4, 10), (4, 8), (5, 13), (5, 6), (7, 10), (7, 11), (8, 14), (8, 11), (9, 13), (10, 12), (13, 14)], faces: [[1, 6, 2, 12], [0, 1, 6, 5, 3], [0, 7, 10, 12, 1], [9, 2, 12, 10, 4], [10, 7, 11, 8, 4], [0, 7, 11, 8, 3], [9, 13, 14, 8, 4], [9, 13, 5, 6, 2], [5, 13, 14, 8, 3]], isClosedCage: true),
    Template(symbol: "afr", faceSymbol: "[4^4.6^2.8^2]", description: "AFR cage [4^4.6^2.8^2]", size: 16, links: [(0, 1), (0, 9), (0, 8), (1, 10), (1, 7), (2, 15), (2, 14), (3, 10), (3, 6), (3, 13), (4, 15), (4, 8), (4, 9), (5, 8), (5, 11), (5, 15), (6, 12), (6, 14), (7, 9), (7, 12), (11, 13), (13, 14)], faces: [[1, 0, 9, 7], [1, 0, 8, 5, 11, 13, 3, 10], [1, 10, 3, 6, 12, 7], [15, 4, 9, 7, 12, 6, 14, 2], [4, 8, 0, 9], [15, 4, 8, 5], [15, 2, 14, 13, 11, 5], [14, 13, 3, 6]], isClosedCage: true),
    Template(symbol: "aww", faceSymbol: "[4^6.6^4]", description: "AWW cage [4^6.6^4]", size: 16, links: [(0, 5), (0, 4), (0, 8), (1, 3), (1, 6), (1, 11), (2, 12), (2, 11), (2, 6), (3, 9), (3, 5), (4, 13), (4, 10), (5, 15), (6, 9), (7, 12), (7, 11), (7, 15), (8, 15), (8, 10), (9, 13), (10, 14), (12, 14), (13, 14)], faces: [[15, 5, 0, 8], [15, 5, 3, 1, 11, 7], [15, 8, 10, 14, 12, 7], [0, 4, 10, 8], [7, 12, 2, 11], [13, 14, 12, 2, 6, 9], [13, 4, 0, 5, 3, 9], [13, 14, 10, 4], [1, 6, 2, 11], [9, 3, 1, 6]], isClosedCage: true),
    Template(symbol: "d8r", faceSymbol: "[4^8.8^2]", description: "double 8-ring [4^8.8^2]", size: 16, links: [(0, 7), (0, 6), (0, 15), (1, 2), (1, 14), (1, 12), (2, 11), (2, 4), (3, 10), (3, 5), (3, 8), (4, 12), (4, 7), (5, 14), (5, 9), (6, 8), (6, 10), (7, 11), (8, 9), (9, 13), (10, 15), (11, 15), (12, 13), (13, 14)], faces: [[15, 11, 7, 0], [15, 11, 2, 1, 14, 5, 3, 10], [15, 10, 6, 0], [6, 8, 9, 13, 12, 4, 7, 0], [2, 11, 7, 4], [3, 10, 6, 8], [3, 5, 9, 8], [14, 5, 9, 13], [14, 1, 12, 13], [2, 1, 12, 4]], isClosedCage: true),
    Template(symbol: "ddr", faceSymbol: "[4^3.5^6.6]", description: "deca-dodecasil cage [4^3.5^6.6]", size: 16, links: [(0, 5), (0, 12), (0, 6), (1, 9), (1, 15), (1, 2), (2, 3), (2, 4), (3, 15), (3, 6), (4, 13), (4, 8), (5, 15), (5, 11), (6, 10), (7, 14), (7, 13), (7, 8), (8, 10), (9, 13), (9, 11), (10, 12), (11, 14), (12, 14)], faces: [[15, 1, 2, 3], [15, 5, 11, 9, 1], [15, 5, 0, 6, 3], [12, 14, 11, 5, 0], [12, 0, 6, 10], [13, 9, 1, 2, 4], [12, 14, 7, 8, 10], [2, 3, 6, 10, 8, 4], [13, 7, 8, 4], [13, 9, 11, 14, 7]], isClosedCage: true),
    Template(symbol: "imf", faceSymbol: "[5^4.6^4]", description: "IMF cage [5^4.6^4]", size: 16, links: [(0, 11), (0, 5), (0, 10), (1, 15), (1, 10), (1, 12), (2, 11), (2, 4), (2, 6), (3, 5), (3, 8), (4, 10), (5, 14), (6, 9), (6, 12), (7, 14), (7, 13), (8, 11), (8, 13), (9, 15), (9, 13), (14, 15)], faces: [[12, 1, 15, 9, 6], [12, 1, 10, 4, 2, 6], [6, 9, 13, 8, 11, 2], [7, 14, 15, 9, 13], [4, 10, 0, 11, 2], [3, 5, 0, 11, 8], [3, 5, 14, 7, 13, 8], [1, 15, 14, 5, 0, 10]], isClosedCage: true),
    Template(symbol: "rte", faceSymbol: "[4^4.5^4.6^2]", description: "RTE cage [4^4.5^4.6^2]", size: 16, links: [(0, 12), (0, 8), (0, 15), (1, 6), (1, 11), (1, 9), (2, 15), (2, 3), (2, 8), (3, 5), (3, 11), (4, 10), (4, 14), (4, 5), (5, 6), (6, 10), (7, 15), (7, 11), (7, 12), (8, 14), (9, 10), (9, 13), (12, 13), (13, 14)], faces: [[15, 7, 12, 0], [15, 7, 11, 3, 2], [1, 11, 7, 12, 13, 9], [8, 0, 12, 13, 14], [15, 2, 8, 0], [2, 3, 5, 4, 14, 8], [1, 6, 5, 3, 11], [1, 6, 10, 9], [10, 4, 14, 13, 9], [6, 5, 4, 10]], isClosedCage: true),
    Template(symbol: "can", faceSymbol: "[4^6.6^5]", description: "cancrinite cage [4^6.6^5]", size: 18, links: [(0, 8), (0, 7), (0, 3), (1, 15), (1, 12), (1, 13), (2, 6), (2, 5), (2, 11), (3, 16), (3, 4), (4, 11), (4, 5), (5, 15), (6, 12), (6, 9), (7, 13), (7, 15), (8, 10), (8, 16), (9, 11), (9, 17), (10, 14), (10, 17), (12, 14), (13, 14), (16, 17)], faces: [[0, 8, 16, 3], [0, 8, 10, 14, 13, 7], [0, 7, 15, 5, 4, 3], [16, 17, 9, 11, 4, 3], [10, 8, 16, 17], [10, 14, 12, 6, 9, 17], [15, 1, 13, 7], [12, 1, 13, 14], [2, 6, 12, 1, 15, 5], [2, 6, 9, 11], [2, 5, 4, 11]], isClosedCage: true),
    Template(symbol: "gis", faceSymbol: "[4^6.8^4]", description: "gismondine cage [4^6.8^4]", size: 20, links: [(0, 8), (0, 19), (0, 13), (1, 13), (1, 8), (1, 12), (2, 6), (2, 11), (2, 5), (3, 17), (3, 11), (3, 6), (4, 16), (4, 9), (5, 13), (6, 10), (7, 9), (7, 10), (7, 19), (8, 15), (9, 15), (11, 14), (12, 18), (14, 17), (14, 18), (15, 19), (16, 18), (16, 17)], faces: [[19, 15, 8, 0], [19, 15, 9, 7], [1, 8, 15, 9, 4, 16, 18, 12], [1, 13, 0, 8], [19, 0, 13, 5, 2, 6, 10, 7], [3, 17, 16, 4, 9, 7, 10, 6], [1, 13, 5, 2, 11, 14, 18, 12], [18, 16, 17, 14], [3, 11, 2, 6], [3, 17, 14, 11]], isClosedCage: true),
    Template(symbol: "mtn", faceSymbol: "[5^12]", description: "pentagonal dodecahedron [5^12]", size: 20, links: [(0, 4), (0, 17), (0, 14), (1, 13), (1, 16), (1, 8), (2, 12), (2, 11), (2, 10), (3, 11), (3, 8), (3, 5), (4, 19), (4, 18), (5, 12), (5, 14), (6, 8), (6, 14), (6, 18), (7, 10), (7, 19), (7, 17), (9, 13), (9, 15), (9, 19), (10, 15), (11, 16), (12, 17), (13, 18), (15, 16)], faces: [[19, 4, 0, 17, 7], [19, 4, 18, 13, 9], [14, 6, 18, 4, 0], [8, 6, 18, 13, 1], [1, 13, 9, 15, 16], [19, 7, 10, 15, 9], [15, 10, 2, 11, 16], [8, 3, 11, 16, 1], [3, 11, 2, 12, 5], [8, 6, 14, 5, 3], [17, 12, 5, 14, 0], [17, 12, 2, 10, 7]], isClosedCage: true),
    Template(symbol: "atn", faceSymbol: "[4^8.6^4.8^2]", description: "ATN cage [4^8.6^4.8^2]", size: 24, links: [(0, 16), (0, 13), (0, 9), (1, 20), (1, 7), (1, 11), (2, 15), (2, 9), (2, 16), (3, 20), (3, 4), (3, 12), (4, 5), (4, 18), (5, 7), (5, 6), (6, 22), (6, 18), (7, 22), (8, 23), (8, 17), (8, 21), (9, 22), (10, 12), (10, 11), (10, 20), (11, 23), (12, 17), (13, 21), (13, 23), (14, 16), (14, 19), (14, 15), (15, 18), (17, 19), (19, 21)], faces: [[23, 8, 21, 13], [23, 8, 17, 12, 10, 11], [23, 11, 1, 7, 22, 9, 0, 13], [0, 16, 14, 19, 21, 13], [17, 8, 21, 19], [0, 16, 2, 9], [14, 16, 2, 15], [17, 12, 3, 4, 18, 15, 14, 19], [3, 20, 10, 12], [1, 20, 10, 11], [1, 20, 3, 4, 5, 7], [18, 6, 5, 4], [22, 6, 18, 15, 2, 9], [22, 6, 5, 7]], isClosedCage: true),
    Template(symbol: "gme", faceSymbol: "[4^9.6^2.8^3]", description: "gmelinite cage [4^9.6^2.8^3]", size: 24, links: [(0, 13), (0, 4), (0, 2), (1, 19), (1, 14), (1, 6), (2, 6), (2, 23), (3, 11), (3, 12), (3, 8), (4, 5), (4, 10), (5, 13), (5, 16), (6, 17), (7, 22), (7, 10), (7, 11), (8, 20), (8, 18), (9, 12), (9, 11), (9, 23), (10, 16), (12, 17), (13, 19), (14, 15), (14, 18), (15, 19), (15, 21), (16, 22), (17, 23), (18, 21), (20, 21), (20, 22)], faces: [[23, 17, 6, 2], [23, 17, 12, 9], [23, 2, 0, 4, 10, 7, 11, 9], [2, 6, 1, 19, 13, 0], [3, 12, 17, 6, 1, 14, 18, 8], [14, 15, 19, 1], [20, 21, 15, 19, 13, 5, 16, 22], [5, 4, 0, 13], [5, 4, 10, 16], [7, 22, 16, 10], [14, 15, 21, 18], [20, 8, 18, 21], [20, 8, 3, 11, 7, 22], [3, 11, 9, 12]], isClosedCage: true),
    Template(symbol: "obw", faceSymbol: "[3^8.8^6]", description: "OBW cage [3^8.8^6]", size: 24, links: [(0, 13), (0, 16), (0, 22), (1, 4), (1, 3), (1, 6), (2, 15), (2, 17), (2, 19), (3, 16), (3, 6), (4, 7), (4, 10), (5, 18), (5, 23), (5, 7), (6, 14), (7, 10), (8, 15), (8, 12), (8, 22), (9, 11), (9, 20), (9, 19), (10, 20), (11, 21), (11, 20), (12, 21), (12, 14), (13, 18), (13, 16), (14, 21), (15, 22), (17, 23), (17, 19), (18, 23)], faces: [[0, 13, 16], [0, 13, 18, 23, 17, 2, 15, 22], [5, 18, 13, 16, 3, 1, 4, 7], [0, 16, 3, 6, 14, 12, 8, 22], [5, 18, 23], [5, 23, 17, 19, 9, 20, 10, 7], [3, 1, 6], [14, 21, 11, 20, 10, 4, 1, 6], [7, 4, 10], [9, 11, 20], [9, 11, 21, 12, 8, 15, 2, 19], [22, 15, 8], [14, 21, 12], [17, 2, 19]], isClosedCage: true),
    Template(symbol: "phi", faceSymbol: "[4^7.8^5]", description: "phillipsite cage [4^7.8^5]", size: 24, links: [(0, 12), (0, 23), (0, 20), (1, 4), (1, 5), (2, 20), (2, 21), (2, 18), (3, 7), (3, 19), (3, 15), (4, 15), (4, 17), (5, 11), (5, 6), (6, 21), (6, 22), (7, 10), (7, 8), (8, 19), (8, 16), (9, 14), (9, 17), (9, 15), (10, 11), (11, 22), (12, 13), (12, 16), (13, 22), (14, 18), (14, 20), (16, 23), (17, 18), (19, 23)], faces: [[23, 19, 8, 16], [23, 19, 3, 15, 9, 14, 20, 0], [19, 8, 7, 3], [10, 7, 3, 15, 4, 1, 5, 11], [10, 7, 8, 16, 12, 13, 22, 11], [5, 11, 22, 6], [23, 16, 12, 0], [2, 21, 6, 5, 1, 4, 17, 18], [2, 20, 0, 12, 13, 22, 6, 21], [14, 18, 2, 20], [9, 14, 18, 17], [9, 17, 4, 15]], isClosedCage: true),
    Template(symbol: "sod", faceSymbol: "[4^6.6^8]", description: "sodalite cage [4^6.6^8]", size: 24, links: [(0, 20), (0, 16), (0, 23), (1, 23), (1, 4), (1, 8), (2, 4), (2, 23), (2, 21), (3, 11), (3, 9), (3, 15), (4, 19), (5, 19), (5, 13), (5, 6), (6, 15), (6, 8), (7, 13), (7, 19), (7, 18), (8, 17), (9, 14), (9, 13), (10, 12), (10, 18), (10, 14), (11, 14), (11, 22), (12, 21), (12, 16), (15, 17), (16, 22), (17, 20), (18, 21), (20, 22)], faces: [[23, 1, 4, 2], [23, 1, 8, 17, 20, 0], [1, 4, 19, 5, 6, 8], [17, 15, 6, 8], [4, 2, 21, 18, 7, 19], [7, 13, 5, 19], [3, 9, 13, 5, 6, 15], [9, 14, 10, 18, 7, 13], [11, 3, 9, 14], [23, 2, 21, 12, 16, 0], [11, 14, 10, 12, 16, 22], [11, 3, 15, 17, 20, 22], [12, 10, 18, 21], [16, 22, 20, 0]], isClosedCage: true),
    Template(symbol: "rut", faceSymbol: "[4^4.5^6.6^5.8]", description: "RUT cage [4^4.5^6.6^5.8]", size: 28, links: [(0, 6), (0, 12), (0, 9), (1, 13), (1, 23), (1, 22), (2, 3), (2, 12), (2, 15), (3, 20), (3, 24), (4, 8), (4, 13), (4, 19), (5, 19), (5, 8), (5, 6), (6, 27), (7, 17), (7, 14), (7, 27), (8, 10), (9, 17), (9, 15), (10, 22), (10, 27), (11, 23), (11, 13), (11, 20), (12, 19), (14, 26), (14, 16), (15, 24), (16, 18), (16, 22), (17, 26), (18, 23), (18, 21), (20, 21), (21, 25), (24, 25), (25, 26)], faces: [[5, 19, 4, 8], [5, 19, 12, 0, 6], [5, 8, 10, 27, 6], [6, 27, 7, 17, 9, 0], [22, 10, 27, 7, 14, 16], [26, 17, 7, 14], [3, 2, 12, 19, 4, 13, 11, 20], [13, 1, 22, 10, 8, 4], [23, 1, 22, 16, 18], [23, 11, 13, 1], [24, 15, 9, 17, 26, 25], [18, 16, 14, 26, 25, 21], [2, 12, 0, 9, 15], [23, 11, 20, 21, 18], [3, 2, 15, 24], [3, 20, 21, 25, 24]], isClosedCage: true),
    Template(symbol: "lev", faceSymbol: "[4^9.6^5.8^3]", description: "levyne cage [4^9.6^5.8^3]", size: 30, links: [(0, 5), (0, 4), (0, 13), (1, 3), (1, 20), (1, 26), (2, 13), (2, 28), (2, 4), (3, 21), (3, 27), (4, 7), (5, 17), (5, 22), (6, 15), (6, 11), (6, 20), (7, 19), (7, 23), (8, 15), (8, 11), (8, 24), (9, 12), (9, 18), (9, 16), (10, 18), (10, 24), (10, 15), (11, 28), (12, 14), (12, 25), (13, 26), (14, 29), (14, 18), (16, 19), (16, 23), (17, 25), (17, 19), (20, 21), (21, 29), (22, 27), (22, 25), (23, 24), (26, 28), (27, 29)], faces: [[3, 21, 20, 1], [3, 21, 29, 27], [3, 1, 26, 13, 0, 5, 22, 27], [27, 22, 25, 12, 14, 29], [15, 6, 20, 21, 29, 14, 18, 10], [25, 17, 5, 22], [28, 26, 1, 20, 6, 11], [2, 13, 26, 28], [4, 7, 19, 17, 5, 0], [9, 12, 14, 18], [10, 18, 9, 16, 23, 24], [15, 8, 24, 10], [2, 13, 0, 4], [19, 16, 9, 12, 25, 17], [2, 28, 11, 8, 24, 23, 7, 4], [19, 16, 23, 7], [15, 8, 11, 6]], isClosedCage: true),
    Template(symbol: "los", faceSymbol: "[4^6.6^11]", description: "losod cage [4^6.6^11]", size: 30, links: [(0, 27), (0, 5), (0, 6), (1, 22), (1, 9), (1, 23), (2, 18), (2, 25), (2, 13), (3, 4), (3, 29), (3, 18), (4, 16), (4, 21), (5, 10), (5, 22), (6, 8), (6, 24), (7, 9), (7, 23), (7, 16), (8, 17), (8, 29), (9, 12), (10, 12), (10, 17), (11, 22), (11, 19), (11, 20), (12, 21), (13, 20), (13, 23), (14, 15), (14, 29), (14, 25), (15, 28), (15, 24), (16, 18), (17, 21), (19, 26), (19, 27), (20, 26), (24, 27), (25, 28), (26, 28)], faces: [[7, 9, 1, 23], [7, 9, 12, 21, 4, 16], [22, 1, 9, 12, 10, 5], [22, 1, 23, 13, 20, 11], [22, 11, 19, 27, 0, 5], [12, 21, 17, 10], [8, 17, 10, 5, 0, 6], [4, 3, 29, 8, 17, 21], [15, 14, 29, 8, 6, 24], [26, 19, 11, 20], [26, 19, 27, 24, 15, 28], [15, 28, 25, 14], [26, 20, 13, 2, 25, 28], [7, 23, 13, 2, 18, 16], [2, 18, 3, 29, 14, 25], [4, 16, 18, 3], [27, 24, 6, 0]], isClosedCage: true),
    Template(symbol: "mwf", faceSymbol: "[4^6.6^2.8^6]", description: "MWF cage [4^6.6^2.8^6]", size: 30, links: [(0, 12), (0, 19), (0, 27), (1, 6), (1, 29), (1, 8), (2, 8), (2, 16), (2, 6), (3, 13), (3, 10), (3, 9), (4, 6), (4, 28), (5, 25), (5, 17), (5, 28), (7, 14), (7, 21), (7, 11), (8, 24), (9, 28), (9, 17), (10, 20), (10, 26), (11, 24), (11, 22), (12, 18), (13, 16), (13, 20), (14, 15), (14, 24), (15, 18), (15, 29), (17, 19), (18, 23), (19, 26), (20, 22), (21, 27), (23, 29), (23, 25), (26, 27)], faces: [[2, 8, 1, 6], [2, 8, 24, 11, 22, 20, 13, 16], [2, 16, 13, 3, 9, 28, 4, 6], [23, 29, 1, 6, 4, 28, 5, 25], [13, 3, 10, 20], [3, 10, 26, 19, 17, 9], [5, 17, 9, 28], [23, 25, 5, 17, 19, 0, 12, 18], [7, 21, 27, 26, 10, 20, 22, 11], [7, 14, 24, 11], [14, 15, 29, 1, 8, 24], [7, 14, 15, 18, 12, 0, 27, 21], [23, 29, 15, 18], [27, 26, 19, 0]], isClosedCage: true),
    Template(symbol: "ast", faceSymbol: "[4^6.6^12]", description: "octadecasil cage [4^6.6^12]", size: 32, links: [(0, 16), (0, 7), (0, 3), (1, 13), (1, 8), (1, 9), (2, 8), (2, 24), (2, 31), (3, 25), (3, 19), (4, 28), (4, 14), (4, 23), (5, 17), (5, 6), (5, 23), (6, 16), (6, 20), (7, 15), (7, 10), (8, 11), (9, 10), (9, 19), (10, 24), (11, 13), (11, 22), (12, 17), (12, 15), (12, 28), (13, 30), (14, 31), (14, 22), (15, 24), (16, 17), (18, 19), (18, 25), (18, 30), (20, 26), (20, 25), (21, 27), (21, 29), (21, 22), (23, 29), (26, 27), (26, 29), (27, 30), (28, 31)], faces: [[6, 16, 17, 5], [6, 16, 0, 3, 25, 20], [17, 16, 0, 7, 15, 12], [6, 5, 23, 29, 26, 20], [17, 5, 23, 4, 28, 12], [15, 24, 2, 31, 28, 12], [14, 31, 28, 4], [10, 24, 15, 7], [21, 29, 23, 4, 14, 22], [21, 27, 26, 29], [8, 11, 22, 14, 31, 2], [11, 13, 30, 27, 21, 22], [1, 13, 11, 8], [1, 13, 30, 18, 19, 9], [1, 8, 2, 24, 10, 9], [27, 26, 20, 25, 18, 30], [19, 18, 25, 3], [10, 7, 0, 3, 19, 9]], isClosedCage: true),
    Template(symbol: "clo", faceSymbol: "[4^8.6^8.8^2]", description: "cloverite cage [4^8.6^8.8^2]", size: 32, links: [(0, 27), (0, 4), (0, 7), (1, 11), (1, 18), (1, 23), (2, 17), (2, 24), (2, 25), (3, 16), (3, 4), (3, 13), (4, 29), (5, 27), (5, 13), (5, 26), (6, 30), (6, 19), (6, 21), (7, 30), (7, 14), (8, 22), (8, 9), (8, 20), (9, 16), (9, 28), (10, 19), (10, 21), (10, 23), (11, 12), (11, 24), (12, 14), (12, 19), (13, 31), (14, 24), (15, 18), (15, 23), (15, 20), (16, 29), (17, 22), (17, 18), (20, 28), (21, 26), (22, 25), (25, 29), (26, 31), (27, 30), (28, 31)], faces: [[3, 16, 29, 4], [3, 16, 9, 28, 31, 13], [3, 4, 0, 27, 5, 13], [5, 13, 31, 26], [23, 15, 20, 28, 31, 26, 21, 10], [22, 25, 29, 16, 9, 8], [29, 25, 2, 24, 14, 7, 0, 4], [22, 17, 2, 25], [30, 27, 5, 26, 21, 6], [19, 6, 21, 10], [11, 12, 19, 10, 23, 1], [30, 7, 14, 12, 19, 6], [30, 27, 0, 7], [11, 12, 14, 24], [11, 24, 2, 17, 18, 1], [18, 1, 23, 15], [22, 17, 18, 15, 20, 8], [9, 8, 20, 28]], isClosedCage: true),
    Template(symbol: "pau", faceSymbol: "[4^12.8^6]", description: "paulingite cage [4^12.8^6]", size: 32, links: [(0, 27), (0, 4), (0, 20), (1, 21), (1, 18), (1, 5), (2, 18), (2, 11), (2, 28), (3, 6), (3, 17), (3, 31), (4, 10), (4, 8), (5, 27), (5, 16), (6, 15), (6, 22), (7, 23), (7, 26), (7, 14), (8, 12), (8, 20), (9, 30), (9, 31), (9, 11), (10, 29), (10, 15), (11, 16), (12, 31), (12, 30), (13, 24), (13, 28), (13, 17), (14, 19), (14, 24), (15, 25), (16, 18), (17, 22), (19, 29), (19, 23), (20, 30), (21, 23), (21, 27), (22, 25), (24, 26), (25, 29), (26, 28)], faces: [[14, 24, 26, 7], [19, 29, 25, 22, 17, 13, 24, 14], [19, 23, 7, 14], [19, 29, 10, 4, 0, 27, 21, 23], [24, 13, 28, 26], [21, 23, 7, 26, 28, 2, 18, 1], [21, 27, 5, 1], [1, 18, 16, 5], [0, 27, 5, 16, 11, 9, 30, 20], [0, 4, 8, 20], [18, 2, 11, 16], [20, 30, 12, 8], [10, 4, 8, 12, 31, 3, 6, 15], [30, 9, 31, 12], [13, 28, 2, 11, 9, 31, 3, 17], [10, 29, 25, 15], [15, 6, 22, 25], [6, 3, 17, 22]], isClosedCage: true),
    Template(symbol: "cha", faceSymbol: "[4^12.6^2.8^6]", description: "chabazite cage [4^12.6^2.8^6]", size: 36, links: [(0, 29), (0, 20), (0, 31), (1, 9), (1, 11), (1, 10), (2, 33), (2, 21), (2, 6), (3, 14), (3, 32), (3, 13), (4, 19), (4, 10), (4, 9), (5, 34), (5, 22), (5, 24), (6, 12), (6, 26), (7, 23), (7, 28), (7, 19), (8, 24), (8, 16), (8, 18), (9, 13), (10, 21), (11, 13), (11, 25), (12, 30), (12, 21), (14, 27), (14, 22), (15, 16), (15, 17), (15, 27), (16, 20), (17, 35), (17, 32), (18, 20), (18, 29), (19, 35), (22, 25), (23, 31), (23, 35), (24, 33), (25, 34), (26, 30), (26, 29), (27, 32), (28, 31), (28, 30), (33, 34)], faces: [[6, 12, 30, 26], [6, 12, 21, 2], [7, 28, 30, 12, 21, 10, 4, 19], [26, 30, 28, 31, 0, 29], [7, 23, 31, 28], [7, 23, 35, 19], [19, 4, 9, 13, 3, 32, 17, 35], [20, 0, 31, 23, 35, 17, 15, 16], [4, 10, 1, 9], [2, 33, 34, 25, 11, 1, 10, 21], [13, 11, 1, 9], [14, 3, 13, 11, 25, 22], [25, 22, 5, 34], [6, 26, 29, 18, 8, 24, 33, 2], [33, 24, 5, 34], [16, 15, 27, 14, 22, 5, 24, 8], [20, 18, 29, 0], [15, 17, 32, 27], [14, 3, 32, 27], [20, 18, 8, 16]], isClosedCage: true),
    Template(symbol: "doh", faceSymbol: "[5^12.6^8]", description: "dodecasil-1H cage [5^12.6^8]", size: 36, links: [(0, 33), (0, 8), (0, 25), (1, 12), (1, 20), (1, 18), (2, 13), (2, 15), (2, 14), (3, 28), (3, 34), (3, 14), (4, 31), (4, 35), (4, 20), (5, 32), (5, 27), (5, 18), (6, 26), (6, 17), (6, 30), (7, 9), (7, 30), (7, 15), (8, 35), (8, 21), (9, 17), (9, 29), (10, 29), (10, 25), (10, 15), (11, 19), (11, 32), (11, 24), (12, 27), (12, 31), (13, 25), (13, 28), (14, 16), (16, 22), (16, 30), (17, 32), (18, 24), (19, 33), (19, 29), (20, 21), (21, 23), (22, 34), (22, 26), (23, 33), (23, 24), (26, 27), (28, 35), (31, 34)], faces: [[3, 28, 13, 2, 14], [3, 28, 35, 4, 31, 34], [3, 34, 22, 16, 14], [15, 2, 14, 16, 30, 7], [22, 26, 6, 30, 16], [22, 34, 31, 12, 27, 26], [4, 31, 12, 1, 20], [6, 26, 27, 5, 32, 17], [10, 25, 13, 2, 15], [13, 25, 0, 8, 35, 28], [10, 29, 19, 33, 0, 25], [9, 29, 10, 15, 7], [6, 17, 9, 7, 30], [33, 0, 8, 21, 23], [12, 27, 5, 18, 1], [23, 21, 20, 1, 18, 24], [5, 32, 11, 24, 18], [8, 35, 4, 20, 21], [33, 19, 11, 24, 23], [9, 17, 32, 11, 19, 29]], isClosedCage: true),
    Template(symbol: "eab", faceSymbol: "[4^9.6^8.8^3]", description: "EAB cage [4^9.6^8.8^3]", size: 36, links: [(0, 5), (0, 25), (0, 8), (1, 7), (1, 23), (1, 25), (2, 8), (2, 20), (2, 10), (3, 19), (3, 10), (3, 20), (4, 26), (4, 15), (4, 33), (5, 33), (5, 21), (6, 34), (6, 13), (6, 27), (7, 21), (7, 30), (8, 33), (9, 35), (9, 17), (9, 29), (10, 26), (11, 30), (11, 21), (11, 15), (12, 16), (12, 22), (12, 13), (13, 28), (14, 28), (14, 29), (14, 17), (15, 35), (16, 17), (16, 19), (18, 27), (18, 24), (18, 31), (19, 22), (20, 31), (22, 32), (23, 34), (23, 24), (24, 25), (26, 35), (27, 32), (28, 34), (29, 30), (31, 32)], faces: [[4, 26, 35, 15], [4, 26, 10, 2, 8, 33], [17, 16, 19, 3, 10, 26, 35, 9], [20, 2, 10, 3], [11, 30, 29, 9, 35, 15], [20, 31, 32, 22, 19, 3], [20, 31, 18, 24, 25, 0, 8, 2], [5, 0, 8, 33], [12, 16, 19, 22], [6, 13, 12, 22, 32, 27], [17, 16, 12, 13, 28, 14], [17, 9, 29, 14], [23, 34, 28, 14, 29, 30, 7, 1], [11, 30, 7, 21], [4, 15, 11, 21, 5, 33], [5, 0, 25, 1, 7, 21], [32, 31, 18, 27], [23, 34, 6, 27, 18, 24], [23, 1, 25, 24], [6, 34, 28, 13]], isClosedCage: true),
    Template(symbol: "eri", faceSymbol: "[4^12.6^5.8^6]", description: "erionite cage [4^12.6^5.8^6]", size: 42, links: [(0, 12), (0, 4), (0, 11), (1, 37), (1, 30), (1, 4), (2, 27), (2, 9), (2, 28), (3, 8), (3, 35), (3, 41), (4, 36), (5, 33), (5, 31), (5, 35), (6, 24), (6, 34), (6, 13), (7, 34), (7, 24), (7, 10), (8, 39), (8, 37), (9, 13), (9, 34), (10, 17), (10, 29), (11, 16), (11, 19), (12, 36), (12, 27), (13, 41), (14, 15), (14, 38), (14, 25), (15, 28), (15, 16), (16, 25), (17, 26), (17, 18), (18, 21), (18, 28), (19, 25), (19, 30), (20, 27), (20, 41), (20, 36), (21, 38), (21, 26), (22, 30), (22, 37), (22, 39), (23, 32), (23, 39), (23, 38), (24, 33), (26, 29), (29, 40), (31, 40), (31, 32), (32, 35), (33, 40)], faces: [[8, 39, 22, 37], [8, 39, 23, 32, 35, 3], [14, 38, 23, 39, 22, 30, 19, 25], [8, 3, 41, 20, 36, 4, 1, 37], [31, 40, 29, 26, 21, 38, 23, 32], [31, 5, 35, 32], [37, 1, 30, 22], [4, 0, 11, 19, 30, 1], [6, 24, 33, 5, 35, 3, 41, 13], [31, 40, 33, 5], [27, 20, 41, 13, 9, 2], [24, 7, 10, 29, 40, 33], [12, 0, 4, 36], [17, 10, 29, 26], [17, 10, 7, 34, 9, 2, 28, 18], [27, 2, 28, 15, 16, 11, 0, 12], [25, 19, 11, 16], [14, 15, 16, 25], [6, 24, 7, 34], [17, 26, 21, 18], [27, 20, 36, 12], [6, 34, 9, 13], [14, 15, 28, 18, 21, 38]], isClosedCage: true),
    Template(symbol: "lio", faceSymbol: "[4^6.6^17]", description: "liottite cage [4^6.6^17]", size: 42, links: [(0, 12), (0, 31), (0, 41), (1, 3), (1, 22), (1, 16), (2, 27), (2, 30), (2, 40), (3, 14), (3, 13), (4, 36), (4, 5), (4, 34), (5, 35), (5, 7), (6, 39), (6, 10), (6, 18), (7, 15), (7, 19), (8, 25), (8, 22), (8, 31), (9, 34), (9, 33), (9, 19), (10, 37), (10, 17), (11, 28), (11, 24), (11, 29), (12, 30), (12, 28), (13, 23), (13, 35), (14, 38), (14, 25), (15, 35), (15, 16), (16, 21), (17, 18), (17, 26), (18, 40), (19, 20), (20, 33), (20, 21), (21, 22), (23, 37), (23, 36), (24, 38), (24, 26), (25, 28), (26, 29), (27, 41), (27, 39), (29, 32), (30, 32), (31, 33), (32, 40), (34, 41), (36, 39), (37, 38)], faces: [[1, 22, 21, 16], [3, 14, 25, 8, 22, 1], [3, 1, 16, 15, 35, 13], [3, 14, 38, 37, 23, 13], [4, 36, 23, 13, 35, 5], [39, 36, 23, 37, 10, 6], [38, 14, 25, 28, 11, 24], [12, 0, 31, 8, 25, 28], [38, 24, 26, 17, 10, 37], [6, 10, 17, 18], [39, 6, 18, 40, 2, 27], [4, 36, 39, 27, 41, 34], [4, 5, 7, 19, 9, 34], [26, 29, 32, 40, 18, 17], [24, 11, 29, 26], [16, 21, 20, 19, 7, 15], [5, 35, 15, 7], [31, 33, 20, 21, 22, 8], [33, 9, 19, 20], [31, 0, 41, 34, 9, 33], [12, 0, 41, 27, 2, 30], [30, 2, 40, 32], [12, 30, 32, 29, 11, 28]], isClosedCage: true),
    Template(symbol: "aft", faceSymbol: "[4^15.6^2.8^9]", description: "AFT cage [4^15.6^2.8^9]", size: 48, links: [(0, 47), (0, 42), (0, 33), (1, 24), (1, 22), (1, 13), (2, 14), (2, 12), (2, 16), (3, 10), (3, 42), (3, 34), (4, 38), (4, 6), (4, 23), (5, 28), (5, 20), (5, 26), (6, 46), (6, 15), (7, 36), (7, 29), (7, 44), (8, 19), (8, 20), (8, 10), (9, 32), (9, 43), (9, 16), (10, 11), (11, 26), (11, 20), (12, 31), (12, 21), (13, 36), (13, 37), (14, 47), (14, 38), (15, 23), (15, 25), (16, 21), (17, 43), (17, 27), (17, 44), (18, 44), (18, 30), (18, 27), (19, 37), (19, 35), (21, 39), (22, 35), (22, 37), (23, 29), (24, 43), (24, 32), (25, 30), (25, 46), (26, 45), (27, 40), (28, 29), (28, 36), (30, 40), (31, 46), (31, 39), (32, 33), (33, 41), (34, 35), (34, 41), (38, 45), (39, 40), (41, 42), (45, 47)], faces: [[7, 36, 28, 29], [7, 36, 13, 1, 24, 43, 17, 44], [28, 36, 13, 37, 19, 8, 20, 5], [38, 45, 26, 5, 28, 29, 23, 4], [22, 1, 13, 37], [7, 29, 23, 15, 25, 30, 18, 44], [18, 44, 17, 27], [9, 43, 17, 27, 40, 39, 21, 16], [30, 18, 27, 40], [39, 40, 30, 25, 46, 31], [39, 21, 12, 31], [46, 6, 15, 25], [6, 4, 23, 15], [38, 14, 2, 12, 31, 46, 6, 4], [21, 16, 2, 12], [9, 32, 33, 0, 47, 14, 2, 16], [9, 32, 24, 43], [24, 32, 33, 41, 34, 35, 22, 1], [22, 35, 19, 37], [3, 10, 8, 19, 35, 34], [42, 0, 33, 41], [47, 45, 26, 11, 10, 3, 42, 0], [20, 8, 10, 11], [20, 5, 26, 11], [42, 3, 34, 41], [38, 45, 47, 14]], isClosedCage: true),
    Template(symbol: "afy", faceSymbol: "[4^18.8^6.12^2]", description: "AFY cavity [4^18.8^6.12^2]", size: 48, links: [(0, 32), (0, 14), (0, 27), (1, 24), (1, 46), (1, 21), (2, 13), (2, 31), (2, 33), (3, 25), (3, 18), (3, 4), (4, 5), (4, 44), (5, 17), (5, 47), (6, 20), (6, 41), (6, 28), (7, 29), (7, 14), (7, 42), (8, 22), (8, 26), (8, 40), (9, 28), (9, 18), (9, 41), (10, 29), (10, 17), (10, 42), (11, 20), (11, 32), (11, 28), (12, 27), (12, 31), (12, 34), (13, 35), (13, 39), (14, 38), (15, 23), (15, 26), (15, 22), (16, 33), (16, 31), (16, 29), (17, 30), (18, 40), (19, 35), (19, 39), (19, 30), (20, 24), (21, 34), (21, 43), (22, 37), (23, 36), (23, 37), (24, 43), (25, 44), (25, 45), (26, 43), (27, 46), (30, 47), (32, 38), (33, 39), (34, 46), (35, 36), (36, 45), (37, 45), (38, 42), (40, 41), (44, 47)], faces: [[3, 25, 44, 4], [3, 25, 45, 37, 22, 8, 40, 18], [3, 18, 9, 28, 11, 32, 38, 42, 10, 17, 5, 4], [9, 18, 40, 41], [6, 41, 9, 28], [6, 20, 24, 43, 26, 8, 40, 41], [11, 20, 6, 28], [11, 20, 24, 1, 46, 27, 0, 32], [38, 32, 0, 14], [7, 14, 38, 42], [7, 29, 10, 42], [22, 8, 26, 15], [21, 43, 24, 1], [23, 15, 26, 43, 21, 34, 12, 31, 2, 13, 35, 36], [23, 15, 22, 37], [44, 47, 5, 4], [10, 29, 16, 33, 39, 19, 30, 17], [23, 36, 45, 37], [44, 25, 45, 36, 35, 19, 30, 47], [35, 19, 39, 13], [2, 13, 39, 33], [2, 31, 16, 33], [7, 29, 16, 31, 12, 27, 0, 14], [21, 34, 46, 1], [5, 17, 30, 47], [12, 27, 46, 34]], isClosedCage: true),
    Template(symbol: "lta", faceSymbol: "[4^12.6^8.8^6]", description: "alpha cavity [4^12.6^8.8^6]", size: 48, links: [(0, 43), (0, 33), (0, 1), (1, 12), (1, 22), (2, 20), (2, 45), (2, 30), (3, 32), (3, 7), (3, 24), (4, 34), (4, 24), (4, 42), (5, 28), (5, 27), (5, 13), (6, 25), (6, 8), (6, 22), (7, 30), (7, 31), (8, 19), (8, 33), (9, 39), (9, 37), (9, 34), (10, 40), (10, 44), (10, 21), (11, 41), (11, 35), (11, 43), (12, 23), (12, 45), (13, 42), (13, 38), (14, 16), (14, 15), (14, 20), (15, 26), (15, 17), (16, 26), (16, 38), (17, 35), (17, 41), (18, 27), (18, 28), (18, 29), (19, 25), (19, 37), (20, 36), (21, 33), (21, 43), (22, 23), (23, 32), (24, 47), (25, 47), (26, 27), (28, 39), (29, 44), (29, 40), (30, 32), (31, 38), (31, 42), (34, 47), (35, 44), (36, 45), (36, 41), (37, 46), (39, 46), (40, 46)], faces: [[10, 40, 29, 44], [10, 40, 46, 37, 19, 8, 33, 21], [29, 40, 46, 39, 28, 18], [10, 44, 35, 11, 43, 21], [46, 37, 9, 39], [39, 9, 34, 4, 42, 13, 5, 28], [21, 33, 0, 43], [43, 0, 1, 12, 45, 36, 41, 11], [35, 17, 41, 11], [8, 6, 22, 1, 0, 33], [14, 15, 17, 41, 36, 20], [20, 2, 45, 36], [32, 30, 2, 45, 12, 23], [15, 26, 27, 18, 29, 44, 35, 17], [18, 27, 5, 28], [16, 26, 27, 5, 13, 38], [38, 31, 42, 13], [7, 3, 24, 4, 42, 31], [22, 23, 12, 1], [14, 16, 38, 31, 7, 30, 2, 20], [32, 3, 7, 30], [47, 24, 4, 34], [14, 16, 26, 15], [19, 25, 47, 34, 9, 37], [32, 3, 24, 47, 25, 6, 22, 23], [8, 19, 25, 6]], isClosedCage: true),
    Template(symbol: "lov", faceSymbol: "", description: "lovdarite unit", size: 5, links: [(0, 1), (1, 2), (2, 0), (0, 3), (3, 4), (4, 0)], faces: [[0, 1, 2], [0, 3, 4]], isClosedCage: false),
    Template(symbol: "nat", faceSymbol: "", description: "natrolite unit", size: 6, links: [(0, 1), (1, 2), (2, 3), (3, 0), (0, 4), (2, 4), (1, 5), (3, 5)], faces: [[0, 1, 2, 3], [0, 1, 2, 4], [0, 3, 2, 4], [1, 2, 3, 5], [1, 0, 3, 5]], isClosedCage: false),
    Template(symbol: "vsv", faceSymbol: "", description: "VSV unit", size: 6, links: [(0, 1), (1, 2), (2, 0), (0, 3), (3, 4), (4, 5), (5, 0)], faces: [[0, 1, 2], [0, 3, 4, 5]], isClosedCage: false),
    Template(symbol: "mei", faceSymbol: "[3.4^3.5^3]", description: "ZSM-18 cage [3.4^3.5^3]", size: 10, links: [(0, 4), (0, 9), (0, 3), (1, 5), (1, 9), (1, 4), (2, 3), (2, 9), (2, 5), (3, 6), (4, 7), (5, 8), (6, 8), (6, 7), (7, 8)], faces: [[6, 8, 7], [0, 4, 1, 9], [0, 9, 2, 3], [1, 5, 2, 9], [0, 4, 7, 6, 3], [1, 5, 8, 7, 4], [2, 3, 6, 8, 5]], isClosedCage: true),
    Template(symbol: "bog", faceSymbol: "", description: "boggsite unit", size: 12, links: [(0, 4), (0, 7), (0, 10), (1, 5), (1, 8), (1, 7), (2, 9), (2, 11), (3, 4), (3, 5), (5, 6), (6, 8), (6, 10), (7, 11), (8, 9), (10, 11)], faces: [[11, 10, 0, 7], [9, 2, 11, 10, 6, 8], [9, 2, 11, 7, 1, 8], [3, 4, 0, 10, 6, 5], [5, 1, 8, 6], [3, 4, 0, 7, 1, 5]], isClosedCage: false),
    Template(symbol: "cas", faceSymbol: "", description: "CAS pentasil unit", size: 12, links: [(0, 2), (0, 1), (0, 11), (1, 8), (1, 4), (2, 5), (3, 5), (3, 4), (4, 7), (5, 9), (6, 8), (6, 11), (7, 10), (7, 9), (8, 10), (9, 11)], faces: [[5, 2, 0, 11, 9], [5, 3, 4, 7, 9], [8, 6, 11, 0, 1], [8, 10, 7, 4, 1]], isClosedCage: false),
  ]

  // MARK: Internal graph types
  // =====================================================================

  private struct Neighbor
  {
    let vertex: Int
    let shift: SIMD3<Int32>
    let link: Int
  }

  private struct Site: Hashable
  {
    let vertex: Int32
    let x: Int32
    let y: Int32
    let z: Int32

    init(_ vertex: Int, _ cell: SIMD3<Int32>)
    {
      self.vertex = Int32(vertex)
      self.x = cell.x
      self.y = cell.y
      self.z = cell.z
    }
  }

  private struct Occurrence
  {
    let vertices: [Int]
    let vertexSet: Set<Int>
    let internalLinks: [Int]
    let bridgingLinks: [Int]
  }

  private static func buildNeighbors(numberOfVertices: Int, links: [Link]) -> [[Neighbor]]
  {
    var neighbors: [[Neighbor]] = Array(repeating: [], count: numberOfVertices)
    for (index, link) in links.enumerated()
    {
      guard link.vertex1 >= 0, link.vertex1 < numberOfVertices, link.vertex2 >= 0, link.vertex2 < numberOfVertices else {continue}
      if link.vertex1 == link.vertex2 && link.shift == SIMD3<Int32>(0, 0, 0) {continue}
      guard !neighbors[link.vertex1].contains(where: {$0.vertex == link.vertex2 && $0.shift == link.shift}) else {continue}
      neighbors[link.vertex1].append(Neighbor(vertex: link.vertex2, shift: link.shift, link: index))
      let reverseShift: SIMD3<Int32> = SIMD3<Int32>(0, 0, 0) &- link.shift
      if link.vertex1 != link.vertex2 || reverseShift != link.shift
      {
        neighbors[link.vertex2].append(Neighbor(vertex: link.vertex1, shift: reverseShift, link: index))
      }
    }
    return neighbors
  }

  private static func distancesFrom(root: Int, neighbors: [[Neighbor]], upTo maximumDistance: Int) -> [Site: Int]
  {
    var distance: [Site: Int] = [Site(root, SIMD3<Int32>(0, 0, 0)): 0]
    var shell: [(vertex: Int, cell: SIMD3<Int32>)] = [(root, SIMD3<Int32>(0, 0, 0))]
    for step in stride(from: 1, through: maximumDistance, by: 1)
    {
      var nextShell: [(vertex: Int, cell: SIMD3<Int32>)] = []
      for site in shell
      {
        for neighbor in neighbors[site.vertex]
        {
          let cell: SIMD3<Int32> = site.cell &+ neighbor.shift
          let key: Site = Site(neighbor.vertex, cell)
          if distance[key] == nil
          {
            distance[key] = step
            nextShell.append((neighbor.vertex, cell))
          }
        }
      }
      shell = nextShell
    }
    return distance
  }

  private static func distances(neighbors: [[Neighbor]], upTo maximumDistance: Int) -> [[Site: Int]]
  {
    return neighbors.indices.map{distancesFrom(root: $0, neighbors: neighbors, upTo: maximumDistance)}
  }

  private static func numbered<Value: Hashable>(_ values: [Value]) -> [Int]
  {
    var numberOfValue: [Value: Int] = [:]
    return values.map{value in
      if let number: Int = numberOfValue[value] {return number}
      let number: Int = numberOfValue.count
      numberOfValue[value] = number
      return number
    }
  }

  /// Counts shortest rings of sizes 3...8 through every link, returning both the present ring sizes and topological link/vertex classes.
  private static func classifyNet(links: [Link], neighbors: [[Neighbor]], distances: [[Site: Int]]) -> (ringSizes: Set<Int>, vertexRingMask: [UInt16], linkClasses: [Int], vertexClasses: [Int])
  {
    var presentSizes: Set<Int> = []
    var vertexRingMask: [UInt16] = Array(repeating: 0, count: neighbors.count)
    var signatures: [[Int]] = Array(repeating: [], count: links.count)
    var emptyDistances6: [[Site: Int]?] = []
    for size in 3...8
    {
      var numberOfRings: [Int] = Array(repeating: 0, count: links.count)
      let ringEdges: [(Int, Int)] = (0..<size).map{($0, ($0 + 1) % size)}
      let ringTemplate: Template = Template(symbol: "r\(size)", faceSymbol: "", description: "", size: size, links: ringEdges, faces: [Array(0..<size)], isClosedCage: false)
      let rings: [Occurrence] = findOccurrences(of: ringTemplate, neighbors: neighbors, distances4: distances, distances6: &emptyDistances6, vertexRingMask: nil, requireDistinctCellVertices: false, cancelHandler: {false})
      if !rings.isEmpty
      {
        presentSizes.insert(size)
        let bit: UInt16 = UInt16(1) << size
        for ring in rings
        {
          for vertex in ring.vertices
          {
            vertexRingMask[vertex] |= bit
          }
          for link in ring.internalLinks
          {
            numberOfRings[link] += 1
          }
        }
      }
      for index in links.indices
      {
        signatures[index].append(numberOfRings[index])
      }
    }

    var classOfLink: [Int] = numbered(signatures)
    var classOfVertex: [Int] = Array(repeating: 0, count: neighbors.count)
    var numberOfClasses: Int = (classOfLink.max() ?? -1) + 1
    while true
    {
      classOfVertex = numbered(neighbors.map{$0.map{classOfLink[$0.link]}.sorted()})
      let refined: [Int] = numbered(links.indices.map{index -> [Int] in
        let ends: [Int] = [classOfVertex[links[index].vertex1], classOfVertex[links[index].vertex2]].sorted()
        return [classOfLink[index], ends[0], ends[1]]
      })
      let numberOfRefinedClasses: Int = (refined.max() ?? -1) + 1
      classOfLink = refined
      if numberOfRefinedClasses == numberOfClasses {break}
      numberOfClasses = numberOfRefinedClasses
    }
    return (presentSizes, vertexRingMask, classOfLink, classOfVertex)
  }

  /// Finds every distinct occurrence of a CBU template in the periodic net.
  /// - parameter requireDistinctCellVertices: when true, rejects occurrences that contain two periodic images of the same
  ///   unit-cell vertex (required when using occurrences to form a disjoint partition of the unit cell's vertices).
  private static func findOccurrences(of template: Template, neighbors: [[Neighbor]], distances4: [[Site: Int]], distances6: inout [[Site: Int]?], vertexRingMask: [UInt16]?, requireDistinctCellVertices: Bool, cancelHandler: () -> Bool) -> [Occurrence]
  {
    let size: Int = template.size
    let backNeighbors: [[Int]] = template.backNeighbors
    let backNeighborMask: [UInt64] = template.backNeighborMask
    let templateDegree: [Int] = template.vertexDegree
    let templateRingMask: [UInt16] = template.vertexRingMask
    let faceDistanceChecks: [[(earlier: Int, distance: Int)]] = template.faceDistanceChecks
    var vertex: [Int] = Array(repeating: 0, count: size)
    var cell: [SIMD3<Int32>] = Array(repeating: SIMD3<Int32>(0, 0, 0), count: size)
    var placedCountAtVertex: [Int] = Array(repeating: 0, count: neighbors.count)
    var seen: Set<[Int32]> = []
    var results: [Occurrence] = []

    func record()
    {
      let order: [Int] = (0..<size).sorted{
        if vertex[$0] != vertex[$1] {return vertex[$0] < vertex[$1]}
        if cell[$0].x != cell[$1].x {return cell[$0].x < cell[$1].x}
        if cell[$0].y != cell[$1].y {return cell[$0].y < cell[$1].y}
        return cell[$0].z < cell[$1].z
      }
      let origin: SIMD3<Int32> = cell[order[0]]
      var key: [Int32] = []
      key.reserveCapacity(4 * size)
      for index in order
      {
        let relative: SIMD3<Int32> = cell[index] &- origin
        key.append(Int32(vertex[index]))
        key.append(relative.x)
        key.append(relative.y)
        key.append(relative.z)
      }
      guard seen.insert(key).inserted else {return}

      var internalLinks: [Int] = []
      var bridgingLinks: [Int] = []
      for index in 0..<size
      {
        for neighbor in neighbors[vertex[index]]
        {
          let neighborCell: SIMD3<Int32> = cell[index] &+ neighbor.shift
          if let other: Int = (0..<size).first(where: {vertex[$0] == neighbor.vertex && cell[$0] == neighborCell})
          {
            if index < other
            {
              internalLinks.append(neighbor.link)
            }
          }
          else
          {
            bridgingLinks.append(neighbor.link)
          }
        }
      }
      let vertices: [Int] = order.map{vertex[$0]}
      results.append(Occurrence(vertices: vertices, vertexSet: Set(vertices), internalLinks: internalLinks, bridgingLinks: bridgingLinks))
    }

    func place(_ index: Int)
    {
      if index == size
      {
        record()
        return
      }
      let anchor: Int = backNeighbors[index][0]
      let expectedBackMask: UInt64 = backNeighborMask[index]
      let requiredDegree: Int = templateDegree[index]
      let requiredMask: UInt16 = templateRingMask[index]
      let distChecks: [(earlier: Int, distance: Int)] = faceDistanceChecks[index]

      for neighbor in neighbors[vertex[anchor]]
      {
        let candV: Int = neighbor.vertex
        if neighbors[candV].count < requiredDegree {continue}
        if let mask: [UInt16] = vertexRingMask, (mask[candV] & requiredMask) != requiredMask {continue}

        let candCell: SIMD3<Int32> = cell[anchor] &+ neighbor.shift
        if placedCountAtVertex[candV] > 0
        {
          if requireDistinctCellVertices {continue}
          var duplicate: Bool = false
          for earlier in 0..<index where vertex[earlier] == candV && cell[earlier] == candCell
          {
            duplicate = true
            break
          }
          if duplicate {continue}
        }

        // Single O(deg) pass over candV's neighbors checks BOTH required back-neighbors AND absence of forbidden chords
        var foundMask: UInt64 = 0
        var fits: Bool = true
        for nb in neighbors[candV]
        {
          if placedCountAtVertex[nb.vertex] == 0 {continue}
          let nbCell: SIMD3<Int32> = candCell &+ nb.shift
          for earlier in 0..<index where vertex[earlier] == nb.vertex && cell[earlier] == nbCell
          {
            let bit: UInt64 = UInt64(1) << earlier
            if (expectedBackMask & bit) == 0
            {
              fits = false
              break
            }
            foundMask |= bit
            break
          }
          if !fits {break}
        }
        if !fits || foundMask != expectedBackMask {continue}

        // Incremental shortest-face distance pruning at the earliest possible depth (depth-6 BFS computed lazily per vertex)
        if !distChecks.isEmpty
        {
          let distFromCand4: [Site: Int] = distances4[candV]
          for check in distChecks
          {
            let targetSite: Site = Site(vertex[check.earlier], cell[check.earlier] &- candCell)
            if check.distance <= 4
            {
              if distFromCand4[targetSite] != check.distance
              {
                fits = false
                break
              }
            }
            else
            {
              let distFromCand6: [Site: Int]
              if let cached: [Site: Int] = distances6[candV]
              {
                distFromCand6 = cached
              }
              else
              {
                let computed: [Site: Int] = distancesFrom(root: candV, neighbors: neighbors, upTo: 6)
                distances6[candV] = computed
                distFromCand6 = computed
              }
              if distFromCand6[targetSite] != check.distance
              {
                fits = false
                break
              }
            }
          }
          if !fits {continue}
        }

        vertex[index] = candV
        cell[index] = candCell
        placedCountAtVertex[candV] += 1
        place(index + 1)
        placedCountAtVertex[candV] -= 1
      }
    }

    let rootDegree: Int = templateDegree[0]
    let rootMask: UInt16 = templateRingMask[0]
    for root in neighbors.indices
    {
      if cancelHandler() {return []}
      if neighbors[root].count < rootDegree {continue}
      if let mask: [UInt16] = vertexRingMask, (mask[root] & rootMask) != rootMask {continue}
      vertex[0] = root
      cell[0] = SIMD3<Int32>(0, 0, 0)
      placedCountAtVertex[root] = 1
      place(1)
      placedCountAtVertex[root] = 0
    }

    return results
  }

  /// Finds all occurrences of all applicable CBUs in the periodic net.
  private static func allDetectedOccurrences(numberOfVertices: Int, links: [Link], neighbors: [[Neighbor]], distances4: [[Site: Int]], ringSizes: Set<Int>, vertexRingMask: [UInt16], requireDistinctCellVertices: Bool, cancelHandler: () -> Bool) -> [(template: Template, occurrences: [Occurrence])]
  {
    var distances6: [[Site: Int]?] = Array(repeating: nil, count: numberOfVertices)
    var detected: [(template: Template, occurrences: [Occurrence])] = []

    for template in templates
    {
      if cancelHandler() {return []}
      if requireDistinctCellVertices && template.size > numberOfVertices {continue}
      // Pre-filter on ring sizes <= 8 (sizes > 8 like 12-rings are checked lazily)
      let smallRequired: Set<Int> = template.requiredRingSizes.filter{$0 <= 8}
      guard smallRequired.isSubset(of: ringSizes) else {continue}

      let occs: [Occurrence] = findOccurrences(of: template, neighbors: neighbors, distances4: distances4, distances6: &distances6, vertexRingMask: vertexRingMask, requireDistinctCellVertices: requireDistinctCellVertices, cancelHandler: cancelHandler)
      if !occs.isEmpty
      {
        detected.append((template, occs))
      }
    }
    return detected
  }

  // MARK: Public API — Detection
  // =====================================================================

  /// Detects all official IZA Composite Building Units present in the periodic zeolite net.
  public static func detect(numberOfVertices: Int, links: [Link], cancelHandler: () -> Bool = {return false}) -> [DetectedUnit]
  {
    guard numberOfVertices > 0 else {return []}
    let neighbors: [[Neighbor]] = buildNeighbors(numberOfVertices: numberOfVertices, links: links)
    let distances4: [[Site: Int]] = distances(neighbors: neighbors, upTo: 4)
    let (ringSizes, vertexRingMask, _, _) = classifyNet(links: links, neighbors: neighbors, distances: distances4)
    let detected: [(template: Template, occurrences: [Occurrence])] = allDetectedOccurrences(
      numberOfVertices: numberOfVertices, links: links, neighbors: neighbors, distances4: distances4,
      ringSizes: ringSizes, vertexRingMask: vertexRingMask, requireDistinctCellVertices: false, cancelHandler: cancelHandler
    )
    return detected.map{entry in
      DetectedUnit(symbol: entry.template.symbol,
                   faceSymbol: entry.template.faceSymbol,
                   unitDescription: entry.template.unitDescription,
                   size: entry.template.size,
                   occurrences: entry.occurrences.map{$0.vertices})
    }
  }

  // MARK: Public API — Disjoint CBU Partitioning
  // =====================================================================

  /// Partitions the net into disjoint Composite Building Units (plus any remaining linking T-atoms), or returns nil
  /// when no official CBU occurs in the net.
  public static func assign(numberOfVertices: Int, links: [Link], maximumNumberOfSearchSteps: Int = 20000, cancelHandler: () -> Bool = {return false}) -> Assignment?
  {
    guard numberOfVertices > 0 else {return nil}
    let neighbors: [[Neighbor]] = buildNeighbors(numberOfVertices: numberOfVertices, links: links)
    let distances4: [[Site: Int]] = distances(neighbors: neighbors, upTo: 4)
    let (ringSizes, vertexRingMask, netLinkClasses, netVertexClasses) = classifyNet(links: links, neighbors: neighbors, distances: distances4)
    let numberOfNetClasses: Int = (netLinkClasses.max() ?? -1) + 1

    var detected: [(template: Template, occurrences: [Occurrence])] = allDetectedOccurrences(
      numberOfVertices: numberOfVertices, links: links, neighbors: neighbors, distances4: distances4,
      ringSizes: ringSizes, vertexRingMask: vertexRingMask, requireDistinctCellVertices: true, cancelHandler: cancelHandler
    )
    // For frameworks with a short cell axis (~5 Å, e.g. MTF, SSY, VET) where every CBU spans periodic images of the
    // same unit-cell vertex, fall back to packing distinct unit-cell vertex sets of periodic column CBUs.
    if detected.isEmpty
    {
      let periodic: [(template: Template, occurrences: [Occurrence])] = allDetectedOccurrences(
        numberOfVertices: numberOfVertices, links: links, neighbors: neighbors, distances4: distances4,
        ringSizes: ringSizes, vertexRingMask: vertexRingMask, requireDistinctCellVertices: false, cancelHandler: cancelHandler
      )
      detected = periodic.compactMap{entry in
        var seenVertexSets: Set<[Int]> = []
        var collapsed: [Occurrence] = []
        for occ in entry.occurrences
        {
          let uniqueVertices: [Int] = Array(occ.vertexSet).sorted()
          guard seenVertexSets.insert(uniqueVertices).inserted else {continue}
          let internalSet: Set<Int> = Set(occ.internalLinks)
          let bridgingSet: Set<Int> = Set(occ.bridgingLinks).subtracting(internalSet)
          collapsed.append(Occurrence(vertices: uniqueVertices, vertexSet: occ.vertexSet, internalLinks: Array(internalSet), bridgingLinks: Array(bridgingSet)))
        }
        return collapsed.isEmpty ? nil : (entry.template, collapsed)
      }
    }
    guard !detected.isEmpty else {return nil}

    func orbitSignature(of occurrence: Occurrence) -> [Int]
    {
      var signature: [Int] = occurrence.vertices.map{netVertexClasses[$0]}.sorted()
      signature.append(-1)
      signature.append(contentsOf: occurrence.internalLinks.map{netLinkClasses[$0]}.sorted())
      signature.append(-2)
      signature.append(contentsOf: occurrence.bridgingLinks.map{netLinkClasses[$0]}.sorted())
      return signature
    }

    func buildAssignment(chosenGroups: [(template: Template, occurrences: [Occurrence])]) -> Assignment
    {
      var isCovered: [Bool] = Array(repeating: false, count: numberOfVertices)
      var unitOfLink: [(group: Int, unit: Int)?] = Array(repeating: nil, count: links.count)
      var groups: [UnitGroup] = []
      for (groupIndex, entry) in chosenGroups.enumerated()
      {
        var units: [[Int]] = []
        for (unitIndex, occ) in entry.occurrences.enumerated()
        {
          units.append(occ.vertices)
          for vertex in occ.vertices {isCovered[vertex] = true}
          for link in occ.internalLinks {unitOfLink[link] = (groupIndex, unitIndex)}
        }
        groups.append(UnitGroup(symbol: entry.template.symbol, unitDescription: entry.template.unitDescription, units: units))
      }
      let linkingVertices: [Int] = (0..<numberOfVertices).filter{!isCovered[$0]}
      return Assignment(groups: groups, linkingVertices: linkingVertices, unitOfLink: unitOfLink)
    }

    // Pass 1: exact single-CBU cover (preferring closed polyhedra, larger first), strict net-symmetry then uniform orbit
    let exactCandidates: [(template: Template, occurrences: [Occurrence])] = detected
      .filter{numberOfVertices % $0.template.size == 0}
      .sorted{lhs, rhs in
        if lhs.template.isClosedCage != rhs.template.isClosedCage {return lhs.template.isClosedCage}
        return lhs.template.size > rhs.template.size
      }

    for candidate in exactCandidates
    {
      if cancelHandler() {return nil}
      if let chosen: [Int] = exactCover(numberOfVertices: numberOfVertices, occurrences: candidate.occurrences, classOfLink: netLinkClasses, numberOfClasses: numberOfNetClasses, maximumNumberOfSearchSteps: maximumNumberOfSearchSteps, cancelHandler: cancelHandler)
      {
        return buildAssignment(chosenGroups: [(candidate.template, chosen.map{candidate.occurrences[$0]})])
      }
    }
    for candidate in exactCandidates
    {
      if cancelHandler() {return nil}
      var order: [[Int]] = []
      var buckets: [[Int]: [Occurrence]] = [:]
      for occ in candidate.occurrences
      {
        let sig: [Int] = orbitSignature(of: occ)
        if buckets[sig] == nil {order.append(sig)}
        buckets[sig, default: []].append(occ)
      }
      for sig in order
      {
        let bucket: [Occurrence] = buckets[sig] ?? []
        if let chosen: [Int] = exactCover(numberOfVertices: numberOfVertices, occurrences: bucket, classOfLink: nil, numberOfClasses: 0, maximumNumberOfSearchSteps: maximumNumberOfSearchSteps, cancelHandler: cancelHandler)
        {
          return buildAssignment(chosenGroups: [(candidate.template, chosen.map{bucket[$0]})])
        }
      }
    }

    // Pass 2: iterative symmetry-consistent maximal disjoint CBU packing (up to 3 distinct CBU types).
    // At each step, prefer complete pairwise-disjoint topological orbits (100% symmetry-preserving), closed cages over
    // open units, larger newly covered T-atom count, and larger unit size.
    var isCovered: [Bool] = Array(repeating: false, count: numberOfVertices)
    var chosenGroups: [(template: Template, occurrences: [Occurrence])] = []
    var usedSymbols: Set<String> = []
    let maximumDistinctTypes: Int = 3

    while chosenGroups.count < maximumDistinctTypes
    {
      if cancelHandler() {return nil}
      var bestChoice: (template: Template, occurrences: [Occurrence], isCompleteOrbit: Bool, coveredCount: Int)? = nil

      for candidate in detected where !usedSymbols.contains(candidate.template.symbol)
      {
        let available: [Occurrence] = candidate.occurrences.filter{occ in occ.vertices.allSatisfy{!isCovered[$0]}}
        guard !available.isEmpty else {continue}

        var order: [[Int]] = []
        var buckets: [[Int]: [Occurrence]] = [:]
        for occ in available
        {
          let sig: [Int] = orbitSignature(of: occ)
          if buckets[sig] == nil {order.append(sig)}
          buckets[sig, default: []].append(occ)
        }

        for sig in order
        {
          let bucket: [Occurrence] = buckets[sig] ?? []
          let packed: [Occurrence] = maximalDisjointPacking(of: bucket, numberOfVertices: numberOfVertices)
          guard !packed.isEmpty else {continue}
          let isComplete: Bool = (packed.count == bucket.count)
          let coveredCount: Int = packed.count * candidate.template.size

          let isBetter: Bool
          if let current = bestChoice
          {
            // Priority: complete disjoint orbit > closed cage > total T-atoms covered > unit size
            if isComplete != current.isCompleteOrbit
            {
              isBetter = isComplete
            }
            else if candidate.template.isClosedCage != current.template.isClosedCage
            {
              isBetter = candidate.template.isClosedCage
            }
            else if coveredCount != current.coveredCount
            {
              isBetter = coveredCount > current.coveredCount
            }
            else
            {
              isBetter = candidate.template.size > current.template.size
            }
          }
          else
          {
            isBetter = true
          }
          if isBetter
          {
            bestChoice = (candidate.template, packed, isComplete, coveredCount)
          }
        }
      }

      guard let choice = bestChoice else {break}
      for occ in choice.occurrences
      {
        for vertex in occ.vertices {isCovered[vertex] = true}
      }
      usedSymbols.insert(choice.template.symbol)
      chosenGroups.append((choice.template, choice.occurrences))
      if isCovered.allSatisfy({$0}) {break}
    }

    guard !chosenGroups.isEmpty else {return nil}
    return buildAssignment(chosenGroups: chosenGroups)
  }

  /// Picks a pairwise vertex-disjoint subset of `occurrences`: returns the full list immediately when already pairwise
  /// disjoint, otherwise picks a maximal disjoint subset greedily ordered by minimum conflict degree (deterministic).
  private static func maximalDisjointPacking(of occurrences: [Occurrence], numberOfVertices: Int) -> [Occurrence]
  {
    var used: [Bool] = Array(repeating: false, count: numberOfVertices)
    var allDisjoint: Bool = true
    for occ in occurrences
    {
      for vertex in occ.vertices
      {
        if used[vertex] {allDisjoint = false; break}
        used[vertex] = true
      }
      if !allDisjoint {break}
    }
    if allDisjoint {return occurrences}

    // Compute conflict degree (number of overlapping occurrences in this bucket) and select lowest-conflict first
    var ofVertex: [[Int]] = Array(repeating: [], count: numberOfVertices)
    for (index, occ) in occurrences.enumerated()
    {
      for vertex in occ.vertices {ofVertex[vertex].append(index)}
    }
    var conflictDegree: [Int] = Array(repeating: 0, count: occurrences.count)
    for (index, occ) in occurrences.enumerated()
    {
      var neighborsSet: Set<Int> = []
      for vertex in occ.vertices
      {
        for other in ofVertex[vertex] where other != index {neighborsSet.insert(other)}
      }
      conflictDegree[index] = neighborsSet.count
    }

    let order: [Int] = occurrences.indices.sorted{
      if conflictDegree[$0] != conflictDegree[$1] {return conflictDegree[$0] < conflictDegree[$1]}
      return occurrences[$0].vertices.lexicographicallyPrecedes(occurrences[$1].vertices)
    }

    used = Array(repeating: false, count: numberOfVertices)
    var packed: [Occurrence] = []
    for index in order
    {
      let occ: Occurrence = occurrences[index]
      if occ.vertices.allSatisfy({!used[$0]})
      {
        for vertex in occ.vertices {used[vertex] = true}
        packed.append(occ)
      }
    }
    return packed
  }

  private static func exactCover(numberOfVertices: Int, occurrences: [Occurrence], classOfLink: [Int]?, numberOfClasses: Int, maximumNumberOfSearchSteps: Int, cancelHandler: () -> Bool) -> [Int]?
  {
    var internalClasses: [[Int]] = Array(repeating: [], count: occurrences.count)
    var bridgingClasses: [[Int]] = Array(repeating: [], count: occurrences.count)
    var occurrencesOfVertex: [[Int]] = Array(repeating: [], count: numberOfVertices)
    for (index, occurrence) in occurrences.enumerated()
    {
      if let classOfLink: [Int] = classOfLink
      {
        let inside: Set<Int> = Set(occurrence.internalLinks.map{classOfLink[$0]})
        let outside: Set<Int> = Set(occurrence.bridgingLinks.map{classOfLink[$0]})
        guard inside.isDisjoint(with: outside) else {continue}
        internalClasses[index] = Array(inside)
        bridgingClasses[index] = Array(outside)
      }
      for vertex in occurrence.vertices
      {
        occurrencesOfVertex[vertex].append(index)
      }
    }
    guard occurrencesOfVertex.allSatisfy({!$0.isEmpty}) else {return nil}

    let checkClasses: Bool = classOfLink != nil
    var isCovered: [Bool] = Array(repeating: false, count: numberOfVertices)
    var numberOfUncovered: Int = numberOfVertices
    var internalCount: [Int] = Array(repeating: 0, count: max(numberOfClasses, 1))
    var bridgingCount: [Int] = Array(repeating: 0, count: max(numberOfClasses, 1))
    var chosen: [Int] = []
    var remainingSteps: Int = maximumNumberOfSearchSteps

    func isAvailable(_ index: Int) -> Bool
    {
      for vertex in occurrences[index].vertices where isCovered[vertex] {return false}
      if checkClasses
      {
        for linkClass in internalClasses[index] where bridgingCount[linkClass] > 0 {return false}
        for linkClass in bridgingClasses[index] where internalCount[linkClass] > 0 {return false}
      }
      return true
    }

    func search() -> Bool
    {
      if numberOfUncovered == 0 {return true}
      remainingSteps -= 1
      if remainingSteps < 0 {return false}
      if (remainingSteps & 1023) == 0 && cancelHandler() {remainingSteps = -1; return false}

      var bestVertex: Int = -1
      var bestCount: Int = Int.max
      for vertex in 0..<numberOfVertices where !isCovered[vertex]
      {
        var count: Int = 0
        for index in occurrencesOfVertex[vertex] where isAvailable(index)
        {
          count += 1
          if count >= bestCount {break}
        }
        if count == 0 {return false}
        if count < bestCount
        {
          bestCount = count
          bestVertex = vertex
          if count == 1 {break}
        }
      }

      let candidates: [Int] = occurrencesOfVertex[bestVertex].filter{isAvailable($0)}
      for index in candidates
      {
        let vertices: [Int] = occurrences[index].vertices
        for vertex in vertices {isCovered[vertex] = true}
        if checkClasses
        {
          for linkClass in internalClasses[index] {internalCount[linkClass] += 1}
          for linkClass in bridgingClasses[index] {bridgingCount[linkClass] += 1}
        }
        numberOfUncovered -= vertices.count
        chosen.append(index)

        if search() {return true}

        chosen.removeLast()
        numberOfUncovered += vertices.count
        if checkClasses
        {
          for linkClass in internalClasses[index] {internalCount[linkClass] -= 1}
          for linkClass in bridgingClasses[index] {bridgingCount[linkClass] -= 1}
        }
        for vertex in vertices {isCovered[vertex] = false}
        if remainingSteps < 0 {return false}
      }
      return false
    }

    return search() ? chosen : nil
  }
}
