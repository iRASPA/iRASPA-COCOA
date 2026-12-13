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

/// Unified Metal renderer for all periodic and non-periodic geometric primitives
/// (ellipsoids, cylinders, and polygonal prisms), replacing the 6 duplicated per-shape/per-periodicity shaders.
class MetalPrimitiveShader
{
  var renderDataSource: RKRenderDataSource? = nil
  var renderStructures: [[RKRenderObject]] = [[]]
  
  var opaquePipeLine: MTLRenderPipelineState! = nil
  var transparentPipeLine: MTLRenderPipelineState! = nil
  
  var sphereVertexBuffer: MTLBuffer! = nil
  var sphereIndexBuffer: MTLBuffer! = nil
  
  var indexBuffers: [[MTLBuffer?]] = []
  var vertexBuffers: [[MTLBuffer?]] = []
  var instanceBuffers: [[MTLBuffer?]] = []
  var primitiveTypes: [[MTLPrimitiveType]] = []
  
  var samplerState: MTLSamplerState! = nil
  var depthState: MTLDepthStencilState! = nil
  var transparentDepthState: MTLDepthStencilState! = nil
  
  public func buildPipeLine(device: MTLDevice, library: MTLLibrary, vertexDescriptor: MTLVertexDescriptor, maximumNumberOfSamples: Int)
  {
    depthState = RKEdgeCueing.clearingDepthStencilState(device: device)
    
    let transparentDepthStateDescriptor: MTLDepthStencilDescriptor = MTLDepthStencilDescriptor()
    transparentDepthStateDescriptor.depthCompareFunction = MTLCompareFunction.lessEqual
    transparentDepthStateDescriptor.isDepthWriteEnabled = false
    transparentDepthState = device.makeDepthStencilState(descriptor: transparentDepthStateDescriptor)
    
    let samplerDescriptor: MTLSamplerDescriptor = MTLSamplerDescriptor()
    samplerDescriptor.minFilter = MTLSamplerMinMagFilter.linear
    samplerDescriptor.magFilter = MTLSamplerMinMagFilter.linear
    samplerDescriptor.maxAnisotropy = 1
    samplerDescriptor.sAddressMode = MTLSamplerAddressMode.clampToEdge
    samplerDescriptor.tAddressMode = MTLSamplerAddressMode.clampToEdge
    samplerDescriptor.normalizedCoordinates = true
    samplerDescriptor.lodMinClamp = 0
    samplerDescriptor.lodMaxClamp = Float.greatestFiniteMagnitude
    samplerState = device.makeSamplerState(descriptor: samplerDescriptor)
    
    let opaquePipelineDescriptor: MTLRenderPipelineDescriptor = MTLRenderPipelineDescriptor()
    opaquePipelineDescriptor.colorAttachments[0].pixelFormat = MTLPixelFormat.rgba16Float
    opaquePipelineDescriptor.vertexFunction = library.makeFunction(name: "PolygonalPrismVertexShader")!
    opaquePipelineDescriptor.sampleCount = maximumNumberOfSamples
    opaquePipelineDescriptor.depthAttachmentPixelFormat = MTLPixelFormat.depth32Float_stencil8
    opaquePipelineDescriptor.stencilAttachmentPixelFormat = MTLPixelFormat.depth32Float_stencil8
    opaquePipelineDescriptor.fragmentFunction = library.makeFunction(name: "PolygonalPrismFragmentShader")!
    opaquePipelineDescriptor.vertexDescriptor = vertexDescriptor
    do
    {
      self.opaquePipeLine = try device.makeRenderPipelineState(descriptor: opaquePipelineDescriptor)
    }
    catch
    {
      fatalError("Error occurred when creating primitive opaque pipeline state \(error) \(device)")
    }
    
    let transparentPipelineDescriptor: MTLRenderPipelineDescriptor = MTLRenderPipelineDescriptor()
    transparentPipelineDescriptor.colorAttachments[0].pixelFormat = MTLPixelFormat.rgba16Float
    transparentPipelineDescriptor.vertexFunction = library.makeFunction(name: "PolygonalPrismVertexShader")!
    transparentPipelineDescriptor.sampleCount = maximumNumberOfSamples
    transparentPipelineDescriptor.depthAttachmentPixelFormat = MTLPixelFormat.depth32Float_stencil8
    transparentPipelineDescriptor.stencilAttachmentPixelFormat = MTLPixelFormat.depth32Float_stencil8
    transparentPipelineDescriptor.fragmentFunction = library.makeFunction(name: "PolygonalPrismFragmentShader")!
    transparentPipelineDescriptor.vertexDescriptor = vertexDescriptor
    transparentPipelineDescriptor.colorAttachments[0].isBlendingEnabled = true
    transparentPipelineDescriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperation.add
    transparentPipelineDescriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperation.add
    transparentPipelineDescriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactor.one
    transparentPipelineDescriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactor.one
    transparentPipelineDescriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactor.oneMinusSourceAlpha
    transparentPipelineDescriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactor.oneMinusSourceAlpha
    do
    {
      self.transparentPipeLine = try device.makeRenderPipelineState(descriptor: transparentPipelineDescriptor)
    }
    catch
    {
      fatalError("Error occurred when creating primitive transparent pipeline state \(error) \(device)")
    }
  }
  
  public func buildVertexBuffers(device: MTLDevice)
  {
    let sphere: MetalSphereGeometry = MetalSphereGeometry()
    sphereVertexBuffer = device.makeBuffer(bytes: sphere.vertices, length: MemoryLayout<RKVertex>.stride * sphere.vertices.count, options: RKMetal.hostStorage)
    sphereIndexBuffer = device.makeBuffer(bytes: sphere.indices, length: MemoryLayout<UInt16>.stride * sphere.indices.count, options: RKMetal.hostStorage)
    
    guard renderDataSource != nil else { return }
    
    instanceBuffers = []
    indexBuffers = []
    vertexBuffers = []
    primitiveTypes = []
    
    for i in 0..<self.renderStructures.count
    {
      let structures: [RKRenderObject] = renderStructures[i]
      var sceneInstanceBuffers: [MTLBuffer?] = []
      var sceneIndexBuffers: [MTLBuffer?] = []
      var sceneVertexBuffers: [MTLBuffer?] = []
      var scenePrimitiveTypes: [MTLPrimitiveType] = []
      
      if structures.isEmpty
      {
        sceneInstanceBuffers.append(nil)
        sceneIndexBuffers.append(nil)
        sceneVertexBuffers.append(nil)
        scenePrimitiveTypes.append(.triangle)
      }
      else
      {
        for structure in structures
        {
          if let primitiveSource: RKRenderPrimitiveObjectsSource = structure.rkPrimitiveObjectsSource
          {
            let vBuf: MTLBuffer?
            let iBuf: MTLBuffer?
            let drawType: MTLPrimitiveType
            
            switch primitiveSource.rkPrimitiveShape
            {
            case .ellipsoid:
              vBuf = sphereVertexBuffer
              iBuf = sphereIndexBuffer
              drawType = .triangleStrip
              
            case .cylinder:
              let numberOfSides: Int = primitiveSource.primitiveNumberOfSides
              if primitiveSource.primitiveIsCapped
              {
                let geom: MetalCappedCylinderGeometry = MetalCappedCylinderGeometry(r: 1.0, s: numberOfSides)
                vBuf = device.makeBuffer(bytes: geom.vertices, length: MemoryLayout<RKVertex>.stride * geom.vertices.count, options: RKMetal.hostStorage)
                iBuf = device.makeBuffer(bytes: geom.indices, length: MemoryLayout<UInt16>.stride * geom.indices.count, options: RKMetal.hostStorage)
              }
              else
              {
                let geom: MetalCylinderGeometry = MetalCylinderGeometry(r: 1.0, s: numberOfSides)
                vBuf = device.makeBuffer(bytes: geom.vertices, length: MemoryLayout<RKVertex>.stride * geom.vertices.count, options: RKMetal.hostStorage)
                iBuf = device.makeBuffer(bytes: geom.indices, length: MemoryLayout<UInt16>.stride * geom.indices.count, options: RKMetal.hostStorage)
              }
              drawType = .triangle
              
            case .polygonalPrism:
              let numberOfSides: Int = primitiveSource.primitiveNumberOfSides
              if primitiveSource.primitiveIsCapped
              {
                let geom: MetalCappedNSidedPrismGeometry = MetalCappedNSidedPrismGeometry(r: 1.0, s: numberOfSides)
                vBuf = device.makeBuffer(bytes: geom.vertices, length: MemoryLayout<RKVertex>.stride * geom.vertices.count, options: RKMetal.hostStorage)
                iBuf = device.makeBuffer(bytes: geom.indices, length: MemoryLayout<UInt16>.stride * geom.indices.count, options: RKMetal.hostStorage)
              }
              else
              {
                let geom: MetalNSidedPrismGeometry = MetalNSidedPrismGeometry(r: 1.0, s: numberOfSides)
                vBuf = device.makeBuffer(bytes: geom.vertices, length: MemoryLayout<RKVertex>.stride * geom.vertices.count, options: RKMetal.hostStorage)
                iBuf = device.makeBuffer(bytes: geom.indices, length: MemoryLayout<UInt16>.stride * geom.indices.count, options: RKMetal.hostStorage)
              }
              drawType = .triangle
            }
            
            let objects: [RKInPerInstanceAttributesAtoms] = primitiveSource.renderPrimitiveObjects
            let instanceBuffer: MTLBuffer? = objects.isEmpty ? nil : device.makeBuffer(bytes: objects, length: MemoryLayout<RKInPerInstanceAttributesAtoms>.stride * objects.count, options: RKMetal.hostStorage)
            
            sceneVertexBuffers.append(vBuf)
            sceneIndexBuffers.append(iBuf)
            sceneInstanceBuffers.append(instanceBuffer)
            scenePrimitiveTypes.append(drawType)
          }
          else
          {
            sceneVertexBuffers.append(nil)
            sceneIndexBuffers.append(nil)
            sceneInstanceBuffers.append(nil)
            scenePrimitiveTypes.append(.triangle)
          }
        }
      }
      instanceBuffers.append(sceneInstanceBuffers)
      vertexBuffers.append(sceneVertexBuffers)
      indexBuffers.append(sceneIndexBuffers)
      primitiveTypes.append(scenePrimitiveTypes)
    }
  }
  
  public func renderOpaqueWithEncoder(_ commandEncoder: MTLRenderCommandEncoder, renderPassDescriptor: MTLRenderPassDescriptor, frameUniformBuffer: MTLBuffer, structureUniformBuffers: MTLBuffer?, lightUniformBuffers: MTLBuffer?, ambientOcclusionTextures: [[MTLTexture]], size: CGSize)
  {
    guard self.renderStructures.joined().compactMap({ $0.rkPrimitiveObjectsSource }).contains(where: { $0.drawAtoms }) else { return }
    
    commandEncoder.setDepthStencilState(depthState)
    commandEncoder.setStencilReferenceValue(0)
    commandEncoder.setRenderPipelineState(opaquePipeLine)
    commandEncoder.setVertexBuffer(frameUniformBuffer, offset: 0, index: 2)
    commandEncoder.setVertexBuffer(structureUniformBuffers, offset: 0, index: 3)
    commandEncoder.setVertexBuffer(lightUniformBuffers, offset: 0, index: 4)
    commandEncoder.setFragmentBuffer(structureUniformBuffers, offset: 0, index: 0)
    commandEncoder.setFragmentBuffer(frameUniformBuffer, offset: 0, index: 1)
    commandEncoder.setFragmentBuffer(lightUniformBuffers, offset: 0, index: 2)
    commandEncoder.setFragmentSamplerState(samplerState, index: 0)
    
    var index: Int = 0
    for i in 0..<self.renderStructures.count
    {
      let structures: [RKRenderObject] = self.renderStructures[i]
      for (j, structure) in structures.enumerated()
      {
        if let primitiveSource: RKRenderPrimitiveObjectsSource = structure.rkPrimitiveObjectsSource,
           let instanceBuffer: MTLBuffer = metalBuffer(instanceBuffers, sceneIndex: i, movieIndex: j),
           let vertexBuffer: MTLBuffer = metalBuffer(vertexBuffers, sceneIndex: i, movieIndex: j),
           let indexBuffer: MTLBuffer = metalBuffer(indexBuffers, sceneIndex: i, movieIndex: j)
        {
          let numberOfInstances: Int = instanceBuffer.length / MemoryLayout<RKInPerInstanceAttributesAtoms>.stride
          if primitiveSource.drawAtoms && primitiveSource.isVisible && primitiveSource.primitiveOpacity > 0.99999 && numberOfInstances > 0
          {
            let drawType: MTLPrimitiveType = primitiveType(sceneIndex: i, movieIndex: j)
            commandEncoder.setCullMode(primitiveSource.rkPrimitiveShape == .ellipsoid ? .back : .none)
            commandEncoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
            commandEncoder.setVertexBuffer(instanceBuffer, offset: 0, index: 1)
            commandEncoder.setVertexBufferOffset(index * MemoryLayout<RKStructureUniforms>.stride, index: 3)
            commandEncoder.setFragmentBufferOffset(index * MemoryLayout<RKStructureUniforms>.stride, index: 0)
            commandEncoder.setFragmentTexture(ambientOcclusionTextures[i][j], index: 0)
            commandEncoder.drawIndexedPrimitives(type: drawType, indexCount: indexBuffer.length / MemoryLayout<UInt16>.stride, indexType: .uint16, indexBuffer: indexBuffer, indexBufferOffset: 0, instanceCount: numberOfInstances)
          }
        }
        index += 1
      }
    }
  }
  
  public func renderTransparentWithEncoder(_ commandEncoder: MTLRenderCommandEncoder, sceneIndex: Int, movieIndex: Int, structureIndex: Int, frameUniformBuffer: MTLBuffer, structureUniformBuffers: MTLBuffer?, lightUniformBuffers: MTLBuffer?, ambientOcclusionTextures: [[MTLTexture]], size: CGSize)
  {
    guard sceneIndex < self.renderStructures.count,
          movieIndex < self.renderStructures[sceneIndex].count,
          let primitiveSource: RKRenderPrimitiveObjectsSource = self.renderStructures[sceneIndex][movieIndex].rkPrimitiveObjectsSource,
          let instanceBuffer: MTLBuffer = metalBuffer(instanceBuffers, sceneIndex: sceneIndex, movieIndex: movieIndex),
          let vertexBuffer: MTLBuffer = metalBuffer(vertexBuffers, sceneIndex: sceneIndex, movieIndex: movieIndex),
          let indexBuffer: MTLBuffer = metalBuffer(indexBuffers, sceneIndex: sceneIndex, movieIndex: movieIndex) else { return }
    
    let numberOfInstances: Int = instanceBuffer.length / MemoryLayout<RKInPerInstanceAttributesAtoms>.stride
    guard primitiveSource.drawAtoms && primitiveSource.isVisible && primitiveSource.primitiveOpacity <= 0.99999 && numberOfInstances > 0 else { return }
    
    let drawType: MTLPrimitiveType = primitiveType(sceneIndex: sceneIndex, movieIndex: movieIndex)
    
    commandEncoder.setDepthStencilState(transparentDepthState)
    commandEncoder.setRenderPipelineState(transparentPipeLine)
    commandEncoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
    commandEncoder.setVertexBuffer(instanceBuffer, offset: 0, index: 1)
    commandEncoder.setVertexBuffer(frameUniformBuffer, offset: 0, index: 2)
    commandEncoder.setVertexBuffer(structureUniformBuffers, offset: structureIndex * MemoryLayout<RKStructureUniforms>.stride, index: 3)
    commandEncoder.setVertexBuffer(lightUniformBuffers, offset: 0, index: 4)
    commandEncoder.setFragmentBuffer(structureUniformBuffers, offset: structureIndex * MemoryLayout<RKStructureUniforms>.stride, index: 0)
    commandEncoder.setFragmentBuffer(frameUniformBuffer, offset: 0, index: 1)
    commandEncoder.setFragmentBuffer(lightUniformBuffers, offset: 0, index: 2)
    commandEncoder.setFragmentSamplerState(samplerState, index: 0)
    commandEncoder.setFragmentTexture(ambientOcclusionTextures[sceneIndex][movieIndex], index: 0)
    
    commandEncoder.setCullMode(MTLCullMode.front)
    commandEncoder.drawIndexedPrimitives(type: drawType, indexCount: indexBuffer.length / MemoryLayout<UInt16>.stride, indexType: .uint16, indexBuffer: indexBuffer, indexBufferOffset: 0, instanceCount: numberOfInstances)
    
    commandEncoder.setCullMode(MTLCullMode.back)
    commandEncoder.drawIndexedPrimitives(type: drawType, indexCount: indexBuffer.length / MemoryLayout<UInt16>.stride, indexType: .uint16, indexBuffer: indexBuffer, indexBufferOffset: 0, instanceCount: numberOfInstances)
  }
  
  func metalBuffer(_ buffer: [[MTLBuffer?]], sceneIndex: Int, movieIndex: Int) -> MTLBuffer?
  {
    if sceneIndex < buffer.count, movieIndex < buffer[sceneIndex].count
    {
      return buffer[sceneIndex][movieIndex]
    }
    return nil
  }
  
  func primitiveType(sceneIndex: Int, movieIndex: Int) -> MTLPrimitiveType
  {
    if sceneIndex < primitiveTypes.count, movieIndex < primitiveTypes[sceneIndex].count
    {
      return primitiveTypes[sceneIndex][movieIndex]
    }
    return .triangle
  }
}
