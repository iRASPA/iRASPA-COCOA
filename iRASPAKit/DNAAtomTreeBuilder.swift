/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.
 *************************************************************************************************************/

import Foundation
import SymmetryKit
import MathKit

/// Builds a hierarchical atom tree for DNA: chain → DNA helix → residue → atom.
public enum DNAAtomTreeBuilder
{
  private typealias ResidueKey = PolymerResidueKey

  private struct BucketKey: Hashable, Comparable
  {
    let residueKey: ResidueKey
    let unnumberedName: String

    static func < (lhs: BucketKey, rhs: BucketKey) -> Bool
    {
      if lhs.residueKey != rhs.residueKey { return lhs.residueKey < rhs.residueKey }
      return lhs.unnumberedName < rhs.unnumberedName
    }
  }

  private struct ResidueBucket
  {
    var residueName: String
    var atoms: [SKAsymmetricAtom]
  }

  private struct GroupVisualState
  {
    let isVisible: Bool
    let isRibbonVisible: Bool
    let colorOverride: NSColor?
  }

  public static func applyHierarchyIfNeeded(to controller: SKAtomTreeController) -> Bool
  {
    let atoms: [SKAsymmetricAtom] = controller.flattenedLeafNodes().map{$0.representedObject}
    guard !atoms.isEmpty else {return false}
    guard !DNABackbone.build(from: atoms).chains.isEmpty else {return false}
    guard !hasChainHelixHierarchy(controller.rootNodes) else {return false}

    let previousGroupState: [String: GroupVisualState] = collectGroupState(controller.rootNodes, prefix: "")
    let selectedAtomIDs: Set<ObjectIdentifier> = Set(controller.selectedTreeNodes.filter{!$0.isGroup}.map{ObjectIdentifier($0.representedObject)})
    let selectedGroupPaths: Set<String> = collectSelectedGroupPaths(controller.rootNodes, prefix: "", selectedNodes: controller.selectedTreeNodes)
    let primarySelectedAtomID: ObjectIdentifier? = controller.selectedTreeNode.flatMap{!$0.isGroup ? ObjectIdentifier($0.representedObject) : nil}
    let primarySelectedGroupPath: String? = controller.selectedTreeNode.flatMap{$0.isGroup ? pathOfNode($0, in: controller.rootNodes, prefix: "") : nil}

    controller.rootNodes = build(from: atoms)

    if !previousGroupState.isEmpty
    {
      applyGroupState(controller.rootNodes, prefix: "", stateByPath: previousGroupState)
    }

    var remappedSelection: Set<SKAtomTreeNode> = []
    var remappedPrimary: SKAtomTreeNode? = nil
    remapSelection(in: controller.rootNodes,
                   prefix: "",
                   selectedAtomIDs: selectedAtomIDs,
                   selectedGroupPaths: selectedGroupPaths,
                   primaryAtomID: primarySelectedAtomID,
                   primaryGroupPath: primarySelectedGroupPath,
                   remappedSelection: &remappedSelection,
                   remappedPrimary: &remappedPrimary)
    controller.selectedTreeNodes = remappedSelection
    controller.selectedTreeNode = remappedPrimary
    controller.updateFilteredNodes()
    controller.tag()
    return true
  }

  private static func collectGroupState(_ nodes: [SKAtomTreeNode], prefix: String) -> [String: GroupVisualState]
  {
    var result: [String: GroupVisualState] = [:]
    for node in nodes where node.isGroup
    {
      let path: String = prefix + "/" + node.displayName
      result[path] = GroupVisualState(isVisible: node.representedObject.isVisible,
                                      isRibbonVisible: node.representedObject.isRibbonVisible,
                                      colorOverride: node.representedObject.colorOverride)
      for (childPath, childState) in collectGroupState(node.childNodes, prefix: path)
      {
        result[childPath] = childState
      }
    }
    return result
  }

  private static func applyGroupState(_ nodes: [SKAtomTreeNode], prefix: String, stateByPath: [String: GroupVisualState])
  {
    for node in nodes where node.isGroup
    {
      let path: String = prefix + "/" + node.displayName
      if let state: GroupVisualState = stateByPath[path]
      {
        node.representedObject.isVisible = state.isVisible
        node.representedObject.isRibbonVisible = state.isRibbonVisible
        node.representedObject.colorOverride = state.colorOverride
      }
      applyGroupState(node.childNodes, prefix: path, stateByPath: stateByPath)
    }
  }

  private static func collectSelectedGroupPaths(_ nodes: [SKAtomTreeNode], prefix: String, selectedNodes: Set<SKAtomTreeNode>) -> Set<String>
  {
    var result: Set<String> = []
    for node in nodes where node.isGroup
    {
      let path: String = prefix + "/" + node.displayName
      if selectedNodes.contains(node)
      {
        result.insert(path)
      }
      result.formUnion(collectSelectedGroupPaths(node.childNodes, prefix: path, selectedNodes: selectedNodes))
    }
    return result
  }

  private static func pathOfNode(_ target: SKAtomTreeNode, in nodes: [SKAtomTreeNode], prefix: String) -> String?
  {
    for node in nodes where node.isGroup
    {
      let path: String = prefix + "/" + node.displayName
      if node === target { return path }
      if let found: String = pathOfNode(target, in: node.childNodes, prefix: path)
      {
        return found
      }
    }
    return nil
  }

  private static func remapSelection(in nodes: [SKAtomTreeNode],
                                     prefix: String,
                                     selectedAtomIDs: Set<ObjectIdentifier>,
                                     selectedGroupPaths: Set<String>,
                                     primaryAtomID: ObjectIdentifier?,
                                     primaryGroupPath: String?,
                                     remappedSelection: inout Set<SKAtomTreeNode>,
                                     remappedPrimary: inout SKAtomTreeNode?)
  {
    for node in nodes
    {
      if node.isGroup
      {
        let path: String = prefix + "/" + node.displayName
        if selectedGroupPaths.contains(path)
        {
          remappedSelection.insert(node)
        }
        if primaryGroupPath == path
        {
          remappedPrimary = node
        }
        remapSelection(in: node.childNodes,
                       prefix: path,
                       selectedAtomIDs: selectedAtomIDs,
                       selectedGroupPaths: selectedGroupPaths,
                       primaryAtomID: primaryAtomID,
                       primaryGroupPath: primaryGroupPath,
                       remappedSelection: &remappedSelection,
                       remappedPrimary: &remappedPrimary)
      }
      else
      {
        let atomID: ObjectIdentifier = ObjectIdentifier(node.representedObject)
        if selectedAtomIDs.contains(atomID)
        {
          remappedSelection.insert(node)
        }
        if primaryAtomID == atomID
        {
          remappedPrimary = node
        }
      }
    }
  }

  private static func hasChainHelixHierarchy(_ rootNodes: [SKAtomTreeNode]) -> Bool
  {
    for rootNode in rootNodes where rootNode.isGroup
    {
      if isChainNode(rootNode)
      {
        for helixNode in rootNode.childNodes where helixNode.isGroup
        {
          if helixNode.childNodes.contains(where: {$0.isGroup})
          {
            return true
          }
        }
      }
      else if isHelixNode(rootNode)
      {
        if rootNode.childNodes.contains(where: {$0.isGroup})
        {
          return true
        }
      }
    }
    return false
  }

  private static func isChainNode(_ node: SKAtomTreeNode) -> Bool
  {
    return node.groupKind == .chain
  }

  private static func isHelixNode(_ node: SKAtomTreeNode) -> Bool
  {
    return node.groupKind == .dnaHelix
  }

  public static func build(from atoms: [SKAsymmetricAtom]) -> [SKAtomTreeNode]
  {
    let backbone: DNABackbone = DNABackbone.build(from: atoms)

    var residuesByKey: [BucketKey: ResidueBucket] = [:]
    var orphanAtoms: [SKAsymmetricAtom] = []

    for atom in atoms
    {
      guard hasResidueIdentity(atom) else
      {
        orphanAtoms.append(atom)
        continue
      }
      let key: BucketKey = bucketKey(for: atom)
      var bucket: ResidueBucket = residuesByKey[key] ?? ResidueBucket(residueName: atom.residueName, atoms: [])
      bucket.atoms.append(atom)
      residuesByKey[key] = bucket
    }

    let useChainLevel: Bool = backbone.chains.count > 1
    var rootNodes: [SKAtomTreeNode] = []
    var assignedKeys: Set<BucketKey> = []
    var placedAtomIDs: Set<ObjectIdentifier> = []

    for chain in backbone.chains
    {
      guard !chain.residues.isEmpty else {continue}

      let chainNode: SKAtomTreeNode? = useChainLevel ? makeGroupNode(displayName: chainDisplayName(for: chain.chainIdentifier), groupKind: .chain) : nil
      if let chainNode: SKAtomTreeNode = chainNode
      {
        rootNodes.append(chainNode)
      }

      let helixNode: SKAtomTreeNode = makeGroupNode(displayName: helixDisplayName(for: chain, residuesByKey: residuesByKey), groupKind: .dnaHelix)
      for residue in chain.residues
      {
        let key: BucketKey = bucketKey(for: chain.chainIdentifier, residue: residue)
        guard let bucket: ResidueBucket = residuesByKey[key] else {continue}
        assignedKeys.insert(key)

        let residueNode: SKAtomTreeNode = makeGroupNode(displayName: residueDisplayName(for: key.residueKey, bucket: bucket), groupKind: .residue)
        for atom in bucket.atoms.sorted(by: atomSortOrder)
        {
          placedAtomIDs.insert(ObjectIdentifier(atom))
          SKAtomTreeNode(representedObject: atom).append(inParent: residueNode)
        }
        residueNode.append(inParent: helixNode)
      }

      if let chainNode: SKAtomTreeNode = chainNode
      {
        helixNode.append(inParent: chainNode)
      }
      else
      {
        rootNodes.append(helixNode)
      }
    }

    let unassignedNucleotideKeys: [BucketKey] = residuesByKey.keys.filter
    { key in
      guard !assignedKeys.contains(key), let bucket: ResidueBucket = residuesByKey[key] else { return false }
      return SKNucleotide.isNucleotideResidueName(bucket.residueName)
    }.sorted()
    if !unassignedNucleotideKeys.isEmpty
    {
      let otherNode: SKAtomTreeNode = makeGroupNode(displayName: "Other nucleotides", groupKind: .otherNucleotides)
      for key in unassignedNucleotideKeys
      {
        guard let bucket: ResidueBucket = residuesByKey[key] else { continue }
        assignedKeys.insert(key)
        let residueNode: SKAtomTreeNode = makeGroupNode(displayName: residueDisplayName(for: key.residueKey, bucket: bucket), groupKind: .residue)
        for atom in bucket.atoms.sorted(by: atomSortOrder)
        {
          placedAtomIDs.insert(ObjectIdentifier(atom))
          SKAtomTreeNode(representedObject: atom).append(inParent: residueNode)
        }
        residueNode.append(inParent: otherNode)
      }
      rootNodes.append(otherNode)
    }

    let unassignedNonNucleotideKeys: [BucketKey] = residuesByKey.keys.filter
    { key in
      return !assignedKeys.contains(key)
    }.sorted()
    if !unassignedNonNucleotideKeys.isEmpty
    {
      let hetatmNode: SKAtomTreeNode = makeGroupNode(displayName: "HETATM", groupKind: .hetatm)
      for key in unassignedNonNucleotideKeys
      {
        guard let bucket: ResidueBucket = residuesByKey[key] else { continue }
        let residueNode: SKAtomTreeNode = makeGroupNode(displayName: residueDisplayName(for: key.residueKey, bucket: bucket), groupKind: .residue)
        for atom in bucket.atoms.sorted(by: atomSortOrder)
        {
          placedAtomIDs.insert(ObjectIdentifier(atom))
          SKAtomTreeNode(representedObject: atom).append(inParent: residueNode)
        }
        residueNode.append(inParent: hetatmNode)
      }
      rootNodes.append(hetatmNode)
    }

    let leftoverAtoms: [SKAsymmetricAtom] = atoms.filter { !placedAtomIDs.contains(ObjectIdentifier($0)) }
    if !leftoverAtoms.isEmpty
    {
      let otherNode: SKAtomTreeNode = makeGroupNode(displayName: "Other", groupKind: .other)
      for atom in leftoverAtoms.sorted(by: atomSortOrder)
      {
        SKAtomTreeNode(representedObject: atom).append(inParent: otherNode)
      }
      rootNodes.append(otherNode)
    }

    _ = orphanAtoms
    return rootNodes
  }

  private static func hasResidueIdentity(_ atom: SKAsymmetricAtom) -> Bool
  {
    return !atom.residueName.trimmingCharacters(in: .whitespaces).isEmpty || atom.residueSequenceNumber != 0
  }

  private static func bucketKey(for atom: SKAsymmetricAtom) -> BucketKey
  {
    let key: ResidueKey = ResidueKey(chainIdentifier: atom.chainIdentifier,
                                     residueSequenceNumber: atom.residueSequenceNumber,
                                     codeForInsertionOfResidues: atom.codeForInsertionOfResidues)
    let disambiguator: String = atom.residueSequenceNumber == 0
      ? atom.residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
      : ""
    return BucketKey(residueKey: key, unnumberedName: disambiguator)
  }

  private static func bucketKey(for chainIdentifier: Character, residue: DNABackboneResidue) -> BucketKey
  {
    let key: ResidueKey = ResidueKey(chainIdentifier: chainIdentifier,
                                     residueSequenceNumber: residue.residueSequenceNumber,
                                     codeForInsertionOfResidues: residue.codeForInsertionOfResidues)
    let disambiguator: String = residue.residueSequenceNumber == 0
      ? residue.residueName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
      : ""
    return BucketKey(residueKey: key, unnumberedName: disambiguator)
  }

  private static func chainDisplayName(for chainIdentifier: Character) -> String
  {
    if chainIdentifier != Character(" ")
    {
      return "Chain \(chainIdentifier)"
    }
    return "Chain"
  }

  private static func helixDisplayName(for chain: DNABackboneChain, residuesByKey: [BucketKey: ResidueBucket]) -> String
  {
    guard let firstResidue: DNABackboneResidue = chain.residues.first,
          let lastResidue: DNABackboneResidue = chain.residues.last else
    {
      return "DNA helix"
    }
    let firstKey: BucketKey = bucketKey(for: chain.chainIdentifier, residue: firstResidue)
    let lastKey: BucketKey = bucketKey(for: chain.chainIdentifier, residue: lastResidue)
    let firstName: String = trimmedResidueName(residuesByKey[firstKey]?.residueName)
    let lastName: String = trimmedResidueName(residuesByKey[lastKey]?.residueName)
    if firstKey.residueKey == lastKey.residueKey
    {
      return "DNA helix (\(firstName) \(firstKey.residueKey.residueSequenceNumber))"
    }
    return "DNA helix (\(firstName) \(firstKey.residueKey.residueSequenceNumber)–\(lastName) \(lastKey.residueKey.residueSequenceNumber))"
  }

  private static func trimmedResidueName(_ residueName: String?) -> String
  {
    let trimmedName: String = residueName?.trimmingCharacters(in: .whitespaces) ?? ""
    return trimmedName.isEmpty ? "NUC" : trimmedName
  }

  private static func residueDisplayName(for key: ResidueKey, bucket: ResidueBucket) -> String
  {
    let namePart: String = trimmedResidueName(bucket.residueName)
    var label: String = "\(namePart) \(key.residueSequenceNumber)"
    if key.codeForInsertionOfResidues != Character(" ")
    {
      label += String(key.codeForInsertionOfResidues)
    }
    return label
  }

  private static func makeGroupNode(displayName: String, groupKind: SKAtomTreeGroupKind) -> SKAtomTreeNode
  {
    let containerAtom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: displayName,
                                                           elementId: 0,
                                                           uniqueForceFieldName: "C",
                                                           position: SIMD3<Double>(0.0, 0.0, 0.0),
                                                           charge: 0.0,
                                                           color: NSColor.black,
                                                           drawRadius: 0.0,
                                                           bondDistanceCriteria: 0.0,
                                                           occupancy: 1.0)
    containerAtom.symmetryType = .container
    return SKAtomTreeNode(name: displayName, representedObject: containerAtom, isGroup: true, groupKind: groupKind)
  }

  private static func atomSortOrder(_ lhs: SKAsymmetricAtom, _ rhs: SKAsymmetricAtom) -> Bool
  {
    let leftName: String = lhs.displayName.uppercased()
    let rightName: String = rhs.displayName.uppercased()
    if leftName != rightName
    {
      return leftName < rightName
    }
    return lhs.elementIdentifier < rhs.elementIdentifier
  }
}

// MARK: - Polymer Atom Tree Builder

/// Builds a hierarchical atom tree for synthetic polymers: [chain →] polymer chain → monomer (.residue) → atom.
public enum PolymerAtomTreeBuilder
{
  private struct GroupVisualState
  {
    let isVisible: Bool
    let isRibbonVisible: Bool
    let colorOverride: NSColor?
  }

  @discardableResult
  public static func applyHierarchyIfNeeded(to controller: SKAtomTreeController,
                                            cell: SKCell? = nil,
                                            isPeriodic: Bool = false,
                                            isFractional: Bool = false) -> Bool
  {
    let atoms: [SKAsymmetricAtom] = controller.flattenedLeafNodes().map { $0.representedObject }
    guard !atoms.isEmpty else { return false }
    guard !hasPolymerChainHierarchy(controller.rootNodes) else { return false }

    let backbone: PolymerBackbone = PolymerBackbone.build(from: atoms,
                                                          cell: cell,
                                                          isPeriodic: isPeriodic,
                                                          isFractional: isFractional)
    guard backbone.chains.contains(where: { !$0.monomers.isEmpty }) else { return false }

    let previousGroupState: [String: GroupVisualState] = collectGroupState(controller.rootNodes, prefix: "")
    let selectedAtomIDs: Set<ObjectIdentifier> = Set(controller.selectedTreeNodes.filter { !$0.isGroup }.map { ObjectIdentifier($0.representedObject) })
    let selectedGroupPaths: Set<String> = collectSelectedGroupPaths(controller.rootNodes, prefix: "", selectedNodes: controller.selectedTreeNodes)
    let primarySelectedAtomID: ObjectIdentifier? = controller.selectedTreeNode.flatMap { !$0.isGroup ? ObjectIdentifier($0.representedObject) : nil }
    let primarySelectedGroupPath: String? = controller.selectedTreeNode.flatMap { $0.isGroup ? pathOfNode($0, in: controller.rootNodes, prefix: "") : nil }

    controller.rootNodes = build(from: atoms, backbone: backbone)

    if !previousGroupState.isEmpty
    {
      applyGroupState(controller.rootNodes, prefix: "", stateByPath: previousGroupState)
    }

    var remappedSelection: Set<SKAtomTreeNode> = []
    var remappedPrimary: SKAtomTreeNode? = nil
    remapSelection(in: controller.rootNodes,
                   prefix: "",
                   selectedAtomIDs: selectedAtomIDs,
                   selectedGroupPaths: selectedGroupPaths,
                   primaryAtomID: primarySelectedAtomID,
                   primaryGroupPath: primarySelectedGroupPath,
                   remappedSelection: &remappedSelection,
                   remappedPrimary: &remappedPrimary)
    controller.selectedTreeNodes = remappedSelection
    controller.selectedTreeNode = remappedPrimary
    controller.updateFilteredNodes()
    controller.tag()
    return true
  }

  public static func hasPolymerChainHierarchy(_ rootNodes: [SKAtomTreeNode]) -> Bool
  {
    for rootNode in rootNodes where rootNode.isGroup
    {
      if rootNode.groupKind == .chain
      {
        if rootNode.childNodes.contains(where: { $0.groupKind == .polymerChain && $0.childNodes.contains(where: { $0.groupKind == .residue }) })
        {
          return true
        }
      }
      else if rootNode.groupKind == .polymerChain
      {
        if rootNode.childNodes.contains(where: { $0.groupKind == .residue })
        {
          return true
        }
      }
    }
    return false
  }

  public static func build(from atoms: [SKAsymmetricAtom], backbone: PolymerBackbone) -> [SKAtomTreeNode]
  {
    let useChainLevel: Bool = backbone.chains.count > 1
    var rootNodes: [SKAtomTreeNode] = []
    var placedAtomIDs: Set<ObjectIdentifier> = []

    for (idx, chain) in backbone.chains.enumerated()
    {
      guard !chain.monomers.isEmpty else { continue }

      let chainLabel: String
      if chain.chainIdentifier != Character(" ") && backbone.chains.allSatisfy({ $0.chainIdentifier != Character(" ") })
      {
        chainLabel = "Chain \(chain.chainIdentifier)"
      }
      else
      {
        let letter: Character = Character(UnicodeScalar(65 + (idx % 26))!)
        chainLabel = "Chain \(letter)"
      }

      let chainNode: SKAtomTreeNode? = useChainLevel ? makeGroupNode(displayName: chainLabel, groupKind: .chain) : nil
      if let chainNode: SKAtomTreeNode = chainNode
      {
        rootNodes.append(chainNode)
      }

      let polymerSegmentNode: SKAtomTreeNode = makeGroupNode(displayName: polymerSegmentDisplayName(for: chain),
                                                             groupKind: .polymerChain)
      for monomer in chain.monomers
      {
        let monomerTitle: String = "\(monomer.name) \(monomer.index)"
        let monomerNode: SKAtomTreeNode = makeGroupNode(displayName: monomerTitle, groupKind: .residue)
        for atom in monomer.atoms.sorted(by: atomSortOrder)
        {
          guard placedAtomIDs.insert(ObjectIdentifier(atom)).inserted else { continue }
          SKAtomTreeNode(representedObject: atom).append(inParent: monomerNode)
        }
        if !monomerNode.childNodes.isEmpty
        {
          monomerNode.append(inParent: polymerSegmentNode)
        }
      }

      if let chainNode: SKAtomTreeNode = chainNode
      {
        polymerSegmentNode.append(inParent: chainNode)
      }
      else
      {
        rootNodes.append(polymerSegmentNode)
      }
    }

    // Group remaining atoms (waters, ions, additives, solvent) under HETATM or Other.
    let leftoverAtoms: [SKAsymmetricAtom] = atoms.filter { !placedAtomIDs.contains(ObjectIdentifier($0)) }
    if !leftoverAtoms.isEmpty
    {
      var buckets: [PolymerResidueKey: (name: String, atoms: [SKAsymmetricAtom])] = [:]
      var keyOrder: [PolymerResidueKey] = []
      var ungrouped: [SKAsymmetricAtom] = []
      for atom in leftoverAtoms
      {
        let resName: String = atom.residueName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !resName.isEmpty || atom.residueSequenceNumber != 0
        {
          let key: PolymerResidueKey = PolymerResidueKey(atom: atom)
          if buckets[key] == nil
          {
            keyOrder.append(key)
            buckets[key] = (resName.isEmpty ? "HET" : resName, [])
          }
          buckets[key]?.atoms.append(atom)
        }
        else
        {
          ungrouped.append(atom)
        }
      }

      if !keyOrder.isEmpty
      {
        let hetatmNode: SKAtomTreeNode = makeGroupNode(displayName: "HETATM", groupKind: .hetatm)
        for key in keyOrder.sorted()
        {
          guard let bucket = buckets[key] else { continue }
          let title: String = "\(bucket.name) \(key.residueSequenceNumber)"
          let resNode: SKAtomTreeNode = makeGroupNode(displayName: title, groupKind: .residue)
          for atom in bucket.atoms.sorted(by: atomSortOrder)
          {
            SKAtomTreeNode(representedObject: atom).append(inParent: resNode)
          }
          resNode.append(inParent: hetatmNode)
        }
        rootNodes.append(hetatmNode)
      }

      if !ungrouped.isEmpty
      {
        let otherNode: SKAtomTreeNode = makeGroupNode(displayName: "Other", groupKind: .other)
        for atom in ungrouped.sorted(by: atomSortOrder)
        {
          SKAtomTreeNode(representedObject: atom).append(inParent: otherNode)
        }
        rootNodes.append(otherNode)
      }
    }

    return rootNodes
  }

  private static func polymerSegmentDisplayName(for chain: PolymerBackboneChain) -> String
  {
    guard let first: PolymerMonomer = chain.monomers.first,
          let last: PolymerMonomer = chain.monomers.last else
    {
      return "Polymer chain"
    }
    if first.index == last.index
    {
      return "Polymer chain (\(first.name) \(first.index))"
    }
    return "Polymer chain (\(first.name) \(first.index)–\(last.name) \(last.index))"
  }

  private static func makeGroupNode(displayName: String, groupKind: SKAtomTreeGroupKind) -> SKAtomTreeNode
  {
    let containerAtom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: displayName,
                                                           elementId: 0,
                                                           uniqueForceFieldName: "C",
                                                           position: SIMD3<Double>(0.0, 0.0, 0.0),
                                                           charge: 0.0,
                                                           color: NSColor.black,
                                                           drawRadius: 0.0,
                                                           bondDistanceCriteria: 0.0,
                                                           occupancy: 1.0)
    containerAtom.symmetryType = .container
    return SKAtomTreeNode(name: displayName, representedObject: containerAtom, isGroup: true, groupKind: groupKind)
  }

  private static func atomSortOrder(_ lhs: SKAsymmetricAtom, _ rhs: SKAsymmetricAtom) -> Bool
  {
    if lhs.elementIdentifier != rhs.elementIdentifier
    {
      // Heavy atoms first, hydrogens last
      if lhs.elementIdentifier == 1 { return false }
      if rhs.elementIdentifier == 1 { return true }
    }
    if lhs.tag != rhs.tag { return lhs.tag < rhs.tag }
    return lhs.displayName < rhs.displayName
  }

  private static func collectGroupState(_ nodes: [SKAtomTreeNode], prefix: String) -> [String: GroupVisualState]
  {
    var result: [String: GroupVisualState] = [:]
    for node in nodes where node.isGroup
    {
      let path: String = prefix + "/" + node.displayName
      result[path] = GroupVisualState(isVisible: node.representedObject.isVisible,
                                      isRibbonVisible: node.representedObject.isRibbonVisible,
                                      colorOverride: node.representedObject.colorOverride)
      for (childPath, childState) in collectGroupState(node.childNodes, prefix: path)
      {
        result[childPath] = childState
      }
    }
    return result
  }

  private static func applyGroupState(_ nodes: [SKAtomTreeNode], prefix: String, stateByPath: [String: GroupVisualState])
  {
    for node in nodes where node.isGroup
    {
      let path: String = prefix + "/" + node.displayName
      if let state: GroupVisualState = stateByPath[path]
      {
        node.representedObject.isVisible = state.isVisible
        node.representedObject.isRibbonVisible = state.isRibbonVisible
        node.representedObject.colorOverride = state.colorOverride
      }
      applyGroupState(node.childNodes, prefix: path, stateByPath: stateByPath)
    }
  }

  private static func collectSelectedGroupPaths(_ nodes: [SKAtomTreeNode], prefix: String, selectedNodes: Set<SKAtomTreeNode>) -> Set<String>
  {
    var result: Set<String> = []
    for node in nodes where node.isGroup
    {
      let path: String = prefix + "/" + node.displayName
      if selectedNodes.contains(node) { result.insert(path) }
      result.formUnion(collectSelectedGroupPaths(node.childNodes, prefix: path, selectedNodes: selectedNodes))
    }
    return result
  }

  private static func pathOfNode(_ target: SKAtomTreeNode, in nodes: [SKAtomTreeNode], prefix: String) -> String?
  {
    for node in nodes where node.isGroup
    {
      let path: String = prefix + "/" + node.displayName
      if node === target { return path }
      if let found: String = pathOfNode(target, in: node.childNodes, prefix: path) { return found }
    }
    return nil
  }

  private static func remapSelection(in nodes: [SKAtomTreeNode],
                                     prefix: String,
                                     selectedAtomIDs: Set<ObjectIdentifier>,
                                     selectedGroupPaths: Set<String>,
                                     primaryAtomID: ObjectIdentifier?,
                                     primaryGroupPath: String?,
                                     remappedSelection: inout Set<SKAtomTreeNode>,
                                     remappedPrimary: inout SKAtomTreeNode?)
  {
    for node in nodes
    {
      if node.isGroup
      {
        let path: String = prefix + "/" + node.displayName
        if selectedGroupPaths.contains(path) { remappedSelection.insert(node) }
        if primaryGroupPath == path { remappedPrimary = node }
        remapSelection(in: node.childNodes,
                       prefix: path,
                       selectedAtomIDs: selectedAtomIDs,
                       selectedGroupPaths: selectedGroupPaths,
                       primaryAtomID: primaryAtomID,
                       primaryGroupPath: primaryGroupPath,
                       remappedSelection: &remappedSelection,
                       remappedPrimary: &remappedPrimary)
      }
      else
      {
        let atomID: ObjectIdentifier = ObjectIdentifier(node.representedObject)
        if selectedAtomIDs.contains(atomID) { remappedSelection.insert(node) }
        if primaryAtomID == atomID { remappedPrimary = node }
      }
    }
  }
}
