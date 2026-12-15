import Cocoa
import iRASPAKit
import SymmetryKit

final class MOFBuilderViewController: BlockBuilderViewController
{
  private static let units = BuilderBlock.library.filter(\.isFrameworkBlock)
  private static let unitNames = Set(units.map(\.name))
  private static let layers = units.filter(BuilderTopology.supports).map { BuilderTopology.squareLayer(linker: $0) }

  override var builtIns: [BuilderBlock] { Self.units }
  override var initialBlockName: String { "BDC" }
  override var templates: [BuilderTopology] { Self.layers }
  override var supportsLinkerExchange: Bool { true }
  override var allowsNewMolecule: Bool { false }

  override func supports(_ structure: Structure) -> Bool
  {
    super.supports(structure) && structure.periodicDomain != nil
  }

  override func prefers(_ structure: Structure) -> Bool
  {
    // A periodic cell alone is not evidence of a MOF. Prefer known builder
    // groups, leaving ambiguous/imported crystals to the user's choice.
    structure.atomTreeController.rootNodes.contains {
      $0.groupKind == .custom && Self.unitNames.contains($0.displayName)
    }
  }
}
