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

import Cocoa
import Metal
import UniformTypeIdentifiers
import simd
import PythonKit
import SymmetryKit
import MathKit
import RenderKit
import iRASPAKit

// MARK: - Dirty Tracking & Per-Window Bridge Context

struct PythonDirtyFlags: OptionSet
{
  let rawValue: Int

  static let camera: PythonDirtyFlags       = PythonDirtyFlags(rawValue: 1 << 0)
  static let selection: PythonDirtyFlags    = PythonDirtyFlags(rawValue: 1 << 1)
  static let visibility: PythonDirtyFlags   = PythonDirtyFlags(rawValue: 1 << 2)
  static let atomGeometry: PythonDirtyFlags = PythonDirtyFlags(rawValue: 1 << 3)
  static let appearance: PythonDirtyFlags   = PythonDirtyFlags(rawValue: 1 << 4)
  static let background: PythonDirtyFlags   = PythonDirtyFlags(rawValue: 1 << 5)
  static let boundingBox: PythonDirtyFlags  = PythonDirtyFlags(rawValue: 1 << 6)
}

private struct PythonStructureUndoSnapshot
{
  struct NodeState
  {
    let node: SKAtomTreeNode
    let displayName: String
    let children: [SKAtomTreeNode]
    let styleOverride: SKAtomGroupStyleOverride
    let styleScaleFactor: Double
    let excludeFromSurface: Bool
  }

  struct AtomState
  {
    let atom: SKAsymmetricAtom
    let position: SIMD3<Double>
    let displacement: SIMD3<Double>
    let elementIdentifier: Int
    let displayName: String
    let uniqueForceFieldName: String
    let residueName: String
    let residueSequenceNumber: Int
    let chainIdentifier: Character
    let segmentIdentifier: String
    let charge: Double
    let occupancy: Double
    let temperaturefactor: Double
    let drawRadius: Double
    let color: NSColor
    let colorOverride: NSColor?
    let isVisible: Bool
    let isRibbonVisible: Bool
  }

  let rootNodes: [SKAtomTreeNode]
  let nodeStates: [NodeState]
  let atomStates: [AtomState]
  let selectedTreeNodes: Set<SKAtomTreeNode>
  let selectedTreeNode: SKAtomTreeNode?

  let structureDisplayName: String
  let isVisible: Bool
  let drawAtoms: Bool
  let drawBonds: Bool
  let drawUnitCell: Bool
  let atomScaleFactor: Double
  let bondScaleFactor: Double
  let atomRepresentationStyle: Structure.RepresentationStyle
  let atomRepresentationType: Structure.RepresentationType
  let drawRibbon: Bool?
  let ribbonScaleFactor: Double?
  let drawPolyhedra: Bool
  let polyhedraOpacity: Double
  let polyhedraClipToUnitCell: Bool
  let polyhedraEdgeStrength: Double
  let polyhedraDrawRanges: [RKPolyhedronDrawRange]
  let polyhedraSavedColors: [NSColor]?
  let polyhedraSavedVisibleIndices: Set<Int>?

  static func capture(from structure: Structure) -> PythonStructureUndoSnapshot
  {
    var nodes: [NodeState] = []
    var atoms: [AtomState] = []
    var seenAtoms: Set<ObjectIdentifier> = []

    func visit(_ list: [SKAtomTreeNode])
    {
      for node in list
      {
        nodes.append(NodeState(node: node,
                               displayName: node.displayName,
                               children: node.childNodes,
                               styleOverride: node.styleOverride,
                               styleScaleFactor: node.styleScaleFactor,
                               excludeFromSurface: node.excludeFromSurface))
        let atom: SKAsymmetricAtom = node.representedObject
        if seenAtoms.insert(ObjectIdentifier(atom)).inserted
        {
          atoms.append(AtomState(atom: atom,
                                 position: atom.position,
                                 displacement: atom.displacement,
                                 elementIdentifier: atom.elementIdentifier,
                                 displayName: atom.displayName,
                                 uniqueForceFieldName: atom.uniqueForceFieldName,
                                 residueName: atom.residueName,
                                 residueSequenceNumber: atom.residueSequenceNumber,
                                 chainIdentifier: atom.chainIdentifier,
                                 segmentIdentifier: atom.segmentIdentifier,
                                 charge: atom.charge,
                                 occupancy: atom.occupancy,
                                 temperaturefactor: atom.temperaturefactor,
                                 drawRadius: atom.drawRadius,
                                 color: atom.color,
                                 colorOverride: atom.colorOverride,
                                 isVisible: atom.isVisible,
                                 isRibbonVisible: atom.isRibbonVisible))
        }
        if !node.childNodes.isEmpty
        {
          visit(node.childNodes)
        }
      }
    }

    let roots: [SKAtomTreeNode] = structure.atomTreeController.rootNodes
    visit(roots)

    return PythonStructureUndoSnapshot(
      rootNodes: roots,
      nodeStates: nodes,
      atomStates: atoms,
      selectedTreeNodes: structure.atomTreeController.selectedTreeNodes,
      selectedTreeNode: structure.atomTreeController.selectedTreeNode,
      structureDisplayName: structure.displayName,
      isVisible: structure.isVisible,
      drawAtoms: structure.drawAtoms,
      drawBonds: structure.drawBonds,
      drawUnitCell: structure.drawUnitCell,
      atomScaleFactor: structure.atomScaleFactor,
      bondScaleFactor: structure.bondScaleFactor,
      atomRepresentationStyle: structure.atomRepresentationStyle,
      atomRepresentationType: structure.atomRepresentationType,
      drawRibbon: structure.ribbonAppearanceEditor?.drawRibbon,
      ribbonScaleFactor: structure.ribbonAppearanceEditor?.ribbonScaleFactor,
      drawPolyhedra: structure.drawPolyhedra,
      polyhedraOpacity: structure.polyhedraOpacity,
      polyhedraClipToUnitCell: structure.polyhedraClipToUnitCell,
      polyhedraEdgeStrength: structure.polyhedraEdgeStrength,
      polyhedraDrawRanges: structure.polyhedraDrawRanges,
      polyhedraSavedColors: structure.polyhedraSavedColors,
      polyhedraSavedVisibleIndices: structure.polyhedraSavedVisibleIndices
    )
  }

  func differs(from structure: Structure) -> Bool
  {
    if structureDisplayName != structure.displayName ||
       isVisible != structure.isVisible ||
       drawAtoms != structure.drawAtoms ||
       drawBonds != structure.drawBonds ||
       drawUnitCell != structure.drawUnitCell ||
       atomScaleFactor != structure.atomScaleFactor ||
       bondScaleFactor != structure.bondScaleFactor ||
       atomRepresentationStyle != structure.atomRepresentationStyle ||
       atomRepresentationType != structure.atomRepresentationType ||
       drawRibbon != structure.ribbonAppearanceEditor?.drawRibbon ||
       ribbonScaleFactor != structure.ribbonAppearanceEditor?.ribbonScaleFactor ||
       drawPolyhedra != structure.drawPolyhedra ||
       polyhedraOpacity != structure.polyhedraOpacity ||
       polyhedraClipToUnitCell != structure.polyhedraClipToUnitCell ||
       polyhedraEdgeStrength != structure.polyhedraEdgeStrength ||
       polyhedraDrawRanges.count != structure.polyhedraDrawRanges.count
    {
      return true
    }
    for (a, b) in zip(polyhedraDrawRanges, structure.polyhedraDrawRanges)
    {
      if a.isVisible != b.isVisible || a.color != b.color { return true }
    }
    let currentRoots: [SKAtomTreeNode] = structure.atomTreeController.rootNodes
    if currentRoots.count != rootNodes.count { return true }
    for (a, b) in zip(rootNodes, currentRoots) where a !== b { return true }

    for ns in nodeStates
    {
      if ns.node.displayName != ns.displayName ||
         ns.node.styleOverride != ns.styleOverride ||
         ns.node.styleScaleFactor != ns.styleScaleFactor ||
         ns.node.excludeFromSurface != ns.excludeFromSurface ||
         ns.node.childNodes.count != ns.children.count
      {
        return true
      }
      for (c1, c2) in zip(ns.children, ns.node.childNodes) where c1 !== c2 { return true }
    }
    for s in atomStates
    {
      let a: SKAsymmetricAtom = s.atom
      if a.position != s.position ||
         a.displacement != s.displacement ||
         a.elementIdentifier != s.elementIdentifier ||
         a.displayName != s.displayName ||
         a.uniqueForceFieldName != s.uniqueForceFieldName ||
         a.charge != s.charge ||
         a.occupancy != s.occupancy ||
         a.temperaturefactor != s.temperaturefactor ||
         a.drawRadius != s.drawRadius ||
         a.isVisible != s.isVisible ||
         a.isRibbonVisible != s.isRibbonVisible ||
         a.color != s.color ||
         a.colorOverride != s.colorOverride
      {
        return true
      }
    }
    return false
  }

  func restore(to structure: Structure)
  {
    var geometryChanged: Bool = false
    var ribbonChanged: Bool = false

    for ns in nodeStates
    {
      ns.node.displayName = ns.displayName
      ns.node.childNodes = ns.children
      ns.node.styleOverride = ns.styleOverride
      ns.node.styleScaleFactor = ns.styleScaleFactor
      ns.node.excludeFromSurface = ns.excludeFromSurface
      for child in ns.children
      {
        child.parentNode = ns.node
      }
    }
    structure.atomTreeController.rootNodes = rootNodes
    structure.atomTreeController.selectedTreeNodes = selectedTreeNodes
    structure.atomTreeController.selectedTreeNode = selectedTreeNode

    for s in atomStates
    {
      let a: SKAsymmetricAtom = s.atom
      let posChanged: Bool = (a.position != s.position || a.displacement != s.displacement || a.elementIdentifier != s.elementIdentifier)
      if a.isRibbonVisible != s.isRibbonVisible || a.colorOverride != s.colorOverride
      {
        ribbonChanged = true
      }
      a.position = s.position
      a.displacement = s.displacement
      a.elementIdentifier = s.elementIdentifier
      a.displayName = s.displayName
      a.uniqueForceFieldName = s.uniqueForceFieldName
      a.residueName = s.residueName
      a.residueSequenceNumber = s.residueSequenceNumber
      a.chainIdentifier = s.chainIdentifier
      a.segmentIdentifier = s.segmentIdentifier
      a.charge = s.charge
      a.occupancy = s.occupancy
      a.temperaturefactor = s.temperaturefactor
      a.drawRadius = s.drawRadius
      a.color = s.color
      a.colorOverride = s.colorOverride
      a.isVisible = s.isVisible
      a.isRibbonVisible = s.isRibbonVisible
      if posChanged
      {
        structure.expandSymmetry(asymmetricAtom: a)
        geometryChanged = true
      }
    }

    structure.displayName = structureDisplayName
    structure.isVisible = isVisible
    structure.drawAtoms = drawAtoms
    structure.drawBonds = drawBonds
    structure.drawUnitCell = drawUnitCell
    structure.atomScaleFactor = atomScaleFactor
    structure.bondScaleFactor = bondScaleFactor
    structure.atomRepresentationStyle = atomRepresentationStyle
    structure.atomRepresentationType = atomRepresentationType
    if let r = drawRibbon { structure.ribbonAppearanceEditor?.drawRibbon = r; ribbonChanged = true }
    if let rs = ribbonScaleFactor { structure.ribbonAppearanceEditor?.ribbonScaleFactor = rs; ribbonChanged = true }
    structure.drawPolyhedra = drawPolyhedra
    structure.polyhedraOpacity = polyhedraOpacity
    structure.polyhedraClipToUnitCell = polyhedraClipToUnitCell
    structure.polyhedraEdgeStrength = polyhedraEdgeStrength
    structure.polyhedraDrawRanges = polyhedraDrawRanges
    structure.polyhedraSavedColors = polyhedraSavedColors
    structure.polyhedraSavedVisibleIndices = polyhedraSavedVisibleIndices

    structure.atomTreeController.tag()
    structure.atomTreeController.updateFilteredNodes()
    SKBuildingBlockAssigner.reorderBonds(of: structure.bondSetController)
    if geometryChanged
    {
      structure.reComputeBoundingBox()
      structure.invalidatePolyhedraCache()
    }
    if ribbonChanged && structure.ribbonAppearanceEditor?.drawRibbon == true
    {
      structure.rebuildRibbonMesh()
    }
  }
}

final class PythonBridgeContext
{
  weak var windowController: iRASPAWindowController?
  var headlessProject: ProjectStructureNode? = nil
  var dirtyFlags: PythonDirtyFlags = []
  var dirtyAtomGeometryStructures: [ObjectIdentifier: Structure] = [:]
  var dirtyRibbonStructures: [ObjectIdentifier: Structure] = [:]
  var dirtyNonCurrentAOStructures: [ObjectIdentifier: Structure] = [:]
  var batchDepth: Int = 0
  /// Stack of active `with iraspa.all_frames(frames=None):` scopes; `nil` entry means all frames.
  var allFramesStack: [[Int]?] = []
  /// User-selected working directory (defaults to real ~/Downloads in sandboxed app).
  var workingDirectoryURL: URL? = nil
  private var securityScopedURLs: [URL] = []
  private var pendingUndoSnapshots: [(structure: Structure, snapshot: PythonStructureUndoSnapshot)] = []
  private var undoScopeMutated: Bool = false
  private var undoScopeDepth: Int = 0

  deinit
  {
    for url in securityScopedURLs
    {
      url.stopAccessingSecurityScopedResource()
    }
  }

  func trackSecurityScopedURL(_ url: URL)
  {
    if url.startAccessingSecurityScopedResource()
    {
      securityScopedURLs.append(url)
    }
  }

  static var isSandboxed: Bool
  {
    return ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
  }

  static var realDownloadsDirectoryURL: URL
  {
    if let url: URL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    {
      return url.resolvingSymlinksInPath()
    }
    return FileManager.default.temporaryDirectory
  }

  static var realHomeDirectoryPath: String
  {
    if isSandboxed
    {
      if let pw: UnsafeMutablePointer<passwd> = getpwuid(getuid()),
         let dir: UnsafeMutablePointer<CChar> = pw.pointee.pw_dir
      {
        return String(cString: dir)
      }
      return realDownloadsDirectoryURL.deletingLastPathComponent().path
    }
    return NSHomeDirectory()
  }

  var effectiveWorkingDirectoryURL: URL
  {
    if let custom: URL = workingDirectoryURL
    {
      return custom
    }
    return PythonBridgeContext.realDownloadsDirectoryURL
  }

  /// Resolve a user-supplied path cleanly inside and outside the macOS App Sandbox:
  /// - `~/...` expands to the real POSIX home directory (not the hidden sandbox container),
  ///   so `~/Downloads/...` and user-granted folders work as expected while ungranted paths fail clearly.
  /// - Relative paths resolve against `effectiveWorkingDirectoryURL` (defaults to `~/Downloads`,
  ///   or the folder selected via `iraspa.choose_folder()`).
  func resolveFileURL(_ rawPath: String) -> URL
  {
    let trimmed: String = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed == "~"
    {
      return URL(fileURLWithPath: PythonBridgeContext.realHomeDirectoryPath).standardizedFileURL
    }
    if trimmed.hasPrefix("~/")
    {
      let suffix: String = String(trimmed.dropFirst(2))
      let homeURL: URL = URL(fileURLWithPath: PythonBridgeContext.realHomeDirectoryPath)
      return homeURL.appendingPathComponent(suffix).standardizedFileURL
    }
    if trimmed.hasPrefix("/")
    {
      return URL(fileURLWithPath: trimmed).standardizedFileURL
    }
    return effectiveWorkingDirectoryURL.appendingPathComponent(trimmed).standardizedFileURL
  }

  var isAllFramesActive: Bool
  {
    return !allFramesStack.isEmpty
  }

  var currentAllFramesSubset: [Int]?
  {
    return allFramesStack.last ?? nil
  }

  init(windowController: iRASPAWindowController?)
  {
    self.windowController = windowController
  }

  var activeProjectNode: ProjectTreeNode?
  {
    if let proxy: ProjectTreeNode = windowController?.detailTabViewController?.renderViewController?.proxyProject
    {
      return proxy
    }
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      return document.documentData.projectData.selectedTreeNode
    }
    return nil
  }

  var activeProject: ProjectStructureNode?
  {
    return activeProjectNode?.representedObject.loadedProjectStructureNode ?? headlessProject
  }

  var renderTabController: RenderTabViewController?
  {
    return windowController?.detailTabViewController?.renderViewController
  }

  /// All movies in the active project in deterministic scene -> movie order (maps 1-to-1 to VMD molids).
  var activeMovies: [(scene: Scene, movie: Movie)]
  {
    guard let project: ProjectStructureNode = activeProject else { return [] }
    var result: [(scene: Scene, movie: Movie)] = []
    for scene in project.sceneList.scenes
    {
      for movie in scene.movies
      {
        result.append((scene: scene, movie: movie))
      }
    }
    return result
  }

  func currentStructure(for movie: Movie) -> Structure?
  {
    if let selected: Structure = movie.selectedFrame?.object as? Structure
    {
      return selected
    }
    if !movie.selectedFrames.isEmpty
    {
      for frame in movie.frames where movie.selectedFrames.contains(frame)
      {
        if let structure: Structure = frame.object as? Structure
        {
          return structure
        }
      }
    }
    return movie.frames.first?.object as? Structure
  }

  var activeStructures: [Structure]
  {
    return activeMovies.compactMap { currentStructure(for: $0.movie) }
  }

  var activeStructureIndex: Int
  {
    guard let project: ProjectStructureNode = activeProject else { return -1 }
    let movies: [(scene: Scene, movie: Movie)] = activeMovies
    guard !movies.isEmpty else { return -1 }
    if let selectedMovie: Movie = project.sceneList.selectedScene?.selectedMovie,
       let idx: Int = movies.firstIndex(where: { $0.movie === selectedMovie })
    {
      return idx
    }
    return 0
  }

  func movieEntry(at index: Int) -> (scene: Scene, movie: Movie)?
  {
    let movies: [(scene: Scene, movie: Movie)] = activeMovies
    guard index >= 0 && index < movies.count else { return nil }
    return movies[index]
  }

  func structure(at index: Int, frame: Int = -1) -> Structure?
  {
    guard let entry: (scene: Scene, movie: Movie) = movieEntry(at: index) else { return nil }
    let movie: Movie = entry.movie
    if frame < 0
    {
      return currentStructure(for: movie)
    }
    guard frame < movie.frames.count else { return nil }
    return movie.frames[frame].object as? Structure
  }

  /// Resolves target frame structures for a mutation:
  /// - `frame == -2` means explicitly all frames
  /// - `frame == -1` uses `isAllFramesActive` (and its optional subset) when inside `with iraspa.all_frames():`, else current frame
  /// - `frame >= 0` targets that specific 0-based frame
  func targetStructures(at index: Int, frame: Int = -1, forceAllFrames: Bool = false) -> [(structure: Structure, isCurrentFrame: Bool)]?
  {
    guard let entry: (scene: Scene, movie: Movie) = movieEntry(at: index) else { return nil }
    let movie: Movie = entry.movie
    let frameCount: Int = movie.frames.count
    guard frameCount > 0 else { return [] }
    let currentIdx: Int = movie.selectedFrame.flatMap { movie.frames.firstIndex(of: $0) } ?? 0

    let useAll: Bool = forceAllFrames || frame == -2 || (frame == -1 && isAllFramesActive)
    if useAll
    {
      let frameIndices: [Int]
      if frame == -1 && !forceAllFrames, let subset: [Int] = currentAllFramesSubset
      {
        frameIndices = subset.filter { $0 >= 0 && $0 < frameCount }
      }
      else
      {
        frameIndices = Array(0..<frameCount)
      }
      var result: [(structure: Structure, isCurrentFrame: Bool)] = []
      result.reserveCapacity(frameIndices.count)
      for fIdx in frameIndices
      {
        if let structure: Structure = movie.frames[fIdx].object as? Structure
        {
          result.append((structure: structure, isCurrentFrame: fIdx == currentIdx))
        }
      }
      return result
    }

    if frame < 0
    {
      guard let current: Structure = currentStructure(for: movie) else { return [] }
      return [(structure: current, isCurrentFrame: true)]
    }
    guard frame < frameCount else { return nil }
    guard let structure: Structure = movie.frames[frame].object as? Structure else { return [] }
    return [(structure: structure, isCurrentFrame: frame == currentIdx)]
  }

  func markDirty(_ flags: PythonDirtyFlags, structure: Structure? = nil, rebuildRibbon: Bool = false, isCurrentFrame: Bool = true)
  {
    dirtyFlags.formUnion(flags)
    if let structure: Structure = structure
    {
      if isCurrentFrame
      {
        if flags.contains(.atomGeometry)
        {
          dirtyAtomGeometryStructures[ObjectIdentifier(structure)] = structure
        }
        if rebuildRibbon
        {
          dirtyRibbonStructures[ObjectIdentifier(structure)] = structure
        }
      }
      else
      {
        if flags.contains(.atomGeometry) || rebuildRibbon
        {
          structure.proteinRibbon?.deferRibbonMeshBuild()
          structure.dnaRibbon?.deferRibbonMeshBuild()
          structure.polymerRibbon?.deferRibbonMeshBuild()
          dirtyNonCurrentAOStructures[ObjectIdentifier(structure)] = structure
        }
        else if flags.contains(.appearance)
        {
          dirtyNonCurrentAOStructures[ObjectIdentifier(structure)] = structure
        }
      }
    }
  }

  func flushIfNotBatched(pumpDisplay: Bool = false)
  {
    guard batchDepth == 0 else { return }
    flush(pumpDisplay: pumpDisplay)
  }

  func flush(pumpDisplay: Bool = false)
  {
    guard !dirtyFlags.isEmpty || !dirtyRibbonStructures.isEmpty else
    {
      if pumpDisplay
      {
        pumpMetalDisplay()
      }
      return
    }

    let flags: PythonDirtyFlags = dirtyFlags
    let geomStructures: [Structure] = Array(dirtyAtomGeometryStructures.values)
    let ribbonStructures: [Structure] = Array(dirtyRibbonStructures.values)
    let nonCurrentAOStructures: [Structure] = Array(dirtyNonCurrentAOStructures.values)
    let rebuiltRibbonIDs: Set<ObjectIdentifier> = Set(dirtyRibbonStructures.keys)
    dirtyFlags = []
    dirtyAtomGeometryStructures.removeAll(keepingCapacity: true)
    dirtyRibbonStructures.removeAll(keepingCapacity: true)
    dirtyNonCurrentAOStructures.removeAll(keepingCapacity: true)

    let renderTab: RenderTabViewController? = renderTabController
    let renderVC: RenderViewController? = renderTab?.currentRenderViewController
    let detailTab: StructureDetailTabViewController? = windowController?.detailTabViewController?.structureDetailTabViewController

    if flags.contains(.atomGeometry) || flags.contains(.appearance) || flags.contains(.visibility)
    {
      if undoScopeDepth > 0
      {
        undoScopeMutated = true
      }
    }

    if flags.contains(.atomGeometry) || flags.contains(.appearance)
    {
      activeProject?.isEdited = true
      if let document: iRASPADocument = windowController?.document as? iRASPADocument
      {
        document.updateChangeCount(.changeDone)
      }
    }

    if !nonCurrentAOStructures.isEmpty
    {
      renderTab?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: nonCurrentAOStructures)
    }

    for structure in ribbonStructures
    {
      if structure.ribbonAppearanceEditor?.drawRibbon == true
      {
        structure.rebuildRibbonMesh()
      }
    }

    if flags.contains(.atomGeometry)
    {
      for structure in geomStructures
      {
        structure.reComputeBoundingBox()
        if structure.ribbonAppearanceEditor?.drawRibbon == true && !rebuiltRibbonIDs.contains(ObjectIdentifier(structure))
        {
          structure.rebuildRibbonMesh()
        }
      }
      if !geomStructures.isEmpty
      {
        renderTab?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: geomStructures)
      }
      renderTab?.reloadData()
      renderTab?.reloadSequenceStrip()
      detailTab?.reloadData()
    }
    else if flags.contains(.appearance)
    {
      if !ribbonStructures.isEmpty
      {
        renderTab?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: ribbonStructures)
      }
      renderTab?.reloadData()
      if flags.contains(.visibility)
      {
        renderTab?.reloadVisibility()
      }
      renderTab?.reloadSequenceStrip()
      detailTab?.reloadData()
    }
    else
    {
      if flags.contains(.visibility)
      {
        renderTab?.reloadVisibility()
        renderTab?.reloadSequenceStrip()
        detailTab?.reloadData()
      }
      if flags.contains(.selection)
      {
        renderTab?.reloadRenderDataSelectedAtoms()
        renderTab?.reloadSequenceStrip()
        detailTab?.reloadData()
      }
      if flags.contains(.background)
      {
        renderTab?.reloadBackgroundImage()
        detailTab?.reloadData()
      }
      if flags.contains(.boundingBox)
      {
        renderTab?.reloadBoundingBoxData()
        detailTab?.reloadData()
      }
      if flags.contains(.camera)
      {
        renderVC?.redraw()
        detailTab?.reloadData()
      }
    }

    if pumpDisplay
    {
      pumpMetalDisplay()
    }
  }

  // MARK: - Console Undo Bridge

  func beginUndoScope()
  {
    undoScopeDepth += 1
    guard undoScopeDepth == 1 else { return }
    undoScopeMutated = false
    pendingUndoSnapshots.removeAll(keepingCapacity: true)
    guard let project: ProjectStructureNode = activeProject else { return }
    for scene in project.sceneList.scenes
    {
      for movie in scene.movies
      {
        if let structure: Structure = currentStructure(for: movie),
           structure.atomTreeController.flattenedLeafNodes().count <= 50_000
        {
          pendingUndoSnapshots.append((structure: structure, snapshot: PythonStructureUndoSnapshot.capture(from: structure)))
        }
      }
    }
  }

  func endUndoScope(actionName: String)
  {
    guard undoScopeDepth > 0 else { return }
    undoScopeDepth -= 1
    guard undoScopeDepth == 0 else { return }
    let snapshots = pendingUndoSnapshots
    let didMutate: Bool = undoScopeMutated || dirtyFlags.contains(.atomGeometry) || dirtyFlags.contains(.appearance) || dirtyFlags.contains(.visibility)
    pendingUndoSnapshots.removeAll(keepingCapacity: false)
    undoScopeMutated = false

    guard didMutate, !snapshots.isEmpty,
          let project: ProjectStructureNode = activeProject else { return }

    let changedPairs: [(structure: Structure, before: PythonStructureUndoSnapshot)] = snapshots.compactMap { entry in
      entry.snapshot.differs(from: entry.structure) ? (structure: entry.structure, before: entry.snapshot) : nil
    }
    guard !changedPairs.isEmpty else { return }

    let undoManager: UndoManager = project.undoManager
    registerPythonUndo(changedPairs, in: project, undoManager: undoManager, actionName: actionName)
    if let document: iRASPADocument = windowController?.document as? iRASPADocument
    {
      document.recordProjectChange(undoManager: undoManager)
    }
  }

  private func registerPythonUndo(_ entries: [(structure: Structure, before: PythonStructureUndoSnapshot)],
                                  in project: ProjectStructureNode,
                                  undoManager: UndoManager,
                                  actionName: String)
  {
    undoManager.registerUndo(withTarget: self) { target in
      let redoEntries: [(structure: Structure, before: PythonStructureUndoSnapshot)] = entries.map {
        (structure: $0.structure, before: PythonStructureUndoSnapshot.capture(from: $0.structure))
      }
      target.registerPythonUndo(redoEntries, in: project, undoManager: undoManager, actionName: actionName)
      if !undoManager.isUndoing
      {
        undoManager.setActionName(actionName)
      }

      var restoredStructures: [Structure] = []
      for entry in entries
      {
        entry.before.restore(to: entry.structure)
        restoredStructures.append(entry.structure)
      }

      project.isEdited = true
      if let renderTab: RenderTabViewController = target.renderTabController
      {
        renderTab.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: restoredStructures)
        renderTab.invalidateIsosurface(cachedIsosurfaces: restoredStructures)
        renderTab.reloadPolyhedraData()
        renderTab.reloadData()
        renderTab.reloadVisibility()
        renderTab.reloadRenderDataSelectedAtoms()
        renderTab.reloadSequenceStrip()
        renderTab.redraw()
      }
      target.windowController?.detailTabViewController?.structureDetailTabViewController?.reloadData()
      for structure in restoredStructures
      {
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: structure)
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.BondsShouldReloadNotification), object: structure)
      }
      if let document: iRASPADocument = target.windowController?.document as? iRASPADocument
      {
        document.recordProjectChange(undoManager: undoManager)
      }
    }
    if !undoManager.isUndoing
    {
      undoManager.setActionName(actionName)
    }
  }

  private func pumpMetalDisplay()
  {
    if let renderVC: RenderViewController = renderTabController?.currentRenderViewController
    {
      renderVC.redraw()
      renderVC.view.displayIfNeeded()
    }
    RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.001))
  }
}

final class PythonBridgeRegistry
{
  static let shared: PythonBridgeRegistry = PythonBridgeRegistry()

  private let lock: NSLock = NSLock()
  private var contexts: [UnsafeMutablePointer<PyThreadState>: PythonBridgeContext] = [:]
  private var fallbackContext: PythonBridgeContext? = nil

  func register(context: PythonBridgeContext, for threadState: UnsafeMutablePointer<PyThreadState>)
  {
    lock.lock()
    contexts[threadState] = context
    lock.unlock()
  }

  func unregister(threadState: UnsafeMutablePointer<PyThreadState>)
  {
    lock.lock()
    contexts.removeValue(forKey: threadState)
    lock.unlock()
  }

  func setFallbackContext(_ context: PythonBridgeContext?)
  {
    lock.lock()
    fallbackContext = context
    lock.unlock()
  }

  func currentContext() -> PythonBridgeContext?
  {
    lock.lock()
    defer { lock.unlock() }
    if let tstate: UnsafeMutablePointer<PyThreadState> = PyThreadState_Get(),
       let ctx: PythonBridgeContext = contexts[tstate]
    {
      return ctx
    }
    return fallbackContext
  }
}

// MARK: - CPython C-API Helpers

private typealias PyObjPtr = UnsafeMutablePointer<PyObject>

private func pyNone() -> PyObjPtr
{
  let none: PyObjPtr = withUnsafeMutablePointer(to: &_Py_NoneStruct) { $0 }
  __Py_IncRef(none)
  return none
}

private func pyBool(_ value: Bool) -> PyObjPtr?
{
  return PyBool_FromLong(value ? 1 : 0)
}

private func pyInt(_ value: Int) -> PyObjPtr?
{
  return __PyLong_FromLong(value)
}

private func pyDouble(_ value: Double) -> PyObjPtr?
{
  return PyFloat_FromDouble(value)
}

private func pyString(_ value: String) -> PyObjPtr?
{
  return value.withCString { PyUnicode_FromString($0) }
}

private func pyTuple3(_ x: Double, _ y: Double, _ z: Double) -> PyObjPtr?
{
  guard let tuple: PyObjPtr = __PyTuple_New(3),
        let px: PyObjPtr = pyDouble(x),
        let py: PyObjPtr = pyDouble(y),
        let pz: PyObjPtr = pyDouble(z) else
  {
    return nil
  }
  __PyTuple_SetItem(tuple, 0, px)
  __PyTuple_SetItem(tuple, 1, py)
  __PyTuple_SetItem(tuple, 2, pz)
  return tuple
}

private func pyTuple4(_ x: Double, _ y: Double, _ z: Double, _ w: Double) -> PyObjPtr?
{
  guard let tuple: PyObjPtr = __PyTuple_New(4),
        let px: PyObjPtr = pyDouble(x),
        let py: PyObjPtr = pyDouble(y),
        let pz: PyObjPtr = pyDouble(z),
        let pw: PyObjPtr = pyDouble(w) else
  {
    return nil
  }
  __PyTuple_SetItem(tuple, 0, px)
  __PyTuple_SetItem(tuple, 1, py)
  __PyTuple_SetItem(tuple, 2, pz)
  __PyTuple_SetItem(tuple, 3, pw)
  return tuple
}

private func pyDictSet(_ dict: PyObjPtr, _ key: String, _ value: PyObjPtr?)
{
  guard let value: PyObjPtr = value else { return }
  key.withCString { cKey in
    _ = PyDict_SetItemString(dict, cKey, value)
  }
  __Py_DecRef(value)
}

private func pySetError(_ exc: PyObjPtr?, _ message: String) -> PyObjPtr?
{
  message.withCString { cMsg in
    PyErr_SetString(exc, cMsg)
  }
  return nil
}

private func pyIsNone(_ obj: PyObjPtr?) -> Bool
{
  guard let obj: PyObjPtr = obj else { return true }
  return obj == withUnsafeMutablePointer(to: &_Py_NoneStruct) { $0 }
}

private func extractString(_ obj: PyObjPtr?) -> String?
{
  guard let obj: PyObjPtr = obj,
        let cStr: UnsafePointer<Int8> = __PyUnicode_AsUTF8(obj) else
  {
    return nil
  }
  return String(cString: cStr)
}

private func extractInt(_ obj: PyObjPtr?) -> Int?
{
  guard let obj: PyObjPtr = obj else { return nil }
  guard let longObj: PyObjPtr = PyNumber_Long(obj) else { return nil }
  let value: Int = __PyLong_AsLong(longObj)
  __Py_DecRef(longObj)
  if value == -1 && PyErr_Occurred() != nil
  {
    return nil
  }
  return value
}

private func extractDouble(_ obj: PyObjPtr?) -> Double?
{
  guard let obj: PyObjPtr = obj else { return nil }
  guard let floatObj: PyObjPtr = PyNumber_Float(obj) else { return nil }
  let value: Double = __PyFloat_AsDouble(floatObj)
  __Py_DecRef(floatObj)
  if value == -1.0 && PyErr_Occurred() != nil
  {
    return nil
  }
  return value
}

private func extractBool(_ obj: PyObjPtr?) -> Bool?
{
  guard let obj: PyObjPtr = obj else { return nil }
  let result: Int32 = PyObject_IsTrue(obj)
  if result < 0 { return nil }
  return result != 0
}

private func extractIntArray(_ obj: PyObjPtr?) -> [Int]?
{
  guard let obj: PyObjPtr = obj else { return nil }
  let count: Int = PySequence_Size(obj)
  if count < 0 { return nil }
  var result: [Int] = []
  result.reserveCapacity(count)
  for i in 0..<count
  {
    guard let item: PyObjPtr = PySequence_GetItem(obj, i) else { return nil }
    defer { __Py_DecRef(item) }
    guard let value: Int = extractInt(item) else { return nil }
    result.append(value)
  }
  return result
}

private func extractStringArray(_ obj: PyObjPtr?) -> [String]?
{
  guard let obj: PyObjPtr = obj else { return nil }
  let count: Int = PySequence_Size(obj)
  if count < 0 { return nil }
  var result: [String] = []
  result.reserveCapacity(count)
  for i in 0..<count
  {
    guard let item: PyObjPtr = PySequence_GetItem(obj, i) else { return nil }
    defer { __Py_DecRef(item) }
    guard let value: String = extractString(item) else { return nil }
    result.append(value)
  }
  return result
}

private func extractDoubleArray(_ obj: PyObjPtr?) -> [Double]?
{
  guard let obj: PyObjPtr = obj else { return nil }
  let count: Int = PySequence_Size(obj)
  if count < 0 { return nil }
  var result: [Double] = []
  result.reserveCapacity(count)
  for i in 0..<count
  {
    guard let item: PyObjPtr = PySequence_GetItem(obj, i) else { return nil }
    defer { __Py_DecRef(item) }
    guard let value: Double = extractDouble(item) else { return nil }
    result.append(value)
  }
  return result
}

private func extractVec3(_ obj: PyObjPtr?) -> SIMD3<Double>?
{
  guard let obj: PyObjPtr = obj else { return nil }
  let count: Int = PySequence_Size(obj)
  guard count == 3 else { return nil }
  var values: [Double] = [0.0, 0.0, 0.0]
  for i in 0..<3
  {
    guard let item: PyObjPtr = PySequence_GetItem(obj, i) else { return nil }
    defer { __Py_DecRef(item) }
    guard let v: Double = extractDouble(item) else { return nil }
    values[i] = v
  }
  return SIMD3<Double>(values[0], values[1], values[2])
}

private func extractColor(_ obj: PyObjPtr?) -> NSColor?
{
  guard let obj: PyObjPtr = obj, !pyIsNone(obj) else { return nil }
  if let name: String = extractString(obj)
  {
    PyErr_Clear()
    return parseNamedOrHexColor(name)
  }
  PyErr_Clear()
  let count: Int = PySequence_Size(obj)
  guard count == 3 || count == 4 else
  {
    PyErr_Clear()
    return nil
  }
  var comps: [Double] = []
  comps.reserveCapacity(count)
  for i in 0..<count
  {
    guard let item: PyObjPtr = PySequence_GetItem(obj, i) else { return nil }
    defer { __Py_DecRef(item) }
    guard let v: Double = extractDouble(item) else { return nil }
    comps.append(v)
  }
  let r: CGFloat = CGFloat(min(max(comps[0], 0.0), 1.0))
  let g: CGFloat = CGFloat(min(max(comps[1], 0.0), 1.0))
  let b: CGFloat = CGFloat(min(max(comps[2], 0.0), 1.0))
  let a: CGFloat = count == 4 ? CGFloat(min(max(comps[3], 0.0), 1.0)) : 1.0
  return NSColor(calibratedRed: r, green: g, blue: b, alpha: a)
}

private func parseNamedOrHexColor(_ raw: String) -> NSColor?
{
  let s: String = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  if s.hasPrefix("#")
  {
    let hex: String = String(s.dropFirst())
    guard hex.count == 6 || hex.count == 8, let value: UInt64 = UInt64(hex, radix: 16) else { return nil }
    if hex.count == 6
    {
      let r: CGFloat = CGFloat((value >> 16) & 0xFF) / 255.0
      let g: CGFloat = CGFloat((value >> 8) & 0xFF) / 255.0
      let b: CGFloat = CGFloat(value & 0xFF) / 255.0
      return NSColor(calibratedRed: r, green: g, blue: b, alpha: 1.0)
    }
    else
    {
      let r: CGFloat = CGFloat((value >> 24) & 0xFF) / 255.0
      let g: CGFloat = CGFloat((value >> 16) & 0xFF) / 255.0
      let b: CGFloat = CGFloat((value >> 8) & 0xFF) / 255.0
      let a: CGFloat = CGFloat(value & 0xFF) / 255.0
      return NSColor(calibratedRed: r, green: g, blue: b, alpha: a)
    }
  }
  switch s
  {
  case "red":      return NSColor(calibratedRed: 0.90, green: 0.18, blue: 0.18, alpha: 1.0)
  case "green":    return NSColor(calibratedRed: 0.18, green: 0.72, blue: 0.28, alpha: 1.0)
  case "blue":     return NSColor(calibratedRed: 0.18, green: 0.42, blue: 0.92, alpha: 1.0)
  case "yellow":   return NSColor(calibratedRed: 0.96, green: 0.84, blue: 0.18, alpha: 1.0)
  case "orange":   return NSColor(calibratedRed: 0.96, green: 0.52, blue: 0.12, alpha: 1.0)
  case "purple", "violet": return NSColor(calibratedRed: 0.58, green: 0.25, blue: 0.82, alpha: 1.0)
  case "magenta":  return NSColor(calibratedRed: 0.88, green: 0.20, blue: 0.68, alpha: 1.0)
  case "cyan":     return NSColor(calibratedRed: 0.15, green: 0.78, blue: 0.86, alpha: 1.0)
  case "pink":     return NSColor(calibratedRed: 0.96, green: 0.56, blue: 0.70, alpha: 1.0)
  case "white":    return NSColor(calibratedRed: 1.00, green: 1.00, blue: 1.00, alpha: 1.0)
  case "black":    return NSColor(calibratedRed: 0.00, green: 0.00, blue: 0.00, alpha: 1.0)
  case "gray", "grey": return NSColor(calibratedRed: 0.55, green: 0.55, blue: 0.55, alpha: 1.0)
  case "silver":   return NSColor(calibratedRed: 0.78, green: 0.78, blue: 0.80, alpha: 1.0)
  case "gold":     return NSColor(calibratedRed: 0.92, green: 0.74, blue: 0.20, alpha: 1.0)
  case "teal":     return NSColor(calibratedRed: 0.10, green: 0.58, blue: 0.58, alpha: 1.0)
  case "lime":     return NSColor(calibratedRed: 0.55, green: 0.86, blue: 0.18, alpha: 1.0)
  case "brown":    return NSColor(calibratedRed: 0.56, green: 0.34, blue: 0.18, alpha: 1.0)
  default:         return nil
  }
}

private func nsColorToTuple(_ color: NSColor) -> PyObjPtr?
{
  let rgb: NSColor = color.usingColorSpace(.sRGB) ?? color
  return pyTuple4(Double(rgb.redComponent), Double(rgb.greenComponent), Double(rgb.blueComponent), Double(rgb.alphaComponent))
}

private func elementSymbol(for atomicNumber: Int) -> String
{
  let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
  if atomicNumber >= 0 && atomicNumber < elements.count
  {
    return elements[atomicNumber].chemicalSymbol
  }
  return ""
}

private func elementMass(for atomicNumber: Int) -> Double
{
  let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
  if atomicNumber >= 0 && atomicNumber < elements.count
  {
    return elements[atomicNumber].mass
  }
  return 1.0
}

private func elementVDWRadius(for atomicNumber: Int) -> Double
{
  let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
  if atomicNumber > 0 && atomicNumber < elements.count
  {
    let r: Double = elements[atomicNumber].VDWRadius
    if r > 0.1 { return r }
  }
  return 1.70
}

private func bondAngleDegrees(_ p0: SIMD3<Double>, _ p1: SIMD3<Double>, _ p2: SIMD3<Double>) -> Double
{
  let v1: SIMD3<Double> = p0 - p1
  let v2: SIMD3<Double> = p2 - p1
  let denom: Double = simd_length(v1) * simd_length(v2)
  guard denom > 1e-12 else { return 0.0 }
  let cosTheta: Double = min(max(simd_dot(v1, v2) / denom, -1.0), 1.0)
  return acos(cosTheta) * 180.0 / Double.pi
}

/// IUPAC signed dihedral angle in degrees [-180, 180].
private func dihedralAngleDegrees(_ p0: SIMD3<Double>, _ p1: SIMD3<Double>, _ p2: SIMD3<Double>, _ p3: SIMD3<Double>) -> Double
{
  let b0: SIMD3<Double> = p0 - p1
  let b1: SIMD3<Double> = p2 - p1
  let b2: SIMD3<Double> = p3 - p2
  let b1Len: Double = simd_length(b1)
  guard b1Len > 1e-12 else { return 0.0 }
  let b1Hat: SIMD3<Double> = b1 / b1Len
  let v: SIMD3<Double> = b0 - simd_dot(b0, b1Hat) * b1Hat
  let w: SIMD3<Double> = b2 - simd_dot(b2, b1Hat) * b1Hat
  let x: Double = simd_dot(v, w)
  let y: Double = simd_dot(simd_cross(b1Hat, v), w)
  return atan2(y, x) * 180.0 / Double.pi
}

/// Computes per-atom backbone phi and psi angles (degrees) for protein residues.
private func computeBackboneDihedrals(atoms: [SKAsymmetricAtom], positions: [SIMD3<Double>]) -> (phi: [Double], psi: [Double])
{
  struct ResKey: Hashable
  {
    let chain: Character
    let seq: Int
  }
  struct BackbonePts
  {
    var n: SIMD3<Double>? = nil
    var ca: SIMD3<Double>? = nil
    var c: SIMD3<Double>? = nil
  }

  var chainOrder: [Character] = []
  var chainResidues: [Character: [Int]] = [:]
  var seenRes: Set<ResKey> = []
  var pointsByRes: [ResKey: BackbonePts] = [:]

  for (i, atom) in atoms.enumerated()
  {
    let name: String = atom.displayName.trimmingCharacters(in: .whitespaces).uppercased()
    guard name == "N" || name == "CA" || name == "C" else { continue }
    let key: ResKey = ResKey(chain: atom.chainIdentifier, seq: atom.residueSequenceNumber)
    if !seenRes.contains(key)
    {
      seenRes.insert(key)
      if chainResidues[atom.chainIdentifier] == nil
      {
        chainOrder.append(atom.chainIdentifier)
        chainResidues[atom.chainIdentifier] = []
      }
      chainResidues[atom.chainIdentifier]?.append(atom.residueSequenceNumber)
    }
    var pts: BackbonePts = pointsByRes[key] ?? BackbonePts()
    if name == "N" && pts.n == nil { pts.n = positions[i] }
    else if name == "CA" && pts.ca == nil { pts.ca = positions[i] }
    else if name == "C" && pts.c == nil { pts.c = positions[i] }
    pointsByRes[key] = pts
  }

  var phiByRes: [ResKey: Double] = [:]
  var psiByRes: [ResKey: Double] = [:]

  for chain in chainOrder
  {
    guard let seqs: [Int] = chainResidues[chain] else { continue }
    for idx in 0..<seqs.count
    {
      let curKey: ResKey = ResKey(chain: chain, seq: seqs[idx])
      guard let cur: BackbonePts = pointsByRes[curKey],
            let nPos: SIMD3<Double> = cur.n,
            let caPos: SIMD3<Double> = cur.ca,
            let cPos: SIMD3<Double> = cur.c else { continue }

      if idx > 0
      {
        let prevKey: ResKey = ResKey(chain: chain, seq: seqs[idx - 1])
        if let prevC: SIMD3<Double> = pointsByRes[prevKey]?.c,
           simd_distance(prevC, nPos) < 2.2
        {
          phiByRes[curKey] = dihedralAngleDegrees(prevC, nPos, caPos, cPos)
        }
      }
      if idx + 1 < seqs.count
      {
        let nextKey: ResKey = ResKey(chain: chain, seq: seqs[idx + 1])
        if let nextN: SIMD3<Double> = pointsByRes[nextKey]?.n,
           simd_distance(cPos, nextN) < 2.2
        {
          psiByRes[curKey] = dihedralAngleDegrees(nPos, caPos, cPos, nextN)
        }
      }
    }
  }

  var phi: [Double] = [Double](repeating: 0.0, count: atoms.count)
  var psi: [Double] = [Double](repeating: 0.0, count: atoms.count)
  for (i, atom) in atoms.enumerated()
  {
    let key: ResKey = ResKey(chain: atom.chainIdentifier, seq: atom.residueSequenceNumber)
    phi[i] = phiByRes[key] ?? 0.0
    psi[i] = psiByRes[key] ?? 0.0
  }
  return (phi: phi, psi: psi)
}

private func atomicNumber(forSymbol symbol: String) -> Int?
{
  let target: String = symbol.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  let elements: [SKElement] = PredefinedElements.sharedInstance.elementSet
  for (index, element) in elements.enumerated()
  {
    if element.chemicalSymbol.lowercased() == target
    {
      return index
    }
  }
  return nil
}

private func cartesianPosition(of atom: SKAsymmetricAtom, in structure: Structure) -> SIMD3<Double>
{
  if let periodic: PeriodicDomain = structure.periodicDomain, periodic.isFractional
  {
    return structure.cell.convertToCartesian(atom.position)
  }
  return atom.position
}

private func setCartesianPosition(_ cartesian: SIMD3<Double>, on atom: SKAsymmetricAtom, in structure: Structure)
{
  if let periodic: PeriodicDomain = structure.periodicDomain
  {
    if periodic.isFractional
    {
      atom.position = structure.cell.convertToFractional(cartesian)
    }
    else
    {
      atom.position = cartesian
    }
    structure.expandSymmetry(asymmetricAtom: atom)
  }
  else
  {
    atom.position = cartesian
    if atom.copies.isEmpty
    {
      structure.expandSymmetry(asymmetricAtom: atom)
    }
    else
    {
      for copy in atom.copies
      {
        copy.position = cartesian
      }
    }
  }
}

private func structureTypeName(_ structure: Structure) -> String
{
  if structure.dnaRibbon != nil { return structure.periodicDomain != nil ? "dna_crystal" : "dna" }
  if structure.proteinRibbon != nil { return structure.periodicDomain != nil ? "protein_crystal" : "protein" }
  if structure.polymerRibbon != nil { return structure.periodicDomain != nil ? "polymer_crystal" : "polymer" }
  if structure.periodicDomain != nil { return "crystal" }
  return "molecule"
}

private func representationStyleName(_ style: Structure.RepresentationStyle) -> String
{
  switch style
  {
  case .custom:   return "custom"
  case .default:  return "default"
  case .fancy:    return "fancy"
  case .licorice: return "licorice"
  case .objects:  return "objects"
  case .quteMol:  return "qutemol"
  }
}

private func parseRepresentationStyle(_ name: String) -> Structure.RepresentationStyle?
{
  switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  {
  case "default":  return .default
  case "fancy":    return .fancy
  case "licorice": return .licorice
  case "objects":  return .objects
  case "qutemol":  return .quteMol
  default:         return nil
  }
}

private func representationTypeName(_ type: Structure.RepresentationType) -> String
{
  switch type
  {
  case .sticks_and_balls: return "sticks_and_balls"
  case .vdw:              return "vdw"
  case .unity:            return "unity"
  case .forcefield:       return "forcefield"
  }
}

private func parseRepresentationType(_ name: String) -> Structure.RepresentationType?
{
  switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  {
  case "sticks_and_balls", "sticks", "cpk", "ball_and_stick": return .sticks_and_balls
  case "vdw", "spacefill":                                    return .vdw
  case "unity":                                               return .unity
  case "forcefield", "ff":                                    return .forcefield
  default:                                                    return nil
  }
}

private func groupStyleName(_ style: SKAtomGroupStyleOverride) -> String
{
  switch style
  {
  case .inherit:      return "inherit"
  case .ballAndStick: return "ball_and_stick"
  case .licorice:     return "licorice"
  case .spaceFilling: return "space_filling"
  case .wireframe:    return "wireframe"
  case .ballsOnly:    return "balls_only"
  case .forceField:   return "forcefield"
  }
}

private func parseGroupStyle(_ raw: String) -> SKAtomGroupStyleOverride?
{
  switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "-", with: "_").replacingOccurrences(of: " ", with: "_")
  {
  case "inherit", "default", "none", "reset":
    return .inherit
  case "ball_and_stick", "ballandstick", "sticks_and_balls", "bs", "b&s":
    return .ballAndStick
  case "licorice", "sticks", "unity":
    return .licorice
  case "space_filling", "spacefilling", "vdw", "cpk":
    return .spaceFilling
  case "wireframe", "wire", "lines":
    return .wireframe
  case "balls_only", "ballsonly", "balls", "spheres":
    return .ballsOnly
  case "forcefield", "force_field", "ff":
    return .forceField
  default:
    return nil
  }
}

private func groupKindName(_ kind: SKAtomTreeGroupKind) -> String
{
  switch kind
  {
  case .none:                      return "atom"
  case .custom:                    return "custom"
  case .chain:                     return "chain"
  case .secondaryStructureSegment: return "segment"
  case .residue:                   return "residue"
  case .hetatm:                    return "hetatm"
  case .other:                     return "other"
  case .dnaHelix:                  return "dna_helix"
  case .otherNucleotides:          return "other_nucleotides"
  case .buildingBlockKind:         return "building_block_kind"
  case .buildingBlock:             return "building_block"
  case .polymerChain:              return "polymer_chain"
  }
}

private func ancestorGroupNames(of node: SKAtomTreeNode) -> [String]
{
  var names: [String] = []
  var cursor: SKAtomTreeNode? = node.parentNode
  while let current: SKAtomTreeNode = cursor
  {
    if current.parentNode == nil { break }
    if current.isGroup
    {
      names.append(current.representedObject.displayName)
    }
    cursor = current.parentNode
  }
  return names.reversed()
}

private func allGroupNodes(in structure: Structure) -> [(node: SKAtomTreeNode, path: String, depth: Int)]
{
  var result: [(node: SKAtomTreeNode, path: String, depth: Int)] = []
  func visit(_ nodes: [SKAtomTreeNode], prefix: String, depth: Int)
  {
    for node in nodes where node.isGroup
    {
      let name: String = node.representedObject.displayName
      let path: String = prefix.isEmpty ? name : "\(prefix)/\(name)"
      result.append((node: node, path: path, depth: depth))
      if !node.childNodes.isEmpty
      {
        visit(node.childNodes, prefix: path, depth: depth + 1)
      }
    }
  }
  visit(structure.atomTreeController.rootNodes, prefix: "", depth: 0)
  return result
}

private func resolveGroupNode(in structure: Structure, key: PyObjPtr) -> SKAtomTreeNode?
{
  let groups = allGroupNodes(in: structure)
  if let idx: Int = extractInt(key)
  {
    let resolved: Int = idx < 0 ? (groups.count + idx) : idx
    guard resolved >= 0 && resolved < groups.count else { return nil }
    return groups[resolved].node
  }
  if let query: String = extractString(key)
  {
    if let exactPath = groups.first(where: { $0.path == query }) { return exactPath.node }
    if let exactName = groups.first(where: { $0.node.representedObject.displayName == query }) { return exactName.node }
    let lower: String = query.lowercased()
    if let ciPath = groups.first(where: { $0.path.lowercased() == lower }) { return ciPath.node }
    if let ciName = groups.first(where: { $0.node.representedObject.displayName.lowercased() == lower }) { return ciName.node }
  }
  return nil
}

private func worldBoundingBox(for atoms: [SKAsymmetricAtom], in structure: Structure) -> SKBoundingBox?
{
  guard !atoms.isEmpty else { return nil }
  let centerOfRotation: SIMD3<Double> = structure.cell.boundingBox.center
  let modelMatrix: double4x4 = double4x4(transformation: double4x4(simd_quatd: structure.orientation),
                                         aroundPoint: centerOfRotation,
                                         withTranslation: structure.origin)
  var minPt: SIMD3<Double> = SIMD3<Double>(repeating: Double.greatestFiniteMagnitude)
  var maxPt: SIMD3<Double> = SIMD3<Double>(repeating: -Double.greatestFiniteMagnitude)
  var foundAny: Bool = false
  
  func includePoint(_ localCartesian: SIMD3<Double>, radius: Double)
  {
    let world4: SIMD4<Double> = modelMatrix * SIMD4<Double>(localCartesian.x, localCartesian.y, localCartesian.z, 1.0)
    let p: SIMD3<Double> = SIMD3<Double>(world4.x, world4.y, world4.z)
    let pad: SIMD3<Double> = SIMD3<Double>(repeating: max(0.5, radius))
    minPt = min(minPt, p - pad)
    maxPt = max(maxPt, p + pad)
    foundAny = true
  }
  
  if let periodic: PeriodicDomain = structure.periodicDomain
  {
    let minR: SIMD3<Int32> = structure.cell.minimumReplica
    let maxR: SIMD3<Int32> = structure.cell.maximumReplica
    for atom in atoms
    {
      let radius: Double = atom.drawRadius * max(structure.atomScaleFactor, 0.5)
      let copies: [SKAtomCopy] = atom.copies.filter { $0.type == .copy }
      for copy in copies
      {
        let basePos: SIMD3<Double> = periodic.isFractional
          ? SIMD3<Double>.flip(v: copy.position, flip: structure.cell.contentFlip, boundary: SIMD3<Double>(1.0, 1.0, 1.0))
          : copy.position
        for k1 in Int(minR.x)...Int(maxR.x)
        {
          for k2 in Int(minR.y)...Int(maxR.y)
          {
            for k3 in Int(minR.z)...Int(maxR.z)
            {
              let replica: SIMD3<Double> = SIMD3<Double>(Double(k1), Double(k2), Double(k3))
              let cart: SIMD3<Double> = periodic.isFractional
                ? structure.cell.convertToCartesian(basePos + replica + structure.cell.contentShift)
                : basePos + structure.cell.unitCell * replica + structure.cell.contentShift
              includePoint(cart, radius: radius)
            }
          }
        }
      }
    }
  }
  else
  {
    for atom in atoms
    {
      let radius: Double = atom.drawRadius * max(structure.atomScaleFactor, 0.5)
      let copies: [SKAtomCopy] = atom.copies.filter { $0.type == .copy }
      if copies.isEmpty
      {
        includePoint(atom.position + structure.cell.contentShift, radius: radius)
      }
      else
      {
        for copy in copies
        {
          includePoint(copy.position + structure.cell.contentShift, radius: radius)
        }
      }
    }
  }
  return foundAny ? SKBoundingBox(minimum: minPt, maximum: maxPt) : nil
}

// MARK: - Kabsch / Horn Optimal Rigid-Body Superposition (4x4 Row-Major)

/// Computes optimal proper rotation + translation (4x4 row-major, 16 doubles) mapping `mobile` onto `reference`.
private func computeKabschMatrix(mobile: [SIMD3<Double>], reference: [SIMD3<Double>], weights: [Double]) -> [Double]
{
  let count: Int = mobile.count
  guard count > 0, reference.count == count, weights.count == count else
  {
    return [1, 0, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1]
  }

  var sumW: Double = 0.0
  var meanP: SIMD3<Double> = SIMD3<Double>(0, 0, 0)
  var meanQ: SIMD3<Double> = SIMD3<Double>(0, 0, 0)
  for i in 0..<count
  {
    let w: Double = max(weights[i], 1e-12)
    sumW += w
    meanP += mobile[i] * w
    meanQ += reference[i] * w
  }
  meanP /= sumW
  meanQ /= sumW

  // Cross-covariance S = sum_i w_i * p'_i * (q'_i)^T
  var sxx: Double = 0.0, sxy: Double = 0.0, sxz: Double = 0.0
  var syx: Double = 0.0, syy: Double = 0.0, syz: Double = 0.0
  var szx: Double = 0.0, szy: Double = 0.0, szz: Double = 0.0
  for i in 0..<count
  {
    let w: Double = max(weights[i], 1e-12)
    let p: SIMD3<Double> = mobile[i] - meanP
    let q: SIMD3<Double> = reference[i] - meanQ
    sxx += w * p.x * q.x; sxy += w * p.x * q.y; sxz += w * p.x * q.z
    syx += w * p.y * q.x; syy += w * p.y * q.y; syz += w * p.y * q.z
    szx += w * p.z * q.x; szy += w * p.z * q.y; szz += w * p.z * q.z
  }

  // Symmetric 4x4 Horn / Davenport matrix N
  var a: [[Double]] = [
    [ sxx + syy + szz,  syz - szy,        szx - sxz,        sxy - syx       ],
    [ syz - szy,        sxx - syy - szz,  sxy + syx,        szx + sxz       ],
    [ szx - sxz,        sxy + syx,       -sxx + syy - szz,  syz + szy       ],
    [ sxy - syx,        szx + sxz,        syz + szy,       -sxx - syy + szz ]
  ]
  var v: [[Double]] = [
    [1, 0, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 1, 0],
    [0, 0, 0, 1]
  ]

  // Jacobi diagonalization of 4x4 symmetric matrix
  for _ in 0..<40
  {
    var pIdx: Int = 0
    var qIdx: Int = 1
    var maxOff: Double = abs(a[0][1])
    for r in 0..<4
    {
      for c in (r + 1)..<4
      {
        let val: Double = abs(a[r][c])
        if val > maxOff
        {
          maxOff = val
          pIdx = r
          qIdx = c
        }
      }
    }
    if maxOff < 1e-14 { break }
    let app: Double = a[pIdx][pIdx]
    let aqq: Double = a[qIdx][qIdx]
    let apq: Double = a[pIdx][qIdx]
    let tau: Double = (aqq - app) / (2.0 * apq)
    let t: Double = (tau >= 0.0) ? (1.0 / (tau + sqrt(1.0 + tau * tau))) : (-1.0 / (-tau + sqrt(1.0 + tau * tau)))
    let c: Double = 1.0 / sqrt(1.0 + t * t)
    let s: Double = t * c

    a[pIdx][pIdx] = app - t * apq
    a[qIdx][qIdx] = aqq + t * apq
    a[pIdx][qIdx] = 0.0
    a[qIdx][pIdx] = 0.0

    for k in 0..<4 where k != pIdx && k != qIdx
    {
      let akp: Double = a[k][pIdx]
      let akq: Double = a[k][qIdx]
      a[k][pIdx] = c * akp - s * akq
      a[pIdx][k] = a[k][pIdx]
      a[k][qIdx] = s * akp + c * akq
      a[qIdx][k] = a[k][qIdx]
    }
    for k in 0..<4
    {
      let vkp: Double = v[k][pIdx]
      let vkq: Double = v[k][qIdx]
      v[k][pIdx] = c * vkp - s * vkq
      v[k][qIdx] = s * vkp + c * vkq
    }
  }

  // Pick eigenvector of largest eigenvalue
  var bestCol: Int = 0
  var bestEig: Double = a[0][0]
  for col in 1..<4
  {
    if a[col][col] > bestEig
    {
      bestEig = a[col][col]
      bestCol = col
    }
  }

  let qw: Double = v[0][bestCol]
  let qx: Double = v[1][bestCol]
  let qy: Double = v[2][bestCol]
  let qz: Double = v[3][bestCol]
  let quat: simd_quatd = simd_quatd(ix: qx, iy: qy, iz: qz, r: qw).normalized
  let rotMat: double3x3 = double3x3(quat)
  let translation: SIMD3<Double> = meanQ - rotMat * meanP

  // Row-major 4x4 affine matrix
  return [
    rotMat[0][0], rotMat[1][0], rotMat[2][0], translation.x,
    rotMat[0][1], rotMat[1][1], rotMat[2][1], translation.y,
    rotMat[0][2], rotMat[1][2], rotMat[2][2], translation.z,
    0.0,          0.0,          0.0,          1.0
  ]
}

// MARK: - VMD-Style Atom Selection Engine

private struct AtomSelectionEvaluator
{
  enum EvalError: Error
  {
    case syntax(String)
  }

  private enum Token: Equatable
  {
    case word(String)
    case number(Double, String)
    case lparen
    case rparen
    case op(String)     // <, <=, >, >=, ==, !=, =~
    case arith(String)  // +, -, *, /
  }

  private let structure: Structure
  private let leafNodes: [SKAtomTreeNode]
  private let atoms: [SKAsymmetricAtom]
  private let positions: [SIMD3<Double>]
  private let selectedLeafSet: Set<ObjectIdentifier>
  private lazy var residueSecondaryStructure: [ResidueKey: ProteinRibbonSecondaryStructure] = computeSecondaryStructureMap()
  private lazy var uniqueResidueIDs: [Int] = computeUniqueResidueIDs()
  private lazy var bondTopology: (adjacency: [[Int]], fragmentIDs: [Int]) = computeBondTopology()
  private lazy var backboneDihedrals: (phi: [Double], psi: [Double]) = computeBackboneDihedrals(atoms: atoms, positions: positions)

  private struct ResidueKey: Hashable
  {
    let chain: Character
    let seq: Int
  }

  init(structure: Structure)
  {
    self.structure = structure
    let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    self.leafNodes = leaves
    self.atoms = leaves.map { $0.representedObject }
    self.positions = self.atoms.map { cartesianPosition(of: $0, in: structure) }
    var selectedIds: Set<ObjectIdentifier> = []
    for node in structure.atomTreeController.selectedTreeNodes
    {
      for leaf in node.flattenedLeafNodes()
      {
        selectedIds.insert(ObjectIdentifier(leaf))
      }
    }
    self.selectedLeafSet = selectedIds
  }

  private func computeSecondaryStructureMap() -> [ResidueKey: ProteinRibbonSecondaryStructure]
  {
    guard let proteinRibbon: ProteinRibbonComponent = structure.proteinRibbon else { return [:] }
    let backbone: ProteinBackbone = proteinRibbon.backbone
    var map: [ResidueKey: ProteinRibbonSecondaryStructure] = [:]
    for chain in backbone.chains
    {
      let caResidues: [ProteinBackboneResidue] = chain.residues.filter { $0.alphaCarbon != nil }
      let assigned: [ProteinRibbonSecondaryStructure] = ProteinRibbonSecondaryStructureAssigner.assign(
        for: chain,
        contentShift: structure.cell.contentShift,
        method: proteinRibbon.ribbonSecondaryStructureMethod
      )
      for (idx, ss) in assigned.enumerated() where idx < caResidues.count
      {
        let res: ProteinBackboneResidue = caResidues[idx]
        map[ResidueKey(chain: chain.chainIdentifier, seq: res.residueSequenceNumber)] = ss
      }
    }
    return map
  }

  private func computeUniqueResidueIDs() -> [Int]
  {
    var keyToID: [ResidueKey: Int] = [:]
    var nextID: Int = 0
    var result: [Int] = []
    result.reserveCapacity(atoms.count)
    for atom in atoms
    {
      let key: ResidueKey = ResidueKey(chain: atom.chainIdentifier, seq: atom.residueSequenceNumber)
      if let existing: Int = keyToID[key]
      {
        result.append(existing)
      }
      else
      {
        keyToID[key] = nextID
        result.append(nextID)
        nextID += 1
      }
    }
    return result
  }

  private func computeBondTopology() -> (adjacency: [[Int]], fragmentIDs: [Int])
  {
    let n: Int = atoms.count
    var atomIndexByID: [ObjectIdentifier: Int] = [:]
    atomIndexByID.reserveCapacity(n)
    for (i, atom) in atoms.enumerated()
    {
      atomIndexByID[ObjectIdentifier(atom)] = i
    }
    var adjacency: [[Int]] = Array(repeating: [], count: n)
    for bond in structure.bondSetController.arrangedObjects
    {
      if let i1: Int = atomIndexByID[ObjectIdentifier(bond.atom1)],
         let i2: Int = atomIndexByID[ObjectIdentifier(bond.atom2)],
         i1 != i2
      {
        adjacency[i1].append(i2)
        adjacency[i2].append(i1)
      }
    }
    // Connected components (VMD fragment IDs)
    var fragIDs: [Int] = Array(repeating: -1, count: n)
    var nextFrag: Int = 0
    var queue: [Int] = []
    for start in 0..<n where fragIDs[start] == -1
    {
      fragIDs[start] = nextFrag
      queue.removeAll(keepingCapacity: true)
      queue.append(start)
      var head: Int = 0
      while head < queue.count
      {
        let u: Int = queue[head]
        head += 1
        for v in adjacency[u] where fragIDs[v] == -1
        {
          fragIDs[v] = nextFrag
          queue.append(v)
        }
      }
      nextFrag += 1
    }
    return (adjacency: adjacency, fragmentIDs: fragIDs)
  }

  mutating func evaluate(_ query: String) throws -> [Int]
  {
    let tokens: [Token] = try tokenize(query)
    if tokens.isEmpty
    {
      return Array(0..<atoms.count)
    }
    var pos: Int = 0
    let mask: [Bool] = try parseOr(tokens: tokens, pos: &pos)
    if pos < tokens.count
    {
      throw EvalError.syntax("Unexpected token '\(tokenDescription(tokens[pos]))' in selection '\(query)'")
    }
    var indices: [Int] = []
    indices.reserveCapacity(atoms.count)
    for (i, hit) in mask.enumerated() where hit
    {
      indices.append(i)
    }
    return indices
  }

  private func tokenDescription(_ token: Token) -> String
  {
    switch token
    {
    case .word(let s): return s
    case .number(_, let raw): return raw
    case .lparen: return "("
    case .rparen: return ")"
    case .op(let s): return s
    case .arith(let s): return s
    }
  }

  private func tokenize(_ query: String) throws -> [Token]
  {
    var tokens: [Token] = []
    let chars: [Character] = Array(query)
    var i: Int = 0
    var inStringValues: Bool = false
    while i < chars.count
    {
      let c: Character = chars[i]
      if c.isWhitespace || c == ","
      {
        i += 1
        continue
      }
      if c == "(" { tokens.append(.lparen); inStringValues = false; i += 1; continue }
      if c == ")" { tokens.append(.rparen); inStringValues = false; i += 1; continue }

      if c == "<" || c == ">" || c == "=" || c == "!"
      {
        inStringValues = false
        if i + 1 < chars.count && (chars[i + 1] == "=" || (c == "=" && chars[i + 1] == "~"))
        {
          tokens.append(.op(String([c, chars[i + 1]])))
          i += 2
        }
        else if c == "="
        {
          tokens.append(.op("=="))
          i += 1
        }
        else if c == "!"
        {
          tokens.append(.word("not"))
          i += 1
        }
        else
        {
          tokens.append(.op(String(c)))
          i += 1
        }
        continue
      }

      if c == "+" || c == "/"
      {
        inStringValues = false
        tokens.append(.arith(String(c)))
        i += 1
        continue
      }

      if c == "*" && !inStringValues
      {
        tokens.append(.arith("*"))
        i += 1
        continue
      }

      // Distinguish unary/negative number (e.g. "-5.2" after keyword/op/lparen) vs subtraction
      if c == "-"
      {
        inStringValues = false
        let prevAllowsNegNum: Bool
        if let prev: Token = tokens.last
        {
          switch prev
          {
          case .lparen, .op, .arith:
            prevAllowsNegNum = true
          case .word(let w):
            let lw: String = w.lowercased()
            prevAllowsNegNum = isNumericKeyword(lw) || lw == "to" || lw == "and" || lw == "or" || lw == "not"
          case .number, .rparen:
            prevAllowsNegNum = false
          }
        }
        else
        {
          prevAllowsNegNum = true
        }
        if prevAllowsNegNum && i + 1 < chars.count && (chars[i + 1].isNumber || chars[i + 1] == ".")
        {
          var buf: String = "-"
          i += 1
          while i < chars.count && (chars[i].isNumber || chars[i] == "." || chars[i] == "e" || chars[i] == "E")
          {
            buf.append(chars[i])
            i += 1
          }
          if let num: Double = Double(buf)
          {
            tokens.append(.number(num, buf))
            continue
          }
        }
        tokens.append(.arith("-"))
        i += 1
        continue
      }

      if c == "\"" || c == "'"
      {
        let quote: Character = c
        i += 1
        var buf: String = ""
        while i < chars.count && chars[i] != quote
        {
          buf.append(chars[i])
          i += 1
        }
        if i >= chars.count
        {
          throw EvalError.syntax("Unterminated string literal in selection")
        }
        i += 1
        tokens.append(.word(buf))
        continue
      }

      var buf: String = ""
      while i < chars.count
      {
        let ch: Character = chars[i]
        if ch.isWhitespace || ch == "(" || ch == ")" || ch == "," || ch == "<" || ch == ">" || ch == "=" || ch == "!" || ch == "+" || ch == "/"
        {
          break
        }
        if ch == "*" && !inStringValues
        {
          break
        }
        if ch == "-" && !buf.isEmpty
        {
          break
        }
        buf.append(ch)
        i += 1
      }
      if let num: Double = Double(buf)
      {
        tokens.append(.number(num, buf))
      }
      else
      {
        let lw: String = buf.lowercased()
        if isStringKeyword(lw)
        {
          inStringValues = true
        }
        else if lw == "and" || lw == "or" || lw == "not" || lw == "within" || lw == "exwithin" || lw == "pbwithin" || lw == "withinbonds" || lw == "bonded" || lw == "same"
        {
          inStringValues = false
        }
        tokens.append(.word(buf))
      }
    }
    return tokens
  }

  private mutating func parseOr(tokens: [Token], pos: inout Int) throws -> [Bool]
  {
    var lhs: [Bool] = try parseAnd(tokens: tokens, pos: &pos)
    while pos < tokens.count, case .word(let w) = tokens[pos], w.lowercased() == "or"
    {
      pos += 1
      let rhs: [Bool] = try parseAnd(tokens: tokens, pos: &pos)
      for i in 0..<lhs.count { lhs[i] = lhs[i] || rhs[i] }
    }
    return lhs
  }

  private mutating func parseAnd(tokens: [Token], pos: inout Int) throws -> [Bool]
  {
    var lhs: [Bool] = try parseUnary(tokens: tokens, pos: &pos)
    while pos < tokens.count, case .word(let w) = tokens[pos], w.lowercased() == "and"
    {
      pos += 1
      let rhs: [Bool] = try parseUnary(tokens: tokens, pos: &pos)
      for i in 0..<lhs.count { lhs[i] = lhs[i] && rhs[i] }
    }
    return lhs
  }

  private mutating func parseUnary(tokens: [Token], pos: inout Int) throws -> [Bool]
  {
    guard pos < tokens.count else
    {
      throw EvalError.syntax("Unexpected end of selection")
    }
    if case .word(let w) = tokens[pos]
    {
      let lower: String = w.lowercased()
      if lower == "not"
      {
        pos += 1
        var inner: [Bool] = try parseUnary(tokens: tokens, pos: &pos)
        for i in 0..<inner.count { inner[i] = !inner[i] }
        return inner
      }
      if lower == "within" || lower == "exwithin" || lower == "pbwithin"
      {
        pos += 1
        guard pos < tokens.count, case .number(let dist, _) = tokens[pos] else
        {
          throw EvalError.syntax("Expected distance number after '\(lower)'")
        }
        pos += 1
        guard pos < tokens.count, case .word(let ofWord) = tokens[pos], ofWord.lowercased() == "of" else
        {
          throw EvalError.syntax("Expected 'of' after '\(lower) \(dist)'")
        }
        pos += 1
        let targetMask: [Bool] = try parseUnary(tokens: tokens, pos: &pos)
        if lower == "pbwithin"
        {
          return evaluatePBWithin(distance: dist, targetMask: targetMask)
        }
        var result: [Bool] = evaluateWithin(distance: dist, targetMask: targetMask)
        if lower == "exwithin"
        {
          for i in 0..<result.count
          {
            if targetMask[i] { result[i] = false }
          }
        }
        return result
      }
      if lower == "withinbonds"
      {
        pos += 1
        guard pos < tokens.count, case .number(let depthNum, _) = tokens[pos] else
        {
          throw EvalError.syntax("Expected integer bond count after 'withinbonds'")
        }
        let maxBonds: Int = max(0, Int(depthNum))
        pos += 1
        guard pos < tokens.count, case .word(let ofWord) = tokens[pos], ofWord.lowercased() == "of" else
        {
          throw EvalError.syntax("Expected 'of' after 'withinbonds \(maxBonds)'")
        }
        pos += 1
        let targetMask: [Bool] = try parseUnary(tokens: tokens, pos: &pos)
        return evaluateWithinBonds(maxBonds: maxBonds, targetMask: targetMask)
      }
      if lower == "bonded"
      {
        pos += 1
        if pos < tokens.count, case .word(let toWord) = tokens[pos], toWord.lowercased() == "to"
        {
          pos += 1
        }
        let targetMask: [Bool] = try parseUnary(tokens: tokens, pos: &pos)
        return evaluateBondedTo(targetMask: targetMask)
      }
      if lower == "same"
      {
        pos += 1
        guard pos < tokens.count, case .word(let propWord) = tokens[pos] else
        {
          throw EvalError.syntax("Expected property name (residue/chain/resname/fragment) after 'same'")
        }
        let prop: String = propWord.lowercased()
        pos += 1
        guard pos < tokens.count, case .word(let asWord) = tokens[pos], asWord.lowercased() == "as" else
        {
          throw EvalError.syntax("Expected 'as' after 'same \(prop)'")
        }
        pos += 1
        let targetMask: [Bool] = try parseUnary(tokens: tokens, pos: &pos)
        return try evaluateSame(property: prop, targetMask: targetMask)
      }
    }
    return try parsePrimary(tokens: tokens, pos: &pos)
  }

  /// Checks whether the upcoming tokens form an arithmetic comparison like `x*x + y*y < 25` or `sqr(x) + sqr(y) <= 10`.
  private func looksLikeArithmeticComparison(tokens: [Token], pos: Int) -> Bool
  {
    var depth: Int = 0
    var i: Int = pos
    while i < tokens.count
    {
      switch tokens[i]
      {
      case .lparen:
        depth += 1
      case .rparen:
        if depth == 0 { return false }
        depth -= 1
      case .op(let opStr):
        if depth == 0 && opStr != "=~" { return true }
      case .word(let w):
        let lw: String = w.lowercased()
        if depth == 0 && (lw == "and" || lw == "or") { return false }
        if !isNumericKeyword(lw) && !isMathFunction(lw) { return false }
      case .number, .arith:
        break
      }
      i += 1
    }
    return false
  }

  private mutating func parsePrimary(tokens: [Token], pos: inout Int) throws -> [Bool]
  {
    guard pos < tokens.count else
    {
      throw EvalError.syntax("Unexpected end of selection")
    }

    // Handle parenthesized boolean expression OR parenthesized arithmetic comparison
    if tokens[pos] == .lparen
    {
      if looksLikeArithmeticComparison(tokens: tokens, pos: pos)
      {
        return try parseArithmeticComparison(tokens: tokens, pos: &pos)
      }
      pos += 1
      let inner: [Bool] = try parseOr(tokens: tokens, pos: &pos)
      guard pos < tokens.count && tokens[pos] == .rparen else
      {
        throw EvalError.syntax("Missing closing ')' in selection")
      }
      pos += 1
      return inner
    }

    // Check arithmetic comparison first (e.g. `x*x + y*y < 25`, `sqr(x) <= 10`, `5 < x`)
    if looksLikeArithmeticComparison(tokens: tokens, pos: pos)
    {
      return try parseArithmeticComparison(tokens: tokens, pos: &pos)
    }

    guard case .word(let rawKeyword) = tokens[pos] else
    {
      throw EvalError.syntax("Expected selection keyword, got '\(tokenDescription(tokens[pos]))'")
    }
    pos += 1
    let kw: String = rawKeyword.lowercased()

    // Zero-argument VMD keywords
    if let mask: [Bool] = evaluateZeroArgKeyword(kw)
    {
      return mask
    }

    // Tree group predicate: `group 'Chain A'`, `group H2O*`, `group =~ '.*Linker.*'`
    if kw == "group"
    {
      if pos < tokens.count, case .op("=~") = tokens[pos]
      {
        pos += 1
        guard pos < tokens.count, case .word(let pattern) = tokens[pos] else
        {
          throw EvalError.syntax("Expected regex pattern after 'group =~'")
        }
        pos += 1
        guard let regex: NSRegularExpression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else
        {
          throw EvalError.syntax("Invalid regular expression '\(pattern)'")
        }
        return atoms.indices.map { i in
          let names: [String] = ancestorGroupNames(of: leafNodes[i])
          let fullPath: String = names.joined(separator: "/")
          for candidate in names + (fullPath.isEmpty ? [] : [fullPath])
          {
            let range: NSRange = NSRange(location: 0, length: (candidate as NSString).length)
            if regex.firstMatch(in: candidate, options: [], range: range) != nil { return true }
          }
          return false
        }
      }
      let values: [String] = try parseStringValues(tokens: tokens, pos: &pos, keyword: kw)
      return atoms.indices.map { i in
        let names: [String] = ancestorGroupNames(of: leafNodes[i])
        let fullPath: String = names.joined(separator: "/")
        for pattern in values
        {
          if !fullPath.isEmpty && wildcardMatch(fullPath, pattern: pattern) { return true }
          for name in names
          {
            if wildcardMatch(name, pattern: pattern) { return true }
          }
        }
        return false
      }
    }

    // Per-group/atom style override predicate: `style licorice`, `style vdw`, `style inherit`
    if kw == "style"
    {
      let values: [String] = try parseStringValues(tokens: tokens, pos: &pos, keyword: kw)
      let parsedTargets: [SKAtomGroupStyleOverride] = values.compactMap { parseGroupStyle($0) }
      return atoms.indices.map { i in
        let effective: SKAtomGroupStyleOverride = leafNodes[i].effectiveStyleOverride.style
        if parsedTargets.contains(effective) { return true }
        let name: String = groupStyleName(effective)
        for pattern in values
        {
          if wildcardMatch(name, pattern: pattern) { return true }
        }
        return false
      }
    }

    // Regex match on string properties: `name =~ "C.*"`, `resname =~ "AL.*"`
    if isStringKeyword(kw) && pos < tokens.count, case .op("=~") = tokens[pos]
    {
      pos += 1
      guard pos < tokens.count, case .word(let pattern) = tokens[pos] else
      {
        throw EvalError.syntax("Expected regex pattern after '\(kw) =~'")
      }
      pos += 1
      guard let regex: NSRegularExpression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else
      {
        throw EvalError.syntax("Invalid regular expression '\(pattern)'")
      }
      return atoms.indices.map { i in
        let s: String = stringProperty(kw, atomIndex: i)
        let range: NSRange = NSRange(location: 0, length: (s as NSString).length)
        return regex.firstMatch(in: s, options: [], range: range) != nil
      }
    }

    // Numeric list/range predicates: index 0 to 10, resid 5 10 to 20, residue 0 to 5, fragment 0
    if isNumericKeyword(kw)
    {
      let ranges: [(Double, Double)] = try parseNumericRanges(tokens: tokens, pos: &pos, keyword: kw)
      return atoms.indices.map { i in
        let v: Double = numericProperty(kw, atomIndex: i)
        for (lo, hi) in ranges
        {
          if v >= lo - 1e-9 && v <= hi + 1e-9 { return true }
        }
        return false
      }
    }

    // String value list predicates: name CA CB, resname ALA GLY, chain A B, element C N O
    if isStringKeyword(kw)
    {
      let values: [String] = try parseStringValues(tokens: tokens, pos: &pos, keyword: kw)
      return atoms.indices.map { i in
        let candidate: String = stringProperty(kw, atomIndex: i)
        for pattern in values
        {
          if wildcardMatch(candidate, pattern: pattern) { return true }
        }
        return false
      }
    }

    throw EvalError.syntax("Unknown selection keyword '\(rawKeyword)'")
  }

  private mutating func evaluateZeroArgKeyword(_ kw: String) -> [Bool]?
  {
    switch kw
    {
    case "all":       return [Bool](repeating: true, count: atoms.count)
    case "none":      return [Bool](repeating: false, count: atoms.count)
    case "selected":  return leafNodes.map { selectedLeafSet.contains(ObjectIdentifier($0)) }
    case "visible":   return atoms.map { $0.isVisible && $0.isVisibleEnabled }
    case "hidden":    return atoms.map { !($0.isVisible && $0.isVisibleEnabled) }
    case "backbone":  return atoms.map { isBackboneAtom($0) }
    case "sidechain": return atoms.map { isProteinResidue($0.residueName) && !isBackboneAtom($0) }
    case "protein":   return atoms.map { isProteinResidue($0.residueName) }
    case "nucleic", "dna", "rna": return atoms.map { isNucleicResidue($0.residueName) }
    case "purine":    return atoms.map { isPurineResidue($0.residueName) }
    case "pyrimidine": return atoms.map { isPyrimidineResidue($0.residueName) }
    case "base":      return atoms.map { isNucleicResidue($0.residueName) && !isBackboneAtom($0) }
    case "sugar":     return atoms.map { isNucleicResidue($0.residueName) && isSugarAtom($0) }
    case "polymer":   return [Bool](repeating: structure.polymerRibbon != nil, count: atoms.count)
    case "ligand", "hetatm": return atoms.map { $0.ligandAtom }
    case "solvent":   return atoms.map { $0.solvent || isWaterResidue($0.residueName) }
    case "water", "waters": return atoms.map { isWaterResidue($0.residueName) }
    case "ions", "ion": return atoms.map { isIonAtom($0) }
    case "lipid", "lipids": return atoms.map { isLipidResidue($0.residueName) }
    case "hydrogen", "hydrogens": return atoms.map { $0.elementIdentifier == 1 }
    case "heavy", "noh": return atoms.map { $0.elementIdentifier != 1 }
    case "acidic":    return atoms.map { isResidueIn($0.residueName, Self.acidicResidues) }
    case "basic":     return atoms.map { isResidueIn($0.residueName, Self.basicResidues) }
    case "charged":   return atoms.map { isResidueIn($0.residueName, Self.acidicResidues) || isResidueIn($0.residueName, Self.basicResidues) }
    case "neutral":   return atoms.map { !(isResidueIn($0.residueName, Self.acidicResidues) || isResidueIn($0.residueName, Self.basicResidues)) }
    case "polar":     return atoms.map { isResidueIn($0.residueName, Self.polarResidues) }
    case "hydrophobic": return atoms.map { isResidueIn($0.residueName, Self.hydrophobicResidues) }
    case "aromatic":  return atoms.map { isResidueIn($0.residueName, Self.aromaticResidues) }
    case "aliphatic": return atoms.map { isResidueIn($0.residueName, Self.aliphaticResidues) }
    case "cyclic":    return atoms.map { isResidueIn($0.residueName, Self.cyclicResidues) }
    case "acyclic":   return atoms.map { isProteinResidue($0.residueName) && !isResidueIn($0.residueName, Self.cyclicResidues) }
    case "small":     return atoms.map { isResidueIn($0.residueName, Self.smallResidues) }
    case "medium":    return atoms.map { isResidueIn($0.residueName, Self.mediumResidues) }
    case "large":     return atoms.map { isResidueIn($0.residueName, Self.largeResidues) }
    case "helix", "alpha", "alpha_helix":
      let ssMap: [ResidueKey: ProteinRibbonSecondaryStructure] = residueSecondaryStructure
      return atoms.map { ssMap[ResidueKey(chain: $0.chainIdentifier, seq: $0.residueSequenceNumber)] == .helix }
    case "sheet", "strand", "beta", "extended_beta":
      let ssMap: [ResidueKey: ProteinRibbonSecondaryStructure] = residueSecondaryStructure
      return atoms.map { ssMap[ResidueKey(chain: $0.chainIdentifier, seq: $0.residueSequenceNumber)] == .sheet }
    case "coil", "loop", "turn":
      let ssMap: [ResidueKey: ProteinRibbonSecondaryStructure] = residueSecondaryStructure
      return atoms.map { ssMap[ResidueKey(chain: $0.chainIdentifier, seq: $0.residueSequenceNumber)] == .coil }
    default:
      return nil
    }
  }

  // MARK: Arithmetic Expression Evaluation

  private mutating func parseArithmeticComparison(tokens: [Token], pos: inout Int) throws -> [Bool]
  {
    let lhs: [Double] = try parseAddSub(tokens: tokens, pos: &pos)
    guard pos < tokens.count, case .op(let opStr) = tokens[pos], opStr != "=~" else
    {
      throw EvalError.syntax("Expected comparison operator (<, <=, >, >=, ==, !=)")
    }
    pos += 1
    let rhs: [Double] = try parseAddSub(tokens: tokens, pos: &pos)
    var result: [Bool] = [Bool](repeating: false, count: atoms.count)
    for i in 0..<atoms.count
    {
      result[i] = compare(lhs[i], opStr, rhs[i])
    }
    return result
  }

  private mutating func parseAddSub(tokens: [Token], pos: inout Int) throws -> [Double]
  {
    var lhs: [Double] = try parseMulDiv(tokens: tokens, pos: &pos)
    while pos < tokens.count, case .arith(let op) = tokens[pos], op == "+" || op == "-"
    {
      pos += 1
      let rhs: [Double] = try parseMulDiv(tokens: tokens, pos: &pos)
      if op == "+"
      {
        for i in 0..<lhs.count { lhs[i] += rhs[i] }
      }
      else
      {
        for i in 0..<lhs.count { lhs[i] -= rhs[i] }
      }
    }
    return lhs
  }

  private mutating func parseMulDiv(tokens: [Token], pos: inout Int) throws -> [Double]
  {
    var lhs: [Double] = try parseArithUnary(tokens: tokens, pos: &pos)
    while pos < tokens.count, case .arith(let op) = tokens[pos], op == "*" || op == "/"
    {
      pos += 1
      let rhs: [Double] = try parseArithUnary(tokens: tokens, pos: &pos)
      if op == "*"
      {
        for i in 0..<lhs.count { lhs[i] *= rhs[i] }
      }
      else
      {
        for i in 0..<lhs.count { lhs[i] = rhs[i] != 0.0 ? lhs[i] / rhs[i] : Double.nan }
      }
    }
    return lhs
  }

  private mutating func parseArithUnary(tokens: [Token], pos: inout Int) throws -> [Double]
  {
    if pos < tokens.count, case .arith("-") = tokens[pos]
    {
      pos += 1
      var inner: [Double] = try parseArithUnary(tokens: tokens, pos: &pos)
      for i in 0..<inner.count { inner[i] = -inner[i] }
      return inner
    }
    if pos < tokens.count, case .arith("+") = tokens[pos]
    {
      pos += 1
      return try parseArithUnary(tokens: tokens, pos: &pos)
    }
    return try parseArithPrimary(tokens: tokens, pos: &pos)
  }

  private mutating func parseArithPrimary(tokens: [Token], pos: inout Int) throws -> [Double]
  {
    guard pos < tokens.count else
    {
      throw EvalError.syntax("Unexpected end of arithmetic expression")
    }
    switch tokens[pos]
    {
    case .number(let v, _):
      pos += 1
      return [Double](repeating: v, count: atoms.count)
    case .lparen:
      pos += 1
      let inner: [Double] = try parseAddSub(tokens: tokens, pos: &pos)
      guard pos < tokens.count && tokens[pos] == .rparen else
      {
        throw EvalError.syntax("Missing ')' in arithmetic expression")
      }
      pos += 1
      return inner
    case .word(let w):
      let lw: String = w.lowercased()
      pos += 1
      if isMathFunction(lw)
      {
        guard pos < tokens.count && tokens[pos] == .lparen else
        {
          throw EvalError.syntax("Expected '(' after function '\(lw)'")
        }
        pos += 1
        var arg: [Double] = try parseAddSub(tokens: tokens, pos: &pos)
        guard pos < tokens.count && tokens[pos] == .rparen else
        {
          throw EvalError.syntax("Missing ')' after '\(lw)(...)'")
        }
        pos += 1
        switch lw
        {
        case "sqr":  for i in 0..<arg.count { arg[i] = arg[i] * arg[i] }
        case "sqrt": for i in 0..<arg.count { arg[i] = arg[i] >= 0 ? sqrt(arg[i]) : Double.nan }
        case "abs":  for i in 0..<arg.count { arg[i] = abs(arg[i]) }
        case "sin":  for i in 0..<arg.count { arg[i] = sin(arg[i]) }
        case "cos":  for i in 0..<arg.count { arg[i] = cos(arg[i]) }
        case "exp":  for i in 0..<arg.count { arg[i] = exp(arg[i]) }
        case "log":  for i in 0..<arg.count { arg[i] = arg[i] > 0 ? log(arg[i]) : Double.nan }
        default: break
        }
        return arg
      }
      if isNumericKeyword(lw)
      {
        return atoms.indices.map { numericProperty(lw, atomIndex: $0) }
      }
      throw EvalError.syntax("Unknown numeric property '\(w)' in arithmetic expression")
    default:
      throw EvalError.syntax("Unexpected token '\(tokenDescription(tokens[pos]))' in arithmetic expression")
    }
  }

  private func isMathFunction(_ kw: String) -> Bool
  {
    switch kw
    {
    case "sqr", "sqrt", "abs", "sin", "cos", "exp", "log": return true
    default: return false
    }
  }

  private func isNumericKeyword(_ kw: String) -> Bool
  {
    switch kw
    {
    case "index", "serial", "resid", "resseq", "residue", "fragment", "numbonds", "atomicnumber", "x", "y", "z", "zcoord", "charge", "occupancy", "bfactor", "beta", "radius", "mass", "phi", "psi":
      return true
    default:
      return false
    }
  }

  private func isStringKeyword(_ kw: String) -> Bool
  {
    switch kw
    {
    case "name", "type", "element", "symbol", "resname", "chain", "segname", "altloc", "insertion":
      return true
    default:
      return false
    }
  }

  private mutating func numericProperty(_ kw: String, atomIndex i: Int) -> Double
  {
    let atom: SKAsymmetricAtom = atoms[i]
    switch kw
    {
    case "index":            return Double(i)
    case "serial":           return Double(atom.serialNumber)
    case "resid", "resseq":  return Double(atom.residueSequenceNumber)
    case "residue":          return Double(uniqueResidueIDs[i])
    case "fragment":         return Double(bondTopology.fragmentIDs[i])
    case "numbonds":         return Double(bondTopology.adjacency[i].count)
    case "atomicnumber":     return Double(atom.elementIdentifier)
    case "x":                return positions[i].x
    case "y":                return positions[i].y
    case "z", "zcoord":      return positions[i].z
    case "charge":           return atom.charge
    case "occupancy":        return atom.occupancy
    case "bfactor", "beta":  return atom.temperaturefactor
    case "radius":           return atom.drawRadius
    case "mass":             return elementMass(for: atom.elementIdentifier)
    case "phi":              return backboneDihedrals.phi[i]
    case "psi":              return backboneDihedrals.psi[i]
    default:                 return 0.0
    }
  }

  private func stringProperty(_ kw: String, atomIndex i: Int) -> String
  {
    let atom: SKAsymmetricAtom = atoms[i]
    switch kw
    {
    case "name":              return atom.displayName.trimmingCharacters(in: .whitespaces)
    case "type":              return atom.uniqueForceFieldName.trimmingCharacters(in: .whitespaces)
    case "element", "symbol": return elementSymbol(for: atom.elementIdentifier)
    case "resname":           return atom.residueName.trimmingCharacters(in: .whitespaces)
    case "chain":             return String(atom.chainIdentifier).trimmingCharacters(in: .whitespaces)
    case "segname":           return atom.segmentIdentifier.trimmingCharacters(in: .whitespaces)
    case "altloc":            return String(atom.alternateLocationIndicator).trimmingCharacters(in: .whitespaces)
    case "insertion":         return String(atom.codeForInsertionOfResidues).trimmingCharacters(in: .whitespaces)
    default:                  return ""
    }
  }

  private func parseNumericRanges(tokens: [Token], pos: inout Int, keyword: String) throws -> [(Double, Double)]
  {
    var ranges: [(Double, Double)] = []
    while pos < tokens.count
    {
      if case .number(let first, _) = tokens[pos]
      {
        pos += 1
        if pos + 1 < tokens.count,
           case .word(let sep) = tokens[pos], sep.lowercased() == "to",
           case .number(let second, _) = tokens[pos + 1]
        {
          pos += 2
          ranges.append((min(first, second), max(first, second)))
        }
        else
        {
          ranges.append((first, first))
        }
      }
      else if case .word(let raw) = tokens[pos], raw.contains(":")
      {
        let parts: [Substring] = raw.split(separator: ":", maxSplits: 1)
        if parts.count == 2, let lo: Double = Double(parts[0]), let hi: Double = Double(parts[1])
        {
          pos += 1
          ranges.append((min(lo, hi), max(lo, hi)))
        }
        else
        {
          break
        }
      }
      else
      {
        break
      }
    }
    if ranges.isEmpty
    {
      throw EvalError.syntax("Expected numeric value(s) after '\(keyword)'")
    }
    return ranges
  }

  private func parseStringValues(tokens: [Token], pos: inout Int, keyword: String) throws -> [String]
  {
    let stopWords: Set<String> = ["and", "or", "not", "within", "exwithin", "pbwithin", "withinbonds", "bonded", "same", "of", "as", "to"]
    var values: [String] = []
    while pos < tokens.count
    {
      switch tokens[pos]
      {
      case .word(let w):
        if stopWords.contains(w.lowercased()) { break }
        values.append(w)
        pos += 1
        continue
      case .number(_, let raw):
        values.append(raw)
        pos += 1
        continue
      case .lparen, .rparen, .op, .arith:
        break
      }
      break
    }
    if values.isEmpty
    {
      throw EvalError.syntax("Expected value(s) after '\(keyword)'")
    }
    return values
  }

  private func compare(_ lhs: Double, _ op: String, _ rhs: Double) -> Bool
  {
    switch op
    {
    case "<":  return lhs < rhs
    case "<=": return lhs <= rhs + 1e-9
    case ">":  return lhs > rhs
    case ">=": return lhs >= rhs - 1e-9
    case "==": return abs(lhs - rhs) <= 1e-9
    case "!=": return abs(lhs - rhs) > 1e-9
    default:   return false
    }
  }

  private func wildcardMatch(_ candidate: String, pattern: String) -> Bool
  {
    let c: String = candidate.lowercased()
    let p: String = pattern.lowercased()
    if !p.contains("*") && !p.contains("?")
    {
      return c == p
    }
    let cChars: [Character] = Array(c)
    let pChars: [Character] = Array(p)
    var ci: Int = 0
    var pi: Int = 0
    var starIdx: Int = -1
    var matchIdx: Int = 0
    while ci < cChars.count
    {
      if pi < pChars.count && (pChars[pi] == "?" || pChars[pi] == cChars[ci])
      {
        ci += 1
        pi += 1
      }
      else if pi < pChars.count && pChars[pi] == "*"
      {
        starIdx = pi
        matchIdx = ci
        pi += 1
      }
      else if starIdx != -1
      {
        pi = starIdx + 1
        matchIdx += 1
        ci = matchIdx
      }
      else
      {
        return false
      }
    }
    while pi < pChars.count && pChars[pi] == "*" { pi += 1 }
    return pi == pChars.count
  }

  private func evaluateWithin(distance: Double, targetMask: [Bool]) -> [Bool]
  {
    let r2: Double = distance * distance
    var targets: [SIMD3<Double>] = []
    targets.reserveCapacity(atoms.count)
    for (i, hit) in targetMask.enumerated() where hit
    {
      targets.append(positions[i])
    }
    guard !targets.isEmpty else { return [Bool](repeating: false, count: atoms.count) }

    let cellSize: Double = max(distance, 1.0)
    let invCell: Double = 1.0 / cellSize
    struct GridKey: Hashable
    {
      let x: Int
      let y: Int
      let z: Int
    }
    var grid: [GridKey: [SIMD3<Double>]] = [:]
    grid.reserveCapacity(targets.count)
    for pt in targets
    {
      let key: GridKey = GridKey(x: Int(floor(pt.x * invCell)), y: Int(floor(pt.y * invCell)), z: Int(floor(pt.z * invCell)))
      grid[key, default: []].append(pt)
    }

    var result: [Bool] = [Bool](repeating: false, count: atoms.count)
    for i in 0..<atoms.count
    {
      let p: SIMD3<Double> = positions[i]
      let gx: Int = Int(floor(p.x * invCell))
      let gy: Int = Int(floor(p.y * invCell))
      let gz: Int = Int(floor(p.z * invCell))
      var found: Bool = false
      outer: for dx in -1...1
      {
        for dy in -1...1
        {
          for dz in -1...1
          {
            guard let bucket: [SIMD3<Double>] = grid[GridKey(x: gx + dx, y: gy + dy, z: gz + dz)] else { continue }
            for q in bucket
            {
              let diff: SIMD3<Double> = p - q
              if simd_length_squared(diff) <= r2
              {
                found = true
                break outer
              }
            }
          }
        }
      }
      result[i] = found
    }
    return result
  }

  private func evaluatePBWithin(distance: Double, targetMask: [Bool]) -> [Bool]
  {
    guard structure.periodicDomain != nil else
    {
      return evaluateWithin(distance: distance, targetMask: targetMask)
    }
    let cell: SKCell = structure.cell
    let r2: Double = distance * distance
    var targetFrac: [SIMD3<Double>] = []
    for (i, hit) in targetMask.enumerated() where hit
    {
      targetFrac.append(cell.convertToFractional(positions[i]))
    }
    guard !targetFrac.isEmpty else { return [Bool](repeating: false, count: atoms.count) }

    var result: [Bool] = [Bool](repeating: false, count: atoms.count)
    for i in 0..<atoms.count
    {
      let fi: SIMD3<Double> = cell.convertToFractional(positions[i])
      for fj in targetFrac
      {
        var df: SIMD3<Double> = fi - fj
        df -= SIMD3<Double>(rint(df.x), rint(df.y), rint(df.z))
        let dc: SIMD3<Double> = cell.convertToCartesian(df)
        if simd_length_squared(dc) <= r2
        {
          result[i] = true
          break
        }
      }
    }
    return result
  }

  private mutating func evaluateWithinBonds(maxBonds: Int, targetMask: [Bool]) -> [Bool]
  {
    let adj: [[Int]] = bondTopology.adjacency
    var visited: [Bool] = targetMask
    var frontier: [Int] = []
    for (i, hit) in targetMask.enumerated() where hit
    {
      frontier.append(i)
    }
    guard maxBonds > 0 else { return visited }
    for _ in 0..<maxBonds
    {
      var nextFrontier: [Int] = []
      for u in frontier
      {
        for v in adj[u] where !visited[v]
        {
          visited[v] = true
          nextFrontier.append(v)
        }
      }
      if nextFrontier.isEmpty { break }
      frontier = nextFrontier
    }
    return visited
  }

  private mutating func evaluateBondedTo(targetMask: [Bool]) -> [Bool]
  {
    let adj: [[Int]] = bondTopology.adjacency
    var result: [Bool] = [Bool](repeating: false, count: atoms.count)
    for (i, hit) in targetMask.enumerated() where hit
    {
      for neighbor in adj[i]
      {
        result[neighbor] = true
      }
    }
    return result
  }

  private mutating func evaluateSame(property: String, targetMask: [Bool]) throws -> [Bool]
  {
    switch property
    {
    case "residue", "resid":
      var keys: Set<ResidueKey> = []
      for (i, hit) in targetMask.enumerated() where hit
      {
        keys.insert(ResidueKey(chain: atoms[i].chainIdentifier, seq: atoms[i].residueSequenceNumber))
      }
      return atoms.map { keys.contains(ResidueKey(chain: $0.chainIdentifier, seq: $0.residueSequenceNumber)) }
    case "chain":
      var chains: Set<Character> = []
      for (i, hit) in targetMask.enumerated() where hit
      {
        chains.insert(atoms[i].chainIdentifier)
      }
      return atoms.map { chains.contains($0.chainIdentifier) }
    case "resname":
      var names: Set<String> = []
      for (i, hit) in targetMask.enumerated() where hit
      {
        names.insert(atoms[i].residueName.trimmingCharacters(in: .whitespaces).uppercased())
      }
      return atoms.map { names.contains($0.residueName.trimmingCharacters(in: .whitespaces).uppercased()) }
    case "fragment":
      let frags: [Int] = bondTopology.fragmentIDs
      var matched: Set<Int> = []
      for (i, hit) in targetMask.enumerated() where hit
      {
        matched.insert(frags[i])
      }
      return frags.map { matched.contains($0) }
    default:
      throw EvalError.syntax("Unsupported 'same \(property) as' property (use residue, chain, resname, or fragment)")
    }
  }

  private static let acidicResidues: Set<String>      = ["ASP", "GLU"]
  private static let basicResidues: Set<String>       = ["ARG", "HIS", "LYS", "HSP", "HIP"]
  private static let polarResidues: Set<String>       = ["ASN", "CYS", "GLN", "SER", "THR", "TYR", "HIS", "HSD", "HSE"]
  private static let hydrophobicResidues: Set<String> = ["ALA", "GLY", "ILE", "LEU", "MET", "PHE", "PRO", "TRP", "VAL"]
  private static let aromaticResidues: Set<String>    = ["PHE", "TRP", "TYR", "HIS", "HSD", "HSE", "HSP"]
  private static let aliphaticResidues: Set<String>   = ["ALA", "GLY", "ILE", "LEU", "VAL"]
  private static let cyclicResidues: Set<String>      = ["PRO", "PHE", "TRP", "TYR", "HIS", "HSD", "HSE", "HSP"]
  private static let smallResidues: Set<String>       = ["ALA", "GLY", "SER", "CYS", "VAL", "THR", "ASP", "ASN", "PRO"]
  private static let mediumResidues: Set<String>      = ["GLN", "GLU", "HIS", "HSD", "HSE", "HSP", "ILE", "LEU", "LYS", "MET"]
  private static let largeResidues: Set<String>       = ["ARG", "PHE", "TRP", "TYR"]
  private static let ionResnames: Set<String>         = ["NA", "K", "CL", "MG", "CA", "ZN", "FE", "CU", "MN", "CO", "NI", "LI", "CS", "RB", "BR", "F", "I", "SOD", "POT", "CLA", "CAL", "MG2", "ZN2"]
  private static let lipidResnames: Set<String>       = ["POPC", "POPE", "DPPC", "DMPC", "DOPC", "DLPC", "CHOL", "CHL1", "POPS", "POPI", "SM", "CER", "CARD"]

  private func isResidueIn(_ raw: String, _ set: Set<String>) -> Bool
  {
    return set.contains(raw.trimmingCharacters(in: .whitespaces).uppercased())
  }

  private func isBackboneAtom(_ atom: SKAsymmetricAtom) -> Bool
  {
    if atom.backBoneAtom { return true }
    let name: String = atom.displayName.trimmingCharacters(in: .whitespaces).uppercased()
    if isProteinResidue(atom.residueName)
    {
      return name == "N" || name == "CA" || name == "C" || name == "O" || name == "OXT"
    }
    if isNucleicResidue(atom.residueName)
    {
      return name == "P" || name == "OP1" || name == "OP2" || name == "O5'" || name == "C5'" || name == "C4'" || name == "O4'" || name == "C3'" || name == "O3'" || name == "C2'" || name == "O2'" || name == "C1'"
    }
    return false
  }

  private func isSugarAtom(_ atom: SKAsymmetricAtom) -> Bool
  {
    let name: String = atom.displayName.trimmingCharacters(in: .whitespaces).uppercased()
    return name == "C1'" || name == "C2'" || name == "C3'" || name == "C4'" || name == "O4'" || name == "O2'" || name == "C5'" || name == "O5'" || name == "O3'"
  }

  private func isProteinResidue(_ raw: String) -> Bool
  {
    let r: String = raw.trimmingCharacters(in: .whitespaces).uppercased()
    switch r
    {
    case "ALA", "ARG", "ASN", "ASP", "CYS", "GLN", "GLU", "GLY", "HIS", "ILE",
         "LEU", "LYS", "MET", "PHE", "PRO", "SER", "THR", "TRP", "TYR", "VAL",
         "HSD", "HSE", "HSP", "HID", "HIE", "HIP", "CYX", "MSE", "SEC", "PYL":
      return true
    default:
      return false
    }
  }

  private func isNucleicResidue(_ raw: String) -> Bool
  {
    let r: String = raw.trimmingCharacters(in: .whitespaces).uppercased()
    switch r
    {
    case "DA", "DT", "DG", "DC", "DU", "A", "T", "G", "C", "U", "ADE", "THY", "GUA", "CYT", "URA":
      return true
    default:
      return false
    }
  }

  private func isPurineResidue(_ raw: String) -> Bool
  {
    let r: String = raw.trimmingCharacters(in: .whitespaces).uppercased()
    return r == "A" || r == "G" || r == "DA" || r == "DG" || r == "ADE" || r == "GUA"
  }

  private func isPyrimidineResidue(_ raw: String) -> Bool
  {
    let r: String = raw.trimmingCharacters(in: .whitespaces).uppercased()
    return r == "C" || r == "T" || r == "U" || r == "DC" || r == "DT" || r == "DU" || r == "CYT" || r == "THY" || r == "URA"
  }

  private func isWaterResidue(_ raw: String) -> Bool
  {
    let r: String = raw.trimmingCharacters(in: .whitespaces).uppercased()
    return r == "HOH" || r == "WAT" || r == "SOL" || r == "TIP3" || r == "TIP3P" || r == "SPC" || r == "DOD"
  }

  private func isIonAtom(_ atom: SKAsymmetricAtom) -> Bool
  {
    let r: String = atom.residueName.trimmingCharacters(in: .whitespaces).uppercased()
    return Self.ionResnames.contains(r)
  }

  private func isLipidResidue(_ raw: String) -> Bool
  {
    let r: String = raw.trimmingCharacters(in: .whitespaces).uppercased()
    return Self.lipidResnames.contains(r)
  }
}

// MARK: - Native Bridge C Functions (_iraspa_native)

private func requireContext() -> PythonBridgeContext?
{
  guard let ctx: PythonBridgeContext = PythonBridgeRegistry.shared.currentContext() else
  {
    _ = pySetError(PyExc_RuntimeError, "No active iRASPA window context bound to this Python interpreter")
    return nil
  }
  return ctx
}

private func requireStructure(_ ctx: PythonBridgeContext, index: Int, frame: Int = -1) -> Structure?
{
  guard let structure: Structure = ctx.structure(at: index, frame: frame) else
  {
    _ = pySetError(PyExc_IndexError, "Structure index \(index) (frame \(frame)) out of range (active structures: \(ctx.activeMovies.count))")
    return nil
  }
  return structure
}

private func argTupleRange(_ args: PyObjPtr?, minCount: Int, maxCount: Int) -> [PyObjPtr]?
{
  guard let args: PyObjPtr = args else
  {
    _ = pySetError(PyExc_TypeError, "Expected \(minCount)...\(maxCount) argument(s)")
    return nil
  }
  let count: Int = PyTuple_Size(args)
  guard count >= minCount && count <= maxCount else
  {
    _ = pySetError(PyExc_TypeError, "Expected \(minCount)...\(maxCount) argument(s), got \(count)")
    return nil
  }
  var result: [PyObjPtr] = []
  result.reserveCapacity(count)
  for i in 0..<count
  {
    guard let item: PyObjPtr = PyTuple_GetItem(args, i) else { return nil }
    result.append(item)
  }
  return result
}

private func argTuple(_ args: PyObjPtr?, expectedCount: Int) -> [PyObjPtr]?
{
  return argTupleRange(args, minCount: expectedCount, maxCount: expectedCount)
}

private let pyBeginBatch: PyCFunction = { _, _ in
  guard let ctx: PythonBridgeContext = requireContext() else { return nil }
  ctx.batchDepth += 1
  return pyNone()
}

private let pyEndBatch: PyCFunction = { _, _ in
  guard let ctx: PythonBridgeContext = requireContext() else { return nil }
  ctx.batchDepth = max(0, ctx.batchDepth - 1)
  if ctx.batchDepth == 0
  {
    ctx.flush(pumpDisplay: false)
  }
  return pyNone()
}

private let pyBeginAllFrames: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext() else { return nil }
  var subset: [Int]? = nil
  if let args: PyObjPtr = args, PyTuple_Size(args) >= 1,
     let first: PyObjPtr = PyTuple_GetItem(args, 0),
     !pyIsNone(first)
  {
    guard let parsed: [Int] = extractIntArray(first) else
    {
      return pySetError(PyExc_TypeError, "frames must be a sequence of integer frame indices or None")
    }
    subset = parsed
  }
  ctx.allFramesStack.append(subset)
  ctx.batchDepth += 1
  return pyNone()
}

private let pyEndAllFrames: PyCFunction = { _, _ in
  guard let ctx: PythonBridgeContext = requireContext() else { return nil }
  if !ctx.allFramesStack.isEmpty
  {
    ctx.allFramesStack.removeLast()
  }
  ctx.batchDepth = max(0, ctx.batchDepth - 1)
  if ctx.batchDepth == 0
  {
    ctx.flush(pumpDisplay: false)
  }
  return pyNone()
}

private func resolveIndicesForTarget(structure: Structure,
                                     fallbackIndices: [Int],
                                     query: String?,
                                     isMultiFrame: Bool) throws -> [Int]
{
  if isMultiFrame, let q: String = query, !q.isEmpty
  {
    var evaluator: AtomSelectionEvaluator = AtomSelectionEvaluator(structure: structure)
    return try evaluator.evaluate(q)
  }
  if isMultiFrame
  {
    let count: Int = structure.atomTreeController.flattenedLeafNodes().count
    return fallbackIndices.filter { $0 >= 0 && $0 < count }
  }
  return fallbackIndices
}

private let pyUpdate: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext() else { return nil }
  var pump: Bool = true
  if let args: PyObjPtr = args, PyTuple_Size(args) >= 1,
     let flagObj: PyObjPtr = PyTuple_GetItem(args, 0),
     let flag: Bool = extractBool(flagObj)
  {
    pump = flag
  }
  ctx.flush(pumpDisplay: pump)
  return pyNone()
}

private let pyGetProjectInfo: PyCFunction = { _, _ in
  guard let ctx: PythonBridgeContext = requireContext() else { return nil }
  guard let dict: PyObjPtr = __PyDict_New() else { return nil }
  if let project: ProjectStructureNode = ctx.activeProject
  {
    pyDictSet(dict, "has_project", pyBool(true))
    pyDictSet(dict, "name", pyString(project.displayName))
    pyDictSet(dict, "num_structures", pyInt(ctx.activeMovies.count))
    pyDictSet(dict, "active_index", pyInt(ctx.activeStructureIndex))
    pyDictSet(dict, "frame", pyInt(project.sceneList.currentMovieFrameIndex))
    pyDictSet(dict, "num_frames", pyInt(project.sceneList.totalMovieFrameCount))
    pyDictSet(dict, "fps", pyInt(project.numberOfFramesPerSecond))
  }
  else
  {
    pyDictSet(dict, "has_project", pyBool(false))
    pyDictSet(dict, "name", pyString(""))
    pyDictSet(dict, "num_structures", pyInt(0))
    pyDictSet(dict, "active_index", pyInt(-1))
    pyDictSet(dict, "frame", pyInt(0))
    pyDictSet(dict, "num_frames", pyInt(0))
    pyDictSet(dict, "fps", pyInt(0))
  }
  return dict
}

private let pyGetMovieInfo: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 1),
        let idx: Int = extractInt(argv[0]),
        let entry: (scene: Scene, movie: Movie) = ctx.movieEntry(at: idx) else
  {
    if PyErr_Occurred() == nil { _ = pySetError(PyExc_IndexError, "Movie/structure index out of range") }
    return nil
  }
  let movie: Movie = entry.movie
  let curIdx: Int = movie.selectedFrame.flatMap { movie.frames.firstIndex(of: $0) } ?? 0
  let curAtoms: Int = (ctx.currentStructure(for: movie)?.atomTreeController.flattenedLeafNodes().count) ?? 0
  guard let dict: PyObjPtr = __PyDict_New() else { return nil }
  pyDictSet(dict, "molid", pyInt(idx))
  pyDictSet(dict, "name", pyString(movie.displayName))
  pyDictSet(dict, "num_frames", pyInt(movie.frames.count))
  pyDictSet(dict, "frame", pyInt(curIdx))
  pyDictSet(dict, "num_atoms", pyInt(curAtoms))
  return dict
}

private let pySetActiveStructure: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 1),
        let idx: Int = extractInt(argv[0]),
        let project: ProjectStructureNode = ctx.activeProject,
        let entry: (scene: Scene, movie: Movie) = ctx.movieEntry(at: idx) else
  {
    if PyErr_Occurred() == nil { _ = pySetError(PyExc_IndexError, "Structure index out of range") }
    return nil
  }
  project.sceneList.selectedScene = entry.scene
  entry.scene.selectedMovie = entry.movie
  if !entry.scene.selectedMovies.contains(entry.movie)
  {
    entry.scene.selectedMovies.insert(entry.movie)
  }
  ctx.markDirty(.appearance)
  ctx.flushIfNotBatched()
  return pyNone()
}

private let pySetMovieFrame: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 2),
        let idx: Int = extractInt(argv[0]),
        let frameIndex: Int = extractInt(argv[1]),
        let entry: (scene: Scene, movie: Movie) = ctx.movieEntry(at: idx) else
  {
    if PyErr_Occurred() == nil { _ = pySetError(PyExc_IndexError, "Structure index out of range") }
    return nil
  }
  let movie: Movie = entry.movie
  guard !movie.frames.isEmpty else { return pyNone() }
  let clamped: Int = min(max(0, frameIndex), movie.frames.count - 1)
  let targetFrame: iRASPAObject = movie.frames[clamped]
  movie.selectedFrame = targetFrame
  movie.selectedFrames = [targetFrame]
  if let renderTab: RenderTabViewController = ctx.renderTabController
  {
    renderTab.currentRenderViewController?.reloadMovieFrame()
    renderTab.currentRenderViewController?.redraw()
    renderTab.reloadSequenceStrip()
  }
  return pyNone()
}

private let pySetFrame: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 1),
        let index: Int = extractInt(argv[0]) else { return nil }
  guard let project: ProjectStructureNode = ctx.activeProject else
  {
    return pySetError(PyExc_RuntimeError, "No active structure project")
  }
  let frameCount: Int = project.sceneList.totalMovieFrameCount
  guard frameCount > 0 else { return pyNone() }
  let clamped: Int = min(max(0, index), frameCount - 1)
  if let renderTab: RenderTabViewController = ctx.renderTabController
  {
    renderTab.seekToMovieFrame(clamped, syncInspector: ctx.batchDepth == 0)
  }
  else
  {
    project.sceneList.synchronizeAllMovieFrames(to: clamped)
  }
  return pyNone()
}

private let pySetFPS: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 1),
        let fps: Int = extractInt(argv[0]) else { return nil }
  guard let project: ProjectStructureNode = ctx.activeProject else
  {
    return pySetError(PyExc_RuntimeError, "No active structure project")
  }
  project.numberOfFramesPerSecond = max(1, min(120, fps))
  ctx.renderTabController?.syncMoviePlayerFPS()
  return pyNone()
}

private let pyMovieControl: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 1),
        let action: String = extractString(argv[0]) else { return nil }
  guard let renderTab: RenderTabViewController = ctx.renderTabController else
  {
    return pyNone()
  }
  switch action.lowercased()
  {
  case "play", "forward":
    renderTab.startMoviePlayback(direction: .forward)
  case "backward", "reverse":
    renderTab.startMoviePlayback(direction: .backward)
  case "pause", "stop":
    renderTab.stopMoviePlayback(syncUI: true)
  default:
    return pySetError(PyExc_ValueError, "Unknown movie action '\(action)'")
  }
  return pyNone()
}

private func isSandboxPermissionError(_ error: Error) -> Bool
{
  let nsErr: NSError = error as NSError
  if nsErr.domain == NSCocoaErrorDomain &&
     (nsErr.code == NSFileWriteNoPermissionError || nsErr.code == NSFileReadNoPermissionError)
  {
    return true
  }
  if nsErr.domain == NSPOSIXErrorDomain && (nsErr.code == Int(EPERM) || nsErr.code == Int(EACCES))
  {
    return true
  }
  if let underlying: NSError = nsErr.userInfo[NSUnderlyingErrorKey] as? NSError
  {
    return isSandboxPermissionError(underlying)
  }
  return false
}

private func pySetFileIOError(operation: String, rawPath: String, resolvedURL: URL, error: Error) -> PyObjPtr?
{
  if isSandboxPermissionError(error)
  {
    let cwdPath: String = requireContext()?.effectiveWorkingDirectoryURL.path ?? PythonBridgeContext.realDownloadsDirectoryURL.path
    let hint: String = """
    macOS App Sandbox blocked \(operation) for '\(resolvedURL.path)'.
    Writable options inside sandboxed iRASPA:
      • Relative filename (uses Downloads / cwd '\(cwdPath)'): e.g. "view.png" or "out.pdb"
      • Save/Open dialog (any folder): omit filename, e.g. render.snapshot() or iraspa.write()
      • Grant access to a folder for this session: iraspa.choose_folder()
      • Sandbox temp directory: iraspa.tempdir
    """
    return pySetError(PyExc_PermissionError, hint)
  }
  return pySetError(PyExc_OSError, "Failed to \(operation) '\(rawPath)' ('\(resolvedURL.path)'): \(error.localizedDescription)")
}

private func contentTypes(forExtensions exts: [String]) -> [UTType]
{
  var result: [UTType] = []
  for raw in exts
  {
    let clean: String = raw.trimmingCharacters(in: CharacterSet(charactersIn: ". \t\n")).lowercased()
    guard !clean.isEmpty else { continue }
    if let t: UTType = UTType(filenameExtension: clean)
    {
      result.append(t)
    }
  }
  return result
}

private func runSavePanel(ctx: PythonBridgeContext, defaultName: String, allowedExtensions: [String]) -> URL?
{
  let panel: NSSavePanel = NSSavePanel()
  panel.nameFieldStringValue = defaultName
  panel.directoryURL = ctx.effectiveWorkingDirectoryURL
  panel.canCreateDirectories = true
  panel.allowsOtherFileTypes = true
  let types: [UTType] = contentTypes(forExtensions: allowedExtensions)
  if !types.isEmpty
  {
    panel.allowedContentTypes = types
  }
  guard panel.runModal() == .OK, let url: URL = panel.url else { return nil }
  ctx.trackSecurityScopedURL(url)
  return url
}

private func runOpenPanel(ctx: PythonBridgeContext, allowedExtensions: [String]) -> URL?
{
  let panel: NSOpenPanel = NSOpenPanel()
  panel.canChooseFiles = true
  panel.canChooseDirectories = false
  panel.allowsMultipleSelection = false
  panel.directoryURL = ctx.effectiveWorkingDirectoryURL
  let types: [UTType] = contentTypes(forExtensions: allowedExtensions)
  if !types.isEmpty
  {
    panel.allowedContentTypes = types
  }
  guard panel.runModal() == .OK, let url: URL = panel.url else { return nil }
  ctx.trackSecurityScopedURL(url)
  return url
}

private let pyGetPaths: PyCFunction = { _, _ in
  guard let ctx: PythonBridgeContext = requireContext() else { return nil }
  guard let dict: PyObjPtr = __PyDict_New() else { return nil }
  pyDictSet(dict, "cwd", pyString(ctx.effectiveWorkingDirectoryURL.path))
  pyDictSet(dict, "downloads", pyString(PythonBridgeContext.realDownloadsDirectoryURL.path))
  pyDictSet(dict, "tempdir", pyString(FileManager.default.temporaryDirectory.path))
  pyDictSet(dict, "home", pyString(PythonBridgeContext.realHomeDirectoryPath))
  pyDictSet(dict, "sandboxed", pyBool(PythonBridgeContext.isSandboxed))
  return dict
}

private let pyResolvePath: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 1),
        let rawPath: String = extractString(argv[0]) else { return nil }
  return pyString(ctx.resolveFileURL(rawPath).path)
}

private let pySetCwd: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 1),
        let rawPath: String = extractString(argv[0]) else { return nil }
  let url: URL = ctx.resolveFileURL(rawPath)
  var isDir: ObjCBool = false
  guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else
  {
    return pySetError(PyExc_OSError, "Directory does not exist or is not accessible: '\(url.path)'")
  }
  ctx.workingDirectoryURL = url
  return pyString(url.path)
}

private let pyChooseFolder: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 0, maxCount: 1) else { return nil }
  let promptText: String = (argv.count >= 1 && !pyIsNone(argv[0])) ? (extractString(argv[0]) ?? "Choose") : "Choose"
  let panel: NSOpenPanel = NSOpenPanel()
  panel.canChooseFiles = false
  panel.canChooseDirectories = true
  panel.allowsMultipleSelection = false
  panel.canCreateDirectories = true
  panel.prompt = promptText
  panel.message = "Select a working folder for iRASPA Python file I/O"
  panel.directoryURL = ctx.effectiveWorkingDirectoryURL
  guard panel.runModal() == .OK, let url: URL = panel.url else
  {
    return pyNone()
  }
  ctx.trackSecurityScopedURL(url)
  ctx.workingDirectoryURL = url
  return pyString(url.path)
}

private let pySavePanel: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 0, maxCount: 2) else { return nil }
  let defaultName: String = (argv.count >= 1 && !pyIsNone(argv[0])) ? (extractString(argv[0]) ?? "output") : "output"
  let exts: [String] = (argv.count >= 2 && !pyIsNone(argv[1])) ? (extractStringArray(argv[1]) ?? []) : []
  guard let url: URL = runSavePanel(ctx: ctx, defaultName: defaultName, allowedExtensions: exts) else
  {
    return pyNone()
  }
  return pyString(url.path)
}

private let pyOpenPanel: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 0, maxCount: 1) else { return nil }
  let exts: [String] = (argv.count >= 1 && !pyIsNone(argv[0])) ? (extractStringArray(argv[0]) ?? []) : []
  guard let url: URL = runOpenPanel(ctx: ctx, allowedExtensions: exts) else
  {
    return pyNone()
  }
  return pyString(url.path)
}

private let pyLoadStructure: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 0, maxCount: 2) else { return nil }
  guard let project: ProjectStructureNode = ctx.activeProject else
  {
    return pySetError(PyExc_RuntimeError, "No active structure project")
  }
  let rawPathOpt: String?
  if argv.count >= 1 && !pyIsNone(argv[0])
  {
    guard let s: String = extractString(argv[0]) else { return nil }
    rawPathOpt = s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : s
  }
  else
  {
    rawPathOpt = nil
  }
  let explicitType: String = (argv.count >= 2 && !pyIsNone(argv[1])) ? (extractString(argv[1]) ?? "") : ""
  let url: URL
  let rawPath: String
  if let provided: String = rawPathOpt
  {
    rawPath = provided
    url = ctx.resolveFileURL(provided)
  }
  else
  {
    let allowed: [String] = explicitType.isEmpty ? ["pdb", "ent", "xyz", "cif", "mmcif"] : [explicitType]
    guard let chosen: URL = runOpenPanel(ctx: ctx, allowedExtensions: allowed) else
    {
      return pyNone()
    }
    url = chosen
    rawPath = chosen.path
  }
  let displayName: String = url.deletingPathExtension().lastPathComponent
  let format: String = explicitType.isEmpty ? url.pathExtension.lowercased() : explicitType.lowercased()

  do
  {
    let data: Data = try Data(contentsOf: url)
    let parsedScene: [[SKStructure]]
    switch format
    {
    case "pdb", "ent":
      let parser: SKPDBParser = try SKPDBParser(displayName: displayName, data: data, onlyAsymmetricUnitMolecule: false, asMolecule: false, asProtein: true)
      try parser.startParsing()
      parsedScene = parser.scene
    case "xyz":
      let parser: SKXYZParser = try SKXYZParser(displayName: displayName, data: data)
      try parser.startParsing()
      parsedScene = parser.scene
    case "cif", "mmcif":
      let parser: SKCIFParser = try SKCIFParser(displayName: displayName, data: data, onlyAsymmetricUnit: false, asMolecule: false, asProtein: true)
      try parser.startParsing()
      parsedScene = parser.scene
    default:
      return pySetError(PyExc_ValueError, "Unsupported file format '\(format)' (supported: pdb, xyz, cif, mmcif)")
    }

    let importedScene: Scene = Scene(parser: parsedScene)
    guard !importedScene.movies.isEmpty else
    {
      return pySetError(PyExc_RuntimeError, "No structures found in '\(rawPath)'")
    }

    let targetScene: Scene
    if let existing: Scene = project.sceneList.selectedScene ?? project.sceneList.scenes.first
    {
      targetScene = existing
    }
    else
    {
      let fresh: Scene = Scene(name: displayName, movies: [])
      project.sceneList.scenes.append(fresh)
      project.sceneList.selectedScene = fresh
      targetScene = fresh
    }

    var newIndex: Int = ctx.activeMovies.count
    for movie in importedScene.movies
    {
      if let firstFrame: iRASPAObject = movie.frames.first
      {
        movie.selectedFrame = firstFrame
        movie.selectedFrames = [firstFrame]
      }
      targetScene.movies.append(movie)
      targetScene.selectedMovie = movie
      targetScene.selectedMovies.insert(movie)
    }
    if let lastMovie: Movie = importedScene.movies.last,
       let idx: Int = ctx.activeMovies.firstIndex(where: { $0.movie === lastMovie })
    {
      newIndex = idx
    }

    project.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
    ctx.markDirty(.atomGeometry)
    ctx.flushIfNotBatched()
    return pyInt(newIndex)
  }
  catch
  {
    return pySetFileIOError(operation: "read", rawPath: rawPath, resolvedURL: url, error: error)
  }
}

private let pyWriteStructure: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 2, maxCount: 5),
        let idx: Int = extractInt(argv[0]) else { return nil }
  let rawPathOpt: String?
  if !pyIsNone(argv[1])
  {
    guard let s: String = extractString(argv[1]) else { return nil }
    rawPathOpt = s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : s
  }
  else
  {
    rawPathOpt = nil
  }
  let explicitType: String = (argv.count >= 3 && !pyIsNone(argv[2])) ? (extractString(argv[2]) ?? "") : ""
  let indicesOpt: [Int]? = (argv.count >= 4 && !pyIsNone(argv[3])) ? extractIntArray(argv[3]) : nil
  let frame: Int = argv.count >= 5 ? (extractInt(argv[4]) ?? -1) : -1
  guard let structure: Structure = requireStructure(ctx, index: idx, frame: frame) else { return nil }

  let url: URL
  let rawPath: String
  if let provided: String = rawPathOpt
  {
    rawPath = provided
    url = ctx.resolveFileURL(provided)
  }
  else
  {
    let defaultExt: String = explicitType.isEmpty ? "pdb" : explicitType.lowercased()
    let baseName: String = structure.displayName.isEmpty ? "structure" : structure.displayName
    let allowed: [String] = explicitType.isEmpty ? ["pdb", "xyz", "cif", "mmcif"] : [defaultExt]
    guard let chosen: URL = runSavePanel(ctx: ctx, defaultName: "\(baseName).\(defaultExt)", allowedExtensions: allowed) else
    {
      return pyNone()
    }
    url = chosen
    rawPath = chosen.path
  }
  let format: String = explicitType.isEmpty ? url.pathExtension.lowercased() : explicitType.lowercased()

  let allLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
  let chosenAtoms: [SKAsymmetricAtom]
  if let indices: [Int] = indicesOpt
  {
    var subset: [SKAsymmetricAtom] = []
    subset.reserveCapacity(indices.count)
    for atomIdx in indices
    {
      guard atomIdx >= 0 && atomIdx < allLeaves.count else
      {
        return pySetError(PyExc_IndexError, "Atom index \(atomIdx) out of range")
      }
      subset.append(allLeaves[atomIdx].representedObject)
    }
    chosenAtoms = subset
  }
  else
  {
    chosenAtoms = allLeaves.map { $0.representedObject }
  }

  let outputText: String
  switch format
  {
  case "pdb", "ent":
    outputText = SKPDBWriter.shared.string(
      displayName: structure.displayName,
      spaceGroupHallNumber: structure.spaceGroupHallNumber,
      cell: structure.periodicDomain != nil ? structure.cell : nil,
      atoms: chosenAtoms,
      origin: structure.origin
    )
  case "xyz":
    let tuples: [(elementIdentifier: Int, position: SIMD3<Double>)] = chosenAtoms.map {
      (elementIdentifier: $0.elementIdentifier, position: cartesianPosition(of: $0, in: structure))
    }
    outputText = SKXYZWriter.shared.string(
      displayName: structure.displayName,
      commentString: structure.displayName,
      atoms: tuples,
      origin: structure.origin
    )
  case "cif":
    outputText = SKCIFWriter.shared.string(
      displayName: structure.displayName,
      spaceGroupHallNumber: structure.spaceGroupHallNumber,
      cell: structure.cell,
      atoms: chosenAtoms,
      exportFractional: structure.isFractional,
      origin: structure.origin
    )
  case "mmcif":
    outputText = SKmmCIFWriter.shared.string(
      displayName: structure.displayName,
      spaceGroupHallNumber: structure.spaceGroupHallNumber,
      cell: structure.cell,
      atoms: chosenAtoms,
      atomsAreFractional: structure.isFractional,
      exportFractional: false,
      withProteinInfo: structure.proteinRibbon != nil || structure.dnaRibbon != nil,
      origin: structure.origin
    )
  default:
    return pySetError(PyExc_ValueError, "Unsupported write format '\(format)' (supported: pdb, xyz, cif, mmcif)")
  }

  do
  {
    try outputText.write(to: url, atomically: true, encoding: .utf8)
    return pyString(url.path)
  }
  catch
  {
    return pySetFileIOError(operation: "write", rawPath: rawPath, resolvedURL: url, error: error)
  }
}

private let pyDeleteStructure: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 1),
        let idx: Int = extractInt(argv[0]),
        let entry: (scene: Scene, movie: Movie) = ctx.movieEntry(at: idx) else
  {
    if PyErr_Occurred() == nil { _ = pySetError(PyExc_IndexError, "Structure index out of range") }
    return nil
  }
  entry.scene.selectedMovies.remove(entry.movie)
  entry.scene.movies.removeAll(where: { $0 === entry.movie })
  if entry.scene.selectedMovie === entry.movie
  {
    entry.scene.selectedMovie = entry.scene.movies.first
  }
  ctx.markDirty(.atomGeometry)
  ctx.flushIfNotBatched()
  return pyNone()
}

private let pyGetStructureInfo: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 1, maxCount: 2),
        let idx: Int = extractInt(argv[0]) else { return nil }
  let frame: Int = argv.count >= 2 ? (extractInt(argv[1]) ?? -1) : -1
  guard let structure: Structure = requireStructure(ctx, index: idx, frame: frame) else { return nil }
  guard let dict: PyObjPtr = __PyDict_New() else { return nil }
  pyDictSet(dict, "index", pyInt(idx))
  pyDictSet(dict, "name", pyString(structure.displayName))
  pyDictSet(dict, "type", pyString(structureTypeName(structure)))
  pyDictSet(dict, "num_atoms", pyInt(structure.atomTreeController.flattenedLeafNodes().count))
  pyDictSet(dict, "num_bonds", pyInt(structure.bondSetController.arrangedObjects.count))
  pyDictSet(dict, "visible", pyBool(structure.isVisible))
  pyDictSet(dict, "draw_atoms", pyBool(structure.drawAtoms))
  pyDictSet(dict, "draw_bonds", pyBool(structure.drawBonds))
  pyDictSet(dict, "draw_ribbon", pyBool(structure.ribbonAppearanceEditor?.drawRibbon ?? false))
  pyDictSet(dict, "has_ribbon", pyBool(structure.ribbonAppearanceEditor != nil))
  pyDictSet(dict, "draw_polyhedra", pyBool(structure.drawPolyhedra))
  pyDictSet(dict, "polyhedra_opacity", pyDouble(structure.polyhedraOpacity))
  pyDictSet(dict, "polyhedra_clip", pyBool(structure.polyhedraClipToUnitCell))
  pyDictSet(dict, "polyhedra_edge_strength", pyDouble(structure.polyhedraEdgeStrength))
  pyDictSet(dict, "material_type", pyString("\(structure.chemicalMaterialType)"))
  pyDictSet(dict, "draw_unit_cell", pyBool(structure.drawUnitCell))
  pyDictSet(dict, "atom_scale", pyDouble(structure.atomScaleFactor))
  pyDictSet(dict, "bond_scale", pyDouble(structure.bondScaleFactor))
  pyDictSet(dict, "ribbon_scale", pyDouble(structure.ribbonAppearanceEditor?.ribbonScaleFactor ?? 1.0))
  pyDictSet(dict, "style", pyString(representationStyleName(structure.atomRepresentationStyle)))
  pyDictSet(dict, "representation", pyString(representationTypeName(structure.atomRepresentationType)))
  pyDictSet(dict, "is_periodic", pyBool(structure.periodicDomain != nil))
  pyDictSet(dict, "is_fractional", pyBool(structure.isFractional))
  return dict
}

private let pySetStructureProp: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 3, maxCount: 4),
        let idx: Int = extractInt(argv[0]),
        let prop: String = extractString(argv[1]) else { return nil }
  let valObj: PyObjPtr = argv[2]
  let forceAll: Bool = argv.count >= 4 ? (extractBool(argv[3]) ?? false) : false
  guard let targets: [(structure: Structure, isCurrentFrame: Bool)] = ctx.targetStructures(at: idx, frame: -1, forceAllFrames: forceAll) else
  {
    return pySetError(PyExc_IndexError, "Structure index \(idx) out of range")
  }
  let colorSets: SKColorSets = (ctx.windowController?.document as? iRASPADocument)?.colorSets ?? SKColorSets()

  for target in targets
  {
    let structure: Structure = target.structure
    let isCurrent: Bool = target.isCurrentFrame
    switch prop
    {
    case "name":
      guard let s: String = extractString(valObj) else { return pySetError(PyExc_TypeError, "name must be a string") }
      structure.displayName = s
      ctx.markDirty(.appearance, structure: structure, isCurrentFrame: isCurrent)
    case "visible":
      guard let b: Bool = extractBool(valObj) else { return pySetError(PyExc_TypeError, "visible must be a bool") }
      structure.isVisible = b
      ctx.markDirty(.visibility, structure: structure, isCurrentFrame: isCurrent)
    case "draw_atoms":
      guard let b: Bool = extractBool(valObj) else { return pySetError(PyExc_TypeError, "draw_atoms must be a bool") }
      structure.drawAtoms = b
      ctx.markDirty(.appearance, structure: structure, isCurrentFrame: isCurrent)
    case "draw_bonds":
      guard let b: Bool = extractBool(valObj) else { return pySetError(PyExc_TypeError, "draw_bonds must be a bool") }
      structure.drawBonds = b
      ctx.markDirty(.appearance, structure: structure, isCurrentFrame: isCurrent)
    case "draw_ribbon":
      guard let b: Bool = extractBool(valObj) else { return pySetError(PyExc_TypeError, "draw_ribbon must be a bool") }
      guard let ribbon: RibbonAppearanceEditor = structure.ribbonAppearanceEditor else
      {
        return pySetError(PyExc_ValueError, "Structure '\(structure.displayName)' does not support ribbons")
      }
      ribbon.drawRibbon = b
      ctx.markDirty(.appearance, structure: structure, rebuildRibbon: true, isCurrentFrame: isCurrent)
    case "draw_unit_cell":
      guard let b: Bool = extractBool(valObj) else { return pySetError(PyExc_TypeError, "draw_unit_cell must be a bool") }
      structure.drawUnitCell = b
      ctx.markDirty(.appearance, structure: structure, isCurrentFrame: isCurrent)
    case "draw_polyhedra":
      guard let b: Bool = extractBool(valObj) else { return pySetError(PyExc_TypeError, "draw_polyhedra must be a bool") }
      structure.drawPolyhedra = b
      if b && (structure.polyhedraDrawRanges.isEmpty || !structure.polyhedraMatchesCurrentCellTransform)
      {
        ensurePolyhedraMeshBuilt(for: structure)
      }
      ctx.renderTabController?.reloadPolyhedraData()
      ctx.markDirty(.appearance, structure: structure, isCurrentFrame: isCurrent)
    case "polyhedra_opacity":
      guard let v: Double = extractDouble(valObj) else { return pySetError(PyExc_TypeError, "polyhedra_opacity must be a number") }
      structure.polyhedraOpacity = max(0.0, min(1.0, v))
      ctx.renderTabController?.reloadPolyhedraData()
      ctx.markDirty(.appearance, structure: structure, isCurrentFrame: isCurrent)
    case "polyhedra_clip":
      guard let b: Bool = extractBool(valObj) else { return pySetError(PyExc_TypeError, "polyhedra_clip must be a bool") }
      structure.polyhedraClipToUnitCell = b
      ctx.renderTabController?.reloadPolyhedraData()
      ctx.markDirty(.appearance, structure: structure, isCurrentFrame: isCurrent)
    case "polyhedra_edge_strength":
      guard let v: Double = extractDouble(valObj) else { return pySetError(PyExc_TypeError, "polyhedra_edge_strength must be a number") }
      structure.polyhedraEdgeStrength = max(0.0, min(1.0, v))
      ctx.renderTabController?.reloadPolyhedraData()
      ctx.markDirty(.appearance, structure: structure, isCurrentFrame: isCurrent)
    case "atom_scale":
      guard let v: Double = extractDouble(valObj) else { return pySetError(PyExc_TypeError, "atom_scale must be a number") }
      structure.atomScaleFactor = max(0.05, v)
      ctx.markDirty(.appearance, structure: structure, isCurrentFrame: isCurrent)
    case "bond_scale":
      guard let v: Double = extractDouble(valObj) else { return pySetError(PyExc_TypeError, "bond_scale must be a number") }
      structure.bondScaleFactor = max(0.05, v)
      ctx.markDirty(.appearance, structure: structure, isCurrentFrame: isCurrent)
    case "ribbon_scale":
      guard let v: Double = extractDouble(valObj) else { return pySetError(PyExc_TypeError, "ribbon_scale must be a number") }
      guard let ribbon: RibbonAppearanceEditor = structure.ribbonAppearanceEditor else
      {
        return pySetError(PyExc_ValueError, "Structure '\(structure.displayName)' does not support ribbons")
      }
      ribbon.ribbonScaleFactor = max(0.05, v)
      ctx.markDirty(.appearance, structure: structure, rebuildRibbon: true, isCurrentFrame: isCurrent)
    case "style":
      guard let name: String = extractString(valObj),
            let style: Structure.RepresentationStyle = parseRepresentationStyle(name) else
      {
        return pySetError(PyExc_ValueError, "style must be one of: default, fancy, qutemol, licorice, objects")
      }
      structure.setRepresentationStyle(style: style, colorSets: colorSets)
      ctx.markDirty(.appearance, structure: structure, rebuildRibbon: structure.ribbonAppearanceEditor != nil, isCurrentFrame: isCurrent)
    case "representation":
      guard let name: String = extractString(valObj),
            let rep: Structure.RepresentationType = parseRepresentationType(name) else
      {
        return pySetError(PyExc_ValueError, "representation must be one of: sticks_and_balls, vdw, unity, forcefield")
      }
      structure.setRepresentationType(type: rep)
      ctx.markDirty(.appearance, structure: structure, isCurrentFrame: isCurrent)
    default:
      return pySetError(PyExc_AttributeError, "Unknown structure property '\(prop)'")
    }
  }

  ctx.flushIfNotBatched()
  return pyNone()
}

private let pyGetCellInfo: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 1, maxCount: 2),
        let idx: Int = extractInt(argv[0]) else { return nil }
  let frame: Int = argv.count >= 2 ? (extractInt(argv[1]) ?? -1) : -1
  guard let structure: Structure = requireStructure(ctx, index: idx, frame: frame) else { return nil }
  guard let dict: PyObjPtr = __PyDict_New() else { return nil }
  let cell: SKCell = structure.cell
  let u: double3x3 = cell.unitCell
  pyDictSet(dict, "a", pyDouble(cell.a))
  pyDictSet(dict, "b", pyDouble(cell.b))
  pyDictSet(dict, "c", pyDouble(cell.c))
  pyDictSet(dict, "alpha", pyDouble(cell.alpha * 180.0 / Double.pi))
  pyDictSet(dict, "beta", pyDouble(cell.beta * 180.0 / Double.pi))
  pyDictSet(dict, "gamma", pyDouble(cell.gamma * 180.0 / Double.pi))
  pyDictSet(dict, "volume", pyDouble(cell.volume))
  pyDictSet(dict, "is_periodic", pyBool(structure.periodicDomain != nil))
  pyDictSet(dict, "is_fractional", pyBool(structure.isFractional))
  if let vectors: PyObjPtr = __PyTuple_New(3),
     let va: PyObjPtr = pyTuple3(u[0].x, u[0].y, u[0].z),
     let vb: PyObjPtr = pyTuple3(u[1].x, u[1].y, u[1].z),
     let vc: PyObjPtr = pyTuple3(u[2].x, u[2].y, u[2].z)
  {
    __PyTuple_SetItem(vectors, 0, va)
    __PyTuple_SetItem(vectors, 1, vb)
    __PyTuple_SetItem(vectors, 2, vc)
    pyDictSet(dict, "vectors", vectors)
  }
  return dict
}

private let pyRecomputeBonds: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 1, maxCount: 2),
        let idx: Int = extractInt(argv[0]) else { return nil }
  let forceAll: Bool = argv.count >= 2 ? (extractBool(argv[1]) ?? false) : false
  guard let targets: [(structure: Structure, isCurrentFrame: Bool)] = ctx.targetStructures(at: idx, frame: -1, forceAllFrames: forceAll) else
  {
    return pySetError(PyExc_IndexError, "Structure index \(idx) out of range")
  }
  var currentCount: Int = 0
  for target in targets
  {
    target.structure.reComputeBonds()
    if target.isCurrentFrame { currentCount = target.structure.bondSetController.arrangedObjects.count }
    ctx.markDirty(.atomGeometry, structure: target.structure, isCurrentFrame: target.isCurrentFrame)
  }
  ctx.flushIfNotBatched()
  return pyInt(currentCount)
}

private let pyRebuildRibbon: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 1, maxCount: 2),
        let idx: Int = extractInt(argv[0]) else { return nil }
  let forceAll: Bool = argv.count >= 2 ? (extractBool(argv[1]) ?? false) : false
  guard let targets: [(structure: Structure, isCurrentFrame: Bool)] = ctx.targetStructures(at: idx, frame: -1, forceAllFrames: forceAll) else
  {
    return pySetError(PyExc_IndexError, "Structure index \(idx) out of range")
  }
  for target in targets
  {
    if target.isCurrentFrame
    {
      target.structure.rebuildRibbonMesh()
      ctx.markDirty(.appearance, structure: target.structure, isCurrentFrame: true)
    }
    else
    {
      ctx.markDirty(.appearance, structure: target.structure, rebuildRibbon: true, isCurrentFrame: false)
    }
  }
  ctx.flushIfNotBatched()
  return pyNone()
}

private let pySelectAtoms: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 2, maxCount: 3),
        let idx: Int = extractInt(argv[0]),
        let query: String = extractString(argv[1]) else { return nil }
  let frame: Int = argv.count >= 3 ? (extractInt(argv[2]) ?? -1) : -1
  guard let structure: Structure = requireStructure(ctx, index: idx, frame: frame) else { return nil }
  var evaluator: AtomSelectionEvaluator = AtomSelectionEvaluator(structure: structure)
  do
  {
    let indices: [Int] = try evaluator.evaluate(query)
    guard let list: PyObjPtr = PyList_New(indices.count) else { return nil }
    for (i, atomIdx) in indices.enumerated()
    {
      if let item: PyObjPtr = pyInt(atomIdx)
      {
        __PyList_SetItem(list, i, item)
      }
    }
    return list
  }
  catch AtomSelectionEvaluator.EvalError.syntax(let message)
  {
    return pySetError(PyExc_ValueError, message)
  }
  catch
  {
    return pySetError(PyExc_RuntimeError, "\(error)")
  }
}

private let pyGetAtomAttr: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 3, maxCount: 4),
        let idx: Int = extractInt(argv[0]),
        let indices: [Int] = extractIntArray(argv[1]),
        let attr: String = extractString(argv[2]) else { return nil }
  let frame: Int = argv.count >= 4 ? (extractInt(argv[3]) ?? -1) : -1
  guard let structure: Structure = requireStructure(ctx, index: idx, frame: frame) else { return nil }

  let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
  let atomCount: Int = leaves.count
  var selectedSet: Set<ObjectIdentifier>? = nil
  if attr == "selected"
  {
    var s: Set<ObjectIdentifier> = []
    for node in structure.atomTreeController.selectedTreeNodes
    {
      for leaf in node.flattenedLeafNodes() { s.insert(ObjectIdentifier(leaf)) }
    }
    selectedSet = s
  }

  var numbondsCache: [Int]? = nil
  if attr == "numbonds"
  {
    var map: [ObjectIdentifier: Int] = [:]
    for (i, l) in leaves.enumerated() { map[ObjectIdentifier(l.representedObject)] = i }
    var counts: [Int] = Array(repeating: 0, count: atomCount)
    for bond in structure.bondSetController.arrangedObjects
    {
      if let a: Int = map[ObjectIdentifier(bond.atom1)], let b: Int = map[ObjectIdentifier(bond.atom2)], a != b
      {
        counts[a] += 1
        counts[b] += 1
      }
    }
    numbondsCache = counts
  }

  var dihedralsCache: (phi: [Double], psi: [Double])? = nil
  if attr == "phi" || attr == "psi"
  {
    let atoms: [SKAsymmetricAtom] = leaves.map { $0.representedObject }
    let positions: [SIMD3<Double>] = atoms.map { cartesianPosition(of: $0, in: structure) }
    dihedralsCache = computeBackboneDihedrals(atoms: atoms, positions: positions)
  }

  guard let list: PyObjPtr = PyList_New(indices.count) else { return nil }
  for (outIdx, atomIdx) in indices.enumerated()
  {
    guard atomIdx >= 0 && atomIdx < atomCount else
    {
      __Py_DecRef(list)
      return pySetError(PyExc_IndexError, "Atom index \(atomIdx) out of range (0..<\(atomCount))")
    }
    let leaf: SKAtomTreeNode = leaves[atomIdx]
    let atom: SKAsymmetricAtom = leaf.representedObject
    let item: PyObjPtr?
    switch attr
    {
    case "pos", "xyz":
      let p: SIMD3<Double> = cartesianPosition(of: atom, in: structure)
      item = pyTuple3(p.x, p.y, p.z)
    case "x":
      item = pyDouble(cartesianPosition(of: atom, in: structure).x)
    case "y":
      item = pyDouble(cartesianPosition(of: atom, in: structure).y)
    case "z":
      item = pyDouble(cartesianPosition(of: atom, in: structure).z)
    case "name":
      item = pyString(atom.displayName)
    case "type":
      item = pyString(atom.uniqueForceFieldName)
    case "element", "symbol":
      item = pyString(elementSymbol(for: atom.elementIdentifier))
    case "atomic_number", "atomicnumber":
      item = pyInt(atom.elementIdentifier)
    case "resname":
      item = pyString(atom.residueName)
    case "resid", "resseq":
      item = pyInt(atom.residueSequenceNumber)
    case "chain":
      item = pyString(String(atom.chainIdentifier).trimmingCharacters(in: .whitespaces))
    case "segname":
      item = pyString(atom.segmentIdentifier)
    case "altloc":
      item = pyString(String(atom.alternateLocationIndicator).trimmingCharacters(in: .whitespaces))
    case "insertion":
      item = pyString(String(atom.codeForInsertionOfResidues).trimmingCharacters(in: .whitespaces))
    case "serial":
      item = pyInt(atom.serialNumber)
    case "index":
      item = pyInt(atomIdx)
    case "charge":
      item = pyDouble(atom.charge)
    case "occupancy":
      item = pyDouble(atom.occupancy)
    case "bfactor", "beta":
      item = pyDouble(atom.temperaturefactor)
    case "radius":
      item = pyDouble(atom.drawRadius)
    case "mass":
      item = pyDouble(elementMass(for: atom.elementIdentifier))
    case "numbonds":
      item = pyInt(numbondsCache?[atomIdx] ?? 0)
    case "phi":
      item = pyDouble(dihedralsCache?.phi[atomIdx] ?? 0.0)
    case "psi":
      item = pyDouble(dihedralsCache?.psi[atomIdx] ?? 0.0)
    case "color":
      item = nsColorToTuple(atom.color)
    case "ribbon_color":
      if let residueNode: SKAtomTreeNode = enclosingResidueGroupNode(for: leaf),
         let overrideColor: NSColor = residueNode.representedObject.colorOverride
      {
        item = nsColorToTuple(overrideColor)
      }
      else
      {
        item = pyNone()
      }
    case "visible":
      item = pyBool(atom.isVisible && atom.isVisibleEnabled)
    case "ribbon_visible":
      if let residueNode: SKAtomTreeNode = enclosingResidueGroupNode(for: leaf)
      {
        item = pyBool(residueNode.representedObject.isRibbonVisible)
      }
      else
      {
        item = pyBool(false)
      }
    case "selected":
      item = pyBool(selectedSet?.contains(ObjectIdentifier(leaf)) ?? false)
    case "backbone":
      item = pyBool(atom.backBoneAtom)
    case "ligand":
      item = pyBool(atom.ligandAtom)
    case "solvent":
      item = pyBool(atom.solvent)
    case "style":
      item = pyString(groupStyleName(leaf.effectiveStyleOverride.style))
    case "style_override":
      item = pyString(groupStyleName(leaf.styleOverride))
    case "style_scale":
      item = pyDouble(leaf.effectiveStyleOverride.scale)
    case "group":
      item = pyString(ancestorGroupNames(of: leaf).last ?? "")
    case "group_path":
      item = pyString(ancestorGroupNames(of: leaf).joined(separator: "/"))
    default:
      __Py_DecRef(list)
      return pySetError(PyExc_AttributeError, "Unknown atom attribute '\(attr)'")
    }
    guard let resolved: PyObjPtr = item else
    {
      __Py_DecRef(list)
      return nil
    }
    __PyList_SetItem(list, outIdx, resolved)
  }
  return list
}

private func enclosingResidueGroupNode(for leaf: SKAtomTreeNode) -> SKAtomTreeNode?
{
  var cur: SKAtomTreeNode? = leaf.parentNode
  while let node: SKAtomTreeNode = cur
  {
    if node.groupKind == .residue
    {
      return node
    }
    cur = node.parentNode
  }
  return nil
}

private let pySetAtomAttr: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 5, maxCount: 7),
        let idx: Int = extractInt(argv[0]),
        let indices: [Int] = extractIntArray(argv[1]),
        let attr: String = extractString(argv[2]),
        let isList: Bool = extractBool(argv[4]) else { return nil }
  let frame: Int = argv.count >= 6 ? (extractInt(argv[5]) ?? -1) : -1
  let query: String? = (argv.count >= 7 && !pyIsNone(argv[6])) ? extractString(argv[6]) : nil
  guard let targets: [(structure: Structure, isCurrentFrame: Bool)] = ctx.targetStructures(at: idx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Structure index \(idx) (frame \(frame)) out of range")
  }

  let valueObj: PyObjPtr = argv[3]
  let colorSets: SKColorSets = (ctx.windowController?.document as? iRASPADocument)?.colorSets ?? SKColorSets()
  let isMultiFrame: Bool = targets.count > 1 || frame == -2 || (frame == -1 && ctx.isAllFramesActive)

  for target in targets
  {
    let structure: Structure = target.structure
    let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    let atomCount: Int = leaves.count
    let frameIndices: [Int]
    do
    {
      frameIndices = try resolveIndicesForTarget(structure: structure, fallbackIndices: indices, query: query, isMultiFrame: isMultiFrame)
    }
    catch AtomSelectionEvaluator.EvalError.syntax(let msg)
    {
      return pySetError(PyExc_ValueError, msg)
    }
    catch
    {
      return pySetError(PyExc_RuntimeError, "\(error)")
    }

    if isList
    {
      let seqLen: Int = PySequence_Size(valueObj)
      if seqLen != frameIndices.count
      {
        return pySetError(PyExc_ValueError, "Expected \(frameIndices.count) values for '\(attr)', got \(seqLen)")
      }
    }

    let activeColorSet: SKColorSet? = colorSets[structure.atomColorSchemeIdentifier]
    var dirtyFlags: PythonDirtyFlags = []
    var selectionChanged: Bool = false
    var needsRibbonRebuild: Bool = false

    for (seqIdx, atomIdx) in frameIndices.enumerated()
    {
      guard atomIdx >= 0 && atomIdx < atomCount else
      {
        return pySetError(PyExc_IndexError, "Atom index \(atomIdx) out of range (0..<\(atomCount))")
      }
      let leaf: SKAtomTreeNode = leaves[atomIdx]
      let atom: SKAsymmetricAtom = leaf.representedObject
      let currentVal: PyObjPtr
      var needsDecRef: Bool = false
      if isList
      {
        guard let item: PyObjPtr = PySequence_GetItem(valueObj, seqIdx) else { return nil }
        currentVal = item
        needsDecRef = true
      }
      else
      {
        currentVal = valueObj
      }
      defer { if needsDecRef { __Py_DecRef(currentVal) } }

      switch attr
      {
      case "pos", "xyz":
        guard let v: SIMD3<Double> = extractVec3(currentVal) else
        {
          return pySetError(PyExc_TypeError, "pos must be a 3-tuple/list of numbers")
        }
        setCartesianPosition(v, on: atom, in: structure)
        dirtyFlags.insert(.atomGeometry)
      case "x", "y", "z":
        guard let v: Double = extractDouble(currentVal) else
        {
          return pySetError(PyExc_TypeError, "\(attr) must be a number")
        }
        var p: SIMD3<Double> = cartesianPosition(of: atom, in: structure)
        if attr == "x" { p.x = v }
        else if attr == "y" { p.y = v }
        else { p.z = v }
        setCartesianPosition(p, on: atom, in: structure)
        dirtyFlags.insert(.atomGeometry)
      case "name":
        guard let s: String = extractString(currentVal) else { return pySetError(PyExc_TypeError, "name must be a string") }
        atom.displayName = s
        dirtyFlags.insert(.appearance)
      case "type":
        guard let s: String = extractString(currentVal) else { return pySetError(PyExc_TypeError, "type must be a string") }
        atom.uniqueForceFieldName = s
        dirtyFlags.insert(.appearance)
      case "element", "symbol":
        guard let s: String = extractString(currentVal), let z: Int = atomicNumber(forSymbol: s) else
        {
          return pySetError(PyExc_ValueError, "Unknown chemical element symbol")
        }
        atom.elementIdentifier = z
        if atom.colorOverride == nil, let schemeColor: NSColor = activeColorSet?[elementSymbol(for: z)]
        {
          atom.color = schemeColor
        }
        dirtyFlags.insert(.atomGeometry)
      case "atomic_number", "atomicnumber":
        guard let z: Int = extractInt(currentVal), z >= 0 && z < PredefinedElements.sharedInstance.elementSet.count else
        {
          return pySetError(PyExc_ValueError, "Invalid atomic number")
        }
        atom.elementIdentifier = z
        dirtyFlags.insert(.atomGeometry)
      case "resname":
        guard let s: String = extractString(currentVal) else { return pySetError(PyExc_TypeError, "resname must be a string") }
        atom.residueName = s
        dirtyFlags.insert(.appearance)
      case "resid", "resseq":
        guard let r: Int = extractInt(currentVal) else { return pySetError(PyExc_TypeError, "resid must be an int") }
        atom.residueSequenceNumber = r
        dirtyFlags.insert(.appearance)
      case "chain":
        guard let s: String = extractString(currentVal) else { return pySetError(PyExc_TypeError, "chain must be a string") }
        atom.chainIdentifier = s.first ?? " "
        dirtyFlags.insert(.appearance)
      case "segname":
        guard let s: String = extractString(currentVal) else { return pySetError(PyExc_TypeError, "segname must be a string") }
        atom.segmentIdentifier = s
        dirtyFlags.insert(.appearance)
      case "charge":
        guard let v: Double = extractDouble(currentVal) else { return pySetError(PyExc_TypeError, "charge must be a number") }
        atom.charge = v
        dirtyFlags.insert(.appearance)
      case "occupancy":
        guard let v: Double = extractDouble(currentVal) else { return pySetError(PyExc_TypeError, "occupancy must be a number") }
        atom.occupancy = v
        dirtyFlags.insert(.atomGeometry)
      case "bfactor", "beta":
        guard let v: Double = extractDouble(currentVal) else { return pySetError(PyExc_TypeError, "bfactor must be a number") }
        atom.temperaturefactor = v
        dirtyFlags.insert(.appearance)
      case "radius":
        guard let v: Double = extractDouble(currentVal) else { return pySetError(PyExc_TypeError, "radius must be a number") }
        atom.drawRadius = max(0.01, v)
        dirtyFlags.insert(.atomGeometry)
      case "color":
        if pyIsNone(currentVal)
        {
          atom.colorOverride = nil
          let sym: String = elementSymbol(for: atom.elementIdentifier)
          if let schemeColor: NSColor = activeColorSet?[sym]
          {
            atom.color = schemeColor
          }
        }
        else if let c: NSColor = extractColor(currentVal)
        {
          atom.color = c
          atom.colorOverride = c
        }
        else
        {
          return pySetError(PyExc_ValueError, "color must be a color name, '#RRGGBB', (r, g, b[, a]), or None")
        }
        dirtyFlags.insert(.appearance)
      case "ribbon_color":
        if pyIsNone(currentVal)
        {
          if let residueNode: SKAtomTreeNode = enclosingResidueGroupNode(for: leaf)
          {
            residueNode.representedObject.colorOverride = nil
            needsRibbonRebuild = true
            dirtyFlags.insert(.appearance)
          }
        }
        else if let c: NSColor = extractColor(currentVal)
        {
          if let residueNode: SKAtomTreeNode = enclosingResidueGroupNode(for: leaf)
          {
            residueNode.representedObject.colorOverride = c
            residueNode.representedObject.color = c
            needsRibbonRebuild = true
            dirtyFlags.insert(.appearance)
          }
        }
        else
        {
          return pySetError(PyExc_ValueError, "ribbon_color must be a color name, '#RRGGBB', (r, g, b[, a]), or None")
        }
      case "visible":
        guard let b: Bool = extractBool(currentVal) else { return pySetError(PyExc_TypeError, "visible must be a bool") }
        atom.isVisible = b
        dirtyFlags.insert(.visibility)
      case "ribbon_visible":
        guard let b: Bool = extractBool(currentVal) else { return pySetError(PyExc_TypeError, "ribbon_visible must be a bool") }
        if let residueNode: SKAtomTreeNode = enclosingResidueGroupNode(for: leaf)
        {
          residueNode.representedObject.isRibbonVisible = b
          needsRibbonRebuild = true
          dirtyFlags.insert(.visibility)
          dirtyFlags.insert(.appearance)
        }
      case "style":
        if pyIsNone(currentVal)
        {
          leaf.styleOverride = .inherit
        }
        else if let s: String = extractString(currentVal), let parsed: SKAtomGroupStyleOverride = parseGroupStyle(s)
        {
          leaf.styleOverride = parsed
        }
        else
        {
          return pySetError(PyExc_ValueError, "style must be 'inherit', 'ball_and_stick', 'licorice', 'space_filling' ('vdw'), 'wireframe', 'balls_only', 'forcefield', or None")
        }
        ctx.dirtyNonCurrentAOStructures[ObjectIdentifier(structure)] = structure
        dirtyFlags.insert(.appearance)
        dirtyFlags.insert(.visibility)
      case "style_scale":
        guard let v: Double = extractDouble(currentVal), v > 0.0 else
        {
          return pySetError(PyExc_ValueError, "style_scale must be a positive number")
        }
        leaf.styleScaleFactor = v
        ctx.dirtyNonCurrentAOStructures[ObjectIdentifier(structure)] = structure
        dirtyFlags.insert(.appearance)
      case "selected":
        guard let b: Bool = extractBool(currentVal) else { return pySetError(PyExc_TypeError, "selected must be a bool") }
        if b
        {
          structure.atomTreeController.selectedTreeNodes.insert(leaf)
        }
        else
        {
          structure.atomTreeController.selectedTreeNodes.remove(leaf)
        }
        selectionChanged = true
        dirtyFlags.insert(.selection)
      default:
        return pySetError(PyExc_AttributeError, "Cannot set atom attribute '\(attr)'")
      }
    }

    if selectionChanged
    {
      structure.atomTreeController.tag()
    }
    if !dirtyFlags.isEmpty
    {
      ctx.markDirty(dirtyFlags, structure: structure, rebuildRibbon: needsRibbonRebuild, isCurrentFrame: target.isCurrentFrame)
    }
  }

  ctx.flushIfNotBatched()
  return pyNone()
}

private let pyMoveAtomsBy: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 5, maxCount: 7),
        let idx: Int = extractInt(argv[0]),
        let indices: [Int] = extractIntArray(argv[1]),
        let dx: Double = extractDouble(argv[2]),
        let dy: Double = extractDouble(argv[3]),
        let dz: Double = extractDouble(argv[4]) else { return nil }
  let frame: Int = argv.count >= 6 ? (extractInt(argv[5]) ?? -1) : -1
  let query: String? = (argv.count >= 7 && !pyIsNone(argv[6])) ? extractString(argv[6]) : nil
  guard let targets: [(structure: Structure, isCurrentFrame: Bool)] = ctx.targetStructures(at: idx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Structure index \(idx) (frame \(frame)) out of range")
  }

  let delta: SIMD3<Double> = SIMD3<Double>(dx, dy, dz)
  let isMultiFrame: Bool = targets.count > 1 || frame == -2 || (frame == -1 && ctx.isAllFramesActive)
  for target in targets
  {
    let structure: Structure = target.structure
    let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    let atomCount: Int = leaves.count
    let frameIndices: [Int]
    do
    {
      frameIndices = try resolveIndicesForTarget(structure: structure, fallbackIndices: indices, query: query, isMultiFrame: isMultiFrame)
    }
    catch AtomSelectionEvaluator.EvalError.syntax(let msg) { return pySetError(PyExc_ValueError, msg) }
    catch { return pySetError(PyExc_RuntimeError, "\(error)") }

    for atomIdx in frameIndices
    {
      guard atomIdx >= 0 && atomIdx < atomCount else
      {
        return pySetError(PyExc_IndexError, "Atom index \(atomIdx) out of range")
      }
      let atom: SKAsymmetricAtom = leaves[atomIdx].representedObject
      let newPos: SIMD3<Double> = cartesianPosition(of: atom, in: structure) + delta
      setCartesianPosition(newPos, on: atom, in: structure)
    }
    ctx.markDirty(.atomGeometry, structure: structure, isCurrentFrame: target.isCurrentFrame)
  }
  ctx.flushIfNotBatched()
  return pyNone()
}

private let pyMoveAtomsMat4: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 3, maxCount: 5),
        let idx: Int = extractInt(argv[0]),
        let indices: [Int] = extractIntArray(argv[1]),
        let mat: [Double] = extractDoubleArray(argv[2]) else { return nil }
  guard mat.count == 16 else
  {
    return pySetError(PyExc_ValueError, "Transformation matrix must have 16 elements (4x4 row-major)")
  }
  let frame: Int = argv.count >= 4 ? (extractInt(argv[3]) ?? -1) : -1
  let query: String? = (argv.count >= 5 && !pyIsNone(argv[4])) ? extractString(argv[4]) : nil
  guard let targets: [(structure: Structure, isCurrentFrame: Bool)] = ctx.targetStructures(at: idx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Structure index \(idx) (frame \(frame)) out of range")
  }

  let isMultiFrame: Bool = targets.count > 1 || frame == -2 || (frame == -1 && ctx.isAllFramesActive)
  for target in targets
  {
    let structure: Structure = target.structure
    let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    let atomCount: Int = leaves.count
    let frameIndices: [Int]
    do
    {
      frameIndices = try resolveIndicesForTarget(structure: structure, fallbackIndices: indices, query: query, isMultiFrame: isMultiFrame)
    }
    catch AtomSelectionEvaluator.EvalError.syntax(let msg) { return pySetError(PyExc_ValueError, msg) }
    catch { return pySetError(PyExc_RuntimeError, "\(error)") }

    for atomIdx in frameIndices
    {
      guard atomIdx >= 0 && atomIdx < atomCount else
      {
        return pySetError(PyExc_IndexError, "Atom index \(atomIdx) out of range")
      }
      let atom: SKAsymmetricAtom = leaves[atomIdx].representedObject
      let p: SIMD3<Double> = cartesianPosition(of: atom, in: structure)
      let nx: Double = mat[0] * p.x + mat[1] * p.y + mat[2] * p.z + mat[3]
      let ny: Double = mat[4] * p.x + mat[5] * p.y + mat[6] * p.z + mat[7]
      let nz: Double = mat[8] * p.x + mat[9] * p.y + mat[10] * p.z + mat[11]
      setCartesianPosition(SIMD3<Double>(nx, ny, nz), on: atom, in: structure)
    }
    ctx.markDirty(.atomGeometry, structure: structure, isCurrentFrame: target.isCurrentFrame)
  }
  ctx.flushIfNotBatched()
  return pyNone()
}

private let pyRotateAtoms: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 9, maxCount: 11),
        let idx: Int = extractInt(argv[0]),
        let indices: [Int] = extractIntArray(argv[1]),
        let angleDeg: Double = extractDouble(argv[2]),
        let ax: Double = extractDouble(argv[3]),
        let ay: Double = extractDouble(argv[4]),
        let az: Double = extractDouble(argv[5]),
        let cx: Double = extractDouble(argv[6]),
        let cy: Double = extractDouble(argv[7]),
        let cz: Double = extractDouble(argv[8]) else { return nil }
  let frame: Int = argv.count >= 10 ? (extractInt(argv[9]) ?? -1) : -1
  let query: String? = (argv.count >= 11 && !pyIsNone(argv[10])) ? extractString(argv[10]) : nil
  guard let targets: [(structure: Structure, isCurrentFrame: Bool)] = ctx.targetStructures(at: idx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Structure index \(idx) (frame \(frame)) out of range")
  }

  let rawAxis: SIMD3<Double> = SIMD3<Double>(ax, ay, az)
  let axisLen: Double = simd_length(rawAxis)
  guard axisLen > 1e-12 else
  {
    return pySetError(PyExc_ValueError, "Rotation axis must be non-zero")
  }
  let quat: simd_quatd = simd_quatd(angle: angleDeg * Double.pi / 180.0, axis: rawAxis / axisLen)
  let center: SIMD3<Double> = SIMD3<Double>(cx, cy, cz)
  let isMultiFrame: Bool = targets.count > 1 || frame == -2 || (frame == -1 && ctx.isAllFramesActive)

  for target in targets
  {
    let structure: Structure = target.structure
    let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    let atomCount: Int = leaves.count
    let frameIndices: [Int]
    do
    {
      frameIndices = try resolveIndicesForTarget(structure: structure, fallbackIndices: indices, query: query, isMultiFrame: isMultiFrame)
    }
    catch AtomSelectionEvaluator.EvalError.syntax(let msg) { return pySetError(PyExc_ValueError, msg) }
    catch { return pySetError(PyExc_RuntimeError, "\(error)") }

    for atomIdx in frameIndices
    {
      guard atomIdx >= 0 && atomIdx < atomCount else
      {
        return pySetError(PyExc_IndexError, "Atom index \(atomIdx) out of range")
      }
      let atom: SKAsymmetricAtom = leaves[atomIdx].representedObject
      let rel: SIMD3<Double> = cartesianPosition(of: atom, in: structure) - center
      let rotated: SIMD3<Double> = quat.act(rel) + center
      setCartesianPosition(rotated, on: atom, in: structure)
    }
    ctx.markDirty(.atomGeometry, structure: structure, isCurrentFrame: target.isCurrentFrame)
  }
  ctx.flushIfNotBatched()
  return pyNone()
}

private let pyAtomCenter: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 3, maxCount: 4),
        let idx: Int = extractInt(argv[0]),
        let indices: [Int] = extractIntArray(argv[1]),
        let weighted: Bool = extractBool(argv[2]) else { return nil }
  let frame: Int = argv.count >= 4 ? (extractInt(argv[3]) ?? -1) : -1
  guard let structure: Structure = requireStructure(ctx, index: idx, frame: frame) else { return nil }

  let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
  let atomCount: Int = leaves.count
  guard !indices.isEmpty else
  {
    return pyTuple3(0.0, 0.0, 0.0)
  }
  var sum: SIMD3<Double> = SIMD3<Double>(0.0, 0.0, 0.0)
  var totalWeight: Double = 0.0
  for atomIdx in indices
  {
    guard atomIdx >= 0 && atomIdx < atomCount else
    {
      return pySetError(PyExc_IndexError, "Atom index \(atomIdx) out of range")
    }
    let atom: SKAsymmetricAtom = leaves[atomIdx].representedObject
    let w: Double = weighted ? max(elementMass(for: atom.elementIdentifier), 1e-6) : 1.0
    sum += cartesianPosition(of: atom, in: structure) * w
    totalWeight += w
  }
  let c: SIMD3<Double> = totalWeight > 0.0 ? sum / totalWeight : SIMD3<Double>(0.0, 0.0, 0.0)
  return pyTuple3(c.x, c.y, c.z)
}

private let pyAtomMinMax: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 2, maxCount: 3),
        let idx: Int = extractInt(argv[0]),
        let indices: [Int] = extractIntArray(argv[1]) else { return nil }
  let frame: Int = argv.count >= 3 ? (extractInt(argv[2]) ?? -1) : -1
  guard let structure: Structure = requireStructure(ctx, index: idx, frame: frame) else { return nil }

  let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
  let atomCount: Int = leaves.count
  guard !indices.isEmpty else
  {
    guard let outer: PyObjPtr = __PyTuple_New(2),
          let lo: PyObjPtr = pyTuple3(0.0, 0.0, 0.0),
          let hi: PyObjPtr = pyTuple3(0.0, 0.0, 0.0) else { return nil }
    __PyTuple_SetItem(outer, 0, lo)
    __PyTuple_SetItem(outer, 1, hi)
    return outer
  }
  var minV: SIMD3<Double> = SIMD3<Double>(Double.greatestFiniteMagnitude, Double.greatestFiniteMagnitude, Double.greatestFiniteMagnitude)
  var maxV: SIMD3<Double> = SIMD3<Double>(-Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude)
  for atomIdx in indices
  {
    guard atomIdx >= 0 && atomIdx < atomCount else
    {
      return pySetError(PyExc_IndexError, "Atom index \(atomIdx) out of range")
    }
    let p: SIMD3<Double> = cartesianPosition(of: leaves[atomIdx].representedObject, in: structure)
    minV = simd_min(minV, p)
    maxV = simd_max(maxV, p)
  }
  guard let outer: PyObjPtr = __PyTuple_New(2),
        let lo: PyObjPtr = pyTuple3(minV.x, minV.y, minV.z),
        let hi: PyObjPtr = pyTuple3(maxV.x, maxV.y, maxV.z) else { return nil }
  __PyTuple_SetItem(outer, 0, lo)
  __PyTuple_SetItem(outer, 1, hi)
  return outer
}

private let pyAtomRMSD: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 7),
        let idx1: Int = extractInt(argv[0]),
        let indices1: [Int] = extractIntArray(argv[1]),
        let frame1: Int = extractInt(argv[2]),
        let idx2: Int = extractInt(argv[3]),
        let indices2: [Int] = extractIntArray(argv[4]),
        let frame2: Int = extractInt(argv[5]),
        let weighted: Bool = extractBool(argv[6]),
        let s1: Structure = requireStructure(ctx, index: idx1, frame: frame1),
        let s2: Structure = requireStructure(ctx, index: idx2, frame: frame2) else { return nil }

  guard indices1.count == indices2.count else
  {
    return pySetError(PyExc_ValueError, "RMSD selections must have equal length (\(indices1.count) vs \(indices2.count))")
  }
  guard !indices1.isEmpty else { return pyDouble(0.0) }

  let leaves1: [SKAtomTreeNode] = s1.atomTreeController.flattenedLeafNodes()
  let leaves2: [SKAtomTreeNode] = s2.atomTreeController.flattenedLeafNodes()
  var sumSq: Double = 0.0
  var sumW: Double = 0.0
  for k in 0..<indices1.count
  {
    let i1: Int = indices1[k]
    let i2: Int = indices2[k]
    guard i1 >= 0 && i1 < leaves1.count && i2 >= 0 && i2 < leaves2.count else
    {
      return pySetError(PyExc_IndexError, "Atom index out of range in rmsd")
    }
    let a1: SKAsymmetricAtom = leaves1[i1].representedObject
    let a2: SKAsymmetricAtom = leaves2[i2].representedObject
    let w: Double = weighted ? max(elementMass(for: a1.elementIdentifier), 1e-6) : 1.0
    let diff: SIMD3<Double> = cartesianPosition(of: a1, in: s1) - cartesianPosition(of: a2, in: s2)
    sumSq += w * simd_length_squared(diff)
    sumW += w
  }
  return pyDouble(sumW > 0.0 ? sqrt(sumSq / sumW) : 0.0)
}

private let pyAtomFit: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 7),
        let idx1: Int = extractInt(argv[0]),
        let indices1: [Int] = extractIntArray(argv[1]),
        let frame1: Int = extractInt(argv[2]),
        let idx2: Int = extractInt(argv[3]),
        let indices2: [Int] = extractIntArray(argv[4]),
        let frame2: Int = extractInt(argv[5]),
        let weighted: Bool = extractBool(argv[6]),
        let s1: Structure = requireStructure(ctx, index: idx1, frame: frame1),
        let s2: Structure = requireStructure(ctx, index: idx2, frame: frame2) else { return nil }

  guard indices1.count == indices2.count else
  {
    return pySetError(PyExc_ValueError, "fit selections must have equal length (\(indices1.count) vs \(indices2.count))")
  }
  let leaves1: [SKAtomTreeNode] = s1.atomTreeController.flattenedLeafNodes()
  let leaves2: [SKAtomTreeNode] = s2.atomTreeController.flattenedLeafNodes()
  var mobile: [SIMD3<Double>] = []
  var reference: [SIMD3<Double>] = []
  var weights: [Double] = []
  mobile.reserveCapacity(indices1.count)
  reference.reserveCapacity(indices1.count)
  weights.reserveCapacity(indices1.count)

  for k in 0..<indices1.count
  {
    let i1: Int = indices1[k]
    let i2: Int = indices2[k]
    guard i1 >= 0 && i1 < leaves1.count && i2 >= 0 && i2 < leaves2.count else
    {
      return pySetError(PyExc_IndexError, "Atom index out of range in fit")
    }
    let a1: SKAsymmetricAtom = leaves1[i1].representedObject
    let a2: SKAsymmetricAtom = leaves2[i2].representedObject
    mobile.append(cartesianPosition(of: a1, in: s1))
    reference.append(cartesianPosition(of: a2, in: s2))
    weights.append(weighted ? max(elementMass(for: a1.elementIdentifier), 1e-6) : 1.0)
  }

  let mat: [Double] = computeKabschMatrix(mobile: mobile, reference: reference, weights: weights)
  guard let rows: PyObjPtr = __PyTuple_New(4) else { return nil }
  for r in 0..<4
  {
    guard let row: PyObjPtr = pyTuple4(mat[r * 4], mat[r * 4 + 1], mat[r * 4 + 2], mat[r * 4 + 3]) else
    {
      __Py_DecRef(rows)
      return nil
    }
    __PyTuple_SetItem(rows, r, row)
  }
  return rows
}

private let pyAtomContacts: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 7),
        let idx1: Int = extractInt(argv[0]),
        let indices1: [Int] = extractIntArray(argv[1]),
        let frame1: Int = extractInt(argv[2]),
        let idx2: Int = extractInt(argv[3]),
        let indices2: [Int] = extractIntArray(argv[4]),
        let frame2: Int = extractInt(argv[5]),
        let cutoff: Double = extractDouble(argv[6]),
        let s1: Structure = requireStructure(ctx, index: idx1, frame: frame1),
        let s2: Structure = requireStructure(ctx, index: idx2, frame: frame2) else { return nil }

  let leaves1: [SKAtomTreeNode] = s1.atomTreeController.flattenedLeafNodes()
  let leaves2: [SKAtomTreeNode] = s2.atomTreeController.flattenedLeafNodes()
  let sameStructure: Bool = (s1 === s2)
  let r2: Double = cutoff * cutoff
  let cellSize: Double = max(cutoff, 1.0)
  let invCell: Double = 1.0 / cellSize
  struct GridKey: Hashable
  {
    let x: Int
    let y: Int
    let z: Int
  }

  var grid: [GridKey: [(atomIndex: Int, pos: SIMD3<Double>)]] = [:]
  for i2 in indices2
  {
    guard i2 >= 0 && i2 < leaves2.count else
    {
      return pySetError(PyExc_IndexError, "Atom index \(i2) out of range in contacts")
    }
    let p: SIMD3<Double> = cartesianPosition(of: leaves2[i2].representedObject, in: s2)
    let key: GridKey = GridKey(x: Int(floor(p.x * invCell)), y: Int(floor(p.y * invCell)), z: Int(floor(p.z * invCell)))
    grid[key, default: []].append((atomIndex: i2, pos: p))
  }

  var pairs: [(Int, Int, Double)] = []
  for i1 in indices1
  {
    guard i1 >= 0 && i1 < leaves1.count else
    {
      return pySetError(PyExc_IndexError, "Atom index \(i1) out of range in contacts")
    }
    let p1: SIMD3<Double> = cartesianPosition(of: leaves1[i1].representedObject, in: s1)
    let gx: Int = Int(floor(p1.x * invCell))
    let gy: Int = Int(floor(p1.y * invCell))
    let gz: Int = Int(floor(p1.z * invCell))
    for dx in -1...1
    {
      for dy in -1...1
      {
        for dz in -1...1
        {
          guard let bucket = grid[GridKey(x: gx + dx, y: gy + dy, z: gz + dz)] else { continue }
          for item in bucket
          {
            if sameStructure && item.atomIndex <= i1 { continue }
            let d2: Double = simd_length_squared(p1 - item.pos)
            if d2 <= r2
            {
              pairs.append((i1, item.atomIndex, sqrt(d2)))
            }
          }
        }
      }
    }
  }

  guard let list: PyObjPtr = PyList_New(pairs.count) else { return nil }
  for (outIdx, pair) in pairs.enumerated()
  {
    guard let tup: PyObjPtr = __PyTuple_New(3),
          let a: PyObjPtr = pyInt(pair.0),
          let b: PyObjPtr = pyInt(pair.1),
          let d: PyObjPtr = pyDouble(pair.2) else
    {
      __Py_DecRef(list)
      return nil
    }
    __PyTuple_SetItem(tup, 0, a)
    __PyTuple_SetItem(tup, 1, b)
    __PyTuple_SetItem(tup, 2, d)
    __PyList_SetItem(list, outIdx, tup)
  }
  return list
}

private let pyAtomHBonds: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 8),
        let idx1: Int = extractInt(argv[0]),
        let indices1: [Int] = extractIntArray(argv[1]),
        let frame1: Int = extractInt(argv[2]),
        let idx2: Int = extractInt(argv[3]),
        let indices2: [Int] = extractIntArray(argv[4]),
        let frame2: Int = extractInt(argv[5]),
        let cutoff: Double = extractDouble(argv[6]),
        let maxAngleDeg: Double = extractDouble(argv[7]),
        let s1: Structure = requireStructure(ctx, index: idx1, frame: frame1),
        let s2: Structure = requireStructure(ctx, index: idx2, frame: frame2) else { return nil }

  let leaves1: [SKAtomTreeNode] = s1.atomTreeController.flattenedLeafNodes()
  let leaves2: [SKAtomTreeNode] = s2.atomTreeController.flattenedLeafNodes()
  let atoms1: [SKAsymmetricAtom] = leaves1.map { $0.representedObject }
  let atoms2: [SKAsymmetricAtom] = leaves2.map { $0.representedObject }
  let pos1: [SIMD3<Double>] = atoms1.map { cartesianPosition(of: $0, in: s1) }
  let pos2: [SIMD3<Double>] = (s1 === s2) ? pos1 : atoms2.map { cartesianPosition(of: $0, in: s2) }

  let isPolarElement: (Int) -> Bool = { z in z == 7 || z == 8 || z == 9 || z == 16 }

  // Build bonded-hydrogen lookup and direct-bond exclusion set on s1
  var atom1IndexByID: [ObjectIdentifier: Int] = [:]
  atom1IndexByID.reserveCapacity(atoms1.count)
  var structureHasHydrogens: Bool = false
  for (i, a) in atoms1.enumerated()
  {
    atom1IndexByID[ObjectIdentifier(a)] = i
    if a.elementIdentifier == 1 { structureHasHydrogens = true }
  }
  var bondedH: [[Int]] = Array(repeating: [], count: atoms1.count)
  var directBonded: [Set<Int>] = Array(repeating: [], count: atoms1.count)
  for bond in s1.bondSetController.arrangedObjects
  {
    if let i: Int = atom1IndexByID[ObjectIdentifier(bond.atom1)],
       let j: Int = atom1IndexByID[ObjectIdentifier(bond.atom2)],
       i != j
    {
      directBonded[i].insert(j)
      directBonded[j].insert(i)
      if atoms1[j].elementIdentifier == 1 { bondedH[i].append(j) }
      if atoms1[i].elementIdentifier == 1 { bondedH[j].append(i) }
    }
  }
  // If bonds weren't computed yet but hydrogens exist, detect D-H covalent bonds by distance (<= 1.25 A)
  if structureHasHydrogens && s1.bondSetController.arrangedObjects.isEmpty
  {
    for i in indices1 where i >= 0 && i < atoms1.count && isPolarElement(atoms1[i].elementIdentifier)
    {
      for j in 0..<atoms1.count where atoms1[j].elementIdentifier == 1
      {
        if simd_distance_squared(pos1[i], pos1[j]) <= 1.25 * 1.25
        {
          bondedH[i].append(j)
        }
      }
    }
  }

  let r2: Double = cutoff * cutoff
  let cellSize: Double = max(cutoff, 1.0)
  let invCell: Double = 1.0 / cellSize
  struct GridKey: Hashable { let x: Int; let y: Int; let z: Int }

  var acceptorGrid: [GridKey: [Int]] = [:]
  for i2 in indices2
  {
    guard i2 >= 0 && i2 < atoms2.count else { return pySetError(PyExc_IndexError, "Acceptor index out of range") }
    guard isPolarElement(atoms2[i2].elementIdentifier) else { continue }
    let p: SIMD3<Double> = pos2[i2]
    let key: GridKey = GridKey(x: Int(floor(p.x * invCell)), y: Int(floor(p.y * invCell)), z: Int(floor(p.z * invCell)))
    acceptorGrid[key, default: []].append(i2)
  }

  let sameStruct: Bool = (s1 === s2)
  var results: [(Int, Int, Int)] = []
  for dIdx in indices1
  {
    guard dIdx >= 0 && dIdx < atoms1.count else { return pySetError(PyExc_IndexError, "Donor index out of range") }
    guard isPolarElement(atoms1[dIdx].elementIdentifier) else { continue }
    let hydrogens: [Int] = bondedH[dIdx]
    if structureHasHydrogens && hydrogens.isEmpty { continue }

    let pd: SIMD3<Double> = pos1[dIdx]
    let gx: Int = Int(floor(pd.x * invCell))
    let gy: Int = Int(floor(pd.y * invCell))
    let gz: Int = Int(floor(pd.z * invCell))
    for dx in -1...1
    {
      for dy in -1...1
      {
        for dz in -1...1
        {
          guard let bucket: [Int] = acceptorGrid[GridKey(x: gx + dx, y: gy + dy, z: gz + dz)] else { continue }
          for aIdx in bucket
          {
            if sameStruct && (aIdx == dIdx || directBonded[dIdx].contains(aIdx)) { continue }
            let pa: SIMD3<Double> = pos2[aIdx]
            let da: SIMD3<Double> = pa - pd
            let dist2: Double = simd_length_squared(da)
            guard dist2 > 1e-6 && dist2 <= r2 else { continue }

            if structureHasHydrogens
            {
              for hIdx in hydrogens
              {
                // VMD Measure.C convention: angle(H - D, A - D) <= cutoff_angle
                let ang: Double = bondAngleDegrees(pos1[hIdx], pd, pa)
                if ang <= maxAngleDeg + 1e-9
                {
                  results.append((dIdx, aIdx, hIdx))
                }
              }
            }
            else
            {
              if !sameStruct || dIdx < aIdx
              {
                results.append((dIdx, aIdx, -1))
              }
            }
          }
        }
      }
    }
  }

  guard let list: PyObjPtr = PyList_New(results.count) else { return nil }
  for (outIdx, item) in results.enumerated()
  {
    guard let tup: PyObjPtr = __PyTuple_New(3),
          let pd: PyObjPtr = pyInt(item.0),
          let pa: PyObjPtr = pyInt(item.1),
          let ph: PyObjPtr = pyInt(item.2) else
    {
      __Py_DecRef(list)
      return nil
    }
    __PyTuple_SetItem(tup, 0, pd)
    __PyTuple_SetItem(tup, 1, pa)
    __PyTuple_SetItem(tup, 2, ph)
    __PyList_SetItem(list, outIdx, tup)
  }
  return list
}

private let pyAtomSASA: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 7),
        let idx: Int = extractInt(argv[0]),
        let indices: [Int] = extractIntArray(argv[1]),
        let frame: Int = extractInt(argv[2]),
        let probeRadius: Double = extractDouble(argv[3]),
        let sampleCountRaw: Int = extractInt(argv[4]),
        let perAtom: Bool = extractBool(argv[6]),
        let structure: Structure = requireStructure(ctx, index: idx, frame: frame) else { return nil }

  let restrictIndices: [Int]? = pyIsNone(argv[5]) ? nil : extractIntArray(argv[5])
  let sampleCount: Int = max(32, min(4096, sampleCountRaw))
  let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
  let atomCount: Int = leaves.count

  // Deterministic Fibonacci golden-spiral unit sphere points (Shrake-Rupley)
  var spherePts: [SIMD3<Double>] = []
  spherePts.reserveCapacity(sampleCount)
  let goldenAngle: Double = Double.pi * (3.0 - sqrt(5.0))
  for k in 0..<sampleCount
  {
    let y: Double = 1.0 - (Double(k) + 0.5) * (2.0 / Double(sampleCount))
    let r: Double = sqrt(max(0.0, 1.0 - y * y))
    let theta: Double = goldenAngle * Double(k)
    spherePts.append(SIMD3<Double>(cos(theta) * r, y, sin(theta) * r))
  }

  var positions: [SIMD3<Double>] = []
  var radii: [Double] = []
  positions.reserveCapacity(indices.count)
  radii.reserveCapacity(indices.count)
  var maxR: Double = 1.0
  var localByAtomIdx: [Int: Int] = [:]
  localByAtomIdx.reserveCapacity(indices.count)

  for (localIdx, atomIdx) in indices.enumerated()
  {
    guard atomIdx >= 0 && atomIdx < atomCount else
    {
      return pySetError(PyExc_IndexError, "Atom index \(atomIdx) out of range in sasa")
    }
    let atom: SKAsymmetricAtom = leaves[atomIdx].representedObject
    let r: Double = elementVDWRadius(for: atom.elementIdentifier) + max(0.0, probeRadius)
    positions.append(cartesianPosition(of: atom, in: structure))
    radii.append(r)
    if r > maxR { maxR = r }
    localByAtomIdx[atomIdx] = localIdx
  }

  // Spatial hash over occluder atoms in `indices`
  let cellSize: Double = max(2.0 * maxR, 1.0)
  let invCell: Double = 1.0 / cellSize
  struct GridKey: Hashable { let x: Int; let y: Int; let z: Int }
  var grid: [GridKey: [Int]] = [:]
  for i in 0..<positions.count
  {
    let p: SIMD3<Double> = positions[i]
    let key: GridKey = GridKey(x: Int(floor(p.x * invCell)), y: Int(floor(p.y * invCell)), z: Int(floor(p.z * invCell)))
    grid[key, default: []].append(i)
  }

  let evalList: [Int]
  if let restrict: [Int] = restrictIndices
  {
    evalList = restrict.compactMap { localByAtomIdx[$0] }
  }
  else
  {
    evalList = Array(0..<positions.count)
  }

  var perAtomAreas: [Double] = [Double](repeating: 0.0, count: evalList.count)
  var totalArea: Double = 0.0
  var neighbors: [(pos: SIMD3<Double>, r2: Double)] = []
  let invSamples: Double = 1.0 / Double(sampleCount)

  for (outIdx, i) in evalList.enumerated()
  {
    let pi: SIMD3<Double> = positions[i]
    let ri: Double = radii[i]
    let gx: Int = Int(floor(pi.x * invCell))
    let gy: Int = Int(floor(pi.y * invCell))
    let gz: Int = Int(floor(pi.z * invCell))

    neighbors.removeAll(keepingCapacity: true)
    for dx in -1...1
    {
      for dy in -1...1
      {
        for dz in -1...1
        {
          guard let bucket: [Int] = grid[GridKey(x: gx + dx, y: gy + dy, z: gz + dz)] else { continue }
          for j in bucket where j != i
          {
            let rSum: Double = ri + radii[j]
            if simd_distance_squared(pi, positions[j]) < rSum * rSum
            {
              neighbors.append((pos: positions[j], r2: radii[j] * radii[j]))
            }
          }
        }
      }
    }

    var exposed: Int = 0
    if neighbors.isEmpty
    {
      exposed = sampleCount
    }
    else
    {
      for u in spherePts
      {
        let pt: SIMD3<Double> = pi + u * ri
        var occluded: Bool = false
        for nb in neighbors
        {
          if simd_distance_squared(pt, nb.pos) < nb.r2
          {
            occluded = true
            break
          }
        }
        if !occluded { exposed += 1 }
      }
    }

    let area: Double = 4.0 * Double.pi * ri * ri * (Double(exposed) * invSamples)
    perAtomAreas[outIdx] = area
    totalArea += area
  }

  if perAtom
  {
    guard let list: PyObjPtr = PyList_New(perAtomAreas.count) else { return nil }
    for (k, val) in perAtomAreas.enumerated()
    {
      if let d: PyObjPtr = pyDouble(val) { __PyList_SetItem(list, k, d) }
    }
    return list
  }
  return pyDouble(totalArea)
}

private let pyAtomRMSF: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 5),
        let idx: Int = extractInt(argv[0]),
        let indices: [Int] = extractIntArray(argv[1]),
        let firstRaw: Int = extractInt(argv[2]),
        let lastRaw: Int = extractInt(argv[3]),
        let stepRaw: Int = extractInt(argv[4]),
        let entry: (scene: Scene, movie: Movie) = ctx.movieEntry(at: idx) else
  {
    if PyErr_Occurred() == nil { _ = pySetError(PyExc_IndexError, "Structure index out of range") }
    return nil
  }

  let movie: Movie = entry.movie
  let frameCount: Int = movie.frames.count
  guard frameCount > 0, !indices.isEmpty else { return PyList_New(0) }

  let first: Int = min(max(0, firstRaw), frameCount - 1)
  let last: Int = (lastRaw < 0) ? (frameCount - 1) : min(max(first, lastRaw), frameCount - 1)
  let step: Int = max(1, stepRaw)

  var frameIndices: [Int] = []
  var f: Int = first
  while f <= last
  {
    frameIndices.append(f)
    f += step
  }
  guard !frameIndices.isEmpty else { return PyList_New(0) }

  let selCount: Int = indices.count
  var meanPos: [SIMD3<Double>] = [SIMD3<Double>](repeating: SIMD3<Double>(0, 0, 0), count: selCount)
  var validFrames: [Structure] = []
  validFrames.reserveCapacity(frameIndices.count)

  for fIdx in frameIndices
  {
    guard let s: Structure = movie.frames[fIdx].object as? Structure else { continue }
    let leaves: [SKAtomTreeNode] = s.atomTreeController.flattenedLeafNodes()
    guard let maxAtomIdx: Int = indices.max(), maxAtomIdx < leaves.count else
    {
      return pySetError(PyExc_IndexError, "Atom index out of range in frame \(fIdx) for rmsf")
    }
    for (k, atomIdx) in indices.enumerated()
    {
      meanPos[k] += cartesianPosition(of: leaves[atomIdx].representedObject, in: s)
    }
    validFrames.append(s)
  }

  let invF: Double = 1.0 / Double(max(1, validFrames.count))
  for k in 0..<selCount { meanPos[k] *= invF }

  var sumSq: [Double] = [Double](repeating: 0.0, count: selCount)
  for s in validFrames
  {
    let leaves: [SKAtomTreeNode] = s.atomTreeController.flattenedLeafNodes()
    for (k, atomIdx) in indices.enumerated()
    {
      let diff: SIMD3<Double> = cartesianPosition(of: leaves[atomIdx].representedObject, in: s) - meanPos[k]
      sumSq[k] += simd_length_squared(diff)
    }
  }

  guard let list: PyObjPtr = PyList_New(selCount) else { return nil }
  for k in 0..<selCount
  {
    if let val: PyObjPtr = pyDouble(sqrt(sumSq[k] * invF))
    {
      __PyList_SetItem(list, k, val)
    }
  }
  return list
}

private let pyMovieStyle: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 0, maxCount: 1) else { return nil }
  guard let renderTab: RenderTabViewController = ctx.renderTabController else
  {
    return pyString("loop")
  }
  if argv.count == 1 && !pyIsNone(argv[0])
  {
    guard let modeStr: String = extractString(argv[0]) else
    {
      return pySetError(PyExc_TypeError, "style must be 'loop', 'rock', or 'once'")
    }
    switch modeStr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    {
    case "loop":
      renderTab.moviePlaybackMode = .loop
    case "rock", "pingpong", "ping_pong", "ping-pong":
      renderTab.moviePlaybackMode = .pingPong
    case "once":
      renderTab.moviePlaybackMode = .once
    default:
      return pySetError(PyExc_ValueError, "style must be 'loop', 'rock', or 'once'")
    }
    renderTab.updateMoviePlayerUI()
  }
  switch renderTab.moviePlaybackMode
  {
  case .loop:     return pyString("loop")
  case .pingPong: return pyString("rock")
  case .once:     return pyString("once")
  }
}

private func computeMeasuredValue(kind: String,
                                  ctx: PythonBridgeContext,
                                  molids: [Int],
                                  atomids: [Int],
                                  frame: Int) -> Double?
{
  let expected: Int
  switch kind
  {
  case "bonds", "bond", "distance": expected = 2
  case "angles", "angle":           expected = 3
  case "dihedrals", "dihedral":     expected = 4
  default:
    _ = pySetError(PyExc_ValueError, "Unknown measurement kind '\(kind)' (expected bond, angle, or dihedral)")
    return nil
  }
  guard molids.count == expected && atomids.count == expected else
  {
    _ = pySetError(PyExc_ValueError, "'\(kind)' measurement requires \(expected) molids and \(expected) atom indices")
    return nil
  }
  var pts: [SIMD3<Double>] = []
  pts.reserveCapacity(expected)
  for k in 0..<expected
  {
    guard let s: Structure = requireStructure(ctx, index: molids[k], frame: frame) else { return nil }
    let leaves: [SKAtomTreeNode] = s.atomTreeController.flattenedLeafNodes()
    let aIdx: Int = atomids[k]
    guard aIdx >= 0 && aIdx < leaves.count else
    {
      _ = pySetError(PyExc_IndexError, "Atom index \(aIdx) out of range")
      return nil
    }
    pts.append(cartesianPosition(of: leaves[aIdx].representedObject, in: s))
  }
  switch expected
  {
  case 2: return simd_distance(pts[0], pts[1])
  case 3: return bondAngleDegrees(pts[0], pts[1], pts[2])
  default: return dihedralAngleDegrees(pts[0], pts[1], pts[2], pts[3])
  }
}

private let pyMeasureGeometry: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 3, maxCount: 4),
        let kind: String = extractString(argv[0]),
        let molids: [Int] = extractIntArray(argv[1]),
        let atomids: [Int] = extractIntArray(argv[2]) else { return nil }
  let frame: Int = argv.count >= 4 ? (extractInt(argv[3]) ?? -1) : -1
  guard let val: Double = computeMeasuredValue(kind: kind.lowercased(), ctx: ctx, molids: molids, atomids: atomids, frame: frame) else { return nil }
  return pyDouble(val)
}

private let pyMeasureSeries: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 6),
        let kind: String = extractString(argv[0]),
        let molids: [Int] = extractIntArray(argv[1]),
        let atomids: [Int] = extractIntArray(argv[2]),
        let firstRaw: Int = extractInt(argv[3]),
        let lastRaw: Int = extractInt(argv[4]),
        let stepRaw: Int = extractInt(argv[5]),
        let firstMol: Int = molids.first,
        let entry: (scene: Scene, movie: Movie) = ctx.movieEntry(at: firstMol) else
  {
    if PyErr_Occurred() == nil { _ = pySetError(PyExc_IndexError, "Molecule index out of range") }
    return nil
  }
  let frameCount: Int = entry.movie.frames.count
  guard frameCount > 0 else { return PyList_New(0) }
  let first: Int = min(max(0, firstRaw), frameCount - 1)
  let last: Int = (lastRaw < 0) ? (frameCount - 1) : min(max(first, lastRaw), frameCount - 1)
  let step: Int = max(1, stepRaw)
  let lowerKind: String = kind.lowercased()

  var values: [Double] = []
  var f: Int = first
  while f <= last
  {
    guard let val: Double = computeMeasuredValue(kind: lowerKind, ctx: ctx, molids: molids, atomids: atomids, frame: f) else { return nil }
    values.append(val)
    f += step
  }
  guard let list: PyObjPtr = PyList_New(values.count) else { return nil }
  for (i, v) in values.enumerated()
  {
    if let d: PyObjPtr = pyDouble(v) { __PyList_SetItem(list, i, d) }
  }
  return list
}

private let pyRenderPicture: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 6),
        let widthRaw: Int = extractInt(argv[1]),
        let heightRaw: Int = extractInt(argv[2]),
        let raytrace: Bool = extractBool(argv[3]),
        let samplesRaw: Int = extractInt(argv[4]),
        let bouncesRaw: Int = extractInt(argv[5]) else { return nil }

  let rawPathOpt: String?
  if !pyIsNone(argv[0])
  {
    guard let s: String = extractString(argv[0]) else { return nil }
    rawPathOpt = s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : s
  }
  else
  {
    rawPathOpt = nil
  }

  let outputURL: URL
  let rawPath: String
  if let provided: String = rawPathOpt
  {
    rawPath = provided
    outputURL = ctx.resolveFileURL(provided)
  }
  else
  {
    guard let chosen: URL = runSavePanel(ctx: ctx, defaultName: "view.png", allowedExtensions: ["png", "jpg", "jpeg", "tiff", "tif"]) else
    {
      return pyNone()
    }
    outputURL = chosen
    rawPath = chosen.path
  }

  ctx.flush(pumpDisplay: false)

  guard let project: ProjectStructureNode = ctx.activeProject,
        let camera: RKCamera = project.renderCamera else
  {
    return pySetError(PyExc_RuntimeError, "No active structure project or camera to render")
  }
  guard let device: MTLDevice = MTLCreateSystemDefaultDevice() else
  {
    return pySetError(PyExc_RuntimeError, "No Metal GPU device available")
  }

  let width: Int = widthRaw > 0 ? widthRaw : max(1, project.renderImageNumberOfPixels)
  let height: Int = heightRaw > 0 ? heightRaw : max(1, Int(round(Double(width) / max(0.1, camera.aspectRatio))))
  let size: CGSize = CGSize(width: width, height: height)
  let renderMode: RKRenderMode = raytrace ? .rayTracing : .rasterization
  var ptSettings: RKPathTracerSettings = project.picturePathTracerSettings
  if samplesRaw > 0 { ptSettings.sampleCount = samplesRaw }
  if bouncesRaw > 0 { ptSettings.maximumBounces = bouncesRaw }

  let renderer: MetalRenderer = MetalRenderer(device: device, size: size, dataSource: project, camera: camera)
  guard let tiffData: Data = renderer.renderPicture(
    device: device,
    size: size,
    imagePhysicalSizeInInches: project.renderImagePhysicalSizeInInches,
    camera: camera,
    imageQuality: project.renderImageQuality,
    renderQuality: .picture,
    renderMode: renderMode,
    pathTracerSettings: ptSettings
  ) else
  {
    return pySetError(PyExc_RuntimeError, "Metal renderer failed to generate picture")
  }

  let ext: String = outputURL.pathExtension.lowercased()
  let outputData: Data
  if ext == "tif" || ext == "tiff"
  {
    outputData = tiffData
  }
  else if let rep: NSBitmapImageRep = NSBitmapImageRep(data: tiffData)
  {
    if ext == "jpg" || ext == "jpeg"
    {
      outputData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.95]) ?? tiffData
    }
    else
    {
      outputData = rep.representation(using: .png, properties: [:]) ?? tiffData
    }
  }
  else
  {
    outputData = tiffData
  }

  do
  {
    try outputData.write(to: outputURL, options: .atomic)
    return pyString(outputURL.path)
  }
  catch
  {
    return pySetFileIOError(operation: "write rendered image", rawPath: rawPath, resolvedURL: outputURL, error: error)
  }
}

private let pySetSelection: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTupleRange(args, minCount: 3, maxCount: 5),
        let idx: Int = extractInt(argv[0]),
        let indices: [Int] = extractIntArray(argv[1]),
        let mode: String = extractString(argv[2]) else { return nil }
  let frame: Int = argv.count >= 4 ? (extractInt(argv[3]) ?? -1) : -1
  let query: String? = (argv.count >= 5 && !pyIsNone(argv[4])) ? extractString(argv[4]) : nil
  guard let targets: [(structure: Structure, isCurrentFrame: Bool)] = ctx.targetStructures(at: idx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Structure index \(idx) out of range")
  }

  let isMultiFrame: Bool = targets.count > 1 || frame == -2 || (frame == -1 && ctx.isAllFramesActive)
  for target in targets
  {
    let structure: Structure = target.structure
    let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
    let atomCount: Int = leaves.count
    let frameIndices: [Int]
    do
    {
      frameIndices = try resolveIndicesForTarget(structure: structure, fallbackIndices: indices, query: query, isMultiFrame: isMultiFrame)
    }
    catch AtomSelectionEvaluator.EvalError.syntax(let msg) { return pySetError(PyExc_ValueError, msg) }
    catch { return pySetError(PyExc_RuntimeError, "\(error)") }

    switch mode.lowercased()
    {
    case "clear":
      structure.atomTreeController.selectedTreeNodes.removeAll()
    case "replace":
      structure.atomTreeController.selectedTreeNodes.removeAll()
      for atomIdx in frameIndices where atomIdx >= 0 && atomIdx < atomCount
      {
        structure.atomTreeController.selectedTreeNodes.insert(leaves[atomIdx])
      }
    case "add":
      for atomIdx in frameIndices where atomIdx >= 0 && atomIdx < atomCount
      {
        structure.atomTreeController.selectedTreeNodes.insert(leaves[atomIdx])
      }
    case "remove":
      for atomIdx in frameIndices where atomIdx >= 0 && atomIdx < atomCount
      {
        structure.atomTreeController.selectedTreeNodes.remove(leaves[atomIdx])
      }
    default:
      return pySetError(PyExc_ValueError, "Unknown selection mode '\(mode)'")
    }
    structure.atomTreeController.tag()
    ctx.markDirty(.selection, structure: structure, isCurrentFrame: target.isCurrentFrame)
  }
  ctx.flushIfNotBatched()
  return pyNone()
}

private let pyGetCameraInfo: PyCFunction = { _, _ in
  guard let ctx: PythonBridgeContext = requireContext() else { return nil }
  guard let project: ProjectStructureNode = ctx.activeProject,
        let camera: RKCamera = project.renderCamera else
  {
    return pySetError(PyExc_RuntimeError, "No active camera")
  }
  guard let dict: PyObjPtr = __PyDict_New() else { return nil }
  pyDictSet(dict, "center", pyTuple3(camera.centerOfScene.x, camera.centerOfScene.y, camera.centerOfScene.z))
  pyDictSet(dict, "distance", pyDouble(camera.distance.z))
  pyDictSet(dict, "ortho_scale", pyDouble(camera.orthoScale))
  let q: simd_quatd = camera.worldRotation
  pyDictSet(dict, "rotation", pyTuple4(q.imag.x, q.imag.y, q.imag.z, q.real))
  pyDictSet(dict, "projection", pyString(camera.isOrthographic ? "orthographic" : "perspective"))
  pyDictSet(dict, "angle_of_view", pyDouble(camera.angleOfView * 180.0 / Double.pi))
  pyDictSet(dict, "background", nsColorToTuple(project.renderBackgroundColor))
  pyDictSet(dict, "bounding_box", pyBool(project.showBoundingBox))
  return dict
}

private let pySetCameraProp: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 2),
        let prop: String = extractString(argv[0]) else { return nil }
  guard let project: ProjectStructureNode = ctx.activeProject,
        let camera: RKCamera = project.renderCamera else
  {
    return pySetError(PyExc_RuntimeError, "No active camera")
  }
  let valObj: PyObjPtr = argv[1]

  switch prop
  {
  case "center":
    guard let v: SIMD3<Double> = extractVec3(valObj) else { return pySetError(PyExc_TypeError, "center must be a 3-tuple") }
    camera.centerOfScene = v
    camera.centerOfRotation = v
    camera.eye = camera.centerOfScene + camera.distance + camera.panning
    ctx.markDirty(.camera)
  case "distance":
    guard let d: Double = extractDouble(valObj) else { return pySetError(PyExc_TypeError, "distance must be a number") }
    camera.distance.z = max(0.5, d)
    camera.eye = camera.centerOfScene + camera.distance + camera.panning
    ctx.markDirty(.camera)
  case "ortho_scale":
    guard let s: Double = extractDouble(valObj) else { return pySetError(PyExc_TypeError, "ortho_scale must be a number") }
    camera.orthoScale = max(0.1, s)
    camera.updateCameraForWindowResize(width: camera.windowWidth, height: camera.windowHeight)
    ctx.markDirty(.camera)
  case "rotation":
    let count: Int = PySequence_Size(valObj)
    guard count == 4 else { return pySetError(PyExc_TypeError, "rotation must be a quaternion (ix, iy, iz, r)") }
    var qv: [Double] = [0, 0, 0, 1]
    for i in 0..<4
    {
      guard let item: PyObjPtr = PySequence_GetItem(valObj, i) else { return nil }
      defer { __Py_DecRef(item) }
      guard let d: Double = extractDouble(item) else { return pySetError(PyExc_TypeError, "quaternion components must be numbers") }
      qv[i] = d
    }
    camera.worldRotation = simd_quatd(ix: qv[0], iy: qv[1], iz: qv[2], r: qv[3]).normalized
    ctx.markDirty(.camera)
  case "projection":
    guard let p: String = extractString(valObj) else { return pySetError(PyExc_TypeError, "projection must be 'orthographic' or 'perspective'") }
    switch p.lowercased()
    {
    case "orthographic", "ortho":
      camera.frustrumType = .orthographic
    case "perspective", "persp":
      camera.frustrumType = .perspective
    default:
      return pySetError(PyExc_ValueError, "projection must be 'orthographic' or 'perspective'")
    }
    camera.updateCameraForWindowResize(width: camera.windowWidth, height: camera.windowHeight)
    ctx.markDirty(.camera)
  case "angle_of_view":
    guard let deg: Double = extractDouble(valObj) else { return pySetError(PyExc_TypeError, "angle_of_view must be a number (degrees)") }
    camera.angleOfView = max(5.0, min(140.0, deg)) * Double.pi / 180.0
    camera.updateCameraForWindowResize(width: camera.windowWidth, height: camera.windowHeight)
    ctx.markDirty(.camera)
  case "background":
    guard let color: NSColor = extractColor(valObj) else
    {
      return pySetError(PyExc_ValueError, "background must be a color name, '#RRGGBB', or (r, g, b)")
    }
    project.renderBackgroundType = .color
    project.renderBackgroundColor = color
    ctx.markDirty(.background)
  case "bounding_box":
    guard let b: Bool = extractBool(valObj) else { return pySetError(PyExc_TypeError, "bounding_box must be a bool") }
    project.showBoundingBox = b
    ctx.markDirty(.boundingBox)
  default:
    return pySetError(PyExc_AttributeError, "Unknown camera property '\(prop)'")
  }

  ctx.flushIfNotBatched()
  return pyNone()
}

private let pyCameraRotate: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 3),
        let rx: Double = extractDouble(argv[0]),
        let ry: Double = extractDouble(argv[1]),
        let rz: Double = extractDouble(argv[2]) else { return nil }
  guard let camera: RKCamera = ctx.activeProject?.renderCamera else
  {
    return pySetError(PyExc_RuntimeError, "No active camera")
  }
  let rad: Double = Double.pi / 180.0
  if abs(rx) > 1e-12
  {
    camera.rotateCameraAroundAxisX(angle: rx * rad)
  }
  if abs(ry) > 1e-12
  {
    camera.rotateCameraAroundAxisY(angle: ry * rad)
  }
  if abs(rz) > 1e-12
  {
    let qz: simd_quatd = simd_quatd(angle: rz * rad, axis: SIMD3<Double>(0.0, 0.0, 1.0))
    camera.worldRotation = camera.worldRotation * qz
  }
  ctx.markDirty(.camera)
  ctx.flushIfNotBatched()
  return pyNone()
}

private let pyCameraZoom: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 1),
        let factor: Double = extractDouble(argv[0]) else { return nil }
  guard factor > 0.0 else { return pySetError(PyExc_ValueError, "zoom factor must be positive") }
  guard let camera: RKCamera = ctx.activeProject?.renderCamera else
  {
    return pySetError(PyExc_RuntimeError, "No active camera")
  }
  camera.distance.z = max(0.5, camera.distance.z / factor)
  camera.orthoScale = max(0.1, camera.orthoScale / factor)
  camera.eye = camera.centerOfScene + camera.distance + camera.panning
  camera.updateCameraForWindowResize(width: camera.windowWidth, height: camera.windowHeight)
  ctx.markDirty(.camera)
  ctx.flushIfNotBatched()
  return pyNone()
}

private let pyCameraReset: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = requireContext(),
        let argv: [PyObjPtr] = argTuple(args, expectedCount: 1),
        let dirStr: String = extractString(argv[0]) else { return nil }
  guard let project: ProjectStructureNode = ctx.activeProject,
        let camera: RKCamera = project.renderCamera else
  {
    return pySetError(PyExc_RuntimeError, "No active camera")
  }
  switch dirStr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  {
  case "": break
  case "x", "+x": camera.resetDirectionType = .plus_X
  case "-x":      camera.resetDirectionType = .minus_X
  case "y", "+y": camera.resetDirectionType = .plus_Y
  case "-y":      camera.resetDirectionType = .minus_Y
  case "z", "+z": camera.resetDirectionType = .plus_Z
  case "-z":      camera.resetDirectionType = .minus_Z
  default:
    return pySetError(PyExc_ValueError, "direction must be one of '+x', '-x', '+y', '-y', '+z', '-z'")
  }
  camera.resetForNewBoundingBox(project.renderBoundingBox)
  ctx.markDirty(.camera)
  ctx.flushIfNotBatched()
  return pyNone()
}

// MARK: - Atom Tree Group & Camera Focus C-API

private let pyListGroups: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = PythonBridgeRegistry.shared.currentContext() else
  {
    return pySetError(PyExc_RuntimeError, "No active iRASPA window context")
  }
  guard let args = args, PyTuple_Size(args) >= 1,
        let structIdx: Int = extractInt(PyTuple_GetItem(args, 0)) else
  {
    return pySetError(PyExc_TypeError, "list_groups(structure_index, frame=-1) expected")
  }
  let frame: Int = (PyTuple_Size(args) >= 2 ? extractInt(PyTuple_GetItem(args, 1)) : nil) ?? -1
  guard let structure: Structure = ctx.structure(at: structIdx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Invalid structure index \(structIdx) or frame \(frame)")
  }
  
  let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
  var leafIndexByNode: [ObjectIdentifier: Int] = [:]
  leafIndexByNode.reserveCapacity(leaves.count)
  for (i, leaf) in leaves.enumerated()
  {
    leafIndexByNode[ObjectIdentifier(leaf)] = i
  }
  
  let groups = allGroupNodes(in: structure)
  guard let list: PyObjPtr = PyList_New(groups.count) else { return nil }
  for (idx, entry) in groups.enumerated()
  {
    let group: SKAtomTreeNode = entry.node
    let summary: SKAtomGroupSummary = group.computeGroupSummary()
    guard let dict: PyObjPtr = __PyDict_New() else { __Py_DecRef(list); return nil }
    pyDictSet(dict, "index", pyInt(idx))
    pyDictSet(dict, "name", pyString(group.representedObject.displayName))
    pyDictSet(dict, "path", pyString(entry.path))
    pyDictSet(dict, "depth", pyInt(entry.depth))
    pyDictSet(dict, "kind", pyString(groupKindName(group.groupKind)))
    pyDictSet(dict, "style", pyString(groupStyleName(group.effectiveStyleOverride.style)))
    pyDictSet(dict, "style_override", pyString(groupStyleName(group.styleOverride)))
    pyDictSet(dict, "style_scale", pyDouble(group.styleScaleFactor))
    pyDictSet(dict, "exclude_from_surface", pyBool(group.excludeFromSurface))
    pyDictSet(dict, "visible", pyBool(group.representedObject.isVisible))
    pyDictSet(dict, "atom_count", pyInt(summary.asymmetricAtomCount))
    pyDictSet(dict, "copy_count", pyInt(summary.totalCopyCount))
    pyDictSet(dict, "formula", pyString(summary.hillFormulaPlain))
    pyDictSet(dict, "mass", pyDouble(summary.molecularWeight))
    pyDictSet(dict, "charge", pyDouble(summary.netCharge))
    
    let groupLeaves: [SKAtomTreeNode] = group.flattenedLeafNodes()
    if let indicesList: PyObjPtr = PyList_New(groupLeaves.count)
    {
      for (k, leaf) in groupLeaves.enumerated()
      {
        let atomIdx: Int = leafIndexByNode[ObjectIdentifier(leaf)] ?? -1
        if let pyIdx: PyObjPtr = pyInt(atomIdx)
        {
          __PyList_SetItem(indicesList, k, pyIdx)
        }
      }
      pyDictSet(dict, "atom_indices", indicesList)
    }
    __PyList_SetItem(list, idx, dict)
  }
  return list
}

private let pySetGroupProp: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = PythonBridgeRegistry.shared.currentContext() else
  {
    return pySetError(PyExc_RuntimeError, "No active iRASPA window context")
  }
  guard let args = args, PyTuple_Size(args) >= 4,
        let structIdx: Int = extractInt(PyTuple_GetItem(args, 0)),
        let groupKey: PyObjPtr = PyTuple_GetItem(args, 1),
        let prop: String = extractString(PyTuple_GetItem(args, 2)),
        let valueObj: PyObjPtr = PyTuple_GetItem(args, 3) else
  {
    return pySetError(PyExc_TypeError, "set_group_prop(structure_index, group_key, prop, value, frame=-1) expected")
  }
  let frame: Int = (PyTuple_Size(args) >= 5 ? extractInt(PyTuple_GetItem(args, 4)) : nil) ?? -1
  guard let structure: Structure = ctx.structure(at: structIdx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Invalid structure index \(structIdx) or frame \(frame)")
  }
  guard let group: SKAtomTreeNode = resolveGroupNode(in: structure, key: groupKey) else
  {
    return pySetError(PyExc_KeyError, "Group not found")
  }
  
  let activeColorSet: SKColorSet? = (ctx.windowController?.document as? iRASPADocument)?.colorSets[structure.atomColorSchemeIdentifier]
  
  switch prop.lowercased()
  {
  case "name":
    guard let newName: String = extractString(valueObj) else
    {
      return pySetError(PyExc_TypeError, "name must be a string")
    }
    group.displayName = newName
    group.representedObject.displayName = newName
    ctx.markDirty(.appearance, structure: structure)
  case "style":
    let newStyle: SKAtomGroupStyleOverride
    if pyIsNone(valueObj)
    {
      newStyle = .inherit
    }
    else if let s: String = extractString(valueObj), let parsed: SKAtomGroupStyleOverride = parseGroupStyle(s)
    {
      newStyle = parsed
    }
    else
    {
      return pySetError(PyExc_ValueError, "style must be 'inherit', 'ball_and_stick', 'licorice', 'space_filling' ('vdw'), 'wireframe', 'balls_only', 'forcefield', or None")
    }
    group.styleOverride = newStyle
    if newStyle != .inherit
    {
      let leaves: [SKAtomTreeNode] = group.flattenedLeafNodes()
      let allHidden: Bool = !leaves.isEmpty && leaves.allSatisfy { !$0.representedObject.isVisible }
      if allHidden || !group.representedObject.isVisible
      {
        for node in group.flattenedNodes()
        {
          node.representedObject.isVisible = true
        }
        structure.atomTreeController.tag()
      }
    }
    ctx.dirtyNonCurrentAOStructures[ObjectIdentifier(structure)] = structure
    ctx.markDirty([.appearance, .visibility], structure: structure)
  case "style_scale":
    guard let scale: Double = extractDouble(valueObj), scale > 0.0 else
    {
      return pySetError(PyExc_ValueError, "style_scale must be a positive number")
    }
    group.styleScaleFactor = scale
    ctx.dirtyNonCurrentAOStructures[ObjectIdentifier(structure)] = structure
    ctx.markDirty(.appearance, structure: structure)
  case "exclude_from_surface":
    guard let exclude: Bool = extractBool(valueObj) else
    {
      return pySetError(PyExc_TypeError, "exclude_from_surface must be a bool")
    }
    group.excludeFromSurface = exclude
    ctx.renderTabController?.invalidateIsosurface(cachedIsosurfaces: [structure])
    ctx.markDirty(.appearance, structure: structure)
  case "visible":
    guard let visible: Bool = extractBool(valueObj) else
    {
      return pySetError(PyExc_TypeError, "visible must be a bool")
    }
    for node in group.flattenedNodes()
    {
      node.representedObject.isVisible = visible
    }
    structure.atomTreeController.tag()
    ctx.markDirty(.visibility, structure: structure)
  case "color":
    let leaves: [SKAtomTreeNode] = group.flattenedLeafNodes()
    if pyIsNone(valueObj)
    {
      for leaf in leaves
      {
        let atom: SKAsymmetricAtom = leaf.representedObject
        atom.colorOverride = nil
        let sym: String = elementSymbol(for: atom.elementIdentifier)
        if let schemeColor: NSColor = activeColorSet?[sym]
        {
          atom.color = schemeColor
        }
      }
    }
    else if let c: NSColor = extractColor(valueObj)
    {
      for leaf in leaves
      {
        leaf.representedObject.color = c
        leaf.representedObject.colorOverride = c
      }
    }
    else
    {
      return pySetError(PyExc_ValueError, "color must be a color name, '#RRGGBB', (r, g, b[, a]), or None")
    }
    ctx.markDirty(.appearance, structure: structure)
  case "ribbon_color":
    let nodes: [SKAtomTreeNode] = group.flattenedNodes().filter { $0.groupKind == .residue }
    let targets: [SKAtomTreeNode] = nodes.isEmpty ? [group] : nodes
    if pyIsNone(valueObj)
    {
      for n in targets { n.representedObject.colorOverride = nil }
    }
    else if let c: NSColor = extractColor(valueObj)
    {
      for n in targets
      {
        n.representedObject.colorOverride = c
        n.representedObject.color = c
      }
    }
    else
    {
      return pySetError(PyExc_ValueError, "ribbon_color must be a color name, '#RRGGBB', (r, g, b[, a]), or None")
    }
    ctx.markDirty(.appearance, structure: structure, rebuildRibbon: true)
  case "ribbon_visible":
    guard let visible: Bool = extractBool(valueObj) else
    {
      return pySetError(PyExc_TypeError, "ribbon_visible must be a bool")
    }
    let nodes: [SKAtomTreeNode] = group.flattenedNodes().filter { $0.groupKind == .residue }
    let targets: [SKAtomTreeNode] = nodes.isEmpty ? [group] : nodes
    for n in targets { n.representedObject.isRibbonVisible = visible }
    ctx.markDirty([.appearance, .visibility], structure: structure, rebuildRibbon: true)
  case "solo":
    var keep: Set<ObjectIdentifier> = []
    for n in group.flattenedNodes() { keep.insert(ObjectIdentifier(n.representedObject)) }
    var anc: SKAtomTreeNode? = group.parentNode
    while let cur: SKAtomTreeNode = anc
    {
      keep.insert(ObjectIdentifier(cur.representedObject))
      anc = cur.parentNode
    }
    for n in structure.atomTreeController.flattenedNodes()
    {
      n.representedObject.isVisible = keep.contains(ObjectIdentifier(n.representedObject))
    }
    structure.atomTreeController.tag()
    ctx.markDirty(.visibility, structure: structure)
  default:
    return pySetError(PyExc_AttributeError, "Unknown group property '\(prop)'")
  }
  
  ctx.flushIfNotBatched()
  return pyNone()
}

private let pyCreateGroup: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = PythonBridgeRegistry.shared.currentContext() else
  {
    return pySetError(PyExc_RuntimeError, "No active iRASPA window context")
  }
  guard let args = args, PyTuple_Size(args) >= 3,
        let structIdx: Int = extractInt(PyTuple_GetItem(args, 0)),
        let groupName: String = extractString(PyTuple_GetItem(args, 1)),
        let atomIndices: [Int] = extractIntArray(PyTuple_GetItem(args, 2)) else
  {
    return pySetError(PyExc_TypeError, "create_group(structure_index, name, atom_indices, frame=-1) expected")
  }
  let frame: Int = (PyTuple_Size(args) >= 4 ? extractInt(PyTuple_GetItem(args, 3)) : nil) ?? -1
  guard let structure: Structure = ctx.structure(at: structIdx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Invalid structure index \(structIdx) or frame \(frame)")
  }
  guard !atomIndices.isEmpty else
  {
    return pySetError(PyExc_ValueError, "Cannot create group from empty selection")
  }
  
  let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
  var selectedLeaves: [SKAtomTreeNode] = []
  var seen: Set<ObjectIdentifier> = []
  for idx in atomIndices
  {
    guard idx >= 0 && idx < leaves.count else
    {
      return pySetError(PyExc_IndexError, "Atom index \(idx) out of range (0..<\(leaves.count))")
    }
    let leaf: SKAtomTreeNode = leaves[idx]
    if seen.insert(ObjectIdentifier(leaf)).inserted
    {
      selectedLeaves.append(leaf)
    }
  }
  
  let symbol: String = PredefinedElements.sharedInstance.elementSet[6].chemicalSymbol
  let document: iRASPADocument? = ctx.windowController?.document as? iRASPADocument
  let color: NSColor = document?.colorSets[structure.atomColorSchemeIdentifier]?[symbol] ?? NSColor.black
  let drawRadius: Double = structure.drawRadius(elementId: 6)
  let bondCriteria: Double = document?.forceFieldSets[structure.atomForceFieldIdentifier]?[symbol]?.userDefinedRadius ?? 1.0
  let containerAtom: SKAsymmetricAtom = SKAsymmetricAtom(displayName: groupName,
                                                         elementId: 6,
                                                         uniqueForceFieldName: symbol,
                                                         position: SIMD3<Double>(0, 0, 0),
                                                         charge: 0.0,
                                                         color: color,
                                                         drawRadius: drawRadius,
                                                         bondDistanceCriteria: bondCriteria,
                                                         occupancy: 1.0)
  containerAtom.displayName = groupName
  containerAtom.symmetryType = .container
  containerAtom.isVisible = selectedLeaves.contains { $0.representedObject.isVisible }
  structure.expandSymmetry(asymmetricAtom: containerAtom)
  
  let newGroup: SKAtomTreeNode = SKAtomTreeNode(name: groupName, representedObject: containerAtom, isGroup: true, groupKind: .custom)
  newGroup.matchesFilter = true
  
  let firstLeaf: SKAtomTreeNode = selectedLeaves[0]
  let insertionParent: SKAtomTreeNode? = structure.atomTreeController.parentItem(firstLeaf)
  let siblings: [SKAtomTreeNode] = insertionParent?.childNodes ?? structure.atomTreeController.rootNodes
  let insertionIndex: Int = siblings.firstIndex(where: { $0 === firstLeaf }) ?? siblings.count
  
  for leaf in selectedLeaves
  {
    structure.atomTreeController.removeNode(leaf)
  }
  let updatedSiblingCount: Int = insertionParent?.childNodes.count ?? structure.atomTreeController.rootNodes.count
  structure.atomTreeController.insertNode(newGroup, inItem: insertionParent, atIndex: min(insertionIndex, updatedSiblingCount))
  for (offset, leaf) in selectedLeaves.enumerated()
  {
    structure.atomTreeController.insertNode(leaf, inItem: newGroup, atIndex: offset)
  }
  structure.atomTreeController.tag()
  structure.atomTreeController.updateFilteredNodes()
  
  ctx.dirtyNonCurrentAOStructures[ObjectIdentifier(structure)] = structure
  ctx.markDirty([.appearance, .visibility], structure: structure)
  ctx.flushIfNotBatched()
  
  let pathParts: [String] = ancestorGroupNames(of: newGroup) + [groupName]
  return pyString(pathParts.joined(separator: "/"))
}

private let pyUngroup: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = PythonBridgeRegistry.shared.currentContext() else
  {
    return pySetError(PyExc_RuntimeError, "No active iRASPA window context")
  }
  guard let args = args, PyTuple_Size(args) >= 2,
        let structIdx: Int = extractInt(PyTuple_GetItem(args, 0)),
        let groupKey: PyObjPtr = PyTuple_GetItem(args, 1) else
  {
    return pySetError(PyExc_TypeError, "ungroup(structure_index, group_key, frame=-1) expected")
  }
  let frame: Int = (PyTuple_Size(args) >= 3 ? extractInt(PyTuple_GetItem(args, 2)) : nil) ?? -1
  guard let structure: Structure = ctx.structure(at: structIdx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Invalid structure index \(structIdx) or frame \(frame)")
  }
  guard let group: SKAtomTreeNode = resolveGroupNode(in: structure, key: groupKey) else
  {
    return pySetError(PyExc_KeyError, "Group not found")
  }
  
  let parentItem: SKAtomTreeNode? = structure.atomTreeController.parentItem(group)
  let siblings: [SKAtomTreeNode] = parentItem?.childNodes ?? structure.atomTreeController.rootNodes
  let insertIndex: Int = siblings.firstIndex(where: { $0 === group }) ?? siblings.count
  let children: [SKAtomTreeNode] = group.childNodes
  
  if group.styleOverride != .inherit
  {
    for child in children where child.styleOverride == .inherit
    {
      child.styleOverride = group.styleOverride
      child.styleScaleFactor = group.styleScaleFactor
    }
  }
  
  structure.atomTreeController.removeNode(group)
  group.childNodes = []
  for (offset, child) in children.enumerated()
  {
    child.parentNode = nil
    structure.atomTreeController.insertNode(child, inItem: parentItem, atIndex: insertIndex + offset)
  }
  structure.atomTreeController.tag()
  structure.atomTreeController.updateFilteredNodes()
  
  ctx.dirtyNonCurrentAOStructures[ObjectIdentifier(structure)] = structure
  ctx.markDirty([.appearance, .visibility], structure: structure)
  ctx.flushIfNotBatched()
  return pyNone()
}

private let pyCameraFocus: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = PythonBridgeRegistry.shared.currentContext(),
        let camera: RKCamera = ctx.activeProject?.renderCamera else
  {
    return pySetError(PyExc_RuntimeError, "No active camera in the current project")
  }
  guard let args = args, PyTuple_Size(args) >= 2,
        let structIdx: Int = extractInt(PyTuple_GetItem(args, 0)),
        let atomIndices: [Int] = extractIntArray(PyTuple_GetItem(args, 1)) else
  {
    return pySetError(PyExc_TypeError, "camera_focus(structure_index, atom_indices, frame=-1) expected")
  }
  let frame: Int = (PyTuple_Size(args) >= 3 ? extractInt(PyTuple_GetItem(args, 2)) : nil) ?? -1
  guard let structure: Structure = ctx.structure(at: structIdx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Invalid structure index \(structIdx) or frame \(frame)")
  }
  
  let leaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
  var atoms: [SKAsymmetricAtom] = []
  atoms.reserveCapacity(atomIndices.count)
  for idx in atomIndices where idx >= 0 && idx < leaves.count
  {
    atoms.append(leaves[idx].representedObject)
  }
  guard let box: SKBoundingBox = worldBoundingBox(for: atoms, in: structure) else
  {
    return pySetError(PyExc_ValueError, "No atoms to focus on")
  }
  camera.focus(on: box)
  ctx.markDirty(.camera)
  ctx.flushIfNotBatched()
  return pyNone()
}

// MARK: - Building Blocks, Zeolite CBUs, Natural Tiles & Coordination Polyhedra C-API

@discardableResult
private func ensurePolyhedraMeshBuilt(for structure: Structure, preferredMode: String = "auto") -> Bool
{
  guard let coordinates: SKBuildingBlockAssigner.Coordinates = structure.buildingBlockCoordinates else { return false }
  if case .nonPeriodic = coordinates { return false }
  
  let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map { $0.representedObject }
  guard !asymmetricAtoms.isEmpty else { return false }
  let bonds: [SKBondNode] = structure.bondSetController.bonds.isEmpty ? structure.computeBonds() : structure.bondSetController.bonds
  
  let lowerMode: String = preferredMode.lowercased()
  let wantsZeoliteTiles: Bool = (lowerMode == "zeolite") ||
    (lowerMode == "auto" && SKBuildingBlockAssigner.schemes(for: structure.chemicalMaterialType).contains(.secondaryBuildingUnits))
  let wantsZIFTiles: Bool = (lowerMode == "zif") || (lowerMode == "auto" && structure.chemicalMaterialType == .zif)
  let wantsPerovskite: Bool = (lowerMode == "perovskite") || (lowerMode == "auto" && structure.chemicalMaterialType == .perovskite)
  
  if wantsZeoliteTiles || wantsZIFTiles
  {
    let net: SKNaturalTilingAssigner.ExtractedNet? = wantsZeoliteTiles
      ? SKNaturalTilingAssigner.extractNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
      : SKNaturalTilingAssigner.extractZIFNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
    if let net: SKNaturalTilingAssigner.ExtractedNet = net,
       let mapped: SKNaturalTilingAssigner.MappedTiling = SKNaturalTilingAssigner.compute(extractedNet: net)
    {
      structure.setNaturalTilingPolyhedra(mapped,
                                          colors: structure.polyhedraSavedColors,
                                          visibleTypeIndices: structure.polyhedraSavedVisibleIndices)
      return !structure.polyhedraDrawRanges.isEmpty
    }
  }
  
  let mappedCoord: SKCoordinationPolyhedraAssigner.MappedPolyhedra? = wantsPerovskite
    ? SKCoordinationPolyhedraAssigner.computePerovskiteOctahedra(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
    : SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
  if let mappedCoord: SKCoordinationPolyhedraAssigner.MappedPolyhedra = mappedCoord
  {
    structure.setCoordinationPolyhedra(mappedCoord,
                                       colors: structure.polyhedraSavedColors,
                                       visibleTypeIndices: structure.polyhedraSavedVisibleIndices)
    return !structure.polyhedraDrawRanges.isEmpty
  }
  return false
}

private let pyAssignBuildingBlocks: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = PythonBridgeRegistry.shared.currentContext() else
  {
    return pySetError(PyExc_RuntimeError, "No active iRASPA window context")
  }
  guard let args = args, PyTuple_Size(args) >= 1,
        let structIdx: Int = extractInt(PyTuple_GetItem(args, 0)) else
  {
    return pySetError(PyExc_TypeError, "assign_building_blocks(structure_index, scheme='auto', frame=-1) expected")
  }
  let schemeRaw: String = (PyTuple_Size(args) >= 2 ? extractString(PyTuple_GetItem(args, 1)) : nil) ?? "auto"
  let frame: Int = (PyTuple_Size(args) >= 3 ? extractInt(PyTuple_GetItem(args, 2)) : nil) ?? -1
  guard let structure: Structure = ctx.structure(at: structIdx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Invalid structure index \(structIdx) or frame \(frame)")
  }
  guard let coordinates: SKBuildingBlockAssigner.Coordinates = structure.buildingBlockCoordinates else
  {
    return pyBool(false)
  }
  
  let explicitSchemes: [SKBuildingBlockAssigner.Scheme]?
  switch schemeRaw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "-", with: "_").replacingOccurrences(of: " ", with: "_")
  {
  case "", "auto", "default":
    explicitSchemes = nil
  case "sbu", "sbus", "secondary_building_units":
    explicitSchemes = [.secondaryBuildingUnits]
  case "cbu", "cbus", "composite_building_units":
    explicitSchemes = [.compositeBuildingUnits]
  case "mof", "metal_organic", "nodes_and_linkers":
    explicitSchemes = [.metalOrganic]
  case "cof", "covalent_organic":
    explicitSchemes = [.covalentOrganic]
  case "perovskite":
    explicitSchemes = [.perovskite]
  case "pieces", "molecules":
    explicitSchemes = [.pieces]
  default:
    return pySetError(PyExc_ValueError, "Unknown scheme '\(schemeRaw)'. Expected 'auto', 'sbu', 'cbu', 'mof', 'cof', 'perovskite', or 'pieces'.")
  }
  
  let oldLeaves: [SKAtomTreeNode] = structure.atomTreeController.flattenedLeafNodes()
  guard !oldLeaves.isEmpty else { return pyBool(false) }
  var styleByAtom: [ObjectIdentifier: (style: SKAtomGroupStyleOverride, scale: Double)] = [:]
  for leaf in oldLeaves where leaf.styleOverride != .inherit || leaf.styleScaleFactor != 1.0
  {
    styleByAtom[ObjectIdentifier(leaf.representedObject)] = (leaf.styleOverride, leaf.styleScaleFactor)
  }
  
  let asymmetricAtoms: [SKAsymmetricAtom] = oldLeaves.map { $0.representedObject }
  let bonds: [SKBondNode] = structure.bondSetController.bonds.isEmpty ? structure.computeBonds() : structure.bondSetController.bonds
  
  let builtRoots: [SKAtomTreeNode]?
  if let explicitSchemes: [SKBuildingBlockAssigner.Scheme] = explicitSchemes
  {
    builtRoots = SKBuildingBlockAssigner.build(from: asymmetricAtoms, bonds: bonds, schemes: explicitSchemes, materialType: structure.chemicalMaterialType, coordinates: coordinates)
  }
  else
  {
    builtRoots = SKBuildingBlockAssigner.build(from: asymmetricAtoms, bonds: bonds, materialType: structure.chemicalMaterialType, coordinates: coordinates)
  }
  guard let newRoots: [SKAtomTreeNode] = builtRoots, !newRoots.isEmpty else
  {
    return pyBool(false)
  }
  
  func restoreLeafStyles(_ nodes: [SKAtomTreeNode])
  {
    for node in nodes
    {
      if !node.isGroup, let saved = styleByAtom[ObjectIdentifier(node.representedObject)]
      {
        node.styleOverride = saved.style
        node.styleScaleFactor = saved.scale
      }
      if !node.childNodes.isEmpty
      {
        restoreLeafStyles(node.childNodes)
      }
    }
  }
  restoreLeafStyles(newRoots)
  
  structure.atomTreeController.rootNodes = newRoots
  structure.atomTreeController.selectedTreeNodes = []
  structure.atomTreeController.tag()
  structure.atomTreeController.updateFilteredNodes()
  SKBuildingBlockAssigner.reorderBonds(of: structure.bondSetController)
  structure.invalidatePolyhedraCache()
  
  ctx.dirtyNonCurrentAOStructures[ObjectIdentifier(structure)] = structure
  ctx.markDirty([.appearance, .visibility], structure: structure)
  ctx.flushIfNotBatched()
  return pyBool(true)
}

private let pyDetectCBUs: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = PythonBridgeRegistry.shared.currentContext() else
  {
    return pySetError(PyExc_RuntimeError, "No active iRASPA window context")
  }
  guard let args = args, PyTuple_Size(args) >= 1,
        let structIdx: Int = extractInt(PyTuple_GetItem(args, 0)) else
  {
    return pySetError(PyExc_TypeError, "detect_cbus(structure_index, frame=-1) expected")
  }
  let frame: Int = (PyTuple_Size(args) >= 2 ? extractInt(PyTuple_GetItem(args, 1)) : nil) ?? -1
  guard let structure: Structure = ctx.structure(at: structIdx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Invalid structure index \(structIdx) or frame \(frame)")
  }
  guard let coordinates: SKBuildingBlockAssigner.Coordinates = structure.buildingBlockCoordinates else
  {
    return PyList_New(0)
  }
  
  let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map { $0.representedObject }
  let bonds: [SKBondNode] = structure.bondSetController.bonds.isEmpty ? structure.computeBonds() : structure.bondSetController.bonds
  let detected: [SKBuildingBlockAssigner.DetectedCBU] = SKBuildingBlockAssigner.detectZeoliteCBUs(from: asymmetricAtoms, bonds: bonds, coordinates: coordinates)
  
  guard let list: PyObjPtr = PyList_New(detected.count) else { return nil }
  for (i, cbu) in detected.enumerated()
  {
    guard let dict: PyObjPtr = __PyDict_New() else { __Py_DecRef(list); return nil }
    pyDictSet(dict, "symbol", pyString(cbu.symbol))
    pyDictSet(dict, "face_symbol", pyString(cbu.faceSymbol))
    pyDictSet(dict, "description", pyString(cbu.unitDescription))
    pyDictSet(dict, "size", pyInt(cbu.size))
    pyDictSet(dict, "count", pyInt(cbu.occurrenceCount))
    
    if let atomIdxList: PyObjPtr = PyList_New(cbu.asymmetricAtomIndices.count)
    {
      for (k, idx) in cbu.asymmetricAtomIndices.enumerated()
      {
        if let v: PyObjPtr = pyInt(idx) { __PyList_SetItem(atomIdxList, k, v) }
      }
      pyDictSet(dict, "atom_indices", atomIdxList)
    }
    if let occList: PyObjPtr = PyList_New(cbu.occurrenceAsymmetricAtomIndices.count)
    {
      for (k, occ) in cbu.occurrenceAsymmetricAtomIndices.enumerated()
      {
        if let sub: PyObjPtr = PyList_New(occ.count)
        {
          for (m, idx) in occ.enumerated()
          {
            if let v: PyObjPtr = pyInt(idx) { __PyList_SetItem(sub, m, v) }
          }
          __PyList_SetItem(occList, k, sub)
        }
      }
      pyDictSet(dict, "occurrences", occList)
    }
    __PyList_SetItem(list, i, dict)
  }
  return list
}

private let pyGetTiles: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = PythonBridgeRegistry.shared.currentContext() else
  {
    return pySetError(PyExc_RuntimeError, "No active iRASPA window context")
  }
  guard let args = args, PyTuple_Size(args) >= 1,
        let structIdx: Int = extractInt(PyTuple_GetItem(args, 0)) else
  {
    return pySetError(PyExc_TypeError, "get_tiles(structure_index, mode='auto', frame=-1) expected")
  }
  let mode: String = (PyTuple_Size(args) >= 2 ? extractString(PyTuple_GetItem(args, 1)) : nil) ?? "auto"
  let frame: Int = (PyTuple_Size(args) >= 3 ? extractInt(PyTuple_GetItem(args, 2)) : nil) ?? -1
  guard let structure: Structure = ctx.structure(at: structIdx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Invalid structure index \(structIdx) or frame \(frame)")
  }
  guard let coordinates: SKBuildingBlockAssigner.Coordinates = structure.buildingBlockCoordinates else
  {
    return pyNone()
  }
  if case .nonPeriodic = coordinates { return pyNone() }
  
  let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map { $0.representedObject }
  guard !asymmetricAtoms.isEmpty else { return pyNone() }
  let bonds: [SKBondNode] = structure.bondSetController.bonds.isEmpty ? structure.computeBonds() : structure.bondSetController.bonds
  
  let lower: String = mode.lowercased()
  let extractedNet: SKNaturalTilingAssigner.ExtractedNet?
  if lower == "zif"
  {
    extractedNet = SKNaturalTilingAssigner.extractZIFNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
  }
  else if lower == "zeolite"
  {
    extractedNet = SKNaturalTilingAssigner.extractNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
  }
  else
  {
    if structure.chemicalMaterialType == .zif
    {
      extractedNet = SKNaturalTilingAssigner.extractZIFNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
        ?? SKNaturalTilingAssigner.extractNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
    }
    else
    {
      extractedNet = SKNaturalTilingAssigner.extractNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
        ?? SKNaturalTilingAssigner.extractZIFNet(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
    }
  }
  
  guard let net: SKNaturalTilingAssigner.ExtractedNet = extractedNet,
        let mapped: SKNaturalTilingAssigner.MappedTiling = SKNaturalTilingAssigner.compute(extractedNet: net) else
  {
    return pyNone()
  }
  
  let tiling: SKNaturalTilingAssigner.NaturalTiling = mapped.tiling
  if structure.polyhedraDrawRanges.count != tiling.tileTypes.count || !structure.polyhedraMatchesCurrentCellTransform
  {
    structure.setNaturalTilingPolyhedra(mapped,
                                        colors: structure.polyhedraSavedColors,
                                        visibleTypeIndices: structure.polyhedraSavedVisibleIndices)
    ctx.renderTabController?.reloadPolyhedraData()
  }
  
  guard let dict: PyObjPtr = __PyDict_New() else { return nil }
  pyDictSet(dict, "signature", pyString(tiling.signature))
  pyDictSet(dict, "is_space_filling", pyBool(tiling.isSpaceFilling))
  pyDictSet(dict, "transitivity", pyTuple4(Double(tiling.transitivity.x), Double(tiling.transitivity.y), Double(tiling.transitivity.z), Double(tiling.transitivity.w)))
  
  if let typeList: PyObjPtr = PyList_New(tiling.tileTypes.count)
  {
    for (typeIdx, tileType) in tiling.tileTypes.enumerated()
    {
      guard let td: PyObjPtr = __PyDict_New() else { __Py_DecRef(typeList); __Py_DecRef(dict); return nil }
      pyDictSet(td, "index", pyInt(typeIdx))
      pyDictSet(td, "code", pyString(tileType.knownCode ?? ""))
      pyDictSet(td, "face_symbol", pyString(tileType.faceSymbol))
      pyDictSet(td, "vertices", pyInt(tileType.vertexCount))
      pyDictSet(td, "edges", pyInt(tileType.edgeCount))
      pyDictSet(td, "faces", pyInt(tileType.faceCount))
      pyDictSet(td, "count", pyInt(tileType.countPerUnitCell))
      pyDictSet(td, "volume", pyDouble(tileType.averageVolume))
      
      let rangeVisible: Bool = typeIdx < structure.polyhedraDrawRanges.count
        ? (structure.drawPolyhedra && structure.polyhedraDrawRanges[typeIdx].isVisible)
        : false
      pyDictSet(td, "visible", pyBool(rangeVisible))
      
      let color: NSColor
      if typeIdx < structure.polyhedraDrawRanges.count
      {
        let c: SIMD4<Float> = structure.polyhedraDrawRanges[typeIdx].color
        color = NSColor(calibratedRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: CGFloat(c.w))
      }
      else
      {
        color = Structure.defaultTilePolyhedronColor(at: typeIdx)
      }
      pyDictSet(td, "color", nsColorToTuple(color))
      
      let atomIndices: [Int] = typeIdx < mapped.tileTypeAsymmetricAtomIndices.count ? mapped.tileTypeAsymmetricAtomIndices[typeIdx] : []
      if let idxList: PyObjPtr = PyList_New(atomIndices.count)
      {
        for (k, aIdx) in atomIndices.enumerated()
        {
          if let v: PyObjPtr = pyInt(aIdx) { __PyList_SetItem(idxList, k, v) }
        }
        pyDictSet(td, "atom_indices", idxList)
      }
      __PyList_SetItem(typeList, typeIdx, td)
    }
    pyDictSet(dict, "tile_types", typeList)
  }
  return dict
}

private let pyGetPolyhedra: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = PythonBridgeRegistry.shared.currentContext() else
  {
    return pySetError(PyExc_RuntimeError, "No active iRASPA window context")
  }
  guard let args = args, PyTuple_Size(args) >= 1,
        let structIdx: Int = extractInt(PyTuple_GetItem(args, 0)) else
  {
    return pySetError(PyExc_TypeError, "get_polyhedra(structure_index, mode='auto', frame=-1) expected")
  }
  let mode: String = (PyTuple_Size(args) >= 2 ? extractString(PyTuple_GetItem(args, 1)) : nil) ?? "auto"
  let frame: Int = (PyTuple_Size(args) >= 3 ? extractInt(PyTuple_GetItem(args, 2)) : nil) ?? -1
  guard let structure: Structure = ctx.structure(at: structIdx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Invalid structure index \(structIdx) or frame \(frame)")
  }
  guard let coordinates: SKBuildingBlockAssigner.Coordinates = structure.buildingBlockCoordinates else
  {
    return PyList_New(0)
  }
  if case .nonPeriodic = coordinates { return PyList_New(0) }
  
  let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map { $0.representedObject }
  guard !asymmetricAtoms.isEmpty else { return PyList_New(0) }
  let bonds: [SKBondNode] = structure.bondSetController.bonds.isEmpty ? structure.computeBonds() : structure.bondSetController.bonds
  
  let lower: String = mode.lowercased()
  let mapped: SKCoordinationPolyhedraAssigner.MappedPolyhedra?
  if lower == "perovskite" || (lower == "auto" && structure.chemicalMaterialType == .perovskite)
  {
    mapped = SKCoordinationPolyhedraAssigner.computePerovskiteOctahedra(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
      ?? SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
  }
  else
  {
    mapped = SKCoordinationPolyhedraAssigner.computeMetalCoordinationPolyhedra(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
      ?? SKCoordinationPolyhedraAssigner.computePerovskiteOctahedra(from: asymmetricAtoms, cell: structure.cell, bonds: bonds, coordinates: coordinates)
  }
  
  guard let polyhedra: SKCoordinationPolyhedraAssigner.MappedPolyhedra = mapped else
  {
    return PyList_New(0)
  }
  
  if structure.polyhedraDrawRanges.count != polyhedra.polyhedronTypes.count || !structure.polyhedraMatchesCurrentCellTransform
  {
    structure.setCoordinationPolyhedra(polyhedra,
                                       colors: structure.polyhedraSavedColors,
                                       visibleTypeIndices: structure.polyhedraSavedVisibleIndices)
    ctx.renderTabController?.reloadPolyhedraData()
  }
  
  guard let list: PyObjPtr = PyList_New(polyhedra.polyhedronTypes.count) else { return nil }
  for (typeIdx, polyType) in polyhedra.polyhedronTypes.enumerated()
  {
    guard let pd: PyObjPtr = __PyDict_New() else { __Py_DecRef(list); return nil }
    pyDictSet(pd, "index", pyInt(typeIdx))
    pyDictSet(pd, "label", pyString(polyType.label))
    pyDictSet(pd, "center_element", pyString(elementSymbol(for: polyType.centerAtomicNumber)))
    pyDictSet(pd, "coordination_number", pyInt(polyType.coordinationNumber))
    pyDictSet(pd, "count", pyInt(polyType.countPerUnitCell))
    pyDictSet(pd, "volume", pyDouble(polyType.averageVolume))
    pyDictSet(pd, "bond_length", pyDouble(polyType.averageBondLength))
    
    let rangeVisible: Bool = typeIdx < structure.polyhedraDrawRanges.count
      ? (structure.drawPolyhedra && structure.polyhedraDrawRanges[typeIdx].isVisible)
      : false
    pyDictSet(pd, "visible", pyBool(rangeVisible))
    
    let color: NSColor
    if typeIdx < structure.polyhedraDrawRanges.count
    {
      let c: SIMD4<Float> = structure.polyhedraDrawRanges[typeIdx].color
      color = NSColor(calibratedRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: CGFloat(c.w))
    }
    else
    {
      color = Structure.defaultTilePolyhedronColor(at: typeIdx)
    }
    pyDictSet(pd, "color", nsColorToTuple(color))
    
    if let idxList: PyObjPtr = PyList_New(polyType.asymmetricAtomIndices.count)
    {
      for (k, aIdx) in polyType.asymmetricAtomIndices.enumerated()
      {
        if let v: PyObjPtr = pyInt(aIdx) { __PyList_SetItem(idxList, k, v) }
      }
      pyDictSet(pd, "atom_indices", idxList)
    }
    __PyList_SetItem(list, typeIdx, pd)
  }
  return list
}

private let pySetPolyhedronTypeProp: PyCFunction = { _, args in
  guard let ctx: PythonBridgeContext = PythonBridgeRegistry.shared.currentContext() else
  {
    return pySetError(PyExc_RuntimeError, "No active iRASPA window context")
  }
  guard let args = args, PyTuple_Size(args) >= 4,
        let structIdx: Int = extractInt(PyTuple_GetItem(args, 0)),
        let typeIdx: Int = extractInt(PyTuple_GetItem(args, 1)),
        let prop: String = extractString(PyTuple_GetItem(args, 2)),
        let valueObj: PyObjPtr = PyTuple_GetItem(args, 3) else
  {
    return pySetError(PyExc_TypeError, "set_polyhedron_type_prop(structure_index, type_index, prop, value, frame=-1) expected")
  }
  let frame: Int = (PyTuple_Size(args) >= 5 ? extractInt(PyTuple_GetItem(args, 4)) : nil) ?? -1
  guard let structure: Structure = ctx.structure(at: structIdx, frame: frame) else
  {
    return pySetError(PyExc_IndexError, "Invalid structure index \(structIdx) or frame \(frame)")
  }
  
  if structure.polyhedraDrawRanges.isEmpty || !structure.polyhedraMatchesCurrentCellTransform
  {
    ensurePolyhedraMeshBuilt(for: structure)
  }
  guard typeIdx >= 0 && typeIdx < structure.polyhedraDrawRanges.count else
  {
    return pySetError(PyExc_IndexError, "Polyhedron/tile type index \(typeIdx) out of range (count: \(structure.polyhedraDrawRanges.count))")
  }
  
  switch prop.lowercased()
  {
  case "visible":
    guard let visible: Bool = extractBool(valueObj) else { return pySetError(PyExc_TypeError, "visible must be a bool") }
    structure.polyhedraDrawRanges[typeIdx].isVisible = visible
    let anyVisible: Bool = structure.polyhedraDrawRanges.contains { $0.isVisible }
    structure.drawPolyhedra = anyVisible
    structure.polyhedraSavedVisibleIndices = Set(structure.polyhedraDrawRanges.indices.filter { structure.polyhedraDrawRanges[$0].isVisible })
  case "solo":
    for idx in structure.polyhedraDrawRanges.indices
    {
      structure.polyhedraDrawRanges[idx].isVisible = (idx == typeIdx)
    }
    structure.drawPolyhedra = true
    structure.polyhedraSavedVisibleIndices = [typeIdx]
  case "color":
    let nsColor: NSColor
    if pyIsNone(valueObj)
    {
      nsColor = Structure.defaultTilePolyhedronColor(at: typeIdx)
    }
    else if let c: NSColor = extractColor(valueObj)
    {
      nsColor = c
    }
    else
    {
      return pySetError(PyExc_ValueError, "color must be a color name, '#RRGGBB', (r, g, b[, a]), or None")
    }
    structure.polyhedraDrawRanges[typeIdx].color = SIMD4<Float>(color: nsColor)
    structure.polyhedraSavedColors = structure.polyhedraDrawRanges.map { range in
      NSColor(calibratedRed: CGFloat(range.color.x), green: CGFloat(range.color.y), blue: CGFloat(range.color.z), alpha: CGFloat(range.color.w))
    }
  default:
    return pySetError(PyExc_AttributeError, "Unknown polyhedron type property '\(prop)'")
  }
  
  ctx.renderTabController?.reloadPolyhedraData()
  ctx.markDirty(.appearance, structure: structure)
  ctx.flushIfNotBatched()
  return pyNone()
}

// MARK: - Module Registration

private let nativeModuleName: UnsafeMutablePointer<Int8>! = strdup("_iraspa_native")

private var nativeModuleMethods: [PyMethodDef] = [
  PyMethodDef(ml_name: strdup("begin_batch"),          ml_meth: pyBeginBatch,          ml_flags: Int32(METH_NOARGS),  ml_doc: nil),
  PyMethodDef(ml_name: strdup("end_batch"),            ml_meth: pyEndBatch,            ml_flags: Int32(METH_NOARGS),  ml_doc: nil),
  PyMethodDef(ml_name: strdup("begin_all_frames"),     ml_meth: pyBeginAllFrames,      ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("end_all_frames"),       ml_meth: pyEndAllFrames,        ml_flags: Int32(METH_NOARGS),  ml_doc: nil),
  PyMethodDef(ml_name: strdup("update"),               ml_meth: pyUpdate,              ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("get_project_info"),     ml_meth: pyGetProjectInfo,      ml_flags: Int32(METH_NOARGS),  ml_doc: nil),
  PyMethodDef(ml_name: strdup("get_movie_info"),       ml_meth: pyGetMovieInfo,        ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("set_active_structure"), ml_meth: pySetActiveStructure,  ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("set_movie_frame"),      ml_meth: pySetMovieFrame,       ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("set_frame"),            ml_meth: pySetFrame,            ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("set_fps"),              ml_meth: pySetFPS,              ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("movie_control"),        ml_meth: pyMovieControl,        ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("get_paths"),            ml_meth: pyGetPaths,            ml_flags: Int32(METH_NOARGS),  ml_doc: nil),
  PyMethodDef(ml_name: strdup("resolve_path"),         ml_meth: pyResolvePath,         ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("set_cwd"),              ml_meth: pySetCwd,              ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("choose_folder"),        ml_meth: pyChooseFolder,        ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("save_panel"),           ml_meth: pySavePanel,           ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("open_panel"),           ml_meth: pyOpenPanel,           ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("load_structure"),       ml_meth: pyLoadStructure,       ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("write_structure"),      ml_meth: pyWriteStructure,      ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("delete_structure"),     ml_meth: pyDeleteStructure,     ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("get_structure_info"),   ml_meth: pyGetStructureInfo,    ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("set_structure_prop"),   ml_meth: pySetStructureProp,    ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("get_cell_info"),        ml_meth: pyGetCellInfo,         ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("recompute_bonds"),      ml_meth: pyRecomputeBonds,      ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("rebuild_ribbon"),       ml_meth: pyRebuildRibbon,       ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("select_atoms"),         ml_meth: pySelectAtoms,         ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("get_atom_attr"),        ml_meth: pyGetAtomAttr,         ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("set_atom_attr"),        ml_meth: pySetAtomAttr,         ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("move_atoms_by"),        ml_meth: pyMoveAtomsBy,         ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("move_atoms_mat4"),      ml_meth: pyMoveAtomsMat4,       ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("rotate_atoms"),         ml_meth: pyRotateAtoms,         ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("atom_center"),          ml_meth: pyAtomCenter,          ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("atom_minmax"),          ml_meth: pyAtomMinMax,          ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("atom_rmsd"),            ml_meth: pyAtomRMSD,            ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("atom_fit"),             ml_meth: pyAtomFit,             ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("atom_contacts"),        ml_meth: pyAtomContacts,        ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("atom_hbonds"),          ml_meth: pyAtomHBonds,          ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("atom_sasa"),            ml_meth: pyAtomSASA,            ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("atom_rmsf"),            ml_meth: pyAtomRMSF,            ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("movie_style"),          ml_meth: pyMovieStyle,          ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("measure_geometry"),     ml_meth: pyMeasureGeometry,     ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("measure_series"),       ml_meth: pyMeasureSeries,       ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("render_picture"),       ml_meth: pyRenderPicture,       ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("set_selection"),        ml_meth: pySetSelection,        ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("get_camera_info"),      ml_meth: pyGetCameraInfo,       ml_flags: Int32(METH_NOARGS),  ml_doc: nil),
  PyMethodDef(ml_name: strdup("set_camera_prop"),      ml_meth: pySetCameraProp,       ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("camera_rotate"),        ml_meth: pyCameraRotate,        ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("camera_zoom"),          ml_meth: pyCameraZoom,          ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("camera_reset"),         ml_meth: pyCameraReset,         ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("camera_focus"),         ml_meth: pyCameraFocus,         ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("list_groups"),          ml_meth: pyListGroups,          ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("set_group_prop"),       ml_meth: pySetGroupProp,        ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("create_group"),         ml_meth: pyCreateGroup,         ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("ungroup"),              ml_meth: pyUngroup,             ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("assign_building_blocks"), ml_meth: pyAssignBuildingBlocks, ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("detect_cbus"),          ml_meth: pyDetectCBUs,          ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("get_tiles"),            ml_meth: pyGetTiles,            ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("get_polyhedra"),        ml_meth: pyGetPolyhedra,        ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef(ml_name: strdup("set_polyhedron_type_prop"), ml_meth: pySetPolyhedronTypeProp, ml_flags: Int32(METH_VARARGS), ml_doc: nil),
  PyMethodDef()
]

private var nativeModuleDef: PyModuleDef = PyModuleDef(
  m_base: PyModuleDef_Base(),
  m_name: nativeModuleName,
  m_doc: nil,
  m_size: -1,
  m_methods: nativeModuleMethods.withUnsafeMutableBufferPointer { $0.baseAddress },
  m_slots: nil,
  m_traverse: nil,
  m_clear: nil,
  m_free: nil
)

private let PyInit_iRASPANativeModule: @convention(c) () -> UnsafeMutablePointer<PyObject>? = {
  return PyModule_Create2(&nativeModuleDef, 1013)
}

private var didRegisterNativeModule: Bool = false

func initPythonModuleiRASPA()
{
  guard !didRegisterNativeModule else { return }
  didRegisterNativeModule = true
  PyImport_AppendInittab(nativeModuleName, PyInit_iRASPANativeModule)
}
