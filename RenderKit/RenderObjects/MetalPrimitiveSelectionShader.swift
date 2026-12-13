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

/// Unified Metal selection renderer for all geometric primitives (ellipsoids, cylinders, polygonal prisms)
/// parameterized by `RKSelectionStyle` (`.striped`, `.WorleyNoise3D`, or `.glow`), replacing the 18
/// duplicated per-shape/per-periodicity/per-style primitive selection shader classes.
class MetalPrimitiveSelectionShader
{
  let selectionStyle: RKSelectionStyle
  
  var renderDataSource: RKRenderDataSource? = nil
  var renderStructures: [[RKRenderObject]] = [[]]
  
  var instanceBuffers: [[MTLBuffer?]] = [[]]
  var pipelines: [RKPrimitiveShape: MTLRenderPipelineState] = [:]
  var depthState: MTLDepthStencilState! = nil
  
  init(selectionStyle: RKSelectionStyle)
  {
    self.selectionStyle = selectionStyle
  }
  
  private func shaderFunctionNames(for shape: RKPrimitiveShape) -> (vertex: String, fragment: String)
  {
    let shapePrefix: String
    switch shape
    {
    case .ellipsoid: shapePrefix = "PrimitiveEllipsoidSelection"
    case .cylinder: shapePrefix = "PrimitiveCylinderSelection"
    case .polygonalPrism: shapePrefix = "PrimitivePolygonalPrismSelection"
    }
    
    let styleSuffix: String
    switch selectionStyle
    {
    case .striped: styleSuffix = "Striped"
    case .WorleyNoise3D: styleSuffix = "WorleyNoise3D"
    case .glow: styleSuffix = "Glow"
    default: styleSuffix = "Striped"
    }
    
    return ("\(shapePrefix)\(styleSuffix)VertexShader", "\(shapePrefix)\(styleSuffix)FragmentShader")
  }
  
  public func buildPipeLine(device: MTLDevice, library: MTLLibrary, vertexDescriptor: MTLVertexDescriptor, maximumNumberOfSamples: Int)
  {
    let isGlow: Bool = (selectionStyle == .glow)
    
    let depthStateDesc: MTLDepthStencilDescriptor = MTLDepthStencilDescriptor()
    depthStateDesc.depthCompareFunction = MTLCompareFunction.lessEqual
    depthStateDesc.isDepthWriteEnabled = isGlow
    depthState = device.makeDepthStencilState(descriptor: depthStateDesc)
    
    pipelines = [:]
    for shape in RKPrimitiveShape.allCases
    {
      let names: (vertex: String, fragment: String) = shaderFunctionNames(for: shape)
      let pipelineDescriptor: MTLRenderPipelineDescriptor = MTLRenderPipelineDescriptor()
      pipelineDescriptor.colorAttachments[0].pixelFormat = isGlow ? RKMetal.extendedDynamicRangePixelFormat : MTLPixelFormat.rgba16Float
      pipelineDescriptor.vertexFunction = library.makeFunction(name: names.vertex)!
      pipelineDescriptor.fragmentFunction = library.makeFunction(name: names.fragment)!
      pipelineDescriptor.sampleCount = maximumNumberOfSamples
      pipelineDescriptor.depthAttachmentPixelFormat = MTLPixelFormat.depth32Float_stencil8
      pipelineDescriptor.stencilAttachmentPixelFormat = MTLPixelFormat.depth32Float_stencil8
      pipelineDescriptor.vertexDescriptor = vertexDescriptor
      if !isGlow
      {
        pipelineDescriptor.colorAttachments[0].isBlendingEnabled = true
        pipelineDescriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperation.add
        pipelineDescriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperation.add
        pipelineDescriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactor.one
        pipelineDescriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactor.one
        pipelineDescriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactor.oneMinusSourceAlpha
        pipelineDescriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactor.oneMinusSourceAlpha
      }
      do
      {
        pipelines[shape] = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
      }
      catch
      {
        fatalError("Error occurred when creating primitive selection pipeline state \(error) \(device)")
      }
    }
  }
  
  public func buildInstanceBuffers(device: MTLDevice)
  {
    guard renderDataSource != nil else { return }
    
    instanceBuffers = []
    for i in 0..<self.renderStructures.count
    {
      var sceneInstance: [MTLBuffer?] = []
      let structures: [RKRenderObject] = renderStructures[i]
      for structure in structures
      {
        let selectedObjects: [RKInPerInstanceAttributesAtoms] = structure.rkPrimitiveObjectsSource?.renderSelectedPrimitiveObjects ?? []
        let buffer: MTLBuffer? = selectedObjects.isEmpty ? nil : device.makeBuffer(bytes: selectedObjects, length: MemoryLayout<RKInPerInstanceAttributesAtoms>.stride * selectedObjects.count, options: RKMetal.hostStorage)
        sceneInstance.append(buffer)
      }
      instanceBuffers.append(sceneInstance)
    }
  }
  
  public func renderWithEncoder(_ commandEncoder: MTLRenderCommandEncoder, renderPassDescriptor: MTLRenderPassDescriptor, primitiveShader: MetalPrimitiveShader, frameUniformBuffer: MTLBuffer, structureUniformBuffers: MTLBuffer?, lightUniformBuffers: MTLBuffer?, size: CGSize)
  {
    guard self.renderStructures.joined().compactMap({ $0.rkPrimitiveObjectsSource }).contains(where: { $0.drawAtoms }) else { return }
    
    let isGlow: Bool = (selectionStyle == .glow)
    
    commandEncoder.setDepthStencilState(self.depthState)
    commandEncoder.setCullMode(MTLCullMode.back)
    commandEncoder.setVertexBuffer(frameUniformBuffer, offset: 0, index: 2)
    commandEncoder.setVertexBuffer(structureUniformBuffers, offset: 0, index: 3)
    commandEncoder.setVertexBuffer(lightUniformBuffers, offset: 0, index: 4)
    commandEncoder.setFragmentBuffer(structureUniformBuffers, offset: 0, index: 0)
    commandEncoder.setFragmentBuffer(frameUniformBuffer, offset: 0, index: 1)
    commandEncoder.setFragmentBuffer(lightUniformBuffers, offset: 0, index: 2)
    
    var index: Int = 0
    for i in 0..<self.renderStructures.count
    {
      let structures: [RKRenderObject] = self.renderStructures[i]
      for (j, structure) in structures.enumerated()
      {
        if let primitiveSource: RKRenderPrimitiveObjectsSource = structure.rkPrimitiveObjectsSource,
           primitiveSource.primitiveSelectionStyle == self.selectionStyle,
           let pipeline: MTLRenderPipelineState = pipelines[primitiveSource.rkPrimitiveShape],
           let instanceBuffer: MTLBuffer = metalBuffer(instanceBuffers, sceneIndex: i, movieIndex: j),
           let indexBuffer: MTLBuffer = primitiveShader.metalBuffer(primitiveShader.indexBuffers, sceneIndex: i, movieIndex: j),
           let vertexBuffer: MTLBuffer = primitiveShader.metalBuffer(primitiveShader.vertexBuffers, sceneIndex: i, movieIndex: j)
        {
          let numberOfInstances: Int = instanceBuffer.length / MemoryLayout<RKInPerInstanceAttributesAtoms>.stride
          if primitiveSource.drawAtoms && primitiveSource.isVisible && numberOfInstances > 0
          {
            let drawType: MTLPrimitiveType = primitiveShader.primitiveType(sceneIndex: i, movieIndex: j)
            commandEncoder.setRenderPipelineState(pipeline)
            commandEncoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
            commandEncoder.setVertexBuffer(instanceBuffer, offset: 0, index: 1)
            commandEncoder.setVertexBufferOffset(index * MemoryLayout<RKStructureUniforms>.stride, index: 3)
            commandEncoder.setFragmentBufferOffset(index * MemoryLayout<RKStructureUniforms>.stride, index: 0)
            
            if isGlow
            {
              commandEncoder.setCullMode(MTLCullMode.back)
              commandEncoder.drawIndexedPrimitives(type: drawType, indexCount: indexBuffer.length / MemoryLayout<UInt16>.stride, indexType: .uint16, indexBuffer: indexBuffer, indexBufferOffset: 0, instanceCount: numberOfInstances)
            }
            else
            {
              commandEncoder.setCullMode(MTLCullMode.front)
              commandEncoder.drawIndexedPrimitives(type: drawType, indexCount: indexBuffer.length / MemoryLayout<UInt16>.stride, indexType: .uint16, indexBuffer: indexBuffer, indexBufferOffset: 0, instanceCount: numberOfInstances)
              
              commandEncoder.setCullMode(MTLCullMode.back)
              commandEncoder.drawIndexedPrimitives(type: drawType, indexCount: indexBuffer.length / MemoryLayout<UInt16>.stride, indexType: .uint16, indexBuffer: indexBuffer, indexBufferOffset: 0, instanceCount: numberOfInstances)
            }
          }
        }
        index += 1
      }
    }
  }
  
  private func metalBuffer(_ buffer: [[MTLBuffer?]], sceneIndex: Int, movieIndex: Int) -> MTLBuffer?
  {
    if sceneIndex < buffer.count, movieIndex < buffer[sceneIndex].count
    {
      return buffer[sceneIndex][movieIndex]
    }
    return nil
  }
}
