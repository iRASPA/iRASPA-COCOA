import Cocoa
import iRASPAKit

/// The general-purpose editor also works on individual groups inside frameworks.
final class MolecularBuilderViewController: BlockBuilderViewController
{
  private static let fragments = BuilderBlock.library.filter { !$0.isFrameworkBlock }
  override var builtIns: [BuilderBlock] { Self.fragments }

  override func prefers(_ structure: Structure) -> Bool
  {
    ![.polymer, .carbon, .zeolite, .mof].contains(structure.chemicalMaterialType) && (structure.materialType == .molecule || structure.materialType == .molecularCrystal)
  }
}
