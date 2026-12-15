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

// The building blocks of a zeolite. A zeolite has no bond to cut: every oxygen bridges two T-atoms. It is laid out as
// its secondary building units, the units of T-atoms that `SKSecondaryBuildingUnitAssigner` divides the net into
// (double 6-rings for FAU, 5-1 units for MFI), or — when no single SBU divides the net — as its composite building
// units (`SKCompositeBuildingUnitAssigner`, e.g. cages and double rings). The oxygens within a unit belong to it, and
// the oxygens that link two units are a block of their own.

extension SKBuildingBlockAssigner
{
  /// The elements on the tetrahedral sites of zeolites and zeotypes
  private static let tetrahedralAtomicNumbers: Set<Int> = [4, 5, 12, 13, 14, 15, 22, 25, 26, 27, 30, 31, 32, 33]

  private struct ZeoliteNet
  {
    let vertexOfAtom: [Int]
    let atomOfVertex: [Int]
    let links: [SKSecondaryBuildingUnitAssigner.Link]
    let oxygenOfLink: [Int]
    let isOxygen: [Bool]
  }

  /// Extracts the periodic T-atom net and bridging oxygens of a zeolite, or nil if the graph is not a zeolite T-O net.
  private static func extractZeoliteNet(_ graph: SKBondGraph) -> ZeoliteNet?
  {
    let atomicNumbers: [Int] = graph.atomicNumbers
    let isOxygen: [Bool] = atomicNumbers.map{$0 == 8}

    // the T-atoms: surrounded by oxygens
    var vertexOfAtom: [Int] = Array(repeating: -1, count: atomicNumbers.count)
    var atomOfVertex: [Int] = []
    for index in atomicNumbers.indices where tetrahedralAtomicNumbers.contains(atomicNumbers[index])
    {
      let heavyNeighbors: [Int] = graph.neighbors[index].map{$0.index}.filter{atomicNumbers[$0] != 1}
      let numberOfOxygens: Int = heavyNeighbors.filter({isOxygen[$0]}).count
      if heavyNeighbors.count <= 4 && numberOfOxygens >= 3
      {
        vertexOfAtom[index] = atomOfVertex.count
        atomOfVertex.append(index)
      }
      else if numberOfOxygens > 0
      {
        // not a net of tetrahedra (or the bonds are not those of one): better no building units than wrong ones
        return nil
      }
    }
    guard !atomOfVertex.isEmpty else {return nil}

    // the net: a link for every oxygen that bridges two T-atoms
    var links: [SKSecondaryBuildingUnitAssigner.Link] = []
    var oxygenOfLink: [Int] = []
    var degree: [Int] = Array(repeating: 0, count: atomOfVertex.count)
    for oxygen in atomicNumbers.indices where isOxygen[oxygen]
    {
      let bridged: [SKBondGraph.Neighbor] = graph.neighbors[oxygen].filter{vertexOfAtom[$0.index] >= 0}
      guard bridged.count <= 2 else {return nil}
      guard bridged.count == 2 else {continue}
      links.append(SKSecondaryBuildingUnitAssigner.Link(vertex1: vertexOfAtom[bridged[0].index], vertex2: vertexOfAtom[bridged[1].index],
                                                        shift: bridged[1].shift &- bridged[0].shift, symmetryClass: graph.symmetryClass[oxygen]))
      oxygenOfLink.append(oxygen)
      degree[vertexOfAtom[bridged[0].index]] += 1
      degree[vertexOfAtom[bridged[1].index]] += 1
    }
    // a zeolite: every T-atom is linked to at least three others (four, unless the framework is interrupted)
    guard degree.allSatisfy({$0 >= 3}) else {return nil}

    return ZeoliteNet(vertexOfAtom: vertexOfAtom, atomOfVertex: atomOfVertex, links: links, oxygenOfLink: oxygenOfLink, isOxygen: isOxygen)
  }

  /// Attaches acid-site hydrogens to their oxygens and gathers any remaining coordinated (hydroxyl) or guest pieces.
  private static func finishZeoliteBlocks(_ graph: SKBondGraph, net: ZeoliteNet, componentAtoms: inout [[Int]], labels: inout [SKBuildingBlockLabel?], component: inout [Int], coordinatedOrder: Int, guestOrder: Int) -> SKBuildingBlocks
  {
    let atomicNumbers: [Int] = graph.atomicNumbers

    // the hydrogen of an acid site goes with its oxygen
    for index in atomicNumbers.indices where atomicNumbers[index] == 1
    {
      if let oxygen: Int = graph.neighbors[index].map({$0.index}).first(where: {net.isOxygen[$0] && component[$0] >= 0})
      {
        component[index] = component[oxygen]
        componentAtoms[component[oxygen]].append(index)
      }
    }

    // what is left, per connected piece: bonded to a T-atom (a hydroxyl) or not (a cation, water, a template)
    for seed in atomicNumbers.indices where component[seed] < 0
    {
      let identifier: Int = componentAtoms.count
      var members: [Int] = [seed]
      component[seed] = identifier
      var isCoordinated: Bool = false
      var next: Int = 0
      while next < members.count
      {
        let index: Int = members[next]
        next += 1
        for neighbor in graph.neighbors[index]
        {
          if net.vertexOfAtom[neighbor.index] >= 0
          {
            isCoordinated = true
          }
          else if component[neighbor.index] < 0
          {
            component[neighbor.index] = identifier
            members.append(neighbor.index)
          }
        }
      }
      componentAtoms.append(members)
      labels.append(SKBuildingBlockLabel(title: isCoordinated ? coordinatedTitle : guestTitle, name: formula(of: members.map{atomicNumbers[$0]}), order: isCoordinated ? coordinatedOrder : guestOrder))
    }

    return SKBuildingBlocks(componentAtoms: componentAtoms, labels: labels)
  }

  /// The secondary building units of a zeolite, or nil when the structure is not a net of T-atoms that are bridged by
  /// oxygens, or when no secondary building unit divides the net.
  static func secondaryBuildingUnits(_ graph: SKBondGraph) -> SKBuildingBlocks?
  {
    guard let net: ZeoliteNet = extractZeoliteNet(graph) else {return nil}
    guard let assignment: SKSecondaryBuildingUnitAssigner.Assignment = SKSecondaryBuildingUnitAssigner.assign(numberOfVertices: net.atomOfVertex.count, links: net.links) else {return nil}

    var componentAtoms: [[Int]] = assignment.units.map{$0.map{net.atomOfVertex[$0]}}
    var labels: [SKBuildingBlockLabel?] = Array(repeating: SKBuildingBlockLabel(title: "SBU", name: assignment.symbol, order: 0, detail: assignment.unitDescription), count: componentAtoms.count)
    let bridge: Int = componentAtoms.count
    componentAtoms.append([])
    labels.append(SKBuildingBlockLabel(title: "Bridging", name: "O", order: 1))

    var component: [Int] = Array(repeating: -1, count: graph.atomicNumbers.count)
    for (identifier, members) in componentAtoms.enumerated()
    {
      for member in members
      {
        component[member] = identifier
      }
    }
    // First assign internal oxygens and record their symmetry classes. In symmetric crystals whose SBU cover does not
    // preserve every crystallographic symmetry (e.g. ANA, EDI, NAT, HEU, RHO 8-8), the same asymmetric oxygen can have
    // both internal and bridging copies; keeping those bridging copies with their SBU prevents union-find from merging
    // purely bridging oxygens into the SBU block. In P1 every oxygen has a unique class, so all bridging oxygens go to
    // the Bridging O block.
    var internalUnitOfOxygenClass: [Int: Int] = [:]
    for (link, oxygen) in net.oxygenOfLink.enumerated()
    {
      if let identifier: Int = assignment.unitOfLink[link]
      {
        component[oxygen] = identifier
        componentAtoms[identifier].append(oxygen)
        if internalUnitOfOxygenClass[graph.symmetryClass[oxygen]] == nil
        {
          internalUnitOfOxygenClass[graph.symmetryClass[oxygen]] = identifier
        }
      }
    }
    for (link, oxygen) in net.oxygenOfLink.enumerated() where assignment.unitOfLink[link] == nil
    {
      let identifier: Int = internalUnitOfOxygenClass[graph.symmetryClass[oxygen]] ?? bridge
      component[oxygen] = identifier
      componentAtoms[identifier].append(oxygen)
    }

    return finishZeoliteBlocks(graph, net: net, componentAtoms: &componentAtoms, labels: &labels, component: &component, coordinatedOrder: 2, guestOrder: 3)
  }

  /// The composite building units of a zeolite (cages, double rings, and larger structural subunits), or nil when the
  /// structure is not a zeolite net or no official IZA CBU is found.
  static func compositeBuildingUnits(_ graph: SKBondGraph) -> SKBuildingBlocks?
  {
    guard let net: ZeoliteNet = extractZeoliteNet(graph) else {return nil}
    guard let assignment: SKCompositeBuildingUnitAssigner.Assignment = SKCompositeBuildingUnitAssigner.assign(numberOfVertices: net.atomOfVertex.count, links: net.links) else {return nil}

    var componentAtoms: [[Int]] = []
    var labels: [SKBuildingBlockLabel?] = []
    var unitComponentID: [[Int]] = []
    var cbuUnitOfVertexClass: [Int: Int] = [:]
    unitComponentID.reserveCapacity(assignment.groups.count)
    for group in assignment.groups
    {
      let label: SKBuildingBlockLabel = SKBuildingBlockLabel(title: "CBU", name: group.symbol, order: 0, detail: group.unitDescription)
      var groupIDs: [Int] = []
      groupIDs.reserveCapacity(group.units.count)
      for unit in group.units
      {
        let identifier: Int = componentAtoms.count
        let atoms: [Int] = unit.map{net.atomOfVertex[$0]}
        groupIDs.append(identifier)
        componentAtoms.append(atoms)
        labels.append(label)
        for atom in atoms
        {
          if cbuUnitOfVertexClass[graph.symmetryClass[atom]] == nil
          {
            cbuUnitOfVertexClass[graph.symmetryClass[atom]] = identifier
          }
        }
      }
      unitComponentID.append(groupIDs)
    }

    // Keep copies of a symmetry-shared T-atom with its CBU (just as for symmetry-shared oxygens) so union-find never
    // pulls purely-linking asymmetric T-atoms into a CBU group. In P1 every atom has a unique class, so all linking
    // T-atoms go to the Linking T block.
    var purelyLinkingAtoms: [Int] = []
    for vertex in assignment.linkingVertices
    {
      let atom: Int = net.atomOfVertex[vertex]
      if let owner: Int = cbuUnitOfVertexClass[graph.symmetryClass[atom]]
      {
        componentAtoms[owner].append(atom)
      }
      else
      {
        purelyLinkingAtoms.append(atom)
      }
    }

    let hasLinkingT: Bool = !purelyLinkingAtoms.isEmpty
    if hasLinkingT
    {
      componentAtoms.append(purelyLinkingAtoms)
      labels.append(SKBuildingBlockLabel(title: "Linking", name: "T", order: 1))
    }

    let bridgeOrder: Int = hasLinkingT ? 2 : 1
    let bridge: Int = componentAtoms.count
    componentAtoms.append([])
    labels.append(SKBuildingBlockLabel(title: "Bridging", name: "O", order: bridgeOrder))

    var component: [Int] = Array(repeating: -1, count: graph.atomicNumbers.count)
    for (identifier, members) in componentAtoms.enumerated()
    {
      for member in members
      {
        component[member] = identifier
      }
    }

    // Assign internal CBU oxygens first and record their symmetry classes so bridging copies of a symmetry-shared
    // oxygen stay with their CBU instead of unioning Bridging O into a CBU group.
    var internalUnitOfOxygenClass: [Int: Int] = [:]
    for (link, oxygen) in net.oxygenOfLink.enumerated()
    {
      if let owner: (group: Int, unit: Int) = assignment.unitOfLink[link]
      {
        let identifier: Int = unitComponentID[owner.group][owner.unit]
        component[oxygen] = identifier
        componentAtoms[identifier].append(oxygen)
        if internalUnitOfOxygenClass[graph.symmetryClass[oxygen]] == nil
        {
          internalUnitOfOxygenClass[graph.symmetryClass[oxygen]] = identifier
        }
      }
    }
    for (link, oxygen) in net.oxygenOfLink.enumerated() where assignment.unitOfLink[link] == nil
    {
      let identifier: Int = internalUnitOfOxygenClass[graph.symmetryClass[oxygen]] ?? bridge
      component[oxygen] = identifier
      componentAtoms[identifier].append(oxygen)
    }

    return finishZeoliteBlocks(graph, net: net, componentAtoms: &componentAtoms, labels: &labels, component: &component, coordinatedOrder: bridgeOrder + 1, guestOrder: bridgeOrder + 2)
  }

  /// An official IZA Composite Building Unit detected in a zeolite structure, mapped back to asymmetric atom indices.
  public struct DetectedCBU
  {
    public let symbol: String
    public let faceSymbol: String
    public let unitDescription: String
    public let size: Int
    public let occurrenceCount: Int
    public let asymmetricAtomIndices: [Int]
    public let occurrenceAsymmetricAtomIndices: [[Int]]
  }

  /// Detects all official IZA Composite Building Units (cages, double rings, chains) present in a zeolite T-O net,
  /// mapping each unit's T-atoms and internal bridging oxygens back to `asymmetricAtoms` indices.
  public static func detectZeoliteCBUs(from asymmetricAtoms: [SKAsymmetricAtom], bonds: [SKBondNode], coordinates: Coordinates = .fractional) -> [DetectedCBU]
  {
    guard let built = buildGraph(from: asymmetricAtoms, bonds: bonds, coordinates: coordinates),
          let net: ZeoliteNet = extractZeoliteNet(built.graph) else
    {
      return []
    }
    let detected: [SKCompositeBuildingUnitAssigner.DetectedUnit] = SKCompositeBuildingUnitAssigner.detect(numberOfVertices: net.atomOfVertex.count, links: net.links)
    guard !detected.isEmpty else { return [] }

    let atoms: [SKAtomCopy] = built.atoms
    let indexOfAsymmetricAtom: [ObjectIdentifier: Int] = built.indexOfAsymmetricAtom

    // Precompute link lookup (vertex1, vertex2) -> oxygen copy indices so internal oxygens are included with each CBU.
    var oxygensByVertexPair: [UInt64: [Int]] = [:]
    for (linkIdx, link) in net.links.enumerated()
    {
      let lo: UInt64 = UInt64(min(link.vertex1, link.vertex2))
      let hi: UInt64 = UInt64(max(link.vertex1, link.vertex2))
      let key: UInt64 = (lo << 32) | hi
      oxygensByVertexPair[key, default: []].append(net.oxygenOfLink[linkIdx])
    }

    return detected.map { unit in
      var allAsymSet: Set<Int> = []
      var perOccurrence: [[Int]] = []
      perOccurrence.reserveCapacity(unit.occurrences.count)

      for occ in unit.occurrences
      {
        var occAsymSet: Set<Int> = []
        for v in occ
        {
          let copyIdx: Int = net.atomOfVertex[v]
          if let asymIdx: Int = indexOfAsymmetricAtom[ObjectIdentifier(atoms[copyIdx].asymmetricParentAtom)]
          {
            occAsymSet.insert(asymIdx)
          }
        }
        // Include bridging oxygens whose both T-atoms lie in this CBU occurrence.
        for i in 0..<occ.count
        {
          let v1: Int = occ[i]
          for j in (i + 1)..<occ.count
          {
            let v2: Int = occ[j]
            let key: UInt64 = (UInt64(min(v1, v2)) << 32) | UInt64(max(v1, v2))
            if let oxyCopies: [Int] = oxygensByVertexPair[key]
            {
              for oxyCopy in oxyCopies
              {
                if let asymIdx: Int = indexOfAsymmetricAtom[ObjectIdentifier(atoms[oxyCopy].asymmetricParentAtom)]
                {
                  occAsymSet.insert(asymIdx)
                }
              }
            }
          }
        }
        let sortedOcc: [Int] = occAsymSet.sorted()
        perOccurrence.append(sortedOcc)
        allAsymSet.formUnion(occAsymSet)
      }

      return DetectedCBU(symbol: unit.symbol,
                         faceSymbol: unit.faceSymbol,
                         unitDescription: unit.unitDescription,
                         size: unit.size,
                         occurrenceCount: unit.occurrences.count,
                         asymmetricAtomIndices: allAsymSet.sorted(),
                         occurrenceAsymmetricAtomIndices: perOccurrence)
    }
  }
}
