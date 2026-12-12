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

// Divides the net of a zeolite into secondary building units (SBUs), using the 23 official IZA-SC SBU topologies.
// The net has the T-atoms as vertices and a link for every T-O-T bridge. An SBU is a finite, non-chiral unit of up to
// 16 T-atoms; a framework is described by one type of SBU when its T-atoms can be partitioned into disjoint copies of
// that unit, each T-atom in exactly one.
//
// The search, per type of SBU:
//   1. find every occurrence of the unit in the net as an induced subgraph (no extra links among its T-atoms), with
//      every fundamental ring of the unit being a shortest ring of the net (no shorter path between two of its T-atoms
//      than along the ring).
//   2. choose occurrences that cover every T-atom exactly once (exact cover by backtracking with MRV).
//
// In the IZA database, an SBU assemblage does not necessarily preserve every crystallographic symmetry operation of the
// framework (e.g., ANA, EDI, NAT, HEU, or double 8-rings in RHO have symmetry-equivalent links that are internal in
// some places and bridging in others). At the same time, the division should be consistent whether a framework is given
// with its space-group symmetry, in P1, or as a supercell. Links and vertices are therefore classed by the infinite
// periodic net itself (shortest ring counts through each link up to 8-rings, refined by Weisfeiler-Lehman), and covers
// are sought in four stages:
//   - Stage 0: double rings (8-8, 6-6, 4-4), strictly link-class invariant first, then uniform unit orbit
//   - Stage 1: all remaining SBUs, strictly link-class invariant (all links of a net class internal or all bridging)
//   - Stage 2: all remaining SBUs, uniform unit orbit (all chosen units share the same topological vertex/link classes)
//   - Stage 3: unconstrained fallback (for frameworks requiring multiple symmetry-inequivalent unit orbits, e.g. FER, MEL)

public enum SKSecondaryBuildingUnitAssigner
{
  /// A T-O-T bridge between two vertices of the net
  public struct Link
  {
    public let vertex1: Int
    public let vertex2: Int
    /// the cell of vertex2 relative to the cell of vertex1
    public let shift: SIMD3<Int32>
    /// links that symmetry maps onto each other have the same class
    public let symmetryClass: Int

    public init(vertex1: Int, vertex2: Int, shift: SIMD3<Int32>, symmetryClass: Int)
    {
      self.vertex1 = vertex1
      self.vertex2 = vertex2
      self.shift = shift
      self.symmetryClass = symmetryClass
    }
  }

  public struct Assignment
  {
    /// the symbol of the unit, like "6-6" or "5-1"
    public let symbol: String
    /// what the unit is, like "double 6-ring" or "5-ring with a branch"
    public let unitDescription: String
    /// the vertices of each unit
    public let units: [[Int]]
    /// per link, in the order they were given: the unit it is inside of, or nil for a link between two units
    public let unitOfLink: [Int?]
  }

  // MARK: The 23 official IZA Secondary Building Units
  // =====================================================================

  private struct Template
  {
    let symbol: String
    /// the symbol in words
    let unitDescription: String
    let size: Int
    let adjacency: [[Bool]]
    /// per vertex, an earlier vertex that it is linked to (spanning-tree order)
    let anchor: [Int]
    /// every vertex is equivalent to every other one: an occurrence is then only searched from its lowest vertex
    let isVertexTransitive: Bool
    /// all fundamental rings of the unit; each must be a shortest ring of the net
    let rings: [[Int]]
    /// if > 0, vertices 0..<prefixRingSize form a ring in order (enables early distance pruning during placement)
    let prefixRingSize: Int
    /// the largest fundamental ring size in this template
    let maximumRingSize: Int
    /// true for double rings (8-8, 6-6, 4-4), which are checked in Stage 0
    let isDoubleRing: Bool

    init(symbol: String, description: String, size: Int, links: [(Int, Int)], rings: [[Int]], isVertexTransitive: Bool = false, isDoubleRing: Bool = false)
    {
      self.symbol = symbol
      self.unitDescription = description
      self.size = size
      var adjacency: [[Bool]] = Array(repeating: Array(repeating: false, count: size), count: size)
      for (vertex1, vertex2) in links
      {
        adjacency[vertex1][vertex2] = true
        adjacency[vertex2][vertex1] = true
      }
      self.adjacency = adjacency

      var anchor: [Int] = [0]
      for vertex in 1..<size
      {
        guard let previous: Int = (0..<vertex).first(where: {adjacency[$0][vertex]}) else
        {
          preconditionFailure("SBU template \(symbol): vertex \(vertex) has no earlier neighbor")
        }
        anchor.append(previous)
      }
      self.anchor = anchor
      self.isVertexTransitive = isVertexTransitive
      self.rings = rings
      if let firstRing: [Int] = rings.first, firstRing == Array(0..<firstRing.count)
      {
        self.prefixRingSize = firstRing.count
      }
      else
      {
        self.prefixRingSize = 0
      }
      self.maximumRingSize = rings.map{$0.count}.max() ?? 0
      self.isDoubleRing = isDoubleRing
    }

    static func ringLinks(_ size: Int) -> [(Int, Int)]
    {
      return (0..<size).map{($0, ($0 + 1) % size)}
    }

    /// A single ring: 3, 4, 6, 8, 12
    static func ring(_ size: Int) -> Template
    {
      return Template(symbol: "\(size)", description: "\(size)-ring", size: size, links: ringLinks(size),
                      rings: [Array(0..<size)], isVertexTransitive: true)
    }

    /// A double ring: 4-4, 6-6, 8-8. The vertices go along the rungs, so that a wrong start is given up early.
    static func doubleRing(_ size: Int) -> Template
    {
      var links: [(Int, Int)] = []
      var rings: [[Int]] = [(0..<size).map{2 * $0}, (0..<size).map{2 * $0 + 1}]
      for index in 0..<size
      {
        let next: Int = (index + 1) % size
        links.append((2 * index, 2 * index + 1))
        links.append((2 * index, 2 * next))
        links.append((2 * index + 1, 2 * next + 1))
        rings.append([2 * index, 2 * next, 2 * next + 1, 2 * index + 1])
      }
      return Template(symbol: "\(size)-\(size)", description: "double \(size)-ring", size: 2 * size, links: links,
                      rings: rings, isVertexTransitive: true, isDoubleRing: true)
    }

    /// A ring with a single T-atom on one of its vertices: 4-1, 5-1
    static func ringWithBranch(_ size: Int) -> Template
    {
      return Template(symbol: "\(size)-1", description: "\(size)-ring with a branch", size: size + 1,
                      links: ringLinks(size) + [(0, size)], rings: [Array(0..<size)])
    }

    /// A ring with a chain of T-atoms over one of its edges, forming a second ring: 4-2, 5-3, 6-2
    static func ringWithBridge(_ size: Int, _ length: Int) -> Template
    {
      var links: [(Int, Int)] = ringLinks(size) + [(0, size), (1, size + length - 1)]
      var secondRing: [Int] = [0]
      for index in 0..<length
      {
        secondRing.append(size + index)
        if index < length - 1
        {
          links.append((size + index, size + index + 1))
        }
      }
      secondRing.append(1)
      return Template(symbol: "\(size)-\(length)", description: "\(size)-ring with a bridge of \(length)", size: size + length,
                      links: links, rings: [Array(0..<size), secondRing])
    }
  }

  /// All 23 official IZA SBUs, ordered by structural specificity and IZA preference:
  /// double rings -> polyhedral/compact cages -> canonical single & branched rings (5-1, 4-1, 6, 1-5-1, 5-[1,1], 6-2, 4) ->
  /// larger/fused/doubly-branched rings (8, 4-2, 5-3, 2-6-2, 1-4-1, 4-[1,1]) -> 3-ring -> 12-ring last.
  /// Note: `2-6-2` is checked before `5-1` in Stage 1 (strict net symmetry, e.g. MSO), and in its listed position in
  /// Stages 2-3 so frameworks with d4r cages (AST, ASV, UOZ) keep their canonical 4-1 description.
  private static let templates: [Template] = [
    // Double rings (1.50 edges/T) — Stage 0
    Template.doubleRing(8),
    Template.doubleRing(6),
    Template.doubleRing(4),

    // Polyhedral & compact multi-ring units
    // 4-4-: a double 4-ring missing one rung (8 vertices, 11 edges: AFR, OWE, SFO, ZON)
    Template(symbol: "4-4-", description: "open double 4-ring", size: 8,
             links: Template.ringLinks(4) + [(0, 4), (1, 5), (4, 5), (5, 6), (3, 7), (4, 7), (6, 7)],
             rings: [[0, 1, 2, 3], [4, 5, 6, 7], [0, 1, 5, 4], [0, 3, 7, 4]]),
    // 4-4=1: two 4-rings joined by two rungs and a bridging T-atom forming two 5-rings (9 vertices, 12 edges: HEU, RRO, STI)
    Template(symbol: "4-4=1", description: "bridged double 4-ring", size: 9,
             links: Template.ringLinks(4) + [(0, 4), (4, 5), (1, 6), (5, 6), (6, 7), (3, 8), (5, 8), (7, 8)],
             rings: [[0, 1, 2, 3], [5, 6, 7, 8], [0, 1, 6, 5, 4], [0, 3, 8, 5, 4]]),
    // 4=1: a 4-ring with a T-atom bridging two opposite vertices (5 vertices, 6 edges: EDI, NAT, THO)
    Template(symbol: "4=1", description: "4-ring bridged by a T-atom", size: 5,
             links: Template.ringLinks(4) + [(0, 4), (2, 4)],
             rings: [[0, 1, 2, 3], [0, 1, 2, 4], [0, 3, 2, 4]]),
    // 6*1: a cube missing one corner — a 6-ring capped at three alternating corners by one T-atom (7 vertices, 9 edges: AFS, BPH)
    Template(symbol: "6*1", description: "6-ring bridged at three corners", size: 7,
             links: Template.ringLinks(6) + [(0, 6), (2, 6), (4, 6)],
             rings: [[0, 1, 2, 6], [2, 3, 4, 6], [4, 5, 0, 6]]),
    // spiro-5: two 3-rings sharing a vertex (5 vertices, 6 edges: WEI, OSO)
    Template(symbol: "spiro-5", description: "two 3-rings sharing a T-atom", size: 5,
             links: [(0, 1), (1, 2), (2, 0), (0, 3), (3, 4), (4, 0)],
             rings: [[0, 1, 2], [0, 3, 4]]),

    // Core canonical IZA units: singly-branched rings, 6-ring, doubly-branched 5-rings, 6-2, and 4-ring
    Template.ringWithBranch(5),
    Template.ringWithBranch(4),
    Template.ring(6),
    // 1-5-1: a 5-ring with branches on two non-adjacent vertices (7 vertices, 7 edges: CON, EUO, IWR, IWW)
    Template(symbol: "1-5-1", description: "5-ring with two non-adjacent branches", size: 7,
             links: Template.ringLinks(5) + [(0, 5), (2, 6)],
             rings: [[0, 1, 2, 3, 4]]),
    // 5-[1,1]: a 5-ring with branches on two adjacent vertices (7 vertices, 7 edges: -CHI, MTW)
    Template(symbol: "5-[1,1]", description: "5-ring with two adjacent branches", size: 7,
             links: Template.ringLinks(5) + [(0, 5), (1, 6)],
             rings: [[0, 1, 2, 3, 4]]),
    Template.ringWithBridge(6, 2),
    Template.ring(4),

    // Secondary rings & bridged/doubly-branched units
    Template.ring(8),
    Template.ringWithBridge(4, 2),
    Template.ringWithBridge(5, 3),
    // 2-6-2: a 6-ring with a chain of two over each of two opposite edges (10 vertices, 12 edges: AFO, MSO, TER)
    Template(symbol: "2-6-2", description: "6-ring with two bridges of 2", size: 10,
             links: Template.ringLinks(6) + [(0, 6), (1, 7), (6, 7), (3, 8), (4, 9), (8, 9)],
             rings: [[0, 1, 2, 3, 4, 5], [0, 1, 7, 6], [3, 4, 9, 8]]),
    // 1-4-1: a 4-ring with branches on two opposite vertices (6 vertices, 6 edges: ANA, ITW, LAU, ...)
    Template(symbol: "1-4-1", description: "4-ring with two opposite branches", size: 6,
             links: Template.ringLinks(4) + [(0, 4), (2, 5)],
             rings: [[0, 1, 2, 3]]),
    // 4-[1,1]: a 4-ring with branches on two adjacent vertices (6 vertices, 6 edges: ANA, ATV, CZP, ITW, -LIT)
    Template(symbol: "4-[1,1]", description: "4-ring with two adjacent branches", size: 6,
             links: Template.ringLinks(4) + [(0, 4), (1, 5)],
             rings: [[0, 1, 2, 3]]),

    // 3-ring and 12-ring last
    Template.ring(3),
    // last: a closed path of 12 around a cage can pass for a 12-ring even without 12-ring channels
    Template.ring(12)
  ]

  // MARK: The search
  // =====================================================================

  private struct Neighbor
  {
    let vertex: Int
    let shift: SIMD3<Int32>
    let link: Int
  }

  /// A vertex in a periodic image cell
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

  /// Per vertex, the graph distance in links to vertices around it up to `maximumDistance`
  private static func distances(neighbors: [[Neighbor]], upTo maximumDistance: Int) -> [[Site: Int]]
  {
    return neighbors.indices.map{root in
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
  }

  private struct Occurrence
  {
    let vertices: [Int]
    let internalLinks: [Int]
    let bridgingLinks: [Int]
  }

  /// The largest ring counted to classify links and vertices topologically
  private static let classificationRingLimit: Int = 8

  /// The division of the net into secondary building units, or nil when no unit divides it.
  /// - parameter maximumNumberOfSearchSteps: the search for a division with one type of unit is given up after this many steps
  public static func assign(numberOfVertices: Int, links: [Link], maximumNumberOfSearchSteps: Int = 20000, cancelHandler: () -> Bool = {return false}) -> Assignment?
  {
    guard numberOfVertices > 0 else {return nil}

    var neighbors: [[Neighbor]] = Array(repeating: [], count: numberOfVertices)
    for (index, link) in links.enumerated()
    {
      guard link.vertex1 >= 0, link.vertex1 < numberOfVertices, link.vertex2 >= 0, link.vertex2 < numberOfVertices else {continue}
      // skip degenerate zero-shift self-loops; keep periodic self-image links so distances, classes, and bridges stay exact
      if link.vertex1 == link.vertex2 && link.shift == SIMD3<Int32>(0, 0, 0) {continue}
      guard !neighbors[link.vertex1].contains(where: {$0.vertex == link.vertex2 && $0.shift == link.shift}) else {continue}
      neighbors[link.vertex1].append(Neighbor(vertex: link.vertex2, shift: link.shift, link: index))
      let reverseShift: SIMD3<Int32> = SIMD3<Int32>(0, 0, 0) &- link.shift
      if link.vertex1 != link.vertex2 || reverseShift != link.shift
      {
        neighbors[link.vertex2].append(Neighbor(vertex: link.vertex1, shift: reverseShift, link: index))
      }
    }

    let applicableTemplates: [Template] = templates.filter{numberOfVertices % $0.size == 0}
    guard !applicableTemplates.isEmpty else {return nil}

    // Most SBUs have rings of size <= 8 (needing BFS depth <= 4). Compute depth 6 lazily only if 12-ring is reached.
    let distances4: [[Site: Int]] = distances(neighbors: neighbors, upTo: classificationRingLimit / 2)
    var distances6: [[Site: Int]]? = nil
    func distancesFor(_ template: Template) -> [[Site: Int]]
    {
      if template.maximumRingSize <= classificationRingLimit {return distances4}
      if let cached: [[Site: Int]] = distances6 {return cached}
      let computed: [[Site: Int]] = distances(neighbors: neighbors, upTo: template.maximumRingSize / 2)
      distances6 = computed
      return computed
    }

    let givenClasses: [Int] = numbered(links.map{$0.symmetryClass})
    let numberOfGivenClasses: Int = (givenClasses.max() ?? -1) + 1
    let hasNontrivialGivenSymmetry: Bool = numberOfGivenClasses < links.count

    let (netLinkClasses, netVertexClasses): ([Int], [Int]) = netClasses(links: links, neighbors: neighbors, distances: distances4)
    let numberOfNetClasses: Int = (netLinkClasses.max() ?? -1) + 1

    var occurrencesOfTemplate: [[Occurrence]?] = Array(repeating: nil, count: applicableTemplates.count)
    func occurrencesFor(_ index: Int) -> [Occurrence]
    {
      if let cached: [Occurrence] = occurrencesOfTemplate[index] {return cached}
      let template: Template = applicableTemplates[index]
      let computed: [Occurrence] = occurrences(of: template, neighbors: neighbors, distances: distancesFor(template))
      occurrencesOfTemplate[index] = computed
      return computed
    }

    func makeAssignment(template: Template, occurrences: [Occurrence], chosen: [Int]) -> Assignment
    {
      var unitOfLink: [Int?] = Array(repeating: nil, count: links.count)
      for (unit, occurrence) in chosen.enumerated()
      {
        for link in occurrences[occurrence].internalLinks
        {
          unitOfLink[link] = unit
        }
      }
      return Assignment(symbol: template.symbol, unitDescription: template.unitDescription, units: chosen.map{occurrences[$0].vertices}, unitOfLink: unitOfLink)
    }

    // Scale search budget gently for large unit cells (e.g. IMF with 288 T-atoms)
    let searchStepBudget: Int = max(maximumNumberOfSearchSteps, numberOfVertices * 400)

    func tryStrict(_ index: Int) -> Assignment?
    {
      if cancelHandler() {return nil}
      let occs: [Occurrence] = occurrencesFor(index)
      guard let chosen: [Int] = cover(numberOfVertices: numberOfVertices, occurrences: occs, classOfLink: netLinkClasses, numberOfClasses: numberOfNetClasses, maximumNumberOfSearchSteps: searchStepBudget, cancelHandler: cancelHandler) else {return nil}
      return makeAssignment(template: applicableTemplates[index], occurrences: occs, chosen: chosen)
    }

    func tryUniform(_ index: Int) -> Assignment?
    {
      if cancelHandler() {return nil}
      let occs: [Occurrence] = occurrencesFor(index)
      guard !occs.isEmpty else {return nil}

      var signatureOrder: [[Int]] = []
      var bucketOfSignature: [[Int]: [Occurrence]] = [:]
      for occurrence in occs
      {
        var signature: [Int] = occurrence.vertices.map{netVertexClasses[$0]}.sorted()
        signature.append(-1)
        signature.append(contentsOf: occurrence.internalLinks.map{netLinkClasses[$0]}.sorted())
        signature.append(-2)
        signature.append(contentsOf: occurrence.bridgingLinks.map{netLinkClasses[$0]}.sorted())
        if bucketOfSignature[signature] == nil
        {
          signatureOrder.append(signature)
        }
        bucketOfSignature[signature, default: []].append(occurrence)
      }

      // Within a uniform topological orbit, prefer a cover that also respects the crystal's given symmetry classes when possible
      if hasNontrivialGivenSymmetry
      {
        for signature in signatureOrder
        {
          if cancelHandler() {return nil}
          let bucket: [Occurrence] = bucketOfSignature[signature] ?? []
          if let chosen: [Int] = cover(numberOfVertices: numberOfVertices, occurrences: bucket, classOfLink: givenClasses, numberOfClasses: numberOfGivenClasses, maximumNumberOfSearchSteps: searchStepBudget, cancelHandler: cancelHandler)
          {
            return makeAssignment(template: applicableTemplates[index], occurrences: bucket, chosen: chosen)
          }
        }
      }
      for signature in signatureOrder
      {
        if cancelHandler() {return nil}
        let bucket: [Occurrence] = bucketOfSignature[signature] ?? []
        if let chosen: [Int] = cover(numberOfVertices: numberOfVertices, occurrences: bucket, classOfLink: nil, numberOfClasses: 0, maximumNumberOfSearchSteps: searchStepBudget, cancelHandler: cancelHandler)
        {
          return makeAssignment(template: applicableTemplates[index], occurrences: bucket, chosen: chosen)
        }
      }
      return nil
    }

    let doubleRingIndices: [Int] = applicableTemplates.indices.filter{applicableTemplates[$0].isDoubleRing}
    let otherIndices: [Int] = applicableTemplates.indices.filter{!applicableTemplates[$0].isDoubleRing}
    // In Stage 1 (strict net symmetry), try 2-6-2 right before 5-1 (so MSO gets its signature 2-6-2).
    var strictOtherIndices: [Int] = otherIndices
    if let idx262: Int = strictOtherIndices.firstIndex(where: {applicableTemplates[$0].symbol == "2-6-2"}),
       let idx51: Int = strictOtherIndices.firstIndex(where: {applicableTemplates[$0].symbol == "5-1" || applicableTemplates[$0].symbol == "4-1" || applicableTemplates[$0].symbol == "6"}),
       idx262 > idx51
    {
      let moved: Int = strictOtherIndices.remove(at: idx262)
      strictOtherIndices.insert(moved, at: idx51)
    }

    // Stage 0: double rings (8-8, 6-6, 4-4) — strict net-symmetry first, then uniform unit orbit (e.g. RHO 8-8)
    for index in doubleRingIndices
    {
      if let assignment: Assignment = tryStrict(index) {return assignment}
    }
    for index in doubleRingIndices
    {
      if let assignment: Assignment = tryUniform(index) {return assignment}
    }

    // Stage 1: all remaining templates with strict link-class invariance
    for index in strictOtherIndices
    {
      if let assignment: Assignment = tryStrict(index) {return assignment}
    }

    // Stage 2: all remaining templates with uniform unit orbit
    for index in otherIndices
    {
      if let assignment: Assignment = tryUniform(index) {return assignment}
    }

    // Stage 3: unconstrained fallback (frameworks needing multiple symmetry-inequivalent unit orbits, e.g. FER, MEL, ISV, IMF)
    for index in applicableTemplates.indices
    {
      if cancelHandler() {return nil}
      let template: Template = applicableTemplates[index]
      let occs: [Occurrence] = occurrencesFor(index)
      if hasNontrivialGivenSymmetry,
         let chosen: [Int] = cover(numberOfVertices: numberOfVertices, occurrences: occs, classOfLink: givenClasses, numberOfClasses: numberOfGivenClasses, maximumNumberOfSearchSteps: searchStepBudget, cancelHandler: cancelHandler)
      {
        return makeAssignment(template: template, occurrences: occs, chosen: chosen)
      }
      if let chosen: [Int] = cover(numberOfVertices: numberOfVertices, occurrences: occs, classOfLink: nil, numberOfClasses: 0, maximumNumberOfSearchSteps: searchStepBudget, cancelHandler: cancelHandler)
      {
        return makeAssignment(template: template, occurrences: occs, chosen: chosen)
      }
      // For single 6-rings, also allow chordless induced 6-rings whose opposite corners have an external 2-step path
      // through an adjacent 4-ring (e.g. SZR).
      if template.symbol == "6"
      {
        let induced6: [Occurrence] = occurrences(of: template, neighbors: neighbors, distances: distances4, requireShortestRings: false)
        if let chosen: [Int] = cover(numberOfVertices: numberOfVertices, occurrences: induced6, classOfLink: nil, numberOfClasses: 0, maximumNumberOfSearchSteps: searchStepBudget, cancelHandler: cancelHandler)
        {
          return makeAssignment(template: template, occurrences: induced6, chosen: chosen)
        }
      }
    }

    return nil
  }

  /// The values numbered from zero, in the order they first appear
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

  /// The links and vertices classed by how the periodic net looks from them: the number of shortest rings of each size
  /// up to `classificationRingLimit` through each link, refined with Weisfeiler-Lehman iterations.
  private static func netClasses(links: [Link], neighbors: [[Neighbor]], distances: [[Site: Int]]) -> (links: [Int], vertices: [Int])
  {
    var signatures: [[Int]] = Array(repeating: [], count: links.count)
    for size in 3...classificationRingLimit
    {
      var numberOfRings: [Int] = Array(repeating: 0, count: links.count)
      for ring in occurrences(of: Template.ring(size), neighbors: neighbors, distances: distances)
      {
        for link in ring.internalLinks
        {
          numberOfRings[link] += 1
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
      // a vertex by the links at it, a link by the vertices at its ends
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
    return (classOfLink, classOfVertex)
  }

  /// Every occurrence of the unit in the net
  private static func occurrences(of template: Template, neighbors: [[Neighbor]], distances: [[Site: Int]], requireShortestRings: Bool = true) -> [Occurrence]
  {
    let size: Int = template.size
    let prefixRingSize: Int = requireShortestRings ? template.prefixRingSize : 0
    let rings: [[Int]] = requireShortestRings ? template.rings : []
    var vertex: [Int] = Array(repeating: 0, count: size)
    var cell: [SIMD3<Int32>] = Array(repeating: SIMD3<Int32>(0, 0, 0), count: size)
    var seen: Set<[Int32]> = []
    var occurrences: [Occurrence] = []

    func link(_ vertex1: Int, _ cell1: SIMD3<Int32>, _ vertex2: Int, _ cell2: SIMD3<Int32>) -> Int?
    {
      let shift: SIMD3<Int32> = cell2 &- cell1
      for neighbor in neighbors[vertex1] where neighbor.vertex == vertex2 && neighbor.shift == shift
      {
        return neighbor.link
      }
      return nil
    }

    /// Whether every fundamental ring of the template is a shortest ring of the net
    func hasShortestRings() -> Bool
    {
      for ring in rings
      {
        let ringLength: Int = ring.count
        for index1 in 0..<ringLength
        {
          let v1: Int = vertex[ring[index1]]
          let c1: SIMD3<Int32> = cell[ring[index1]]
          for index2 in (index1 + 1)..<ringLength
          {
            let along: Int = min(index2 - index1, ringLength - (index2 - index1))
            if distances[v1][Site(vertex[ring[index2]], cell[ring[index2]] &- c1)] != along {return false}
          }
        }
      }
      return true
    }

    func record()
    {
      guard hasShortestRings() else {return}

      // the same occurrence is found from each of its vertices, and once more for each of its symmetries
      let order: [Int] = (0..<size).sorted{vertex[$0] < vertex[$1]}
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
      occurrences.append(Occurrence(vertices: order.map{vertex[$0]}, internalLinks: internalLinks, bridgingLinks: bridgingLinks))
    }

    func place(_ index: Int)
    {
      if index == size
      {
        record()
        return
      }
      let anchor: Int = template.anchor[index]
      for neighbor in neighbors[vertex[anchor]]
      {
        if template.isVertexTransitive && neighbor.vertex < vertex[0] {continue}
        let neighborCell: SIMD3<Int32> = cell[anchor] &+ neighbor.shift
        // on a prefix ring of the net: as far from the first vertex as it is along the ring
        if index < prefixRingSize && distances[vertex[0]][Site(neighbor.vertex, neighborCell)] != min(index, prefixRingSize - index) {continue}
        var fits: Bool = true
        for earlier in 0..<index
        {
          // a T-atom is in a unit once, and the links among the T-atoms are those of the unit and no others
          if vertex[earlier] == neighbor.vertex ||
             (link(vertex[earlier], cell[earlier], neighbor.vertex, neighborCell) != nil) != template.adjacency[earlier][index]
          {
            fits = false
            break
          }
        }
        if fits
        {
          vertex[index] = neighbor.vertex
          cell[index] = neighborCell
          place(index + 1)
        }
      }
    }

    for root in neighbors.indices
    {
      vertex[0] = root
      cell[0] = SIMD3<Int32>(0, 0, 0)
      place(1)
    }

    return occurrences
  }

  /// Occurrences that together hold every vertex exactly once. When `classOfLink` is non-nil, all links of a class must
  /// be inside a unit or all between units. Returns nil when there is no cover or the search limit is exceeded.
  private static func cover(numberOfVertices: Int, occurrences: [Occurrence], classOfLink: [Int]?, numberOfClasses: Int, maximumNumberOfSearchSteps: Int, cancelHandler: () -> Bool) -> [Int]?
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
        // links of one class are not both inside and outside a unit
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

      // the uncovered vertex with the fewest available units (zero-allocation scan)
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
