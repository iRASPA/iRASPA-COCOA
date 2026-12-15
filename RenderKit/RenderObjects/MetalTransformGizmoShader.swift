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
import Metal
import simd

public enum RKTransformGizmoMode: Int, Equatable
{
  case translate = 0
  case rotate = 1
}

public enum RKTransformGizmoHandle: Int, Equatable
{
  case translateX = 0
  case translateY = 1
  case translateZ = 2
  case rotateX = 3
  case rotateY = 4
  case rotateZ = 5
  case centerHub = 6

  public var axisIndex: Int
  {
    switch self
    {
    case .translateX, .rotateX: return 0
    case .translateY, .rotateY: return 1
    case .translateZ, .rotateZ: return 2
    case .centerHub: return 0
    }
  }

  public var isRotation: Bool
  {
    switch self
    {
    case .rotateX, .rotateY, .rotateZ: return true
    case .translateX, .translateY, .translateZ, .centerHub: return false
    }
  }

  public var isCenterHub: Bool
  {
    return self == .centerHub
  }

  public var axisLabel: String
  {
    switch self
    {
    case .translateX, .rotateX: return "X"
    case .translateY, .rotateY: return "Y"
    case .translateZ, .rotateZ: return "Z"
    case .centerHub: return ""
    }
  }
}

public struct RKTransformGizmoState: Equatable
{
  public var isVisible: Bool = false
  public var mode: RKTransformGizmoMode = .translate
  public var canRotate: Bool = false
  public var center: SIMD3<Double> = .zero
  /// World-space scale (in Å) derived from the selected atoms so the gizmo scales naturally with camera zoom.
  public var worldScale: Double = 2.5
  /// Columns are the local X, Y, Z unit axes (identity for Cartesian, Wyckoff subspace, or principal axes for Body-Frame).
  public var axes: double3x3 = double3x3(diagonal: SIMD3<Double>(1, 1, 1))
  /// Per-axis enable flags (e.g. restricted by Wyckoff site symmetry in non-P1 spacegroups).
  public var allowAxisX: Bool = true
  public var allowAxisY: Bool = true
  public var allowAxisZ: Bool = true
  public var hoveredHandle: RKTransformGizmoHandle? = nil
  public var activeHandle: RKTransformGizmoHandle? = nil

  public init(isVisible: Bool = false,
              mode: RKTransformGizmoMode = .translate,
              canRotate: Bool = false,
              center: SIMD3<Double> = .zero,
              worldScale: Double = 2.5,
              axes: double3x3 = double3x3(diagonal: SIMD3<Double>(1, 1, 1)),
              allowAxisX: Bool = true,
              allowAxisY: Bool = true,
              allowAxisZ: Bool = true,
              hoveredHandle: RKTransformGizmoHandle? = nil,
              activeHandle: RKTransformGizmoHandle? = nil)
  {
    self.isVisible = isVisible
    self.mode = mode
    self.canRotate = canRotate
    self.center = center
    self.worldScale = worldScale
    self.axes = axes
    self.allowAxisX = allowAxisX
    self.allowAxisY = allowAxisY
    self.allowAxisZ = allowAxisZ
    self.hoveredHandle = hoveredHandle
    self.activeHandle = activeHandle
  }

  public func isAxisAllowed(_ index: Int) -> Bool
  {
    switch index
    {
    case 0: return allowAxisX
    case 1: return allowAxisY
    case 2: return allowAxisZ
    default: return false
    }
  }

  public var allowedAxisCount: Int
  {
    return (allowAxisX ? 1 : 0) + (allowAxisY ? 1 : 0) + (allowAxisZ ? 1 : 0)
  }
}

/// Renders an interactive 3D Transform Gizmo (X/Y/Z translation arrows or rotation gimbal rings)
/// at world-space scale over the current atom selection.
public final class MetalTransformGizmoShader
{
  private var pipeline: MTLRenderPipelineState? = nil
  private var gizmoDepthState: MTLDepthStencilState? = nil

  private var gizmoVertexBuffer: MTLBuffer? = nil
  private var gizmoIndexBuffer: MTLBuffer? = nil
  private var gizmoIndexCount: Int = 0

  public var gizmoState: RKTransformGizmoState = RKTransformGizmoState()
  private var lastBuiltGizmoState: RKTransformGizmoState? = nil
  private var lastBuiltGizmoScale: Double = -1.0

  public init() {}

  public func buildPipeLine(device: MTLDevice, library: MTLLibrary, vertexDescriptor: MTLVertexDescriptor, maximumNumberOfSamples: Int)
  {
    let desc: MTLRenderPipelineDescriptor = MTLRenderPipelineDescriptor()
    desc.colorAttachments[0].pixelFormat = .rgba16Float
    desc.colorAttachments[0].isBlendingEnabled = true
    desc.colorAttachments[0].rgbBlendOperation = .add
    desc.colorAttachments[0].alphaBlendOperation = .add
    desc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
    desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
    desc.colorAttachments[0].sourceAlphaBlendFactor = .one
    desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
    desc.rasterSampleCount = maximumNumberOfSamples
    desc.depthAttachmentPixelFormat = .depth32Float_stencil8
    desc.stencilAttachmentPixelFormat = .depth32Float_stencil8
    desc.vertexFunction = library.makeFunction(name: "TransformGizmoVertexShader")
    desc.fragmentFunction = library.makeFunction(name: "TransformGizmoFragmentShader")
    desc.vertexDescriptor = vertexDescriptor

    do
    {
      self.pipeline = try device.makeRenderPipelineState(descriptor: desc)
    }
    catch
    {
      print("MetalTransformGizmoShader pipeline creation failed: \(error)")
    }

    let gizmoDepth: MTLDepthStencilDescriptor = MTLDepthStencilDescriptor()
    gizmoDepth.depthCompareFunction = .lessEqual
    gizmoDepth.isDepthWriteEnabled = true
    let stencilDesc: MTLStencilDescriptor = MTLStencilDescriptor()
    stencilDesc.stencilCompareFunction = .always
    stencilDesc.stencilFailureOperation = .keep
    stencilDesc.depthFailureOperation = .keep
    stencilDesc.depthStencilPassOperation = .replace
    stencilDesc.writeMask = 0xFF
    gizmoDepth.frontFaceStencil = stencilDesc
    gizmoDepth.backFaceStencil = stencilDesc
    self.gizmoDepthState = device.makeDepthStencilState(descriptor: gizmoDepth)
  }

  /// Reference world-space scale (in Å) matching a single-atom selection, used to keep
  /// arrow shafts, arrowheads, ring tubes, and the center hub at a constant sleek thickness
  /// even when selected atoms are far apart.
  private static let fixedThicknessRefScale: Double = 2.0

  public static func hitTestTransformGizmo(rayOrigin: SIMD3<Double>,
                                           rayDirection: SIMD3<Double>,
                                           state: RKTransformGizmoState) -> RKTransformGizmoHandle?
  {
    let scale: Double = state.worldScale
    guard state.isVisible && scale > 1e-5 else { return nil }
    let ref: Double = fixedThicknessRefScale
    let rd: SIMD3<Double> = normalize(rayDirection)
    let arrowLen: Double = scale * 1.18
    let ringRadius: Double = scale * 0.72
    let arrowTol: Double = ref * 0.18
    let ringTol: Double = ref * 0.14
    let hubTol: Double = ref * 0.17

    let axes: [SIMD3<Double>] = [
      normalize(state.axes.columns.0),
      normalize(state.axes.columns.1),
      normalize(state.axes.columns.2)
    ]

    var bestHandle: RKTransformGizmoHandle? = nil
    var bestScore: Double = Double.greatestFiniteMagnitude
    var bestRayT: Double = Double.greatestFiniteMagnitude

    let effectiveMode: RKTransformGizmoMode = (state.mode == .rotate && state.canRotate) ? .rotate : .translate

    switch effectiveMode
    {
    case .translate:
      let transHandles: [RKTransformGizmoHandle] = [.translateX, .translateY, .translateZ]
      let depthMargin: Double = ref * 0.10
      let isBidirectional: Bool = (state.allowedAxisCount == 1)
      for i in 0..<3
      {
        guard state.isAxisAllowed(i) else { continue }
        let segments: [(SIMD3<Double>, SIMD3<Double>)] = isBidirectional
          ? [
              (state.center + axes[i] * (ref * 0.20), state.center + axes[i] * arrowLen),
              (state.center - axes[i] * (ref * 0.20), state.center - axes[i] * arrowLen)
            ]
          : [
              (state.center + axes[i] * (ref * 0.20), state.center + axes[i] * arrowLen)
            ]
        for (p0, p1) in segments
        {
          let hit = closestDistanceAndRayT(rayOrigin: rayOrigin, rayDir: rd, segA: p0, segB: p1)
          if hit.distance < arrowTol
          {
            let isBetter: Bool = (bestHandle == nil)
              || (hit.rayT + depthMargin < bestRayT)
              || (abs(hit.rayT - bestRayT) <= depthMargin && hit.distance < bestScore)
            if isBetter
            {
              bestScore = hit.distance
              bestRayT = hit.rayT
              bestHandle = transHandles[i]
            }
          }
        }
      }

    case .rotate:
      let rotHandles: [RKTransformGizmoHandle] = [.rotateX, .rotateY, .rotateZ]
      let depthMargin: Double = ref * 0.10
      for i in 0..<3
      {
        guard state.isAxisAllowed(i) else { continue }
        let u: SIMD3<Double> = axes[(i + 1) % 3]
        let v: SIMD3<Double> = axes[(i + 2) % 3]
        if let hit = closestHitOnRing(rayOrigin: rayOrigin, rayDir: rd, center: state.center, uAxis: u, vAxis: v, radius: ringRadius, tolerance: ringTol)
        {
          let isBetter: Bool = (bestHandle == nil)
            || (hit.rayT + depthMargin < bestRayT)
            || (abs(hit.rayT - bestRayT) <= depthMargin && hit.distance < bestScore)
          if isBetter
          {
            bestScore = hit.distance
            bestRayT = hit.rayT
            bestHandle = rotHandles[i]
          }
        }
      }
    }

    if state.canRotate
    {
      let toCenter: SIMD3<Double> = state.center - rayOrigin
      let hubT: Double = max(0.0, dot(toCenter, rd))
      let hubDist: Double = length((rayOrigin + rd * hubT) - state.center)
      if hubDist < hubTol && (bestHandle == nil || hubT - ref * 0.125 <= bestRayT)
      {
        return .centerHub
      }
    }

    return bestHandle
  }

  public static func closestPointOnRing(rayOrigin: SIMD3<Double>,
                                        rayDirection: SIMD3<Double>,
                                        center: SIMD3<Double>,
                                        uAxis: SIMD3<Double>,
                                        vAxis: SIMD3<Double>,
                                        radius: Double) -> SIMD3<Double>
  {
    let rd: SIMD3<Double> = normalize(rayDirection)
    if let hit = closestHitOnRing(rayOrigin: rayOrigin, rayDir: rd, center: center, uAxis: uAxis, vAxis: vAxis, radius: radius, tolerance: Double.greatestFiniteMagnitude)
    {
      return hit.ringPoint
    }
    return center + uAxis * radius
  }

  private static func closestHitOnRing(rayOrigin: SIMD3<Double>,
                                       rayDir: SIMD3<Double>,
                                       center: SIMD3<Double>,
                                       uAxis: SIMD3<Double>,
                                       vAxis: SIMD3<Double>,
                                       radius: Double,
                                       tolerance: Double) -> (distance: Double, rayT: Double, ringPoint: SIMD3<Double>)?
  {
    let segments: Int = 64
    let step: Double = 2.0 * .pi / Double(segments)
    var prev: SIMD3<Double> = center + uAxis * radius
    var bestDist: Double = Double.greatestFiniteMagnitude
    var bestRayT: Double = Double.greatestFiniteMagnitude
    var bestPoint: SIMD3<Double> = prev
    var found: Bool = false

    for s in 1...segments
    {
      let th: Double = Double(s) * step
      let curr: SIMD3<Double> = center + (uAxis * cos(th) + vAxis * sin(th)) * radius
      let hit = closestDistanceAndRayT(rayOrigin: rayOrigin, rayDir: rayDir, segA: prev, segB: curr)
      if hit.distance < tolerance
      {
        let depthMargin: Double = fixedThicknessRefScale * 0.10
        let isBetter: Bool = !found
          || (hit.rayT + depthMargin < bestRayT)
          || (abs(hit.rayT - bestRayT) <= depthMargin && hit.distance < bestDist)
        if isBetter
        {
          found = true
          bestDist = hit.distance
          bestRayT = hit.rayT
          bestPoint = hit.segPoint
        }
      }
      prev = curr
    }

    return found ? (bestDist, bestRayT, bestPoint) : nil
  }

  private static func closestDistanceAndRayT(rayOrigin: SIMD3<Double>,
                                             rayDir: SIMD3<Double>,
                                             segA: SIMD3<Double>,
                                             segB: SIMD3<Double>) -> (distance: Double, rayT: Double, segPoint: SIMD3<Double>)
  {
    let u: SIMD3<Double> = rayDir
    let v: SIMD3<Double> = segB - segA
    let w: SIMD3<Double> = rayOrigin - segA
    let a: Double = dot(u, u)
    let b: Double = dot(u, v)
    let c: Double = dot(v, v)
    let d: Double = dot(u, w)
    let e: Double = dot(v, w)
    let denom: Double = a * c - b * b

    var sN: Double = 0.0
    var tN: Double = 0.0
    var tD: Double = denom

    if denom < 1e-8
    {
      tN = e
      tD = c
    }
    else
    {
      sN = (b * e - c * d)
      tN = (a * e - b * d)
      if sN < 0.0
      {
        sN = 0.0
        tN = e
        tD = c
      }
    }

    if tN < 0.0
    {
      tN = 0.0
      sN = max(0.0, -d)
    }
    else if tN > tD
    {
      tN = tD
      sN = max(0.0, -d + b)
    }

    let sc: Double = max(0.0, (abs(sN) < 1e-8) ? 0.0 : (sN / max(1e-8, denom < 1e-8 ? a : denom)))
    let tc: Double = min(1.0, max(0.0, (abs(tN) < 1e-8) ? 0.0 : (tN / max(1e-8, tD))))
    let closestOnRay: SIMD3<Double> = rayOrigin + u * sc
    let closestOnSeg: SIMD3<Double> = segA + v * tc
    return (length(closestOnRay - closestOnSeg), sc, closestOnSeg)
  }

  private func rebuildGizmoBuffersIfNeeded(device: MTLDevice, scale: Double)
  {
    guard gizmoState.isVisible else
    {
      gizmoVertexBuffer = nil
      gizmoIndexBuffer = nil
      gizmoIndexCount = 0
      lastBuiltGizmoState = nil
      return
    }
    if lastBuiltGizmoState == gizmoState && abs(lastBuiltGizmoScale - scale) < scale * 0.02 && gizmoIndexCount > 0
    {
      return
    }
    lastBuiltGizmoState = gizmoState
    lastBuiltGizmoScale = scale

    var verts: [RKPrimitiveVertex] = []
    var idxs: [UInt32] = []

    let c: SIMD3<Double> = gizmoState.center
    let ax: [SIMD3<Double>] = [
      normalize(gizmoState.axes.columns.0),
      normalize(gizmoState.axes.columns.1),
      normalize(gizmoState.axes.columns.2)
    ]

    let baseColors: [SIMD4<Float>] = [
      SIMD4<Float>(0.95, 0.24, 0.24, 1.0),
      SIMD4<Float>(0.22, 0.82, 0.34, 1.0),
      SIMD4<Float>(0.24, 0.54, 0.98, 1.0)
    ]
    let highlightColor: SIMD4<Float> = SIMD4<Float>(1.0, 0.88, 0.25, 1.0)

    let transHandles: [RKTransformGizmoHandle] = [.translateX, .translateY, .translateZ]
    let rotHandles: [RKTransformGizmoHandle] = [.rotateX, .rotateY, .rotateZ]

    let ref: Double = Self.fixedThicknessRefScale
    let arrowLen: Double = scale * 1.18
    let tipLen: Double = ref * 0.30
    let shaftLen: Double = max(ref * 0.50, arrowLen - tipLen)
    let shaftRadius: Double = ref * 0.056
    let tipRadius: Double = ref * 0.135
    let ringRadius: Double = scale * 0.72
    let ringTubeRadius: Double = ref * 0.048

    let isHubActive: Bool = gizmoState.canRotate && (gizmoState.activeHandle == .centerHub || gizmoState.hoveredHandle == .centerHub)
    let hubColor: SIMD4<Float> = isHubActive ? highlightColor : SIMD4<Float>(0.96, 0.96, 0.98, 1.0)
    let hubRadius: Double = isHubActive ? ref * 0.15 : ref * 0.125
    Self.appendSphere(center: c, radius: hubRadius, color: hubColor, stacks: 14, slices: 20, vertices: &verts, indices: &idxs)

    let effectiveMode: RKTransformGizmoMode = (gizmoState.mode == .rotate && gizmoState.canRotate) ? .rotate : .translate

    switch effectiveMode
    {
    case .translate:
      let isBidirectional: Bool = (gizmoState.allowedAxisCount == 1)
      for i in 0..<3
      {
        guard gizmoState.isAxisAllowed(i) else { continue }
        let isTransActive: Bool = (gizmoState.activeHandle == transHandles[i] || gizmoState.hoveredHandle == transHandles[i])
        let tColor: SIMD4<Float> = isTransActive ? highlightColor : baseColors[i]
        let rShaft: Double = isTransActive ? shaftRadius * 1.25 : shaftRadius
        let rTip: Double = isTransActive ? tipRadius * 1.18 : tipRadius
        let directions: [Double] = isBidirectional ? [1.0, -1.0] : [1.0]
        for dirSign in directions
        {
          let dir: SIMD3<Double> = ax[i] * dirSign
          let pStart: SIMD3<Double> = c + dir * (ref * 0.11)
          let pShaftEnd: SIMD3<Double> = c + dir * shaftLen
          let pTipEnd: SIMD3<Double> = c + dir * (shaftLen + tipLen)
          Self.appendCylinder(from: pStart, to: pShaftEnd, radius: rShaft, color: tColor, slices: 18, vertices: &verts, indices: &idxs)
          Self.appendCone(baseCenter: pShaftEnd, tip: pTipEnd, baseRadius: rTip, color: tColor, slices: 20, vertices: &verts, indices: &idxs)
        }
      }

    case .rotate:
      for i in 0..<3
      {
        guard gizmoState.isAxisAllowed(i) else { continue }
        let isRotActive: Bool = (gizmoState.activeHandle == rotHandles[i] || gizmoState.hoveredHandle == rotHandles[i])
        let rColor: SIMD4<Float> = isRotActive ? highlightColor : baseColors[i]
        let u: SIMD3<Double> = ax[(i + 1) % 3]
        let v: SIMD3<Double> = ax[(i + 2) % 3]
        Self.appendTorusRing(center: c, uAxis: u, vAxis: v, majorRadius: ringRadius, minorRadius: isRotActive ? ringTubeRadius * 1.3 : ringTubeRadius, color: rColor, majorSegments: 64, minorSegments: 12, vertices: &verts, indices: &idxs)
      }
    }

    gizmoVertexBuffer = device.makeBuffer(bytes: verts, length: MemoryLayout<RKPrimitiveVertex>.stride * verts.count, options: RKMetal.hostStorage)
    gizmoIndexBuffer = device.makeBuffer(bytes: idxs, length: MemoryLayout<UInt32>.stride * idxs.count, options: RKMetal.hostStorage)
    gizmoIndexCount = idxs.count
  }

  public func renderWithEncoder(_ commandEncoder: MTLRenderCommandEncoder,
                                device: MTLDevice,
                                frameUniformBuffer: MTLBuffer,
                                camera: RKCamera?)
  {
    guard gizmoState.isVisible,
          let pipeline: MTLRenderPipelineState = pipeline,
          let depth: MTLDepthStencilState = gizmoDepthState else { return }

    rebuildGizmoBuffersIfNeeded(device: device, scale: gizmoState.worldScale)

    if gizmoIndexCount > 0, let vb: MTLBuffer = gizmoVertexBuffer, let ib: MTLBuffer = gizmoIndexBuffer
    {
      commandEncoder.setRenderPipelineState(pipeline)
      commandEncoder.setDepthStencilState(depth)
      commandEncoder.setStencilReferenceValue(0)
      commandEncoder.setCullMode(.none)
      commandEncoder.setVertexBuffer(vb, offset: 0, index: 0)
      commandEncoder.setVertexBuffer(frameUniformBuffer, offset: 0, index: 1)
      commandEncoder.drawIndexedPrimitives(type: .triangle, indexCount: gizmoIndexCount, indexType: .uint32, indexBuffer: ib, indexBufferOffset: 0)
    }
  }

  private static func appendSphere(center: SIMD3<Double>, radius: Double, color: SIMD4<Float>, stacks: Int, slices: Int, vertices: inout [RKPrimitiveVertex], indices: inout [UInt32])
  {
    let base: UInt32 = UInt32(vertices.count)
    for st in 0...stacks
    {
      let phi: Double = Double(st) * .pi / Double(stacks)
      let sp: Double = sin(phi)
      let cp: Double = cos(phi)
      for sl in 0...slices
      {
        let th: Double = Double(sl) * 2.0 * .pi / Double(slices)
        let nx: Double = cos(th) * sp
        let ny: Double = sin(th) * sp
        let nz: Double = cp
        let p: SIMD3<Double> = center + SIMD3<Double>(nx, ny, nz) * radius
        vertices.append(RKPrimitiveVertex(
          position: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1.0),
          normal: SIMD4<Float>(Float(nx), Float(ny), Float(nz), 0.0),
          color: color,
          st: SIMD2<Float>(0, 0)
        ))
      }
    }
    let stride: UInt32 = UInt32(slices + 1)
    for st in 0..<stacks
    {
      for sl in 0..<slices
      {
        let i0: UInt32 = base + UInt32(st) * stride + UInt32(sl)
        let i1: UInt32 = i0 + 1
        let i2: UInt32 = i0 + stride
        let i3: UInt32 = i2 + 1
        indices.append(contentsOf: [i0, i2, i1, i1, i2, i3])
      }
    }
  }

  private static func appendCylinder(from a: SIMD3<Double>, to b: SIMD3<Double>, radius: Double, color: SIMD4<Float>, slices: Int, vertices: inout [RKPrimitiveVertex], indices: inout [UInt32])
  {
    let diff: SIMD3<Double> = b - a
    guard length(diff) > 1e-5 else { return }
    let axis: SIMD3<Double> = normalize(diff)
    let ref: SIMD3<Double> = abs(axis.x) < 0.85 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 1, 0)
    let u: SIMD3<Double> = normalize(cross(axis, ref))
    let v: SIMD3<Double> = normalize(cross(axis, u))

    let base: UInt32 = UInt32(vertices.count)
    for sl in 0...slices
    {
      let th: Double = Double(sl) * 2.0 * .pi / Double(slices)
      let n: SIMD3<Double> = u * cos(th) + v * sin(th)
      let pA: SIMD3<Double> = a + n * radius
      let pB: SIMD3<Double> = b + n * radius
      let nf: SIMD4<Float> = SIMD4<Float>(Float(n.x), Float(n.y), Float(n.z), 0.0)
      vertices.append(RKPrimitiveVertex(position: SIMD4<Float>(Float(pA.x), Float(pA.y), Float(pA.z), 1.0), normal: nf, color: color, st: .zero))
      vertices.append(RKPrimitiveVertex(position: SIMD4<Float>(Float(pB.x), Float(pB.y), Float(pB.z), 1.0), normal: nf, color: color, st: .zero))
    }
    for sl in 0..<slices
    {
      let i0: UInt32 = base + UInt32(sl * 2)
      indices.append(contentsOf: [i0, i0 + 1, i0 + 2, i0 + 2, i0 + 1, i0 + 3])
    }
  }

  private static func appendCone(baseCenter: SIMD3<Double>, tip: SIMD3<Double>, baseRadius: Double, color: SIMD4<Float>, slices: Int, vertices: inout [RKPrimitiveVertex], indices: inout [UInt32])
  {
    let diff: SIMD3<Double> = tip - baseCenter
    let h: Double = length(diff)
    guard h > 1e-5 else { return }
    let axis: SIMD3<Double> = diff / h
    let ref: SIMD3<Double> = abs(axis.x) < 0.85 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 1, 0)
    let u: SIMD3<Double> = normalize(cross(axis, ref))
    let v: SIMD3<Double> = normalize(cross(axis, u))

    let tipIndex: UInt32 = UInt32(vertices.count)
    vertices.append(RKPrimitiveVertex(
      position: SIMD4<Float>(Float(tip.x), Float(tip.y), Float(tip.z), 1.0),
      normal: SIMD4<Float>(Float(axis.x), Float(axis.y), Float(axis.z), 0.0),
      color: color, st: .zero
    ))
    let ringStart: UInt32 = UInt32(vertices.count)
    for sl in 0...slices
    {
      let th: Double = Double(sl) * 2.0 * .pi / Double(slices)
      let radial: SIMD3<Double> = u * cos(th) + v * sin(th)
      let n: SIMD3<Double> = normalize(radial * h + axis * baseRadius)
      let p: SIMD3<Double> = baseCenter + radial * baseRadius
      vertices.append(RKPrimitiveVertex(
        position: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1.0),
        normal: SIMD4<Float>(Float(n.x), Float(n.y), Float(n.z), 0.0),
        color: color, st: .zero
      ))
    }
    for sl in 0..<slices
    {
      indices.append(contentsOf: [tipIndex, ringStart + UInt32(sl), ringStart + UInt32(sl + 1)])
    }

    // Solid base cap so arrowheads look closed when viewed from behind
    let baseNormal: SIMD4<Float> = SIMD4<Float>(Float(-axis.x), Float(-axis.y), Float(-axis.z), 0.0)
    let capCenterIndex: UInt32 = UInt32(vertices.count)
    vertices.append(RKPrimitiveVertex(
      position: SIMD4<Float>(Float(baseCenter.x), Float(baseCenter.y), Float(baseCenter.z), 1.0),
      normal: baseNormal,
      color: color, st: .zero
    ))
    let capRingStart: UInt32 = UInt32(vertices.count)
    for sl in 0...slices
    {
      let th: Double = Double(sl) * 2.0 * .pi / Double(slices)
      let radial: SIMD3<Double> = u * cos(th) + v * sin(th)
      let p: SIMD3<Double> = baseCenter + radial * baseRadius
      vertices.append(RKPrimitiveVertex(
        position: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1.0),
        normal: baseNormal,
        color: color, st: .zero
      ))
    }
    for sl in 0..<slices
    {
      indices.append(contentsOf: [capCenterIndex, capRingStart + UInt32(sl + 1), capRingStart + UInt32(sl)])
    }
  }

  private static func appendTorusRing(center: SIMD3<Double>, uAxis: SIMD3<Double>, vAxis: SIMD3<Double>, majorRadius: Double, minorRadius: Double, color: SIMD4<Float>, majorSegments: Int, minorSegments: Int, vertices: inout [RKPrimitiveVertex], indices: inout [UInt32])
  {
    let wAxis: SIMD3<Double> = normalize(cross(uAxis, vAxis))
    let base: UInt32 = UInt32(vertices.count)
    for i in 0...majorSegments
    {
      let th: Double = Double(i) * 2.0 * .pi / Double(majorSegments)
      let radial: SIMD3<Double> = uAxis * cos(th) + vAxis * sin(th)
      let ringCenter: SIMD3<Double> = center + radial * majorRadius
      for j in 0...minorSegments
      {
        let ph: Double = Double(j) * 2.0 * .pi / Double(minorSegments)
        let n: SIMD3<Double> = radial * cos(ph) + wAxis * sin(ph)
        let p: SIMD3<Double> = ringCenter + n * minorRadius
        vertices.append(RKPrimitiveVertex(
          position: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1.0),
          normal: SIMD4<Float>(Float(n.x), Float(n.y), Float(n.z), 0.0),
          color: color, st: .zero
        ))
      }
    }
    let stride: UInt32 = UInt32(minorSegments + 1)
    for i in 0..<majorSegments
    {
      for j in 0..<minorSegments
      {
        let i0: UInt32 = base + UInt32(i) * stride + UInt32(j)
        let i1: UInt32 = i0 + 1
        let i2: UInt32 = i0 + stride
        let i3: UInt32 = i2 + 1
        indices.append(contentsOf: [i0, i2, i1, i1, i2, i3])
      }
    }
  }
}
