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

extension SKStructure
{
  /// Chemical class shown as Cell → Structural Properties → Material Type.
  /// Distinct from `Kind` (crystal / molecule / protein).
  public enum MaterialType: Int, CaseIterable
  {
    case unspecified = 0
    case silica = 1
    case aluminosilicate = 2
    case aluminophosphate = 3
    case metallophosphate = 4
    case silicoaluminophosphate = 5
    case zeolite = 6
    case mof = 7
    case cof = 8
    case zif = 9
    case molecule = 10
    case protein = 11
    case dnaRna = 12
    case molecularCrystal = 13
    case carbon = 14
    case oxide = 15
    case hof = 16
    case paf = 17
    case pim = 18
    case polymer = 19
    case ionicLiquid = 20
    case clay = 21
    case perovskite = 22
    case alloy = 23
    case glass = 24
    
    public var displayName: String
    {
      switch self
      {
      case .unspecified: return "Unspecified"
      case .molecule: return "Molecule"
      case .protein: return "Protein"
      case .dnaRna: return "DNA/RNA"
      case .molecularCrystal: return "Molecular crystal"
      case .silica: return "Silica"
      case .aluminosilicate: return "Aluminosilicate"
      case .aluminophosphate: return "Aluminophosphate"
      case .metallophosphate: return "Metallophosphate"
      case .silicoaluminophosphate: return "Silicoaluminophosphate"
      case .zeolite: return "Zeolite"
      case .mof: return "MOF"
      case .zif: return "ZIF"
      case .cof: return "COF"
      case .carbon: return "Carbon"
      case .oxide: return "Oxide"
      case .hof: return "HOF"
      case .paf: return "PAF"
      case .pim: return "PIM"
      case .polymer: return "Polymer"
      case .ionicLiquid: return "Ionic liquid"
      case .clay: return "Clay"
      case .perovskite: return "Perovskite"
      case .alloy: return "Alloy"
      case .glass: return "Glass"
      }
    }
    
    /// Combo-box order: kind-based types, porous oxides, frameworks, then manual refinements.
    public static var allDisplayNames: [String]
    {
      return [
        unspecified, molecule, protein, dnaRna, molecularCrystal,
        silica, aluminosilicate, aluminophosphate, metallophosphate, silicoaluminophosphate, zeolite,
        mof, zif, cof,
        carbon, oxide,
        hof, paf, pim, polymer, ionicLiquid, clay, perovskite, alloy, glass
      ].map(\.displayName)
    }
    
    /// Resolves a combo-box / project string, including the historical typo
    /// `Silicialuminophosphate`.
    public static func fromDisplayName(_ name: String) -> MaterialType?
    {
      let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
      if trimmed.caseInsensitiveCompare("Silicialuminophosphate") == .orderedSame
      {
        return .silicoaluminophosphate
      }
      return allCases.first { $0.displayName.caseInsensitiveCompare(trimmed) == .orderedSame }
    }
    
    /// Zeolite-family types share the Calero/Auerbach aluminosilicate force field.
    public var usesAluminosilicateForceField: Bool
    {
      switch self
      {
      case .zeolite, .silica, .aluminosilicate, .aluminophosphate, .metallophosphate, .silicoaluminophosphate:
        return true
      default:
        return false
      }
    }
    
    /// MOFs, counting ZIFs as the MOFs they are, and the zeolite family. A project that is created from
    /// one of these opens with the Camera lights style.
    public var isMOFOrZeolite: Bool
    {
      switch self
      {
      case .mof, .zif:
        return true
      default:
        return usesAluminosilicateForceField
      }
    }
    
    /// Classification from Kind plus atom atomic numbers, with optional CIF / file-name hints.
    /// Used at parse time before symmetry expansion and bond calculation; `Scene` refines periodic
    /// structures using `infer(from:cell:bonds:coordinates:kind:names:)` once bonds are available.
    public static func infer(elementIdentifiers: [Int], kind: Kind, names: [String] = []) -> MaterialType
    {
      switch kind
      {
      case .protein, .proteinCrystal:
        return .protein
      case .dna, .dnaCrystal:
        return .dnaRna
      case .molecule:
        if isPolymerName(names) { return .polymer }
        return .molecule
      case .molecularCrystal, .molecularCrystalSolvent:
        return .molecularCrystal
      default:
        break
      }
      
      if isNonZeoliteSilicaName(names) && isAllSilicaComposition(elementIdentifiers)
      {
        return .silica
      }
      
      let present = Set(elementIdentifiers.filter { $0 > 0 && !ignoredAtomicNumbers.contains($0) })
      if present.contains(6), let hinted = inferFromNames(names)
      {
        // When carbon is present alongside Si/B/O (e.g. borosilicate COFs like COF-103/105/202,
        // or explicitly named HOF/PAF/PIM/polymer/perovskite structures), trust explicit organic
        // framework or perovskite name hints over the pure-composition Si+O zeolite heuristic.
        switch hinted
        {
        case .cof, .hof, .paf, .pim, .polymer, .perovskite:
          return hinted
        default:
          break
        }
      }
      
      let composition = inferComposition(elementIdentifiers)
      if composition != .unspecified
      {
        return composition
      }
      return inferFromNames(names) ?? .unspecified
    }

    /// Topology-aware classification using the expanded unit cell and periodic bond graph.
    ///
    /// Distinguishes perovskites (2D/3D corner/edge/face-sharing BX6 octahedra with A-sites and no
    /// covalent X–C bridges), true tetrahedral T–O–T zeolites vs. Si/B-containing COFs or Al-MOFs,
    /// true ZIFs vs. N-containing MOFs, 1D crystalline polymers vs. 2D/3D COFs vs. 0D molecular
    /// crystals (including N/B-containing organic molecules), layered silicate clays, carbon solids,
    /// alloys, and oxides.
    public static func infer(
      from asymmetricAtoms: [SKAsymmetricAtom],
      cell: SKCell,
      bonds: [SKBondNode],
      coordinates: SKBuildingBlockAssigner.Coordinates,
      kind: Kind = .crystal,
      names: [String] = []) -> MaterialType
    {
      switch kind
      {
      case .protein, .proteinCrystal:
        return .protein
      case .dna, .dnaCrystal:
        return .dnaRna
      default:
        break
      }

      let atoms: [SKAtomCopy] = asymmetricAtoms.flatMap{$0.copies}.filter{$0.type == .copy}
      let atomicNumbers: [Int] = atoms.isEmpty
        ? asymmetricAtoms.map(\.elementIdentifier)
        : atoms.map{$0.asymmetricParentAtom.elementIdentifier}
      guard !atomicNumbers.isEmpty else
      {
        return inferFromNames(names) ?? .unspecified
      }

      // Non-periodic structures (e.g. a single long polymer chain or ionic liquid ion-pair in XYZ/PDB).
      if kind == .molecule || { if case .nonPeriodic = coordinates { return true }; return false }()
      {
        if isPolymerName(names)
        {
          return .polymer
        }
        if !bonds.isEmpty && !atoms.isEmpty
        {
          let topology: PeriodicTopology = analyzePeriodicTopology(atoms: atoms, cell: cell, bonds: bonds, coordinates: .nonPeriodic)
          if isIonicLiquid(atoms: atoms, topology: topology)
          {
            return .ionicLiquid
          }
          if hasLongOrganicPolymerChain(atoms: atoms, atomicNumbers: atomicNumbers, topology: topology)
          {
            return .polymer
          }
        }
        return .molecule
      }

      if isNonZeoliteSilicaName(names) && isAllSilicaComposition(atomicNumbers)
      {
        return .silica
      }

      let present: Set<Int> = Set(atomicNumbers.filter { $0 > 0 && !ignoredAtomicNumbers.contains($0) })
      guard !present.isEmpty else
      {
        return inferFromNames(names) ?? .unspecified
      }

      let hasC: Bool = present.contains(6)
      let hasO: Bool = present.contains(8)
      let metals: Set<Int> = frameworkMetals(present)
      let nameHint: MaterialType? = inferFromNames(names)

      // 1. Perovskite (ABX3, double perovskites A2BB'X6, layered Ruddlesden–Popper, hybrid halide MAPbI3):
      //    Requires 2D/3D BX6 octahedral network, no covalent X–C bonds (excludes carboxylate MOFs such as
      //    MIL-53), and at least one A-site atom outside the octahedra (excludes binary oxides like ReO3/WO3
      //    unless explicitly named Perovskite).
      if !metals.isEmpty,
         let mappedPerov: SKCoordinationPolyhedraAssigner.MappedPolyhedra = SKCoordinationPolyhedraAssigner.computePerovskiteOctahedra(
           from: asymmetricAtoms, cell: cell, bonds: bonds, coordinates: coordinates),
         isTruePerovskite(asymmetricAtoms: asymmetricAtoms, bonds: bonds, mapped: mappedPerov, nameHint: nameHint)
      {
        return .perovskite
      }

      // Build periodic bond adjacency + connected-component dimensionalities (0D/1D/2D/3D).
      let topology: PeriodicTopology = analyzePeriodicTopology(atoms: atoms, cell: cell, bonds: bonds, coordinates: coordinates)

      // 2. Zeolite family vs. dense silica polymorphs (quartz, cristobalite, tridymite, coesite):
      //    Verified tetrahedral T–O–T network; pure-Si nets with framework density > 21.5 T/1000 A^3
      //    classify as dense `.silica` rather than porous `.zeolite`.
      if hasO,
         let zeoliteNet: SKNaturalTilingAssigner.ExtractedNet = SKNaturalTilingAssigner.extractNet(
           from: asymmetricAtoms, cell: cell, bonds: bonds, coordinates: coordinates)
      {
        return classifyZeoliteSubtype(asymmetricAtoms: asymmetricAtoms, extractedNet: zeoliteNet, cell: cell)
      }

      // Pure SiO2 that failed tetrahedral zeolite extraction (e.g. octahedral stishovite or amorphous silica)
      // classifies as `.silica` only when its Si framework density also exceeds the porous zeolite limit (> 21.5 T/1000 A^3),
      // so low-density porous zeolites with slightly stretched Si–O bonds (e.g. PAU) stay `.zeolite`.
      if present == [14, 8] && !bonds.isEmpty && cell.volume > 1.0
      {
        let siCount: Int = atoms.filter { $0.asymmetricParentAtom.elementIdentifier == 14 }.count
        if 1000.0 * Double(siCount) / cell.volume > 21.5
        {
          return .silica
        }
      }

      // 3. Layered silicate clay (2D sheets combining tetrahedral SiO4 with octahedral Al/Mg/Fe and no organic linkers).
      if hasO && present.contains(14) && (!hasC || topology.maxOrganicDimensionality == 0) &&
         isLayeredSilicateClay(atoms: atoms, topology: topology)
      {
        return .clay
      }

      // 4. Carbon-containing crystals with framework metals: ZIF vs MOF vs 0D ionic liquid / organometallic molecular crystal.
      if hasC && !metals.isEmpty
      {
        let hasInfiniteMetalOrganic: Bool = topology.components.contains { $0.dimensionality >= 1 && $0.hasMetal && $0.hasCarbon }
        if !bonds.isEmpty && !hasInfiniteMetalOrganic && topology.maxDimensionality == 0
        {
          if isIonicLiquid(atoms: atoms, topology: topology)
          {
            return .ionicLiquid
          }
          if nameHint == .mof || nameHint == .zif
          {
            return nameHint!
          }
          return .molecularCrystal
        }

        if let zifNet: SKNaturalTilingAssigner.ExtractedNet = SKNaturalTilingAssigner.extractZIFNet(
             from: asymmetricAtoms, cell: cell, bonds: bonds, coordinates: coordinates),
           isPureAzolateZIF(atoms: atoms, topology: topology, extractedNet: zifNet)
        {
          return .zif
        }
        return .mof
      }

      // 5. Metal-free carbon-containing crystals: carbon solids, 0D ionic liquids/amorphous polymers/molecular crystals/HOFs,
      //    1D crystalline polymers, 2D/3D COFs.
      if hasC && metals.isEmpty
      {
        if isCarbonMaterial(atomicNumbers)
        {
          return .carbon
        }
        if !bonds.isEmpty
        {
          switch topology.maxOrganicDimensionality
          {
          case 0:
            if nameHint == .hof || nameHint == .ionicLiquid || nameHint == .pim || nameHint == .polymer
            {
              return nameHint!
            }
            if isIonicLiquid(atoms: atoms, topology: topology)
            {
              return .ionicLiquid
            }
            if hasLongOrganicPolymerChain(atoms: atoms, atomicNumbers: atomicNumbers, topology: topology)
            {
              return .polymer
            }
            return .molecularCrystal
          case 1:
            if nameHint == .cof || nameHint == .pim
            {
              return nameHint!
            }
            return .polymer
          default:
            if nameHint == .paf || nameHint == .pim || nameHint == .polymer
            {
              return nameHint!
            }
            return .cof
          }
        }
        return infer(elementIdentifiers: atomicNumbers, kind: .crystal, names: names)
      }

      // 6. Carbon-free inorganic crystals: alloys, oxides, and non-metal molecular solids (ice, S8, I2, ...).
      if !metals.isEmpty && metals.count == present.count
      {
        if present.count >= 2
        {
          return .alloy
        }
        return nameHint ?? .unspecified
      }

      if hasO && !metals.isEmpty
      {
        if nameHint == .clay || nameHint == .glass
        {
          return nameHint!
        }
        return .oxide
      }

      if !bonds.isEmpty && metals.isEmpty && topology.maxDimensionality == 0
      {
        return .molecularCrystal
      }

      return infer(elementIdentifiers: atomicNumbers, kind: .crystal, names: names)
    }
  }
}

extension SKStructure
{
  /// Sets `materialType` from `kind`, `atoms`, and `displayName`.
  /// Call after a parser has finished filling a frame.
  /// `extraNames` is for CIF `_chemical_name_*` (and similar) hints.
  /// `kind` overrides `self.kind` for classification only (XYZ/PDB lattices use
  /// `.molecularCrystal` as object type but still infer composition as a crystal).
  public func applyInferredMaterialType(extraNames: [String] = [], kind: Kind? = nil)
  {
    self.materialTypeNameHints = extraNames
    var names: [String] = extraNames
    if let displayName, !displayName.isEmpty
    {
      names.append(displayName)
    }
    materialType = MaterialType.infer(
      elementIdentifiers: atoms.map(\.elementIdentifier),
      kind: kind ?? self.kind,
      names: names
    )
  }
}

extension SKStructure.MaterialType
{
  /// H, noble gases.
  private static let ignoredAtomicNumbers: Set<Int> = [1, 2, 10, 18, 36, 54, 86]
  /// Alkali and alkaline-earth extra-framework cations (Be is a T-atom, not listed).
  private static let extraFrameworkAtomicNumbers: Set<Int> = [3, 11, 12, 19, 20, 37, 38, 55, 56]
  private static let halogenAtomicNumbers: Set<Int> = [9, 17, 35, 53, 85]
  /// Typical ZIF nodes: Ni, Co, Zn, Cd.
  private static let zifMetalAtomicNumbers: Set<Int> = [27, 28, 30, 48]
  /// Not counted as MOF/ZIF framework metals.
  private static let nonmetalAtomicNumbers: Set<Int> = [
    1, 2, 5, 6, 7, 8, 9, 10, 14, 15, 16, 17, 18, 33, 34, 35, 36, 52, 53, 54, 85, 86
  ]
  
  private static func inferComposition(_ elementIdentifiers: [Int]) -> SKStructure.MaterialType
  {
    let present = Set(elementIdentifiers.filter { $0 > 0 && !ignoredAtomicNumbers.contains($0) })
    guard !present.isEmpty else { return .unspecified }
    
    let hasC = present.contains(6)
    let hasN = present.contains(7)
    let hasO = present.contains(8)
    let hasB = present.contains(5)
    let hasAl = present.contains(13)
    let hasSi = present.contains(14)
    let hasP = present.contains(15)
    let hasGe = present.contains(32)
    let hasGa = present.contains(31)
    let hasAs = present.contains(33)
    let hasBe = present.contains(4)
    
    let isZeoliteFamily = hasO && (
      hasSi ||
      (hasAl && hasP) ||
      (hasAl && hasSi) ||
      hasGe || hasGa || hasAs || hasBe ||
      (hasB && !hasC)
    )
    
    if isZeoliteFamily
    {
      if hasSi && hasAl && hasP
      {
        return .silicoaluminophosphate
      }
      if hasAl && hasP && !hasSi
      {
        if hasNonAlFrameworkMetal(present)
        {
          return .metallophosphate
        }
        return .aluminophosphate
      }
      if hasSi && hasAl && !hasP
      {
        return .aluminosilicate
      }
      if hasSi && hasO && !hasAl && !hasP
      {
        return .zeolite
      }
      if hasP && hasO && hasNonAlFrameworkMetal(present)
      {
        return .metallophosphate
      }
      return .zeolite
    }
    
    if hasC
    {
      let metals = frameworkMetals(present)
      if metals.isEmpty
      {
        if hasB || hasN
        {
          return .cof
        }
        if isCarbonMaterial(elementIdentifiers)
        {
          return .carbon
        }
        return .molecularCrystal
      }
      if !metals.isDisjoint(with: zifMetalAtomicNumbers) && hasN && !hasSi && !hasAl && !hasP
      {
        return .zif
      }
      return .mof
    }
    
    let metals = frameworkMetals(present)
    if !metals.isEmpty && metals.count == present.count && present.count >= 2
    {
      return .alloy
    }
    
    if hasO && !metals.isEmpty
    {
      return .oxide
    }
    
    // Ice and other non-metal molecular solids (H₂O, …).
    if hasO
    {
      return .molecularCrystal
    }
    
    return .unspecified
  }
  
  // MARK: Topology-aware helpers
  // =====================================================================

  private struct PeriodicComponent
  {
    let atoms: [Int]
    let dimensionality: Int
    let hasMetal: Bool
    let hasCarbon: Bool
  }

  private struct PeriodicTopology
  {
    let neighbors: [[(index: Int, shift: SIMD3<Int32>)]]
    let components: [PeriodicComponent]
    let maxDimensionality: Int
    let maxOrganicDimensionality: Int
  }

  private static func rankOfLatticeVectors(_ vectors: [SIMD3<Int32>]) -> Int
  {
    var basis: [SIMD3<Double>] = []
    basis.reserveCapacity(3)
    for raw in vectors
    {
      if raw.x == 0 && raw.y == 0 && raw.z == 0 { continue }
      var v: SIMD3<Double> = SIMD3<Double>(Double(raw.x), Double(raw.y), Double(raw.z))
      for b in basis
      {
        v -= simd_dot(v, b) * b
      }
      let len: Double = simd_length(v)
      if len > 1.0e-6
      {
        basis.append(v / len)
        if basis.count == 3 { return 3 }
      }
    }
    return basis.count
  }

  private static func analyzePeriodicTopology(
    atoms: [SKAtomCopy],
    cell: SKCell,
    bonds: [SKBondNode],
    coordinates: SKBuildingBlockAssigner.Coordinates) -> PeriodicTopology
  {
    let count: Int = atoms.count
    var indexOfAtom: [ObjectIdentifier: Int] = [:]
    indexOfAtom.reserveCapacity(count)
    for (idx, atom) in atoms.enumerated()
    {
      indexOfAtom[ObjectIdentifier(atom)] = idx
    }

    let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
    let bondCriteria: [Double] = atoms.map { atom in
      let stored: Double = atom.asymmetricParentAtom.bondDistanceCriteria
      if stored > 0.1 { return stored }
      let z: Int = atom.asymmetricParentAtom.elementIdentifier
      return (z >= 0 && z < elements.count) ? elements[z].covalentRadius : 1.0
    }
    let fracPositions: [SIMD3<Double>] = atoms.map { atom in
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

    struct NeighborEdge: Hashable
    {
      let index: Int
      let shift: SIMD3<Int32>
    }

    var neighbors: [[(index: Int, shift: SIMD3<Int32>)]] = Array(repeating: [], count: count)
    var seenEdges: [Set<NeighborEdge>] = Array(repeating: [], count: count)

    func appendEdge(_ i1: Int, _ i2: Int, _ shift: SIMD3<Int32>)
    {
      if seenEdges[i1].insert(NeighborEdge(index: i2, shift: shift)).inserted
      {
        neighbors[i1].append((i2, shift))
      }
      let rev: SIMD3<Int32> = SIMD3<Int32>(0, 0, 0) &- shift
      if seenEdges[i2].insert(NeighborEdge(index: i1, shift: rev)).inserted
      {
        neighbors[i2].append((i1, rev))
      }
    }

    for bond in bonds
    {
      guard let i1: Int = indexOfAtom[ObjectIdentifier(bond.atom1)],
            let i2: Int = indexOfAtom[ObjectIdentifier(bond.atom2)], i1 != i2 else { continue }
      if case .nonPeriodic = coordinates
      {
        appendEdge(i1, i2, SIMD3<Int32>(0, 0, 0))
        continue
      }
      let sep: SIMD3<Double> = fracPositions[i2] - fracPositions[i1]
      let baseShift: SIMD3<Int32> = SIMD3<Int32>(Int32(-sep.x.rounded()), Int32(-sep.y.rounded()), Int32(-sep.z.rounded()))
      appendEdge(i1, i2, baseShift)

      // In short primitive cells (e.g. a 2-carbon polyethylene repeat unit with c = 2.54 A),
      // two opposite periodic images of the same atom pair can both be bonded at fractional |sep| ~ 0.5.
      let wrapped: SIMD3<Double> = sep + SIMD3<Double>(Double(baseShift.x), Double(baseShift.y), Double(baseShift.z))
      if max(abs(wrapped.x), max(abs(wrapped.y), abs(wrapped.z))) > 0.30
      {
        let maxDist: Double = bondCriteria[i1] + bondCriteria[i2] + 0.45
        for dx: Int32 in -1...1
        {
          for dy: Int32 in -1...1
          {
            for dz: Int32 in -1...1
            {
              if dx == 0 && dy == 0 && dz == 0 { continue }
              let s: SIMD3<Int32> = baseShift &+ SIMD3<Int32>(dx, dy, dz)
              let df: SIMD3<Double> = sep + SIMD3<Double>(Double(s.x), Double(s.y), Double(s.z))
              let dist: Double = simd_length(cell.convertToCartesian(df))
              if dist > 0.4 && dist <= maxDist
              {
                appendEdge(i1, i2, s)
              }
            }
          }
        }
      }
    }

    var visited: [Bool] = Array(repeating: false, count: count)
    var cellOffset: [SIMD3<Int32>] = Array(repeating: SIMD3<Int32>(0, 0, 0), count: count)
    var components: [PeriodicComponent] = []
    var maxDim: Int = 0
    var maxOrgDim: Int = 0

    for seed in 0..<count where !visited[seed]
    {
      visited[seed] = true
      cellOffset[seed] = SIMD3<Int32>(0, 0, 0)
      var queue: [Int] = [seed]
      var head: Int = 0
      var cycleShifts: [SIMD3<Int32>] = []
      var hasMetal: Bool = false
      var hasCarbon: Bool = false

      while head < queue.count
      {
        let u: Int = queue[head]
        head += 1
        let z: Int = atoms[u].asymmetricParentAtom.elementIdentifier
        if z == 6 { hasCarbon = true }
        if !nonmetalAtomicNumbers.contains(z) { hasMetal = true }
        let uCell: SIMD3<Int32> = cellOffset[u]

        for (v, shift) in neighbors[u]
        {
          if !visited[v]
          {
            visited[v] = true
            cellOffset[v] = uCell &+ shift
            queue.append(v)
          }
          else
          {
            let delta: SIMD3<Int32> = (uCell &+ shift) &- cellOffset[v]
            if delta.x != 0 || delta.y != 0 || delta.z != 0
            {
              cycleShifts.append(delta)
            }
          }
        }
      }

      let dim: Int = rankOfLatticeVectors(cycleShifts)
      maxDim = max(maxDim, dim)
      if hasCarbon { maxOrgDim = max(maxOrgDim, dim) }
      components.append(PeriodicComponent(atoms: queue, dimensionality: dim, hasMetal: hasMetal, hasCarbon: hasCarbon))
    }

    return PeriodicTopology(neighbors: neighbors, components: components, maxDimensionality: maxDim, maxOrganicDimensionality: maxOrgDim)
  }

  /// Verifies that detected BX6 octahedra belong to a true perovskite (2D/3D inorganic octahedral network,
  /// no covalent X–C carboxylate/organic bonds on the octahedron anions, and A-site species present unless
  /// explicitly named Perovskite).
  private static func isTruePerovskite(
    asymmetricAtoms: [SKAsymmetricAtom],
    bonds: [SKBondNode],
    mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra,
    nameHint: SKStructure.MaterialType?) -> Bool
  {
    var octaAsymIndices: Set<Int> = []
    for pType in mapped.polyhedronTypes
    {
      octaAsymIndices.formUnion(pType.asymmetricAtomIndices)
    }
    guard !octaAsymIndices.isEmpty else { return false }

    // Require at least one A-site atom outside the BX6 octahedra (excludes binary oxides such as ReO3/WO3),
    // unless the structure name explicitly specifies Perovskite.
    let hasASite: Bool = octaAsymIndices.count < asymmetricAtoms.count
    if !hasASite && nameHint != .perovskite
    {
      return false
    }

    var asymIndexOfAtom: [ObjectIdentifier: Int] = [:]
    asymIndexOfAtom.reserveCapacity(asymmetricAtoms.count)
    for (idx, atom) in asymmetricAtoms.enumerated()
    {
      asymIndexOfAtom[ObjectIdentifier(atom)] = idx
    }

    // Reject carboxylate/organic-bridged MO6 frameworks (e.g. MIL-53, MIL-47, MIL-100):
    // in a perovskite, X-site anions are never covalently bonded to carbon.
    for bond in bonds
    {
      let a1: SKAsymmetricAtom = bond.atom1.asymmetricParentAtom
      let a2: SKAsymmetricAtom = bond.atom2.asymmetricParentAtom
      guard let i1: Int = asymIndexOfAtom[ObjectIdentifier(a1)],
            let i2: Int = asymIndexOfAtom[ObjectIdentifier(a2)] else { continue }
      let z1: Int = a1.elementIdentifier
      let z2: Int = a2.elementIdentifier
      if (octaAsymIndices.contains(i1) && z2 == 6) || (octaAsymIndices.contains(i2) && z1 == 6)
      {
        return false
      }
    }

    // Verify the BX6 octahedral framework spans at least 2 periodic dimensions (2D layered or 3D ABX3).
    // Build a small octahedron-to-octahedron connectivity graph by shared periodic anion vertices
    // (works even for primitive 1-octahedron cells like cubic Pm-3m SrTiO3 or CsPbI3!).
    let polyCount: Int = mapped.polyhedra.count
    struct QuantizedVertex: Hashable
    {
      let qx: Int
      let qy: Int
      let qz: Int
    }
    func quantize(_ frac: SIMD3<Double>) -> (key: QuantizedVertex, cell: SIMD3<Int32>)
    {
      let cx: Int32 = Int32(floor(frac.x + 1.0e-4))
      let cy: Int32 = Int32(floor(frac.y + 1.0e-4))
      let cz: Int32 = Int32(floor(frac.z + 1.0e-4))
      let wx: Double = frac.x - Double(cx)
      let wy: Double = frac.y - Double(cy)
      let wz: Double = frac.z - Double(cz)
      return (QuantizedVertex(qx: Int((wx * 500.0).rounded()), qy: Int((wy * 500.0).rounded()), qz: Int((wz * 500.0).rounded())), SIMD3<Int32>(cx, cy, cz))
    }

    var ownersOfVertex: [QuantizedVertex: [(poly: Int, shift: SIMD3<Int32>)]] = [:]
    for (pIdx, poly) in mapped.polyhedra.enumerated()
    {
      var seenLocal: Set<SIMD3<Int>> = []
      for face in poly.faces
      {
        for frac in face.fractionalVertices
        {
          let localKey: SIMD3<Int> = SIMD3<Int>(Int((frac.x * 500.0).rounded()), Int((frac.y * 500.0).rounded()), Int((frac.z * 500.0).rounded()))
          if seenLocal.insert(localKey).inserted
          {
            let (q, cellShift) = quantize(frac)
            ownersOfVertex[q, default: []].append((pIdx, cellShift))
          }
        }
      }
    }

    var adj: [[(poly: Int, shift: SIMD3<Int32>)]] = Array(repeating: [], count: polyCount)
    for owners in ownersOfVertex.values where owners.count >= 2
    {
      for i in 0..<owners.count
      {
        for j in (i + 1)..<owners.count
        {
          let p1: Int = owners[i].poly
          let p2: Int = owners[j].poly
          let delta: SIMD3<Int32> = owners[i].shift &- owners[j].shift
          if p1 == p2 && delta == SIMD3<Int32>(0, 0, 0) { continue }
          adj[p1].append((p2, delta))
          adj[p2].append((p1, SIMD3<Int32>(0, 0, 0) &- delta))
        }
      }
    }

    var visited: [Bool] = Array(repeating: false, count: polyCount)
    var pCell: [SIMD3<Int32>] = Array(repeating: SIMD3<Int32>(0, 0, 0), count: polyCount)
    var maxOctaDim: Int = 0
    for seed in 0..<polyCount where !visited[seed]
    {
      visited[seed] = true
      pCell[seed] = SIMD3<Int32>(0, 0, 0)
      var queue: [Int] = [seed]
      var head: Int = 0
      var cycleShifts: [SIMD3<Int32>] = []
      while head < queue.count
      {
        let u: Int = queue[head]
        head += 1
        let uc: SIMD3<Int32> = pCell[u]
        for (v, shift) in adj[u]
        {
          if !visited[v]
          {
            visited[v] = true
            pCell[v] = uc &+ shift
            queue.append(v)
          }
          else
          {
            let d: SIMD3<Int32> = (uc &+ shift) &- pCell[v]
            if d.x != 0 || d.y != 0 || d.z != 0
            {
              cycleShifts.append(d)
            }
          }
        }
      }
      maxOctaDim = max(maxOctaDim, rankOfLatticeVectors(cycleShifts))
    }

    return maxOctaDim >= 2
  }

  private static func classifyZeoliteSubtype(
    asymmetricAtoms: [SKAsymmetricAtom],
    extractedNet: SKNaturalTilingAssigner.ExtractedNet,
    cell: SKCell) -> SKStructure.MaterialType
  {
    var tElements: Set<Int> = []
    for asymIdx in extractedNet.asymmetricAtomIndexOfVertex where asymIdx >= 0 && asymIdx < asymmetricAtoms.count
    {
      tElements.insert(asymmetricAtoms[asymIdx].elementIdentifier)
    }
    let hasSi: Bool = tElements.contains(14)
    let hasAl: Bool = tElements.contains(13)
    let hasP: Bool = tElements.contains(15)

    // Dense pure-silica polymorphs (alpha/beta-quartz FD=25.3-26.5, cristobalite FD=21.9-23.3,
    // tridymite FD=22.6, coesite FD=29.3 T/1000 A^3) exceed IZA's porous zeolite density limit (~21 T/1000 A^3).
    if tElements == [14] && cell.volume > 1.0
    {
      let frameworkDensity: Double = 1000.0 * Double(extractedNet.fractionalPositions.count) / cell.volume
      if frameworkDensity > 21.5
      {
        return .silica
      }
    }

    if hasSi && hasAl && hasP
    {
      return .silicoaluminophosphate
    }
    if hasAl && hasP && !hasSi
    {
      if tElements.contains(where: { $0 != 13 && $0 != 15 && !nonmetalAtomicNumbers.contains($0) && !extraFrameworkAtomicNumbers.contains($0) })
      {
        return .metallophosphate
      }
      return .aluminophosphate
    }
    if hasSi && hasAl && !hasP
    {
      return .aluminosilicate
    }
    if hasP && tElements.contains(where: { $0 != 15 && !nonmetalAtomicNumbers.contains($0) && !extraFrameworkAtomicNumbers.contains($0) })
    {
      return .metallophosphate
    }
    return .zeolite
  }

  /// Detects non-periodic or amorphous finite organic polymer chains (e.g. a single long polyethylene/PMMA/PEG
  /// chain in XYZ/PDB or an amorphous periodic melt box where finite chains do not wrap across PBC).
  /// Requires a metal-free, non-carbon-allotrope organic component with >= 30 heavy atoms and a heavy-atom
  /// graph diameter >= 20 bonds (excludes small molecules, lipids, fullerenes, and condensed PAH flakes).
  private static func hasLongOrganicPolymerChain(
    atoms: [SKAtomCopy],
    atomicNumbers: [Int],
    topology: PeriodicTopology) -> Bool
  {
    guard !isCarbonMaterial(atomicNumbers) else { return false }

    for comp in topology.components where comp.dimensionality == 0 && comp.hasCarbon && !comp.hasMetal
    {
      let heavyAtoms: [Int] = comp.atoms.filter { atoms[$0].asymmetricParentAtom.elementIdentifier > 1 }
      guard heavyAtoms.count >= 30 else { continue }
      let heavySet: Set<Int> = Set(heavyAtoms)

      // 2-pass BFS on the heavy-atom subgraph to estimate the longest shortest-path diameter in O(V + E).
      func farthestHeavy(from start: Int) -> (node: Int, distance: Int)
      {
        var dist: [Int: Int] = [start: 0]
        var queue: [Int] = [start]
        var head: Int = 0
        var bestNode: Int = start
        var bestDist: Int = 0
        while head < queue.count
        {
          let u: Int = queue[head]
          head += 1
          let du: Int = dist[u] ?? 0
          if du > bestDist
          {
            bestDist = du
            bestNode = u
          }
          for (v, _) in topology.neighbors[u] where heavySet.contains(v) && dist[v] == nil
          {
            dist[v] = du + 1
            queue.append(v)
          }
        }
        return (bestNode, bestDist)
      }

      let pass1 = farthestHeavy(from: heavyAtoms[0])
      let pass2 = farthestHeavy(from: pass1.node)
      if pass2.distance >= 20
      {
        return true
      }
    }
    return false
  }

  /// Detects 0D ionic liquids composed of discrete organic cations (imidazolium, pyridinium, ammonium,
  /// phosphonium, sulfonium, etc.) paired with classic discrete counter-anions (halide, BF4, PF6, Tf2N,
  /// FSI, triflate, NO3, ClO4, SCN, dicyanamide, alkyl sulfate/sulfonate, AlCl4/FeCl4).
  private static func isIonicLiquid(atoms: [SKAtomCopy], topology: PeriodicTopology) -> Bool
  {
    guard topology.maxDimensionality == 0, topology.components.count >= 2 else { return false }

    var hasOrganicCation: Bool = false
    var hasCounterAnion: Bool = false

    for comp in topology.components
    {
      if isIonicLiquidAnion(comp: comp, atoms: atoms)
      {
        hasCounterAnion = true
        continue
      }
      if comp.hasMetal
      {
        // Reject neutral organometallic clusters/metals outside recognized haloaluminate/haloferrate anions.
        return false
      }
      if isOrganicIonicLiquidCation(comp: comp, atoms: atoms, topology: topology)
      {
        hasOrganicCation = true
      }
    }
    return hasOrganicCation && hasCounterAnion
  }

  private static func isOrganicIonicLiquidCation(
    comp: PeriodicComponent,
    atoms: [SKAtomCopy],
    topology: PeriodicTopology) -> Bool
  {
    guard comp.hasCarbon && !comp.hasMetal else { return false }
    // Look for an organic N (7), P (15), or S (16) bonded to at least one carbon (e.g. imidazolium,
    // pyridinium, ammonium, phosphonium, sulfonium).
    for idx in comp.atoms
    {
      let z: Int = atoms[idx].asymmetricParentAtom.elementIdentifier
      if z == 7 || z == 15 || z == 16
      {
        let carbonBonds: Int = topology.neighbors[idx].filter { atoms[$0.index].asymmetricParentAtom.elementIdentifier == 6 }.count
        if carbonBonds >= 1
        {
          return true
        }
      }
    }
    return false
  }

  private static func isIonicLiquidAnion(comp: PeriodicComponent, atoms: [SKAtomCopy]) -> Bool
  {
    // Monatomic halide counter-ion: F-, Cl-, Br-, I-
    if comp.atoms.count == 1
    {
      let z: Int = atoms[comp.atoms[0]].asymmetricParentAtom.elementIdentifier
      return z == 9 || z == 17 || z == 35 || z == 53
    }

    var heavyCounts: [Int: Int] = [:]
    for idx in comp.atoms
    {
      let z: Int = atoms[idx].asymmetricParentAtom.elementIdentifier
      if z > 1
      {
        heavyCounts[z, default: 0] += 1
      }
    }

    // Exact heavy-atom formulas of standard discrete ionic-liquid counter-anions:
    // BF4-, PF6-, NO3-, ClO4-, SCN-, N(CN)2-, C(CN)3-, CF3SO3-, Tf2N-, FSI-, CF3CO2-, AlCl4-, FeCl4-, Al2Cl7-
    let knownAnions: [[Int: Int]] = [
      [5: 1, 9: 4],                     // BF4
      [15: 1, 9: 6],                    // PF6
      [7: 1, 8: 3],                     // NO3
      [17: 1, 8: 4],                    // ClO4
      [6: 1, 7: 1, 16: 1],              // SCN
      [6: 2, 7: 3],                     // N(CN)2 (DCA)
      [6: 4, 7: 3],                     // C(CN)3 (TCM)
      [6: 1, 8: 3, 9: 3, 16: 1],        // CF3SO3 (OTf / triflate)
      [6: 2, 7: 1, 8: 4, 9: 6, 16: 2],  // Tf2N / NTf2
      [7: 1, 8: 4, 9: 2, 16: 2],        // FSI
      [6: 2, 8: 2, 9: 3],               // CF3CO2 (TFA)
      [13: 1, 17: 4],                   // AlCl4
      [26: 1, 17: 4],                   // FeCl4
      [13: 2, 17: 7]                    // Al2Cl7
    ]
    if knownAnions.contains(heavyCounts)
    {
      return true
    }

    // Alkyl sulfate (R-OSO3-, e.g. MeSO4-, EtSO4-) or alkyl sulfonate (R-SO3-, e.g. MeSO3-)
    if Set(heavyCounts.keys).isSubset(of: [6, 8, 16]),
       heavyCounts[16] == 1,
       let nO: Int = heavyCounts[8], (nO == 3 || nO == 4),
       let nC: Int = heavyCounts[6], nC >= 1 && nC <= 8
    {
      return true
    }
    return false
  }

  /// Layered silicate clays (kaolinite, pyrophyllite, montmorillonite, talc):
  /// 2D sheets combining tetrahedral SiO4 with octahedral Al/Mg/Fe.
  private static func isLayeredSilicateClay(atoms: [SKAtomCopy], topology: PeriodicTopology) -> Bool
  {
    guard topology.components.contains(where: { $0.dimensionality == 2 && $0.hasMetal }) &&
          !topology.components.contains(where: { $0.dimensionality == 3 }) else
    {
      return false
    }
    var hasTetraSi: Bool = false
    var hasOctaClayMetal: Bool = false
    let clayMetals: Set<Int> = [12, 13, 26] // Mg, Al, Fe
    for (idx, atom) in atoms.enumerated()
    {
      let z: Int = atom.asymmetricParentAtom.elementIdentifier
      let oNeighbors: Int = topology.neighbors[idx].filter { atoms[$0.index].asymmetricParentAtom.elementIdentifier == 8 }.count
      if z == 14 && oNeighbors == 4 { hasTetraSi = true }
      if clayMetals.contains(z) && oNeighbors == 6 { hasOctaClayMetal = true }
    }
    return hasTetraSi && hasOctaClayMetal
  }

  /// Confirms a ZIF net has purely N-coordinated metal nodes (no metal–carboxylate O–C or halide bridges).
  private static func isPureAzolateZIF(
    atoms: [SKAtomCopy],
    topology: PeriodicTopology,
    extractedNet: SKNaturalTilingAssigner.ExtractedNet) -> Bool
  {
    guard !extractedNet.links.isEmpty else { return false }
    var checkedMetal: Bool = false

    for (idx, atom) in atoms.enumerated()
    {
      let z: Int = atom.asymmetricParentAtom.elementIdentifier
      if !nonmetalAtomicNumbers.contains(z) || z == 5
      {
        let heavyNeighbors: [Int] = topology.neighbors[idx].map(\.index).filter { atoms[$0].asymmetricParentAtom.elementIdentifier != 1 }
        let nNeighbors: Int = heavyNeighbors.filter { atoms[$0].asymmetricParentAtom.elementIdentifier == 7 }.count
        if nNeighbors >= 3 && heavyNeighbors.count <= 6
        {
          checkedMetal = true
          // In true ZIFs, framework metal vertices are coordinated exclusively by N (no Cl/O carboxylate coordination).
          if nNeighbors < heavyNeighbors.count
          {
            return false
          }
        }
      }
    }
    return checkedMetal
  }
  
  /// Graphite, CNT, C60, graphene: carbon-dominated, little or no hydrogen.
  /// Benzene and other hydrocarbons (H comparable to C) are molecular crystals.
  private static func isCarbonMaterial(_ elementIdentifiers: [Int]) -> Bool
  {
    let heavy = elementIdentifiers.filter { $0 > 1 && !ignoredAtomicNumbers.contains($0) }
    let present = Set(heavy)
    let allowed: Set<Int> = [6, 8, 9, 17]
    guard present.contains(6), present.isSubset(of: allowed) else { return false }
    let nC = elementIdentifiers.filter { $0 == 6 }.count
    let nH = elementIdentifiers.filter { $0 == 1 }.count
    return nH == 0 || nC >= nH * 2
  }
  
  private static func frameworkMetals(_ present: Set<Int>) -> Set<Int>
  {
    return present.filter { !nonmetalAtomicNumbers.contains($0) }
  }
  
  private static func hasNonAlFrameworkMetal(_ present: Set<Int>) -> Bool
  {
    return present.contains
    {
      $0 != 13 &&
      !nonmetalAtomicNumbers.contains($0) &&
      !extraFrameworkAtomicNumbers.contains($0) &&
      !halogenAtomicNumbers.contains($0)
    }
  }
  
  private static func isAllSilicaComposition(_ elementIdentifiers: [Int]) -> Bool
  {
    let present = Set(elementIdentifiers.filter { $0 > 0 && !ignoredAtomicNumbers.contains($0) })
    return present.contains(14) && present.contains(8) && !present.contains(13) && !present.contains(15)
  }
  
  /// Word-boundary token match so e.g. "COF" matches "COF-103" or "2D COF" without matching "COFFEE".
  private static func containsKeyword(_ text: String, token: String) -> Bool
  {
    let words: [Substring] = text.split { !($0.isLetter || $0.isNumber) }
    for word in words
    {
      if word == token
      {
        return true
      }
      // Match prefix + digits (e.g. "ZIF8", "MOF5", "COF103", "KIT6", "IRMOF1", "MIL53", "UiO66")
      if word.hasPrefix(token)
      {
        let rest: Substring = word.dropFirst(token.count)
        if !rest.isEmpty && rest.allSatisfy({ $0.isNumber })
        {
          return true
        }
      }
    }
    return false
  }

  /// Ordered mesoporous silicas (MCM-41, SBA-15, ...) and dense silica polymorphs (quartz, cristobalite, ...)
  /// — not porous IZA zeolites.
  private static func isNonZeoliteSilicaName(_ names: [String]) -> Bool
  {
    let joined = names.joined(separator: " ").uppercased()
    guard !joined.isEmpty else { return false }
    if joined.contains("MESOPOROUS") { return true }
    let tokens = [
      "MCM", "SBA", "FSM", "HMS", "KIT", "FDU", "TUD",
      "QUARTZ", "CRISTOBALITE", "TRIDYMITE", "COESITE", "STISHOVITE", "MOGANITE"
    ]
    return tokens.contains { containsKeyword(joined, token: $0) }
  }

  private static func isPolymerName(_ names: [String]) -> Bool
  {
    let joined = names.joined(separator: " ").uppercased()
    guard !joined.isEmpty else { return false }
    let tokens = [
      "POLYMER", "POLYETHYLENE", "POLYPROPYLENE", "POLYSTYRENE", "PMMA", "PTFE",
      "PEG", "PEO", "NYLON", "PVC", "PVDF", "POLYIMIDE", "POLYCARBONATE", "POLYSULFONE"
    ]
    return tokens.contains { containsKeyword(joined, token: $0) }
  }
  
  private static func inferFromNames(_ names: [String]) -> SKStructure.MaterialType?
  {
    let joined = names.joined(separator: " ").uppercased()
    guard !joined.isEmpty else { return nil }
    
    if isNonZeoliteSilicaName(names) { return .silica }
    if containsKeyword(joined, token: "PEROVSKITE") { return .perovskite }
    if containsKeyword(joined, token: "ZIF") { return .zif }
    if containsKeyword(joined, token: "COF") { return .cof }
    if containsKeyword(joined, token: "HOF") { return .hof }
    if containsKeyword(joined, token: "PAF") { return .paf }
    if containsKeyword(joined, token: "PIM") { return .pim }
    if containsKeyword(joined, token: "MOF") || containsKeyword(joined, token: "IRMOF") { return .mof }
    if containsKeyword(joined, token: "SAPO") || joined.contains("SILICOALUMINOPHOSPHATE") { return .silicoaluminophosphate }
    if containsKeyword(joined, token: "ALPO") || joined.contains("ALUMINOPHOSPHATE") { return .aluminophosphate }
    if containsKeyword(joined, token: "ZEOLITE") { return .zeolite }
    if isPolymerName(names) { return .polymer }
    if containsKeyword(joined, token: "CLAY") { return .clay }
    if containsKeyword(joined, token: "ALLOY") { return .alloy }
    if containsKeyword(joined, token: "GLASS") { return .glass }
    if joined.contains("IONIC LIQUID") { return .ionicLiquid }
    return nil
  }
}
