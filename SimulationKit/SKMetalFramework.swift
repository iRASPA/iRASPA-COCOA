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
import LogViewKit
import simd
import Metal
import SymmetryKit

extension float4x4
{
  init(Double3x3: double3x3)
  {
    self.init([SIMD4<Float>(x: Float(Double3x3[0][0]), y: Float(Double3x3[0][1]), z: Float(Double3x3[0][2]), w: 0.0),
               SIMD4<Float>(x: Float(Double3x3[1][0]), y: Float(Double3x3[1][1]), z: Float(Double3x3[1][2]), w: 0.0),
               SIMD4<Float>(x: Float(Double3x3[2][0]), y: Float(Double3x3[2][1]), z: Float(Double3x3[2][2]), w:0.0),
               SIMD4<Float>(x: 0.0, y: 0.0, z: 0.0, w: 1.0)])
  }
}

extension float3x3
{
  init(Double3x3: double3x3)
  {
    self.init([SIMD3<Float>(x: Float(Double3x3[0][0]), y: Float(Double3x3[0][1]), z: Float(Double3x3[0][2])),
               SIMD3<Float>(x: Float(Double3x3[1][0]), y: Float(Double3x3[1][1]), z: Float(Double3x3[1][2])),
               SIMD3<Float>(x: Float(Double3x3[2][0]), y: Float(Double3x3[2][1]), z: Float(Double3x3[2][2]))])
  }
}

public class SKMetalFramework
{
  var positions: [SIMD3<Double>] = []
  var potentialParameters: [SIMD2<Double>] = []
  var unitCell: double3x3 = double3x3()
  var replicaCell: double3x3 = double3x3()
  var inverseCell: double3x3 = double3x3()
  var numberOfReplicas: SIMD3<Int32> = SIMD3<Int32>(1,1,1)
  var totalNumberOfReplicas: Int = 1
  var totalNumberOfAtoms: Int = 0
  
  // The cut-off of the pair energy the kernels sum, in angstrom (the 12.0*12.0 of ComputeEnergyGrid.metal).
  public static let cutoff: Double = 12.0
  
  // What the energy is held down to where the probe overlaps an atom (overlapEnergy in ComputeEnergyGrid.metal).
  public static let energyCeiling: Float = 1.0e10
  
  // The unit cell's obtuse superbase and its inverse, which the nearest copy of a blocking pocket is found
  // with (see obtuseSuperbase), and whether the cell has a volume at all: one without repeats nothing and
  // has no grid.
  var obtuseCell: double3x3 = double3x3(1.0)
  var obtuseInverse: double3x3 = double3x3(1.0)
  var cellHasVolume: Bool = true
  
  // Spheres the probe is not allowed into, as a fractional position of the unit cell with a radius in
  // angstrom. They are read from a RASPA '.block' file and only reach the grid when the structure asks for
  // them to be applied; an empty list leaves the grid exactly as it was.
  var blockingPockets: [SIMD4<Double>] = []
  
  var pipelineState: MTLComputePipelineState? = nil
  var device: MTLDevice
  var commandQueue: MTLCommandQueue
  var defaultLibrary: MTLLibrary
  
  init(device: MTLDevice, commandQueue: MTLCommandQueue)
  {
    self.device = device
    self.commandQueue = commandQueue
    
    let bundle: Bundle = Bundle(for: SKMetalFramework.self)
    defaultLibrary = RKMetal.loadDefaultLibrary(device: device, bundle: bundle)
  }
  
  public convenience init(device: MTLDevice, commandQueue: MTLCommandQueue, positions: [SIMD3<Double>], potentialParameters: [SIMD2<Double>], unitCell: double3x3, numberOfReplicas: SIMD3<Int32>, blockingPockets: [SIMD4<Double>] = [])
  {
    self.init(device: device, commandQueue: commandQueue)
    self.blockingPockets = blockingPockets
    self.positions = positions
    self.potentialParameters = potentialParameters
    self.unitCell = unitCell
    
    // The kernels take the nearest image of every atom in the replica cell, which is only every atom within
    // the cut-off when that cell is at least twice the cut-off wide. The count asked for is therefore held
    // to at least what the cell needs, and to at least the cell itself: a left-handed cell, whose signed
    // volume is below zero, was given a count of nought or less, which is no cell at all.
    if let needed: SIMD3<Int32> = SKMetalFramework.smallestNumberOfReplicas(unitCell: unitCell, cutoff: SKMetalFramework.cutoff)
    {
      self.numberOfReplicas = SIMD3<Int32>(max(numberOfReplicas.x, needed.x), max(numberOfReplicas.y, needed.y), max(numberOfReplicas.z, needed.z))
      let superbase = SKMetalFramework.obtuseSuperbase(of: unitCell)
      self.obtuseCell = superbase.cell
      self.obtuseInverse = superbase.inverse
    }
    else
    {
      self.numberOfReplicas = SIMD3<Int32>(1,1,1)
      self.cellHasVolume = false
    }
    // (widened before multiplying)
    self.totalNumberOfReplicas = Int(self.numberOfReplicas.x) * Int(self.numberOfReplicas.y) * Int(self.numberOfReplicas.z)
    self.replicaCell = double3x3([Double(self.numberOfReplicas.x) * unitCell[0], Double(self.numberOfReplicas.y) * unitCell[1],Double(self.numberOfReplicas.z) * unitCell[2]])
    self.inverseCell = cellHasVolume ? replicaCell.inverse : double3x3(1.0)
    self.totalNumberOfAtoms = min(positions.count, potentialParameters.count)
    
    if let kernelFunction: MTLFunction = defaultLibrary.makeFunction(name: "ComputeEnergyGrid")
    {
      let computePipeLine: MTLComputePipelineDescriptor = MTLComputePipelineDescriptor()
      computePipeLine.computeFunction = kernelFunction
      computePipeLine.threadGroupSizeIsMultipleOfThreadExecutionWidth = true
      
      do
      {
        pipelineState = try device.makeComputePipelineState(descriptor: computePipeLine, options: [], reflection: nil)
      }
      catch
      {
        fatalError("Error occurred when creating compute pipeline state \(error)")
      }
    }
    
  }
  
  // The smallest number of unit cells along each axis for which the nearest image of an atom is every image
  // of it within the cut-off: twice the cut-off over the perpendicular width, and at least the cell itself
  // (a cut-off of nought asks for no images, not for no cell). The widths are taken from the size of the
  // volume, whichever hand the three cell vectors are. Nil for a cell without volume.
  static func smallestNumberOfReplicas(unitCell: double3x3, cutoff: Double) -> SIMD3<Int32>?
  {
    let c1: SIMD3<Double> = simd.cross(unitCell[0], unitCell[1])
    let c2: SIMD3<Double> = simd.cross(unitCell[1], unitCell[2])
    let c3: SIMD3<Double> = simd.cross(unitCell[0], unitCell[2])
    let volume: Double = abs(simd.dot(unitCell[0], c2))
    guard volume.isFinite, volume > 0.0 else {return nil}
    
    let widths: SIMD3<Double> = SIMD3<Double>(volume / simd.length(c2), volume / simd.length(c3), volume / simd.length(c1))
    let counts: SIMD3<Double> = SIMD3<Double>(max(1.0, ceil(2.0 * cutoff / widths.x)), max(1.0, ceil(2.0 * cutoff / widths.y)), max(1.0, ceil(2.0 * cutoff / widths.z)))
    guard counts.x.isFinite, counts.y.isFinite, counts.z.isFinite,
          counts.x * counts.y * counts.z < Double(Int32.max) else {return nil}
    return SIMD3<Int32>(Int32(counts.x), Int32(counts.y), Int32(counts.z))
  }
  
  // Selling's reduction of the unit cell. The three cell vectors and minus their sum are a superbase, four
  // vectors adding to nothing of which any three span the lattice. While two of them meet at an acute angle,
  // one of the two is turned round and added to the other two that are left, which is again a superbase of
  // the same lattice and shorter in the sum of its squares, so it ends, and it ends with no acute angle among
  // them. Against such a base the image of a displacement nearest in fractions is the shortest outright
  // unless it lies out towards a corner, and then one of seven lattice vectors shortens it (shortestImage).
  static func obtuseSuperbase(of unitCell: double3x3) -> (cell: double3x3, inverse: double3x3)
  {
    var base: [SIMD3<Double>] = [unitCell[0], unitCell[1], unitCell[2], -1.0 * (unitCell[0] + unitCell[1] + unitCell[2])]
    for _ in 0..<10000
    {
      var first: Int = 4
      var second: Int = 4
      var sharpest: Double = 0.0
      for i in 0..<4
      {
        for j in (i+1)..<4
        {
          // a right angle is not acute, and one that is right to rounding is not to be chased for ever
          let along: Double = simd.dot(base[i], base[j])
          let cosine: Double = along / (simd.length(base[i]) * simd.length(base[j]))
          if cosine > 1.0e-12 && along > sharpest
          {
            sharpest = along
            first = i
            second = j
          }
        }
      }
      if first == 4 {break}
      
      for k in 0..<4 where k != first && k != second
      {
        base[k] += base[first]
      }
      base[first] = -1.0 * base[first]
    }
    let cell: double3x3 = double3x3([base[0], base[1], base[2]])
    return (cell, cell.inverse)
  }
  
  // The shortest of the periodic images of a Cartesian displacement in the unit cell: the image nearest in
  // fractions of the obtuse superbase to begin with, and then whichever of that base's seven vectors
  // shortens it most is taken off, until none of them does. Every step shortens it, so this ends, and where
  // it ends no lattice point is nearer than the origin. The nearest in fractions of the cell as given is not
  // always the shortest: in a skewed cell the two part company.
  func shortestImage(_ displacement: SIMD3<Double>) -> SIMD3<Double>
  {
    guard cellHasVolume else {return displacement}
    let shorteners: [SIMD3<Double>] = [obtuseCell[0], obtuseCell[1], obtuseCell[2],
                                       obtuseCell[0] + obtuseCell[1], obtuseCell[0] + obtuseCell[2], obtuseCell[1] + obtuseCell[2],
                                       obtuseCell[0] + obtuseCell[1] + obtuseCell[2]]
    let fractional: SIMD3<Double> = obtuseInverse * displacement
    var image: SIMD3<Double> = displacement - obtuseCell * fractional.rounded(.toNearestOrAwayFromZero)
    for _ in 0..<64
    {
      // Taking a vector L off shortens the square of the image by 2 image.L - L.L, and adding it by the same
      // with the sign of image.L turned, so half the gain either way is |image.L| less half of L.L. One that
      // gains nothing to rounding is left: two images of one length are both the shortest.
      var best: Int = -1
      var mostGained: Double = 0.0
      var sign: Double = 1.0
      for k in 0..<7
      {
        let along: Double = simd.dot(image, shorteners[k])
        let halfSquare: Double = 0.5 * simd.dot(shorteners[k], shorteners[k])
        let gained: Double = abs(along) - halfSquare
        if gained > mostGained && gained > 1.0e-12 * halfSquare
        {
          mostGained = gained
          best = k
          sign = along > 0.0 ? 1.0 : -1.0
        }
      }
      if best < 0 {break}
      image -= sign * shorteners[best]
    }
    return image
  }
  
  // The atoms as the kernels read them: the position in fractions of the replica cell, and the parameters of
  // the pair each makes with the probe, mixed by Lorentz-Berthelot, with 4 x epsilon for the strength.
  //
  // A pair without strength (an atom with epsilon 0, or a probe of none) has no interaction, not an
  // energy-less pair with a size the well field would read as a contact wall: it is given a strength and a
  // size of nought, and the kernels leave such a pair out. The product of the two strengths is held at nought
  // from below, since the root of a negative one is not a number.
  private func kernelAtoms(probeParameter: SIMD2<Double>) -> (positions: [SIMD4<Float>], parameters: [SIMD2<Float>])
  {
    // Metal has no zero-length buffer, so a framework without atoms is still given room for one that is
    // never read; the count bound alongside keeps the kernels out of it.
    let room: Int = max(totalNumberOfAtoms, 1)
    var pos: [SIMD4<Float>] = [SIMD4<Float>](repeating: SIMD4<Float>(0,0,0,0), count: room)
    var parameters: [SIMD2<Float>] = [SIMD2<Float>](repeating: SIMD2<Float>(0,0), count: room)
    
    let correction: SIMD3<Double> = SIMD3<Double>(1.0/Double(numberOfReplicas.x), 1.0/Double(numberOfReplicas.y), 1.0/Double(numberOfReplicas.z))
    for i in 0..<totalNumberOfAtoms
    {
      let position: SIMD3<Double> = positions[i] * correction
      let currentPotentialParameters: SIMD2<Double> = self.potentialParameters[i]
      
      pos[i] = SIMD4<Float>(Float(position.x), Float(position.y), Float(position.z), 0.0)
      
      let strength: Double = sqrt(max(0.0, currentPotentialParameters.x * probeParameter.x))
      if strength > 0.0
      {
        parameters[i] = SIMD2<Float>(Float(4.0 * strength), Float(0.5 * (currentPotentialParameters.y + probeParameter.y)))
      }
    }
    return (pos, parameters)
  }
  
  // The number of points the kernels run over for a grid of this many: rounded up to whole thread groups, by
  // division and not by a mask, which is only a multiple of the group when the group is a power of two. Nil
  // when the grid has no points, the cell no volume, or the count is more than the kernels can index.
  private func paddedNumberOfGridPoints(_ sizeX: Int, _ sizeY: Int, _ sizeZ: Int, threadGroupCount: Int) -> Int?
  {
    guard cellHasVolume, sizeX > 0, sizeY > 0, sizeZ > 0, threadGroupCount > 0 else {return nil}
    let (xy, overflowXY) = sizeX.multipliedReportingOverflow(by: sizeY)
    let (numberOfPoints, overflowXYZ) = xy.multipliedReportingOverflow(by: sizeZ)
    guard !overflowXY, !overflowXYZ, numberOfPoints <= Int(Int32.max) - threadGroupCount else {return nil}
    return ((numberOfPoints + threadGroupCount - 1) / threadGroupCount) * threadGroupCount
  }
  
  // The blocking pockets as the kernels read them. Metal has no zero-length buffer, so a structure without
  // pockets is still given one element; the count bound alongside it keeps the kernels out of the array.
  private func makeBlockingPocketBuffer() -> MTLBuffer?
  {
    var pockets: [SIMD4<Float>] = blockingPockets.map{SIMD4<Float>(Float($0.x), Float($0.y), Float($0.z), Float($0.w))}
    if pockets.isEmpty
    {
      pockets = [SIMD4<Float>(0.0, 0.0, 0.0, 0.0)]
    }
    return device.makeBuffer(bytes: pockets, length: pockets.count * MemoryLayout<SIMD4<Float>>.stride, options: RKMetal.hostStorage)
  }
  
  // Which points of a grid of this size lie inside a blocking pocket, in the order ComputeEnergyGrid returns
  // its energies.
  //
  // The kernel gives a blocked point an energy that rises with the depth it lies at rather than one flat
  // overlap value, because that is what lets a level set follow the sphere (see blockedEnergyPerAngstrom in
  // ComputeEnergyGrid.metal). An average over the grid cannot read exclusion out of such a value --- a point
  // just inside the rim is worth almost as much as open pore --- so a caller averaging over the grid asks here
  // which points to leave out instead. Mirrors blockingPocketDistance in the kernel.
  public func blockedGridPoints(_ sizeX: Int, sizeY: Int, sizeZ: Int) -> [Bool]
  {
    guard sizeX > 0, sizeY > 0, sizeZ > 0 else {return []}
    var blocked: [Bool] = [Bool](repeating: false, count: sizeX * sizeY * sizeZ)
    guard !blockingPockets.isEmpty else {return blocked}
    
    for k in 0..<sizeZ
    {
      for j in 0..<sizeY
      {
        for i in 0..<sizeX
        {
          // The grid spans the unit cell, whatever the replica cell the atoms are wrapped over, and a pocket
          // is a feature of the framework, so the nearest image is taken in the unit cell: the copy of the
          // sphere nearest in angstrom, which in a skewed cell is not always the one nearest in fractions
          // (taking that one put a point inside a wide sphere outside it).
          let position: SIMD3<Double> = SIMD3<Double>(Double(i)/Double(sizeX), Double(j)/Double(sizeY), Double(k)/Double(sizeZ))
          for pocket in blockingPockets
          {
            let dr: SIMD3<Double> = shortestImage(unitCell * (position - SIMD3<Double>(pocket.x, pocket.y, pocket.z)))
            if simd.length(dr) < pocket.w
            {
              blocked[i + sizeX * (j + sizeY * k)] = true
              break
            }
          }
        }
      }
    }
    return blocked
  }
  
  public func ComputeEnergyGrid(_ sizeX: Int, sizeY: Int, sizeZ: Int, probeParameter: SIMD2<Double>) -> [Float]
  {
    if let pipelineState = self.pipelineState
    {
      let threadGroupCount: Int = max(pipelineState.threadExecutionWidth, 1)
      
      // The global work size has to be a whole number of thread groups. The padding points are never read
      // back: the kernel evaluates them, harmlessly.
      guard let NumberOfGridPoints: Int = paddedNumberOfGridPoints(sizeX, sizeY, sizeZ, threadGroupCount: threadGroupCount) else
      {
        LogQueue.shared.error(destination: nil, message: "ComputeEnergyGrid: the grid must have at least one point along each axis and no more points than the kernels can index, and the cell must have a volume.")
        return []
      }
      
      // A cell with no atoms in it is a field of nought everywhere, with a void fraction of one and no
      // surface in it unless a pocket is written onto it. It goes the way every other cell goes, with one
      // batch of no atoms.
      let (pos, parameters): ([SIMD4<Float>], [SIMD2<Float>]) = kernelAtoms(probeParameter: probeParameter)
      
      var gridPos: [SIMD4<Float>] = [SIMD4<Float>](repeating: SIMD4<Float>(0,0,0,0), count: NumberOfGridPoints)
      let output: [Float] = [Float](repeating: 0.0, count: NumberOfGridPoints)
      
      let correction: SIMD3<Double> = SIMD3<Double>(1.0/Double(numberOfReplicas.x), 1.0/Double(numberOfReplicas.y), 1.0/Double(numberOfReplicas.z))
        
      var loopindex: Int = 0
      for k in 0..<sizeZ
      {
        for j in 0..<sizeY
        {
          // X various the fastest (contiguous in x)
          for i in 0..<sizeX
          {
            // Spacing 1/size and not 1/(size-1). The field is periodic with the cell, so sampling it at both
            // endpoints spends the last plane on a duplicate of the first and leaves the real spacing coarser
            // than the grid claims. Everything downstream reads the grid the other way --- marching cubes places
            // a node at index/dimensions and wraps index+1 past the end round to 0, and the volume renderer
            // samples the texture over the whole cell --- so with both endpoints stored the last layer of voxels
            // interpolates between two copies of the same plane and comes out flat, with no gradient across it.
            // That is a one-voxel shell of dead field wrapped round the cell boundary.
            let position: SIMD3<Double> = correction * SIMD3<Double>(Double(i)/Double(sizeX),Double(j)/Double(sizeY),Double(k)/Double(sizeZ))
            gridPos[loopindex] = SIMD4<Float>(Float(position.x), Float(position.y), Float(position.z), Float(0.0))
            loopindex += 1
          }
        }
      }
      
      var replicasBufferValue: [SIMD4<Float>] = [SIMD4<Float>](repeating: SIMD4<Float>(0,0,0,0), count: totalNumberOfReplicas)
      var index = 0
      for i in 0..<numberOfReplicas.x
      {
        for j in 0..<numberOfReplicas.y
        {
          for k in 0..<numberOfReplicas.z
          {
            replicasBufferValue[index] = SIMD4<Float>(Float(Double(i)/Double(numberOfReplicas.x)), Float(Double(j)/Double(numberOfReplicas.y)), Float(Double(k)/Double(numberOfReplicas.z)), Float(0.0))
            index += 1
          }
        }
      }
      
      var NumberOfReplicasBufferValue: Int32 = Int32(totalNumberOfReplicas)
      
      var cell3x3Float: float3x3 = float3x3(Double3x3: replicaCell)
      let bufferAtomPositions: MTLBuffer = device.makeBuffer(bytes: pos, length: pos.count * MemoryLayout<SIMD4<Float>>.stride, options: RKMetal.hostStorage)!
      let bufferGridPositions: MTLBuffer = device.makeBuffer(bytes: gridPos, length: gridPos.count * MemoryLayout<SIMD4<Float>>.stride, options: RKMetal.hostStorage)!
      let bufferParameters: MTLBuffer = device.makeBuffer(bytes: parameters, length: parameters.count * MemoryLayout<SIMD2<Float>>.stride, options: RKMetal.hostStorage)!
      let bufferCell: MTLBuffer = device.makeBuffer(bytes: &cell3x3Float, length: MemoryLayout<float3x3>.stride, options: RKMetal.hostStorage)!
      
      let bufferReplicas: MTLBuffer = device.makeBuffer(bytes: &replicasBufferValue, length: totalNumberOfReplicas * MemoryLayout<SIMD4<Float>>.stride, options: RKMetal.hostStorage)!
      let bufferNumberOfReplicas: MTLBuffer = device.makeBuffer(bytes: &NumberOfReplicasBufferValue, length: MemoryLayout<Int32>.stride, options: RKMetal.hostStorage)!
      let bufferOutput: MTLBuffer = device.makeBuffer(bytes: output, length: output.count * MemoryLayout<Float>.stride, options: .storageModeShared)!
      guard let bufferBlockingPockets: MTLBuffer = makeBlockingPocketBuffer() else
      {
        LogQueue.shared.error(destination: nil, message: "Metal error in ComputeEnergyGrid: could not create the blocking-pocket buffer.")
        return []
      }
      var numberOfBlockingPocketsValue: Int32 = Int32(blockingPockets.count)
      var replicaCorrection: SIMD3<Float> = SIMD3<Float>(Float(correction.x), Float(correction.y), Float(correction.z))
      var obtuseCell3x3Float: float3x3 = float3x3(Double3x3: obtuseCell)
      var obtuseInverse3x3Float: float3x3 = float3x3(Double3x3: obtuseInverse)
      
      
      // Split large work into smaller work-batches of size 'sizeOfWorkBatch'
      // The watchdog kills kernels that are running too long (and without error on High Sierra)
      //
      // The field is the sum over all of the batches, so the last of them is told that it is the last: that
      // is where the sum is held at the ceiling and the blocking pockets are written onto it. A framework
      // without atoms runs that one batch, over no atoms.
      
      var unitsOfWorkDone: Int = 0
      let sizeOfWorkBatch: Int = 8192
      repeat
      {
        var numberOfAtomsPerThreadgroup: Int32 = Int32(max(0, min(sizeOfWorkBatch,totalNumberOfAtoms-unitsOfWorkDone)))
        var lastBatch: Int32 = (unitsOfWorkDone + sizeOfWorkBatch >= totalNumberOfAtoms) ? 1 : 0
        
        if let commandBuffer = commandQueue.makeCommandBuffer(),
           let commandEncoder = commandBuffer.makeComputeCommandEncoder()
        {
          commandEncoder.setComputePipelineState(pipelineState)
        
          commandEncoder.setBytes(&numberOfAtomsPerThreadgroup, length: MemoryLayout<Int32>.stride, index: 0)
          commandEncoder.setBuffer(bufferAtomPositions, offset: unitsOfWorkDone * MemoryLayout<SIMD4<Float>>.stride, index: 1)
          commandEncoder.setBuffer(bufferGridPositions, offset: 0, index: 2)
          commandEncoder.setBuffer(bufferParameters, offset: unitsOfWorkDone * MemoryLayout<SIMD2<Float>>.stride, index: 3)
          commandEncoder.setBuffer(bufferCell, offset: 0, index: 4)
          commandEncoder.setBuffer(bufferNumberOfReplicas, offset: 0, index: 5)
          commandEncoder.setBuffer(bufferReplicas, offset: 0, index: 6)
          commandEncoder.setBuffer(bufferOutput, offset: 0, index: 7)
          commandEncoder.setBytes(&numberOfBlockingPocketsValue, length: MemoryLayout<Int32>.stride, index: 8)
          commandEncoder.setBuffer(bufferBlockingPockets, offset: 0, index: 9)
          commandEncoder.setBytes(&replicaCorrection, length: MemoryLayout<SIMD3<Float>>.stride, index: 10)
          commandEncoder.setBytes(&lastBatch, length: MemoryLayout<Int32>.stride, index: 11)
          commandEncoder.setBytes(&obtuseCell3x3Float, length: MemoryLayout<float3x3>.stride, index: 12)
          commandEncoder.setBytes(&obtuseInverse3x3Float, length: MemoryLayout<float3x3>.stride, index: 13)
        
          // Prefer dispatchThreadgroups: dispatchThreads requires non-uniform
          // threadgroup sizes, which the iOS Simulator (and some devices) lack.
          let threadExecutionWidth: Int = threadGroupCount
          let threadsPerThreadgroup = MTLSizeMake(threadExecutionWidth, 1, 1)
          let threadgroupsPerGrid = MTLSize(width: NumberOfGridPoints / threadExecutionWidth, height: 1, depth: 1)
          commandEncoder.dispatchThreadgroups(threadgroupsPerGrid, threadsPerThreadgroup: threadsPerThreadgroup)
        
          commandEncoder.endEncoding()
        
          commandBuffer.commit()
        
          commandBuffer.waitUntilCompleted()
        
          unitsOfWorkDone += sizeOfWorkBatch
        
          if let error = commandBuffer.error
          {
            LogQueue.shared.error(destination: nil, message: "Metal error in ComputeEnergyGrid: " + error.localizedDescription)
            return []
          }
        }
        else
        {
          LogQueue.shared.error(destination: nil, message: "Metal error in ComputeEnergyGrid: Could not create command-buffers and -encoders.")
          return []
        }
      }
      while(unitsOfWorkDone < totalNumberOfAtoms)
      
      let outputPointer = bufferOutput.contents().bindMemory(to: Float.self, capacity: sizeX * sizeY * sizeZ)
      return Array(UnsafeBufferPointer(start: outputPointer, count: sizeX * sizeY * sizeZ))
    }
    return []
  }
  
  // The well-surface field: three floats per grid point, the energy U, the additively weighted (Apollonius)
  // distance d = min over atoms of (|x - a| - 2^(1/6) sigma), and the medial reliability rel --- the length
  // of the softmin-weighted average of the unit vectors toward the atoms (1 against one wall, 0 on the
  // medial axis of a channel where opposing walls cancel). The zero level set of d is the probe-contact
  // offset surface the well surface is extracted from; U supplies the depth trim and the refinement target;
  // rel marks where the channel is too narrow for a sheet and the well collapses to a 1D filament
  // (see SKMetalWellSurface).
  public func ComputeWellFieldGrid(_ sizeX: Int, sizeY: Int, sizeZ: Int, probeParameter: SIMD2<Double>) -> [Float]
  {
    guard let accumulateFunction: MTLFunction = defaultLibrary.makeFunction(name: "ComputeWellFieldGrid"),
          let accumulatePipeline: MTLComputePipelineState = try? device.makeComputePipelineState(function: accumulateFunction) else {
      LogQueue.shared.error(destination: nil, message: "Well-field Metal kernels were not found in SimulationKit.default.metallib")
      return []
    }
    
    let threadGroupCount: Int = max(accumulatePipeline.threadExecutionWidth, 1)
    guard let NumberOfGridPoints: Int = paddedNumberOfGridPoints(sizeX, sizeY, sizeZ, threadGroupCount: threadGroupCount) else
    {
      LogQueue.shared.error(destination: nil, message: "ComputeWellFieldGrid: the grid must have at least one point along each axis and no more points than the kernels can index, and the cell must have a volume.")
      return []
    }
    let temp: Int = sizeX*sizeY*sizeZ
    
    // 4 x epsilon, Lorentz-Berthelot mixed with the probe, exactly as ComputeEnergyGrid. A framework without
    // atoms has a flat field: no energy, no wall within reach, and no reliability.
    let (pos, parameters): ([SIMD4<Float>], [SIMD2<Float>]) = kernelAtoms(probeParameter: probeParameter)
    var gridPos: [SIMD4<Float>] = [SIMD4<Float>](repeating: SIMD4<Float>(0,0,0,0), count: NumberOfGridPoints)
    
    let correction: SIMD3<Double> = SIMD3<Double>(1.0/Double(numberOfReplicas.x), 1.0/Double(numberOfReplicas.y), 1.0/Double(numberOfReplicas.z))
    
    var loopindex: Int = 0
    for k in 0..<sizeZ
    {
      for j in 0..<sizeY
      {
        for i in 0..<sizeX
        {
          // spacing 1/size, the same periodic convention as ComputeEnergyGrid
          let position: SIMD3<Double> = correction * SIMD3<Double>(Double(i)/Double(sizeX),Double(j)/Double(sizeY),Double(k)/Double(sizeZ))
          gridPos[loopindex] = SIMD4<Float>(Float(position.x), Float(position.y), Float(position.z), Float(0.0))
          loopindex += 1
        }
      }
    }
    
    var replicasBufferValue: [SIMD4<Float>] = [SIMD4<Float>](repeating: SIMD4<Float>(0,0,0,0), count: totalNumberOfReplicas)
    var index = 0
    for i in 0..<numberOfReplicas.x
    {
      for j in 0..<numberOfReplicas.y
      {
        for k in 0..<numberOfReplicas.z
        {
          replicasBufferValue[index] = SIMD4<Float>(Float(Double(i)/Double(numberOfReplicas.x)), Float(Double(j)/Double(numberOfReplicas.y)), Float(Double(k)/Double(numberOfReplicas.z)), Float(0.0))
          index += 1
        }
      }
    }
    
    var NumberOfReplicasBufferValue: Int32 = Int32(totalNumberOfReplicas)
    var cell3x3Float: float3x3 = float3x3(Double3x3: replicaCell)
    
    guard let bufferAtomPositions: MTLBuffer = device.makeBuffer(bytes: pos, length: pos.count * MemoryLayout<SIMD4<Float>>.stride, options: RKMetal.hostStorage),
          let bufferGridPositions: MTLBuffer = device.makeBuffer(bytes: gridPos, length: gridPos.count * MemoryLayout<SIMD4<Float>>.stride, options: RKMetal.hostStorage),
          let bufferParameters: MTLBuffer = device.makeBuffer(bytes: parameters, length: parameters.count * MemoryLayout<SIMD2<Float>>.stride, options: RKMetal.hostStorage),
          let bufferCell: MTLBuffer = device.makeBuffer(bytes: &cell3x3Float, length: MemoryLayout<float3x3>.stride, options: RKMetal.hostStorage),
          let bufferReplicas: MTLBuffer = device.makeBuffer(bytes: &replicasBufferValue, length: totalNumberOfReplicas * MemoryLayout<SIMD4<Float>>.stride, options: RKMetal.hostStorage),
          let bufferNumberOfReplicas: MTLBuffer = device.makeBuffer(bytes: &NumberOfReplicasBufferValue, length: MemoryLayout<Int32>.stride, options: RKMetal.hostStorage),
          let bufferAccumulated: MTLBuffer = device.makeBuffer(length: NumberOfGridPoints * MemoryLayout<SIMD2<Float>>.stride, options: .storageModeShared),
          let bufferSoftmin: MTLBuffer = device.makeBuffer(length: NumberOfGridPoints * MemoryLayout<SIMD4<Float>>.stride, options: .storageModeShared),
          let bufferBlockingPockets: MTLBuffer = makeBlockingPocketBuffer() else {
      LogQueue.shared.error(destination: nil, message: "Metal error in ComputeWellFieldGrid: could not create buffers.")
      return []
    }
    var numberOfBlockingPocketsValue: Int32 = Int32(blockingPockets.count)
    var replicaCorrection: SIMD3<Float> = SIMD3<Float>(Float(correction.x), Float(correction.y), Float(correction.z))
    // energy accumulates from zero, distance accumulates through min() from +large, softmin sums from zero
    let accumulatedPointer = bufferAccumulated.contents().bindMemory(to: SIMD2<Float>.self, capacity: NumberOfGridPoints)
    for i in 0..<NumberOfGridPoints
    {
      accumulatedPointer[i] = SIMD2<Float>(0.0, 1.0e10)
    }
    memset(bufferSoftmin.contents(), 0, NumberOfGridPoints * MemoryLayout<SIMD4<Float>>.stride)
    var obtuseCell3x3Float: float3x3 = float3x3(Double3x3: obtuseCell)
    var obtuseInverse3x3Float: float3x3 = float3x3(Double3x3: obtuseInverse)
    
    // batched over atoms so no single kernel outlives the GPU watchdog, as in ComputeEnergyGrid; the last
    // batch (the only one, over no atoms, for a framework without any) holds the sum at the ceiling, writes
    // the blocking pockets onto it and settles the reliability
    var unitsOfWorkDone: Int = 0
    let sizeOfWorkBatch: Int = 8192
    repeat
    {
      var numberOfAtomsPerThreadgroup: Int32 = Int32(max(0, min(sizeOfWorkBatch,totalNumberOfAtoms-unitsOfWorkDone)))
      var lastBatch: Int32 = (unitsOfWorkDone + sizeOfWorkBatch >= totalNumberOfAtoms) ? 1 : 0
      
      guard let commandBuffer = commandQueue.makeCommandBuffer(),
            let commandEncoder = commandBuffer.makeComputeCommandEncoder() else {
        LogQueue.shared.error(destination: nil, message: "Metal error in ComputeWellFieldGrid: could not create command-buffers and -encoders.")
        return []
      }
      commandEncoder.setComputePipelineState(accumulatePipeline)
      commandEncoder.setBytes(&numberOfAtomsPerThreadgroup, length: MemoryLayout<Int32>.stride, index: 0)
      commandEncoder.setBuffer(bufferAtomPositions, offset: unitsOfWorkDone * MemoryLayout<SIMD4<Float>>.stride, index: 1)
      commandEncoder.setBuffer(bufferGridPositions, offset: 0, index: 2)
      commandEncoder.setBuffer(bufferParameters, offset: unitsOfWorkDone * MemoryLayout<SIMD2<Float>>.stride, index: 3)
      commandEncoder.setBuffer(bufferCell, offset: 0, index: 4)
      commandEncoder.setBuffer(bufferNumberOfReplicas, offset: 0, index: 5)
      commandEncoder.setBuffer(bufferReplicas, offset: 0, index: 6)
      commandEncoder.setBuffer(bufferAccumulated, offset: 0, index: 7)
      commandEncoder.setBuffer(bufferSoftmin, offset: 0, index: 8)
      commandEncoder.setBytes(&numberOfBlockingPocketsValue, length: MemoryLayout<Int32>.stride, index: 9)
      commandEncoder.setBuffer(bufferBlockingPockets, offset: 0, index: 10)
      commandEncoder.setBytes(&replicaCorrection, length: MemoryLayout<SIMD3<Float>>.stride, index: 11)
      commandEncoder.setBytes(&lastBatch, length: MemoryLayout<Int32>.stride, index: 12)
      commandEncoder.setBytes(&obtuseCell3x3Float, length: MemoryLayout<float3x3>.stride, index: 13)
      commandEncoder.setBytes(&obtuseInverse3x3Float, length: MemoryLayout<float3x3>.stride, index: 14)
      
      let threadsPerThreadgroup = MTLSizeMake(threadGroupCount, 1, 1)
      let threadgroupsPerGrid = MTLSize(width: NumberOfGridPoints / threadGroupCount, height: 1, depth: 1)
      commandEncoder.dispatchThreadgroups(threadgroupsPerGrid, threadsPerThreadgroup: threadsPerThreadgroup)
      commandEncoder.endEncoding()
      commandBuffer.commit()
      commandBuffer.waitUntilCompleted()
      
      if let error = commandBuffer.error
      {
        LogQueue.shared.error(destination: nil, message: "Metal error in ComputeWellFieldGrid: " + error.localizedDescription)
        return []
      }
      unitsOfWorkDone += sizeOfWorkBatch
    }
    while(unitsOfWorkDone < totalNumberOfAtoms)
    
    // collapse to three floats per grid point: (U, d, rel)
    let accumulated = bufferAccumulated.contents().bindMemory(to: SIMD2<Float>.self, capacity: temp)
    let softmin = bufferSoftmin.contents().bindMemory(to: SIMD4<Float>.self, capacity: temp)
    var output: [Float] = [Float](repeating: 0.0, count: 3 * temp)
    for i in 0..<temp
    {
      output[3 * i] = accumulated[i].x
      output[3 * i + 1] = accumulated[i].y
      // (no weight at all is no neighbour: not a medial voxel, and a reliability of nought)
      let s = softmin[i]
      output[3 * i + 2] = s.w > 0.0 ? simd_length(SIMD3<Float>(s.x, s.y, s.z)) / s.w : 0.0
    }
    return output
  }
  
  // Refines a well-surface vertex buffer in place: every vertex is slid along the ray toward its nearest
  // atom onto the 1D minimum of the exact analytic energy --- the true multi-atom well floor (see
  // RefineWellSurfaceVertices in ComputeEnergyGrid.metal). Marching cubes supplies the topology on the
  // probe-contact distance surface; this pass supplies the energy-accurate geometry. Vertices on the trim
  // caps (energies at the iso level) belong to the isosurface and are left alone.
  public func RefineWellSurfaceVertexBuffer(vertexBuffer: MTLBuffer, probeParameter: SIMD2<Double>, isovalue: Float)
  {
    guard let refineFunction: MTLFunction = defaultLibrary.makeFunction(name: "RefineWellSurfaceVertices"),
          let refinePipeline: MTLComputePipelineState = try? device.makeComputePipelineState(function: refineFunction) else {
      LogQueue.shared.error(destination: nil, message: "RefineWellSurfaceVertices was not found in SimulationKit.default.metallib")
      return
    }

    let numberOfVertices: Int = vertexBuffer.length / (2 * MemoryLayout<SIMD4<Float>>.stride)
    guard cellHasVolume, totalNumberOfAtoms > 0, numberOfVertices > 0 else { return }

    let correction: SIMD3<Double> = SIMD3<Double>(1.0/Double(numberOfReplicas.x), 1.0/Double(numberOfReplicas.y), 1.0/Double(numberOfReplicas.z))

    // 4 x epsilon, Lorentz-Berthelot mixed with the probe, exactly as the field kernels
    let (pos, parameters): ([SIMD4<Float>], [SIMD2<Float>]) = kernelAtoms(probeParameter: probeParameter)

    var replicasBufferValue: [SIMD4<Float>] = [SIMD4<Float>](repeating: SIMD4<Float>(0,0,0,0), count: totalNumberOfReplicas)
    var index = 0
    for i in 0..<numberOfReplicas.x
    {
      for j in 0..<numberOfReplicas.y
      {
        for k in 0..<numberOfReplicas.z
        {
          replicasBufferValue[index] = SIMD4<Float>(Float(Double(i)/Double(numberOfReplicas.x)), Float(Double(j)/Double(numberOfReplicas.y)), Float(Double(k)/Double(numberOfReplicas.z)), Float(0.0))
          index += 1
        }
      }
    }

    var numberOfAtomsValue: Int32 = Int32(totalNumberOfAtoms)
    var numberOfReplicasValue: Int32 = Int32(totalNumberOfReplicas)
    var cell3x3Float: float3x3 = float3x3(Double3x3: replicaCell)
    var inverseCell3x3Float: float3x3 = float3x3(Double3x3: replicaCell.inverse)
    var replicaCorrection: SIMD3<Float> = SIMD3<Float>(Float(correction.x), Float(correction.y), Float(correction.z))
    var isovalueValue: Float = isovalue

    guard let bufferAtomPositions: MTLBuffer = device.makeBuffer(bytes: pos, length: pos.count * MemoryLayout<SIMD4<Float>>.stride, options: RKMetal.hostStorage),
          let bufferParameters: MTLBuffer = device.makeBuffer(bytes: parameters, length: parameters.count * MemoryLayout<SIMD2<Float>>.stride, options: RKMetal.hostStorage),
          let bufferReplicas: MTLBuffer = device.makeBuffer(bytes: &replicasBufferValue, length: totalNumberOfReplicas * MemoryLayout<SIMD4<Float>>.stride, options: RKMetal.hostStorage),
          let bufferBlockingPockets: MTLBuffer = makeBlockingPocketBuffer() else {
      LogQueue.shared.error(destination: nil, message: "Metal error in RefineWellSurfaceVertexBuffer: could not create buffers.")
      return
    }
    var numberOfBlockingPocketsValue: Int32 = Int32(blockingPockets.count)
    var obtuseCell3x3Float: float3x3 = float3x3(Double3x3: obtuseCell)
    var obtuseInverse3x3Float: float3x3 = float3x3(Double3x3: obtuseInverse)

    // batched over vertices so no single kernel outlives the GPU watchdog
    let sizeOfWorkBatch: Int = 1 << 20
    var verticesDone: Int = 0
    while verticesDone < numberOfVertices
    {
      var verticesInBatch: UInt32 = UInt32(min(sizeOfWorkBatch, numberOfVertices - verticesDone))

      guard let commandBuffer = commandQueue.makeCommandBuffer(),
            let commandEncoder = commandBuffer.makeComputeCommandEncoder() else {
        LogQueue.shared.error(destination: nil, message: "Metal error in RefineWellSurfaceVertexBuffer: could not create command-buffers and -encoders.")
        return
      }
      commandEncoder.setComputePipelineState(refinePipeline)
      commandEncoder.setBytes(&numberOfAtomsValue, length: MemoryLayout<Int32>.stride, index: 0)
      commandEncoder.setBuffer(bufferAtomPositions, offset: 0, index: 1)
      commandEncoder.setBuffer(bufferParameters, offset: 0, index: 2)
      commandEncoder.setBytes(&cell3x3Float, length: MemoryLayout<float3x3>.stride, index: 3)
      commandEncoder.setBytes(&inverseCell3x3Float, length: MemoryLayout<float3x3>.stride, index: 4)
      commandEncoder.setBytes(&numberOfReplicasValue, length: MemoryLayout<Int32>.stride, index: 5)
      commandEncoder.setBuffer(bufferReplicas, offset: 0, index: 6)
      commandEncoder.setBytes(&replicaCorrection, length: MemoryLayout<SIMD3<Float>>.stride, index: 7)
      commandEncoder.setBytes(&isovalueValue, length: MemoryLayout<Float>.stride, index: 8)
      commandEncoder.setBytes(&verticesInBatch, length: MemoryLayout<UInt32>.stride, index: 9)
      commandEncoder.setBuffer(vertexBuffer, offset: verticesDone * 2 * MemoryLayout<SIMD4<Float>>.stride, index: 10)
      commandEncoder.setBytes(&numberOfBlockingPocketsValue, length: MemoryLayout<Int32>.stride, index: 11)
      commandEncoder.setBuffer(bufferBlockingPockets, offset: 0, index: 12)
      commandEncoder.setBytes(&obtuseCell3x3Float, length: MemoryLayout<float3x3>.stride, index: 13)
      commandEncoder.setBytes(&obtuseInverse3x3Float, length: MemoryLayout<float3x3>.stride, index: 14)

      let width: Int = max(refinePipeline.threadExecutionWidth, 1)
      commandEncoder.dispatchThreadgroups(MTLSize(width: (Int(verticesInBatch) + width - 1) / width, height: 1, depth: 1), threadsPerThreadgroup: MTLSizeMake(width, 1, 1))
      commandEncoder.endEncoding()
      commandBuffer.commit()
      commandBuffer.waitUntilCompleted()

      if let error = commandBuffer.error
      {
        LogQueue.shared.error(destination: nil, message: "Metal error in RefineWellSurfaceVertexBuffer: " + error.localizedDescription)
        return
      }
      verticesDone += Int(verticesInBatch)
    }
  }

}
