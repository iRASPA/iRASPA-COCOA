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
