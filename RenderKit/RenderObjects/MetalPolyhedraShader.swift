/*************************************************************************************************************
 The MIT License
 
 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.
 
 D.Dubbeldam@uva.nl      http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 J.Vreede@uva.nl      https://www.uva.nl/en/profile/v/r/j.vreede/j.vreede.html
 S.Calero@tue.nl         https://www.tue.nl/en/research/researchers/sofia-calero/
 t.j.h.vlugt@tudelft.nl  http://homepage.tudelft.nl/v9k6y
 
 Permission is hereby granted, free of charge, to any person
 obtaining a copy of this software and associated documentation
 files (the "Software"), to deal in the Software without
 restriction, including without limitation the rights to use,
 copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the
 Software is furnished to do so, subject to the following
 conditions:
 
 The above copyright notice and this permission notice shall be
 included in all copies or substantial portions of the Software.
 
 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
 OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
 NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
 HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
 OTHER DEALINGS IN THE SOFTWARE.
 *************************************************************************************************************/

import Foundation
import Metal

private struct RKPolyhedronRangeUniforms
{
  var color: SIMD4<Float>
  var opacity: Float
  var clipToUnitCell: UInt32
  var shininess: Float
  var edgeStrength: Float
}

/// Renders generic translucent polyhedra attached to any `RKRenderPolyhedraSource` structure.
///
/// Drawn in the transparent pass with depth testing enabled and depth writing disabled, using a
/// two-pass back-then-front cull order so inner back walls blend cleanly beneath outer front walls.
class MetalPolyhedraShader
{
  private struct StructureBuffers
  {
    let vertexBuffer: MTLBuffer
    let indexBuffer: MTLBuffer
    let replicaBuffer: MTLBuffer
    let replicaCount: Int
    let indexCount: Int
  }

  var renderDataSource: RKRenderDataSource? = nil
  var renderStructures: [[RKRenderObject]] = [[]]

  var pipeLine: MTLRenderPipelineState! = nil
  var depthState: MTLDepthStencilState! = nil
  private var structureBuffers: [[StructureBuffers?]] = []

  public func buildPipeLine(device: MTLDevice, library: MTLLibrary, maximumNumberOfSamples: Int)
  {
    let depthStateDescriptor: MTLDepthStencilDescriptor = MTLDepthStencilDescriptor()
    depthStateDescriptor.depthCompareFunction = MTLCompareFunction.lessEqual
    depthStateDescriptor.isDepthWriteEnabled = false
    depthState = device.makeDepthStencilState(descriptor: depthStateDescriptor)

    let pipelineDescriptor: MTLRenderPipelineDescriptor = MTLRenderPipelineDescriptor()
    pipelineDescriptor.colorAttachments[0].pixelFormat = MTLPixelFormat.rgba16Float
    pipelineDescriptor.vertexFunction = library.makeFunction(name: "PolyhedraVertexShader")!
    pipelineDescriptor.fragmentFunction = library.makeFunction(name: "PolyhedraFragmentShader")!
    pipelineDescriptor.sampleCount = maximumNumberOfSamples
    pipelineDescriptor.depthAttachmentPixelFormat = MTLPixelFormat.depth32Float_stencil8
    pipelineDescriptor.stencilAttachmentPixelFormat = MTLPixelFormat.depth32Float_stencil8
    pipelineDescriptor.colorAttachments[0].isBlendingEnabled = true
    pipelineDescriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperation.add
    pipelineDescriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperation.add
    pipelineDescriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactor.one
    pipelineDescriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactor.one
    pipelineDescriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactor.oneMinusSourceAlpha
    pipelineDescriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactor.oneMinusSourceAlpha

    do
    {
      self.pipeLine = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
    }
    catch
    {
      fatalError("Error occurred when creating polyhedra render pipeline state \(error)")
    }
  }

  public func buildVertexBuffers(device: MTLDevice)
  {
    guard renderDataSource != nil else { return }

    structureBuffers = []
    for i in 0..<self.renderStructures.count
    {
      let structures: [RKRenderObject] = renderStructures[i]
      var sceneBuffers: [StructureBuffers?] = []

      if structures.isEmpty
      {
        sceneBuffers.append(nil)
      }
      else
      {
        for structure in structures
        {
          guard let source: RKRenderPolyhedraSource = structure as? RKRenderPolyhedraSource else
          {
            sceneBuffers.append(nil)
            continue
          }

          let vertices: [RKPrimitiveVertex] = source.polyhedraVertices
          let indices: [UInt32] = source.polyhedraIndices
          guard !vertices.isEmpty, !indices.isEmpty else
          {
            sceneBuffers.append(nil)
            continue
          }

          let shifts: [SIMD4<Float>] = source.polyhedraReplicaShifts.isEmpty
            ? [SIMD4<Float>(0.0, 0.0, 0.0, 0.0)]
            : source.polyhedraReplicaShifts

          guard let vBuf: MTLBuffer = device.makeBuffer(
                  bytes: vertices,
                  length: MemoryLayout<RKPrimitiveVertex>.stride * vertices.count,
                  options: RKMetal.hostStorage),
                let iBuf: MTLBuffer = device.makeBuffer(
                  bytes: indices,
                  length: MemoryLayout<UInt32>.stride * indices.count,
                  options: RKMetal.hostStorage),
                let rBuf: MTLBuffer = device.makeBuffer(
                  bytes: shifts,
                  length: MemoryLayout<SIMD4<Float>>.stride * shifts.count,
                  options: RKMetal.hostStorage)
          else
          {
            sceneBuffers.append(nil)
            continue
          }

          sceneBuffers.append(StructureBuffers(
            vertexBuffer: vBuf,
            indexBuffer: iBuf,
            replicaBuffer: rBuf,
            replicaCount: shifts.count,
            indexCount: indices.count))
        }
      }
      structureBuffers.append(sceneBuffers)
    }
  }

  public func renderWithEncoder(
    _ commandEncoder: MTLRenderCommandEncoder,
    sceneIndex: Int,
    movieIndex: Int,
    structureIndex: Int,
    frameUniformBuffer: MTLBuffer,
    structureUniformBuffers: MTLBuffer?,
    lightUniformBuffers: MTLBuffer?)
  {
    guard sceneIndex < self.renderStructures.count,
          movieIndex < self.renderStructures[sceneIndex].count,
          let source: RKRenderPolyhedraSource = self.renderStructures[sceneIndex][movieIndex] as? RKRenderPolyhedraSource,
          source.isVisible,
          source.drawPolyhedra,
          let buffers: StructureBuffers = self.buffersFor(sceneIndex: sceneIndex, movieIndex: movieIndex),
          buffers.replicaCount > 0,
          buffers.indexCount > 0
    else { return }

    let ranges: [RKPolyhedronDrawRange] = source.polyhedraDrawRanges
    guard ranges.contains(where: { $0.isVisible && $0.indexCount > 0 }) else { return }

    commandEncoder.setDepthStencilState(depthState)
    commandEncoder.setRenderPipelineState(pipeLine)
    commandEncoder.setVertexBuffer(buffers.vertexBuffer, offset: 0, index: 0)
    commandEncoder.setVertexBuffer(buffers.replicaBuffer, offset: 0, index: 1)
    commandEncoder.setVertexBuffer(frameUniformBuffer, offset: 0, index: 2)
    commandEncoder.setVertexBuffer(structureUniformBuffers, offset: structureIndex * MemoryLayout<RKStructureUniforms>.stride, index: 3)

    commandEncoder.setFragmentBuffer(structureUniformBuffers, offset: structureIndex * MemoryLayout<RKStructureUniforms>.stride, index: 0)
    commandEncoder.setFragmentBuffer(frameUniformBuffer, offset: 0, index: 1)
    commandEncoder.setFragmentBuffer(lightUniformBuffers, offset: 0, index: 2)

    let opacity: Float = Float(max(0.0, min(1.0, source.polyhedraOpacity)))
    let clipToUnitCell: UInt32 = source.polyhedraClipToUnitCell ? 1 : 0
    let edgeStrength: Float = Float(max(0.0, min(1.0, source.polyhedraEdgeStrength)))

    // Back faces of all visible ranges first, then front faces, so far walls blend underneath near walls.
    let cullPasses: [MTLCullMode] = [.front, .back]
    for cullMode in cullPasses
    {
      commandEncoder.setCullMode(cullMode)
      for range in ranges
      {
        guard range.isVisible,
              range.indexCount > 0,
              range.indexOffset >= 0,
              range.indexOffset + range.indexCount <= buffers.indexCount
        else { continue }

        var uniforms: RKPolyhedronRangeUniforms = RKPolyhedronRangeUniforms(
          color: range.color,
          opacity: opacity,
          clipToUnitCell: clipToUnitCell,
          shininess: 8.0,
          edgeStrength: edgeStrength)

        commandEncoder.setFragmentBytes(&uniforms, length: MemoryLayout<RKPolyhedronRangeUniforms>.stride, index: 3)
        commandEncoder.drawIndexedPrimitives(
          type: .triangle,
          indexCount: range.indexCount,
          indexType: .uint32,
          indexBuffer: buffers.indexBuffer,
          indexBufferOffset: range.indexOffset * MemoryLayout<UInt32>.stride,
          instanceCount: buffers.replicaCount)
      }
    }
  }

  private func buffersFor(sceneIndex: Int, movieIndex: Int) -> StructureBuffers?
  {
    guard sceneIndex < structureBuffers.count,
          movieIndex < structureBuffers[sceneIndex].count
    else { return nil }
    return structureBuffers[sceneIndex][movieIndex]
  }
}
