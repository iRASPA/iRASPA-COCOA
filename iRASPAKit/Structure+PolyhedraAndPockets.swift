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

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Foundation
import simd
import MathKit
import RenderKit
import SymmetryKit
import SimulationKit

extension Structure
{
  // MARK: -
  // MARK: Blocking pockets
  
  /// Reads blocking pockets from the contents of a RASPA '.block'-file.
  ///
  /// The first line holds the number of pockets, every following line holds a fractional position and
  /// a radius in Angstrom. Lines that do not hold four numbers (like the count on the first line) are
  /// skipped, so that files without a count and files with comments are read as well.
  ///
  /// - parameter contents: the complete contents of the '.block'-file.
  /// - returns: the fractional positions (x,y,z) and radii (w) of the blocking pockets.
  public static func parseBlockingPockets(contents: String) -> [SIMD4<Double>]
  {
    var blockingPockets: [SIMD4<Double>] = []
    
    for line in contents.components(separatedBy: .newlines)
    {
      var strippedLine: String = line
      for commentMarker in ["#", "//", "!", ";"]
      {
        if let range: Range<String.Index> = strippedLine.range(of: commentMarker)
        {
          strippedLine = String(strippedLine[strippedLine.startIndex..<range.lowerBound])
        }
      }
      
      let words: [String] = strippedLine.components(separatedBy: CharacterSet(charactersIn: " \t,")).filter{!$0.isEmpty}
      if words.count < 4
      {
        continue
      }
      
      guard let x: Double = Double(words[0]),
            let y: Double = Double(words[1]),
            let z: Double = Double(words[2]),
            let radius: Double = Double(words[3]) else {continue}
      
      blockingPockets.append(SIMD4<Double>(x, y, z, radius))
    }
    
    return blockingPockets
  }
  
  /// The blocking pockets as translucent spheres, one instance per pocket per cell replica.
  ///
  /// The pockets are stored as fractional positions, so they follow the content shift and flip of the
  /// cell just like the atoms do, and the radius is used unchanged as the sphere radius in Angstrom.
  /// Every sphere shares one material, which travels in the uniforms, so an instance carries only its
  /// placement.
  ///
  /// A sphere that sits near a face, edge or corner of a periodic cell sticks out of that cell. The
  /// protruding cap is drawn again on the opposite side, as many lattice images as the radius needs,
  /// so a pocket at the origin fills all eight corners and a sphere larger than the cell wraps more
  /// than once.
  public var renderBlockingPockets: [RKInPerInstanceAttributesAtoms]
  {
    guard !blockingPockets.isEmpty else {return []}
    
    var data: [RKInPerInstanceAttributesAtoms] = []
    
    let minimumReplicaX: Int = Int(self.cell.minimumReplica.x)
    let minimumReplicaY: Int = Int(self.cell.minimumReplica.y)
    let minimumReplicaZ: Int = Int(self.cell.minimumReplica.z)
    let maximumReplicaX: Int = Int(self.cell.maximumReplica.x)
    let maximumReplicaY: Int = Int(self.cell.maximumReplica.y)
    let maximumReplicaZ: Int = Int(self.cell.maximumReplica.z)
    
    func wrapRange(center: Double, radius: Double, width: Double, replicaMin: Int, replicaMax: Int) -> ClosedRange<Int>
    {
      guard self.periodic, width > 1.0e-12, radius > 0.0 else {return replicaMin...replicaMax}
      let fractionalRadius: Double = radius / width
      let boxMin: Double = Double(replicaMin)
      let boxMax: Double = Double(replicaMax) + 1.0
      let wrappedMin: Int = Int(ceil(boxMin - center - fractionalRadius + 1.0e-12))
      let wrappedMax: Int = Int(floor(boxMax - center + fractionalRadius - 1.0e-12))
      let lower: Int = min(replicaMin, wrappedMin)
      let upper: Int = max(replicaMax, wrappedMax)
      return lower...max(lower, upper)
    }
    
    let widths: SIMD3<Double> = self.cell.perpendicularWidths
    
    for blockingPocket in blockingPockets
    {
      let position: SIMD3<Double> = SIMD3<Double>.flip(v: SIMD3<Double>(blockingPocket.x, blockingPocket.y, blockingPocket.z), flip: cell.contentFlip, boundary: SIMD3<Double>(1.0,1.0,1.0))
      let base: SIMD3<Double> = position + cell.contentShift
      let radius: Double = blockingPocket.w
      
      let rangeX: ClosedRange<Int> = wrapRange(center: base.x, radius: radius, width: widths.x, replicaMin: minimumReplicaX, replicaMax: maximumReplicaX)
      let rangeY: ClosedRange<Int> = wrapRange(center: base.y, radius: radius, width: widths.y, replicaMin: minimumReplicaY, replicaMax: maximumReplicaY)
      let rangeZ: ClosedRange<Int> = wrapRange(center: base.z, radius: radius, width: widths.z, replicaMin: minimumReplicaZ, replicaMax: maximumReplicaZ)
      
      for k1 in rangeX
      {
        for k2 in rangeY
        {
          for k3 in rangeZ
          {
            let fractionalPosition: SIMD3<Double> = SIMD3<Double>(x: position.x + Double(k1), y: position.y + Double(k2), z: position.z + Double(k3)) + cell.contentShift
            let cartesianPosition: SIMD3<Double> = cell.convertToCartesian(fractionalPosition)
            
            var instance: RKInPerInstanceAttributesAtoms = RKInPerInstanceAttributesAtoms()
            instance.position = SIMD4<Float>(x: Float(cartesianPosition.x), y: Float(cartesianPosition.y), z: Float(cartesianPosition.z), w: 1.0)
            instance.scale = SIMD4<Float>(repeating: Float(blockingPocket.w))
            instance.tag = UInt32(data.count)
            data.append(instance)
          }
        }
      }
    }
    
    return data
  }

  /// Periodic lattice translation vectors for replicating object-space polyhedra across supercells.
  /// When clipping to the unit cell is enabled on a periodic structure, includes a +-1 cell margin
  /// so cages straddling cell boundaries still contribute their interior portions cleanly.
  public var polyhedraReplicaShifts: [SIMD4<Float>]
  {
    guard self.periodic else
    {
      return [SIMD4<Float>(0.0, 0.0, 0.0, 0.0)]
    }

    let margin: Int = self.polyhedraClipToUnitCell ? 1 : 0
    let minX: Int = Int(self.cell.minimumReplica.x) - margin
    let maxX: Int = Int(self.cell.maximumReplica.x) + margin
    let minY: Int = Int(self.cell.minimumReplica.y) - margin
    let maxY: Int = Int(self.cell.maximumReplica.y) + margin
    let minZ: Int = Int(self.cell.minimumReplica.z) - margin
    let maxZ: Int = Int(self.cell.maximumReplica.z) + margin

    var shifts: [SIMD4<Float>] = []
    shifts.reserveCapacity((maxX - minX + 1) * (maxY - minY + 1) * (maxZ - minZ + 1))
    for k1 in minX...maxX
    {
      for k2 in minY...maxY
      {
        for k3 in minZ...maxZ
        {
          let cart: SIMD3<Double> = self.cell.convertToCartesian(SIMD3<Double>(Double(k1), Double(k2), Double(k3)))
          shifts.append(SIMD4<Float>(Float(cart.x), Float(cart.y), Float(cart.z), 0.0))
        }
      }
    }
    return shifts
  }

  /// Clears any attached translucent polyhedra mesh and disables polyhedra rendering.
  public func clearPolyhedra()
  {
    self.drawPolyhedra = false
    self.polyhedraVertices = []
    self.polyhedraIndices = []
    self.polyhedraDrawRanges = []
    self.polyhedraSavedColors = nil
    self.polyhedraSavedVisibleIndices = nil
    self.polyhedraCacheVersion &+= 1
  }

  /// Invalidates cached polyhedra geometry without changing the user's `drawPolyhedra` toggle,
  /// preserving custom per-type colors and visibility toggles so the next reload rebuilds faithfully.
  public func invalidatePolyhedraCache()
  {
    if !self.polyhedraDrawRanges.isEmpty
    {
      self.polyhedraSavedColors = self.polyhedraDrawRanges.map {
        NSColor(calibratedRed: CGFloat($0.color.x), green: CGFloat($0.color.y), blue: CGFloat($0.color.z), alpha: 1.0)
      }
      self.polyhedraSavedVisibleIndices = Set(self.polyhedraDrawRanges.indices.filter { self.polyhedraDrawRanges[$0].isVisible })
    }
    self.polyhedraVertices = []
    self.polyhedraIndices = []
    self.polyhedraDrawRanges = []
    self.polyhedraCacheVersion &+= 1
  }

  /// Curated color palette for distinguishing natural-tiling cage types in both the strip and 3D view.
  public static let defaultTilePolyhedraColors: [NSColor] = [
    NSColor(calibratedRed: 0.22, green: 0.62, blue: 0.86, alpha: 1.0), // sky blue
    NSColor(calibratedRed: 0.90, green: 0.56, blue: 0.18, alpha: 1.0), // warm amber
    NSColor(calibratedRed: 0.25, green: 0.72, blue: 0.52, alpha: 1.0), // teal green
    NSColor(calibratedRed: 0.84, green: 0.34, blue: 0.44, alpha: 1.0), // coral rose
    NSColor(calibratedRed: 0.56, green: 0.44, blue: 0.84, alpha: 1.0), // lavender
    NSColor(calibratedRed: 0.78, green: 0.70, blue: 0.22, alpha: 1.0), // ochre gold
    NSColor(calibratedRed: 0.28, green: 0.76, blue: 0.82, alpha: 1.0), // cyan
    NSColor(calibratedRed: 0.82, green: 0.46, blue: 0.70, alpha: 1.0)  // orchid
  ]

  public static func defaultTilePolyhedronColor(at index: Int) -> NSColor
  {
    let palette: [NSColor] = Structure.defaultTilePolyhedraColors
    return palette[abs(index) % palette.count]
  }

  /// Builds flat-shaded fan-triangulated polyhedra buffers from a zeolite natural tiling, grouping
  /// triangles into one `RKPolyhedronDrawRange` per tile type so each cage class can be toggled or
  /// recolored without rebuilding GPU buffers.
  public func setNaturalTilingPolyhedra(
    _ mapped: SKNaturalTilingAssigner.MappedTiling?,
    colors: [NSColor]? = nil,
    visibleTypeIndices: Set<Int>? = nil,
    shrinkFactor: Double = 0.96)
  {
    guard let mapped: SKNaturalTilingAssigner.MappedTiling = mapped,
          !mapped.tiling.tiles.isEmpty,
          !mapped.fractionalPositions.isEmpty
    else
    {
      self.polyhedraVertices = []
      self.polyhedraIndices = []
      self.polyhedraDrawRanges = []
      return
    }

    let tiling: SKNaturalTilingAssigner.NaturalTiling = mapped.tiling
    let fracPositions: [SIMD3<Double>] = mapped.fractionalPositions
    let flip: Bool3 = self.cell.contentFlip
    let oddFlip: Bool = ((flip.x ? 1 : 0) + (flip.y ? 1 : 0) + (flip.z ? 1 : 0)) % 2 == 1
    let shift: SIMD3<Double> = self.cell.contentShift
    let boundary: SIMD3<Double> = SIMD3<Double>(1.0, 1.0, 1.0)
    let clampedShrink: Double = max(0.5, min(1.0, shrinkFactor))

    func objectSpacePosition(for site: SKNaturalTilingAssigner.Site) -> SIMD3<Double>
    {
      let rawFrac: SIMD3<Double> = fracPositions[site.vertex]
        + SIMD3<Double>(Double(site.cell.x), Double(site.cell.y), Double(site.cell.z))
      let flipped: SIMD3<Double> = SIMD3<Double>.flip(v: rawFrac, flip: flip, boundary: boundary)
      return self.cell.convertToCartesian(flipped + shift)
    }

    var vertices: [RKPrimitiveVertex] = []
    var indices: [UInt32] = []
    var ranges: [RKPolyhedronDrawRange] = []
    ranges.reserveCapacity(tiling.tileTypes.count)

    for (typeIdx, tileType) in tiling.tileTypes.enumerated()
    {
      let nsColor: NSColor
      if let colors: [NSColor] = colors, typeIdx < colors.count
      {
        nsColor = colors[typeIdx]
      }
      else
      {
        nsColor = Structure.defaultTilePolyhedronColor(at: typeIdx)
      }
      let color4: SIMD4<Float> = SIMD4<Float>(color: nsColor)
      let rangeStart: Int = indices.count

      for tileIdx in tileType.tileIndices
      {
        guard tileIdx >= 0 && tileIdx < tiling.tiles.count else { continue }
        let tile: SKNaturalTilingAssigner.Tile = tiling.tiles[tileIdx]

        let flippedCenterFrac: SIMD3<Double> = SIMD3<Double>.flip(v: tile.centerFractional, flip: flip, boundary: boundary)
        let tileCenter: SIMD3<Double> = self.cell.convertToCartesian(flippedCenterFrac + shift)

        for face in tile.faces
        {
          let count: Int = face.sites.count
          guard count >= 3 else { continue }

          var pts: [SIMD3<Double>] = []
          pts.reserveCapacity(count)
          var faceSum: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
          for site in face.sites
          {
            let pRaw: SIMD3<Double> = objectSpacePosition(for: site)
            let p: SIMD3<Double> = tileCenter + clampedShrink * (pRaw - tileCenter)
            pts.append(p)
            faceSum += p
          }
          let faceCenter: SIMD3<Double> = faceSum / Double(count)

          for k in 0..<count
          {
            let p0: SIMD3<Double> = pts[k]
            let p1: SIMD3<Double> = pts[(k + 1) % count]
            var normalD: SIMD3<Double> = simd_cross(p0 - faceCenter, p1 - faceCenter)
            if oddFlip
            {
              normalD = -normalD
            }
            let len: Double = simd_length(normalD)
            guard len > 1.0e-12 else { continue }
            normalD /= len

            let n4: SIMD4<Float> = SIMD4<Float>(Float(normalD.x), Float(normalD.y), Float(normalD.z), 0.0)
            let vCenter: RKPrimitiveVertex = RKPrimitiveVertex(
              position: SIMD4<Float>(Float(faceCenter.x), Float(faceCenter.y), Float(faceCenter.z), 1.0),
              normal: n4,
              color: color4,
              st: SIMD2<Float>(0.0, 0.0))
            let v0: RKPrimitiveVertex = RKPrimitiveVertex(
              position: SIMD4<Float>(Float(p0.x), Float(p0.y), Float(p0.z), 1.0),
              normal: n4,
              color: color4,
              st: SIMD2<Float>(1.0, 0.0))
            let v1: RKPrimitiveVertex = RKPrimitiveVertex(
              position: SIMD4<Float>(Float(p1.x), Float(p1.y), Float(p1.z), 1.0),
              normal: n4,
              color: color4,
              st: SIMD2<Float>(1.0, 0.0))

            let base: UInt32 = UInt32(vertices.count)
            // MetalRenderer sets MTLWinding.clockwise for front faces:
            // When !oddFlip, (faceCenter, p0, p1) is CCW from outside, so (faceCenter, p1, p0) is CW.
            // When oddFlip, (faceCenter, p0, p1) is already CW from outside.
            if oddFlip
            {
              vertices.append(vCenter)
              vertices.append(v0)
              vertices.append(v1)
            }
            else
            {
              vertices.append(vCenter)
              vertices.append(v1)
              vertices.append(v0)
            }
            indices.append(base)
            indices.append(base + 1)
            indices.append(base + 2)
          }
        }
      }

      let isVisible: Bool = visibleTypeIndices?.contains(typeIdx) ?? true
      ranges.append(RKPolyhedronDrawRange(
        indexOffset: rangeStart,
        indexCount: indices.count - rangeStart,
        color: color4,
        isVisible: isVisible))
    }

    self.polyhedraVertices = vertices
    self.polyhedraIndices = indices
    self.polyhedraDrawRanges = ranges
    self.polyhedraBuiltFlip = flip
    self.polyhedraBuiltShift = shift
  }

  /// Builds flat-shaded fan-triangulated polyhedra buffers from local coordination polyhedra
  /// (such as perovskite BX6 octahedra), grouping triangles into one `RKPolyhedronDrawRange` per
  /// coordination type so each class can be toggled or recolored without rebuilding GPU buffers.
  public func setCoordinationPolyhedra(
    _ mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra?,
    colors: [NSColor]? = nil,
    visibleTypeIndices: Set<Int>? = nil,
    shrinkFactor: Double = 0.99)
  {
    guard let mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra = mapped,
          !mapped.polyhedra.isEmpty
    else
    {
      self.polyhedraVertices = []
      self.polyhedraIndices = []
      self.polyhedraDrawRanges = []
      return
    }

    let flip: Bool3 = self.cell.contentFlip
    let oddFlip: Bool = ((flip.x ? 1 : 0) + (flip.y ? 1 : 0) + (flip.z ? 1 : 0)) % 2 == 1
    let shift: SIMD3<Double> = self.cell.contentShift
    let boundary: SIMD3<Double> = SIMD3<Double>(1.0, 1.0, 1.0)
    let clampedShrink: Double = max(0.5, min(1.0, shrinkFactor))

    func objectSpacePosition(for rawFrac: SIMD3<Double>) -> SIMD3<Double>
    {
      let flipped: SIMD3<Double> = SIMD3<Double>.flip(v: rawFrac, flip: flip, boundary: boundary)
      return self.cell.convertToCartesian(flipped + shift)
    }

    var vertices: [RKPrimitiveVertex] = []
    var indices: [UInt32] = []
    var ranges: [RKPolyhedronDrawRange] = []
    ranges.reserveCapacity(mapped.polyhedronTypes.count)

    for (typeIdx, polyType) in mapped.polyhedronTypes.enumerated()
    {
      let nsColor: NSColor
      if let colors: [NSColor] = colors, typeIdx < colors.count
      {
        nsColor = colors[typeIdx]
      }
      else
      {
        nsColor = Structure.defaultTilePolyhedronColor(at: typeIdx)
      }
      let color4: SIMD4<Float> = SIMD4<Float>(color: nsColor)
      let rangeStart: Int = indices.count

      for polyIdx in polyType.polyhedronIndices
      {
        guard polyIdx >= 0 && polyIdx < mapped.polyhedra.count else { continue }
        let poly: SKCoordinationPolyhedraAssigner.Polyhedron = mapped.polyhedra[polyIdx]
        let polyCenter: SIMD3<Double> = objectSpacePosition(for: poly.centerFractional)

        for face in poly.faces
        {
          let count: Int = face.fractionalVertices.count
          guard count >= 3 else { continue }

          var pts: [SIMD3<Double>] = []
          pts.reserveCapacity(count)
          var faceSum: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
          for frac in face.fractionalVertices
          {
            let pRaw: SIMD3<Double> = objectSpacePosition(for: frac)
            let p: SIMD3<Double> = polyCenter + clampedShrink * (pRaw - polyCenter)
            pts.append(p)
            faceSum += p
          }
          let faceCenter: SIMD3<Double> = faceSum / Double(count)

          for k in 0..<count
          {
            let p0: SIMD3<Double> = pts[k]
            let p1: SIMD3<Double> = pts[(k + 1) % count]
            var normalD: SIMD3<Double> = simd_cross(p0 - faceCenter, p1 - faceCenter)
            if oddFlip
            {
              normalD = -normalD
            }
            let len: Double = simd_length(normalD)
            guard len > 1.0e-12 else { continue }
            normalD /= len

            let n4: SIMD4<Float> = SIMD4<Float>(Float(normalD.x), Float(normalD.y), Float(normalD.z), 0.0)
            let vCenter: RKPrimitiveVertex = RKPrimitiveVertex(
              position: SIMD4<Float>(Float(faceCenter.x), Float(faceCenter.y), Float(faceCenter.z), 1.0),
              normal: n4,
              color: color4,
              st: SIMD2<Float>(0.0, 0.0))
            let v0: RKPrimitiveVertex = RKPrimitiveVertex(
              position: SIMD4<Float>(Float(p0.x), Float(p0.y), Float(p0.z), 1.0),
              normal: n4,
              color: color4,
              st: SIMD2<Float>(1.0, 0.0))
            let v1: RKPrimitiveVertex = RKPrimitiveVertex(
              position: SIMD4<Float>(Float(p1.x), Float(p1.y), Float(p1.z), 1.0),
              normal: n4,
              color: color4,
              st: SIMD2<Float>(1.0, 0.0))

            let base: UInt32 = UInt32(vertices.count)
            if oddFlip
            {
              vertices.append(vCenter)
              vertices.append(v0)
              vertices.append(v1)
            }
            else
            {
              vertices.append(vCenter)
              vertices.append(v1)
              vertices.append(v0)
            }
            indices.append(base)
            indices.append(base + 1)
            indices.append(base + 2)
          }
        }
      }

      let isVisible: Bool = visibleTypeIndices?.contains(typeIdx) ?? true
      ranges.append(RKPolyhedronDrawRange(
        indexOffset: rangeStart,
        indexCount: indices.count - rangeStart,
        color: color4,
        isVisible: isVisible))
    }

    self.polyhedraVertices = vertices
    self.polyhedraIndices = indices
    self.polyhedraDrawRanges = ranges
    self.polyhedraBuiltFlip = flip
    self.polyhedraBuiltShift = shift
  }
  
}
