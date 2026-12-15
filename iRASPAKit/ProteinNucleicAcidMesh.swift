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

import Foundation
import simd
import SymmetryKit
import RenderKit

public struct ProteinNucleicAcidMeshBuilder
{
  /// Builds nucleic-acid base geometry (slabs/bricks, split-colored ladder rungs, filled ring planes,
  /// ring outlines, or stubs) with per-residue and per-strand draw ranges for full visibility,
  /// color-override, and 3D picking parity with proteins.
  public static func appendRingAndLadderMeshes(mesh: inout RKRibbonMesh,
                                               geometry: DNANucleotideGeometry,
                                               basePairs: [DNANucleotideBasePair],
                                               contentShift: SIMD3<Double>,
                                               radius: Double,
                                               parameters: ProteinRibbonMeshParameters)
  {
    let baseStyle: NucleicAcidBaseStyle = parameters.nucleicAcidBaseStyle
    guard baseStyle != .none else { return }

    let ringHalfThickness: Double = max(parameters.nucleicAcidRingWidth, 0.01) * radius * 0.5
    let ladderRadius: Double = max(parameters.nucleicAcidLadderRadius, 0.01) * radius
    let cylinderSegments: Int = max(parameters.nucleicAcidLadderSegments, 6)
    let backboneColor: Float = SKNucleotideBase.vertexStructureTypeCode(.unknown, backbone: true)

    // Map each residue index -> its Watson-Crick partner index (for split-colored half-rungs).
    var partnerByResidueIndex: [Int: Int] = [:]
    for pair in basePairs
    {
      guard pair.residueGeometryIndexA >= 0, pair.residueGeometryIndexB >= 0,
            pair.residueGeometryIndexA < geometry.residues.count,
            pair.residueGeometryIndexB < geometry.residues.count else { continue }
      partnerByResidueIndex[pair.residueGeometryIndexA] = pair.residueGeometryIndexB
      partnerByResidueIndex[pair.residueGeometryIndexB] = pair.residueGeometryIndexA
    }

    var auxiliaryVertices: [RKVertex] = []
    var auxiliaryIndices: [UInt32] = []
    auxiliaryVertices.reserveCapacity(geometry.residues.count * 64)
    auxiliaryIndices.reserveCapacity(geometry.residues.count * 128)

    struct PendingRange
    {
      let localStart: Int
      let count: Int
      let tag: Int
    }
    var residuePendingRanges: [PendingRange] = []
    var chainPendingRanges: [PendingRange] = []

    var currentChainID: Character? = nil
    var currentChainStart: Int = 0
    var currentChainVertexStart: Int = 0
    var currentChainFirstTag: Int = -1
    let baseResidueIndexOffset: Int = mesh.residueDrawRanges.count
    let baseSegmentIndexOffset: Int = mesh.segmentDrawRanges.count

    func flushChainRange()
    {
      let count: Int = auxiliaryIndices.count - currentChainStart
      if currentChainID != nil && count > 0
      {
        let segmentPickIndex: Float = Float(baseSegmentIndexOffset + chainPendingRanges.count)
        for vertexIndex in currentChainVertexStart..<auxiliaryVertices.count
        {
          auxiliaryVertices[vertexIndex].normal.w = segmentPickIndex
        }
        chainPendingRanges.append(PendingRange(localStart: currentChainStart, count: count, tag: currentChainFirstTag))
      }
    }

    for (residueIndex, residue) in geometry.residues.enumerated()
    {
      if currentChainID != residue.chainIdentifier
      {
        flushChainRange()
        currentChainID = residue.chainIdentifier
        currentChainStart = auxiliaryIndices.count
        currentChainVertexStart = auxiliaryVertices.count
        currentChainFirstTag = residue.centerAtomTag
      }
      else if currentChainFirstTag < 0 && residue.centerAtomTag >= 0
      {
        currentChainFirstTag = residue.centerAtomTag
      }

      let localIndexStart: Int = auxiliaryIndices.count
      let localVertexStart: Int = auxiliaryVertices.count
      let pickIndex: Int = baseResidueIndexOffset + residuePendingRanges.count
      let baseColor: Float = SKNucleotideBase.vertexStructureTypeCode(residue.baseKind)
      let backbonePos: SIMD3<Double>? = residue.backboneConnectorPosition(traceMode: parameters.nucleicAcidTraceMode, contentShift: contentShift)
      let c1Pos: SIMD3<Double>? = residue.c1PrimePosition(contentShift: contentShift)
      let baseAnchorPos: SIMD3<Double>? = residue.baseAnchorPosition(contentShift: contentShift)
      let ringPoints: [SIMD3<Double>] = residue.baseRingPositions(contentShift: contentShift)
      let ribosePoints: [SIMD3<Double>] = residue.riboseRingPositions(contentShift: contentShift)

      switch baseStyle
      {
      case .slabs:
        appendBaseSlab(vertices: &auxiliaryVertices,
                       indices: &auxiliaryIndices,
                       residue: residue,
                       backbonePos: backbonePos,
                       c1Pos: c1Pos,
                       baseAnchorPos: baseAnchorPos,
                       ringPoints: ringPoints,
                       halfThickness: max(ringHalfThickness * 3.8, 0.20 * radius),
                       stemRadius: ladderRadius * 0.85,
                       cylinderSegments: cylinderSegments,
                       residuePickIndex: pickIndex,
                       baseColor: baseColor,
                       backboneColor: backboneColor)

      case .ladder:
        appendLadderHalfOrStub(vertices: &auxiliaryVertices,
                               indices: &auxiliaryIndices,
                               residueIndex: residueIndex,
                               residue: residue,
                               geometry: geometry,
                               partnerByResidueIndex: partnerByResidueIndex,
                               backbonePos: backbonePos,
                               c1Pos: c1Pos,
                               baseAnchorPos: baseAnchorPos,
                               ringPoints: ringPoints,
                               contentShift: contentShift,
                               ladderRadius: ladderRadius,
                               segments: cylinderSegments,
                               residuePickIndex: pickIndex,
                               baseColor: baseColor,
                               backboneColor: backboneColor)

      case .filledRingsAndLadder:
        if ribosePoints.count >= 3
        {
          appendFilledRingPlane(vertices: &auxiliaryVertices,
                                indices: &auxiliaryIndices,
                                ringPoints: ribosePoints,
                                halfThickness: ringHalfThickness,
                                residuePickIndex: pickIndex,
                                structureType: backboneColor)
        }
        if ringPoints.count >= 3
        {
          appendFilledRingPlane(vertices: &auxiliaryVertices,
                                indices: &auxiliaryIndices,
                                ringPoints: ringPoints,
                                halfThickness: ringHalfThickness,
                                residuePickIndex: pickIndex,
                                structureType: baseColor)
        }
        appendLadderHalfOrStub(vertices: &auxiliaryVertices,
                               indices: &auxiliaryIndices,
                               residueIndex: residueIndex,
                               residue: residue,
                               geometry: geometry,
                               partnerByResidueIndex: partnerByResidueIndex,
                               backbonePos: backbonePos,
                               c1Pos: c1Pos,
                               baseAnchorPos: baseAnchorPos,
                               ringPoints: ringPoints,
                               contentShift: contentShift,
                               ladderRadius: ladderRadius,
                               segments: cylinderSegments,
                               residuePickIndex: pickIndex,
                               baseColor: baseColor,
                               backboneColor: backboneColor)

      case .filledRings:
        if ribosePoints.count >= 3
        {
          appendFilledRingPlane(vertices: &auxiliaryVertices,
                                indices: &auxiliaryIndices,
                                ringPoints: ribosePoints,
                                halfThickness: ringHalfThickness,
                                residuePickIndex: pickIndex,
                                structureType: backboneColor)
        }
        if ringPoints.count >= 3
        {
          appendFilledRingPlane(vertices: &auxiliaryVertices,
                                indices: &auxiliaryIndices,
                                ringPoints: ringPoints,
                                halfThickness: ringHalfThickness,
                                residuePickIndex: pickIndex,
                                structureType: baseColor)
        }
        if let startPos: SIMD3<Double> = backbonePos, let c1: SIMD3<Double> = c1Pos
        {
          appendCylinder(vertices: &auxiliaryVertices,
                         indices: &auxiliaryIndices,
                         start: startPos,
                         end: c1,
                         cylinderRadius: ladderRadius * 0.75,
                         segments: cylinderSegments,
                         residuePickIndex: pickIndex,
                         structureType: backboneColor,
                         capped: true)
        }
        if let c1: SIMD3<Double> = c1Pos, let anchor: SIMD3<Double> = baseAnchorPos
        {
          appendCylinder(vertices: &auxiliaryVertices,
                         indices: &auxiliaryIndices,
                         start: c1,
                         end: anchor,
                         cylinderRadius: ladderRadius * 0.85,
                         segments: cylinderSegments,
                         residuePickIndex: pickIndex,
                         structureType: baseColor,
                         capped: true)
        }

      case .ringOutlines:
        let outlineRadius: Double = max(ladderRadius * 0.8, 0.08 * radius)
        if let startPos: SIMD3<Double> = backbonePos, let c1: SIMD3<Double> = c1Pos
        {
          appendCylinder(vertices: &auxiliaryVertices,
                         indices: &auxiliaryIndices,
                         start: startPos,
                         end: c1,
                         cylinderRadius: outlineRadius,
                         segments: cylinderSegments,
                         residuePickIndex: pickIndex,
                         structureType: backboneColor,
                         capped: true)
        }
        if ribosePoints.count >= 3
        {
          appendRingOutline(vertices: &auxiliaryVertices,
                            indices: &auxiliaryIndices,
                            ringPoints: ribosePoints,
                            tubeRadius: outlineRadius,
                            segments: cylinderSegments,
                            residuePickIndex: pickIndex,
                            structureType: backboneColor)
        }
        if let c1: SIMD3<Double> = c1Pos, let anchor: SIMD3<Double> = baseAnchorPos
        {
          appendCylinder(vertices: &auxiliaryVertices,
                         indices: &auxiliaryIndices,
                         start: c1,
                         end: anchor,
                         cylinderRadius: outlineRadius,
                         segments: cylinderSegments,
                         residuePickIndex: pickIndex,
                         structureType: baseColor,
                         capped: true)
        }
        if ringPoints.count >= 3
        {
          appendRingOutline(vertices: &auxiliaryVertices,
                            indices: &auxiliaryIndices,
                            ringPoints: ringPoints,
                            tubeRadius: outlineRadius,
                            segments: cylinderSegments,
                            residuePickIndex: pickIndex,
                            structureType: baseColor)
          // Purine 9-ring has a fused C4–C5 shared bond (indices 1 and 6 in N9,C4,N3,C2,N1,C6,C5,N7,C8).
          if (residue.baseKind == .adenine || residue.baseKind == .guanine) && ringPoints.count >= 7
          {
            appendCylinder(vertices: &auxiliaryVertices,
                           indices: &auxiliaryIndices,
                           start: ringPoints[1],
                           end: ringPoints[6],
                           cylinderRadius: outlineRadius,
                           segments: cylinderSegments,
                           residuePickIndex: pickIndex,
                           structureType: baseColor,
                           capped: true)
          }
        }

      case .stubs:
        appendBaseStub(vertices: &auxiliaryVertices,
                       indices: &auxiliaryIndices,
                       residue: residue,
                       backbonePos: backbonePos,
                       c1Pos: c1Pos,
                       baseAnchorPos: baseAnchorPos,
                       ringPoints: ringPoints,
                       stubRadius: ladderRadius * 1.35,
                       segments: cylinderSegments,
                       residuePickIndex: pickIndex,
                       baseColor: baseColor,
                       backboneColor: backboneColor)

      case .none:
        break
      }

      let count: Int = auxiliaryIndices.count - localIndexStart
      if count > 0
      {
        let residuePickFloat: Float = Float(baseResidueIndexOffset + residuePendingRanges.count)
        for vertexIndex in localVertexStart..<auxiliaryVertices.count
        {
          auxiliaryVertices[vertexIndex].pad.y = residuePickFloat
        }
        residuePendingRanges.append(PendingRange(localStart: localIndexStart, count: count, tag: residue.centerAtomTag))
      }
    }

    flushChainRange()

    guard !auxiliaryIndices.isEmpty else { return }
    let indexStart: Int = mesh.indices.count
    let vertexBase: UInt32 = UInt32(mesh.vertices.count)
    mesh.vertices.append(contentsOf: auxiliaryVertices)
    mesh.indices.reserveCapacity(mesh.indices.count + auxiliaryIndices.count)
    for localIndex in auxiliaryIndices
    {
      mesh.indices.append(vertexBase &+ localIndex)
    }

    mesh.chainDrawRanges.append(RKRibbonChainDrawRange(indexStart: indexStart,
                                                       indexCount: mesh.indices.count - indexStart))
    mesh.chainSplineSampleCounts.append(1)

    for pending in residuePendingRanges
    {
      mesh.residueDrawRanges.append(RKRibbonChainDrawRange(indexStart: indexStart + pending.localStart,
                                                           indexCount: pending.count))
      mesh.residueAlphaCarbonTags.append(pending.tag)
    }
    for pending in chainPendingRanges
    {
      mesh.segmentDrawRanges.append(RKRibbonChainDrawRange(indexStart: indexStart + pending.localStart,
                                                           indexCount: pending.count))
      mesh.segmentAlphaCarbonTags.append(pending.tag)
    }
  }

  // MARK: - Slabs / Bricks (ChimeraX / Mol* / NDB style)

  private static func appendBaseSlab(vertices: inout [RKVertex],
                                     indices: inout [UInt32],
                                     residue: DNANucleotideResidueGeometry,
                                     backbonePos: SIMD3<Double>?,
                                     c1Pos: SIMD3<Double>?,
                                     baseAnchorPos: SIMD3<Double>?,
                                     ringPoints: [SIMD3<Double>],
                                     halfThickness: Double,
                                     stemRadius: Double,
                                     cylinderSegments: Int,
                                     residuePickIndex: Int,
                                     baseColor: Float,
                                     backboneColor: Float)
  {
    let isPurine: Bool = (residue.baseKind == .adenine || residue.baseKind == .guanine)
    let stemStart: SIMD3<Double>? = backbonePos ?? c1Pos

    guard let plane: (center: SIMD3<Double>, normal: SIMD3<Double>) = ringPlane(ringPoints: ringPoints) else
    {
      // Fallback for coarse structures without base ring atoms: render a clean stub.
      appendBaseStub(vertices: &vertices,
                     indices: &indices,
                     residue: residue,
                     backbonePos: backbonePos,
                     c1Pos: c1Pos,
                     baseAnchorPos: baseAnchorPos,
                     ringPoints: ringPoints,
                     stubRadius: stemRadius * 1.4,
                     segments: cylinderSegments,
                     residuePickIndex: residuePickIndex,
                     baseColor: baseColor,
                     backboneColor: backboneColor)
      return
    }

    let anchor: SIMD3<Double> = baseAnchorPos ?? ringPoints[0]
    let normal: SIMD3<Double> = plane.normal
    let rawForward: SIMD3<Double> = plane.center - anchor
    let projectedForward: SIMD3<Double> = rawForward - normal * dot(rawForward, normal)
    let fallbackAxis: SIMD3<Double> = ringPoints.count >= 2
      ? safeNormalize((ringPoints[1] - ringPoints[0]) - normal * dot(ringPoints[1] - ringPoints[0], normal),
                      fallback: SIMD3<Double>(1.0, 0.0, 0.0))
      : SIMD3<Double>(1.0, 0.0, 0.0)
    let longAxis: SIMD3<Double> = safeNormalize(projectedForward, fallback: fallbackAxis)
    let widthAxis: SIMD3<Double> = safeNormalize(cross(normal, longAxis), fallback: SIMD3<Double>(0.0, 1.0, 0.0))

    // Fit box extents tightly to the actual ring atoms with a clean visual margin.
    var minLong: Double = Double.greatestFiniteMagnitude
    var maxLong: Double = -Double.greatestFiniteMagnitude
    var minWidth: Double = Double.greatestFiniteMagnitude
    var maxWidth: Double = -Double.greatestFiniteMagnitude
    for p in ringPoints
    {
      let rel: SIMD3<Double> = p - anchor
      let l: Double = dot(rel, longAxis)
      let w: Double = dot(rel, widthAxis)
      minLong = min(minLong, l)
      maxLong = max(maxLong, l)
      minWidth = min(minWidth, w)
      maxWidth = max(maxWidth, w)
    }

    let margin: Double = 0.30
    let targetMinLong: Double = min(minLong - margin * 0.5, -0.15)
    let targetMaxLong: Double = max(maxLong + margin, isPurine ? 4.1 : 2.75)
    let halfW: Double = max(max(abs(minWidth), abs(maxWidth)) + margin, isPurine ? 1.50 : 1.25)
    let centerWidth: Double = 0.5 * (minWidth + maxWidth)

    let slabCenter: SIMD3<Double> = anchor
      + longAxis * (0.5 * (targetMinLong + targetMaxLong))
      + widthAxis * centerWidth
    let halfLength: Double = 0.5 * (targetMaxLong - targetMinLong)

    // Anchor stem from ribbon backbone (through C1' if present) into the slab's anchor edge.
    let slabAnchorPoint: SIMD3<Double> = anchor + longAxis * (targetMinLong + 0.1) + widthAxis * centerWidth
    if let startPos: SIMD3<Double> = stemStart
    {
      if let c1: SIMD3<Double> = c1Pos, length_squared(c1 - startPos) > 0.04
      {
        appendCylinder(vertices: &vertices,
                       indices: &indices,
                       start: startPos,
                       end: c1,
                       cylinderRadius: stemRadius,
                       segments: cylinderSegments,
                       residuePickIndex: residuePickIndex,
                       structureType: backboneColor,
                       capped: true)
        appendCylinder(vertices: &vertices,
                       indices: &indices,
                       start: c1,
                       end: slabAnchorPoint,
                       cylinderRadius: stemRadius,
                       segments: cylinderSegments,
                       residuePickIndex: residuePickIndex,
                       structureType: baseColor,
                       capped: true)
      }
      else
      {
        appendCylinder(vertices: &vertices,
                       indices: &indices,
                       start: startPos,
                       end: slabAnchorPoint,
                       cylinderRadius: stemRadius,
                       segments: cylinderSegments,
                       residuePickIndex: residuePickIndex,
                       structureType: baseColor,
                       capped: true)
      }
    }

    appendOrientedBox(vertices: &vertices,
                      indices: &indices,
                      center: slabCenter,
                      axisX: longAxis,
                      axisY: widthAxis,
                      axisZ: normal,
                      halfX: halfLength,
                      halfY: halfW,
                      halfZ: halfThickness,
                      residuePickIndex: residuePickIndex,
                      structureType: baseColor)
  }

  // MARK: - Split-Colored Ladder Half-Rung or Unpaired Stub

  private static func appendLadderHalfOrStub(vertices: inout [RKVertex],
                                             indices: inout [UInt32],
                                             residueIndex: Int,
                                             residue: DNANucleotideResidueGeometry,
                                             geometry: DNANucleotideGeometry,
                                             partnerByResidueIndex: [Int: Int],
                                             backbonePos: SIMD3<Double>?,
                                             c1Pos: SIMD3<Double>?,
                                             baseAnchorPos: SIMD3<Double>?,
                                             ringPoints: [SIMD3<Double>],
                                             contentShift: SIMD3<Double>,
                                             ladderRadius: Double,
                                             segments: Int,
                                             residuePickIndex: Int,
                                             baseColor: Float,
                                             backboneColor: Float)
  {
    let stemStart: SIMD3<Double>? = backbonePos ?? c1Pos

    if let anchor: SIMD3<Double> = baseAnchorPos
    {
      if let startPos: SIMD3<Double> = stemStart
      {
        if let c1: SIMD3<Double> = c1Pos, length_squared(c1 - startPos) > 0.04
        {
          appendCylinder(vertices: &vertices,
                         indices: &indices,
                         start: startPos,
                         end: c1,
                         cylinderRadius: ladderRadius * 0.85,
                         segments: segments,
                         residuePickIndex: residuePickIndex,
                         structureType: backboneColor,
                         capped: true)
          appendCylinder(vertices: &vertices,
                         indices: &indices,
                         start: c1,
                         end: anchor,
                         cylinderRadius: ladderRadius,
                         segments: segments,
                         residuePickIndex: residuePickIndex,
                         structureType: baseColor,
                         capped: true)
        }
        else
        {
          appendCylinder(vertices: &vertices,
                         indices: &indices,
                         start: startPos,
                         end: anchor,
                         cylinderRadius: ladderRadius,
                         segments: segments,
                         residuePickIndex: residuePickIndex,
                         structureType: baseColor,
                         capped: true)
        }
      }

      if let partnerIndex: Int = partnerByResidueIndex[residueIndex],
         let partnerAnchor: SIMD3<Double> = geometry.residues[partnerIndex].baseAnchorPosition(contentShift: contentShift)
      {
        let midpoint: SIMD3<Double> = 0.5 * (anchor + partnerAnchor)
        appendCylinder(vertices: &vertices,
                       indices: &indices,
                       start: anchor,
                       end: midpoint,
                       cylinderRadius: ladderRadius,
                       segments: segments,
                       residuePickIndex: residuePickIndex,
                       structureType: baseColor,
                       capped: false)
      }
      else
      {
        // Unpaired base: project a clean stub into the ring center.
        let stubEnd: SIMD3<Double> = baseTipPoint(anchor: anchor, ringPoints: ringPoints, baseKind: residue.baseKind, fallbackFrom: stemStart)
        appendCylinder(vertices: &vertices,
                       indices: &indices,
                       start: anchor,
                       end: stubEnd,
                       cylinderRadius: ladderRadius,
                       segments: segments,
                       residuePickIndex: residuePickIndex,
                       structureType: baseColor,
                       capped: true)
      }
    }
    else if let startPos: SIMD3<Double> = stemStart, let plane = ringPlane(ringPoints: ringPoints)
    {
      appendCylinder(vertices: &vertices,
                     indices: &indices,
                     start: startPos,
                     end: plane.center,
                     cylinderRadius: ladderRadius,
                     segments: segments,
                     residuePickIndex: residuePickIndex,
                     structureType: baseColor,
                     capped: true)
    }
  }

  private static func appendBaseStub(vertices: inout [RKVertex],
                                     indices: inout [UInt32],
                                     residue: DNANucleotideResidueGeometry,
                                     backbonePos: SIMD3<Double>?,
                                     c1Pos: SIMD3<Double>?,
                                     baseAnchorPos: SIMD3<Double>?,
                                     ringPoints: [SIMD3<Double>],
                                     stubRadius: Double,
                                     segments: Int,
                                     residuePickIndex: Int,
                                     baseColor: Float,
                                     backboneColor: Float)
  {
    let stemStart: SIMD3<Double>? = backbonePos ?? c1Pos
    guard let startPos: SIMD3<Double> = stemStart else { return }
    let anchor: SIMD3<Double>? = baseAnchorPos ?? ringPoints.first
    guard let anchorPos: SIMD3<Double> = anchor else { return }

    let tip: SIMD3<Double> = baseTipPoint(anchor: anchorPos, ringPoints: ringPoints, baseKind: residue.baseKind, fallbackFrom: startPos)
    if let c1: SIMD3<Double> = c1Pos, length_squared(c1 - startPos) > 0.04
    {
      appendCylinder(vertices: &vertices,
                     indices: &indices,
                     start: startPos,
                     end: c1,
                     cylinderRadius: stubRadius * 0.72,
                     segments: segments,
                     residuePickIndex: residuePickIndex,
                     structureType: backboneColor,
                     capped: true)
      appendCylinder(vertices: &vertices,
                     indices: &indices,
                     start: c1,
                     end: tip,
                     cylinderRadius: stubRadius,
                     segments: segments,
                     residuePickIndex: residuePickIndex,
                     structureType: baseColor,
                     capped: true)
    }
    else
    {
      appendCylinder(vertices: &vertices,
                     indices: &indices,
                     start: startPos,
                     end: tip,
                     cylinderRadius: stubRadius,
                     segments: segments,
                     residuePickIndex: residuePickIndex,
                     structureType: baseColor,
                     capped: true)
    }
  }

  private static func baseTipPoint(anchor: SIMD3<Double>,
                                   ringPoints: [SIMD3<Double>],
                                   baseKind: SKNucleotideBaseKind,
                                   fallbackFrom: SIMD3<Double>?) -> SIMD3<Double>
  {
    let isPurine: Bool = (baseKind == .adenine || baseKind == .guanine)
    let extensionLength: Double = isPurine ? 3.2 : 2.1
    if let plane = ringPlane(ringPoints: ringPoints)
    {
      let dir: SIMD3<Double> = safeNormalize(plane.center - anchor, fallback: .zero)
      if length_squared(dir) > 0.5
      {
        return anchor + dir * extensionLength
      }
    }
    if let from: SIMD3<Double> = fallbackFrom
    {
      let dir: SIMD3<Double> = safeNormalize(anchor - from, fallback: SIMD3<Double>(1.0, 0.0, 0.0))
      return anchor + dir * (extensionLength * 0.75)
    }
    return anchor
  }

  // MARK: - Primitive Mesh Builders

  private static func safeNormalize(_ vector: SIMD3<Double>, fallback: SIMD3<Double>) -> SIMD3<Double>
  {
    if length_squared(vector) < 1.0e-12
    {
      return fallback
    }
    return normalize(vector)
  }

  private static func makeVertex(position: SIMD3<Double>,
                                 normal: SIMD3<Double>,
                                 residuePickIndex: Int,
                                 structureType: Float,
                                 stX: Float = 0.5) -> RKVertex
  {
    var vertex: RKVertex = RKVertex()
    vertex.position = SIMD4<Float>(Float(position.x), Float(position.y), Float(position.z), 1.0)
    vertex.normal = SIMD4<Float>(Float(normal.x), Float(normal.y), Float(normal.z), 0.0)
    vertex.st = SIMD2<Float>(stX, 0.5)
    vertex.pad = SIMD2<Float>(structureType, Float(residuePickIndex))
    vertex.stripeST = SIMD2<Float>(stX, 0.5)
    return vertex
  }

  private static func pushTriangle(_ indices: inout [UInt32], _ a: UInt32, _ b: UInt32, _ c: UInt32)
  {
    indices.append(a)
    indices.append(b)
    indices.append(c)
  }

  private static func ringPlane(ringPoints: [SIMD3<Double>]) -> (center: SIMD3<Double>, normal: SIMD3<Double>)?
  {
    guard ringPoints.count >= 3 else { return nil }
    var center: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
    for point in ringPoints
    {
      center += point
    }
    center /= Double(ringPoints.count)

    var accumulatedNormal: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
    for index in 0..<ringPoints.count
    {
      let v0: SIMD3<Double> = ringPoints[index] - center
      let v1: SIMD3<Double> = ringPoints[(index + 1) % ringPoints.count] - center
      accumulatedNormal += cross(v0, v1)
    }
    return (center, safeNormalize(accumulatedNormal, fallback: SIMD3<Double>(0.0, 0.0, 1.0)))
  }

  private static func appendOrientedBox(vertices: inout [RKVertex],
                                        indices: inout [UInt32],
                                        center: SIMD3<Double>,
                                        axisX: SIMD3<Double>,
                                        axisY: SIMD3<Double>,
                                        axisZ: SIMD3<Double>,
                                        halfX: Double,
                                        halfY: Double,
                                        halfZ: Double,
                                        residuePickIndex: Int,
                                        structureType: Float)
  {
    let dx: SIMD3<Double> = axisX * halfX
    let dy: SIMD3<Double> = axisY * halfY
    let dz: SIMD3<Double> = axisZ * halfZ

    // 8 corners: (sX, sY, sZ)
    let c000: SIMD3<Double> = center - dx - dy - dz
    let c100: SIMD3<Double> = center + dx - dy - dz
    let c110: SIMD3<Double> = center + dx + dy - dz
    let c010: SIMD3<Double> = center - dx + dy - dz
    let c001: SIMD3<Double> = center - dx - dy + dz
    let c101: SIMD3<Double> = center + dx - dy + dz
    let c111: SIMD3<Double> = center + dx + dy + dz
    let c011: SIMD3<Double> = center - dx + dy + dz

    func pushQuad(_ p0: SIMD3<Double>, _ p1: SIMD3<Double>, _ p2: SIMD3<Double>, _ p3: SIMD3<Double>, normal: SIMD3<Double>, u0: Float, u1: Float)
    {
      let base: UInt32 = UInt32(vertices.count)
      vertices.append(makeVertex(position: p0, normal: normal, residuePickIndex: residuePickIndex, structureType: structureType, stX: u0))
      vertices.append(makeVertex(position: p1, normal: normal, residuePickIndex: residuePickIndex, structureType: structureType, stX: u1))
      vertices.append(makeVertex(position: p2, normal: normal, residuePickIndex: residuePickIndex, structureType: structureType, stX: u1))
      vertices.append(makeVertex(position: p3, normal: normal, residuePickIndex: residuePickIndex, structureType: structureType, stX: u0))
      pushTriangle(&indices, base, base &+ 1, base &+ 2)
      pushTriangle(&indices, base, base &+ 2, base &+ 3)
    }

    // +Z top face (outward CCW looking from +Z): c001 -> c101 -> c111 -> c011
    pushQuad(c001, c101, c111, c011, normal: axisZ, u0: 0.0, u1: 1.0)
    // -Z bottom face: c010 -> c110 -> c100 -> c000
    pushQuad(c010, c110, c100, c000, normal: -axisZ, u0: 0.0, u1: 1.0)
    // +X tip face: c100 -> c110 -> c111 -> c101
    pushQuad(c100, c110, c111, c101, normal: axisX, u0: 1.0, u1: 1.0)
    // -X anchor face: c010 -> c000 -> c001 -> c011
    pushQuad(c010, c000, c001, c011, normal: -axisX, u0: 0.0, u1: 0.0)
    // +Y side face: c011 -> c111 -> c110 -> c010
    pushQuad(c011, c111, c110, c010, normal: axisY, u0: 0.0, u1: 1.0)
    // -Y side face: c000 -> c100 -> c101 -> c001
    pushQuad(c000, c100, c101, c001, normal: -axisY, u0: 0.0, u1: 1.0)
  }

  private static func appendRingOutline(vertices: inout [RKVertex],
                                        indices: inout [UInt32],
                                        ringPoints: [SIMD3<Double>],
                                        tubeRadius: Double,
                                        segments: Int,
                                        residuePickIndex: Int,
                                        structureType: Float)
  {
    let count: Int = ringPoints.count
    guard count >= 3 else { return }
    for index in 0..<count
    {
      let next: Int = (index + 1) % count
      appendCylinder(vertices: &vertices,
                     indices: &indices,
                     start: ringPoints[index],
                     end: ringPoints[next],
                     cylinderRadius: tubeRadius,
                     segments: segments,
                     residuePickIndex: residuePickIndex,
                     structureType: structureType,
                     capped: true)
    }
  }

  private static func appendFilledRingPlane(vertices: inout [RKVertex],
                                            indices: inout [UInt32],
                                            ringPoints: [SIMD3<Double>],
                                            halfThickness: Double,
                                            residuePickIndex: Int,
                                            structureType: Float)
  {
    guard let plane: (center: SIMD3<Double>, normal: SIMD3<Double>) = ringPlane(ringPoints: ringPoints) else { return }
    let center: SIMD3<Double> = plane.center
    let normal: SIMD3<Double> = plane.normal
    let topOffset: SIMD3<Double> = normal * halfThickness
    let bottomOffset: SIMD3<Double> = normal * -halfThickness
    let downNormal: SIMD3<Double> = normal * -1.0

    let count: Int = ringPoints.count
    let topCenterIndex: UInt32 = UInt32(vertices.count)
    vertices.append(makeVertex(position: center + topOffset, normal: normal, residuePickIndex: residuePickIndex, structureType: structureType))
    let bottomCenterIndex: UInt32 = UInt32(vertices.count)
    vertices.append(makeVertex(position: center + bottomOffset, normal: downNormal, residuePickIndex: residuePickIndex, structureType: structureType))

    var topRim: [UInt32] = []
    var bottomRim: [UInt32] = []
    topRim.reserveCapacity(count)
    bottomRim.reserveCapacity(count)
    for index in 0..<count
    {
      topRim.append(UInt32(vertices.count))
      vertices.append(makeVertex(position: ringPoints[index] + topOffset, normal: normal, residuePickIndex: residuePickIndex, structureType: structureType))
      bottomRim.append(UInt32(vertices.count))
      vertices.append(makeVertex(position: ringPoints[index] + bottomOffset, normal: downNormal, residuePickIndex: residuePickIndex, structureType: structureType))
    }

    for index in 0..<count
    {
      let next: Int = (index + 1) % count
      pushTriangle(&indices, topCenterIndex, topRim[index], topRim[next])
      pushTriangle(&indices, bottomCenterIndex, bottomRim[next], bottomRim[index])

      let sideNormal: SIMD3<Double> = safeNormalize(cross((ringPoints[next] + topOffset) - (ringPoints[index] + topOffset), normal),
                                                    fallback: normal)
      let side0: UInt32 = UInt32(vertices.count)
      vertices.append(makeVertex(position: ringPoints[index] + topOffset, normal: sideNormal, residuePickIndex: residuePickIndex, structureType: structureType))
      let side1: UInt32 = UInt32(vertices.count)
      vertices.append(makeVertex(position: ringPoints[next] + topOffset, normal: sideNormal, residuePickIndex: residuePickIndex, structureType: structureType))
      let side2: UInt32 = UInt32(vertices.count)
      vertices.append(makeVertex(position: ringPoints[index] + bottomOffset, normal: sideNormal, residuePickIndex: residuePickIndex, structureType: structureType))
      let side3: UInt32 = UInt32(vertices.count)
      vertices.append(makeVertex(position: ringPoints[next] + bottomOffset, normal: sideNormal, residuePickIndex: residuePickIndex, structureType: structureType))
      pushTriangle(&indices, side0, side3, side1)
      pushTriangle(&indices, side0, side2, side3)
    }
  }

  private static func appendCylinder(vertices: inout [RKVertex],
                                     indices: inout [UInt32],
                                     start: SIMD3<Double>,
                                     end: SIMD3<Double>,
                                     cylinderRadius: Double,
                                     segments: Int,
                                     residuePickIndex: Int,
                                     structureType: Float,
                                     capped: Bool = false)
  {
    let segmentCount: Int = segments < 3 ? 8 : segments
    let axis: SIMD3<Double> = end - start
    guard length_squared(axis) >= 1.0e-12 else { return }
    let tangent: SIMD3<Double> = normalize(axis)
    let reference: SIMD3<Double> = abs(tangent.z) < 0.9 ? SIMD3<Double>(0.0, 0.0, 1.0) : SIMD3<Double>(0.0, 1.0, 0.0)
    let bitangent: SIMD3<Double> = safeNormalize(cross(tangent, reference), fallback: SIMD3<Double>(1.0, 0.0, 0.0))
    let normalAxis: SIMD3<Double> = safeNormalize(cross(tangent, bitangent), fallback: bitangent)

    let startBase: UInt32 = UInt32(vertices.count)
    for segment in 0..<segmentCount
    {
      let angle: Double = 2.0 * Double.pi * Double(segment) / Double(segmentCount)
      let radial: SIMD3<Double> = bitangent * cos(angle) + normalAxis * sin(angle)
      vertices.append(makeVertex(position: start + radial * cylinderRadius,
                                 normal: radial,
                                 residuePickIndex: residuePickIndex,
                                 structureType: structureType,
                                 stX: 0.0))
    }
    let endBase: UInt32 = UInt32(vertices.count)
    for segment in 0..<segmentCount
    {
      let angle: Double = 2.0 * Double.pi * Double(segment) / Double(segmentCount)
      let radial: SIMD3<Double> = bitangent * cos(angle) + normalAxis * sin(angle)
      vertices.append(makeVertex(position: end + radial * cylinderRadius,
                                 normal: radial,
                                 residuePickIndex: residuePickIndex,
                                 structureType: structureType,
                                 stX: 1.0))
    }

    for segment in 0..<segmentCount
    {
      let next: UInt32 = UInt32((segment + 1) % segmentCount)
      let s0: UInt32 = startBase &+ UInt32(segment)
      let s1: UInt32 = startBase &+ next
      let e0: UInt32 = endBase &+ UInt32(segment)
      let e1: UInt32 = endBase &+ next
      pushTriangle(&indices, s0, s1, e1)
      pushTriangle(&indices, s0, e1, e0)
    }

    if capped
    {
      let startCenter: UInt32 = UInt32(vertices.count)
      vertices.append(makeVertex(position: start, normal: -tangent, residuePickIndex: residuePickIndex, structureType: structureType, stX: 0.0))
      let startCapBase: UInt32 = UInt32(vertices.count)
      for segment in 0..<segmentCount
      {
        let angle: Double = 2.0 * Double.pi * Double(segment) / Double(segmentCount)
        let radial: SIMD3<Double> = bitangent * cos(angle) + normalAxis * sin(angle)
        vertices.append(makeVertex(position: start + radial * cylinderRadius, normal: -tangent, residuePickIndex: residuePickIndex, structureType: structureType, stX: 0.0))
      }
      let endCenter: UInt32 = UInt32(vertices.count)
      vertices.append(makeVertex(position: end, normal: tangent, residuePickIndex: residuePickIndex, structureType: structureType, stX: 1.0))
      let endCapBase: UInt32 = UInt32(vertices.count)
      for segment in 0..<segmentCount
      {
        let angle: Double = 2.0 * Double.pi * Double(segment) / Double(segmentCount)
        let radial: SIMD3<Double> = bitangent * cos(angle) + normalAxis * sin(angle)
        vertices.append(makeVertex(position: end + radial * cylinderRadius, normal: tangent, residuePickIndex: residuePickIndex, structureType: structureType, stX: 1.0))
      }
      for segment in 0..<segmentCount
      {
        let next: UInt32 = UInt32((segment + 1) % segmentCount)
        pushTriangle(&indices, startCenter, startCapBase &+ next, startCapBase &+ UInt32(segment))
        pushTriangle(&indices, endCenter, endCapBase &+ UInt32(segment), endCapBase &+ next)
      }
    }
  }
}

// MARK: - Polymer Ribbon Mesh Builder

public struct PolymerRibbonMeshBuilder
{
  private struct SplineStation
  {
    var position: SIMD3<Double>
    var tangent: SIMD3<Double>
    var normal: SIMD3<Double>
    var binormal: SIMD3<Double>
    var chainFraction: Double
    var nodeFloatIndex: Double
    var arcLength: Double
  }

  private static let chainPalette: [SIMD3<Double>] = [
    SIMD3<Double>(0.20, 0.56, 0.86),
    SIMD3<Double>(0.90, 0.42, 0.26),
    SIMD3<Double>(0.18, 0.68, 0.44),
    SIMD3<Double>(0.92, 0.70, 0.18),
    SIMD3<Double>(0.58, 0.36, 0.84),
    SIMD3<Double>(0.14, 0.72, 0.74),
    SIMD3<Double>(0.86, 0.30, 0.54),
    SIMD3<Double>(0.56, 0.74, 0.24),
    SIMD3<Double>(0.34, 0.44, 0.78),
    SIMD3<Double>(0.78, 0.46, 0.24)
  ]

  public static func build(from backbone: PolymerBackbone,
                           radius: Double,
                           contentShift: SIMD3<Double>,
                           parameters: ProteinRibbonMeshParameters,
                           style: PolymerRibbonStyle,
                           colorScheme: PolymerRibbonColorScheme) -> RKRibbonMesh
  {
    guard !backbone.chains.isEmpty else { return RKRibbonMesh() }

    let clampedRadius: Double = max(radius, 0.1)
    let totalNodes: Int = max(backbone.nodeCount, 1)
    let rawSubdivisions: Int = max(4, min(parameters.subdivisionsPerSegment, 12))
    let subdivisions: Int = totalNodes > 800 ? min(rawSubdivisions, 4) : (totalNodes > 250 ? min(rawSubdivisions, 6) : rawSubdivisions)
    let ringResolution: Int = max(8, min(parameters.crossSectionRingResolution, totalNodes > 800 ? 12 : 20))

    var mesh: RKRibbonMesh = RKRibbonMesh()
    let chainCount: Int = backbone.chains.count
    let chainStripHeight: Double = 1.0 / Double(max(chainCount, 1))

    for (chainSlot, chain) in backbone.chains.enumerated()
    {
      guard chain.nodes.count >= 2 else { continue }

      let chainIndexStart: Int = mesh.indices.count
      let stations: [SplineStation] = buildSplineStations(for: chain,
                                                          contentShift: contentShift,
                                                          subdivisions: subdivisions,
                                                          preferSideGroupFrame: (style == .tape),
                                                          preferTacticityPlaneFrame: (style == .tacticity))
      guard stations.count >= 2 else { continue }

      // Determine monomer names/indices for .byResidue coloring and per-monomer draw ranges.
      let activeMonomers: [PolymerMonomer]
      if !chain.monomers.isEmpty
      {
        activeMonomers = chain.monomers
      }
      else
      {
        activeMonomers = [PolymerMonomer(index: 1, name: "Polymer", shortCode: "M", formula: "", nodeRange: 0..<chain.nodes.count, atoms: chain.nodes.map { $0.atom })]
      }
      let uniqueMonomerNames: Set<String> = Set(activeMonomers.map { $0.name.uppercased() })
      let monomerNameToIndex: [String: Int] = Dictionary(uniqueKeysWithValues: uniqueMonomerNames.sorted().enumerated().map { ($1, $0) })

      func stereocenterColor(_ sign: PolymerStereocenterSign) -> SIMD3<Double>
      {
        switch sign
        {
        case .plus:  return SIMD3<Double>(0.14, 0.54, 0.94) // D (+): vivid cobalt blue
        case .minus: return SIMD3<Double>(0.94, 0.34, 0.16) // L (−): vivid coral-orange
        case .achiral: return SIMD3<Double>(0.62, 0.66, 0.72)
        }
      }

      func diadBackboneColor(_ diad: PolymerDiadKind) -> SIMD3<Double>
      {
        switch diad
        {
        case .meso:   return SIMD3<Double>(0.18, 0.74, 0.56) // m (isotactic step): emerald-teal
        case .racemo: return SIMD3<Double>(0.72, 0.38, 0.88) // r (syndiotactic step): amethyst-violet
        case .none:   return SIMD3<Double>(0.68, 0.72, 0.78) // achiral: neutral slate
        }
      }

      func backboneColor(at station: SplineStation, monomerPosition: Int, monomer: PolymerMonomer) -> SIMD3<Double>
      {
        switch colorScheme
        {
        case .byChain:
          return chainPalette[chain.chainIndex % chainPalette.count]
        case .rainbow:
          return rainbowColor(t: station.chainFraction)
        case .backboneAndSideGroups:
          return SIMD3<Double>(0.22, 0.56, 0.86)
        case .byResidue:
          if uniqueMonomerNames.count > 1
          {
            let paletteIdx: Int = monomerNameToIndex[monomer.name.uppercased()] ?? 0
            return chainPalette[paletteIdx % chainPalette.count]
          }
          // Homopolymer: clean alternating monomer-unit banding
          return (monomerPosition % 2 == 0) ? SIMD3<Double>(0.20, 0.56, 0.86) : SIMD3<Double>(0.36, 0.72, 0.90)
        case .monochrome:
          return SIMD3<Double>(0.76, 0.78, 0.81)
        case .byTacticity:
          let nodeIdx: Int = min(chain.nodes.count - 1, max(0, Int(floor(station.nodeFloatIndex))))
          return diadBackboneColor(chain.nodes[nodeIdx].diadKind)
        }
      }

      func ringColor(monomerPosition: Int, monomer: PolymerMonomer, anchorNodeIndex: Int, chainFraction: Double) -> SIMD3<Double>
      {
        switch colorScheme
        {
        case .byChain:
          let base: SIMD3<Double> = chainPalette[chain.chainIndex % chainPalette.count]
          // Slightly brighter harmonious tint so pendant rings separate clearly from the tube.
          return SIMD3<Double>(min(1.0, base.x * 0.82 + 0.24),
                               min(1.0, base.y * 0.82 + 0.24),
                               min(1.0, base.z * 0.82 + 0.24))
        case .rainbow:
          return rainbowColor(t: chainFraction)
        case .backboneAndSideGroups:
          return SIMD3<Double>(0.92, 0.50, 0.20)
        case .byResidue:
          if uniqueMonomerNames.count > 1
          {
            let paletteIdx: Int = monomerNameToIndex[monomer.name.uppercased()] ?? 0
            return chainPalette[paletteIdx % chainPalette.count]
          }
          return (monomerPosition % 2 == 0) ? SIMD3<Double>(0.88, 0.52, 0.24) : SIMD3<Double>(0.94, 0.68, 0.28)
        case .monochrome:
          return SIMD3<Double>(0.64, 0.67, 0.72)
        case .byTacticity:
          let clampedIdx: Int = min(chain.nodes.count - 1, max(0, anchorNodeIndex))
          let sign: PolymerStereocenterSign = (chain.nodes[clampedIdx].stereocenter != .achiral)
            ? chain.nodes[clampedIdx].stereocenter
            : monomer.stereocenter
          return stereocenterColor(sign)
        }
      }

      let vBase: Double = Double(chainSlot) * chainStripHeight
      let firstAtomTag: Int = chain.nodes.first?.atom.tag ?? -1
      let segmentPickIndex: Int = mesh.segmentDrawRanges.count
      let monomerCount: Int = activeMonomers.count

      let tubeHalfWidth: Double
      let tubeHalfThickness: Double
      let tubeRectangular: Bool
      let effectiveRingRes: Int
      switch style
      {
      case .tube:
        tubeHalfWidth = 0.44 * clampedRadius
        tubeHalfThickness = 0.44 * clampedRadius
        tubeRectangular = false
        effectiveRingRes = ringResolution
      case .tape:
        tubeHalfWidth = 0.92 * clampedRadius
        tubeHalfThickness = 0.16 * clampedRadius
        tubeRectangular = true
        effectiveRingRes = ringResolution
      case .tubeAndRings:
        tubeHalfWidth = 0.36 * clampedRadius
        tubeHalfThickness = 0.36 * clampedRadius
        tubeRectangular = false
        effectiveRingRes = ringResolution
      case .beadSpring:
        tubeHalfWidth = 0.22 * clampedRadius
        tubeHalfThickness = 0.22 * clampedRadius
        tubeRectangular = false
        effectiveRingRes = max(8, min(ringResolution, 14))
      case .tacticity:
        tubeHalfWidth = 0.76 * clampedRadius
        tubeHalfThickness = 0.15 * clampedRadius
        tubeRectangular = true
        effectiveRingRes = ringResolution
      }

      // Emit each monomer contiguously so residueDrawRanges, picking, visibility, and per-monomer strip
      // color overrides all align 1:1 with the PolymerAtomTreeBuilder monomer nodes.
      for (mIdx, monomer) in activeMonomers.enumerated()
      {
        let monomerIndexStart: Int = mesh.indices.count
        let residuePickIndex: Int = mesh.residueDrawRanges.count
        let isFirstMonomer: Bool = (mIdx == 0)
        let isLastMonomer: Bool = (mIdx == monomerCount - 1)

        // Compute station slice for this monomer, meeting neighbors seamlessly at bond midpoints.
        let sStart: Int
        if isFirstMonomer
        {
          sStart = 0
        }
        else
        {
          let boundary: Double = (Double(monomer.nodeRange.lowerBound) - 0.5) * Double(subdivisions)
          sStart = min(stations.count - 1, max(0, Int(boundary.rounded())))
        }

        let sEnd: Int
        if isLastMonomer && !chain.isClosedLoop
        {
          sEnd = stations.count - 1
        }
        else if isLastMonomer && chain.isClosedLoop
        {
          sEnd = stations.count // wraps back to stations[0]
        }
        else
        {
          let boundary: Double = (Double(monomer.nodeRange.upperBound) - 0.5) * Double(subdivisions)
          sEnd = min(stations.count - 1, max(sStart + 1, Int(boundary.rounded())))
        }

        var sliceStations: [SplineStation] = []
        if isLastMonomer && chain.isClosedLoop
        {
          sliceStations.reserveCapacity((stations.count - sStart) + 1)
          for k in sStart..<stations.count { sliceStations.append(stations[k]) }
          sliceStations.append(stations[0])
        }
        else if sEnd > sStart
        {
          sliceStations = Array(stations[sStart...sEnd])
        }

        if sliceStations.count >= 2
        {
          appendExtrudedBackbone(vertices: &mesh.vertices,
                                 indices: &mesh.indices,
                                 stations: sliceStations,
                                 capStart: isFirstMonomer && !chain.isClosedLoop && chain.repeatTranslation == nil,
                                 capEnd: isLastMonomer && !chain.isClosedLoop && chain.repeatTranslation == nil,
                                 ringResolution: effectiveRingRes,
                                 halfWidth: tubeHalfWidth,
                                 halfThickness: tubeHalfThickness,
                                 rectangular: tubeRectangular,
                                 vBase: vBase,
                                 vSpan: chainStripHeight,
                                 segmentPickIndex: segmentPickIndex,
                                 residuePickIndex: residuePickIndex,
                                 colorAt: { backboneColor(at: $0, monomerPosition: mIdx, monomer: monomer) })
        }

        if style == .tubeAndRings
        {
          let ringHalfThickness: Double = 0.10 * clampedRadius
          let stemRadius: Double = 0.16 * clampedRadius
          let stemSegments: Int = max(8, min(ringResolution, 12))

          for ring in chain.rings where monomer.nodeRange.contains(ring.anchorNodeIndex)
          {
            let stationIndex: Int = min(stations.count - 1, max(0, ring.anchorNodeIndex * subdivisions))
            let anchorStation: SplineStation = stations[stationIndex]
            let rColor: SIMD3<Double> = ringColor(monomerPosition: mIdx, monomer: monomer, anchorNodeIndex: ring.anchorNodeIndex, chainFraction: anchorStation.chainFraction)
            let shiftedRingPoints: [SIMD3<Double>] = ring.ringPositions.map { $0 - contentShift }
            let shiftedAttachPos: SIMD3<Double> = ring.attachmentPosition - contentShift

            if !ring.isInChain
            {
              let stemColor: SIMD3<Double> = (colorScheme == .byTacticity) ? rColor : backboneColor(at: anchorStation, monomerPosition: mIdx, monomer: monomer)
              appendPolymerCylinder(vertices: &mesh.vertices,
                                    indices: &mesh.indices,
                                    start: anchorStation.position,
                                    end: shiftedAttachPos,
                                    radius: stemRadius,
                                    segments: stemSegments,
                                    segmentPickIndex: segmentPickIndex,
                                    residuePickIndex: residuePickIndex,
                                    color: stemColor)
            }

            if shiftedRingPoints.count >= 3
            {
              appendPolymerRingPlate(vertices: &mesh.vertices,
                                     indices: &mesh.indices,
                                     ringPoints: shiftedRingPoints,
                                     halfThickness: ringHalfThickness,
                                     segmentPickIndex: segmentPickIndex,
                                     residuePickIndex: residuePickIndex,
                                     color: rColor)
            }
          }
        }
        else if style == .tacticity
        {
          // Draw stereochemical chiral hubs, directional Cram/Natta wedges, and pendant/in-chain rings
          // projecting unmistakably out of the top (+N, D) or bottom (-N, L) face of the reference ribbon.
          let ringHalfThickness: Double = 0.12 * clampedRadius
          let wedgeSegments: Int = max(8, min(ringResolution, 14))
          let monomerRings: [PolymerPendantRing] = chain.rings.filter { monomer.nodeRange.contains($0.anchorNodeIndex) }
          let pendantAnchorIndices: Set<Int> = Set(monomerRings.filter { !$0.isInChain }.map { $0.anchorNodeIndex })

          for nodeIdx in monomer.nodeRange where nodeIdx < chain.nodes.count
          {
            let node: PolymerBackboneNode = chain.nodes[nodeIdx]
            guard node.stereocenter != .achiral else { continue }
            let stIdx: Int = min(stations.count - 1, max(0, nodeIdx * subdivisions))
            let station: SplineStation = stations[stIdx]
            let sColor: SIMD3<Double> = (colorScheme == .byTacticity)
              ? stereocenterColor(node.stereocenter)
              : ringColor(monomerPosition: mIdx, monomer: monomer, anchorNodeIndex: nodeIdx, chainFraction: station.chainFraction)

            // Chiral hub sphere on the reference ribbon
            appendPolymerSphere(vertices: &mesh.vertices,
                                indices: &mesh.indices,
                                center: station.position,
                                radius: 0.34 * clampedRadius,
                                latSegments: 6,
                                lonSegments: 12,
                                segmentPickIndex: segmentPickIndex,
                                residuePickIndex: residuePickIndex,
                                color: sColor)

            // If no pendant ring is anchored here (e.g. polypropylene -CH3, PVC -Cl, PMMA -COOCH3),
            // draw a bold flared 3D stereochemical wedge + glossy tip sphere.
            if !pendantAnchorIndices.contains(nodeIdx), let rawTip: SIMD3<Double> = node.sideGroupTipPosition
            {
              let shiftedTip: SIMD3<Double> = rawTip - contentShift
              let rawVec: SIMD3<Double> = shiftedTip - station.position
              let rawLen: Double = sqrt(length_squared(rawVec))
              let dir: SIMD3<Double> = rawLen > 1.0e-6 ? (rawVec / rawLen) : (node.sideGroupDirection ?? station.normal)
              let wedgeLen: Double = max(1.65 * clampedRadius, rawLen)
              let tipEnd: SIMD3<Double> = station.position + dir * wedgeLen

              appendPolymerTaperedCone(vertices: &mesh.vertices,
                                       indices: &mesh.indices,
                                       start: station.position,
                                       end: tipEnd,
                                       startRadius: 0.13 * clampedRadius,
                                       endRadius: 0.34 * clampedRadius,
                                       segments: wedgeSegments,
                                       segmentPickIndex: segmentPickIndex,
                                       residuePickIndex: residuePickIndex,
                                       color: sColor)
              appendPolymerSphere(vertices: &mesh.vertices,
                                  indices: &mesh.indices,
                                  center: tipEnd,
                                  radius: 0.38 * clampedRadius,
                                  latSegments: 8,
                                  lonSegments: 14,
                                  segmentPickIndex: segmentPickIndex,
                                  residuePickIndex: residuePickIndex,
                                  color: sColor)
            }
          }

          for ring in monomerRings
          {
            let stationIndex: Int = min(stations.count - 1, max(0, ring.anchorNodeIndex * subdivisions))
            let anchorStation: SplineStation = stations[stationIndex]
            let rColor: SIMD3<Double> = ringColor(monomerPosition: mIdx, monomer: monomer, anchorNodeIndex: ring.anchorNodeIndex, chainFraction: anchorStation.chainFraction)
            let shiftedRingPoints: [SIMD3<Double>] = ring.ringPositions.map { $0 - contentShift }
            let shiftedAttachPos: SIMD3<Double> = ring.attachmentPosition - contentShift

            if !ring.isInChain
            {
              // Flared stereochemical wedge connecting the chiral hub to the pendant ring
              appendPolymerTaperedCone(vertices: &mesh.vertices,
                                       indices: &mesh.indices,
                                       start: anchorStation.position,
                                       end: shiftedAttachPos,
                                       startRadius: 0.14 * clampedRadius,
                                       endRadius: 0.28 * clampedRadius,
                                       segments: wedgeSegments,
                                       segmentPickIndex: segmentPickIndex,
                                       residuePickIndex: residuePickIndex,
                                       color: rColor)
            }

            if shiftedRingPoints.count >= 3
            {
              appendPolymerRingPlate(vertices: &mesh.vertices,
                                     indices: &mesh.indices,
                                     ringPoints: shiftedRingPoints,
                                     halfThickness: ringHalfThickness,
                                     segmentPickIndex: segmentPickIndex,
                                     residuePickIndex: residuePickIndex,
                                     color: rColor)
            }
          }
        }
        else if style == .beadSpring
        {
          let beadRadius: Double = 0.66 * clampedRadius
          let midNode: Double = 0.5 * Double(monomer.nodeRange.lowerBound + monomer.nodeRange.upperBound - 1)
          let stIdx: Int = min(stations.count - 1, max(0, Int((midNode * Double(subdivisions)).rounded())))
          let station: SplineStation = stations[stIdx]
          let bColor: SIMD3<Double> = ringColor(monomerPosition: mIdx, monomer: monomer, anchorNodeIndex: Int(midNode.rounded()), chainFraction: station.chainFraction)
          appendPolymerSphere(vertices: &mesh.vertices,
                              indices: &mesh.indices,
                              center: station.position,
                              radius: beadRadius,
                              latSegments: 8,
                              lonSegments: 14,
                              segmentPickIndex: segmentPickIndex,
                              residuePickIndex: residuePickIndex,
                              color: bColor)
        }

        let monomerIndexCount: Int = mesh.indices.count - monomerIndexStart
        let anchorAtomTag: Int = (monomer.nodeRange.lowerBound < chain.nodes.count)
          ? chain.nodes[monomer.nodeRange.lowerBound].atom.tag
          : firstAtomTag
        mesh.residueDrawRanges.append(RKRibbonChainDrawRange(indexStart: monomerIndexStart, indexCount: monomerIndexCount))
        mesh.residueAlphaCarbonTags.append(anchorAtomTag)
      }

      let chainIndexCount: Int = mesh.indices.count - chainIndexStart
      if chainIndexCount > 0
      {
        let range: RKRibbonChainDrawRange = RKRibbonChainDrawRange(indexStart: chainIndexStart, indexCount: chainIndexCount)
        mesh.chainDrawRanges.append(range)
        mesh.segmentDrawRanges.append(range)
        mesh.segmentAlphaCarbonTags.append(firstAtomTag)
        mesh.chainSplineSampleCounts.append(stations.count)
      }
    }

    return mesh
  }

  // MARK: Spline & Bishop Frame Generation

  private static func buildSplineStations(for chain: PolymerBackboneChain,
                                          contentShift: SIMD3<Double>,
                                          subdivisions: Int,
                                          preferSideGroupFrame: Bool,
                                          preferTacticityPlaneFrame: Bool = false) -> [SplineStation]
  {
    let rawPoints: [SIMD3<Double>] = chain.nodes.map { $0.position - contentShift }
    let n: Int = rawPoints.count
    guard n >= 2 else { return [] }

    var controlPoints: [SIMD3<Double>] = []
    let segmentCount: Int

    if let translation = chain.repeatTranslation
    {
      controlPoints.append(rawPoints[n - 1] - translation)
      controlPoints.append(contentsOf: rawPoints)
      controlPoints.append(rawPoints[0] + translation)
      controlPoints.append(rawPoints[1] + translation)
      segmentCount = n
    }
    else if chain.isClosedLoop && n >= 4
    {
      controlPoints.reserveCapacity(n + 3)
      controlPoints.append(rawPoints[n - 1])
      controlPoints.append(contentsOf: rawPoints)
      controlPoints.append(rawPoints[0])
      controlPoints.append(rawPoints[1])
      segmentCount = n
    }
    else
    {
      let pStart: SIMD3<Double> = rawPoints[0] * 2.0 - rawPoints[1]
      let pEnd: SIMD3<Double> = rawPoints[n - 1] * 2.0 - rawPoints[n - 2]
      controlPoints.reserveCapacity(n + 2)
      controlPoints.append(pStart)
      controlPoints.append(contentsOf: rawPoints)
      controlPoints.append(pEnd)
      segmentCount = n - 1
    }

    var positions: [SIMD3<Double>] = []
    var tangents: [SIMD3<Double>] = []
    var nodeFloatIndices: [Double] = []
    let totalSamples: Int = segmentCount * subdivisions + (chain.isClosedLoop ? 0 : 1)
    positions.reserveCapacity(totalSamples)
    tangents.reserveCapacity(totalSamples)
    nodeFloatIndices.reserveCapacity(totalSamples)

    for seg in 0..<segmentCount
    {
      let p0: SIMD3<Double> = controlPoints[seg]
      let p1: SIMD3<Double> = controlPoints[seg + 1]
      let p2: SIMD3<Double> = controlPoints[seg + 2]
      let p3: SIMD3<Double> = controlPoints[seg + 3]

      let stepCount: Int = (seg == segmentCount - 1 && !chain.isClosedLoop) ? (subdivisions + 1) : subdivisions
      for sub in 0..<stepCount
      {
        let u: Double = Double(sub) / Double(subdivisions)
        let u2: Double = u * u
        let u3: Double = u2 * u

        // Uniform cubic B-spline basis
        let b0: Double = ((1.0 - u) * (1.0 - u) * (1.0 - u)) / 6.0
        let b1: Double = (3.0 * u3 - 6.0 * u2 + 4.0) / 6.0
        let b2: Double = (-3.0 * u3 + 3.0 * u2 + 3.0 * u + 1.0) / 6.0
        let b3: Double = u3 / 6.0
        let pos: SIMD3<Double> = p0 * b0 + p1 * b1 + p2 * b2 + p3 * b3

        // Derivative of uniform cubic B-spline
        let d0: Double = -0.5 * (1.0 - u) * (1.0 - u)
        let d1: Double = 1.5 * u2 - 2.0 * u
        let d2: Double = -1.5 * u2 + u + 0.5
        let d3: Double = 0.5 * u2
        let deriv: SIMD3<Double> = p0 * d0 + p1 * d1 + p2 * d2 + p3 * d3

        positions.append(pos)
        tangents.append(safeNormalize(deriv, fallback: safeNormalize(p2 - p1, fallback: SIMD3<Double>(1.0, 0.0, 0.0))))
        nodeFloatIndices.append(Double(seg) + u)
      }
    }

    let sampleCount: Int = positions.count
    guard sampleCount >= 2 else { return [] }

    // Compute cumulative arc length.
    var arcLengths: [Double] = Array(repeating: 0.0, count: sampleCount)
    for i in 1..<sampleCount
    {
      arcLengths[i] = arcLengths[i - 1] + length(positions[i] - positions[i - 1])
    }
    let totalArcLength: Double = max(arcLengths[sampleCount - 1], 1.0e-6)

    // Parallel-transport (Bishop) frames along the spline.
    var normals: [SIMD3<Double>] = Array(repeating: SIMD3<Double>(0.0, 1.0, 0.0), count: sampleCount)
    let t0: SIMD3<Double> = tangents[0]
    var initRef: SIMD3<Double> = abs(t0.z) < 0.9 ? SIMD3<Double>(0.0, 0.0, 1.0) : SIMD3<Double>(0.0, 1.0, 0.0)
    if let firstSide: SIMD3<Double> = chain.nodes.compactMap({ $0.sideGroupDirection }).first
    {
      let proj: SIMD3<Double> = firstSide - t0 * dot(firstSide, t0)
      if length_squared(proj) > 1.0e-6 { initRef = normalize(proj) }
    }
    var currentNormal: SIMD3<Double> = safeNormalize(initRef - t0 * dot(initRef, t0), fallback: SIMD3<Double>(0.0, 1.0, 0.0))
    normals[0] = currentNormal

    for i in 1..<sampleCount
    {
      let ti: SIMD3<Double> = tangents[i]
      let projected: SIMD3<Double> = currentNormal - ti * dot(currentNormal, ti)
      if length_squared(projected) > 1.0e-10
      {
        currentNormal = normalize(projected)
      }
      else
      {
        let ref: SIMD3<Double> = abs(ti.z) < 0.9 ? SIMD3<Double>(0.0, 0.0, 1.0) : SIMD3<Double>(0.0, 1.0, 0.0)
        currentNormal = safeNormalize(cross(ti, ref), fallback: currentNormal)
      }
      normals[i] = currentNormal
    }

    // For tacticity mode, align the reference ribbon face normal with the local stereochemical zigzag plane
    // normal (v_prev x v_next) so D (+) substituents project visibly out of the top face and L (−) out of the bottom.
    if preferTacticityPlaneFrame
    {
      var guideNormals: [SIMD3<Double>] = normals
      for i in 0..<sampleCount
      {
        let nodeIdx: Int = min(n - 1, max(0, Int(nodeFloatIndices[i].rounded())))
        if let planeN: SIMD3<Double> = chain.nodes[nodeIdx].localPlaneNormal
        {
          let ti: SIMD3<Double> = tangents[i]
          let proj: SIMD3<Double> = planeN - ti * dot(planeN, ti)
          if length_squared(proj) > 1.0e-6
          {
            var candidate: SIMD3<Double> = normalize(proj)
            if i > 0 && dot(candidate, guideNormals[i - 1]) < 0.0 { candidate = -candidate }
            guideNormals[i] = candidate
          }
        }
        else if i > 0
        {
          let ti: SIMD3<Double> = tangents[i]
          let proj: SIMD3<Double> = guideNormals[i - 1] - ti * dot(guideNormals[i - 1], ti)
          if length_squared(proj) > 1.0e-6 { guideNormals[i] = normalize(proj) }
        }
      }
      let smoothWindow: Int = max(2, subdivisions)
      for i in 0..<sampleCount
      {
        var acc: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
        let lo: Int = max(0, i - smoothWindow)
        let hi: Int = min(sampleCount - 1, i + smoothWindow)
        for j in lo...hi { acc += guideNormals[j] }
        let ti: SIMD3<Double> = tangents[i]
        let proj: SIMD3<Double> = acc - ti * dot(acc, ti)
        if length_squared(proj) > 1.0e-8 { normals[i] = normalize(proj) }
      }
    }
    // For flat tape mode, gently orient normals with smoothed local side-group directions when available.
    else if preferSideGroupFrame
    {
      var guideNormals: [SIMD3<Double>] = normals
      for i in 0..<sampleCount
      {
        let nodeIdx: Int = min(n - 1, max(0, Int(nodeFloatIndices[i].rounded())))
        if let sideDir: SIMD3<Double> = chain.nodes[nodeIdx].sideGroupDirection
        {
          let ti: SIMD3<Double> = tangents[i]
          let proj: SIMD3<Double> = sideDir - ti * dot(sideDir, ti)
          if length_squared(proj) > 1.0e-6
          {
            var candidate: SIMD3<Double> = normalize(proj)
            if dot(candidate, normals[i]) < 0.0 { candidate = -candidate }
            guideNormals[i] = safeNormalize(normals[i] * 0.65 + candidate * 0.35, fallback: normals[i])
          }
        }
      }
      let smoothWindow: Int = max(2, subdivisions)
      for i in 0..<sampleCount
      {
        var acc: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
        let lo: Int = max(0, i - smoothWindow)
        let hi: Int = min(sampleCount - 1, i + smoothWindow)
        for j in lo...hi { acc += guideNormals[j] }
        let ti: SIMD3<Double> = tangents[i]
        let proj: SIMD3<Double> = acc - ti * dot(acc, ti)
        if length_squared(proj) > 1.0e-8 { normals[i] = normalize(proj) }
      }
    }

    if chain.repeatTranslation != nil
    {
      // Distribute residual frame twist so adjacent replicas share the same
      // cross-section at their junction, including for flat ribbons.
      let end = normals[sampleCount - 1]
      let angle = atan2(dot(t0, cross(end, normals[0])), dot(end, normals[0]))
      for i in 1..<sampleCount
      {
        let rotation = simd_quatd(angle: angle * arcLengths[i] / totalArcLength, axis: tangents[i])
        normals[i] = rotation.act(normals[i])
      }
    }

    var stations: [SplineStation] = []
    stations.reserveCapacity(sampleCount)
    for i in 0..<sampleCount
    {
      let ti: SIMD3<Double> = tangents[i]
      let ni: SIMD3<Double> = normals[i]
      let bi: SIMD3<Double> = safeNormalize(cross(ti, ni), fallback: SIMD3<Double>(0.0, 0.0, 1.0))
      stations.append(SplineStation(position: positions[i],
                                    tangent: ti,
                                    normal: ni,
                                    binormal: bi,
                                    chainFraction: arcLengths[i] / totalArcLength,
                                    nodeFloatIndex: nodeFloatIndices[i],
                                    arcLength: arcLengths[i]))
    }
    return stations
  }

  // MARK: Geometry Builders

  private static func appendExtrudedBackbone(vertices: inout [RKVertex],
                                             indices: inout [UInt32],
                                             stations: [SplineStation],
                                             capStart: Bool,
                                             capEnd: Bool,
                                             ringResolution: Int,
                                             halfWidth: Double,
                                             halfThickness: Double,
                                             rectangular: Bool,
                                             vBase: Double,
                                             vSpan: Double,
                                             segmentPickIndex: Int,
                                             residuePickIndex: Int,
                                             colorAt: (SplineStation) -> SIMD3<Double>)
  {
    let count: Int = stations.count
    let ringCount: Int = max(6, ringResolution)
    let baseVertex: UInt32 = UInt32(vertices.count)
    vertices.reserveCapacity(vertices.count + count * (ringCount + 1))

    for (sIdx, station) in stations.enumerated()
    {
      let color: SIMD3<Double> = colorAt(station)
      let packedColor: Float = RKVertex.packedColorOverride(red: color.x, green: color.y, blue: color.z)
      let u: Float = Float(station.chainFraction)

      for r in 0...ringCount
      {
        let frac: Double = Double(r) / Double(ringCount)
        let angle: Double = 2.0 * Double.pi * frac
        let cosA: Double = cos(angle)
        let sinA: Double = sin(angle)

        let localOffset: SIMD3<Double>
        let surfNormal: SIMD3<Double>
        if rectangular
        {
          // Rounded-rectangle superellipse cross-section for crisp flat tape highlights.
          let signC: Double = cosA >= 0.0 ? 1.0 : -1.0
          let signS: Double = sinA >= 0.0 ? 1.0 : -1.0
          let px: Double = signC * pow(abs(cosA), 0.45) * halfWidth
          let py: Double = signS * pow(abs(sinA), 0.45) * halfThickness
          localOffset = station.binormal * px + station.normal * py
          let nx: Double = (cosA / max(halfWidth, 1.0e-4))
          let ny: Double = (sinA / max(halfThickness, 1.0e-4))
          surfNormal = safeNormalize(station.binormal * nx + station.normal * ny, fallback: station.normal)
        }
        else
        {
          let px: Double = cosA * halfWidth
          let py: Double = sinA * halfThickness
          localOffset = station.binormal * px + station.normal * py
          surfNormal = safeNormalize(station.binormal * cosA + station.normal * sinA, fallback: station.normal)
        }

        let pos: SIMD3<Double> = station.position + localOffset
        var vertex: RKVertex = RKVertex(position: SIMD4<Float>(Float(pos.x), Float(pos.y), Float(pos.z), 1.0),
                                        normal: SIMD4<Float>(Float(surfNormal.x), Float(surfNormal.y), Float(surfNormal.z), Float(segmentPickIndex)),
                                        st: SIMD2<Float>(u, Float(vBase + frac * vSpan)))
        vertex.pad = SIMD2<Float>(0.0, Float(residuePickIndex))
        vertex.stripeST = SIMD2<Float>(Float(sIdx) / Float(max(count - 1, 1)), Float(frac))
        vertex.colorOverride = SIMD2<Float>(packedColor, 0.0)
        vertices.append(vertex)
      }
    }

    let stride: UInt32 = UInt32(ringCount + 1)
    for s in 0..<(count - 1)
    {
      let row0: UInt32 = baseVertex &+ UInt32(s) &* stride
      let row1: UInt32 = baseVertex &+ UInt32(s + 1) &* stride
      for r in 0..<ringCount
      {
        let r0: UInt32 = UInt32(r)
        let r1: UInt32 = UInt32(r + 1)
        let a: UInt32 = row0 &+ r0
        let b: UInt32 = row0 &+ r1
        let c: UInt32 = row1 &+ r1
        let d: UInt32 = row1 &+ r0
        indices.append(a); indices.append(c); indices.append(b)
        indices.append(a); indices.append(d); indices.append(c)
      }
    }

    if capStart
    {
      appendEndCap(vertices: &vertices,
                   indices: &indices,
                   station: stations[0],
                   flipNormal: true,
                   ringCount: ringCount,
                   halfWidth: halfWidth,
                   halfThickness: halfThickness,
                   rectangular: rectangular,
                   segmentPickIndex: segmentPickIndex,
                   residuePickIndex: residuePickIndex,
                   color: colorAt(stations[0]))
    }
    if capEnd
    {
      appendEndCap(vertices: &vertices,
                   indices: &indices,
                   station: stations[count - 1],
                   flipNormal: false,
                   ringCount: ringCount,
                   halfWidth: halfWidth,
                   halfThickness: halfThickness,
                   rectangular: rectangular,
                   segmentPickIndex: segmentPickIndex,
                   residuePickIndex: residuePickIndex,
                   color: colorAt(stations[count - 1]))
    }
  }

  private static func appendEndCap(vertices: inout [RKVertex],
                                   indices: inout [UInt32],
                                   station: SplineStation,
                                   flipNormal: Bool,
                                   ringCount: Int,
                                   halfWidth: Double,
                                   halfThickness: Double,
                                   rectangular: Bool,
                                   segmentPickIndex: Int,
                                   residuePickIndex: Int,
                                   color: SIMD3<Double>)
  {
    let capNormal: SIMD3<Double> = flipNormal ? -station.tangent : station.tangent
    let packedColor: Float = RKVertex.packedColorOverride(red: color.x, green: color.y, blue: color.z)

    let centerIdx: UInt32 = UInt32(vertices.count)
    var centerVert: RKVertex = RKVertex(position: SIMD4<Float>(Float(station.position.x), Float(station.position.y), Float(station.position.z), 1.0),
                                        normal: SIMD4<Float>(Float(capNormal.x), Float(capNormal.y), Float(capNormal.z), Float(segmentPickIndex)),
                                        st: SIMD2<Float>(Float(station.chainFraction), 0.5))
    centerVert.pad = SIMD2<Float>(0.0, Float(residuePickIndex))
    centerVert.colorOverride = SIMD2<Float>(packedColor, 0.0)
    vertices.append(centerVert)

    let rimStart: UInt32 = UInt32(vertices.count)
    for r in 0..<ringCount
    {
      let angle: Double = 2.0 * Double.pi * Double(r) / Double(ringCount)
      let cosA: Double = cos(angle)
      let sinA: Double = sin(angle)
      let localOffset: SIMD3<Double>
      if rectangular
      {
        let px: Double = (cosA >= 0.0 ? 1.0 : -1.0) * pow(abs(cosA), 0.45) * halfWidth
        let py: Double = (sinA >= 0.0 ? 1.0 : -1.0) * pow(abs(sinA), 0.45) * halfThickness
        localOffset = station.binormal * px + station.normal * py
      }
      else
      {
        localOffset = station.binormal * (cosA * halfWidth) + station.normal * (sinA * halfThickness)
      }
      let p: SIMD3<Double> = station.position + localOffset
      var v: RKVertex = RKVertex(position: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1.0),
                                 normal: SIMD4<Float>(Float(capNormal.x), Float(capNormal.y), Float(capNormal.z), Float(segmentPickIndex)),
                                 st: SIMD2<Float>(Float(station.chainFraction), 0.5))
      v.pad = SIMD2<Float>(0.0, Float(residuePickIndex))
      v.colorOverride = SIMD2<Float>(packedColor, 0.0)
      vertices.append(v)
    }

    for r in 0..<ringCount
    {
      let curr: UInt32 = rimStart &+ UInt32(r)
      let next: UInt32 = rimStart &+ UInt32((r + 1) % ringCount)
      if flipNormal
      {
        indices.append(centerIdx); indices.append(curr); indices.append(next)
      }
      else
      {
        indices.append(centerIdx); indices.append(next); indices.append(curr)
      }
    }
  }

  private static func appendPolymerRingPlate(vertices: inout [RKVertex],
                                             indices: inout [UInt32],
                                             ringPoints: [SIMD3<Double>],
                                             halfThickness: Double,
                                             segmentPickIndex: Int,
                                             residuePickIndex: Int,
                                             color: SIMD3<Double>)
  {
    let count: Int = ringPoints.count
    guard count >= 3 else { return }

    let center: SIMD3<Double> = ringPoints.reduce(SIMD3<Double>(0.0, 0.0, 0.0), +) / Double(count)
    var normalAccum: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
    for i in 0..<count
    {
      let a: SIMD3<Double> = ringPoints[i] - center
      let b: SIMD3<Double> = ringPoints[(i + 1) % count] - center
      normalAccum += cross(a, b)
    }
    let normal: SIMD3<Double> = safeNormalize(normalAccum, fallback: SIMD3<Double>(0.0, 0.0, 1.0))
    let downNormal: SIMD3<Double> = -normal
    let topOffset: SIMD3<Double> = normal * halfThickness
    let bottomOffset: SIMD3<Double> = downNormal * halfThickness
    let packedColor: Float = RKVertex.packedColorOverride(red: color.x, green: color.y, blue: color.z)

    func makeVert(_ p: SIMD3<Double>, _ n: SIMD3<Double>) -> RKVertex
    {
      var v: RKVertex = RKVertex(position: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1.0),
                                 normal: SIMD4<Float>(Float(n.x), Float(n.y), Float(n.z), Float(segmentPickIndex)),
                                 st: SIMD2<Float>(0.5, 0.5))
      v.pad = SIMD2<Float>(0.0, Float(residuePickIndex))
      v.colorOverride = SIMD2<Float>(packedColor, 0.0)
      return v
    }

    let topCenter: UInt32 = UInt32(vertices.count)
    vertices.append(makeVert(center + topOffset, normal))
    let bottomCenter: UInt32 = UInt32(vertices.count)
    vertices.append(makeVert(center + bottomOffset, downNormal))

    var topRim: [UInt32] = []
    var bottomRim: [UInt32] = []
    topRim.reserveCapacity(count)
    bottomRim.reserveCapacity(count)

    for i in 0..<count
    {
      topRim.append(UInt32(vertices.count))
      vertices.append(makeVert(ringPoints[i] + topOffset, normal))
      bottomRim.append(UInt32(vertices.count))
      vertices.append(makeVert(ringPoints[i] + bottomOffset, downNormal))
    }

    for i in 0..<count
    {
      let next: Int = (i + 1) % count
      indices.append(topCenter); indices.append(topRim[i]); indices.append(topRim[next])
      indices.append(bottomCenter); indices.append(bottomRim[next]); indices.append(bottomRim[i])

      let edge: SIMD3<Double> = ringPoints[next] - ringPoints[i]
      let sideNormal: SIMD3<Double> = safeNormalize(cross(edge, normal), fallback: normal)
      let s0: UInt32 = UInt32(vertices.count)
      vertices.append(makeVert(ringPoints[i] + topOffset, sideNormal))
      let s1: UInt32 = UInt32(vertices.count)
      vertices.append(makeVert(ringPoints[next] + topOffset, sideNormal))
      let s2: UInt32 = UInt32(vertices.count)
      vertices.append(makeVert(ringPoints[i] + bottomOffset, sideNormal))
      let s3: UInt32 = UInt32(vertices.count)
      vertices.append(makeVert(ringPoints[next] + bottomOffset, sideNormal))
      indices.append(s0); indices.append(s3); indices.append(s1)
      indices.append(s0); indices.append(s2); indices.append(s3)
    }
  }

  private static func appendPolymerCylinder(vertices: inout [RKVertex],
                                            indices: inout [UInt32],
                                            start: SIMD3<Double>,
                                            end: SIMD3<Double>,
                                            radius: Double,
                                            segments: Int,
                                            segmentPickIndex: Int,
                                            residuePickIndex: Int,
                                            color: SIMD3<Double>)
  {
    let segCount: Int = max(segments, 6)
    let axis: SIMD3<Double> = end - start
    guard length_squared(axis) >= 1.0e-10 else { return }
    let tangent: SIMD3<Double> = normalize(axis)
    let ref: SIMD3<Double> = abs(tangent.z) < 0.9 ? SIMD3<Double>(0.0, 0.0, 1.0) : SIMD3<Double>(0.0, 1.0, 0.0)
    let bitangent: SIMD3<Double> = safeNormalize(cross(tangent, ref), fallback: SIMD3<Double>(1.0, 0.0, 0.0))
    let normalAxis: SIMD3<Double> = safeNormalize(cross(tangent, bitangent), fallback: SIMD3<Double>(0.0, 1.0, 0.0))
    let packedColor: Float = RKVertex.packedColorOverride(red: color.x, green: color.y, blue: color.z)

    let startBase: UInt32 = UInt32(vertices.count)
    for i in 0..<segCount
    {
      let angle: Double = 2.0 * Double.pi * Double(i) / Double(segCount)
      let radial: SIMD3<Double> = bitangent * cos(angle) + normalAxis * sin(angle)
      let p: SIMD3<Double> = start + radial * radius
      var v: RKVertex = RKVertex(position: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1.0),
                                 normal: SIMD4<Float>(Float(radial.x), Float(radial.y), Float(radial.z), Float(segmentPickIndex)),
                                 st: SIMD2<Float>(0.5, 0.5))
      v.pad = SIMD2<Float>(0.0, Float(residuePickIndex))
      v.colorOverride = SIMD2<Float>(packedColor, 0.0)
      vertices.append(v)
    }
    let endBase: UInt32 = UInt32(vertices.count)
    for i in 0..<segCount
    {
      let angle: Double = 2.0 * Double.pi * Double(i) / Double(segCount)
      let radial: SIMD3<Double> = bitangent * cos(angle) + normalAxis * sin(angle)
      let p: SIMD3<Double> = end + radial * radius
      var v: RKVertex = RKVertex(position: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1.0),
                                 normal: SIMD4<Float>(Float(radial.x), Float(radial.y), Float(radial.z), Float(segmentPickIndex)),
                                 st: SIMD2<Float>(0.5, 0.5))
      v.pad = SIMD2<Float>(0.0, Float(residuePickIndex))
      v.colorOverride = SIMD2<Float>(packedColor, 0.0)
      vertices.append(v)
    }

    for i in 0..<segCount
    {
      let next: UInt32 = UInt32((i + 1) % segCount)
      let s0: UInt32 = startBase &+ UInt32(i)
      let s1: UInt32 = startBase &+ next
      let e0: UInt32 = endBase &+ UInt32(i)
      let e1: UInt32 = endBase &+ next
      indices.append(s0); indices.append(s1); indices.append(e1)
      indices.append(s0); indices.append(e1); indices.append(e0)
    }
  }

  private static func appendPolymerTaperedCone(vertices: inout [RKVertex],
                                               indices: inout [UInt32],
                                               start: SIMD3<Double>,
                                               end: SIMD3<Double>,
                                               startRadius: Double,
                                               endRadius: Double,
                                               segments: Int,
                                               segmentPickIndex: Int,
                                               residuePickIndex: Int,
                                               color: SIMD3<Double>)
  {
    let segCount: Int = max(segments, 6)
    let axis: SIMD3<Double> = end - start
    let axisLenSq: Double = length_squared(axis)
    guard axisLenSq >= 1.0e-10 else { return }
    let axisLen: Double = sqrt(axisLenSq)
    let tangent: SIMD3<Double> = axis / axisLen
    let ref: SIMD3<Double> = abs(tangent.z) < 0.9 ? SIMD3<Double>(0.0, 0.0, 1.0) : SIMD3<Double>(0.0, 1.0, 0.0)
    let bitangent: SIMD3<Double> = safeNormalize(cross(tangent, ref), fallback: SIMD3<Double>(1.0, 0.0, 0.0))
    let normalAxis: SIMD3<Double> = safeNormalize(cross(tangent, bitangent), fallback: SIMD3<Double>(0.0, 1.0, 0.0))
    let slope: Double = (startRadius - endRadius) / axisLen
    let packedColor: Float = RKVertex.packedColorOverride(red: color.x, green: color.y, blue: color.z)

    let startBase: UInt32 = UInt32(vertices.count)
    for i in 0..<segCount
    {
      let angle: Double = 2.0 * Double.pi * Double(i) / Double(segCount)
      let radial: SIMD3<Double> = bitangent * cos(angle) + normalAxis * sin(angle)
      let n: SIMD3<Double> = safeNormalize(radial + tangent * slope, fallback: radial)
      let p: SIMD3<Double> = start + radial * startRadius
      var v: RKVertex = RKVertex(position: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1.0),
                                 normal: SIMD4<Float>(Float(n.x), Float(n.y), Float(n.z), Float(segmentPickIndex)),
                                 st: SIMD2<Float>(0.5, 0.5))
      v.pad = SIMD2<Float>(0.0, Float(residuePickIndex))
      v.colorOverride = SIMD2<Float>(packedColor, 0.0)
      vertices.append(v)
    }
    let endBase: UInt32 = UInt32(vertices.count)
    for i in 0..<segCount
    {
      let angle: Double = 2.0 * Double.pi * Double(i) / Double(segCount)
      let radial: SIMD3<Double> = bitangent * cos(angle) + normalAxis * sin(angle)
      let n: SIMD3<Double> = safeNormalize(radial + tangent * slope, fallback: radial)
      let p: SIMD3<Double> = end + radial * endRadius
      var v: RKVertex = RKVertex(position: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1.0),
                                 normal: SIMD4<Float>(Float(n.x), Float(n.y), Float(n.z), Float(segmentPickIndex)),
                                 st: SIMD2<Float>(0.5, 0.5))
      v.pad = SIMD2<Float>(0.0, Float(residuePickIndex))
      v.colorOverride = SIMD2<Float>(packedColor, 0.0)
      vertices.append(v)
    }

    for i in 0..<segCount
    {
      let next: UInt32 = UInt32((i + 1) % segCount)
      let s0: UInt32 = startBase &+ UInt32(i)
      let s1: UInt32 = startBase &+ next
      let e0: UInt32 = endBase &+ UInt32(i)
      let e1: UInt32 = endBase &+ next
      indices.append(s0); indices.append(s1); indices.append(e1)
      indices.append(s0); indices.append(e1); indices.append(e0)
    }
  }

  private static func appendPolymerSphere(vertices: inout [RKVertex],
                                          indices: inout [UInt32],
                                          center: SIMD3<Double>,
                                          radius: Double,
                                          latSegments: Int,
                                          lonSegments: Int,
                                          segmentPickIndex: Int,
                                          residuePickIndex: Int,
                                          color: SIMD3<Double>)
  {
    let latCount: Int = max(latSegments, 4)
    let lonCount: Int = max(lonSegments, 6)
    let packedColor: Float = RKVertex.packedColorOverride(red: color.x, green: color.y, blue: color.z)
    let baseVertex: UInt32 = UInt32(vertices.count)

    for lat in 0...latCount
    {
      let phi: Double = Double.pi * Double(lat) / Double(latCount)
      let sinPhi: Double = sin(phi)
      let cosPhi: Double = cos(phi)
      for lon in 0...lonCount
      {
        let theta: Double = 2.0 * Double.pi * Double(lon) / Double(lonCount)
        let n: SIMD3<Double> = SIMD3<Double>(sinPhi * cos(theta), cosPhi, sinPhi * sin(theta))
        let p: SIMD3<Double> = center + n * radius
        var v: RKVertex = RKVertex(position: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1.0),
                                   normal: SIMD4<Float>(Float(n.x), Float(n.y), Float(n.z), Float(segmentPickIndex)),
                                   st: SIMD2<Float>(0.5, 0.5))
        v.pad = SIMD2<Float>(0.0, Float(residuePickIndex))
        v.colorOverride = SIMD2<Float>(packedColor, 0.0)
        vertices.append(v)
      }
    }

    let stride: UInt32 = UInt32(lonCount + 1)
    for lat in 0..<latCount
    {
      for lon in 0..<lonCount
      {
        let a: UInt32 = baseVertex &+ UInt32(lat) &* stride &+ UInt32(lon)
        let b: UInt32 = a &+ 1
        let c: UInt32 = a &+ stride
        let d: UInt32 = c &+ 1
        indices.append(a); indices.append(c); indices.append(b)
        indices.append(b); indices.append(c); indices.append(d)
      }
    }
  }

  private static func rainbowColor(t: Double) -> SIMD3<Double>
  {
    let u: Double = max(0.0, min(1.0, t))
    // Smooth blue -> cyan -> green -> yellow -> red gradient
    let stops: [SIMD3<Double>] = [
      SIMD3<Double>(0.16, 0.34, 0.88),
      SIMD3<Double>(0.12, 0.72, 0.84),
      SIMD3<Double>(0.20, 0.76, 0.38),
      SIMD3<Double>(0.94, 0.78, 0.16),
      SIMD3<Double>(0.88, 0.24, 0.22)
    ]
    let scaled: Double = u * Double(stops.count - 1)
    let lo: Int = min(stops.count - 2, max(0, Int(floor(scaled))))
    let frac: Double = scaled - Double(lo)
    return stops[lo] * (1.0 - frac) + stops[lo + 1] * frac
  }

  private static func safeNormalize(_ v: SIMD3<Double>, fallback: SIMD3<Double>) -> SIMD3<Double>
  {
    let lenSq: Double = length_squared(v)
    guard lenSq > 1.0e-12 else { return fallback }
    return v / sqrt(lenSq)
  }
}
