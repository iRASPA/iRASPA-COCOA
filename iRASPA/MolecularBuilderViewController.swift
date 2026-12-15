import Cocoa
import iRASPAKit

/// The general-purpose editor also works on individual groups inside frameworks.
final class MolecularBuilderViewController: BlockBuilderViewController
{
  private static let fragments = BuilderBlock.library.filter { !$0.isFrameworkBlock }
  override var builtIns: [BuilderBlock] { Self.fragments }
  override var templates: [BuilderTopology] { BuilderTopology.templates }

  override func prefers(_ structure: Structure) -> Bool
  {
    structure.chemicalMaterialType != .carbon && (structure.materialType == .molecule || structure.materialType == .molecularCrystal)
  }
}
