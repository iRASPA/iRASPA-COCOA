import Foundation
import simd
import SimulationKit
import SymmetryKit

// Atlas oxygen: σ = 2.7 Å so r = 1.35 Å. Silicon is a point (σ = 0), as in Zeo-Atlas.
let url = URL(fileURLWithPath: "/Users/dubbelda/Research/raspa3/MFI_SI.cif")
let parser = try SKCIFParser(displayName: "MFI_SI",
                             data: try Data(contentsOf: url),
                             onlyAsymmetricUnit: false,
                             asMolecule: false,
                             asProtein: false)
try parser.startParsing()
let parsed = parser.scene[0][0]
guard let cell = parsed.cell else
{
  fputs("no cell\n", stderr)
  exit(1)
}

let hall = parsed.spaceGroupHallNumber ?? 1
let spaceGroup = SKSpacegroup(HallNumber: hall)
let asymmetric: [(fractionalPosition: SIMD3<Double>, type: Int)] = parsed.atoms.map { ($0.position, $0.elementIdentifier) }
let expanded = spaceGroup.duplicatesRemoved(unitCell: cell.unitCell,
                                            atoms2: spaceGroup.expand(atoms: asymmetric, unitCell: cell.unitCell))

var positions: [SIMD3<Double>] = []
var parameters: [SIMD2<Double>] = []
var oxygen = 0
var silicon = 0
for atom in expanded
{
  let symbol = PredefinedElements.sharedInstance.elementSet[atom.type].chemicalSymbol
  let sigma: Double
  if symbol == "O"
  {
    sigma = 2.7
    oxygen += 1
  }
  else if symbol == "Si"
  {
    sigma = 0.0
    silicon += 1
  }
  else
  {
    continue
  }
  positions.append(atom.fractionalPosition)
  parameters.append(SIMD2<Double>(0.0, sigma))
}

print("atoms: \(positions.count) (O \(oxygen), Si \(silicon))")
print(String(format: "cell: a=%.3f b=%.3f c=%.3f", cell.a, cell.b, cell.c))

let snapshot = SKFrameworkSnapshot(cell: cell,
                                   positions: positions,
                                   potentialParameters: parameters,
                                   probeParameters: SIMD2<Double>(0.0, 2.64),
                                   mass: 0.0)
let analysis = SKApolloniusPoreAnalysis.compute(snapshot: snapshot)
print(String(format: "Di %.4f  Df %.4f  Dif %.4f",
             analysis.diameters.includedSphereDiameter,
             analysis.diameters.freeSphereDiameter,
             analysis.diameters.includedAlongFreePathDiameter))
print("channels \(analysis.channels.numberOfChannels)  pockets \(analysis.channels.numberOfPockets)  dim \(analysis.channels.dimensionality)")
for (i, size) in analysis.windows.sizes.enumerated()
{
  let ring = analysis.windows.ringAtomCounts[i]
  if ring > 0
  {
    print(String(format: "window %d: %.3f x %.3f  %d-ring", i + 1, size.x, size.y, ring))
  }
  else
  {
    print(String(format: "window %d: %.3f x %.3f", i + 1, size.x, size.y))
  }
}
print("IZA atlas: 5.1 x 5.5 and 5.3 x 5.6")
