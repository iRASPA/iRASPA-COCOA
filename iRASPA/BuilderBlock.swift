import Foundation
import simd
import SymmetryKit

struct BuilderAtom: Codable
{
  let element: Int                // Atomic number
  let position: SIMD3<Double>      // Å
}

struct BuilderPort: Codable
{
  let atom: Int                   // Zero-based index in the block
  let direction: SIMD3<Double>    // Outward unit vector
}

struct BuilderBlock: Codable
{
  let name: String
  let category: String
  let atoms: [BuilderAtom]
  let ports: [BuilderPort]

  static var library: [BuilderBlock] { builtIns }

  var isFrameworkBlock: Bool
  {
    category == "MOF Linkers" || category == "MOF Nodes" || category == "COF Units"
  }

  static func symbol(_ element: Int) -> String
  {
    let elements = PredefinedElements.sharedInstance.elementSet
    guard element > 0, elements.indices.contains(element) else { return "X" }
    return elements[element].chemicalSymbol
  }

  static func radius(_ element: Int) -> Double
  {
    let elements = PredefinedElements.sharedInstance.elementSet
    guard element > 0, elements.indices.contains(element) else { return 0.77 }
    let data = elements[element]
    return data.covalentRadius > 0 ? data.covalentRadius : data.singleBondCovalentRadius
  }

  /// Preview connectivity using the same 0.4 Å tolerance as SKBondSearch.
  var bonds: [(Int, Int)]
  {
    let radii = atoms.map { Self.radius($0.element) }
    var pairs: [(Int, Int)] = []
    for i in atoms.indices
    {
      for j in (i + 1)..<atoms.count
      {
        let distance = simd_distance(atoms[i].position, atoms[j].position)
        if distance > 0.1 && distance < radii[i] + radii[j] + 0.4 { pairs.append((i, j)) }
      }
    }
    return pairs
  }

  /// Align the outgoing bond toward the host, then twist in radians about that bond.
  func placed(at origin: SIMD3<Double>, port: Int, toward direction: SIMD3<Double>, twist: Double) -> [BuilderAtom]
  {
    guard !atoms.isEmpty else { return [] }
    let pivot: SIMD3<Double>
    let axis = simd_length_squared(direction) > 0 ? simd_normalize(direction) : SIMD3<Double>(1, 0, 0)
    var rotation = simd_quatd(angle: twist, axis: axis)
    if ports.indices.contains(port), atoms.indices.contains(ports[port].atom)
    {
      let site = ports[port]
      pivot = atoms[site.atom].position
      if simd_length_squared(site.direction) > 0
      {
        rotation = rotation * simd_quatd(from: simd_normalize(site.direction), to: axis)
      }
    }
    else
    {
      pivot = atoms.reduce(.zero) { $0 + $1.position } / Double(atoms.count)
    }
    return atoms.map { BuilderAtom(element: $0.element, position: origin + rotation.act($0.position - pivot)) }
  }
}

private extension BuilderBlock
{
  static let builtIns: [BuilderBlock] = {
    typealias V = SIMD3<Double>
    let x = V(1, 0, 0), y = V(0, 1, 0), z = V(0, 0, 1)
    func atom(_ element: Int, _ position: V = .zero) -> BuilderAtom
    {
      BuilderAtom(element: element, position: position)
    }
    func port(_ index: Int, _ vector: V) -> BuilderPort
    {
      BuilderPort(atom: index, direction: simd_normalize(vector))
    }
    var blocks: [BuilderBlock] = []
    func add(_ name: String, _ category: String, _ atoms: [BuilderAtom], _ ports: [BuilderPort] = [])
    {
      blocks.append(BuilderBlock(name: name, category: category, atoms: atoms, ports: ports))
    }

    for element in PredefinedElements.sharedInstance.elementSet.dropFirst()
    {
      add(element.chemicalSymbol, "Elements", [atom(element.atomicNumber)], [port(0, -x)])
    }

    // Tetrahedral directions with the first site reserved for the host.
    let tetra = [-x, V(1, sqrt(8), 0) / 3, V(1, -sqrt(2), sqrt(6)) / 3, V(1, -sqrt(2), -sqrt(6)) / 3]
    let groups = "Functional Groups", host = port(0, -x)
    add("Methyl", groups, [atom(6)] + tetra.dropFirst().map { atom(1, 1.09 * $0) }, [host])
    add("Methylene", groups, [atom(6), atom(1, tetra[2] * 1.09), atom(1, tetra[3] * 1.09)], [host, port(0, tetra[1])])
    add("Trifluoromethyl", groups, [atom(6)] + tetra.dropFirst().map { atom(9, 1.34 * $0) }, [host])
    add("Hydroxyl", groups, [atom(8), atom(1, V(0.31, 0.91, 0))], [host])
    add("Thiol", groups, [atom(16), atom(1, V(0.14, 1.33, 0))], [host])
    add("Amino", groups, [atom(7), atom(1, tetra[1] * 1.01), atom(1, tetra[2] * 1.01)], [host])
    add("Cyano", groups, [atom(6), atom(7, 1.16 * x)], [host])
    add("Ethynyl", groups, [atom(6), atom(6, 1.20 * x), atom(1, 2.26 * x)], [host])
    add("Nitro", groups, [atom(7), atom(8, V(0.62, 1.07, 0)), atom(8, V(0.62, -1.07, 0))], [host])
    add("Carboxyl", groups, [atom(6), atom(8, V(0.61, 1.05, 0)), atom(8, V(0.67, -1.16, 0)),
                             atom(1, V(1.62, -1.01, 0))], [host])

    let molecules = "Molecules"
    add("Water", molecules, [atom(8), atom(1, V(0.586, 0.757, 0)), atom(1, V(0.586, -0.757, 0))])
    add("Carbon dioxide", molecules, [atom(6), atom(8, 1.16 * x), atom(8, -1.16 * x)])
    add("Methane", molecules, [atom(6)] + tetra.map { atom(1, 1.09 * $0) })
    add("Ammonia", molecules, [atom(7)] + tetra.dropFirst().map { atom(1, 1.01 * $0) })
    add("Dihydrogen", molecules, [atom(1), atom(1, 0.74 * x)])
    add("Dinitrogen", molecules, [atom(7), atom(7, 1.10 * x)])

    // Planar regular rings. Keep the scaffold and carboxylate indices fixed across substitutions.
    func ring(_ name: String, _ category: String, _ elements: [Int], _ length: Double,
              open: [Int] = [], carboxylates: [Int] = [], substituent: Int? = nil)
    {
      let step = 2 * Double.pi / Double(elements.count)
      let radius = length / (2 * sin(step / 2))
      let radial = elements.indices.map { i in V(cos(Double(i) * step), sin(Double(i) * step), 0) }
      var atoms = elements.indices.map { atom(elements[$0], radial[$0] * radius) }
      var ports = open.map { port($0, radial[$0]) }
      for i in carboxylates
      {
        let d = radial[i], carbon = d * (radius + 1.49)
        atoms.append(atom(6, carbon))
        for side in [-1.0, 1.0]
        {
          let oxygen = carbon + 0.63 * d + (side * 1.08) * simd_cross(z, d)
          ports.append(port(atoms.count, d))
          atoms.append(atom(8, oxygen))
        }
      }
      for i in elements.indices where elements[i] == 6 && !open.contains(i) && !carboxylates.contains(i)
      {
        let d = radial[i]
        if i == 1, let element = substituent
        {
          let p = d * (radius + (element == 7 ? 1.39 : 1.90))
          atoms.append(atom(element, p))
          if element == 7
          {
            let mid = p + 0.505 * d, offset = 0.875 * simd_cross(z, d)
            atoms += [atom(1, mid + offset), atom(1, mid - offset)]
          }
        }
        else { atoms.append(atom(1, d * (radius + 1.08))) }
      }
      add(name, category, atoms, ports)
    }

    let benzene = Array(repeating: 6, count: 6)
    ring("Benzene", molecules, benzene, 1.395)
    ring("Phenyl", "Rings", benzene, 1.395, open: [0])
    ring("4-Pyridyl", "Rings", [6, 6, 6, 7, 6, 6], 1.38, open: [0])
    ring("2-Furyl", "Rings", [6, 8, 6, 6, 6], 1.37, open: [0])

    let linkers = "MOF Linkers"
    ring("BDC", linkers, benzene, 1.395, carboxylates: [0, 3])
    ring("NH₂-BDC", linkers, benzene, 1.395, carboxylates: [0, 3], substituent: 7)
    ring("Br-BDC", linkers, benzene, 1.395, carboxylates: [0, 3], substituent: 35)
    ring("BTC", linkers, benzene, 1.395, carboxylates: [0, 2, 4])
    ring("Imidazolate", linkers, [7, 6, 7, 6, 6], 1.35, open: [0, 2])
    ring("Pyrazine", linkers, [7, 6, 6, 7, 6, 6], 1.36, open: [0, 3])

    // Bare metal cores: the coordinating oxygen atoms belong to the linkers.
    let copper = [atom(29, 1.31 * z), atom(29, -1.31 * z)]
    let sites = [x, y, -x, -y].flatMap { [port(0, $0), port(1, $0)] }
    add("Cu₂ paddlewheel", "MOF Nodes", copper, sites)
    let zinc = tetra.map { atom(30, 1.94 * $0) }
    var zincPorts: [BuilderPort] = []
    for i in tetra.indices
    {
      for j in tetra.indices where i != j
      {
        // Each tetrahedral edge accepts one bridging carboxylate.
        let midpoint = 3.06 * simd_normalize(tetra[i] + tetra[j])
        let oxygen = midpoint + 1.08 * simd_normalize(tetra[i] - tetra[j])
        zincPorts.append(port(i, oxygen - zinc[i].position))
      }
    }
    add("Zn₄O cluster", "MOF Nodes", zinc + [atom(8)], zincPorts)

    let cof = "COF Units"
    ring("1,4-Phenylene", cof, benzene, 1.395, open: [0, 3])
    ring("1,3,5-Benzenetriyl", cof, benzene, 1.395, open: [0, 2, 4])
    ring("1,3,5-Triazine", cof, [6, 7, 6, 7, 6, 7], 1.34, open: [0, 2, 4])
    ring("Boroxine", cof, [5, 8, 5, 8, 5, 8], 1.38, open: [0, 2, 4])
    let imineAxis = V(0.5, sqrt(3) / 2, 0)
    add("Imine", cof, [atom(6), atom(7, 1.28 * x), atom(1, V(-0.54, 0.935, 0))],
        [port(0, -imineAxis), port(1, imineAxis)])
    return blocks
  }()
}
