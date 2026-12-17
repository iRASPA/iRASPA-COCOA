/*************************************************************************************************************
 The MIT License

 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.

 Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
 documentation files (the "Software"), to deal in the Software without restriction, including without limitation
 the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,
 and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all copies or substantial portions
 of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED
 TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL
 THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
 CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
 DEALINGS IN THE SOFTWARE.
 *************************************************************************************************************/

import Cocoa
import simd
import SymmetryKit
import RenderKit
import iRASPAKit
import MathKit

struct GizmoResolvedAtomCopy
{
  let atom: SKAsymmetricAtom
  /// Raw fractional position of this symmetry copy in `[0, 1)^3` (before `contentFlip`, `contentShift`, or `replica`).
  let copyRawFrac: SIMD3<Double>
  /// Linear map `copyRotFrac` taking an asymmetric fractional displacement `Δx_asym` to `Δy_display_frac`.
  let copyRotFrac: double3x3
  /// Flip sign matrix (`±1` diagonal) matching `structure.cell.contentFlip` for fractional crystals.
  let flipMatrix: double3x3
  /// Display position in local structure Cartesian space (matching `StructureRenderBuilder.renderAtoms`).
  let localCart: SIMD3<Double>
  /// Display position in world space.
  let worldPos: SIMD3<Double>
}

struct TransformGizmoCopySnapshot
{
  let copy: SKAtomCopy
  let initialStoredPos: SIMD3<Double>
  let initialType: SKAtomCopy.AtomCopyType
  let initialCopyFrac: SIMD3<Double>
  let opRotation: double3x3
}

struct TransformGizmoAtomSnapshot
{
  let atom: SKAsymmetricAtom
  let storedPos: SIMD3<Double>
  let initialAsymFrac: SIMD3<Double>
  let initialDisplayLocalCart: SIMD3<Double>
  let initialDisplayWorldPos: SIMD3<Double>
  let invCopyRotFrac: double3x3
  let asymFracProjector: double3x3
  let isSpecialPosition: Bool
  let copySnapshots: [TransformGizmoCopySnapshot]
}

struct TransformGizmoSymmetryConstraint
{
  let isNonP1: Bool
  let spaceGroupName: String
  let localAxes: double3x3
  let translateAllowed: (Bool, Bool, Bool)
  let rotateAllowed: (Bool, Bool, Bool)

  var translateDOF: Int
  {
    return (translateAllowed.0 ? 1 : 0) + (translateAllowed.1 ? 1 : 0) + (translateAllowed.2 ? 1 : 0)
  }

  var rotateDOF: Int
  {
    return (rotateAllowed.0 ? 1 : 0) + (rotateAllowed.1 ? 1 : 0) + (rotateAllowed.2 ? 1 : 0)
  }
}

final class TransformGizmoDragState
{
  /// Current gizmo mode; `nil` means hidden (default off). Toggle with `T` (translate) or `R` (rotate).
  var activeMode: RKTransformGizmoMode? = nil
  var hasSelection: Bool = false
  var canRotate: Bool = false
  var useBodyFrame: Bool = false
  var worldScale: Double = 2.5
  var currentWorldAxes: double3x3 = double3x3(diagonal: SIMD3<Double>(1, 1, 1))
  var currentSpaceGroupLabel: String? = nil

  /// Anchors the gizmo to the exact symmetry copy & replica the user clicked in the viewport.
  var pendingSelectionClickRay: (origin: SIMD3<Double>, direction: SIMD3<Double>)? = nil
  var anchorWorldPoint: SIMD3<Double>? = nil
  var anchoredAtomID: ObjectIdentifier? = nil

  var hoveredHandle: RKTransformGizmoHandle? = nil
  var activeHandle: RKTransformGizmoHandle? = nil
  weak var dragStructure: Structure? = nil
  var dragCenter: SIMD3<Double> = .zero
  var dragAxis: SIMD3<Double> = SIMD3<Double>(1, 0, 0)
  var dragWorldAxes: double3x3 = double3x3(diagonal: SIMD3<Double>(1, 1, 1))
  var dragSpaceGroupLabel: String? = nil
  var initialAtomSnapshots: [TransformGizmoAtomSnapshot] = []
  var oldBonds: [SKBondNode] = []
  var oldBondSelection: IndexSet = IndexSet()
  var startAxisScalar: Double = 0.0
  var startAngle: Double = 0.0
  var useTangentRotationDrag: Bool = false
  var rotationGrabPoint: SIMD3<Double> = .zero
  var rotationTangent: SIMD3<Double> = SIMD3<Double>(1, 0, 0)
  var rotationViewNormal: SIMD3<Double> = SIMD3<Double>(0, 0, 1)
  var rotationRingRadius: Double = 1.8
  var hudBadge: NSVisualEffectView? = nil
  var hudLabel: NSTextField? = nil
  var hudDismissWorkItem: DispatchWorkItem? = nil
}

extension RenderTabViewController
{
  // MARK: - Selection Click Anchor Recording

  /// Anchors the gizmo directly to the exact `SKAtomCopy` and replica decoded from the GPU picking buffer.
  func anchorTransformGizmo(to atomCopy: SKAtomCopy, replicaIndex: Int, in structure: Structure, onlyIfUnanchored: Bool = false)
  {
    if onlyIfUnanchored && transformGizmoState.anchorWorldPoint != nil
    {
      return
    }

    let localCart: SIMD3<Double>
    if let periodic: PeriodicDomain = structure.periodicDomain
    {
      let minR: SIMD3<Int32> = structure.cell.minimumReplica
      let maxR: SIMD3<Int32> = structure.cell.maximumReplica
      let ny: Int = max(1, Int(maxR.y - minR.y + 1))
      let nz: Int = max(1, Int(maxR.z - minR.z + 1))
      let safeIdx: Int = max(0, replicaIndex)
      let k3: Int = Int(minR.z) + (safeIdx % nz)
      let k2: Int = Int(minR.y) + ((safeIdx / nz) % ny)
      let k1: Int = Int(minR.x) + (safeIdx / (ny * nz))
      let replica: SIMD3<Double> = SIMD3<Double>(Double(k1), Double(k2), Double(k3))

      if periodic.isFractional
      {
        let basePos: SIMD3<Double> = SIMD3<Double>.flip(v: atomCopy.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
        localCart = structure.cell.convertToCartesian(basePos + replica + structure.cell.contentShift)
      }
      else
      {
        localCart = atomCopy.position + structure.cell.unitCell * replica + structure.cell.contentShift
      }
    }
    else
    {
      localCart = atomCopy.position
    }

    transformGizmoState.anchorWorldPoint = gizmoLocalToWorld(localCart, in: structure)
    transformGizmoState.anchoredAtomID = ObjectIdentifier(atomCopy.asymmetricParentAtom)
    transformGizmoState.pendingSelectionClickRay = nil
  }

  func recordTransformGizmoSelectionClick(atTabViewPoint tabViewPoint: NSPoint, resetAnchor: Bool)
  {
    if resetAnchor
    {
      transformGizmoState.anchorWorldPoint = nil
      transformGizmoState.anchoredAtomID = nil
    }
    let mPt: NSPoint = gizmoMetalPoint(from: tabViewPoint)
    if let ray = self.renderViewController.worldRay(forMetalViewPoint: mPt)
    {
      if resetAnchor || transformGizmoState.anchorWorldPoint == nil
      {
        transformGizmoState.pendingSelectionClickRay = ray
      }
    }
  }

  // MARK: - Coordinate & Symmetry-Copy Resolution Helpers

  private func gizmoStructureModelMatrix(for structure: Structure) -> double4x4
  {
    let center: SIMD3<Double> = structure.cell.boundingBox.center
    return double4x4(transformation: double4x4(simd_quatd: structure.orientation), aroundPoint: center, withTranslation: structure.origin)
  }

  private func gizmoLocalToWorld(_ localCartesian: SIMD3<Double>, in structure: Structure) -> SIMD3<Double>
  {
    let m: double4x4 = gizmoStructureModelMatrix(for: structure)
    let w: SIMD4<Double> = m * SIMD4<Double>(localCartesian.x, localCartesian.y, localCartesian.z, 1.0)
    return SIMD3<Double>(w.x, w.y, w.z)
  }

  private func gizmoWorldToLocalCartesian(_ worldPos: SIMD3<Double>, in structure: Structure) -> SIMD3<Double>
  {
    let mInv: double4x4 = gizmoStructureModelMatrix(for: structure).inverse
    let local4: SIMD4<Double> = mInv * SIMD4<Double>(worldPos.x, worldPos.y, worldPos.z, 1.0)
    return SIMD3<Double>(local4.x, local4.y, local4.z)
  }

  private func gizmoFractionalPosition(of atom: SKAsymmetricAtom, in structure: Structure) -> SIMD3<Double>
  {
    if structure.isFractional
    {
      return atom.position
    }
    return structure.cell.convertToFractional(atom.position)
  }

  private func gizmoDisplayLocalCartesian(copyRawFrac: SIMD3<Double>,
                                          replica: SIMD3<Double>,
                                          periodic: PeriodicDomain,
                                          in structure: Structure) -> SIMD3<Double>
  {
    if periodic.isFractional
    {
      let basePos: SIMD3<Double> = SIMD3<Double>.flip(v: copyRawFrac, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
      return structure.cell.convertToCartesian(basePos + replica + structure.cell.contentShift)
    }
    else
    {
      let cartCopy: SIMD3<Double> = structure.cell.convertToCartesian(copyRawFrac)
      return cartCopy + structure.cell.unitCell * replica + structure.cell.contentShift
    }
  }

  private func gizmoFlipMatrix(periodic: PeriodicDomain, in structure: Structure) -> double3x3
  {
    guard periodic.isFractional else
    {
      return double3x3(diagonal: SIMD3<Double>(1.0, 1.0, 1.0))
    }
    let flip: Bool3 = structure.cell.contentFlip
    return double3x3(diagonal: SIMD3<Double>(flip.x ? -1.0 : 1.0, flip.y ? -1.0 : 1.0, flip.z ? -1.0 : 1.0))
  }

  private func distinctSymmetryCopies(for atom: SKAsymmetricAtom,
                                      ops: [(rotation: double3x3, translation: SIMD3<Double>)],
                                      in structure: Structure) -> [(rawFrac: SIMD3<Double>, rotation: double3x3)]
  {
    let asymFrac: SIMD3<Double> = fract(gizmoFractionalPosition(of: atom, in: structure))
    var distinct: [(rawFrac: SIMD3<Double>, rotation: double3x3)] = []
    distinct.reserveCapacity(ops.count)
    for op in ops
    {
      let rawFrac: SIMD3<Double> = fract(op.rotation * asymFrac + op.translation)
      var isDup: Bool = false
      for existing in distinct
      {
        var diff: SIMD3<Double> = rawFrac - existing.rawFrac
        diff -= round(diff)
        if max(abs(diff.x), max(abs(diff.y), abs(diff.z))) < 1e-3
        {
          isDup = true
          break
        }
      }
      if !isDup
      {
        distinct.append((rawFrac, op.rotation))
      }
    }
    return distinct
  }

  /// Resolves every selected asymmetric atom to the concrete symmetry copy & replica anchored
  /// to the copy the user clicked (or the front-most visible copy when selected from the Atom Tree).
  private func gizmoResolvedCopies(atoms: [SKAsymmetricAtom],
                                   in structure: Structure,
                                   consumePendingClick: Bool = false) -> (copies: [GizmoResolvedAtomCopy], centerLocal: SIMD3<Double>, centerWorld: SIMD3<Double>)
  {
    guard !atoms.isEmpty else { return ([], .zero, .zero) }
    let identity3: double3x3 = double3x3(diagonal: SIMD3<Double>(1.0, 1.0, 1.0))

    guard let periodic: PeriodicDomain = structure.periodicDomain else
    {
      var resolved: [GizmoResolvedAtomCopy] = []
      resolved.reserveCapacity(atoms.count)
      var sumLocal: SIMD3<Double> = .zero
      for atom in atoms
      {
        let lc: SIMD3<Double> = atom.position
        let wp: SIMD3<Double> = gizmoLocalToWorld(lc, in: structure)
        resolved.append(GizmoResolvedAtomCopy(
          atom: atom,
          copyRawFrac: .zero,
          copyRotFrac: identity3,
          flipMatrix: identity3,
          localCart: lc,
          worldPos: wp
        ))
        sumLocal += lc
      }
      let centerLocal: SIMD3<Double> = sumLocal / Double(resolved.count)
      let centerWorld: SIMD3<Double> = gizmoLocalToWorld(centerLocal, in: structure)
      return (resolved, centerLocal, centerWorld)
    }

    let ops: [(rotation: double3x3, translation: SIMD3<Double>)] = periodic.spaceGroup.symmetryOperationsFractional()
    let flipMat: double3x3 = gizmoFlipMatrix(periodic: periodic, in: structure)
    let minR: SIMD3<Int32> = structure.cell.minimumReplica
    let maxR: SIMD3<Int32> = structure.cell.maximumReplica

    // Precompute distinct symmetry copies per selected atom
    let perAtomDistinct: [[(rawFrac: SIMD3<Double>, rotation: double3x3)]] = atoms.map {
      distinctSymmetryCopies(for: $0, ops: ops, in: structure)
    }

    // Determine the anchor world point:
    // 1) Pending click/marquee ray -> copy closest to the clicked ray
    // 2) Existing anchorWorldPoint if the anchored atom is still in the selection -> stays glued to that copy
    // 3) Otherwise (e.g. selected from Atom Tree) -> front-most copy near viewport center
    let atomIDSet: Set<ObjectIdentifier> = Set(atoms.map { ObjectIdentifier($0) })
    var anchorPoint: SIMD3<Double>? = nil

    if let clickRay = transformGizmoState.pendingSelectionClickRay
    {
      var bestScore: Double = Double.greatestFiniteMagnitude
      var bestWP: SIMD3<Double>? = nil
      var bestAtomID: ObjectIdentifier? = nil

      for (idx, atom) in atoms.enumerated()
      {
        let visR: Double = max(0.35, atom.drawRadius * structure.atomScaleFactor)
        for entry in perAtomDistinct[idx]
        {
          for k1 in Int(minR.x)...Int(maxR.x)
          {
            for k2 in Int(minR.y)...Int(maxR.y)
            {
              for k3 in Int(minR.z)...Int(maxR.z)
              {
                let replica: SIMD3<Double> = SIMD3<Double>(Double(k1), Double(k2), Double(k3))
                let lc: SIMD3<Double> = gizmoDisplayLocalCartesian(copyRawFrac: entry.rawFrac, replica: replica, periodic: periodic, in: structure)
                let wp: SIMD3<Double> = gizmoLocalToWorld(lc, in: structure)
                let toPt: SIMD3<Double> = wp - clickRay.origin
                let rayT: Double = max(0.0, dot(toPt, clickRay.direction))
                let perp: Double = length((clickRay.origin + clickRay.direction * rayT) - wp)
                // Prefer hits within atom radius (front-most wins), otherwise smallest perpendicular distance
                let score: Double = (perp <= visR * 1.4) ? (rayT * 0.001 + perp * 0.01) : (1000.0 + perp)
                if score < bestScore
                {
                  bestScore = score
                  bestWP = wp
                  bestAtomID = ObjectIdentifier(atom)
                }
              }
            }
          }
        }
      }

      if let wp: SIMD3<Double> = bestWP
      {
        anchorPoint = wp
        if consumePendingClick
        {
          transformGizmoState.anchorWorldPoint = wp
          transformGizmoState.anchoredAtomID = bestAtomID
          transformGizmoState.pendingSelectionClickRay = nil
        }
      }
    }
    else if let existingAnchor: SIMD3<Double> = transformGizmoState.anchorWorldPoint,
            let anchoredID: ObjectIdentifier = transformGizmoState.anchoredAtomID,
            atomIDSet.contains(anchoredID)
    {
      anchorPoint = existingAnchor
    }

    if anchorPoint == nil
    {
      // Pick the front-most copy near the center of the viewport so the gizmo is immediately visible
      let bounds: NSRect = self.renderViewController.view.bounds
      let viewRay = self.renderViewController.worldRay(forMetalViewPoint: NSPoint(x: bounds.midX, y: bounds.midY))
      var bestScore: Double = Double.greatestFiniteMagnitude
      var bestWP: SIMD3<Double>? = nil
      var bestAtomID: ObjectIdentifier? = nil

      for (idx, atom) in atoms.enumerated()
      {
        for entry in perAtomDistinct[idx]
        {
          for k1 in Int(minR.x)...Int(maxR.x)
          {
            for k2 in Int(minR.y)...Int(maxR.y)
            {
              for k3 in Int(minR.z)...Int(maxR.z)
              {
                let replica: SIMD3<Double> = SIMD3<Double>(Double(k1), Double(k2), Double(k3))
                let lc: SIMD3<Double> = gizmoDisplayLocalCartesian(copyRawFrac: entry.rawFrac, replica: replica, periodic: periodic, in: structure)
                let wp: SIMD3<Double> = gizmoLocalToWorld(lc, in: structure)
                let score: Double
                if let vr = viewRay
                {
                  let toPt: SIMD3<Double> = wp - vr.origin
                  let depth: Double = dot(toPt, vr.direction)
                  let perp: Double = length((vr.origin + vr.direction * depth) - wp)
                  score = depth + 0.35 * perp
                }
                else
                {
                  score = length(wp)
                }
                if score < bestScore
                {
                  bestScore = score
                  bestWP = wp
                  bestAtomID = ObjectIdentifier(atom)
                }
              }
            }
          }
        }
      }

      if let wp: SIMD3<Double> = bestWP
      {
        anchorPoint = wp
        if consumePendingClick
        {
          transformGizmoState.anchorWorldPoint = wp
          transformGizmoState.anchoredAtomID = bestAtomID
        }
      }
    }

    let targetAnchor: SIMD3<Double> = anchorPoint ?? .zero

    // For every selected asymmetric atom, pick the symmetry copy + periodic replica closest to targetAnchor.
    // Also allow ±1 adjacent periodic shifts around minR...maxR so fragments straddling a cell face stay unwrapped.
    var resolved: [GizmoResolvedAtomCopy] = []
    resolved.reserveCapacity(atoms.count)
    var sumLocal: SIMD3<Double> = .zero

    let k1Min: Int = Int(minR.x) - 1
    let k1Max: Int = Int(maxR.x) + 1
    let k2Min: Int = Int(minR.y) - 1
    let k2Max: Int = Int(maxR.y) + 1
    let k3Min: Int = Int(minR.z) - 1
    let k3Max: Int = Int(maxR.z) + 1

    for (idx, atom) in atoms.enumerated()
    {
      var bestDistSq: Double = Double.greatestFiniteMagnitude
      var bestCopy: GizmoResolvedAtomCopy? = nil

      for entry in perAtomDistinct[idx]
      {
        for k1 in k1Min...k1Max
        {
          for k2 in k2Min...k2Max
          {
            for k3 in k3Min...k3Max
            {
              let replica: SIMD3<Double> = SIMD3<Double>(Double(k1), Double(k2), Double(k3))
              let lc: SIMD3<Double> = gizmoDisplayLocalCartesian(copyRawFrac: entry.rawFrac, replica: replica, periodic: periodic, in: structure)
              let wp: SIMD3<Double> = gizmoLocalToWorld(lc, in: structure)
              let dSq: Double = length_squared(wp - targetAnchor)
              if dSq < bestDistSq
              {
                bestDistSq = dSq
                bestCopy = GizmoResolvedAtomCopy(
                  atom: atom,
                  copyRawFrac: entry.rawFrac,
                  copyRotFrac: flipMat * entry.rotation,
                  flipMatrix: flipMat,
                  localCart: lc,
                  worldPos: wp
                )
              }
            }
          }
        }
      }

      if let copy: GizmoResolvedAtomCopy = bestCopy
      {
        resolved.append(copy)
        sumLocal += copy.localCart
      }
    }

    let centerLocal: SIMD3<Double> = sumLocal / Double(max(1, resolved.count))
    let centerWorld: SIMD3<Double> = gizmoLocalToWorld(centerLocal, in: structure)
    return (resolved, centerLocal, centerWorld)
  }

  // MARK: - Wyckoff Site-Symmetry Constraint Analysis

  private static func cartesianUnitAxis(_ index: Int) -> SIMD3<Double>
  {
    switch index
    {
    case 0: return SIMD3<Double>(1, 0, 0)
    case 1: return SIMD3<Double>(0, 1, 0)
    default: return SIMD3<Double>(0, 0, 1)
    }
  }

  private static func dominantCartesianSlot(for v: SIMD3<Double>) -> Int
  {
    let ax: Double = abs(v.x)
    let ay: Double = abs(v.y)
    let az: Double = abs(v.z)
    if ax >= ay && ax >= az { return 0 }
    if ay >= ax && ay >= az { return 1 }
    return 2
  }

  private func computeSymmetryConstraint(copies: [GizmoResolvedAtomCopy],
                                         centerLocal: SIMD3<Double>,
                                         in structure: Structure) -> TransformGizmoSymmetryConstraint
  {
    let identityAxes: double3x3 = double3x3(diagonal: SIMD3<Double>(1, 1, 1))
    let defaultAxes: double3x3 = (transformGizmoState.useBodyFrame && abs(structure.selectionBodyFixedBasis.determinant) > 1e-4)
      ? structure.selectionBodyFixedBasis
      : identityAxes

    guard let periodic: PeriodicDomain = structure.periodicDomain, !periodic.spaceGroup.isP1 else
    {
      let rot: Bool = copies.count >= 2
      return TransformGizmoSymmetryConstraint(
        isNonP1: false,
        spaceGroupName: "",
        localAxes: defaultAxes,
        translateAllowed: (true, true, true),
        rotateAllowed: (rot, rot, rot)
      )
    }

    let spaceGroup: SKSpacegroup = periodic.spaceGroup
    let rawHM: String = spaceGroup.spaceGroupSetting.HM.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
    let sgName: String = rawHM.isEmpty
      ? "SG #\(spaceGroup.spaceGroupSetting.spaceGroupNumber)"
      : rawHM
    let unitCell: double3x3 = structure.cell.unitCell
    let invCell: double3x3 = structure.cell.inverseUnitCell

    var forbiddenSum: double3x3 = double3x3(0.0)
    var specialAtoms: [(index: Int, pCart: double3x3, rank: Int)] = []

    for (idx, copy) in copies.enumerated()
    {
      let site = spaceGroup.siteSymmetryFractionalProjector(at: copy.copyRawFrac)
      if site.stabilizerOrder > 1
      {
        // Conjugate by contentFlip matrix (self-inverse) so the projector matches the displayed copy orientation
        let displayProjFrac: double3x3 = copy.flipMatrix * site.projector * copy.flipMatrix
        let pCartRaw: double3x3 = unitCell * displayProjFrac * invCell
        let pCart: double3x3 = double3x3(columns: (
          (pCartRaw.columns.0 + SIMD3<Double>(pCartRaw[0][0], pCartRaw[1][0], pCartRaw[2][0])) * 0.5,
          (pCartRaw.columns.1 + SIMD3<Double>(pCartRaw[0][1], pCartRaw[1][1], pCartRaw[2][1])) * 0.5,
          (pCartRaw.columns.2 + SIMD3<Double>(pCartRaw[0][2], pCartRaw[1][2], pCartRaw[2][2])) * 0.5
        ))

        var pQ: double3x3 = double3x3()
        var pW: SIMD3<Double> = .zero
        pCart.EigenSystemSymmetric3x3(Q: &pQ, w: &pW)
        let rank: Int = (pW.x > 0.5 ? 1 : 0) + (pW.y > 0.5 ? 1 : 0) + (pW.z > 0.5 ? 1 : 0)
        specialAtoms.append((index: idx, pCart: pCart, rank: rank))
        forbiddenSum += (identityAxes - pCart)
      }
    }

    // All selected atoms sit on general positions: full 3D translation and rotation (symmetry-coupled)
    if specialAtoms.isEmpty
    {
      let rot: Bool = copies.count >= 2
      return TransformGizmoSymmetryConstraint(
        isNonP1: true,
        spaceGroupName: sgName,
        localAxes: defaultAxes,
        translateAllowed: (true, true, true),
        rotateAllowed: (rot, rot, rot)
      )
    }

    // Eigenvectors of forbiddenSum = sum(I - P_i) with eigenvalue ~0 span the exact intersection of Wyckoff subspaces
    let symForbidden: double3x3 = double3x3(columns: (
      (forbiddenSum.columns.0 + SIMD3<Double>(forbiddenSum[0][0], forbiddenSum[1][0], forbiddenSum[2][0])) * 0.5,
      (forbiddenSum.columns.1 + SIMD3<Double>(forbiddenSum[0][1], forbiddenSum[1][1], forbiddenSum[2][1])) * 0.5,
      (forbiddenSum.columns.2 + SIMD3<Double>(forbiddenSum[0][2], forbiddenSum[1][2], forbiddenSum[2][2])) * 0.5
    ))
    var qMat: double3x3 = double3x3()
    var eigVals: SIMD3<Double> = .zero
    symForbidden.EigenSystemSymmetric3x3(Q: &qMat, w: &eigVals)

    let eigArray: [Double] = [eigVals.x, eigVals.y, eigVals.z]
    var allowedDirs: [SIMD3<Double>] = []
    for k in 0..<3
    {
      if eigArray[k] < 0.02
      {
        allowedDirs.append(normalize(qMat[k]))
      }
    }

    var localAxes: double3x3 = defaultAxes
    var transAllowed: [Bool] = [false, false, false]

    switch allowedDirs.count
    {
    case 3:
      localAxes = defaultAxes
      transAllowed = [true, true, true]

    case 2:
      var normal: SIMD3<Double> = normalize(cross(allowedDirs[0], allowedDirs[1]))
      let forbiddenSlot: Int = Self.dominantCartesianSlot(for: normal)
      if normal[forbiddenSlot] < 0.0 { normal = -normal }

      let freeSlots: [Int] = [0, 1, 2].filter { $0 != forbiddenSlot }
      let s1: Int = freeSlots[0]
      let s2: Int = freeSlots[1]

      let e1: SIMD3<Double> = Self.cartesianUnitAxis(s1)
      let proj1: SIMD3<Double> = e1 - normal * dot(e1, normal)
      var u1: SIMD3<Double> = length(proj1) > 1e-4 ? normalize(proj1) : allowedDirs[0]
      if dot(u1, e1) < 0.0 { u1 = -u1 }
      var u2: SIMD3<Double> = normalize(cross(normal, u1))
      if dot(u2, Self.cartesianUnitAxis(s2)) < 0.0 { u2 = -u2 }

      var cols: [SIMD3<Double>] = [.zero, .zero, .zero]
      cols[s1] = u1
      cols[s2] = u2
      cols[forbiddenSlot] = normal
      localAxes = double3x3(columns: (cols[0], cols[1], cols[2]))
      transAllowed[s1] = true
      transAllowed[s2] = true
      transAllowed[forbiddenSlot] = false

    case 1:
      var u: SIMD3<Double> = normalize(allowedDirs[0])
      let allowedSlot: Int = Self.dominantCartesianSlot(for: u)
      if u[allowedSlot] < 0.0 { u = -u }

      let otherSlots: [Int] = [0, 1, 2].filter { $0 != allowedSlot }
      let eOther: SIMD3<Double> = Self.cartesianUnitAxis(otherSlots[0])
      let perp1: SIMD3<Double> = eOther - u * dot(eOther, u)
      let v1: SIMD3<Double> = length(perp1) > 1e-4 ? normalize(perp1) : normalize(cross(u, Self.cartesianUnitAxis(otherSlots[1])))
      let v2: SIMD3<Double> = normalize(cross(u, v1))

      var cols: [SIMD3<Double>] = [.zero, .zero, .zero]
      cols[allowedSlot] = u
      cols[otherSlots[0]] = v1
      cols[otherSlots[1]] = v2
      localAxes = double3x3(columns: (cols[0], cols[1], cols[2]))
      transAllowed[allowedSlot] = true

    default:
      localAxes = defaultAxes
      transAllowed = [false, false, false]
    }

    // Check which of the 3 localAxes preserve every special-position atom's Wyckoff site under rotation
    var rotAllowed: [Bool] = [false, false, false]
    if copies.count >= 2
    {
      for k in 0..<3
      {
        let rotAxis: SIMD3<Double> = normalize(localAxes[k])
        var preservesAll: Bool = true
        for spec in specialAtoms
        {
          let rel: SIMD3<Double> = copies[spec.index].localCart - centerLocal
          let onAxis: Bool = length(cross(rotAxis, rel)) < 1e-2
          let normalToMirror: Bool = (spec.rank == 2) && (length(spec.pCart * rotAxis) < 2e-2)
          if !onAxis && !normalToMirror
          {
            preservesAll = false
            break
          }
        }
        if preservesAll
        {
          let movesAny: Bool = copies.contains { length(cross(rotAxis, $0.localCart - centerLocal)) > 1e-2 }
          rotAllowed[k] = movesAny
        }
      }
    }

    return TransformGizmoSymmetryConstraint(
      isNonP1: true,
      spaceGroupName: sgName,
      localAxes: localAxes,
      translateAllowed: (transAllowed[0], transAllowed[1], transAllowed[2]),
      rotateAllowed: (rotAllowed[0], rotAllowed[1], rotAllowed[2])
    )
  }

  private func updateGizmoAtomWorldPosition(_ snapshot: TransformGizmoAtomSnapshot, to newDisplayWorldPos: SIMD3<Double>, in structure: Structure)
  {
    let newLocalCart: SIMD3<Double> = gizmoWorldToLocalCartesian(newDisplayWorldPos, in: structure)
    if structure.periodicDomain != nil
    {
      let deltaDisplayLocalCart: SIMD3<Double> = newLocalCart - snapshot.initialDisplayLocalCart
      let deltaDisplayFrac: SIMD3<Double> = structure.cell.convertToFractional(deltaDisplayLocalCart)
      let deltaAsymFracRaw: SIMD3<Double> = snapshot.invCopyRotFrac * deltaDisplayFrac
      let deltaAsymFrac: SIMD3<Double> = snapshot.isSpecialPosition
        ? (snapshot.asymFracProjector * deltaAsymFracRaw)
        : deltaAsymFracRaw
      let finalAsymFrac: SIMD3<Double> = snapshot.initialAsymFrac + deltaAsymFrac

      if structure.isFractional
      {
        snapshot.atom.position = fract(finalAsymFrac)
      }
      else
      {
        snapshot.atom.position = structure.cell.convertToCartesian(finalAsymFrac)
      }

      // Move every existing SKAtomCopy in place using its own matched Seitz rotation so
      // copy ordering, .duplicate flags, and live SKBondNode references stay 100% intact.
      for cs in snapshot.copySnapshots
      {
        let newCopyFrac: SIMD3<Double> = cs.initialCopyFrac + cs.opRotation * deltaAsymFrac
        cs.copy.position = structure.isFractional ? newCopyFrac : structure.cell.convertToCartesian(newCopyFrac)
      }
    }
    else
    {
      snapshot.atom.position = newLocalCart
      for cs in snapshot.copySnapshots
      {
        cs.copy.position = newLocalCart
      }
    }
  }

  private func gizmoSelectedAtoms(in structure: Structure) -> [SKAsymmetricAtom]
  {
    var seen: Set<ObjectIdentifier> = []
    return structure.atomTreeController.selectedTreeNodes
      .flatMap { $0.flattenedLeafNodes() }
      .map { $0.representedObject }
      .filter { seen.insert(ObjectIdentifier($0)).inserted }
  }

  func endBuilderTransform()
  {
    guard transformGizmoState.activeMode != nil else { return }
    transformGizmoState.activeMode = nil
    transformGizmoState.hoveredHandle = nil
    hideGizmoReadout()
    syncTransformGizmo()
  }

  private func primaryGizmoSelection() -> (structure: Structure, atoms: [SKAsymmetricAtom])?
  {
    guard let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode else { return nil }
    for obj in project.renderStructures
    {
      if let s: Structure = obj as? Structure, s.isVisible
      {
        if let builder, s !== builder.activeStructure { continue }
        let atoms: [SKAsymmetricAtom] = gizmoSelectedAtoms(in: s)
        if !atoms.isEmpty
        {
          return (s, atoms)
        }
      }
    }
    return nil
  }

  private func refreshBoundingBoxAndRenderer(for structure: Structure, rebuildBonds: Bool = false)
  {
    structure.reComputeBoundingBox()
    if rebuildBonds
    {
      structure.recomputeSelectionBodyFixedBasis(index: -1)
      structure.invalidatePolyhedraCache()
      structure.rebuildBackbone()
    }
    if let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode
    {
      project.renderCamera?.boundingBox = project.renderBoundingBox
      project.renderCamera?.updateClippingPlanes()
    }
    self.renderViewController.buildStructureUniforms()
    self.renderViewController.reloadBoundingBoxData()
    self.renderViewController.reloadRenderData()
    self.renderViewController.reloadRenderDataSelectedAtoms()
    syncTransformGizmo()
    self.renderViewController.redraw()
  }

  private func applyGizmoPositionsAndBonds(positions: [(atom: SKAsymmetricAtom, storedPos: SIMD3<Double>, copies: [(copy: SKAtomCopy, pos: SIMD3<Double>, type: SKAtomCopy.AtomCopyType)])],
                                           bonds: [SKBondNode],
                                           bondSelection: IndexSet,
                                           in structure: Structure)
  {
    let atoms: [SKAsymmetricAtom] = positions.map { $0.atom }
    for entry in positions
    {
      entry.atom.position = entry.storedPos
      for copyEntry in entry.copies
      {
        copyEntry.copy.position = copyEntry.pos
        copyEntry.copy.type = copyEntry.type
      }
    }
    structure.atomTreeController.tag()
    structure.bondSetController.replaceBonds(atoms: atoms, bonds: bonds)
    structure.bondSetController.selectedObjects = bondSelection
    structure.bondSetController.tag()

    self.invalidateIsosurface(cachedIsosurfaces: [structure])
    self.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [structure])
    refreshBoundingBoxAndRenderer(for: structure, rebuildBonds: true)

    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
    NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: windowController)
  }

  private func registerGizmoUndo(oldPositions: [(atom: SKAsymmetricAtom, storedPos: SIMD3<Double>, copies: [(copy: SKAtomCopy, pos: SIMD3<Double>, type: SKAtomCopy.AtomCopyType)])],
                                 newPositions: [(atom: SKAsymmetricAtom, storedPos: SIMD3<Double>, copies: [(copy: SKAtomCopy, pos: SIMD3<Double>, type: SKAtomCopy.AtomCopyType)])],
                                 oldBonds: [SKBondNode],
                                 oldBondSelection: IndexSet,
                                 newBonds: [SKBondNode],
                                 newBondSelection: IndexSet,
                                 in structure: Structure,
                                 actionName: String)
  {
    guard let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode else { return }
    project.undoManager.registerUndo(withTarget: self) { target in
      target.applyGizmoPositionsAndBonds(positions: oldPositions, bonds: oldBonds, bondSelection: oldBondSelection, in: structure)
      target.registerGizmoUndo(
        oldPositions: newPositions,
        newPositions: oldPositions,
        oldBonds: newBonds,
        oldBondSelection: newBondSelection,
        newBonds: oldBonds,
        newBondSelection: oldBondSelection,
        in: structure,
        actionName: actionName
      )
    }
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }
    project.isEdited = true
    windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }

  // MARK: - HUD Readout Badge

  private func showGizmoReadout(_ text: String, autoHideAfter delay: TimeInterval? = nil)
  {
    transformGizmoState.hudDismissWorkItem?.cancel()
    transformGizmoState.hudDismissWorkItem = nil

    if transformGizmoState.hudBadge == nil
    {
      let badge: NSVisualEffectView = NSVisualEffectView()
      badge.material = .hudWindow
      badge.blendingMode = .withinWindow
      badge.state = .active
      badge.wantsLayer = true
      badge.layer?.cornerRadius = 10
      badge.layer?.borderWidth = 0.75
      badge.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.65).cgColor
      badge.translatesAutoresizingMaskIntoConstraints = false

      let lbl: NSTextField = NSTextField(labelWithString: "")
      lbl.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
      lbl.textColor = .labelColor
      lbl.translatesAutoresizingMaskIntoConstraints = false
      badge.addSubview(lbl)
      self.view.addSubview(badge)

      NSLayoutConstraint.activate([
        badge.centerXAnchor.constraint(equalTo: self.view.centerXAnchor),
        badge.topAnchor.constraint(equalTo: self.view.topAnchor, constant: 10),
        lbl.topAnchor.constraint(equalTo: badge.topAnchor, constant: 5),
        lbl.bottomAnchor.constraint(equalTo: badge.bottomAnchor, constant: -5),
        lbl.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: 10),
        lbl.trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: -10)
      ])
      transformGizmoState.hudBadge = badge
      transformGizmoState.hudLabel = lbl
    }
    transformGizmoState.hudLabel?.stringValue = text
    transformGizmoState.hudBadge?.isHidden = false

    if let delay: TimeInterval = delay
    {
      let item: DispatchWorkItem = DispatchWorkItem { [weak self] in
        guard let self = self, self.transformGizmoState.activeHandle == nil else { return }
        self.transformGizmoState.hudBadge?.isHidden = true
      }
      transformGizmoState.hudDismissWorkItem = item
      DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
  }

  private func hideGizmoReadout()
  {
    transformGizmoState.hudDismissWorkItem?.cancel()
    transformGizmoState.hudDismissWorkItem = nil
    transformGizmoState.hudBadge?.isHidden = true
  }

  // MARK: - Sync, Keyboard & Context Menu Actions

  func gizmoSelectedAtomCount() -> Int
  {
    return primaryGizmoSelection()?.atoms.count ?? 0
  }

  func gizmoCanRotateSelection() -> Bool
  {
    guard let sel = primaryGizmoSelection(), sel.atoms.count >= 2 else { return false }
    let resolved = gizmoResolvedCopies(atoms: sel.atoms, in: sel.structure, consumePendingClick: false)
    let constraint = computeSymmetryConstraint(copies: resolved.copies, centerLocal: resolved.centerLocal, in: sel.structure)
    return constraint.rotateDOF > 0
  }

  @objc func toggleTransformGizmoTranslate(_ sender: Any?)
  {
    guard let sel = primaryGizmoSelection() else { return }
    if transformGizmoState.activeMode == .translate
    {
      transformGizmoState.activeMode = nil
      transformGizmoState.hoveredHandle = nil
      hideGizmoReadout()
      syncTransformGizmo()
      return
    }

    let resolved = gizmoResolvedCopies(atoms: sel.atoms, in: sel.structure, consumePendingClick: true)
    let constraint = computeSymmetryConstraint(copies: resolved.copies, centerLocal: resolved.centerLocal, in: sel.structure)
    transformGizmoState.activeMode = .translate
    transformGizmoState.hoveredHandle = nil
    syncTransformGizmo()

    if constraint.isNonP1 && constraint.translateDOF == 0
    {
      showGizmoReadout("Fixed Wyckoff site (\(constraint.spaceGroupName), 0 DOF) — Remove Symmetry for P1", autoHideAfter: 2.8)
    }
    else if constraint.isNonP1 && constraint.translateDOF < 3
    {
      showGizmoReadout("Wyckoff constrained (\(constraint.spaceGroupName), \(constraint.translateDOF) DOF)", autoHideAfter: 2.0)
    }
  }

  @objc func toggleTransformGizmoRotate(_ sender: Any?)
  {
    guard let sel = primaryGizmoSelection(), sel.atoms.count >= 2 else { return }
    if transformGizmoState.activeMode == .rotate
    {
      transformGizmoState.activeMode = nil
      transformGizmoState.hoveredHandle = nil
      hideGizmoReadout()
      syncTransformGizmo()
      return
    }

    let resolved = gizmoResolvedCopies(atoms: sel.atoms, in: sel.structure, consumePendingClick: true)
    let constraint = computeSymmetryConstraint(copies: resolved.copies, centerLocal: resolved.centerLocal, in: sel.structure)
    if constraint.rotateDOF == 0
    {
      showGizmoReadout("Rotation locked by \(constraint.spaceGroupName) symmetry — Remove Symmetry for P1", autoHideAfter: 2.8)
      return
    }

    transformGizmoState.activeMode = .rotate
    transformGizmoState.hoveredHandle = nil
    syncTransformGizmo()
  }

  @objc func toggleTransformGizmoBodyFrame(_ sender: Any?)
  {
    transformGizmoState.useBodyFrame.toggle()
    syncTransformGizmo()
  }

  func handleTransformGizmoKeyDown(_ event: NSEvent) -> Bool
  {
    let flags: NSEvent.ModifierFlags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    guard flags.isEmpty,
          transformGizmoState.activeHandle == nil,
          let ch: String = event.charactersIgnoringModifiers?.lowercased() else { return false }

    if ch == "t"
    {
      guard gizmoSelectedAtomCount() > 0 else { return false }
      toggleTransformGizmoTranslate(nil)
      return true
    }
    if ch == "r"
    {
      guard gizmoSelectedAtomCount() >= 2 else { return false }
      toggleTransformGizmoRotate(nil)
      return true
    }
    return false
  }

  func syncTransformGizmo()
  {
    guard let sel = primaryGizmoSelection() else
    {
      transformGizmoState.hasSelection = false
      transformGizmoState.canRotate = false
      transformGizmoState.activeMode = nil
      transformGizmoState.hoveredHandle = nil
      transformGizmoState.currentSpaceGroupLabel = nil
      transformGizmoState.anchorWorldPoint = nil
      transformGizmoState.anchoredAtomID = nil
      transformGizmoState.pendingSelectionClickRay = nil
      self.renderViewController.updateTransformGizmo(RKTransformGizmoState(isVisible: false))
      return
    }

    let s: Structure = sel.structure
    let atoms: [SKAsymmetricAtom] = sel.atoms
    let resolved = gizmoResolvedCopies(atoms: atoms, in: s, consumePendingClick: true)
    let constraint = computeSymmetryConstraint(copies: resolved.copies, centerLocal: resolved.centerLocal, in: s)

    transformGizmoState.hasSelection = true
    let canRotate: Bool = constraint.rotateDOF > 0
    transformGizmoState.canRotate = canRotate
    transformGizmoState.currentSpaceGroupLabel = constraint.isNonP1 ? constraint.spaceGroupName : nil

    if !canRotate && transformGizmoState.activeMode == .rotate
    {
      transformGizmoState.activeMode = nil
      transformGizmoState.hoveredHandle = nil
    }

    guard let mode: RKTransformGizmoMode = transformGizmoState.activeMode else
    {
      self.renderViewController.updateTransformGizmo(RKTransformGizmoState(isVisible: false))
      return
    }

    let center: SIMD3<Double> = resolved.centerWorld
    var maxExtent: Double = 0.0
    var maxVisR: Double = 0.35
    for copy in resolved.copies
    {
      let visR: Double = max(0.35, copy.atom.drawRadius * s.atomScaleFactor)
      maxVisR = max(maxVisR, visR)
      maxExtent = max(maxExtent, length(copy.worldPos - center) + visR)
    }
    // World-space scale in Å: clears large atoms (e.g. Zn) and multi-atom spans cleanly,
    // while scaling naturally with camera zoom in both orthographic and perspective modes.
    let worldScale: Double = min(max(2.0, max(maxExtent * 1.65, maxVisR + 1.5)), 10.0)
    transformGizmoState.worldScale = worldScale

    let structRot: double3x3 = double3x3(s.orientation)
    let worldAxes: double3x3 = double3x3(columns: (
      normalize(structRot * constraint.localAxes.columns.0),
      normalize(structRot * constraint.localAxes.columns.1),
      normalize(structRot * constraint.localAxes.columns.2)
    ))
    transformGizmoState.currentWorldAxes = worldAxes

    let allowed: (Bool, Bool, Bool) = (mode == .rotate) ? constraint.rotateAllowed : constraint.translateAllowed

    let state: RKTransformGizmoState = RKTransformGizmoState(
      isVisible: true,
      mode: mode,
      canRotate: canRotate,
      center: center,
      worldScale: worldScale,
      axes: worldAxes,
      allowAxisX: allowed.0,
      allowAxisY: allowed.1,
      allowAxisZ: allowed.2,
      hoveredHandle: transformGizmoState.hoveredHandle,
      activeHandle: transformGizmoState.activeHandle
    )
    self.renderViewController.updateTransformGizmo(state)
  }

  // MARK: - Mouse Event Handlers

  private func gizmoMetalPoint(from tabViewPoint: NSPoint) -> NSPoint
  {
    return self.renderViewController.view.convert(tabViewPoint, from: self.view)
  }

  func handleTransformGizmoMouseMoved(at tabViewPoint: NSPoint)
  {
    guard transformGizmoState.activeHandle == nil else { return }
    let mPt: NSPoint = gizmoMetalPoint(from: tabViewPoint)
    let hit: RKTransformGizmoHandle? = self.renderViewController.hitTestTransformGizmo(atMetalViewPoint: mPt)
    if hit != transformGizmoState.hoveredHandle
    {
      transformGizmoState.hoveredHandle = hit
      syncTransformGizmo()
    }
  }

  func handleTransformGizmoMouseDown(at tabViewPoint: NSPoint, event: NSEvent) -> Bool
  {
    let mods: NSEvent.ModifierFlags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    guard !mods.contains(.shift) && !mods.contains(.command) && !mods.contains(.option) else { return false }

    let mPt: NSPoint = gizmoMetalPoint(from: tabViewPoint)
    guard let handle: RKTransformGizmoHandle = self.renderViewController.hitTestTransformGizmo(atMetalViewPoint: mPt) else { return false }

    if handle.isCenterHub
    {
      if transformGizmoState.canRotate
      {
        transformGizmoState.activeMode = (transformGizmoState.activeMode == .translate) ? .rotate : .translate
      }
      transformGizmoState.activeHandle = .centerHub
      transformGizmoState.hoveredHandle = .centerHub
      syncTransformGizmo()
      return true
    }

    guard let sel = primaryGizmoSelection(),
          let ray = self.renderViewController.worldRay(forMetalViewPoint: mPt) else { return false }

    let s: Structure = sel.structure
    let selectedAtoms: [SKAsymmetricAtom] = sel.atoms
    let resolved = gizmoResolvedCopies(atoms: selectedAtoms, in: s, consumePendingClick: true)
    let constraint = computeSymmetryConstraint(copies: resolved.copies, centerLocal: resolved.centerLocal, in: s)

    let spaceGroup: SKSpacegroup? = (s.periodicDomain != nil && !s.periodicDomain!.spaceGroup.isP1) ? s.periodicDomain!.spaceGroup : nil
    let sgOps: [(rotation: double3x3, translation: SIMD3<Double>)] = spaceGroup?.symmetryOperationsFractional() ?? []
    let identity3: double3x3 = double3x3(diagonal: SIMD3<Double>(1, 1, 1))

    var snapshots: [TransformGizmoAtomSnapshot] = []
    snapshots.reserveCapacity(resolved.copies.count)
    for copy in resolved.copies
    {
      let initAsymFrac: SIMD3<Double> = (s.periodicDomain != nil) ? gizmoFractionalPosition(of: copy.atom, in: s) : .zero
      let fracProj: double3x3
      let isSpecial: Bool
      if let sg: SKSpacegroup = spaceGroup
      {
        let site = sg.siteSymmetryFractionalProjector(at: fract(initAsymFrac))
        fracProj = site.projector
        isSpecial = site.stabilizerOrder > 1
      }
      else
      {
        fracProj = identity3
        isSpecial = false
      }

      // Match each existing SKAtomCopy to its generating Seitz operation so in-place drag updates
      // preserve copy ordering, .duplicate flags, and existing SKBondNode object references.
      var copySnaps: [TransformGizmoCopySnapshot] = []
      copySnaps.reserveCapacity(copy.atom.copies.count)
      let wrappedAsymFrac: SIMD3<Double> = fract(initAsymFrac)
      for existingCopy in copy.atom.copies
      {
        let copyFrac: SIMD3<Double>
        if s.periodicDomain != nil
        {
          copyFrac = s.isFractional ? existingCopy.position : s.cell.convertToFractional(existingCopy.position)
        }
        else
        {
          copyFrac = .zero
        }

        var matchedRot: double3x3 = identity3
        if !sgOps.isEmpty
        {
          let targetFrac: SIMD3<Double> = fract(copyFrac)
          var bestErr: Double = Double.greatestFiniteMagnitude
          for op in sgOps
          {
            let mapped: SIMD3<Double> = fract(op.rotation * wrappedAsymFrac + op.translation)
            var diff: SIMD3<Double> = mapped - targetFrac
            diff -= round(diff)
            let err: Double = max(abs(diff.x), max(abs(diff.y), abs(diff.z)))
            if err < bestErr
            {
              bestErr = err
              matchedRot = op.rotation
              if err < 1e-4 { break }
            }
          }
        }

        copySnaps.append(TransformGizmoCopySnapshot(
          copy: existingCopy,
          initialStoredPos: existingCopy.position,
          initialType: existingCopy.type,
          initialCopyFrac: copyFrac,
          opRotation: matchedRot
        ))
      }

      snapshots.append(TransformGizmoAtomSnapshot(
        atom: copy.atom,
        storedPos: copy.atom.position,
        initialAsymFrac: initAsymFrac,
        initialDisplayLocalCart: copy.localCart,
        initialDisplayWorldPos: copy.worldPos,
        invCopyRotFrac: copy.copyRotFrac.inverse,
        asymFracProjector: fracProj,
        isSpecialPosition: isSpecial,
        copySnapshots: copySnaps
      ))
    }

    let center: SIMD3<Double> = resolved.centerWorld
    let structRot: double3x3 = double3x3(s.orientation)
    let worldAxes: double3x3 = double3x3(columns: (
      normalize(structRot * constraint.localAxes.columns.0),
      normalize(structRot * constraint.localAxes.columns.1),
      normalize(structRot * constraint.localAxes.columns.2)
    ))
    let axis: SIMD3<Double> = normalize(worldAxes[handle.axisIndex])

    let oldBonds: [SKBondNode] = s.bondSetController.bonds.filter {
      selectedAtoms.contains($0.atom1.asymmetricParentAtom) || selectedAtoms.contains($0.atom2.asymmetricParentAtom)
    }

    transformGizmoState.activeHandle = handle
    transformGizmoState.dragStructure = s
    transformGizmoState.dragCenter = center
    transformGizmoState.dragAxis = axis
    transformGizmoState.dragWorldAxes = worldAxes
    transformGizmoState.dragSpaceGroupLabel = constraint.isNonP1 ? constraint.spaceGroupName : nil
    transformGizmoState.initialAtomSnapshots = snapshots
    transformGizmoState.oldBonds = oldBonds
    transformGizmoState.oldBondSelection = s.bondSetController.selectedObjects

    if handle.isRotation
    {
      let uRef: SIMD3<Double> = normalize(worldAxes[(handle.axisIndex + 1) % 3])
      let vRef: SIMD3<Double> = normalize(worldAxes[(handle.axisIndex + 2) % 3])
      let ringRadius: Double = transformGizmoState.worldScale * 0.72
      if abs(dot(ray.direction, axis)) > 0.22,
         let hit: SIMD3<Double> = gizmoIntersectPlane(rayOrigin: ray.origin, rayDir: ray.direction, planePoint: center, planeNormal: axis)
      {
        transformGizmoState.useTangentRotationDrag = false
        let v: SIMD3<Double> = hit - center
        transformGizmoState.startAngle = atan2(dot(v, vRef), dot(v, uRef))
      }
      else
      {
        // Ring is viewed nearly edge-on: project cursor motion onto the ring tangent in the view plane
        transformGizmoState.useTangentRotationDrag = true
        let grabPoint: SIMD3<Double> = MetalTransformGizmoShader.closestPointOnRing(
          rayOrigin: ray.origin,
          rayDirection: ray.direction,
          center: center,
          uAxis: uRef,
          vAxis: vRef,
          radius: ringRadius
        )
        let radial: SIMD3<Double> = grabPoint - center
        let rawTangent: SIMD3<Double> = cross(axis, radial)
        let tangent: SIMD3<Double> = length(rawTangent) > 1e-6 ? normalize(rawTangent) : uRef
        transformGizmoState.rotationGrabPoint = grabPoint
        transformGizmoState.rotationTangent = tangent
        transformGizmoState.rotationViewNormal = normalize(ray.direction)
        transformGizmoState.rotationRingRadius = max(0.5, ringRadius)
      }
    }
    else
    {
      transformGizmoState.useTangentRotationDrag = false
      transformGizmoState.startAxisScalar = gizmoClosestAxisScalar(rayOrigin: ray.origin, rayDir: ray.direction, lineOrigin: center, lineDir: axis)
    }

    syncTransformGizmo()
    return true
  }

  func handleTransformGizmoMouseDragged(at tabViewPoint: NSPoint, event: NSEvent) -> Bool
  {
    guard let handle: RKTransformGizmoHandle = transformGizmoState.activeHandle else { return false }
    if handle.isCenterHub { return true }
    guard let s: Structure = transformGizmoState.dragStructure else { return false }

    let mPt: NSPoint = gizmoMetalPoint(from: tabViewPoint)
    guard let ray = self.renderViewController.worldRay(forMetalViewPoint: mPt) else { return true }

    let snap: Bool = event.modifierFlags.contains(.shift)
    let center: SIMD3<Double> = transformGizmoState.dragCenter
    let axis: SIMD3<Double> = transformGizmoState.dragAxis
    let sgSuffix: String = transformGizmoState.dragSpaceGroupLabel.map { "  (\($0))" } ?? ""

    if handle.isRotation
    {
      var deltaRad: Double = 0.0
      if transformGizmoState.useTangentRotationDrag
      {
        guard let hit: SIMD3<Double> = gizmoIntersectPlane(
          rayOrigin: ray.origin,
          rayDir: ray.direction,
          planePoint: transformGizmoState.rotationGrabPoint,
          planeNormal: transformGizmoState.rotationViewNormal
        ) else { return true }
        let linearDelta: Double = dot(hit - transformGizmoState.rotationGrabPoint, transformGizmoState.rotationTangent)
        deltaRad = linearDelta / transformGizmoState.rotationRingRadius
      }
      else
      {
        guard let hit: SIMD3<Double> = gizmoIntersectPlane(rayOrigin: ray.origin, rayDir: ray.direction, planePoint: center, planeNormal: axis) else { return true }
        let uRef: SIMD3<Double> = normalize(transformGizmoState.dragWorldAxes[(handle.axisIndex + 1) % 3])
        let vRef: SIMD3<Double> = normalize(transformGizmoState.dragWorldAxes[(handle.axisIndex + 2) % 3])
        let v: SIMD3<Double> = hit - center
        deltaRad = atan2(dot(v, vRef), dot(v, uRef)) - transformGizmoState.startAngle
      }
      var deltaDeg: Double = deltaRad * 180.0 / .pi
      if snap { deltaDeg = round(deltaDeg / 5.0) * 5.0; deltaRad = deltaDeg * .pi / 180.0 }
      let q: simd_quatd = simd_quatd(angle: deltaRad, axis: axis)
      for snapshot in transformGizmoState.initialAtomSnapshots
      {
        updateGizmoAtomWorldPosition(snapshot, to: center + q.act(snapshot.initialDisplayWorldPos - center), in: s)
      }
      transformGizmoState.anchorWorldPoint = center
      showGizmoReadout(String(format: "Rotate %@: %+.1f°%@", handle.axisLabel, deltaDeg, sgSuffix))
    }
    else
    {
      let scalar: Double = gizmoClosestAxisScalar(rayOrigin: ray.origin, rayDir: ray.direction, lineOrigin: center, lineDir: axis)
      var dist: Double = scalar - transformGizmoState.startAxisScalar
      if snap { dist = round(dist * 10.0) / 10.0 }
      let shift: SIMD3<Double> = axis * dist
      for snapshot in transformGizmoState.initialAtomSnapshots
      {
        updateGizmoAtomWorldPosition(snapshot, to: snapshot.initialDisplayWorldPos + shift, in: s)
      }
      transformGizmoState.anchorWorldPoint = center + shift
      showGizmoReadout(String(format: "Translate %@: %+.2f Å%@", handle.axisLabel, dist, sgSuffix))
    }

    refreshBoundingBoxAndRenderer(for: s, rebuildBonds: false)
    return true
  }

  func handleTransformGizmoMouseUp() -> Bool
  {
    guard let handle: RKTransformGizmoHandle = transformGizmoState.activeHandle else { return false }
    if handle.isCenterHub
    {
      transformGizmoState.activeHandle = nil
      syncTransformGizmo()
      return true
    }

    if let s: Structure = transformGizmoState.dragStructure, !transformGizmoState.initialAtomSnapshots.isEmpty
    {
      let atoms: [SKAsymmetricAtom] = transformGizmoState.initialAtomSnapshots.map { $0.atom }

      // Wrap copy positions cleanly back into the primary unit cell before recomputing bonds
      if s.periodicDomain != nil
      {
        for snapshot in transformGizmoState.initialAtomSnapshots
        {
          for cs in snapshot.copySnapshots
          {
            if s.isFractional
            {
              cs.copy.position = fract(cs.copy.position)
            }
            else
            {
              let wrappedFrac: SIMD3<Double> = fract(s.cell.convertToFractional(cs.copy.position))
              cs.copy.position = s.cell.convertToCartesian(wrappedFrac)
            }
          }
        }
      }

      let newBonds: [SKBondNode] = s.bonds(subset: atoms)
      let newBondSelection: IndexSet = s.bondSetController.selectedAsymmetricBonds(atoms: atoms, bonds: newBonds)
      s.atomTreeController.tag()
      s.bondSetController.replaceBonds(atoms: atoms, bonds: newBonds)
      s.bondSetController.selectedObjects = newBondSelection
      s.bondSetController.tag()

      let oldPositions = transformGizmoState.initialAtomSnapshots.map { snap in
        (
          atom: snap.atom,
          storedPos: snap.storedPos,
          copies: snap.copySnapshots.map { (copy: $0.copy, pos: $0.initialStoredPos, type: $0.initialType) }
        )
      }
      let newPositions = transformGizmoState.initialAtomSnapshots.map { snap in
        (
          atom: snap.atom,
          storedPos: snap.atom.position,
          copies: snap.copySnapshots.map { (copy: $0.copy, pos: $0.copy.position, type: $0.copy.type) }
        )
      }

      self.invalidateIsosurface(cachedIsosurfaces: [s])
      self.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [s])

      registerGizmoUndo(
        oldPositions: oldPositions,
        newPositions: newPositions,
        oldBonds: transformGizmoState.oldBonds,
        oldBondSelection: transformGizmoState.oldBondSelection,
        newBonds: newBonds,
        newBondSelection: newBondSelection,
        in: s,
        actionName: handle.isRotation ? "Rotate Selection" : "Translate Selection"
      )
      refreshBoundingBoxAndRenderer(for: s, rebuildBonds: true)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: s)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: s)
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.SpaceGroupShouldReloadNotification), object: windowController)
    }

    transformGizmoState.activeHandle = nil
    transformGizmoState.dragStructure = nil
    transformGizmoState.dragSpaceGroupLabel = nil
    transformGizmoState.initialAtomSnapshots = []
    transformGizmoState.oldBonds = []
    transformGizmoState.oldBondSelection = IndexSet()
    hideGizmoReadout()
    syncTransformGizmo()
    return true
  }

  private func gizmoIntersectPlane(rayOrigin: SIMD3<Double>, rayDir: SIMD3<Double>, planePoint: SIMD3<Double>, planeNormal: SIMD3<Double>) -> SIMD3<Double>?
  {
    let denom: Double = dot(rayDir, planeNormal)
    guard abs(denom) > 1e-5 else { return nil }
    let t: Double = dot(planePoint - rayOrigin, planeNormal) / denom
    return rayOrigin + rayDir * t
  }

  private func gizmoClosestAxisScalar(rayOrigin: SIMD3<Double>, rayDir: SIMD3<Double>, lineOrigin: SIMD3<Double>, lineDir: SIMD3<Double>) -> Double
  {
    let w0: SIMD3<Double> = lineOrigin - rayOrigin
    let b: Double = dot(lineDir, rayDir)
    let d: Double = dot(lineDir, w0)
    let e: Double = dot(rayDir, w0)
    let denom: Double = 1.0 - b * b
    if abs(denom) < 1e-6 { return 0.0 }
    return (b * e - d) / denom
  }
}
