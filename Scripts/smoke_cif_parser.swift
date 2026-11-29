import Foundation
import SymmetryKit

func run(_ path: String, asProtein: Bool) throws
{
  let url = URL(fileURLWithPath: path)
  let data = try Data(contentsOf: url)
  let parser = try SKCIFParser(displayName: url.deletingPathExtension().lastPathComponent,
                               data: data,
                               onlyAsymmetricUnit: true,
                               asMolecule: false,
                               asProtein: asProtein)
  try parser.startParsing()
  let structure = parser.scene[0][0]
  let solvent = structure.atoms.filter(\.solvent).count
  let setCount = structure.atoms.filter { $0.residueName == "SET" }.count
  let lysN = structure.atoms.filter { $0.residueName == "LYS" && $0.displayName == "N" }.count
  print("FILE=\(url.lastPathComponent) kind=\(structure.kind) atoms=\(structure.atoms.count) solvent=\(solvent) SET=\(setCount) LYS_N=\(lysN) cell=(\(structure.cell?.a ?? -1),\(structure.cell?.b ?? -1),\(structure.cell?.c ?? -1))")
}

do
{
  try run("/Users/dubbelda/Research/iRASPA-COCOA/Scripts/1D5H_sample.cif", asProtein: true)
  try run("/Users/dubbelda/Research/iRASPA-COCOA/Scripts/materials_sample.cif", asProtein: true)
}
catch
{
  fputs("ERROR: \(error)\n", stderr)
  exit(1)
}
