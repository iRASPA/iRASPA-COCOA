import Cocoa
import iRASPAKit
import SymmetryKit

struct BuilderHistory: Codable
{
  struct Step: Codable
  {
    let title: String
    let kind: String
    let parameters: Data
    let signature: UInt64
    // Optional for compatibility with recipes saved before Cartesian boxes.
    var box: [SIMD3<Double>]?

    @MainActor func build(document: iRASPADocument) throws -> Structure
    {
      let result = try geometry(document: document)
      if let box, box.count == 3, result.periodicDomain == nil
      {
        BuilderBox.install(SKCell(unitCell: .init(box)), on: result)
        result.reComputeBoundingBox()
      }
      return result
    }

    @MainActor private func geometry(document: iRASPADocument) throws -> Structure
    {
      let decoder = JSONDecoder()
      switch kind
      {
      case "PolymerRecipe":
        let recipe = try decoder.decode(PolymerRecipe.self, from: parameters)
        return try recipe.geometry().structure(name: recipe.name, document: document)
      case "CarbonRecipe":
        return try decoder.decode(CarbonRecipe.self, from: parameters).geometry().structure(document: document)
      case "NucleicAcidRecipe":
        return try decoder.decode(NucleicAcidRecipe.self, from: parameters).geometry().structure(document: document)
      default: throw CocoaError(.coderReadCorrupt)
      }
    }
  }

  enum Query: Codable
  {
    case element(Int), coordination(Int), zRange(Double, Double)

    func evaluate(in structure: Structure) -> Set<SKAsymmetricAtom>
    {
      let atoms = structure.atomTreeController.flattenedLeafNodes().map(\.representedObject)
      switch self
      {
      case .element(let number): return Set(atoms.filter { $0.elementIdentifier == number })
      case .zRange(let minimum, let maximum):
        return Set(atoms.filter {
          let point = structure.isFractional ? structure.cell.convertToCartesian($0.position) : $0.position
          return point.z >= minimum && point.z <= maximum
        })
      case .coordination(let count):
        // Count physical neighbors of a representative site, not the sum over symmetry mates.
        var degree: [ObjectIdentifier: Int] = [:]
        for bond in structure.bondSetController.bonds
        {
          degree[ObjectIdentifier(bond.atom1), default: 0] += 1
          degree[ObjectIdentifier(bond.atom2), default: 0] += 1
        }
        return Set(atoms.filter { atom in
          guard let site = atom.copies.first(where: { $0.type == .copy }) else { return count == 0 }
          return degree[ObjectIdentifier(site), default: 0] == count
        })
      }
    }
  }

  var construction: String?
  var steps: [Step] = []

  static func record(_ description: String, on structure: Structure)
  {
    var history = BuilderHistory(structure)
    history.construction = description
    history.write(to: structure)
  }

  var queries: [String: Query] = [:]

  init(_ structure: Structure)
  {
    if let saved = try? JSONDecoder().decode(Self.self, from: Data(structure.builderData.utf8)) { self = saved }
  }

  func write(to structure: Structure)
  {
    guard construction != nil || !steps.isEmpty || !queries.isEmpty else { structure.builderData = ""; return }
    if let json = try? JSONEncoder().encode(self) { structure.builderData = String(decoding: json, as: UTF8.self) }
  }

  func recipe<T: Decodable>(_ type: T.Type, matching signature: UInt64) -> T?
  {
    guard let last = steps.last, last.signature == signature, last.kind == String(describing: type) else { return nil }
    return try? JSONDecoder().decode(type, from: last.parameters)
  }

  mutating func append<T: Encodable>(_ recipe: T, signature: UInt64, box: [SIMD3<Double>]? = nil)
  {
    guard let parameters = try? JSONEncoder().encode(recipe) else { return }
    let title: String
    switch recipe
    {
    case let p as PolymerRecipe: title = p.name + " · " + p.shape.rawValue
    case let c as CarbonRecipe: title = "\(c.kind.rawValue) · \(c.bond) Å"
    case let n as NucleicAcidRecipe: title = n.form.rawValue + " · " + String(n.sequence.split(separator: "\n").last?.prefix(24) ?? "")
    default: return
    }
    steps.append(Step(title: title, kind: String(describing: T.self), parameters: parameters, signature: signature, box: box))
    steps = Array(steps.suffix(32))
  }

  // A deterministic change detector. Atom identities and bond ordering change on decode.
  static func fingerprint(_ structure: Structure) -> UInt64
  {
    var hash: UInt64 = 14695981039346656037
    func add(_ value: UInt64) { hash = (hash ^ value) &* 1099511628211 }
    func scalar(_ value: Double) { add(value == 0 ? 0 : value.bitPattern) }
    func point(_ p: SIMD3<Double>) { scalar(p.x); scalar(p.y); scalar(p.z) }
    add(UInt64(truncatingIfNeeded: structure.spaceGroupHallNumber ?? 0))
    if structure.periodicDomain != nil { for i in 0..<3 { point(structure.cell.unitCell[i]) } }
    var indices: [ObjectIdentifier: Int] = [:]
    for (i, node) in structure.atomTreeController.flattenedLeafNodes().enumerated()
    {
      let atom = node.representedObject
      indices[ObjectIdentifier(atom)] = i
      add(UInt64(truncatingIfNeeded: atom.elementIdentifier))
      point(atom.position)
      scalar(atom.charge)
      scalar(atom.occupancy)
    }
    var edges: [UInt64] = []
    for edge in structure.bondSetController.arrangedObjects
    {
      let a = indices[ObjectIdentifier(edge.atom1)] ?? indices.count
      let b = indices[ObjectIdentifier(edge.atom2)] ?? indices.count
      let pair = UInt64(min(a,b)) &* UInt64(indices.count) &+ UInt64(max(a,b))
      edges.append(pair &* 8 &+ UInt64(edge.bondType.rawValue))
    }
    for edge in edges.sorted() { add(edge) }
    return hash
  }
}
