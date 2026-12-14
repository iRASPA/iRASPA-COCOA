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
import simd
import RenderKit
import iRASPAKit
import MathKit
import SymmetryKit
import SimulationKit
import LogViewKit

// representedStructure is a object that confirms to:
// (1) AtomVisualAppearanceViewer
// (2) BondVisualAppearanceViewer
// (3) UnitCellVisualAppearanceViewer
// (4) AdsorptionSurfaceVisualAppearanceViewer
//
// Objects that conform to these protocols are:
// (1) SceneList (to view/edit all containing structures)
// (2) Scene (to view/edit all movies in the scene)
// (3) Movie (to view/edit all structures in the movie)
// (4) A subclass of Structure (to view/edit the structure)

// The representedStructure can be nil, when nothing is selected.
// This is shown as an view with all controls disabled.


class StructureAppearanceDetailViewController: NSViewController, NSOutlineViewDelegate, WindowControllerConsumer, ProjectConsumer
{
  @IBOutlet weak var appearanceOutlineView: NSStaticViewBasedOutlineView?
  
  weak var windowController: iRASPAWindowController?
  
  // MARK: protocol ProjectConsumer
  // =====================================================================
  
  weak var proxyProject: ProjectTreeNode?
  
  var iRASPAObjects: [iRASPAObject] = []
    
  var heights : [String : CGFloat] = [:]
  private var rowHeightCacheWidth: CGFloat = 0
  private weak var activeSliderControl: AnyObject? = nil
  private var activeSliderUndoSnapshots: [(object: Object, snapshot: ObjectAppearanceSnapshot)]? = nil

  struct PrimitiveAppearanceSnapshot
  {
    let primitiveTransformationMatrix: double3x3
    let primitiveOrientation: simd_quatd
    let primitiveRotationDelta: Double
    let primitiveOpacity: Double
    let primitiveIsCapped: Bool
    let primitiveIsFractional: Bool
    let primitiveNumberOfSides: Int
    let primitiveThickness: Double
    let primitiveHue: Double
    let primitiveSaturation: Double
    let primitiveValue: Double
    let primitiveSelectionStyle: RKSelectionStyle
    let primitiveSelectionScaling: Double
    let primitiveSelectionStripesDensity: Double
    let primitiveSelectionStripesFrequency: Double
    let primitiveSelectionWorleyNoise3DFrequency: Double
    let primitiveSelectionWorleyNoise3DJitter: Double
    let primitiveSelectionIntensity: Double
    let primitiveFrontSideHDR: Bool
    let primitiveFrontSideHDRExposure: Double
    let primitiveFrontSideAmbientColor: NSColor
    let primitiveFrontSideDiffuseColor: NSColor
    let primitiveFrontSideSpecularColor: NSColor
    let primitiveFrontSideAmbientIntensity: Double
    let primitiveFrontSideDiffuseIntensity: Double
    let primitiveFrontSideSpecularIntensity: Double
    let primitiveFrontSideShininess: Double
    let primitiveBackSideHDR: Bool
    let primitiveBackSideHDRExposure: Double
    let primitiveBackSideAmbientColor: NSColor
    let primitiveBackSideDiffuseColor: NSColor
    let primitiveBackSideSpecularColor: NSColor
    let primitiveBackSideAmbientIntensity: Double
    let primitiveBackSideDiffuseIntensity: Double
    let primitiveBackSideSpecularIntensity: Double
    let primitiveBackSideShininess: Double

    init(primitive: Primitive)
    {
      self.primitiveTransformationMatrix = primitive.primitiveTransformationMatrix
      self.primitiveOrientation = primitive.primitiveOrientation
      self.primitiveRotationDelta = primitive.primitiveRotationDelta
      self.primitiveOpacity = primitive.primitiveOpacity
      self.primitiveIsCapped = primitive.primitiveIsCapped
      self.primitiveIsFractional = primitive.primitiveIsFractional
      self.primitiveNumberOfSides = primitive.primitiveNumberOfSides
      self.primitiveThickness = primitive.primitiveThickness
      self.primitiveHue = primitive.primitiveHue
      self.primitiveSaturation = primitive.primitiveSaturation
      self.primitiveValue = primitive.primitiveValue
      self.primitiveSelectionStyle = primitive.primitiveSelectionStyle
      self.primitiveSelectionScaling = primitive.primitiveSelectionScaling
      self.primitiveSelectionStripesDensity = primitive.primitiveSelectionStripesDensity
      self.primitiveSelectionStripesFrequency = primitive.primitiveSelectionStripesFrequency
      self.primitiveSelectionWorleyNoise3DFrequency = primitive.primitiveSelectionWorleyNoise3DFrequency
      self.primitiveSelectionWorleyNoise3DJitter = primitive.primitiveSelectionWorleyNoise3DJitter
      self.primitiveSelectionIntensity = primitive.primitiveSelectionIntensity
      self.primitiveFrontSideHDR = primitive.primitiveFrontSideHDR
      self.primitiveFrontSideHDRExposure = primitive.primitiveFrontSideHDRExposure
      self.primitiveFrontSideAmbientColor = primitive.primitiveFrontSideAmbientColor
      self.primitiveFrontSideDiffuseColor = primitive.primitiveFrontSideDiffuseColor
      self.primitiveFrontSideSpecularColor = primitive.primitiveFrontSideSpecularColor
      self.primitiveFrontSideAmbientIntensity = primitive.primitiveFrontSideAmbientIntensity
      self.primitiveFrontSideDiffuseIntensity = primitive.primitiveFrontSideDiffuseIntensity
      self.primitiveFrontSideSpecularIntensity = primitive.primitiveFrontSideSpecularIntensity
      self.primitiveFrontSideShininess = primitive.primitiveFrontSideShininess
      self.primitiveBackSideHDR = primitive.primitiveBackSideHDR
      self.primitiveBackSideHDRExposure = primitive.primitiveBackSideHDRExposure
      self.primitiveBackSideAmbientColor = primitive.primitiveBackSideAmbientColor
      self.primitiveBackSideDiffuseColor = primitive.primitiveBackSideDiffuseColor
      self.primitiveBackSideSpecularColor = primitive.primitiveBackSideSpecularColor
      self.primitiveBackSideAmbientIntensity = primitive.primitiveBackSideAmbientIntensity
      self.primitiveBackSideDiffuseIntensity = primitive.primitiveBackSideDiffuseIntensity
      self.primitiveBackSideSpecularIntensity = primitive.primitiveBackSideSpecularIntensity
      self.primitiveBackSideShininess = primitive.primitiveBackSideShininess
    }

    func apply(to primitive: Primitive)
    {
      primitive.primitiveTransformationMatrix = self.primitiveTransformationMatrix
      primitive.primitiveOrientation = self.primitiveOrientation
      primitive.primitiveRotationDelta = self.primitiveRotationDelta
      primitive.primitiveOpacity = self.primitiveOpacity
      primitive.primitiveIsCapped = self.primitiveIsCapped
      primitive.primitiveIsFractional = self.primitiveIsFractional
      primitive.primitiveNumberOfSides = self.primitiveNumberOfSides
      primitive.primitiveThickness = self.primitiveThickness
      primitive.primitiveHue = self.primitiveHue
      primitive.primitiveSaturation = self.primitiveSaturation
      primitive.primitiveValue = self.primitiveValue
      primitive.primitiveSelectionStyle = self.primitiveSelectionStyle
      primitive.primitiveSelectionScaling = self.primitiveSelectionScaling
      primitive.primitiveSelectionStripesDensity = self.primitiveSelectionStripesDensity
      primitive.primitiveSelectionStripesFrequency = self.primitiveSelectionStripesFrequency
      primitive.primitiveSelectionWorleyNoise3DFrequency = self.primitiveSelectionWorleyNoise3DFrequency
      primitive.primitiveSelectionWorleyNoise3DJitter = self.primitiveSelectionWorleyNoise3DJitter
      primitive.primitiveSelectionIntensity = self.primitiveSelectionIntensity
      primitive.primitiveFrontSideHDR = self.primitiveFrontSideHDR
      primitive.primitiveFrontSideHDRExposure = self.primitiveFrontSideHDRExposure
      primitive.primitiveFrontSideAmbientColor = self.primitiveFrontSideAmbientColor
      primitive.primitiveFrontSideDiffuseColor = self.primitiveFrontSideDiffuseColor
      primitive.primitiveFrontSideSpecularColor = self.primitiveFrontSideSpecularColor
      primitive.primitiveFrontSideAmbientIntensity = self.primitiveFrontSideAmbientIntensity
      primitive.primitiveFrontSideDiffuseIntensity = self.primitiveFrontSideDiffuseIntensity
      primitive.primitiveFrontSideSpecularIntensity = self.primitiveFrontSideSpecularIntensity
      primitive.primitiveFrontSideShininess = self.primitiveFrontSideShininess
      primitive.primitiveBackSideHDR = self.primitiveBackSideHDR
      primitive.primitiveBackSideHDRExposure = self.primitiveBackSideHDRExposure
      primitive.primitiveBackSideAmbientColor = self.primitiveBackSideAmbientColor
      primitive.primitiveBackSideDiffuseColor = self.primitiveBackSideDiffuseColor
      primitive.primitiveBackSideSpecularColor = self.primitiveBackSideSpecularColor
      primitive.primitiveBackSideAmbientIntensity = self.primitiveBackSideAmbientIntensity
      primitive.primitiveBackSideDiffuseIntensity = self.primitiveBackSideDiffuseIntensity
      primitive.primitiveBackSideSpecularIntensity = self.primitiveBackSideSpecularIntensity
      primitive.primitiveBackSideShininess = self.primitiveBackSideShininess
    }
  }

  struct ObjectAppearanceSnapshot
  {
    let drawUnitCell: Bool
    let unitCellScaleFactor: Double
    let unitCellDiffuseColor: NSColor
    let unitCellDiffuseIntensity: Double
    let localAxis: RKLocalAxes
    let atomAppearance: AtomAppearance?
    let bondAppearance: BondAppearance?
    let atomAnnotation: AtomAnnotationStyle?
    let blockingPocketsState: BlockingPocketsState?
    let adsorptionSurface: AdsorptionSurfaceAppearance?
    let proteinRibbon: ProteinRibbonComponent?
    let dnaRibbon: DNARibbonComponent?
    let polymerRibbon: PolymerRibbonComponent?
    let primitive: PrimitiveAppearanceSnapshot?

    init(object: Object)
    {
      self.drawUnitCell = object.drawUnitCell
      self.unitCellScaleFactor = object.unitCellScaleFactor
      self.unitCellDiffuseColor = object.unitCellDiffuseColor
      self.unitCellDiffuseIntensity = object.unitCellDiffuseIntensity
      self.localAxis = RKLocalAxes(axes: object.renderLocalAxis)
      if let structure = object as? Structure
      {
        self.atomAppearance = structure.atomAppearance
        self.bondAppearance = structure.bondAppearance
        self.atomAnnotation = structure.atomAnnotation
        self.blockingPocketsState = structure.blockingPocketsState
        self.adsorptionSurface = structure.adsorptionSurfaceAppearance.copy()
        self.proteinRibbon = structure.proteinRibbon?.copy()
        self.dnaRibbon = structure.dnaRibbon?.copy()
        self.polymerRibbon = structure.polymerRibbon?.copy()
      }
      else
      {
        self.atomAppearance = nil
        self.bondAppearance = nil
        self.atomAnnotation = nil
        self.blockingPocketsState = nil
        self.adsorptionSurface = nil
        self.proteinRibbon = nil
        self.dnaRibbon = nil
        self.polymerRibbon = nil
      }
      if let primitive = object as? Primitive
      {
        self.primitive = PrimitiveAppearanceSnapshot(primitive: primitive)
      }
      else
      {
        self.primitive = nil
      }
    }

    struct RestoreEffects
    {
      var invalidateAO: Bool = false
      var invalidateIsosurface: Bool = false
      var updateIsosurface: Bool = false
      var updateBlockingPockets: Bool = false
      var reloadBoundingBox: Bool = false
      var reloadAtoms: [Object] = []
    }

    func apply(to object: Object, document: iRASPADocument?) -> RestoreEffects
    {
      var effects = RestoreEffects()
      object.drawUnitCell = self.drawUnitCell
      object.unitCellScaleFactor = self.unitCellScaleFactor
      object.unitCellDiffuseColor = self.unitCellDiffuseColor
      object.unitCellDiffuseIntensity = self.unitCellDiffuseIntensity
      object.renderLocalAxis = RKLocalAxes(axes: self.localAxis)

      if let structure = object as? Structure
      {
        if let savedAtoms = self.atomAppearance
        {
          let current = structure.atomAppearance
          let colorChanged = (current.atomColorSchemeIdentifier != savedAtoms.atomColorSchemeIdentifier ||
                              current.atomColorSchemeOrder != savedAtoms.atomColorSchemeOrder)
          let ffChanged = (current.atomForceFieldIdentifier != savedAtoms.atomForceFieldIdentifier ||
                           current.atomForceFieldOrder != savedAtoms.atomForceFieldOrder)
          let typeChanged = (current.atomRepresentationType != savedAtoms.atomRepresentationType)
          let aoOrSizeChanged = (current.drawAtoms != savedAtoms.drawAtoms ||
                                 current.atomAmbientOcclusion != savedAtoms.atomAmbientOcclusion ||
                                 current.atomScaleFactor != savedAtoms.atomScaleFactor ||
                                 typeChanged || ffChanged)
          structure.atomAppearance = savedAtoms
          if let document = document
          {
            if colorChanged
            {
              structure.setRepresentationColorOrder(order: savedAtoms.atomColorSchemeOrder, colorSets: document.colorSets)
              structure.setRepresentationColorScheme(scheme: savedAtoms.atomColorSchemeIdentifier, colorSets: document.colorSets)
            }
            if ffChanged
            {
              structure.setRepresentationForceFieldOrder(order: savedAtoms.atomForceFieldOrder, forceFieldSets: document.forceFieldSets)
              structure.setRepresentationForceField(forceField: savedAtoms.atomForceFieldIdentifier, forceFieldSets: document.forceFieldSets)
              effects.reloadAtoms.append(structure)
            }
          }
          if aoOrSizeChanged
          {
            effects.invalidateAO = true
            effects.reloadBoundingBox = true
          }
          if ffChanged || typeChanged || current.atomScaleFactor != savedAtoms.atomScaleFactor
          {
            effects.invalidateIsosurface = true
          }
        }
        if let savedBonds = self.bondAppearance
        {
          let current = structure.bondAppearance
          if current.drawBonds != savedBonds.drawBonds || current.bondScaleFactor != savedBonds.bondScaleFactor
          {
            effects.invalidateAO = true
          }
          structure.bondAppearance = savedBonds
        }
        if let savedAnnotation = self.atomAnnotation
        {
          structure.atomAnnotation = savedAnnotation
        }
        if let savedBlocking = self.blockingPocketsState
        {
          let current = structure.blockingPocketsState
          if current.applyBlockingPockets != savedBlocking.applyBlockingPockets
          {
            effects.invalidateIsosurface = true
            effects.updateIsosurface = true
          }
          structure.blockingPocketsState = savedBlocking
          effects.updateBlockingPockets = true
        }
        if let savedSurface = self.adsorptionSurface
        {
          let cur = structure.adsorptionSurfaceAppearance
          let needsRecompute = (cur.adsorptionSurfaceRenderingMethod != savedSurface.adsorptionSurfaceRenderingMethod ||
                                cur.adsorptionSurfaceProbeMolecule != savedSurface.adsorptionSurfaceProbeMolecule ||
                                cur.adsorptionSurfaceProbeEpsilon != savedSurface.adsorptionSurfaceProbeEpsilon ||
                                cur.adsorptionSurfaceProbeSigma != savedSurface.adsorptionSurfaceProbeSigma ||
                                cur.encompassingPowerOfTwoCubicGridSize != savedSurface.encompassingPowerOfTwoCubicGridSize)
          let needsSurfaceUpdate = needsRecompute ||
                                   (cur.drawAdsorptionSurface != savedSurface.drawAdsorptionSurface ||
                                    cur.adsorptionSurfaceIsoValue != savedSurface.adsorptionSurfaceIsoValue ||
                                    cur.adsorptionVolumeStepLength != savedSurface.adsorptionVolumeStepLength)
          structure.adsorptionSurfaceAppearance = savedSurface.copy()
          if needsRecompute { effects.invalidateIsosurface = true }
          if needsSurfaceUpdate { effects.updateIsosurface = true }
        }
        if let savedRibbon = self.proteinRibbon, let currentRibbon = structure.proteinRibbon
        {
          let ssChanged = (currentRibbon.ribbonSecondaryStructureMethod != savedRibbon.ribbonSecondaryStructureMethod)
          let meshChanged = ssChanged ||
                            (currentRibbon.appearance.drawRibbon != savedRibbon.appearance.drawRibbon ||
                             currentRibbon.appearance.ribbonScaleFactor != savedRibbon.appearance.ribbonScaleFactor ||
                             currentRibbon.ribbonSplineType != savedRibbon.ribbonSplineType ||
                             currentRibbon.ribbonCoilRadiusScale != savedRibbon.ribbonCoilRadiusScale ||
                             currentRibbon.ribbonWidthClamp != savedRibbon.ribbonWidthClamp ||
                             currentRibbon.ribbonSheetArrowLengthExtent != savedRibbon.ribbonSheetArrowLengthExtent ||
                             currentRibbon.ribbonSheetArrowWingPosition != savedRibbon.ribbonSheetArrowWingPosition ||
                             currentRibbon.ribbonSheetArrowPeakWidthFactor != savedRibbon.ribbonSheetArrowPeakWidthFactor ||
                             currentRibbon.ribbonNormalSmoothingRadius != savedRibbon.ribbonNormalSmoothingRadius)
          let aoChanged = meshChanged || (currentRibbon.appearance.ribbonAmbientOcclusion != savedRibbon.appearance.ribbonAmbientOcclusion)
          currentRibbon.copySettings(from: savedRibbon)
          if ssChanged
          {
            currentRibbon.rebuildRibbonSecondaryStructureHierarchy()
          }
          else if meshChanged
          {
            currentRibbon.rebuildBackbone()
            currentRibbon.rebuildRibbonMesh()
          }
          if aoChanged { effects.invalidateAO = true }
        }
        if let savedDNA = self.dnaRibbon, let currentDNA = structure.dnaRibbon
        {
          let backboneChanged = (currentDNA.nucleicAcidTraceMode != savedDNA.nucleicAcidTraceMode ||
                                 currentDNA.appearance.drawRibbon != savedDNA.appearance.drawRibbon)
          let meshChanged = backboneChanged ||
                            (currentDNA.appearance.ribbonScaleFactor != savedDNA.appearance.ribbonScaleFactor ||
                             currentDNA.nucleicAcidBackboneStyle != savedDNA.nucleicAcidBackboneStyle ||
                             currentDNA.nucleicAcidBaseStyle != savedDNA.nucleicAcidBaseStyle ||
                             currentDNA.nucleicAcidShow3PrimeArrow != savedDNA.nucleicAcidShow3PrimeArrow ||
                             currentDNA.nucleicAcidOvalLength != savedDNA.nucleicAcidOvalLength ||
                             currentDNA.nucleicAcidOvalWidth != savedDNA.nucleicAcidOvalWidth ||
                             currentDNA.nucleicAcidRingWidth != savedDNA.nucleicAcidRingWidth ||
                             currentDNA.nucleicAcidLadderRadius != savedDNA.nucleicAcidLadderRadius)
          let aoChanged = meshChanged || (currentDNA.appearance.ribbonAmbientOcclusion != savedDNA.appearance.ribbonAmbientOcclusion)
          currentDNA.copySettings(from: savedDNA)
          if backboneChanged
          {
            currentDNA.rebuildBackbone()
          }
          if meshChanged
          {
            currentDNA.rebuildRibbonMesh()
          }
          if aoChanged { effects.invalidateAO = true }
        }
        if let savedPolymer = self.polymerRibbon, let currentPolymer = structure.polymerRibbon
        {
          let backboneChanged = (currentPolymer.appearance.drawRibbon != savedPolymer.appearance.drawRibbon)
          let meshChanged = backboneChanged ||
                            (currentPolymer.appearance.ribbonScaleFactor != savedPolymer.appearance.ribbonScaleFactor ||
                             currentPolymer.polymerRibbonStyle != savedPolymer.polymerRibbonStyle ||
                             currentPolymer.polymerColorScheme != savedPolymer.polymerColorScheme)
          let aoChanged = meshChanged || (currentPolymer.appearance.ribbonAmbientOcclusion != savedPolymer.appearance.ribbonAmbientOcclusion)
          currentPolymer.copySettings(from: savedPolymer)
          if backboneChanged
          {
            currentPolymer.rebuildBackbone()
          }
          if meshChanged
          {
            currentPolymer.rebuildRibbonMesh()
          }
          if aoChanged { effects.invalidateAO = true }
        }
      }

      if let savedPrimitive = self.primitive, let primitive = object as? Primitive
      {
        let geomChanged = (primitive.primitiveOrientation != savedPrimitive.primitiveOrientation ||
                           primitive.primitiveTransformationMatrix != savedPrimitive.primitiveTransformationMatrix ||
                           primitive.primitiveNumberOfSides != savedPrimitive.primitiveNumberOfSides ||
                           primitive.primitiveIsCapped != savedPrimitive.primitiveIsCapped ||
                           primitive.primitiveIsFractional != savedPrimitive.primitiveIsFractional)
        savedPrimitive.apply(to: primitive)
        if geomChanged
        {
          effects.invalidateAO = true
          effects.reloadBoundingBox = true
        }
      }
      return effects
    }
  }

  func captureAppearanceSnapshots() -> [(object: Object, snapshot: ObjectAppearanceSnapshot)]
  {
    return self.iRASPAObjects.map { ($0.object, ObjectAppearanceSnapshot(object: $0.object)) }
  }

  func captureAppearanceUndoIfNeeded(for sender: AnyObject?) -> [(object: Object, snapshot: ObjectAppearanceSnapshot)]?
  {
    guard self.proxyProject?.isEnabled == true else { return nil }
    if let slider = sender as? NSSlider
    {
      let eventType = NSApplication.shared.currentEvent?.type
      let isStarting = (eventType == .leftMouseDown || eventType != .leftMouseDragged && eventType != .leftMouseUp)
      if isStarting || self.activeSliderControl !== slider || self.activeSliderUndoSnapshots == nil
      {
        self.activeSliderControl = slider
        self.activeSliderUndoSnapshots = self.captureAppearanceSnapshots()
      }
      return nil
    }
    return self.captureAppearanceSnapshots()
  }

  func finishAppearanceUndo(before captured: [(object: Object, snapshot: ObjectAppearanceSnapshot)]?, for sender: AnyObject?, actionName: String)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else { return }

    let undoBefore: [(object: Object, snapshot: ObjectAppearanceSnapshot)]
    if let slider = sender as? NSSlider
    {
      let eventType = NSApplication.shared.currentEvent?.type
      let isEnding = (eventType == .leftMouseUp || (eventType != .leftMouseDown && eventType != .leftMouseDragged))
      guard isEnding, self.activeSliderControl === slider, let saved = self.activeSliderUndoSnapshots else
      {
        return
      }
      self.activeSliderControl = nil
      self.activeSliderUndoSnapshots = nil
      undoBefore = saved
    }
    else if let captured = captured
    {
      undoBefore = captured
    }
    else
    {
      return
    }

    guard !undoBefore.isEmpty else { return }
    project.undoManager.registerUndo(withTarget: self, handler: { target in
      target.applyAppearanceSnapshots(undoBefore, actionName: actionName)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }
    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }

  func applyAppearanceSnapshots(_ snapshots: [(object: Object, snapshot: ObjectAppearanceSnapshot)], actionName: String)
  {
    guard let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode else { return }
    let reverseSnapshots: [(object: Object, snapshot: ObjectAppearanceSnapshot)] = snapshots.map { ($0.object, ObjectAppearanceSnapshot(object: $0.object)) }

    project.undoManager.registerUndo(withTarget: self, handler: { target in
      target.applyAppearanceSnapshots(reverseSnapshots, actionName: actionName)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    let document = self.windowController?.currentDocument
    var combined = ObjectAppearanceSnapshot.RestoreEffects()
    for entry in snapshots
    {
      let effects = entry.snapshot.apply(to: entry.object, document: document)
      if effects.invalidateAO { combined.invalidateAO = true }
      if effects.invalidateIsosurface { combined.invalidateIsosurface = true }
      if effects.updateIsosurface { combined.updateIsosurface = true }
      if effects.updateBlockingPockets { combined.updateBlockingPockets = true }
      if effects.reloadBoundingBox { combined.reloadBoundingBox = true }
      combined.reloadAtoms.append(contentsOf: effects.reloadAtoms)
    }

    if combined.reloadBoundingBox
    {
      project.renderCamera?.boundingBox = project.renderBoundingBox
    }
    let renderVC = self.windowController?.detailTabViewController?.renderViewController
    if combined.invalidateIsosurface
    {
      renderVC?.invalidateIsosurface(cachedIsosurfaces: [])
    }
    if combined.invalidateAO
    {
      renderVC?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
    }
    if combined.updateIsosurface
    {
      renderVC?.updateIsosurface(completionHandler: self.surfaceUpdateBlock)
    }
    renderVC?.updateIsosurfaceUniforms()
    if combined.updateBlockingPockets
    {
      renderVC?.updateBlockingPocketUniforms()
    }
    renderVC?.updateStructureUniforms()
    renderVC?.reloadVisibility()
    renderVC?.reloadData()
    if combined.invalidateAO
    {
      renderVC?.updateAmbientOcclusion()
    }
    if combined.reloadBoundingBox
    {
      renderVC?.reloadBoundingBoxData()
    }
    renderVC?.redraw()

    for obj in combined.reloadAtoms
    {
      NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: obj)
    }

    self.reloadData()
    self.proxyProject?.representedObject.isEdited = true
    document?.recordProjectChange(undoManager: project.undoManager)
  }
  
  let primitiveOrientationPropertiesCell: OutlineViewItem = OutlineViewItem("PrimitiveOrientationPropertiesCell")
  let primitiveTransformationPropertiesCell: OutlineViewItem = OutlineViewItem("PrimitiveTransformationPropertiesCell")
  let primitiveOpacityPropertiesCell: OutlineViewItem = OutlineViewItem("PrimitiveOpacityPropertiesCell")
  let primitiveSelectionPropertiesCell: OutlineViewItem = OutlineViewItem("PrimitiveSelectionPropertiesCell")
  let primitiveHSVPropertiesCell: OutlineViewItem = OutlineViewItem("PrimitiveHSVPropertiesCell")
  let primitiveFrontPropertiesCell: OutlineViewItem = OutlineViewItem("PrimitiveFrontPropertiesCell")
  let primitiveBackPropertiesCell: OutlineViewItem = OutlineViewItem("PrimitiveBackPropertiesCell")
  
  let ribbonsScalingCell: OutlineViewItem = OutlineViewItem("ProteinRibbonsScalingCell")
  let ribbonsRepresentationStyleCell: OutlineViewItem = OutlineViewItem("ProteinRibbonsRepresentationCell")
  let ribbonsDNACartoonCell: OutlineViewItem = OutlineViewItem("DNARibbonsRepresentationCell")
  let ribbonsPolymerCell: OutlineViewItem = OutlineViewItem("PolymerRibbonsRepresentationCell")
  let ribbonsSelectionCell: OutlineViewItem = OutlineViewItem("ProteinRibbonsSelectionCell")
  let ribbonsHDRCell: OutlineViewItem = OutlineViewItem("ProteinRibbonsHDRCell")
  let ribbonsLightingCell: OutlineViewItem = OutlineViewItem("ProteinRibbonsLightingCell")
  
  let atomsScalingCell: OutlineViewItem = OutlineViewItem("AtomsScalingCell")
  let atomsRepresentationStyleCell: OutlineViewItem = OutlineViewItem("AtomsRepresentationCell")
  let atomsSelectionCell: OutlineViewItem = OutlineViewItem("AtomsSelectionCell")
  let atomsHDRCell: OutlineViewItem = OutlineViewItem("AtomsHDRCell")
  let atomsLightingCell: OutlineViewItem = OutlineViewItem("AtomsLightingCell")
  
  let bondsScalingCell: OutlineViewItem = OutlineViewItem("BondsScalingCell")
  let bondsSelectionCell: OutlineViewItem = OutlineViewItem("BondsSelectionCell")
  let bondsHDRCell: OutlineViewItem = OutlineViewItem("BondsHDRCell")
  let bondsLightingCell: OutlineViewItem = OutlineViewItem("BondsLightingCell")
  
  let unitCellScalingCell: OutlineViewItem = OutlineViewItem("UnitCellScalingCell")
  
  let localAxesCell: OutlineViewItem = OutlineViewItem("LocalAxesCell")
  
  let adsorptionPropertiesCell: OutlineViewItem = OutlineViewItem("AdsorptionPropertiesCell")
  let adsorptionHSVCell: OutlineViewItem = OutlineViewItem("AdsorptionHSVCell")
  let adsorptionFrontSurfaceCell: OutlineViewItem = OutlineViewItem("AdsorptionFrontSurfaceCell")
  let adsorptionBackSurfaceCell: OutlineViewItem = OutlineViewItem("AdsorptionBackSurfaceCell")
  
  let blockingPocketsPropertiesCell: OutlineViewItem = OutlineViewItem("BlockingPocketsPropertiesCell")
  let blockingPocketsFrontSurfaceCell: OutlineViewItem = OutlineViewItem("BlockingPocketsFrontSurfaceCell")
  
  let annotationVisualAppearanceCell: OutlineViewItem = OutlineViewItem("AnnotationVisualAppearanceCell")
  
  lazy var primitiveVisualAppearanceItem: OutlineViewItem = OutlineViewItem(title: "PrimitiveVisualAppearanceGroup", children: [primitiveOrientationPropertiesCell, primitiveTransformationPropertiesCell, primitiveOpacityPropertiesCell, primitiveSelectionPropertiesCell, primitiveHSVPropertiesCell, primitiveFrontPropertiesCell, primitiveBackPropertiesCell])
  lazy var ribbonsVisualAppearanceItem: OutlineViewItem = OutlineViewItem(title: "ProteinRibbonsVisualAppearanceGroup", children: [ribbonsScalingCell, ribbonsRepresentationStyleCell, ribbonsSelectionCell, ribbonsHDRCell, ribbonsLightingCell])
  lazy var atomsVisualAppearanceItem: OutlineViewItem = OutlineViewItem(title: "AtomsVisualAppearanceGroup", children: [atomsScalingCell, atomsRepresentationStyleCell, atomsSelectionCell, atomsHDRCell, atomsLightingCell])
  lazy var bondsVisualAppearanceItem: OutlineViewItem = OutlineViewItem(title: "BondsVisualAppearanceGroup", children: [bondsScalingCell, bondsSelectionCell, bondsHDRCell, bondsLightingCell])
  lazy var unitCellVisualAppearanceItem: OutlineViewItem = OutlineViewItem(title: "UnitCellVisualAppearanceGroup", children: [unitCellScalingCell])
  lazy var localAxesAppearanceItem: OutlineViewItem = OutlineViewItem(title: "LocalAxesVisualAppearanceGroup", children: [localAxesCell])
  lazy var adsorptionVisualAppearanceItem: OutlineViewItem = OutlineViewItem(title: "AdsorptionVisualAppearanceGroup", children: [adsorptionPropertiesCell, adsorptionHSVCell, adsorptionFrontSurfaceCell, adsorptionBackSurfaceCell])
  lazy var blockingPocketsVisualAppearanceItem: OutlineViewItem = OutlineViewItem(title: "BlockingPocketsVisualAppearanceGroup", children: [blockingPocketsPropertiesCell, blockingPocketsFrontSurfaceCell])
  lazy var annotationVisualAppearanceItem: OutlineViewItem = OutlineViewItem(title: "AnnotationVisualAppearanceGroup", children: [annotationVisualAppearanceCell])
  
  
  var surfaceUpdateBlock: () -> () = {}

  // ViewDidLoad: bounds are not yet set (do not do geometry-related etup here)
  override func viewDidLoad()
  {
    super.viewDidLoad()
    
    self.surfaceUpdateBlock = { [weak self] in
      DispatchQueue.main.async(execute: {
        if let self = self,
           let row: Int = self.appearanceOutlineView?.row(forItem: self.adsorptionPropertiesCell), row >= 0
        {
          // fast way of updating: get the current-view, set properties on it, and update the rect to redraw
          if self.proxyProject != nil,
             !self.iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty,
             let view: NSTableCellView = self.appearanceOutlineView?.view(atColumn: 0, row: row, makeIfNecessary: false) as?  NSTableCellView,
             let isovalue: Double = self.renderAdsorptionSurfaceIsovalue,
             let sliderIsovalue: NSSlider = view.viewWithTag(4) as? NSSlider,
             let textFieldIsovalue: NSTextField = view.viewWithTag(3) as? NSTextField
          {
            //sliderIsovalue.isEnabled = enabled
            let minValue: Double = Double(self.renderGridRangeMinimum ?? -1000.0)
            sliderIsovalue.minValue = minValue
            let maxValue: Double = Double(self.renderGridRangeMaximum ?? 0.0)
            sliderIsovalue.maxValue = maxValue
            sliderIsovalue.doubleValue = max(isovalue, minValue)
            textFieldIsovalue.doubleValue = max(isovalue, minValue)
          }
        }
      })
    }

    
    // check that it works with strong-references off (for compatibility with 'El Capitan')
    self.appearanceOutlineView?.stronglyReferencesItems = false
    
    // add viewMaxXMargin: necessary to avoid LAYOUT_CONSTRAINTS_NOT_SATISFIABLE during swiping
    self.view.autoresizingMask = [.height, .width, .maxXMargin]
    
    rebuildAppearanceOutlineItems()
    
  }
  
  func rebuildAppearanceOutlineItems()
  {
    var items: [OutlineViewItem] = []
    if hasPrimitiveStructure(in: iRASPAObjects)
    {
      items.append(primitiveVisualAppearanceItem)
    }
    let hasProtein: Bool = hasProteinRibbonStructure(in: iRASPAObjects)
    let hasDNA: Bool = hasDNARibbonStructure(in: iRASPAObjects)
    let hasPolymer: Bool = hasPolymerRibbonStructure(in: iRASPAObjects)
    if hasProtein || hasDNA || hasPolymer
    {
      var ribbonChildren: [OutlineViewItem] = [ribbonsScalingCell]
      if hasProtein
      {
        ribbonChildren.append(ribbonsRepresentationStyleCell)
      }
      if hasDNA
      {
        ribbonChildren.append(ribbonsDNACartoonCell)
      }
      if hasPolymer
      {
        ribbonChildren.append(ribbonsPolymerCell)
      }
      ribbonChildren.append(contentsOf: [ribbonsSelectionCell, ribbonsHDRCell, ribbonsLightingCell])
      ribbonsVisualAppearanceItem = OutlineViewItem(title: "ProteinRibbonsVisualAppearanceGroup", children: ribbonChildren)
      items.append(ribbonsVisualAppearanceItem)
    }
    items.append(contentsOf: [atomsVisualAppearanceItem, bondsVisualAppearanceItem, unitCellVisualAppearanceItem, localAxesAppearanceItem, adsorptionVisualAppearanceItem, blockingPocketsVisualAppearanceItem, annotationVisualAppearanceItem])
    self.appearanceOutlineView?.items = items
  }
  
  override func viewWillAppear()
  {
    self.appearanceOutlineView?.needsLayout = true
    self.refreshAppearanceRowHeightsIfNeeded()
    super.viewWillAppear()
  }
  
  override func viewDidAppear()
  {
    super.viewDidAppear()
  }
  
  // the windowController still exists when the view is there
  override func viewWillDisappear()
  {
    super.viewWillDisappear()
  }
  
  var expandedGroupTitles: Set<String> = []
  
  func storeExpandedItems()
  {
    if let outlineView = self.appearanceOutlineView
    {
      expandedGroupTitles = Set(outlineView.items.compactMap { item in
        guard let title = (item as? OutlineViewItem)?.title,
              outlineView.isItemExpanded(item) else { return nil }
        return title
      })
    }
  }
  
  func reloadData()
  {
    assert(Thread.isMainThread)
    
    storeExpandedItems()
    rebuildAppearanceOutlineItems()
    refreshAppearanceRowHeightsIfNeeded()
    self.appearanceOutlineView?.reloadData()
    
    NSAnimationContext.runAnimationGroup({context in
      context.duration = 0
      
      if let outlineView = self.appearanceOutlineView
      {
        for item in outlineView.items
        {
          if let title = (item as? OutlineViewItem)?.title,
             expandedGroupTitles.contains(title)
          {
            self.appearanceOutlineView?.expandItem(item)
          }
          else
          {
            self.appearanceOutlineView?.collapseItem(item)
          }
        }
      }
    }, completionHandler: {})
  }
  
  private func appearanceRowHeightIdentifiers() -> [String]
  {
    let roots: [OutlineViewItem] = [
      primitiveVisualAppearanceItem,
      ribbonsVisualAppearanceItem,
      ribbonsRepresentationStyleCell,
      ribbonsDNACartoonCell,
      ribbonsPolymerCell,
      atomsVisualAppearanceItem,
      bondsVisualAppearanceItem,
      unitCellVisualAppearanceItem,
      localAxesAppearanceItem,
      adsorptionVisualAppearanceItem,
      blockingPocketsVisualAppearanceItem,
      annotationVisualAppearanceItem
    ]
    return roots.flatMap { $0.allTitles }
  }
  
  private func refreshAppearanceRowHeightsIfNeeded()
  {
    guard let outlineView = self.appearanceOutlineView else { return }
    
    let width = max(outlineView.bounds.width, outlineView.tableColumns.first?.width ?? 0.0)
    if width < 1.0
    {
      return
    }
    
    if abs(width - rowHeightCacheWidth) > 0.5
    {
      heights.removeAll(keepingCapacity: true)
      rowHeightCacheWidth = width
    }
    
    for identifier in appearanceRowHeightIdentifiers() where heights[identifier] == nil
    {
      heights[identifier] = outlineView.measuredPrototypeRowHeight(identifier: identifier, owner: self, width: width)
    }
  }
  
  // MARK: NSTableView Delegate Methods
  // =====================================================================
  
  func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat
  {
    guard let title = (item as? OutlineViewItem)?.title else
    {
      return outlineView.rowHeight
    }
    
    if let height = heights[title]
    {
      return height
    }
    
    let width = max(outlineView.bounds.width, outlineView.tableColumns.first?.width ?? 0.0, 1.0)
    let height = outlineView.measuredPrototypeRowHeight(identifier: title, owner: self, width: width)
    heights[title] = height
    return height
  }
  
  func outlineView(_ outlineView: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool
  {
    return true
  }
  
  func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool
  {
    return false
  }
  
  func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView?
  {
    if let rowView: AppearanceTableRowView = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "appearanceTableRowView"), owner: self) as? AppearanceTableRowView
    {
      return rowView
    }
    return nil
  }
  
  
  func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView?
  {
    if let string: String = (item as? OutlineViewItem)?.title,
       let view: NSTableCellView = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: string), owner: self) as? NSTableCellView
    {
      let enabled: Bool = proxyProject?.isEnabled ?? false
      
      setPropertiesPrimitiveTableCells(on: view, identifier: string, enabled: enabled)
      setPropertiesRibbonTableCells(on: view, identifier: string, enabled: enabled)
      setPropertiesDNARibbonTableCells(on: view, identifier: string, enabled: enabled)
      setPropertiesPolymerRibbonTableCells(on: view, identifier: string, enabled: enabled)
      setPropertiesAtomTableCells(on: view, identifier: string, enabled: enabled)
      setPropertiesBondTableCells(on: view, identifier: string, enabled: enabled)
      setPropertiesUnitCellTableCells(on: view, identifier: string, enabled: enabled)
      setPropertiesLocalAxesTableCells(on: view, identifier: string, enabled: enabled)
      setPropertiesAdsorptionTableCells(on: view, identifier: string, enabled: enabled)
      setPropertiesBlockingPocketsTableCells(on: view, identifier: string, enabled: enabled)
      setPropertiesAnnotationTableCells(on: view, identifier: string, enabled: enabled)
      
      return view
    }
    return nil
  }
  
  func setPropertiesPrimitiveTableCells(on view: NSTableCellView, identifier: String, enabled: Bool)
  {
    switch(identifier)
    {
    case "PrimitiveOrientationPropertiesCell":
      if let textFieldRotationAngle: NSTextField = view.viewWithTag(1) as? NSTextField,
         let textFieldYawPlusX: NSButton = view.viewWithTag(2) as? NSButton,
         let textFieldYawPlusY: NSButton = view.viewWithTag(3) as? NSButton,
         let textFieldYawPlusZ: NSButton = view.viewWithTag(4) as? NSButton,
         let textFieldYawMinusX: NSButton = view.viewWithTag(5) as? NSButton,
         let textFieldYawMinusY: NSButton = view.viewWithTag(6) as? NSButton,
         let textFieldYawMinusZ: NSButton = view.viewWithTag(7) as? NSButton
      {
        textFieldRotationAngle.isEditable = false
        textFieldYawPlusX.isEnabled = false
        textFieldYawPlusY.isEnabled = false
        textFieldYawPlusZ.isEnabled = false
        textFieldYawMinusX.isEnabled = false
        textFieldYawMinusY.isEnabled = false
        textFieldYawMinusZ.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldRotationAngle.isEditable = enabled
          textFieldYawPlusX.isEnabled = enabled
          textFieldYawPlusY.isEnabled = enabled
          textFieldYawPlusZ.isEnabled = enabled
          textFieldYawMinusX.isEnabled = enabled
          textFieldYawMinusY.isEnabled = enabled
          textFieldYawMinusZ.isEnabled = enabled
          
          if let renderRotationDelta: Double = self.renderPrimitiveRotationDelta
          {
            textFieldRotationAngle.doubleValue = renderRotationDelta
            textFieldYawPlusX.title =  "Rotate +\(renderRotationDelta)°"
            textFieldYawPlusY.title =  "Rotate -\(renderRotationDelta)°"
            textFieldYawPlusZ.title =  "Rotate +\(renderRotationDelta)°"
            textFieldYawMinusX.title =  "Rotate -\(renderRotationDelta)°"
            textFieldYawMinusY.title =  "Rotate +\(renderRotationDelta)°"
            textFieldYawMinusZ.title =  "Rotate -\(renderRotationDelta)°"
          }
        }
      }
      
      if let sliderEulerAngleX: NSSlider = view.viewWithTag(10) as? NSSlider,
        let sliderEulerAngleZ: NSSlider = view.viewWithTag(11) as? NSSlider,
        let sliderEulerAngleY: NSSlider = view.viewWithTag(12) as? NSSlider,
        let textFieldEulerAngleX: NSTextField = view.viewWithTag(13) as? NSTextField,
        let textFieldEulerAngleY: NSTextField = view.viewWithTag(14) as? NSTextField,
        let textFieldEulerAngleZ: NSTextField = view.viewWithTag(15) as? NSTextField
      {
        sliderEulerAngleX.isEnabled = false
        sliderEulerAngleZ.isEnabled = false
        sliderEulerAngleY.isEnabled = false
        textFieldEulerAngleX.isEditable = false
        textFieldEulerAngleY.isEditable = false
        textFieldEulerAngleZ.isEditable = false
        sliderEulerAngleX.stringValue = "0.0"
        sliderEulerAngleZ.stringValue = "0.0"
        sliderEulerAngleY.stringValue = "0.0"
        textFieldEulerAngleX.stringValue = "0.0"
        textFieldEulerAngleY.stringValue = "0.0"
        textFieldEulerAngleZ.stringValue = "0.0"
        
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          if let renderEulerAngleX: Double = self.renderPrimitiveEulerAngleX,
             let renderEulerAngleY: Double = self.renderPrimitiveEulerAngleY,
             let renderEulerAngleZ: Double = self.renderPrimitiveEulerAngleZ
          {
            sliderEulerAngleX.isEnabled = enabled
            sliderEulerAngleZ.isEnabled = enabled
            sliderEulerAngleY.isEnabled = enabled
            textFieldEulerAngleX.isEditable = enabled
            textFieldEulerAngleY.isEditable = enabled
            textFieldEulerAngleZ.isEditable = enabled
            sliderEulerAngleX.doubleValue = renderEulerAngleX * 180.0/Double.pi
            sliderEulerAngleZ.doubleValue = renderEulerAngleZ * 180.0/Double.pi
            sliderEulerAngleY.doubleValue = renderEulerAngleY * 180.0/Double.pi
            textFieldEulerAngleX.doubleValue = renderEulerAngleX * 180.0/Double.pi
            textFieldEulerAngleY.doubleValue = renderEulerAngleY * 180.0/Double.pi
            textFieldEulerAngleZ.doubleValue = renderEulerAngleZ * 180.0/Double.pi
          }
          else
          {
            textFieldEulerAngleX.stringValue = NSLocalizedString("Multiple Values", comment: "")
            textFieldEulerAngleY.stringValue = NSLocalizedString("Multiple Values", comment: "")
            textFieldEulerAngleZ.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
    case "PrimitiveTransformationPropertiesCell":
      if let textFieldAtomScalingAX: NSTextField = view.viewWithTag(1) as? NSTextField,
         let textFieldAtomScalingBX: NSTextField = view.viewWithTag(2) as? NSTextField,
         let textFieldAtomScalingCX: NSTextField = view.viewWithTag(3) as? NSTextField,
         let textFieldAtomScalingAY: NSTextField = view.viewWithTag(4) as? NSTextField,
         let textFieldAtomScalingBY: NSTextField = view.viewWithTag(5) as? NSTextField,
         let textFieldAtomScalingCY: NSTextField = view.viewWithTag(6) as? NSTextField,
         let textFieldAtomScalingAZ: NSTextField = view.viewWithTag(7) as? NSTextField,
         let textFieldAtomScalingBZ: NSTextField = view.viewWithTag(8) as? NSTextField,
         let textFieldAtomScalingCZ: NSTextField = view.viewWithTag(9) as? NSTextField
      {
        textFieldAtomScalingAX.isEditable = false
        textFieldAtomScalingAY.isEditable = false
        textFieldAtomScalingAZ.isEditable = false
        textFieldAtomScalingBX.isEditable = false
        textFieldAtomScalingBY.isEditable = false
        textFieldAtomScalingBZ.isEditable = false
        textFieldAtomScalingCX.isEditable = false
        textFieldAtomScalingCY.isEditable = false
        textFieldAtomScalingCZ.isEditable = false
        textFieldAtomScalingAX.stringValue = "1"
        textFieldAtomScalingAY.stringValue = "0"
        textFieldAtomScalingAZ.stringValue = "0"
        textFieldAtomScalingBX.stringValue = "0"
        textFieldAtomScalingBY.stringValue = "1"
        textFieldAtomScalingBZ.stringValue = "0"
        textFieldAtomScalingCX.stringValue = "0"
        textFieldAtomScalingCY.stringValue = "0"
        textFieldAtomScalingCZ.stringValue = "1"
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldAtomScalingAX.isEditable = enabled
          textFieldAtomScalingAY.isEditable = enabled
          textFieldAtomScalingAZ.isEditable = enabled
          textFieldAtomScalingBX.isEditable = enabled
          textFieldAtomScalingBY.isEditable = enabled
          textFieldAtomScalingBZ.isEditable = enabled
          textFieldAtomScalingCX.isEditable = enabled
          textFieldAtomScalingCY.isEditable = enabled
          textFieldAtomScalingCZ.isEditable = enabled
          if let renderPrimitiveTransformationMatrix: double3x3 = self.renderPrimitiveTransformationMatrix
          {
            textFieldAtomScalingAX.doubleValue = renderPrimitiveTransformationMatrix[0,0]
            textFieldAtomScalingAY.doubleValue = renderPrimitiveTransformationMatrix[0,1]
            textFieldAtomScalingAZ.doubleValue = renderPrimitiveTransformationMatrix[0,2]
            textFieldAtomScalingBX.doubleValue = renderPrimitiveTransformationMatrix[1,0]
            textFieldAtomScalingBY.doubleValue = renderPrimitiveTransformationMatrix[1,1]
            textFieldAtomScalingBZ.doubleValue = renderPrimitiveTransformationMatrix[1,2]
            textFieldAtomScalingCX.doubleValue = renderPrimitiveTransformationMatrix[2,0]
            textFieldAtomScalingCY.doubleValue = renderPrimitiveTransformationMatrix[2,1]
            textFieldAtomScalingCZ.doubleValue = renderPrimitiveTransformationMatrix[2,2]
          }
          else
          {
            textFieldAtomScalingAX.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            textFieldAtomScalingAY.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            textFieldAtomScalingAZ.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            textFieldAtomScalingBX.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            textFieldAtomScalingBY.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            textFieldAtomScalingBZ.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            textFieldAtomScalingCX.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            textFieldAtomScalingCY.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            textFieldAtomScalingCZ.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
  
    case "PrimitiveOpacityPropertiesCell":
      if let button: NSButton = view.viewWithTag(1) as? NSButton
      {
        button.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          button.isEnabled = enabled
          
          if let renderPrimitiveIsCapped: Bool = self.renderPrimitiveIsCapped
          {
            button.allowsMixedState = false
            button.state = renderPrimitiveIsCapped ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            button.allowsMixedState = true
            button.state = NSControl.StateValue.mixed
          }
        }
      }
      if let textFieldOpacity: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldOpacity.isEditable = false
        textFieldOpacity.stringValue = "1.0"
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldOpacity.isEditable = enabled
          if let opacity = self.renderPrimitiveOpacity
          {
            textFieldOpacity.doubleValue = opacity
          }
          else
          {
            textFieldOpacity.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      if let textFieldNumberOfSides: NSTextField = view.viewWithTag(3) as? NSTextField
      {
        textFieldNumberOfSides.isEditable = false
        textFieldNumberOfSides.stringValue = "41"
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldNumberOfSides.isEditable = enabled
          if let numberOfSides = self.renderPrimitiveNumberOfSides
          {
            textFieldNumberOfSides.integerValue = numberOfSides
          }
          else
          {
            textFieldNumberOfSides.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      
      if let sliderOpacity: NSSlider = view.viewWithTag(4) as? NSSlider
      {
        sliderOpacity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderOpacity.isEnabled = enabled
          if let opacity = self.renderPrimitiveOpacity
          {
            sliderOpacity.minValue = 0.0
            sliderOpacity.maxValue = 1.0
            sliderOpacity.doubleValue = opacity
          }
          else
          {
            sliderOpacity.minValue = 0.0
            sliderOpacity.maxValue = 1.0
            sliderOpacity.doubleValue = 0.5
          }
        }
      }
     
      if let sliderNumberOfSides: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderNumberOfSides.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderNumberOfSides.isEnabled = enabled
          if let numberOfSides = self.renderPrimitiveNumberOfSides
          {
            sliderNumberOfSides.minValue = 2
            sliderNumberOfSides.maxValue = 41
            sliderNumberOfSides.integerValue = numberOfSides
          }
          else
          {
            sliderNumberOfSides.minValue = 2
            sliderNumberOfSides.maxValue = 41
            sliderNumberOfSides.doubleValue = 6
          }
        }
      }
      
    case "PrimitiveSelectionPropertiesCell":
      // Selection-style
      if let popUpbuttonSelectionStyle: iRASPAPopUpButton = view.viewWithTag(1) as? iRASPAPopUpButton,
         let textFieldSelectionFrequency: NSTextField = view.viewWithTag(2) as? NSTextField,
         let textFieldSelectionDensity: NSTextField = view.viewWithTag(3) as? NSTextField
      {
        popUpbuttonSelectionStyle.isEditable = false
        textFieldSelectionFrequency.isEditable = false
        textFieldSelectionFrequency.stringValue = ""
        textFieldSelectionDensity.isEditable = false
        textFieldSelectionDensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          popUpbuttonSelectionStyle.isEditable = enabled
          textFieldSelectionFrequency.isEditable = enabled
          textFieldSelectionDensity.isEditable = enabled
          
          if let selectionStyle: RKSelectionStyle = self.renderPrimitiveSelectionStyle
          {
            popUpbuttonSelectionStyle.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonSelectionStyle.selectItem(at: selectionStyle.rawValue)
            
            if selectionStyle == .glow
            {
              textFieldSelectionFrequency.isEditable = false
              textFieldSelectionDensity.isEditable = false
            }
          }
          else
          {
            popUpbuttonSelectionStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
            textFieldSelectionFrequency.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            textFieldSelectionDensity.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
          
          if let renderSelectionFrequency: Double = self.renderPrimitiveSelectionFrequency
          {
            textFieldSelectionFrequency.doubleValue = renderSelectionFrequency
          }
          else
          {
            textFieldSelectionFrequency.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
          
          if let renderSelectionDensity: Double = self.renderPrimitiveSelectionDensity
          {
            textFieldSelectionDensity.doubleValue = renderSelectionDensity
          }
          else
          {
            textFieldSelectionDensity.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      
      if let textFieldBondSelectionIntensityLevel: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldBondSelectionIntensityLevel.isEditable = false
        textFieldBondSelectionIntensityLevel.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldBondSelectionIntensityLevel.isEditable = enabled
          if let renderSelectionIntensityLevel: Double = self.renderPrimitiveSelectionIntensity
          {
            textFieldBondSelectionIntensityLevel.doubleValue = renderSelectionIntensityLevel
          }
          else
          {
            textFieldBondSelectionIntensityLevel.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
        
      if let sliderSelectionIntensityLevel: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderSelectionIntensityLevel.isEnabled = false
        sliderSelectionIntensityLevel.minValue = 0.0
        sliderSelectionIntensityLevel.maxValue = 2.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderSelectionIntensityLevel.isEnabled = enabled
          if let renderSelectionIntensityLevel: Double = self.renderPrimitiveSelectionIntensity
          {
            sliderSelectionIntensityLevel.doubleValue = renderSelectionIntensityLevel
          }
        }
      }
        
      
      if let textFieldSelectionScaling: NSTextField = view.viewWithTag(6) as? NSTextField
      {
        textFieldSelectionScaling.isEditable = false
        textFieldSelectionScaling.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldSelectionScaling.isEditable = enabled
          if let renderSelectionScaling: Double = self.renderPrimitiveSelectionScaling
          {
            textFieldSelectionScaling.doubleValue = renderSelectionScaling
          }
          else
          {
            textFieldSelectionScaling.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderSelectionScaling: NSSlider = view.viewWithTag(7) as? NSSlider
      {
        sliderSelectionScaling.isEnabled = false
        sliderSelectionScaling.minValue = 1.0
        sliderSelectionScaling.maxValue = 2.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderSelectionScaling.isEnabled = enabled
          if let renderSelectionScaling: Double = self.renderPrimitiveSelectionScaling
          {
            sliderSelectionScaling.doubleValue = renderSelectionScaling
          }
        }
      }
      
    case "PrimitiveHSVPropertiesCell":
      // Hue
      if let textFieldHue: NSTextField = view.viewWithTag(1) as? NSTextField
      {
        textFieldHue.isEditable = false
        textFieldHue.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldHue.isEditable = enabled
          if let renderBondHue: Double = self.renderPrimitiveHue
          {
            textFieldHue.doubleValue = renderBondHue
          }
        }
      }
      
      // Saturation
      if let textFieldSaturation: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldSaturation.isEditable = false
        textFieldSaturation.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldSaturation.isEditable = enabled
          if let renderBondSaturation: Double = self.renderPrimitiveSaturation
          {
            textFieldSaturation.doubleValue = renderBondSaturation
          }
        }
      }
      
      // Value
      if let textFieldValue: NSTextField = view.viewWithTag(3) as? NSTextField
      {
        textFieldValue.isEditable = false
        textFieldValue.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldValue.isEditable = enabled
          if let renderBondValue: Double = self.renderPrimitiveValue
          {
            textFieldValue.doubleValue = renderBondValue
          }
        }
      }
      
      if let sliderHue: NSSlider = view.viewWithTag(4) as? NSSlider
      {
        sliderHue.isEnabled = false
        sliderHue.minValue = 0.0
        sliderHue.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderHue.isEnabled = enabled
          if let renderBondHue: Double = self.renderPrimitiveHue
          {
            sliderHue.doubleValue = renderBondHue
          }
        }
      }
      
      if let sliderSaturation: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderSaturation.isEnabled = false
        sliderSaturation.minValue = 0.0
        sliderSaturation.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderSaturation.isEnabled = enabled
          if let renderBondSaturation: Double = self.renderPrimitiveSaturation
          {
            sliderSaturation.doubleValue = renderBondSaturation
          }
        }
      }
      
    
      if let sliderValue: NSSlider = view.viewWithTag(6) as? NSSlider
      {
        sliderValue.isEnabled = false
        sliderValue.minValue = 0.0
        sliderValue.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderValue.isEnabled = enabled
          if let renderBondValue: Double = self.renderPrimitiveValue
          {
            sliderValue.doubleValue = renderBondValue
          }
        }
      }
      
    case "PrimitiveFrontPropertiesCell":
      
      // High dynamic range
      if let button: NSButton = view.viewWithTag(1) as? NSButton
      {
        button.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          button.isEnabled = enabled
          
          if let renderPrimitiveFrontSideHDR: Bool = self.renderPrimitiveFrontSideHDR
          {
            button.allowsMixedState = false
            button.state = renderPrimitiveFrontSideHDR ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            button.allowsMixedState = true
            button.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Exposure
      if let textFieldExposure: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldExposure.isEditable = false
        textFieldExposure.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldExposure.isEditable = enabled
          if let renderPrimitiveFrontSideHDRExposure: Double = self.renderPrimitiveFrontSideHDRExposure
          {
            textFieldExposure.doubleValue = renderPrimitiveFrontSideHDRExposure
          }
          else
          {
            textFieldExposure.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderExposure: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderExposure.isEnabled = false
        sliderExposure.minValue = 0.0
        sliderExposure.maxValue = 3.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderExposure.isEnabled = enabled
          if let renderPrimitiveFrontSideHDRExposure: Double = self.renderPrimitiveFrontSideHDRExposure
          {
            sliderExposure.doubleValue = renderPrimitiveFrontSideHDRExposure
          }
        }
      }
      
      
      // ambient intensity and color
      if let textFieldFrontAmbientIntensity: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldFrontAmbientIntensity.isEditable = false
        textFieldFrontAmbientIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldFrontAmbientIntensity.isEditable = enabled
          if let ambientIntensity = self.renderPrimitiveFrontSideAmbientIntensity
          {
            textFieldFrontAmbientIntensity.doubleValue = ambientIntensity
          }
          else
          {
            textFieldFrontAmbientIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderFrontAmbientIntensity: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderFrontAmbientIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderFrontAmbientIntensity.isEnabled = enabled
          if let ambientIntensity = self.renderPrimitiveFrontSideAmbientIntensity
          {
            sliderFrontAmbientIntensity.minValue = 0.0
            sliderFrontAmbientIntensity.maxValue = 1.0
            sliderFrontAmbientIntensity.doubleValue = ambientIntensity
          }
        }
      }
      if let ambientFrontSideColor: NSColorWell = view.viewWithTag(6) as? NSColorWell
      {
        ambientFrontSideColor.isEnabled = false
        ambientFrontSideColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          ambientFrontSideColor.isEnabled = enabled
          if let color = self.renderPrimitiveFrontSideAmbientColor
          {
            ambientFrontSideColor.color = color
          }
        }
      }
      
      // diffuse intensity and color
      if let textFieldFrontDiffuseIntensity: NSTextField = view.viewWithTag(7) as? NSTextField
      {
        textFieldFrontDiffuseIntensity.isEditable = false
        textFieldFrontDiffuseIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldFrontDiffuseIntensity.isEditable = enabled
          if let diffuseIntensity = self.renderPrimitiveFrontSideDiffuseIntensity
          {
            textFieldFrontDiffuseIntensity.doubleValue = diffuseIntensity
          }
          else
          {
            textFieldFrontDiffuseIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderFrontDiffuseIntensity: NSSlider = view.viewWithTag(8) as? NSSlider
      {
        sliderFrontDiffuseIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderFrontDiffuseIntensity.isEnabled = enabled
          if let diffuseIntensity = self.renderPrimitiveFrontSideDiffuseIntensity
          {
            sliderFrontDiffuseIntensity.minValue = 0.0
            sliderFrontDiffuseIntensity.maxValue = 1.0
            sliderFrontDiffuseIntensity.doubleValue = diffuseIntensity
          }
        }
      }
      if let diffuseFrontSideColor: NSColorWell = view.viewWithTag(9) as? NSColorWell
      {
        diffuseFrontSideColor.isEnabled = false
        diffuseFrontSideColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          diffuseFrontSideColor.isEnabled = enabled
          if let color = self.renderPrimitiveFrontSideDiffuseColor
          {
            diffuseFrontSideColor.color = color
          }
        }
      }
      
      // specular intensity and color
      if let textFieldFrontSpecularIntensity: NSTextField = view.viewWithTag(10) as? NSTextField
      {
        textFieldFrontSpecularIntensity.isEditable = false
        textFieldFrontSpecularIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldFrontSpecularIntensity.isEditable = enabled
          if let specularIntensity = self.renderPrimitiveFrontSideSpecularIntensity
          {
            textFieldFrontSpecularIntensity.doubleValue = specularIntensity
          }
          else
          {
            textFieldFrontSpecularIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderFrontSpecularIntensity: NSSlider = view.viewWithTag(11) as? NSSlider
      {
        sliderFrontSpecularIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderFrontSpecularIntensity.isEnabled = enabled
          if let specularIntensity = self.renderPrimitiveFrontSideSpecularIntensity
          {
            sliderFrontSpecularIntensity.minValue = 0.0
            sliderFrontSpecularIntensity.maxValue = 1.0
            sliderFrontSpecularIntensity.doubleValue = specularIntensity
          }
        }
      }
      if let specularFrontSideColor: NSColorWell = view.viewWithTag(12) as? NSColorWell
      {
        specularFrontSideColor.isEnabled = false
        specularFrontSideColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          specularFrontSideColor.isEnabled = enabled
          if let color = self.renderPrimitiveFrontSideSpecularColor
          {
            specularFrontSideColor.color = color
          }
        }
      }
      
      
      
      if let textFieldFrontShininess: NSTextField = view.viewWithTag(13) as? NSTextField
      {
        textFieldFrontShininess.isEditable = false
        textFieldFrontShininess.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldFrontShininess.isEditable = enabled
          if let shininess = self.renderPrimitiveFrontSideShininess
          {
            textFieldFrontShininess.doubleValue = shininess
          }
          else
          {
            textFieldFrontShininess.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderFrontShininess: NSSlider = view.viewWithTag(14) as? NSSlider
      {
        sliderFrontShininess.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderFrontShininess.isEnabled = enabled
          if let shininess = self.renderPrimitiveFrontSideShininess
          {
            sliderFrontShininess.minValue = 0.0
            sliderFrontShininess.maxValue = 256.0
            sliderFrontShininess.doubleValue = shininess
          }
        }
      }
    case "PrimitiveBackPropertiesCell":
      
      // High dynamic range
      if let button: NSButton = view.viewWithTag(1) as? NSButton
      {
        button.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          button.isEnabled = enabled
          if let renderPrimitiveHDR: Bool = self.renderPrimitiveBackSideHDR
          {
            button.allowsMixedState = false
            button.state = renderPrimitiveHDR ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            button.allowsMixedState = true
            button.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Exposure
      if let textFieldExposure: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldExposure.isEditable = false
        textFieldExposure.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldExposure.isEditable = enabled
          if let renderPrimitiveBackSideHDRExposure: Double = self.renderPrimitiveBackSideHDRExposure
          {
            textFieldExposure.doubleValue = renderPrimitiveBackSideHDRExposure
          }
          else
          {
            textFieldExposure.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderExposure: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderExposure.isEnabled = false
        sliderExposure.minValue = 0.0
        sliderExposure.maxValue = 3.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderExposure.isEnabled = enabled
          if let renderPrimitiveBackSideHDRExposure: Double = self.renderPrimitiveBackSideHDRExposure
          {
            sliderExposure.doubleValue = renderPrimitiveBackSideHDRExposure
          }
        }
      }
      
      
      // Ambient color
      if let textFieldBackAmbientIntensity: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldBackAmbientIntensity.isEditable = false
        textFieldBackAmbientIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldBackAmbientIntensity.isEditable = enabled
          if let ambientIntensity = self.renderPrimitiveBackSideAmbientIntensity
          {
            textFieldBackAmbientIntensity.doubleValue = ambientIntensity
          }
          else
          {
            textFieldBackAmbientIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderBackAmbientIntensity: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderBackAmbientIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderBackAmbientIntensity.isEnabled = enabled
          if let ambientIntensity = self.renderPrimitiveBackSideAmbientIntensity
          {
            sliderBackAmbientIntensity.minValue = 0.0
            sliderBackAmbientIntensity.maxValue = 1.0
            sliderBackAmbientIntensity.doubleValue = ambientIntensity
          }
        }
      }
      if let ambientBackSideColor: NSColorWell = view.viewWithTag(6) as? NSColorWell
      {
        ambientBackSideColor.isEnabled = false
        ambientBackSideColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          ambientBackSideColor.isEnabled = enabled
          if let color = self.renderPrimitiveBackSideAmbientColor
          {
            ambientBackSideColor.color = color
          }
        }
      }
      
      // Diffuse color
      if let textFieldBackDiffuseIntensity: NSTextField = view.viewWithTag(7) as? NSTextField
      {
        textFieldBackDiffuseIntensity.isEditable = false
        textFieldBackDiffuseIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldBackDiffuseIntensity.isEditable = enabled
          if let diffuseIntensity = self.renderPrimitiveBackSideDiffuseIntensity
          {
            textFieldBackDiffuseIntensity.doubleValue = diffuseIntensity
          }
          else
          {
            textFieldBackDiffuseIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderBackDiffuseIntensity: NSSlider = view.viewWithTag(8) as? NSSlider
      {
        sliderBackDiffuseIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderBackDiffuseIntensity.isEnabled = enabled
          if let diffuseIntensity = self.renderPrimitiveBackSideDiffuseIntensity
          {
            sliderBackDiffuseIntensity.minValue = 0.0
            sliderBackDiffuseIntensity.maxValue = 1.0
            sliderBackDiffuseIntensity.doubleValue = diffuseIntensity
          }
        }
      }
      if let diffuseBackSideColor: NSColorWell = view.viewWithTag(9) as? NSColorWell
      {
        diffuseBackSideColor.isEnabled = false
        diffuseBackSideColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          diffuseBackSideColor.isEnabled = enabled
          if let color = self.renderPrimitiveBackSideDiffuseColor
          {
            diffuseBackSideColor.color = color
          }
        }
      }
      
      // Specular color
      if let textFieldBackSpecularIntensity: NSTextField = view.viewWithTag(10) as? NSTextField
      {
        textFieldBackSpecularIntensity.isEditable = false
        textFieldBackSpecularIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldBackSpecularIntensity.isEditable = enabled
          if let specularIntensity = self.renderPrimitiveBackSideSpecularIntensity
          {
            textFieldBackSpecularIntensity.doubleValue = specularIntensity
          }
          else
          {
            textFieldBackSpecularIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderBackSpecularIntensity: NSSlider = view.viewWithTag(11) as? NSSlider
      {
        sliderBackSpecularIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderBackSpecularIntensity.isEnabled = enabled
          if let specularIntensity = self.renderPrimitiveBackSideSpecularIntensity
          {
            sliderBackSpecularIntensity.minValue = 0.0
            sliderBackSpecularIntensity.maxValue = 1.0
            sliderBackSpecularIntensity.doubleValue = specularIntensity
          }
        }
      }
      if let specularBackSideColor: NSColorWell = view.viewWithTag(12) as? NSColorWell
      {
        specularBackSideColor.isEnabled = false
        specularBackSideColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          specularBackSideColor.isEnabled = enabled
          if let color = self.renderPrimitiveBackSideSpecularColor
          {
            specularBackSideColor.color = color
          }
        }
      }
      
      // Shininess
      if let textFieldBackShininess: NSTextField = view.viewWithTag(13) as? NSTextField
      {
        textFieldBackShininess.isEditable = false
        textFieldBackShininess.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          textFieldBackShininess.isEditable = enabled
          if let shininess = self.renderPrimitiveBackSideShininess
          {
            textFieldBackShininess.doubleValue = shininess
          }
          else
          {
            textFieldBackShininess.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderBackShininess: NSSlider = view.viewWithTag(14) as? NSSlider
      {
        sliderBackShininess.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is PrimitiveEditor}).isEmpty
        {
          sliderBackShininess.isEnabled = enabled
          if let shininess = self.renderPrimitiveBackSideShininess
          {
            sliderBackShininess.minValue = 0.0
            sliderBackShininess.maxValue = 256.0
            sliderBackShininess.doubleValue = shininess
          }
        }
      }
    default:
      break
    }
  }
  
  func setPropertiesRibbonTableCells(on view: NSTableCellView, identifier: String, enabled: Bool)
  {
    switch identifier
    {
    case "ProteinRibbonsRepresentationCell":
      // Edge cueing
      if let popUpButtonEdgeCueing: iRASPAPopUpButton = view.viewWithTag(6) as? iRASPAPopUpButton
      {
        popUpButtonEdgeCueing.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.proteinRibbonEditor != nil}).isEmpty
        {
          popUpButtonEdgeCueing.isEditable = enabled
          popUpButtonEdgeCueing.toolTip = "Depth cues drawn around these ribbons, kept apart from the atoms so a protein can be shown with cued ribbons over plain atoms or the reverse. Choosing the Fancy style switches the contours on"
          if let cueing: RKEdgeCueing = self.getRibbonEdgeCueing()
          {
            popUpButtonEdgeCueing.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpButtonEdgeCueing.selectItem(withTitle: cueing.displayName)
          }
          else
          {
            popUpButtonEdgeCueing.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }

      if let popUpButtonSecondaryStructure: iRASPAPopUpButton = view.viewWithTag(5) as? iRASPAPopUpButton
      {
        popUpButtonSecondaryStructure.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.proteinRibbonEditor != nil}).isEmpty
        {
          popUpButtonSecondaryStructure.isEditable = enabled
          if let secondaryStructureMethod = self.getRibbonSecondaryStructureMethod()
          {
            popUpButtonSecondaryStructure.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpButtonSecondaryStructure.selectItem(withTitle: secondaryStructureMethod.displayName)
          }
          else
          {
            popUpButtonSecondaryStructure.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      
      if let popUpButtonSpline: iRASPAPopUpButton = view.viewWithTag(4) as? iRASPAPopUpButton
      {
        popUpButtonSpline.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.proteinRibbonEditor != nil}).isEmpty
        {
          popUpButtonSpline.isEditable = enabled
          if let splineType = self.getRibbonSplineType()
          {
            popUpButtonSpline.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpButtonSpline.selectItem(withTitle: splineType.displayName)
          }
          else
          {
            popUpButtonSpline.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      
      if let popUpButtonRepresentationStyle: iRASPAPopUpButton = view.viewWithTag(1) as? iRASPAPopUpButton
      {
        popUpButtonRepresentationStyle.isEditable = false
        if !iRASPAObjects.filter({$0.object.proteinRibbonEditor != nil}).isEmpty
        {
          let canEdit: Bool = (proxyProject?.isEditable ?? false) && enabled
          popUpButtonRepresentationStyle.isEditable = canEdit
          if let representationStyle = self.getRibbonRepresentationStyle()
          {
            popUpButtonRepresentationStyle.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpButtonRepresentationStyle.removeItem(withTitle: "Custom")
            
            if representationStyle == .custom
            {
              popUpButtonRepresentationStyle.setTitle("Custom")
            }
            else
            {
              popUpButtonRepresentationStyle.selectItem(withTitle: representationStyle.displayName)
            }
          }
          else
          {
            popUpButtonRepresentationStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      
      if let popUpButtonColorSet: iRASPAPopUpButton = view.viewWithTag(2) as? iRASPAPopUpButton
      {
        popUpButtonColorSet.removeAllItems()
        ProteinRibbonColorSet.allCases.forEach { popUpButtonColorSet.addItem(withTitle: $0.displayName) }
        popUpButtonColorSet.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.proteinRibbonEditor != nil}).isEmpty
        {
          popUpButtonColorSet.isEditable = enabled
          
          if let colorSet = self.getRibbonColorSet()
          {
            popUpButtonColorSet.selectItem(withTitle: colorSet.displayName)
          }
          else
          {
            popUpButtonColorSet.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
    case "ProteinRibbonsScalingCell":
      if let checkDrawRibbonsButton: NSButton = view.viewWithTag(1) as? NSButton
      {
        checkDrawRibbonsButton.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          checkDrawRibbonsButton.isEnabled = enabled
          if let renderDrawRibbon: Bool = self.renderDrawRibbon
          {
            checkDrawRibbonsButton.allowsMixedState = false
            checkDrawRibbonsButton.state = renderDrawRibbon ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            checkDrawRibbonsButton.allowsMixedState = true
            checkDrawRibbonsButton.state = NSControl.StateValue.mixed
          }
        }
      }

      if let textFieldRibbonScaling: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldRibbonScaling.isEditable = false
        textFieldRibbonScaling.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          textFieldRibbonScaling.isEditable = enabled
          if let renderRibbonScaleFactor: Double = self.renderRibbonScaleFactor
          {
            textFieldRibbonScaling.doubleValue = renderRibbonScaleFactor
          }
          else
          {
            textFieldRibbonScaling.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      
      if let sliderRibbonScaling: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderRibbonScaling.isEnabled = false
        sliderRibbonScaling.minValue = 0.1
        sliderRibbonScaling.maxValue = 2.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          sliderRibbonScaling.isEnabled = enabled
          if let renderRibbonScaleFactor: Double = self.renderRibbonScaleFactor
          {
            sliderRibbonScaling.doubleValue = renderRibbonScaleFactor
          }
        }
      }
    case "ProteinRibbonsSelectionCell":
      if let popUpbuttonSelectionStyle: iRASPAPopUpButton = view.viewWithTag(1) as? iRASPAPopUpButton,
         let textFieldSelectionFrequency: NSTextField = view.viewWithTag(2) as? NSTextField,
         let textFieldSelectionDensity: NSTextField = view.viewWithTag(3) as? NSTextField
      {
        popUpbuttonSelectionStyle.isEditable = false
        textFieldSelectionFrequency.isEditable = false
        textFieldSelectionFrequency.stringValue = ""
        textFieldSelectionDensity.isEditable = false
        textFieldSelectionDensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          popUpbuttonSelectionStyle.isEditable = enabled
          textFieldSelectionFrequency.isEditable = enabled
          textFieldSelectionDensity.isEditable = enabled
          
          if let selectionStyle: RKSelectionStyle = self.renderRibbonSelectionStyle
          {
            popUpbuttonSelectionStyle.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonSelectionStyle.selectItem(at: selectionStyle.rawValue)
            
            if selectionStyle == .glow
            {
              textFieldSelectionFrequency.isEditable = false
              textFieldSelectionDensity.isEditable = false
            }
          }
          else
          {
            popUpbuttonSelectionStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
            textFieldSelectionFrequency.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            textFieldSelectionDensity.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
          
          if let renderSelectionFrequency: Double = self.renderRibbonSelectionFrequency
          {
            textFieldSelectionFrequency.doubleValue = renderSelectionFrequency
          }
          else
          {
            textFieldSelectionFrequency.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
          
          if let renderSelectionDensity: Double = self.renderRibbonSelectionDensity
          {
            textFieldSelectionDensity.doubleValue = renderSelectionDensity
          }
          else
          {
            textFieldSelectionDensity.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      
      if let textFieldRibbonSelectionIntensityLevel: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldRibbonSelectionIntensityLevel.isEditable = false
        textFieldRibbonSelectionIntensityLevel.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          textFieldRibbonSelectionIntensityLevel.isEditable = enabled
          if let renderRibbonSelectionIntensityLevel: Double = self.renderRibbonSelectionIntensity
          {
            textFieldRibbonSelectionIntensityLevel.doubleValue = renderRibbonSelectionIntensityLevel
          }
          else
          {
            textFieldRibbonSelectionIntensityLevel.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      
      if let sliderRibbonSelectionIntensityLevel: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderRibbonSelectionIntensityLevel.isEnabled = false
        sliderRibbonSelectionIntensityLevel.minValue = 0.0
        sliderRibbonSelectionIntensityLevel.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          sliderRibbonSelectionIntensityLevel.isEnabled = enabled
          if let renderRibbonSelectionIntensityLevel: Double = self.renderRibbonSelectionIntensity
          {
            sliderRibbonSelectionIntensityLevel.doubleValue = renderRibbonSelectionIntensityLevel
          }
        }
      }
      
      if let textFieldSelectionScaling: NSTextField = view.viewWithTag(6) as? NSTextField
      {
        textFieldSelectionScaling.isEditable = false
        textFieldSelectionScaling.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          textFieldSelectionScaling.isEditable = enabled
          if let renderRibbonSelectionScaling: Double = self.renderRibbonSelectionScaling
          {
            textFieldSelectionScaling.doubleValue = renderRibbonSelectionScaling
          }
          else
          {
            textFieldSelectionScaling.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      
      if let sliderSelectionScaling: NSSlider = view.viewWithTag(7) as? NSSlider
      {
        sliderSelectionScaling.isEnabled = false
        sliderSelectionScaling.minValue = 1.0
        sliderSelectionScaling.maxValue = 2.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          sliderSelectionScaling.isEnabled = enabled
          if let renderRibbonSelectionScaling: Double = self.renderRibbonSelectionScaling
          {
            sliderSelectionScaling.doubleValue = renderRibbonSelectionScaling
          }
        }
      }
    case "ProteinRibbonsHDRCell":
      // High dynamic range
      if let button: NSButton = view.viewWithTag(1) as? NSButton
      {
        button.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          button.isEnabled = enabled
          
          if let renderRibbonHDR: Bool = self.renderRibbonHDR
          {
            button.allowsMixedState = false
            button.state = renderRibbonHDR ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            button.allowsMixedState = true
            button.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Exposure
      if let textFieldExposure: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldExposure.isEditable = false
        textFieldExposure.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          textFieldExposure.isEditable = enabled
          if let renderRibbonHDRExposure: Double = self.renderRibbonHDRExposure
          {
            textFieldExposure.doubleValue = renderRibbonHDRExposure
          }
          else
          {
            textFieldExposure.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderExposure: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderExposure.isEnabled = false
        sliderExposure.minValue = 0.0
        sliderExposure.maxValue = 3.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          sliderExposure.isEnabled = enabled
          if let renderRibbonHDRExposure: Double = self.renderRibbonHDRExposure
          {
            sliderExposure.doubleValue = renderRibbonHDRExposure
          }
        }
      }
      
      // Hue
      if let textFieldHue: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldHue.isEditable = false
        textFieldHue.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          textFieldHue.isEditable = enabled
          if let renderHue: Double = self.renderRibbonHue
          {
            textFieldHue.doubleValue = renderHue
          }
          else
          {
            textFieldHue.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderHue: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderHue.isEnabled = false
        sliderHue.minValue = 0.0
        sliderHue.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          sliderHue.isEnabled = enabled
          if let renderHue: Double = self.renderRibbonHue
          {
            sliderHue.doubleValue = renderHue
          }
        }
      }
      
      // Saturation
      if let textFieldSaturation: NSTextField = view.viewWithTag(6) as? NSTextField
      {
        textFieldSaturation.isEditable = false
        textFieldSaturation.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          textFieldSaturation.isEditable = enabled
          if let renderSaturation = self.renderRibbonSaturation
          {
            textFieldSaturation.doubleValue = renderSaturation
          }
          else
          {
            textFieldSaturation.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderSaturation: NSSlider = view.viewWithTag(7) as? NSSlider
      {
        sliderSaturation.isEnabled = false
        sliderSaturation.minValue = 0.0
        sliderSaturation.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          sliderSaturation.isEnabled = enabled
          if let renderSaturation = self.renderRibbonSaturation
          {
            sliderSaturation.doubleValue = renderSaturation
          }
        }
      }
      
      // Value
      if let textFieldValue: NSTextField = view.viewWithTag(8) as? NSTextField
      {
        textFieldValue.isEditable = false
        textFieldValue.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          textFieldValue.isEditable = enabled
          if let renderValue: Double = self.renderRibbonValue
          {
            textFieldValue.doubleValue = renderValue
          }
          else
          {
            textFieldValue.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderValue: NSSlider = view.viewWithTag(9) as? NSSlider
      {
        sliderValue.isEnabled = false
        sliderValue.minValue = 0.0
        sliderValue.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          sliderValue.isEnabled = enabled
          if let renderValue: Double = self.renderRibbonValue
          {
            sliderValue.doubleValue = renderValue
          }
        }
      }
    
    
    case "AtomsScalingCell":
      // Draw atoms yes/no
      if let checkDrawAtomsbutton: NSButton = view.viewWithTag(1) as? NSButton
      {
        checkDrawAtomsbutton.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          checkDrawAtomsbutton.isEnabled = enabled
          if let renderDrawAtoms: Bool = self.renderDrawAtoms
          {
            checkDrawAtomsbutton.allowsMixedState = false
            checkDrawAtomsbutton.state = renderDrawAtoms ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            checkDrawAtomsbutton.allowsMixedState = true
            checkDrawAtomsbutton.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Atom scaling
      if let textFieldAtomScaling: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldAtomScaling.isEditable = false
        textFieldAtomScaling.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          textFieldAtomScaling.isEditable = enabled
          if let renderAtomScaleFactor: Double = self.renderAtomScaleFactor
          {
            textFieldAtomScaling.doubleValue = renderAtomScaleFactor
          }
          else
          {
            textFieldAtomScaling.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      
      if let sliderAtomScaling: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderAtomScaling.isEnabled = false
        sliderAtomScaling.minValue = 0.1
        sliderAtomScaling.maxValue = 2.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          sliderAtomScaling.isEnabled = enabled
          if let renderAtomScaleFactor: Double = self.renderAtomScaleFactor
          {
            sliderAtomScaling.doubleValue = renderAtomScaleFactor
          }
        }
      }
    case "ProteinRibbonsLightingCell":
      // Ambient occlusion
      if let buttonAmbientOcclusion: NSButton = view.viewWithTag(1) as? NSButton
      {
        buttonAmbientOcclusion.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          buttonAmbientOcclusion.isEnabled = enabled
          if let renderRibbonAmbientOcclusion: Bool = self.renderRibbonAmbientOcclusion
          {
            buttonAmbientOcclusion.allowsMixedState = false
            buttonAmbientOcclusion.state = renderRibbonAmbientOcclusion ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            buttonAmbientOcclusion.allowsMixedState = true
            buttonAmbientOcclusion.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Ribbon ambient light
      if let ambientLightIntensitity: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        ambientLightIntensitity.isEditable = false
        ambientLightIntensitity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          ambientLightIntensitity.isEditable = enabled
          if let renderRibbonAmbientIntensity: Double = self.renderRibbonAmbientIntensity
          {
            ambientLightIntensitity.doubleValue = renderRibbonAmbientIntensity
          }
          else
          {
            ambientLightIntensitity.stringValue = NSLocalizedString("Mult. V.", comment: "")
          }
          
        }
      }
      if let sliderAmbientLightIntensitity: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderAmbientLightIntensitity.isEnabled = false
        sliderAmbientLightIntensitity.minValue = 0.0
        sliderAmbientLightIntensitity.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          sliderAmbientLightIntensitity.isEnabled = enabled
          if let renderRibbonAmbientIntensity: Double = self.renderRibbonAmbientIntensity
          {
            sliderAmbientLightIntensitity.doubleValue = renderRibbonAmbientIntensity
          }
        }
      }
      if let ambientColor: NSColorWell = view.viewWithTag(4) as? NSColorWell
      {
        ambientColor.isEnabled = false
        ambientColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          ambientColor.isEnabled = enabled
          if let renderRibbonAmbientColor: NSColor = self.renderRibbonAmbientColor
          {
            ambientColor.color = renderRibbonAmbientColor
          }
          else
          {
            ambientColor.color = NSColor.lightGray
          }
        }
      }
      
      // Ribbon diffuse light
      if let diffuseLightIntensitity: NSTextField = view.viewWithTag(5) as? NSTextField
      {
        diffuseLightIntensitity.isEditable = false
        diffuseLightIntensitity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          diffuseLightIntensitity.isEditable = enabled
          if let renderRibbonDiffuseIntensity: Double = self.renderRibbonDiffuseIntensity
          {
            diffuseLightIntensitity.doubleValue = renderRibbonDiffuseIntensity
          }
          else
          {
            diffuseLightIntensitity.stringValue = NSLocalizedString("Mult. V.", comment: "")
          }
        }
      }
      if let sliderDiffuseLightIntensitity: NSSlider = view.viewWithTag(6) as? NSSlider
      {
        sliderDiffuseLightIntensitity.isEnabled = false
        sliderDiffuseLightIntensitity.minValue = 0.0
        sliderDiffuseLightIntensitity.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          sliderDiffuseLightIntensitity.isEnabled = enabled
          if let renderRibbonDiffuseIntensity: Double = self.renderRibbonDiffuseIntensity
          {
            sliderDiffuseLightIntensitity.doubleValue = renderRibbonDiffuseIntensity
          }
        }
      }
      if let diffuseColor: NSColorWell = view.viewWithTag(7) as? NSColorWell
      {
        diffuseColor.isEnabled = false
        diffuseColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          diffuseColor.isEnabled = enabled
          if let renderRibbonDiffuseColor: NSColor = self.renderRibbonDiffuseColor
          {
            diffuseColor.color = renderRibbonDiffuseColor
          }
          else
          {
            diffuseColor.color = NSColor.lightGray
          }
        }
      }
      
      // Ribbon specular light
      if let specularLightIntensitity: NSTextField = view.viewWithTag(8) as? NSTextField
      {
        specularLightIntensitity.isEditable = false
        specularLightIntensitity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          specularLightIntensitity.isEditable = enabled
          if let renderRibbonSpecularIntensity: Double = self.renderRibbonSpecularIntensity
          {
            specularLightIntensitity.doubleValue = renderRibbonSpecularIntensity
          }
          else
          {
            specularLightIntensitity.stringValue = NSLocalizedString("Mult. V.", comment: "")
          }
        }
      }
      if let sliderSpecularLightIntensitity: NSSlider = view.viewWithTag(9) as? NSSlider
      {
        sliderSpecularLightIntensitity.isEnabled = false
        sliderSpecularLightIntensitity.minValue = 0.0
        sliderSpecularLightIntensitity.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          sliderSpecularLightIntensitity.isEnabled = enabled
          if let renderRibbonSpecularIntensity: Double = self.renderRibbonSpecularIntensity
          {
            sliderSpecularLightIntensitity.doubleValue = renderRibbonSpecularIntensity
          }
        }
      }
      if let specularColor: NSColorWell = view.viewWithTag(10) as? NSColorWell
      {
        specularColor.isEnabled = false
        specularColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          specularColor.isEnabled = enabled
          if let renderRibbonSpecularColor: NSColor = self.renderRibbonSpecularColor
          {
            specularColor.color = renderRibbonSpecularColor
          }
        }
      }
      
      // Ribbon shininess
      if let shininess: NSTextField = view.viewWithTag(11) as? NSTextField
      {
        shininess.isEditable = false
        shininess.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          shininess.isEditable = enabled
          if let renderRibbonShininess: Double = self.renderRibbonShininess
          {
            shininess.doubleValue = renderRibbonShininess
          }
          else
          {
            shininess.stringValue = NSLocalizedString("Mult. V.", comment: "")
          }
        }
      }
      if let sliderShininess: NSSlider = view.viewWithTag(12) as? NSSlider
      {
        sliderShininess.isEnabled = false
        sliderShininess.minValue = 0.1
        sliderShininess.maxValue = 128.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.ribbonAppearanceEditor != nil}).isEmpty
        {
          sliderShininess.isEnabled = enabled
          if let renderRibbonShininess: Double = self.renderRibbonShininess
          {
            sliderShininess.doubleValue = renderRibbonShininess
          }
        }
      }
    case "ProteinRibbonsVisualAppearanceGroup":
      disableRibbonAppearanceControls(in: view)
    default:
      break
    }
  }
  
  private func applyRibbonMeshChanges(updateIdentifiers: [OutlineViewItem], markDirty: Bool = true)
  {
    self.updateOutlineView(identifiers: updateIdentifiers)
    for treeNode in self.iRASPAObjects
    {
      treeNode.object.ribbonAppearanceEditor?.rebuildRibbonMesh()
    }
    self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
    self.windowController?.detailTabViewController?.renderViewController?.reloadData()
    self.windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    if markDirty
    {
      self.proxyProject?.representedObject.isEdited = true
    }
  }
  
  private func applyRibbonRepresentationChanges(updateIdentifiers: [OutlineViewItem], markDirty: Bool = true)
  {
    self.updateOutlineView(identifiers: updateIdentifiers)
    self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
    self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    self.windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    if markDirty
    {
      self.proxyProject?.representedObject.isEdited = true
    }
  }
  
  private func ribbonAppearanceDidChange(updateIdentifiers: [OutlineViewItem])
  {
    self.recheckRibbonRepresentationStyle()
    var identifiers: [OutlineViewItem] = updateIdentifiers
    identifiers.append(self.ribbonsRepresentationStyleCell)
    identifiers.append(self.ribbonsDNACartoonCell)
    identifiers.append(self.ribbonsPolymerCell)
    self.updateOutlineView(identifiers: identifiers)
  }
  
  func disableRibbonAppearanceControls(in view: NSView)
  {
    for subview in view.subviews
    {
      if let control: NSControl = subview as? NSControl
      {
        control.isEnabled = false
      }
      disableRibbonAppearanceControls(in: subview)
    }
  }
  
  private func hideGridRow(containing view: NSView)
  {
    var ancestor: NSView? = view.superview
    while let current = ancestor
    {
      if let grid = current as? NSGridView, let cell = grid.cell(for: view)
      {
        cell.row?.isHidden = true
        return
      }
      ancestor = current.superview
    }
  }
  
  func setPropertiesAtomTableCells(on view: NSTableCellView, identifier: String, enabled: Bool)
  {
    switch(identifier)
    {
    case "AtomsRepresentationCell":
      // Edge cueing
      if let popUpButtonEdgeCueing: iRASPAPopUpButton = view.viewWithTag(7) as? iRASPAPopUpButton
      {
        popUpButtonEdgeCueing.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          popUpButtonEdgeCueing.isEditable = enabled
          popUpButtonEdgeCueing.toolTip = "Depth cues drawn around these atoms and their bonds. Contour lines mark where a surface ends and how far the next one lies behind it, and halos darken what passes behind a nearer silhouette. Choosing the Fancy style switches the contours on, that being how the style was meant to be seen"
          if let cueing: RKEdgeCueing = self.getAtomEdgeCueing()
          {
            popUpButtonEdgeCueing.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpButtonEdgeCueing.selectItem(withTitle: cueing.displayName)
          }
          else
          {
            popUpButtonEdgeCueing.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }

      // Representation type
      if let popUpbuttonRepresentationType: iRASPAPopUpButton = view.viewWithTag(1) as? iRASPAPopUpButton
      {
        popUpbuttonRepresentationType.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          popUpbuttonRepresentationType.isEditable = enabled
          
          if let rawValue = self.getRepresentationType()?.rawValue
          {
            popUpbuttonRepresentationType.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonRepresentationType.selectItem(at: rawValue)
          }
          else
          {
            popUpbuttonRepresentationType.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      
      // Representation style
      if let popUpbuttonRepresentationStyle: iRASPAPopUpButton = view.viewWithTag(2) as? iRASPAPopUpButton
      {
        popUpbuttonRepresentationStyle.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          popUpbuttonRepresentationStyle.isEditable = enabled
          
          if let representationStyle = self.getRepresentationStyle()
          {
            popUpbuttonRepresentationStyle.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonRepresentationStyle.removeItem(withTitle: "Custom")
            
            if let index: Int = Structure.RepresentationStyle.selectableCases.firstIndex(of: representationStyle)
            {
              popUpbuttonRepresentationStyle.selectItem(at: index)
            }
            else
            {
              popUpbuttonRepresentationStyle.setTitle("Custom")
            }
          }
          else
          {
            popUpbuttonRepresentationStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      
      // Color scheme
      if let popUpbuttonColorScheme: iRASPAPopUpButton = view.viewWithTag(3) as? iRASPAPopUpButton
      {
        if let document: iRASPADocument = self.windowController?.currentDocument
        {
          popUpbuttonColorScheme.removeAllItems()
          for i in 0..<document.colorSets.count
          {
            popUpbuttonColorScheme.addItem(withTitle: document.colorSets[i].displayName)
          }
          
        }
        
        popUpbuttonColorScheme.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          popUpbuttonColorScheme.isEditable = enabled
          
          if let rawValue: String = self.getRepresentationColorScheme()
          {
            popUpbuttonColorScheme.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonColorScheme.selectItem(withTitle: rawValue)
          }
          else
          {
            popUpbuttonColorScheme.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      
      // Force Field set is chosen in Cell → Structural Properties.
      if let popUpbuttonForceField: iRASPAPopUpButton = view.viewWithTag(4) as? iRASPAPopUpButton
      {
        hideGridRow(containing: popUpbuttonForceField)
      }
      
      
      // Color order
      if let popUpbuttonColorOrder: iRASPAPopUpButton = view.viewWithTag(5) as? iRASPAPopUpButton
      {
        popUpbuttonColorOrder.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          popUpbuttonColorOrder.isEditable = enabled
          
          if let rawValue: Int = self.getRepresentationColorOrder()?.rawValue
          {
            popUpbuttonColorOrder.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonColorOrder.selectItem(at: rawValue)
          }
          else
          {
            popUpbuttonColorOrder.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      
      // Force field order
      if let popUpbuttonForceFieldOrder: iRASPAPopUpButton = view.viewWithTag(6) as? iRASPAPopUpButton
      {
        popUpbuttonForceFieldOrder.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          popUpbuttonForceFieldOrder.isEditable = enabled
          
          if let rawValue: Int = self.getRepresentationForceFieldOrder()?.rawValue
          {
            popUpbuttonForceFieldOrder.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonForceFieldOrder.selectItem(at: rawValue)
          }
          else
          {
            popUpbuttonForceFieldOrder.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
    case "AtomsSelectionCell":
      // Selection-style
      if let popUpbuttonSelectionStyle: iRASPAPopUpButton = view.viewWithTag(1) as? iRASPAPopUpButton,
         let textFieldSelectionFrequency: NSTextField = view.viewWithTag(2) as? NSTextField,
         let textFieldSelectionDensity: NSTextField = view.viewWithTag(3) as? NSTextField
      {
        popUpbuttonSelectionStyle.isEditable = false
        textFieldSelectionFrequency.isEditable = false
        textFieldSelectionFrequency.stringValue = ""
        textFieldSelectionDensity.isEditable = false
        textFieldSelectionDensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          popUpbuttonSelectionStyle.isEditable = enabled
          textFieldSelectionFrequency.isEditable = enabled
          textFieldSelectionDensity.isEditable = enabled
          
          if let selectionStyle: RKSelectionStyle = self.renderAtomSelectionStyle
          {
            popUpbuttonSelectionStyle.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonSelectionStyle.selectItem(at: selectionStyle.rawValue)
            
            if selectionStyle == .glow
            {
              textFieldSelectionFrequency.isEditable = false
              textFieldSelectionDensity.isEditable = false
            }
          }
          else
          {
            popUpbuttonSelectionStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
            textFieldSelectionFrequency.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            textFieldSelectionDensity.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
          
          if let renderSelectionFrequency: Double = self.renderAtomSelectionFrequency
          {
            textFieldSelectionFrequency.doubleValue = renderSelectionFrequency
          }
          else
          {
            textFieldSelectionFrequency.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
          
          if let renderSelectionDensity: Double = self.renderAtomSelectionDensity
          {
            textFieldSelectionDensity.doubleValue = renderSelectionDensity
          }
          else
          {
            textFieldSelectionDensity.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }

      if let textFieldAtomSelectionIntensityLevel: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldAtomSelectionIntensityLevel.isEditable = false
        textFieldAtomSelectionIntensityLevel.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          textFieldAtomSelectionIntensityLevel.isEditable = enabled
          if let renderAtomSelectionIntensityLevel: Double = self.renderAtomSelectionIntensity
          {
            textFieldAtomSelectionIntensityLevel.doubleValue = renderAtomSelectionIntensityLevel
          }
          else
          {
            textFieldAtomSelectionIntensityLevel.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      
      if let sliderAtomSelectionIntensityLevel: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderAtomSelectionIntensityLevel.isEnabled = false
        sliderAtomSelectionIntensityLevel.minValue = 0.0
        sliderAtomSelectionIntensityLevel.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          sliderAtomSelectionIntensityLevel.isEnabled = enabled
          if let renderAtomSelectionIntensityLevel: Double = self.renderAtomSelectionIntensity
          {
            sliderAtomSelectionIntensityLevel.doubleValue = renderAtomSelectionIntensityLevel
          }
        }
      }
      
    
      if let textFieldSelectionScaling: NSTextField = view.viewWithTag(6) as? NSTextField
      {
        textFieldSelectionScaling.isEditable = false
        textFieldSelectionScaling.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          textFieldSelectionScaling.isEditable = enabled
          if let renderAtomSelectionIntensityLevel: Double = self.renderAtomSelectionScaling
          {
            textFieldSelectionScaling.doubleValue = renderAtomSelectionIntensityLevel
          }
          else
          {
            textFieldSelectionScaling.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderSelectionScaling: NSSlider = view.viewWithTag(7) as? NSSlider
      {
        sliderSelectionScaling.isEnabled = false
        sliderSelectionScaling.minValue = 1.0
        sliderSelectionScaling.maxValue = 2.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          sliderSelectionScaling.isEnabled = enabled
          if let renderSelectionScaling: Double = self.renderAtomSelectionScaling
          {
            sliderSelectionScaling.doubleValue = renderSelectionScaling
          }
        }
      }
      
    case "AtomsHDRCell":
      // High dynamic range
      if let button: NSButton = view.viewWithTag(1) as? NSButton
      {
        button.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          button.isEnabled = enabled
          
          if let renderAtomHDR: Bool = self.renderAtomHDR
          {
            button.allowsMixedState = false
            button.state = renderAtomHDR ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            button.allowsMixedState = true
            button.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Exposure
      if let textFieldExposure: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldExposure.isEditable = false
        textFieldExposure.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          textFieldExposure.isEditable = enabled
          if let renderAtomHDRExposure: Double = self.renderAtomHDRExposure
          {
            textFieldExposure.doubleValue = renderAtomHDRExposure
          }
          else
          {
            textFieldExposure.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderExposure: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderExposure.isEnabled = false
        sliderExposure.minValue = 0.0
        sliderExposure.maxValue = 3.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          sliderExposure.isEnabled = enabled
          if let renderAtomHDRExposure: Double = self.renderAtomHDRExposure
          {
            sliderExposure.doubleValue = renderAtomHDRExposure
          }
        }
      }
      
      // Hue
      if let textFieldHue: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldHue.isEditable = false
        textFieldHue.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          textFieldHue.isEditable = enabled
          if let renderHue: Double = self.renderAtomHue
          {
            textFieldHue.doubleValue = renderHue
          }
          else
          {
            textFieldHue.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderHue: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderHue.isEnabled = false
        sliderHue.minValue = 0.0
        sliderHue.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          sliderHue.isEnabled = enabled
          if let renderHue: Double = self.renderAtomHue
          {
            sliderHue.doubleValue = renderHue
          }
        }
      }
      
      // Saturation
      if let textFieldSaturation: NSTextField = view.viewWithTag(6) as? NSTextField
      {
        textFieldSaturation.isEditable = false
        textFieldSaturation.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          textFieldSaturation.isEditable = enabled
          if let renderSaturation = self.renderAtomSaturation
          {
            textFieldSaturation.doubleValue = renderSaturation
          }
          else
          {
            textFieldSaturation.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderSaturation: NSSlider = view.viewWithTag(7) as? NSSlider
      {
        sliderSaturation.isEnabled = false
        sliderSaturation.minValue = 0.0
        sliderSaturation.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          sliderSaturation.isEnabled = enabled
          if let renderSaturation = self.renderAtomSaturation
          {
            sliderSaturation.doubleValue = renderSaturation
          }
        }
      }
      
      // Value
      if let textFieldValue: NSTextField = view.viewWithTag(8) as? NSTextField
      {
        textFieldValue.isEditable = false
        textFieldValue.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          textFieldValue.isEditable = enabled
          if let renderValue: Double = self.renderAtomValue
          {
            textFieldValue.doubleValue = renderValue
          }
          else
          {
            textFieldValue.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderValue: NSSlider = view.viewWithTag(9) as? NSSlider
      {
        sliderValue.isEnabled = false
        sliderValue.minValue = 0.0
        sliderValue.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          sliderValue.isEnabled = enabled
          if let renderValue: Double = self.renderAtomValue
          {
            sliderValue.doubleValue = renderValue
          }
        }
      }
    
    
    case "AtomsScalingCell":
      // Draw atoms yes/no
      if let checkDrawAtomsbutton: NSButton = view.viewWithTag(1) as? NSButton
      {
        checkDrawAtomsbutton.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          checkDrawAtomsbutton.isEnabled = enabled
          if let renderDrawAtoms: Bool = self.renderDrawAtoms
          {
            checkDrawAtomsbutton.allowsMixedState = false
            checkDrawAtomsbutton.state = renderDrawAtoms ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            checkDrawAtomsbutton.allowsMixedState = true
            checkDrawAtomsbutton.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Atom scaling
      if let textFieldAtomScaling: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldAtomScaling.isEditable = false
        textFieldAtomScaling.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          textFieldAtomScaling.isEditable = enabled
          if let renderAtomScaleFactor: Double = self.renderAtomScaleFactor
          {
            textFieldAtomScaling.doubleValue = renderAtomScaleFactor
          }
          else
          {
            textFieldAtomScaling.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      
      if let sliderAtomScaling: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderAtomScaling.isEnabled = false
        sliderAtomScaling.minValue = 0.1
        sliderAtomScaling.maxValue = 2.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          sliderAtomScaling.isEnabled = enabled
          if let renderAtomScaleFactor: Double = self.renderAtomScaleFactor
          {
            sliderAtomScaling.doubleValue = renderAtomScaleFactor
          }
        }
      }
    case "AtomsLightingCell":
      // Ambient occlusion
      if let buttonAmbientOcclusion: NSButton = view.viewWithTag(1) as? NSButton
      {
        buttonAmbientOcclusion.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          buttonAmbientOcclusion.isEnabled = enabled
          if let renderAtomAmbientOcclusion: Bool = self.renderAtomAmbientOcclusion
          {
            buttonAmbientOcclusion.allowsMixedState = false
            buttonAmbientOcclusion.state = renderAtomAmbientOcclusion ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            buttonAmbientOcclusion.allowsMixedState = true
            buttonAmbientOcclusion.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Atom ambient light
      if let ambientLightIntensitity: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        ambientLightIntensitity.isEditable = false
        ambientLightIntensitity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          ambientLightIntensitity.isEditable = enabled
          if let renderAtomAmbientIntensity: Double = self.renderAtomAmbientIntensity
          {
            ambientLightIntensitity.doubleValue = renderAtomAmbientIntensity
          }
          else
          {
            ambientLightIntensitity.stringValue = NSLocalizedString("Mult. V.", comment: "")
          }
          
        }
      }
      if let sliderAmbientLightIntensitity: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderAmbientLightIntensitity.isEnabled = false
        sliderAmbientLightIntensitity.minValue = 0.0
        sliderAmbientLightIntensitity.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          sliderAmbientLightIntensitity.isEnabled = enabled
          if let renderAtomAmbientIntensity: Double = self.renderAtomAmbientIntensity
          {
            sliderAmbientLightIntensitity.doubleValue = renderAtomAmbientIntensity
          }
        }
      }
      if let ambientColor: NSColorWell = view.viewWithTag(4) as? NSColorWell
      {
        ambientColor.isEnabled = false
        ambientColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          ambientColor.isEnabled = enabled
          if let renderAtomAmbientColor: NSColor = self.renderAtomAmbientColor
          {
            ambientColor.color = renderAtomAmbientColor
          }
          else
          {
            ambientColor.color = NSColor.lightGray
          }
        }
      }
      
      // Atom diffuse light
      if let diffuseLightIntensitity: NSTextField = view.viewWithTag(5) as? NSTextField
      {
        diffuseLightIntensitity.isEditable = false
        diffuseLightIntensitity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          diffuseLightIntensitity.isEditable = enabled
          if let renderAtomDiffuseIntensity: Double = self.renderAtomDiffuseIntensity
          {
            diffuseLightIntensitity.doubleValue = renderAtomDiffuseIntensity
          }
          else
          {
            diffuseLightIntensitity.stringValue = NSLocalizedString("Mult. V.", comment: "")
          }
        }
      }
      if let sliderDiffuseLightIntensitity: NSSlider = view.viewWithTag(6) as? NSSlider
      {
        sliderDiffuseLightIntensitity.isEnabled = false
        sliderDiffuseLightIntensitity.minValue = 0.0
        sliderDiffuseLightIntensitity.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          sliderDiffuseLightIntensitity.isEnabled = enabled
          if let renderAtomDiffuseIntensity: Double = self.renderAtomDiffuseIntensity
          {
            sliderDiffuseLightIntensitity.doubleValue = renderAtomDiffuseIntensity
          }
        }
      }
      if let diffuseColor: NSColorWell = view.viewWithTag(7) as? NSColorWell
      {
        diffuseColor.isEnabled = false
        diffuseColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          diffuseColor.isEnabled = enabled
          if let renderAtomDiffuseColor: NSColor = self.renderAtomDiffuseColor
          {
            diffuseColor.color = renderAtomDiffuseColor
          }
          else
          {
            diffuseColor.color = NSColor.lightGray
          }
        }
      }
      
      // Atom specular light
      if let specularLightIntensitity: NSTextField = view.viewWithTag(8) as? NSTextField
      {
        specularLightIntensitity.isEditable = false
        specularLightIntensitity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          specularLightIntensitity.isEditable = enabled
          if let renderAtomSpecularIntensity: Double = self.renderAtomSpecularIntensity
          {
            specularLightIntensitity.doubleValue = renderAtomSpecularIntensity
          }
          else
          {
            specularLightIntensitity.stringValue = NSLocalizedString("Mult. V.", comment: "")
          }
        }
      }
      if let sliderSpecularLightIntensitity: NSSlider = view.viewWithTag(9) as? NSSlider
      {
        sliderSpecularLightIntensitity.isEnabled = false
        sliderSpecularLightIntensitity.minValue = 0.0
        sliderSpecularLightIntensitity.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          sliderSpecularLightIntensitity.isEnabled = enabled
          if let renderAtomSpecularIntensity: Double = self.renderAtomSpecularIntensity
          {
            sliderSpecularLightIntensitity.doubleValue = renderAtomSpecularIntensity
          }
        }
      }
      if let specularColor: NSColorWell = view.viewWithTag(10) as? NSColorWell
      {
        specularColor.isEnabled = false
        specularColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          specularColor.isEnabled = enabled
          if let renderAtomSpecularColor: NSColor = self.renderAtomSpecularColor
          {
            specularColor.color = renderAtomSpecularColor
          }
        }
      }
      
      // Atom specular shininess
      if let shininess: NSTextField = view.viewWithTag(11) as? NSTextField
      {
        shininess.isEditable = false
        shininess.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          shininess.isEditable = enabled
          if let renderAtomShininess: Double = self.renderAtomShininess
          {
            shininess.doubleValue = renderAtomShininess
          }
          else
          {
            shininess.stringValue = NSLocalizedString("Mult. V.", comment: "")
          }
        }
      }
      if let sliderShininess: NSSlider = view.viewWithTag(12) as? NSSlider
      {
        sliderShininess.isEnabled = false
        sliderShininess.minValue = 0.1
        sliderShininess.maxValue = 128.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AtomStructureEditor}).isEmpty
        {
          sliderShininess.isEnabled = enabled
          if let renderAtomShininess: Double = self.renderAtomShininess
          {
            sliderShininess.doubleValue = renderAtomShininess
          }
        }
      }
    default:
      break
    }
  }
  
  func setPropertiesBondTableCells(on view: NSTableCellView, identifier: String, enabled: Bool)
  {
    switch(identifier)
    {
    case "BondsScalingCell":
      // Draw bonds yes/no
      if let checkDrawBondsbutton: NSButton = view.viewWithTag(1) as? NSButton
      {
        checkDrawBondsbutton.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          checkDrawBondsbutton.isEnabled = enabled
          if let renderDrawBonds: Bool = self.renderDrawBonds
          {
            checkDrawBondsbutton.allowsMixedState = false
            checkDrawBondsbutton.state = renderDrawBonds ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            checkDrawBondsbutton.allowsMixedState = true
            checkDrawBondsbutton.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Bond scaling
      if let textFieldBondScaling: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldBondScaling.isEditable = false
        textFieldBondScaling.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          textFieldBondScaling.isEditable = enabled
          if let renderBondScaleFactor: Double = self.renderBondScaleFactor
          {
            textFieldBondScaling.doubleValue = renderBondScaleFactor
          }
        }
      }
      if let sliderBondScaling: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderBondScaling.isEnabled = false
        sliderBondScaling.minValue = 0.1
        sliderBondScaling.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          sliderBondScaling.isEnabled = enabled
          if let renderBondScaleFactor: Double = self.renderBondScaleFactor
          {
            sliderBondScaling.doubleValue = renderBondScaleFactor
          }
        }
      }
      
      // Bond color mode
      if let popUpbuttonBondColorMode: iRASPAPopUpButton = view.viewWithTag(4) as? iRASPAPopUpButton
      {
        popUpbuttonBondColorMode.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          popUpbuttonBondColorMode.isEditable = enabled
          if let rawValue: Int = self.renderBondColorMode?.rawValue
          {
            popUpbuttonBondColorMode.selectItem(at: rawValue)
          }
        }
      }
    case "BondsSelectionCell":
      // Selection-style
      if let popUpbuttonSelectionStyle: iRASPAPopUpButton = view.viewWithTag(1) as? iRASPAPopUpButton,
         let textFieldSelectionFrequency: NSTextField = view.viewWithTag(2) as? NSTextField,
         let textFieldSelectionDensity: NSTextField = view.viewWithTag(3) as? NSTextField
      {
        popUpbuttonSelectionStyle.isEditable = false
        textFieldSelectionFrequency.isEditable = false
        textFieldSelectionFrequency.stringValue = ""
        textFieldSelectionDensity.isEditable = false
        textFieldSelectionDensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          popUpbuttonSelectionStyle.isEditable = enabled
          textFieldSelectionFrequency.isEditable = enabled
          textFieldSelectionDensity.isEditable = enabled
          
          if let selectionStyle: RKSelectionStyle = self.renderBondSelectionStyle
          {
            popUpbuttonSelectionStyle.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonSelectionStyle.selectItem(at: selectionStyle.rawValue)
            
            if selectionStyle == .glow
            {
              textFieldSelectionFrequency.isEditable = false
              textFieldSelectionDensity.isEditable = false
            }
          }
          else
          {
            popUpbuttonSelectionStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
            textFieldSelectionFrequency.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            textFieldSelectionDensity.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
          
          if let renderSelectionFrequency: Double = self.renderBondSelectionFrequency
          {
            textFieldSelectionFrequency.doubleValue = renderSelectionFrequency
          }
          else
          {
            textFieldSelectionFrequency.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
          
          if let renderSelectionDensity: Double = self.renderBondSelectionDensity
          {
            textFieldSelectionDensity.doubleValue = renderSelectionDensity
          }
          else
          {
            textFieldSelectionDensity.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      
      if let textFieldBondSelectionIntensityLevel: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldBondSelectionIntensityLevel.isEditable = false
        textFieldBondSelectionIntensityLevel.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
          {
            textFieldBondSelectionIntensityLevel.isEditable = enabled
            if let renderBondSelectionIntensityLevel: Double = self.renderBondSelectionIntensity
            {
              textFieldBondSelectionIntensityLevel.doubleValue = renderBondSelectionIntensityLevel
            }
            else
            {
              textFieldBondSelectionIntensityLevel.stringValue = NSLocalizedString("Multiple Values", comment: "")
            }
          }
        }
        
        if let sliderBondSelectionIntensityLevel: NSSlider = view.viewWithTag(5) as? NSSlider
        {
          sliderBondSelectionIntensityLevel.isEnabled = false
          sliderBondSelectionIntensityLevel.minValue = 0.0
          sliderBondSelectionIntensityLevel.maxValue = 1.0
          if proxyProject != nil,
             !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
          {
            sliderBondSelectionIntensityLevel.isEnabled = enabled
            if let renderBondSelectionIntensityLevel: Double = self.renderBondSelectionIntensity
            {
              sliderBondSelectionIntensityLevel.doubleValue = renderBondSelectionIntensityLevel
            }
          }
        }
        
      
        if let textFieldBondSelectionScaling: NSTextField = view.viewWithTag(6) as? NSTextField
        {
          textFieldBondSelectionScaling.isEditable = false
          textFieldBondSelectionScaling.stringValue = ""
          if proxyProject != nil,
             !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
          {
            textFieldBondSelectionScaling.isEditable = enabled
            if let renderBondSelectionScaling: Double = self.renderBondSelectionScaling
            {
              textFieldBondSelectionScaling.doubleValue = renderBondSelectionScaling
            }
            else
            {
              textFieldBondSelectionScaling.stringValue = NSLocalizedString("Multiple Values", comment: "")
            }
          }
        }
        if let sliderBondSelectionScaling: NSSlider = view.viewWithTag(7) as? NSSlider
        {
          sliderBondSelectionScaling.isEnabled = false
          sliderBondSelectionScaling.minValue = 1.0
          sliderBondSelectionScaling.maxValue = 2.0
          if proxyProject != nil,
             !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
          {
            sliderBondSelectionScaling.isEnabled = enabled
            if let renderBondSelectionScaling: Double = self.renderBondSelectionScaling
            {
              sliderBondSelectionScaling.doubleValue = renderBondSelectionScaling
            }
          }
        }
    case "BondsHDRCell":
      // Use High Dynamic Range yes/no
      if let checkDrawHDRButton: NSButton = view.viewWithTag(1) as? NSButton
      {
        checkDrawHDRButton.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          checkDrawHDRButton.isEnabled = enabled
          if let renderHighDynamicRange: Bool = self.renderBondHDR
          {
            checkDrawHDRButton.allowsMixedState = false
            checkDrawHDRButton.state = renderHighDynamicRange ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            checkDrawHDRButton.allowsMixedState = true
            checkDrawHDRButton.state = NSControl.StateValue.mixed
          }
        }
      }
      
      
      // Exposure
      if let textFieldExposure: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldExposure.isEditable = false
        textFieldExposure.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          textFieldExposure.isEditable = enabled
          if let renderBondHDRExposure: Double = self.renderBondHDRExposure
          {
            textFieldExposure.doubleValue = renderBondHDRExposure
          }
        }
      }
      if let sliderExposure: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderExposure.isEnabled = false
        sliderExposure.minValue = 0.0
        sliderExposure.maxValue = 3.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          sliderExposure.isEnabled = enabled
          if let renderBondHDRExposure: Double = self.renderBondHDRExposure
          {
            sliderExposure.doubleValue = renderBondHDRExposure
          }
        }
      }
      
      // Hue
      if let textFieldHue: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldHue.isEditable = false
        textFieldHue.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          textFieldHue.isEditable = enabled
          if let renderBondHue: Double = self.renderBondHue
          {
            textFieldHue.doubleValue = renderBondHue
          }
        }
      }
      if let sliderHue: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderHue.isEnabled = false
        sliderHue.minValue = 0.0
        sliderHue.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          sliderHue.isEnabled = enabled
          if let renderBondHue: Double = self.renderBondHue
          {
            sliderHue.doubleValue = renderBondHue
          }
        }
      }
      
      // Saturation
      if let textFieldSaturation: NSTextField = view.viewWithTag(6) as? NSTextField
      {
        textFieldSaturation.isEditable = false
        textFieldSaturation.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          textFieldSaturation.isEditable = enabled
          if let renderBondSaturation: Double = self.renderBondSaturation
          {
            textFieldSaturation.doubleValue = renderBondSaturation
          }
        }
      }
      if let sliderSaturation: NSSlider = view.viewWithTag(7) as? NSSlider
      {
        sliderSaturation.isEnabled = false
        sliderSaturation.minValue = 0.0
        sliderSaturation.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          sliderSaturation.isEnabled = enabled
          if let renderBondSaturation: Double = self.renderBondSaturation
          {
            sliderSaturation.doubleValue = renderBondSaturation
          }
        }
      }
      
      // Value
      if let textFieldValue: NSTextField = view.viewWithTag(8) as? NSTextField
      {
        textFieldValue.isEditable = false
        textFieldValue.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          textFieldValue.isEditable = enabled
          if let renderBondValue: Double = self.renderBondValue
          {
            textFieldValue.doubleValue = renderBondValue
          }
        }
      }
      if let sliderValue: NSSlider = view.viewWithTag(9) as? NSSlider
      {
        sliderValue.isEnabled = false
        sliderValue.minValue = 0.0
        sliderValue.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          sliderValue.isEnabled = enabled
          if let renderBondValue: Double = self.renderBondValue
          {
            sliderValue.doubleValue = renderBondValue
          }
        }
      }
      
    case "BondsLightingCell":
      // Use ambient occlusion yes/no
      if let buttonAmbientOcclusion: NSButton = view.viewWithTag(1) as? NSButton
      {
        buttonAmbientOcclusion.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          buttonAmbientOcclusion.isEnabled = enabled
          
          if let renderBondAmbientOcclusion: Bool = self.renderBondAmbientOcclusion
          {
            buttonAmbientOcclusion.allowsMixedState = false
            buttonAmbientOcclusion.state = renderBondAmbientOcclusion ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            buttonAmbientOcclusion.allowsMixedState = true
            buttonAmbientOcclusion.state = NSControl.StateValue.mixed
          }
        }
        
        buttonAmbientOcclusion.isEnabled = false
      }
      
      // Atom ambient light
      if let ambientLightIntensitity: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        ambientLightIntensitity.isEditable = false
        ambientLightIntensitity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          ambientLightIntensitity.isEditable = enabled
          if let renderBondAmbientIntensity: Double = self.renderBondAmbientIntensity
          {
            ambientLightIntensitity.doubleValue = renderBondAmbientIntensity
          }
        }
      }
      if let sliderAmbientLightIntensitity: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderAmbientLightIntensitity.isEnabled = false
        sliderAmbientLightIntensitity.minValue = 0.0
        sliderAmbientLightIntensitity.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          sliderAmbientLightIntensitity.isEnabled = enabled
          if let renderBondAmbientIntensity: Double = self.renderBondAmbientIntensity
          {
            sliderAmbientLightIntensitity.doubleValue = renderBondAmbientIntensity
          }
        }
      }
      if let ambientColor: NSColorWell = view.viewWithTag(4) as? NSColorWell
      {
        ambientColor.isEnabled = false
        ambientColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          ambientColor.isEnabled = enabled
          if let renderBondAmbientColor: NSColor = self.renderBondAmbientColor
          {
            ambientColor.color = renderBondAmbientColor
          }
        }
      }
      
      // Bond diffuse light
      if let diffuseLightIntensitity: NSTextField = view.viewWithTag(5) as? NSTextField
      {
        diffuseLightIntensitity.isEditable = false
        diffuseLightIntensitity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          diffuseLightIntensitity.isEditable = enabled
          if let renderBondDiffuseIntensity: Double = self.renderBondDiffuseIntensity
          {
            diffuseLightIntensitity.doubleValue = renderBondDiffuseIntensity
          }
        }
      }
      if let sliderDiffuseLightIntensitity: NSSlider = view.viewWithTag(6) as? NSSlider
      {
        sliderDiffuseLightIntensitity.isEnabled = false
        sliderDiffuseLightIntensitity.minValue = 0.0
        sliderDiffuseLightIntensitity.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          sliderDiffuseLightIntensitity.isEnabled = enabled
          if let renderBondDiffuseIntensity: Double = self.renderBondDiffuseIntensity
          {
            sliderDiffuseLightIntensitity.doubleValue = renderBondDiffuseIntensity
          }
        }
      }
      if let diffuseColor: NSColorWell = view.viewWithTag(7) as? NSColorWell
      {
        diffuseColor.isEnabled = false
        diffuseColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          diffuseColor.isEnabled = enabled
          if let renderBondDiffuseColor: NSColor = self.renderBondDiffuseColor
          {
            diffuseColor.color = renderBondDiffuseColor
          }
        }
      }
      
      // Atom specular light
      if let specularLightIntensitity: NSTextField = view.viewWithTag(8) as? NSTextField
      {
        specularLightIntensitity.isEditable = false
        specularLightIntensitity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          specularLightIntensitity.isEditable = enabled
          if let renderBondSpecularIntensity: Double = self.renderBondSpecularIntensity
          {
            specularLightIntensitity.doubleValue = renderBondSpecularIntensity
          }
        }
      }
      if let sliderSpecularLightIntensitity: NSSlider = view.viewWithTag(9) as? NSSlider
      {
        sliderSpecularLightIntensitity.isEnabled = false
        sliderSpecularLightIntensitity.minValue = 0.0
        sliderSpecularLightIntensitity.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          sliderSpecularLightIntensitity.isEnabled = enabled
          if let renderBondSpecularIntensity: Double = self.renderBondSpecularIntensity
          {
            sliderSpecularLightIntensitity.doubleValue = renderBondSpecularIntensity
          }
        }
      }
      if let specularColor: NSColorWell = view.viewWithTag(10) as? NSColorWell
      {
        specularColor.isEnabled = false
        specularColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          specularColor.isEnabled = enabled
          if let renderBondSpecularColor: NSColor = self.renderBondSpecularColor
          {
            specularColor.color = renderBondSpecularColor
          }
        }
      }
      
      // Bond specular shininess
      if let shininess: NSTextField = view.viewWithTag(11) as? NSTextField
      {
        shininess.isEditable = false
        shininess.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          shininess.isEditable = enabled
          if let renderBondShininess: Double = self.renderBondShininess
          {
            shininess.doubleValue = renderBondShininess
          }
        }
      }
      if let sliderShininess: NSSlider = view.viewWithTag(12) as? NSSlider
      {
        sliderShininess.isEnabled = false
        sliderShininess.minValue = 0.1
        sliderShininess.maxValue = 128.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is BondStructureEditor}).isEmpty
        {
          sliderShininess.isEnabled = enabled
          if let renderBondShininess: Double = self.renderBondShininess
          {
            sliderShininess.doubleValue = renderBondShininess
          }
        }
      }
    default:
      break
    }
  }
  
  func setPropertiesUnitCellTableCells(on view: NSTableCellView, identifier: String, enabled: Bool)
  {
    switch(identifier)
    {
    case "UnitCellScalingCell":
      if let checkDrawUnitCellButton: NSButton = view.viewWithTag(1) as? NSButton
      {
        checkDrawUnitCellButton.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.unitCellViewer != nil}).isEmpty
        {
          checkDrawUnitCellButton.isEnabled = enabled
          
          if let renderDrawUnitCell: Bool = self.renderDrawUnitCell
          {
            checkDrawUnitCellButton.allowsMixedState = false
            checkDrawUnitCellButton.state = renderDrawUnitCell ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            checkDrawUnitCellButton.allowsMixedState = true
            checkDrawUnitCellButton.state = NSControl.StateValue.mixed
          }
        }
      }
      
      if let unitCellScaling: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        unitCellScaling.isEditable = false
        unitCellScaling.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.unitCellEditor != nil}).isEmpty
        {
          unitCellScaling.isEditable = enabled
          if let renderUnitCellScaleFactor: Double = self.renderUnitCellScaleFactor
          {
            unitCellScaling.doubleValue = renderUnitCellScaleFactor
          }
        }
      }
      
      if let sliderUnitCellScaling: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderUnitCellScaling.isEnabled = false
        sliderUnitCellScaling.minValue = 0.0
        sliderUnitCellScaling.maxValue = 2.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.unitCellEditor != nil}).isEmpty
        {
          sliderUnitCellScaling.isEnabled = enabled
          if let renderUnitCellScaleFactor: Double = self.renderUnitCellScaleFactor
          {
            sliderUnitCellScaling.doubleValue = renderUnitCellScaleFactor
          }
        }
      }
      
      if let unitCellLightIntensitity: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        unitCellLightIntensitity.isEditable = false
        unitCellLightIntensitity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.unitCellEditor != nil}).isEmpty
        {
          unitCellLightIntensitity.isEditable = enabled
          if let renderUnitCellDiffuseIntensity: Double = self.renderUnitCellDiffuseIntensity
          {
            unitCellLightIntensitity.doubleValue = renderUnitCellDiffuseIntensity
          }
        }
      }
      
      if let sliderUnitCellLightIntensitity: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderUnitCellLightIntensitity.isEnabled = false
        sliderUnitCellLightIntensitity.minValue = 0.0
        sliderUnitCellLightIntensitity.maxValue = 1.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.unitCellEditor != nil}).isEmpty
        {
          sliderUnitCellLightIntensitity.isEnabled = enabled
          if let renderUnitCellDiffuseIntensity: Double = self.renderUnitCellDiffuseIntensity
          {
            sliderUnitCellLightIntensitity.doubleValue = renderUnitCellDiffuseIntensity
          }
        }
      }
      
      if let unitCellColor: NSColorWell = view.viewWithTag(6) as? NSColorWell
      {
        unitCellColor.isEnabled = false
        unitCellColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.unitCellEditor != nil}).isEmpty
        {
          unitCellColor.isEnabled = enabled
          if let renderUnitCellDiffuseColor: NSColor = self.renderUnitCellDiffuseColor
          {
            unitCellColor.color = renderUnitCellDiffuseColor
          }
        }
      }
    default:
      break
    }
  }
  
  
  func setPropertiesLocalAxesTableCells(on view: NSTableCellView, identifier: String, enabled: Bool)
  {
    switch(identifier)
    {
    case "LocalAxesCell":
      if let popUpbuttonPosition: iRASPAPopUpButton = view.viewWithTag(1) as? iRASPAPopUpButton
      {
        popUpbuttonPosition.isEditable = false
        if proxyProject != nil
        {
          popUpbuttonPosition.isEditable = enabled
          
          if let rawValue = self.renderLocalAxesPosition?.rawValue
          {
            popUpbuttonPosition.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonPosition.selectItem(at: rawValue)
          }
          else
          {
            popUpbuttonPosition.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      if let popUpbuttonStyle: iRASPAPopUpButton = view.viewWithTag(2) as? iRASPAPopUpButton
      {
        popUpbuttonStyle.isEditable = false
        if proxyProject != nil
        {
          popUpbuttonStyle.isEditable = enabled
          
          if let rawValue = self.renderLocalAxesStyle?.rawValue
          {
            popUpbuttonStyle.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonStyle.selectItem(at: rawValue)
          }
          else
          {
            popUpbuttonStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      if let popUpbuttonScalingType: iRASPAPopUpButton = view.viewWithTag(3) as? iRASPAPopUpButton
      {
        popUpbuttonScalingType.isEditable = false
        if proxyProject != nil
        {
          popUpbuttonScalingType.isEditable = enabled
          
          if let rawValue = self.renderLocalAxesScalingType?.rawValue
          {
            popUpbuttonScalingType.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonScalingType.selectItem(at: rawValue)
          }
          else
          {
            popUpbuttonScalingType.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      if let textFieldLength: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldLength.isEditable = false
        textFieldLength.stringValue = ""
        if proxyProject != nil
        {
          textFieldLength.isEditable = enabled
          if let value = self.renderLocalAxesLength
          {
            textFieldLength.doubleValue = value
          }
          else
          {
            textFieldLength.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      if let sliderLength: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderLength.isEnabled = false
        sliderLength.minValue = 0.0
        sliderLength.maxValue = 10.0
        if proxyProject != nil
        {
          sliderLength.isEnabled = enabled
          if let renderLengthFactor: Double = self.renderLocalAxesLength
          {
            sliderLength.doubleValue = renderLengthFactor
          }
        }
      }
      if let textFieldWidth: NSTextField = view.viewWithTag(6) as? NSTextField
      {
        textFieldWidth.isEditable = false
        textFieldWidth.stringValue = ""
        if proxyProject != nil
        {
          textFieldWidth.isEditable = enabled
          if let value = self.renderLocalAxesWidth
          {
            textFieldWidth.doubleValue = value
          }
          else
          {
            textFieldWidth.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      if let sliderWidth: NSSlider = view.viewWithTag(7) as? NSSlider
      {
        sliderWidth.isEnabled = false
        sliderWidth.minValue = 0.0
        sliderWidth.maxValue = 2.0
        if proxyProject != nil
        {
          sliderWidth.isEnabled = enabled
          if let renderWidthFactor: Double = self.renderLocalAxesWidth
          {
            sliderWidth.doubleValue = renderWidthFactor
          }
        }
      }
      if let textFieldOffsetX: NSTextField = view.viewWithTag(8) as? NSTextField
      {
        textFieldOffsetX.isEditable = false
        textFieldOffsetX.stringValue = ""
        if proxyProject != nil
        {
          textFieldOffsetX.isEditable = enabled
          if let value = self.renderLocalAxesOffsetX
          {
            textFieldOffsetX.doubleValue = value
          }
          else
          {
            textFieldOffsetX.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      if let textFieldOffsetY: NSTextField = view.viewWithTag(9) as? NSTextField
      {
        textFieldOffsetY.isEditable = false
        textFieldOffsetY.stringValue = ""
        if proxyProject != nil
        {
          textFieldOffsetY.isEditable = enabled
          if let value = self.renderLocalAxesOffsetY
          {
            textFieldOffsetY.doubleValue = value
          }
          else
          {
            textFieldOffsetY.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      if let textFieldOffsetZ: NSTextField = view.viewWithTag(10) as? NSTextField
      {
        textFieldOffsetZ.isEditable = false
        textFieldOffsetZ.stringValue = ""
        if proxyProject != nil
        {
          textFieldOffsetZ.isEditable = enabled
          if let value = self.renderLocalAxesOffsetZ
          {
            textFieldOffsetZ.doubleValue = value
          }
          else
          {
            textFieldOffsetZ.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
    default:
      break
    }
  }
  
  func setPropertiesAdsorptionTableCells(on view: NSTableCellView, identifier: String, enabled: Bool)
  {
    var adsorptionSurfaceOn: Bool = false
    if proxyProject != nil,
       !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
    {
      adsorptionSurfaceOn = self.renderAdsorptionSurfaceOn ?? false
    }
    
    switch(identifier)
    {
    case "AdsorptionPropertiesCell":
      // Use unit cell yes/no
      if let checkDrawAdsorptionSurfacebutton: NSButton = view.viewWithTag(1) as? NSButton
      {
        checkDrawAdsorptionSurfacebutton.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          checkDrawAdsorptionSurfacebutton.isEnabled = enabled
          
          if let renderDrawAdsorptionSurface: Bool = self.renderAdsorptionSurfaceOn
          {
            checkDrawAdsorptionSurfacebutton.allowsMixedState = false
            checkDrawAdsorptionSurfacebutton.state = renderDrawAdsorptionSurface ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            checkDrawAdsorptionSurfacebutton.allowsMixedState = true
            checkDrawAdsorptionSurfacebutton.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Rendering Method
      if let popUpbuttonRenderingType: iRASPAPopUpButton = view.viewWithTag(52) as? iRASPAPopUpButton
      {
        popUpbuttonRenderingType.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          popUpbuttonRenderingType.isEditable = enabled && adsorptionSurfaceOn
          if let rawValue: Int = self.renderAdsorptionRenderingMethod?.rawValue
          {
            popUpbuttonRenderingType.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            
            popUpbuttonRenderingType.selectItem(at: rawValue)
          }
          else
          {
            popUpbuttonRenderingType.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      
      // Steplength
      if let textFieldStepLength: NSTextField = view.viewWithTag(53) as? NSTextField
      {
        textFieldStepLength.isEditable = false
        textFieldStepLength.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldStepLength.isEditable = enabled && adsorptionSurfaceOn
          if let stepLength = self.renderAdsorptionVolumeStepLength
          {
            textFieldStepLength.doubleValue = stepLength
          }
          else
          {
            textFieldStepLength.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      
      // Transfer Function
      if let popUpbuttonTransferFunction: iRASPAPopUpButton = view.viewWithTag(54) as? iRASPAPopUpButton
      {
        popUpbuttonTransferFunction.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          popUpbuttonTransferFunction.isEditable = enabled && adsorptionSurfaceOn
          if let rawValue: Int = self.renderAdsorptionVolumeTransferFunction?.rawValue
          {
            popUpbuttonTransferFunction.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            
            popUpbuttonTransferFunction.selectItem(at: rawValue)
          }
          else
          {
            popUpbuttonTransferFunction.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      
      // Probe molecule
      if let popUpbuttonProbeParticle: iRASPAPopUpButton = view.viewWithTag(2) as? iRASPAPopUpButton
      {
        popUpbuttonProbeParticle.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          popUpbuttonProbeParticle.isEditable = enabled && adsorptionSurfaceOn
          if let probeMolecule = self.renderAdsorptionSurfaceProbeMolecule,
             let index = Structure.ProbeMolecule.selectableCases.firstIndex(of: probeMolecule)
          {
            popUpbuttonProbeParticle.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            
            popUpbuttonProbeParticle.selectItem(at: index)
          }
          else
          {
            popUpbuttonProbeParticle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      
      if let epsilonLabel: NSTextField = view.viewWithTag(120) as? NSTextField
      {
        epsilonLabel.setEpsilonOverKBTitle()
      }
      
      if let textFieldAdsorptionSurfaceProbeEpsilon: NSTextField = view.viewWithTag(20) as? NSTextField
      {
        textFieldAdsorptionSurfaceProbeEpsilon.isEditable = false
        textFieldAdsorptionSurfaceProbeEpsilon.stringValue = ""
        textFieldAdsorptionSurfaceProbeEpsilon.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldAdsorptionSurfaceProbeEpsilon.isEnabled = enabled && adsorptionSurfaceOn
          textFieldAdsorptionSurfaceProbeEpsilon.isEditable = enabled && adsorptionSurfaceOn
          if let adsorptionSurfaceProbeEpsilon: Double = self.renderAdsorptionSurfaceProbeEpsilon
          {
            textFieldAdsorptionSurfaceProbeEpsilon.doubleValue = adsorptionSurfaceProbeEpsilon
          }
          else
          {
            textFieldAdsorptionSurfaceProbeEpsilon.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      if let textFieldAdsorptionSurfaceProbeSigma: NSTextField = view.viewWithTag(21) as? NSTextField
      {
        textFieldAdsorptionSurfaceProbeSigma.isEditable = false
        textFieldAdsorptionSurfaceProbeSigma.stringValue = ""
        textFieldAdsorptionSurfaceProbeSigma.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldAdsorptionSurfaceProbeSigma.isEnabled = enabled && adsorptionSurfaceOn
          textFieldAdsorptionSurfaceProbeSigma.isEditable = enabled && adsorptionSurfaceOn
          if let adsorptionSurfaceProbeSigma: Double = self.renderAdsorptionSurfaceProbeSigma
          {
            textFieldAdsorptionSurfaceProbeSigma.doubleValue = adsorptionSurfaceProbeSigma
          }
          else
          {
            textFieldAdsorptionSurfaceProbeSigma.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      
      // Apply blocking pockets yes/no
      if let checkApplyBlockingPocketsButton: NSButton = view.viewWithTag(111) as? NSButton
      {
        checkApplyBlockingPocketsButton.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure && $0.object.volumetricDataViewer != nil}).isEmpty
        {
          checkApplyBlockingPocketsButton.isEnabled = enabled && adsorptionSurfaceOn
          
          if let renderApplyBlockingPockets: Bool = self.renderApplyBlockingPockets
          {
            checkApplyBlockingPocketsButton.allowsMixedState = false
            checkApplyBlockingPocketsButton.state = renderApplyBlockingPockets ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            checkApplyBlockingPocketsButton.allowsMixedState = true
            checkApplyBlockingPocketsButton.state = NSControl.StateValue.mixed
          }
        }
      }
      
      if let textFieldIsovalue: NSTextField = view.viewWithTag(3) as? NSTextField
      {
        textFieldIsovalue.isEditable = false
        textFieldIsovalue.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldIsovalue.isEditable = enabled && adsorptionSurfaceOn
          if let isovalue = self.renderAdsorptionSurfaceIsovalue
          {
            textFieldIsovalue.doubleValue = isovalue
          }
          else
          {
            textFieldIsovalue.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      if let sliderIsovalue: NSSlider = view.viewWithTag(4) as? NSSlider
      {
        sliderIsovalue.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderIsovalue.isEnabled = enabled && adsorptionSurfaceOn
          if let isovalue = self.renderAdsorptionSurfaceIsovalue,
             let minimumValue: Double = self.renderAdsorptionSurfaceMinimumValue,
             let maximimValue: Double = self.renderAdsorptionSurfaceMaximumValue
          {
            sliderIsovalue.minValue = minimumValue
            sliderIsovalue.maxValue = maximimValue
            sliderIsovalue.doubleValue = isovalue
          }
        }
      }
      
      
      if let textFieldOpacity: NSTextField = view.viewWithTag(5) as? NSTextField
      {
        textFieldOpacity.isEditable = false
        textFieldOpacity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldOpacity.isEditable = enabled && adsorptionSurfaceOn
          if let opacity = self.renderAdsorptionSurfaceOpacity
          {
            textFieldOpacity.doubleValue = opacity
          }
          else
          {
            textFieldOpacity.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      if let sliderOpacity: NSSlider = view.viewWithTag(6) as? NSSlider
      {
        sliderOpacity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderOpacity.isEnabled = enabled && adsorptionSurfaceOn
          if let opacity = self.renderAdsorptionSurfaceOpacity
          {
            sliderOpacity.minValue = 0.0
            sliderOpacity.maxValue = 1.0
            sliderOpacity.doubleValue = opacity
          }
          else
          {
            sliderOpacity.minValue = 0.0
            sliderOpacity.maxValue = 1.0
            sliderOpacity.doubleValue = 0.5
          }
        }
      }
      
      if let textFieldTransparencyThreshold: NSTextField = view.viewWithTag(105) as? NSTextField
      {
        textFieldTransparencyThreshold.isEditable = false
        textFieldTransparencyThreshold.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldTransparencyThreshold.isEditable = enabled && adsorptionSurfaceOn
          if let opacity = self.renderAdsorptionTransparencyThreshold
          {
            textFieldTransparencyThreshold.doubleValue = opacity
          }
          else
          {
            textFieldTransparencyThreshold.stringValue = NSLocalizedString("Mult. Val.", comment: "")
          }
        }
      }
      if let sliderTransparencyThreshold: NSSlider = view.viewWithTag(106) as? NSSlider
      {
        sliderTransparencyThreshold.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderTransparencyThreshold.isEnabled = enabled && adsorptionSurfaceOn
          if let opacity = self.renderAdsorptionTransparencyThreshold
          {
            sliderTransparencyThreshold.minValue = 0.0
            sliderTransparencyThreshold.maxValue = 1.0
            sliderTransparencyThreshold.doubleValue = opacity
          }
          else
          {
            sliderTransparencyThreshold.minValue = 0.0
            sliderTransparencyThreshold.maxValue = 1.0
            sliderTransparencyThreshold.doubleValue = 0.5
          }
        }
      }
      
      if let popUpbuttonSurfaceSize: iRASPAPopUpButton = view.viewWithTag(7) as? iRASPAPopUpButton,
         let dimensionTextField: NSTextField = view.viewWithTag(8) as? NSTextField
      {
        popUpbuttonSurfaceSize.isEditable = false
        popUpbuttonSurfaceSize.autoenablesItems = false
        
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          popUpbuttonSurfaceSize.isEditable = enabled && adsorptionSurfaceOn
          if let powerOfTwo: Int = self.renderEncompassingPowerOfTwoCubicGridSize,
             let dimensions: SIMD3<Int32> = self.renderGridDimension
          {
            popUpbuttonSurfaceSize.isEnabled = !self.iRASPAObjects.compactMap{$0.object.volumetricDataEditor}.isEmpty
            popUpbuttonSurfaceSize.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonSurfaceSize.selectItem(at: powerOfTwo)
            
            dimensionTextField.stringValue = "(\(dimensions.x)x\(dimensions.y)x\(dimensions.z))"
          }
          else
          {
            popUpbuttonSurfaceSize.setTitle(NSLocalizedString("Multiple Values", comment: ""))
            dimensionTextField.stringValue = ""
          }
        }
      }
      
      
    case "AdsorptionHSVCell":
      // Hue
      if let textFieldHue: NSTextField = view.viewWithTag(1) as? NSTextField
      {
        textFieldHue.isEditable = false
        textFieldHue.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldHue.isEditable = enabled && adsorptionSurfaceOn
          if let renderAdsorptionSurfaceHue: Double = self.renderAdsorptionSurfaceHue
          {
            textFieldHue.doubleValue = renderAdsorptionSurfaceHue
          }
        }
      }
      if let sliderHue: NSSlider = view.viewWithTag(2) as? NSSlider
      {
        sliderHue.isEnabled = false
        sliderHue.minValue = 0.0
        sliderHue.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderHue.isEnabled = enabled && adsorptionSurfaceOn
          if let renderAdsorptionSurfaceHue: Double = self.renderAdsorptionSurfaceHue
          {
            sliderHue.doubleValue = renderAdsorptionSurfaceHue
          }
        }
      }
      
      // Saturation
      if let textFieldSaturation: NSTextField = view.viewWithTag(3) as? NSTextField
      {
        textFieldSaturation.isEditable = false
        textFieldSaturation.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldSaturation.isEditable = enabled && adsorptionSurfaceOn
          if let renderAdsorptionSurfaceSaturation: Double = self.renderAdsorptionSurfaceSaturation
          {
            textFieldSaturation.doubleValue = renderAdsorptionSurfaceSaturation
          }
        }
      }
      if let sliderSaturation: NSSlider = view.viewWithTag(4) as? NSSlider
      {
        sliderSaturation.isEnabled = false
        sliderSaturation.minValue = 0.0
        sliderSaturation.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderSaturation.isEnabled = enabled && adsorptionSurfaceOn
          if let renderAdsorptionSurfaceSaturation: Double = self.renderAdsorptionSurfaceSaturation
          {
            sliderSaturation.doubleValue = renderAdsorptionSurfaceSaturation
          }
        }
      }
      
      // Value
      if let textFieldValue: NSTextField = view.viewWithTag(5) as? NSTextField
      {
        textFieldValue.isEditable = false
        textFieldValue.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldValue.isEditable = enabled && adsorptionSurfaceOn
          if let renderAdsorptionSurfaceValue: Double = self.renderAdsorptionSurfaceValue
          {
            textFieldValue.doubleValue = renderAdsorptionSurfaceValue
          }
        }
      }
      if let sliderValue: NSSlider = view.viewWithTag(6) as? NSSlider
      {
        sliderValue.isEnabled = false
        sliderValue.minValue = 0.0
        sliderValue.maxValue = 1.5
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderValue.isEnabled = enabled && adsorptionSurfaceOn
          if let renderAdsorptionSurfaceValue: Double = self.renderAdsorptionSurfaceValue
          {
            sliderValue.doubleValue = renderAdsorptionSurfaceValue
          }
        }
      }
      
    case "AdsorptionFrontSurfaceCell":
      // High dynamic range
      if let button: NSButton = view.viewWithTag(1) as? NSButton
      {
        button.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          button.isEnabled = enabled && adsorptionSurfaceOn
          
          if let renderAdsorptionSurfaceHDR: Bool = self.renderAdsorptionSurfaceFrontSideHDR
          {
            button.allowsMixedState = false
            button.state = renderAdsorptionSurfaceHDR ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            button.allowsMixedState = true
            button.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Exposure
      if let textFieldExposure: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldExposure.isEditable = false
        textFieldExposure.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldExposure.isEditable = enabled && adsorptionSurfaceOn
          if let renderAdsorptionSurfaceFrontSideHDRExposure: Double = self.renderAdsorptionSurfaceFrontSideHDRExposure
          {
            textFieldExposure.doubleValue = renderAdsorptionSurfaceFrontSideHDRExposure
          }
          else
          {
            textFieldExposure.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderExposure: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderExposure.isEnabled = false
        sliderExposure.minValue = 0.0
        sliderExposure.maxValue = 3.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderExposure.isEnabled = enabled && adsorptionSurfaceOn
          if let renderAdsorptionSurfaceFrontSideHDRExposure: Double = self.renderAdsorptionSurfaceFrontSideHDRExposure
          {
            sliderExposure.doubleValue = renderAdsorptionSurfaceFrontSideHDRExposure
          }
        }
      }
      
      
      // ambient intensity and color
      if let textFieldFrontAmbientIntensity: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldFrontAmbientIntensity.isEditable = false
        textFieldFrontAmbientIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldFrontAmbientIntensity.isEditable = enabled && adsorptionSurfaceOn
          if let ambientIntensity = self.renderAdsorptionSurfaceFrontSideAmbientIntensity
          {
            textFieldFrontAmbientIntensity.doubleValue = ambientIntensity
          }
          else
          {
            textFieldFrontAmbientIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderFrontAmbientIntensity: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderFrontAmbientIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderFrontAmbientIntensity.isEnabled = enabled && adsorptionSurfaceOn
          if let ambientIntensity = self.renderAdsorptionSurfaceFrontSideAmbientIntensity
          {
            sliderFrontAmbientIntensity.minValue = 0.0
            sliderFrontAmbientIntensity.maxValue = 1.0
            sliderFrontAmbientIntensity.doubleValue = ambientIntensity
          }
        }
      }
      if let ambientFrontSideColor: NSColorWell = view.viewWithTag(6) as? NSColorWell
      {
        ambientFrontSideColor.isEnabled = false
        ambientFrontSideColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          ambientFrontSideColor.isEnabled = enabled && adsorptionSurfaceOn
          if let color = self.renderAdsorptionSurfaceFrontSideAmbientColor
          {
            ambientFrontSideColor.color = color
          }
        }
      }
      
      // diffuse intensity and color
      if let textFieldFrontDiffuseIntensity: NSTextField = view.viewWithTag(7) as? NSTextField
      {
        textFieldFrontDiffuseIntensity.isEditable = false
        textFieldFrontDiffuseIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldFrontDiffuseIntensity.isEditable = enabled && adsorptionSurfaceOn
          if let diffuseIntensity = self.renderAdsorptionSurfaceFrontSideDiffuseIntensity
          {
            textFieldFrontDiffuseIntensity.doubleValue = diffuseIntensity
          }
          else
          {
            textFieldFrontDiffuseIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderFrontDiffuseIntensity: NSSlider = view.viewWithTag(8) as? NSSlider
      {
        sliderFrontDiffuseIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderFrontDiffuseIntensity.isEnabled = enabled && adsorptionSurfaceOn
          if let diffuseIntensity = self.renderAdsorptionSurfaceFrontSideDiffuseIntensity
          {
            sliderFrontDiffuseIntensity.minValue = 0.0
            sliderFrontDiffuseIntensity.maxValue = 1.0
            sliderFrontDiffuseIntensity.doubleValue = diffuseIntensity
          }
        }
      }
      if let diffuseFrontSideColor: NSColorWell = view.viewWithTag(9) as? NSColorWell
      {
        diffuseFrontSideColor.isEnabled = false
        diffuseFrontSideColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          diffuseFrontSideColor.isEnabled = enabled && adsorptionSurfaceOn
          if let color = self.renderAdsorptionSurfaceFrontSideDiffuseColor
          {
            diffuseFrontSideColor.color = color
          }
        }
      }
      
      // specular intensity and color
      if let textFieldFrontSpecularIntensity: NSTextField = view.viewWithTag(10) as? NSTextField
      {
        textFieldFrontSpecularIntensity.isEditable = false
        textFieldFrontSpecularIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldFrontSpecularIntensity.isEditable = enabled && adsorptionSurfaceOn
          if let specularIntensity = self.renderAdsorptionSurfaceFrontSideSpecularIntensity
          {
            textFieldFrontSpecularIntensity.doubleValue = specularIntensity
          }
          else
          {
            textFieldFrontSpecularIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderFrontSpecularIntensity: NSSlider = view.viewWithTag(11) as? NSSlider
      {
        sliderFrontSpecularIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderFrontSpecularIntensity.isEnabled = enabled && adsorptionSurfaceOn
          if let specularIntensity = self.renderAdsorptionSurfaceFrontSideSpecularIntensity
          {
            sliderFrontSpecularIntensity.minValue = 0.0
            sliderFrontSpecularIntensity.maxValue = 1.0
            sliderFrontSpecularIntensity.doubleValue = specularIntensity
          }
        }
      }
      if let specularFrontSideColor: NSColorWell = view.viewWithTag(12) as? NSColorWell
      {
        specularFrontSideColor.isEnabled = false
        specularFrontSideColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          specularFrontSideColor.isEnabled = enabled && adsorptionSurfaceOn
          if let color = self.renderAdsorptionSurfaceFrontSideSpecularColor
          {
            specularFrontSideColor.color = color
          }
        }
      }
      
      
      
      if let textFieldFrontShininess: NSTextField = view.viewWithTag(13) as? NSTextField
      {
        textFieldFrontShininess.isEditable = false
        textFieldFrontShininess.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldFrontShininess.isEditable = enabled && adsorptionSurfaceOn
          if let shininess = self.renderAdsorptionSurfaceFrontSideShininess
          {
            textFieldFrontShininess.doubleValue = shininess
          }
          else
          {
            textFieldFrontShininess.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderFrontShininess: NSSlider = view.viewWithTag(14) as? NSSlider
      {
        sliderFrontShininess.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderFrontShininess.isEnabled = enabled && adsorptionSurfaceOn
          if let shininess = self.renderAdsorptionSurfaceFrontSideShininess
          {
            sliderFrontShininess.minValue = 0.0
            sliderFrontShininess.maxValue = 256.0
            sliderFrontShininess.doubleValue = shininess
          }
        }
      }
      
    case "AdsorptionBackSurfaceCell":
      
      // High dynamic range
      if let button: NSButton = view.viewWithTag(1) as? NSButton
      {
        button.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          button.isEnabled = enabled && adsorptionSurfaceOn
          if let renderAdsorptionSurfaceHDR: Bool = self.renderAdsorptionSurfaceBackSideHDR
          {
            button.allowsMixedState = false
            button.state = renderAdsorptionSurfaceHDR ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            button.allowsMixedState = true
            button.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Exposure
      if let textFieldExposure: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldExposure.isEditable = false
        textFieldExposure.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldExposure.isEditable = enabled && adsorptionSurfaceOn
          if let renderAdsorptionSurfaceBackSideHDRExposure: Double = self.renderAdsorptionSurfaceBackSideHDRExposure
          {
            textFieldExposure.doubleValue = renderAdsorptionSurfaceBackSideHDRExposure
          }
          else
          {
            textFieldExposure.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderExposure: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderExposure.isEnabled = false
        sliderExposure.minValue = 0.0
        sliderExposure.maxValue = 3.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderExposure.isEnabled = enabled && adsorptionSurfaceOn
          if let renderAdsorptionSurfaceBackSideHDRExposure: Double = self.renderAdsorptionSurfaceBackSideHDRExposure
          {
            sliderExposure.doubleValue = renderAdsorptionSurfaceBackSideHDRExposure
          }
        }
      }
      
      
      if let textFieldBackAmbientIntensity: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldBackAmbientIntensity.isEditable = false
        textFieldBackAmbientIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldBackAmbientIntensity.isEditable = enabled && adsorptionSurfaceOn
          if let ambientIntensity = self.renderAdsorptionSurfaceBackSideAmbientIntensity
          {
            textFieldBackAmbientIntensity.doubleValue = ambientIntensity
          }
          else
          {
            textFieldBackAmbientIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderBackAmbientIntensity: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderBackAmbientIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderBackAmbientIntensity.isEnabled = enabled && adsorptionSurfaceOn
          if let ambientIntensity = self.renderAdsorptionSurfaceBackSideAmbientIntensity
          {
            sliderBackAmbientIntensity.minValue = 0.0
            sliderBackAmbientIntensity.maxValue = 1.0
            sliderBackAmbientIntensity.doubleValue = ambientIntensity
          }
        }
      }
      if let ambientBackSideColor: NSColorWell = view.viewWithTag(6) as? NSColorWell
      {
        ambientBackSideColor.isEnabled = false
        ambientBackSideColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          ambientBackSideColor.isEnabled = enabled && adsorptionSurfaceOn
          if let color = self.renderAdsorptionSurfaceBackSideAmbientColor
          {
            ambientBackSideColor.color = color
          }
        }
      }
      
      // Diffuse color
      if let textFieldBackDiffuseIntensity: NSTextField = view.viewWithTag(7) as? NSTextField
      {
        textFieldBackDiffuseIntensity.isEditable = false
        textFieldBackDiffuseIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldBackDiffuseIntensity.isEditable = enabled && adsorptionSurfaceOn
          if let diffuseIntensity = self.renderAdsorptionSurfaceBackSideDiffuseIntensity
          {
            textFieldBackDiffuseIntensity.doubleValue = diffuseIntensity
          }
          else
          {
            textFieldBackDiffuseIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderBackDiffuseIntensity: NSSlider = view.viewWithTag(8) as? NSSlider
      {
        sliderBackDiffuseIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderBackDiffuseIntensity.isEnabled = enabled && adsorptionSurfaceOn
          if let diffuseIntensity = self.renderAdsorptionSurfaceBackSideDiffuseIntensity
          {
            sliderBackDiffuseIntensity.minValue = 0.0
            sliderBackDiffuseIntensity.maxValue = 1.0
            sliderBackDiffuseIntensity.doubleValue = diffuseIntensity
          }
        }
      }
      if let diffuseBackSideColor: NSColorWell = view.viewWithTag(9) as? NSColorWell
      {
        diffuseBackSideColor.isEnabled = false
        diffuseBackSideColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          diffuseBackSideColor.isEnabled = enabled && adsorptionSurfaceOn
          if let color = self.renderAdsorptionSurfaceBackSideDiffuseColor
          {
            diffuseBackSideColor.color = color
          }
        }
      }
      
      // Specular color
      if let textFieldBackSpecularIntensity: NSTextField = view.viewWithTag(10) as? NSTextField
      {
        textFieldBackSpecularIntensity.isEditable = false
        textFieldBackSpecularIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldBackSpecularIntensity.isEditable = enabled && adsorptionSurfaceOn
          if let specularIntensity = self.renderAdsorptionSurfaceBackSideSpecularIntensity
          {
            textFieldBackSpecularIntensity.doubleValue = specularIntensity
          }
          else
          {
            textFieldBackSpecularIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderBackSpecularIntensity: NSSlider = view.viewWithTag(11) as? NSSlider
      {
        sliderBackSpecularIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderBackSpecularIntensity.isEnabled = enabled && adsorptionSurfaceOn
          if let specularIntensity = self.renderAdsorptionSurfaceBackSideSpecularIntensity
          {
            sliderBackSpecularIntensity.minValue = 0.0
            sliderBackSpecularIntensity.maxValue = 1.0
            sliderBackSpecularIntensity.doubleValue = specularIntensity
          }
        }
      }
      if let specularBackSideColor: NSColorWell = view.viewWithTag(12) as? NSColorWell
      {
        specularBackSideColor.isEnabled = false
        specularBackSideColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          specularBackSideColor.isEnabled = enabled && adsorptionSurfaceOn
          if let color = self.renderAdsorptionSurfaceBackSideSpecularColor
          {
            specularBackSideColor.color = color
          }
        }
      }
      
      // Shininess
      if let textFieldBackShininess: NSTextField = view.viewWithTag(13) as? NSTextField
      {
        textFieldBackShininess.isEditable = false
        textFieldBackShininess.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          textFieldBackShininess.isEditable = enabled && adsorptionSurfaceOn
          if let shininess = self.renderAdsorptionSurfaceBackSideShininess
          {
            textFieldBackShininess.doubleValue = shininess
          }
          else
          {
            textFieldBackShininess.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderBackShininess: NSSlider = view.viewWithTag(14) as? NSSlider
      {
        sliderBackShininess.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object.volumetricDataViewer != nil}).isEmpty
        {
          sliderBackShininess.isEnabled = enabled && adsorptionSurfaceOn
          if let shininess = self.renderAdsorptionSurfaceBackSideShininess
          {
            sliderBackShininess.minValue = 0.0
            sliderBackShininess.maxValue = 256.0
            sliderBackShininess.doubleValue = shininess
          }
        }
      }
    
    default:
      break
    }
  }
  
  func setPropertiesBlockingPocketsTableCells(on view: NSTableCellView, identifier: String, enabled: Bool)
  {
    // The pockets are read from a file and drawn as geometry of their own, so unlike the iso-surface
    // material the controls do not need the grid; they only need pockets to be shown at all.
    let drawBlockingPockets: Bool = self.renderDrawBlockingPockets ?? false
    
    switch(identifier)
    {
    case "BlockingPocketsPropertiesCell":
      // Show blocking pockets yes/no
      if let button: NSButton = view.viewWithTag(1) as? NSButton
      {
        button.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          button.isEnabled = enabled
          
          if let renderDrawBlockingPockets: Bool = self.renderDrawBlockingPockets
          {
            button.allowsMixedState = false
            button.state = renderDrawBlockingPockets ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            button.allowsMixedState = true
            button.state = NSControl.StateValue.mixed
          }
        }
      }
      
    case "BlockingPocketsFrontSurfaceCell":
      // High dynamic range
      if let button: NSButton = view.viewWithTag(1) as? NSButton
      {
        button.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          button.isEnabled = enabled && drawBlockingPockets
          
          if let hdr: Bool = self.renderBlockingPocketsFrontSideHDR
          {
            button.allowsMixedState = false
            button.state = hdr ? NSControl.StateValue.on : NSControl.StateValue.off
          }
          else
          {
            button.allowsMixedState = true
            button.state = NSControl.StateValue.mixed
          }
        }
      }
      
      // Exposure
      if let textFieldExposure: NSTextField = view.viewWithTag(2) as? NSTextField
      {
        textFieldExposure.isEditable = false
        textFieldExposure.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          textFieldExposure.isEditable = enabled && drawBlockingPockets
          if let exposure: Double = self.renderBlockingPocketsFrontSideHDRExposure
          {
            textFieldExposure.doubleValue = exposure
          }
          else
          {
            textFieldExposure.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderExposure: NSSlider = view.viewWithTag(3) as? NSSlider
      {
        sliderExposure.isEnabled = false
        sliderExposure.minValue = 0.0
        sliderExposure.maxValue = 3.0
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          sliderExposure.isEnabled = enabled && drawBlockingPockets
          if let exposure: Double = self.renderBlockingPocketsFrontSideHDRExposure
          {
            sliderExposure.doubleValue = exposure
          }
        }
      }
      
      // ambient intensity and color
      if let textFieldAmbientIntensity: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        textFieldAmbientIntensity.isEditable = false
        textFieldAmbientIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          textFieldAmbientIntensity.isEditable = enabled && drawBlockingPockets
          if let ambientIntensity = self.renderBlockingPocketsFrontSideAmbientIntensity
          {
            textFieldAmbientIntensity.doubleValue = ambientIntensity
          }
          else
          {
            textFieldAmbientIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderAmbientIntensity: NSSlider = view.viewWithTag(5) as? NSSlider
      {
        sliderAmbientIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          sliderAmbientIntensity.isEnabled = enabled && drawBlockingPockets
          if let ambientIntensity = self.renderBlockingPocketsFrontSideAmbientIntensity
          {
            sliderAmbientIntensity.minValue = 0.0
            sliderAmbientIntensity.maxValue = 1.0
            sliderAmbientIntensity.doubleValue = ambientIntensity
          }
        }
      }
      if let ambientColor: NSColorWell = view.viewWithTag(6) as? NSColorWell
      {
        ambientColor.isEnabled = false
        ambientColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          ambientColor.isEnabled = enabled && drawBlockingPockets
          if let color = self.renderBlockingPocketsFrontSideAmbientColor
          {
            ambientColor.color = color
          }
        }
      }
      
      // diffuse intensity and color
      if let textFieldDiffuseIntensity: NSTextField = view.viewWithTag(7) as? NSTextField
      {
        textFieldDiffuseIntensity.isEditable = false
        textFieldDiffuseIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          textFieldDiffuseIntensity.isEditable = enabled && drawBlockingPockets
          if let diffuseIntensity = self.renderBlockingPocketsFrontSideDiffuseIntensity
          {
            textFieldDiffuseIntensity.doubleValue = diffuseIntensity
          }
          else
          {
            textFieldDiffuseIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderDiffuseIntensity: NSSlider = view.viewWithTag(8) as? NSSlider
      {
        sliderDiffuseIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          sliderDiffuseIntensity.isEnabled = enabled && drawBlockingPockets
          if let diffuseIntensity = self.renderBlockingPocketsFrontSideDiffuseIntensity
          {
            sliderDiffuseIntensity.minValue = 0.0
            sliderDiffuseIntensity.maxValue = 1.0
            sliderDiffuseIntensity.doubleValue = diffuseIntensity
          }
        }
      }
      if let diffuseColor: NSColorWell = view.viewWithTag(9) as? NSColorWell
      {
        diffuseColor.isEnabled = false
        diffuseColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          diffuseColor.isEnabled = enabled && drawBlockingPockets
          if let color = self.renderBlockingPocketsFrontSideDiffuseColor
          {
            diffuseColor.color = color
          }
        }
      }
      
      // specular intensity and color
      if let textFieldSpecularIntensity: NSTextField = view.viewWithTag(10) as? NSTextField
      {
        textFieldSpecularIntensity.isEditable = false
        textFieldSpecularIntensity.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          textFieldSpecularIntensity.isEditable = enabled && drawBlockingPockets
          if let specularIntensity = self.renderBlockingPocketsFrontSideSpecularIntensity
          {
            textFieldSpecularIntensity.doubleValue = specularIntensity
          }
          else
          {
            textFieldSpecularIntensity.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderSpecularIntensity: NSSlider = view.viewWithTag(11) as? NSSlider
      {
        sliderSpecularIntensity.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          sliderSpecularIntensity.isEnabled = enabled && drawBlockingPockets
          if let specularIntensity = self.renderBlockingPocketsFrontSideSpecularIntensity
          {
            sliderSpecularIntensity.minValue = 0.0
            sliderSpecularIntensity.maxValue = 1.0
            sliderSpecularIntensity.doubleValue = specularIntensity
          }
        }
      }
      if let specularColor: NSColorWell = view.viewWithTag(12) as? NSColorWell
      {
        specularColor.isEnabled = false
        specularColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          specularColor.isEnabled = enabled && drawBlockingPockets
          if let color = self.renderBlockingPocketsFrontSideSpecularColor
          {
            specularColor.color = color
          }
        }
      }
      
      // shininess
      if let textFieldShininess: NSTextField = view.viewWithTag(13) as? NSTextField
      {
        textFieldShininess.isEditable = false
        textFieldShininess.stringValue = ""
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          textFieldShininess.isEditable = enabled && drawBlockingPockets
          if let shininess = self.renderBlockingPocketsFrontSideShininess
          {
            textFieldShininess.doubleValue = shininess
          }
          else
          {
            textFieldShininess.stringValue = NSLocalizedString("Multiple Values", comment: "")
          }
        }
      }
      if let sliderShininess: NSSlider = view.viewWithTag(14) as? NSSlider
      {
        sliderShininess.isEnabled = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is Structure}).isEmpty
        {
          sliderShininess.isEnabled = enabled && drawBlockingPockets
          if let shininess = self.renderBlockingPocketsFrontSideShininess
          {
            sliderShininess.minValue = 0.0
            sliderShininess.maxValue = 256.0
            sliderShininess.doubleValue = shininess
          }
        }
      }
      
    default:
      break
    }
  }
  
  func setPropertiesAnnotationTableCells(on view: NSTableCellView, identifier: String, enabled: Bool)
  {
    switch(identifier)
    {
    case "AnnotationVisualAppearanceCell":
      // Annotation type
      if let popUpbuttonAnnotationType: iRASPAPopUpButton = view.viewWithTag(1) as? iRASPAPopUpButton
      {
        popUpbuttonAnnotationType.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AnnotationEditor}).isEmpty
        {
          popUpbuttonAnnotationType.isEditable = enabled
          if let rawValue: Int = self.renderTextType?.rawValue
          {
            popUpbuttonAnnotationType.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
            
            popUpbuttonAnnotationType.selectItem(at: rawValue)
          }
          else
          {
            popUpbuttonAnnotationType.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
      }
      
      if let textColor: NSColorWell = view.viewWithTag(2) as? NSColorWell
      {
        textColor.isEnabled = false
        textColor.color = NSColor.lightGray
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AnnotationEditor}).isEmpty
        {
          textColor.isEnabled = enabled
          if let renderAtomAmbientColor: NSColor = self.renderTextColor
          {
            textColor.color = renderAtomAmbientColor
          }
          else
          {
            textColor.color = NSColor.lightGray
          }
        }
      }
      
      if let popUpbuttonFontFamily: iRASPAPopUpButton = view.viewWithTag(3) as? iRASPAPopUpButton,
        let popUpbuttonFontFamilyMembers: iRASPAPopUpButton = view.viewWithTag(4) as? iRASPAPopUpButton
      {
        popUpbuttonFontFamily.isEditable = false
        popUpbuttonFontFamilyMembers.isEditable = false
        if proxyProject != nil,
           !iRASPAObjects.filter({$0.object is AnnotationEditor}).isEmpty
        {
          popUpbuttonFontFamily.isEditable = enabled
          popUpbuttonFontFamilyMembers.isEditable = enabled
          
          popUpbuttonFontFamily.removeAllItems()
          let fontFamilies = NSFontManager.shared.availableFontFamilies
          popUpbuttonFontFamily.addItems(withTitles: fontFamilies)
          
          popUpbuttonFontFamilyMembers.removeAllItems()
          
          if let fontFamilyName: String = self.renderTextFontFamily
          {
            popUpbuttonFontFamily.selectItem(withTitle: fontFamilyName)
            
            if let availableMembers: [[Any]] = NSFontManager.shared.availableMembers(ofFontFamily: fontFamilyName)
            {
              let members = availableMembers.compactMap{$0[1] as? String}
              popUpbuttonFontFamilyMembers.addItems(withTitles: members)
              
              if let fontName: String = self.renderTextFont,
                 let font: NSFont = NSFont(name: fontName, size: 32),
                 let memberName: String = NSFontManager.shared.memberName(of: font)
              {
                popUpbuttonFontFamilyMembers.selectItem(withTitle: memberName)
              }
              else
              {
                popUpbuttonFontFamilyMembers.setTitle(NSLocalizedString("Multiple Values", comment: ""))
              }
            }
          }
          else
          {
            popUpbuttonFontFamily.setTitle(NSLocalizedString("Multiple Values", comment: ""))
            popUpbuttonFontFamilyMembers.setTitle(NSLocalizedString("Multiple Values", comment: ""))
          }
        }
        
        if let popUpbuttonAnnotationAlignment: iRASPAPopUpButton = view.viewWithTag(5) as? iRASPAPopUpButton
        {
          popUpbuttonAnnotationAlignment.isEditable = false
          if proxyProject != nil,
             !iRASPAObjects.filter({$0.object is AnnotationEditor}).isEmpty
          {
            popUpbuttonAnnotationAlignment.isEditable = enabled
            if let rawValue: Int = self.renderTextAlignment?.rawValue
            {
              popUpbuttonAnnotationAlignment.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
              
              popUpbuttonAnnotationAlignment.selectItem(at: rawValue)
            }
            else
            {
              popUpbuttonAnnotationAlignment.setTitle(NSLocalizedString("Multiple Values", comment: ""))
            }
          }
        }
        
        if let popUpbuttonAnnotationStyle: iRASPAPopUpButton = view.viewWithTag(6) as? iRASPAPopUpButton
        {
          popUpbuttonAnnotationStyle.isEditable = false
          if proxyProject != nil,
             !iRASPAObjects.filter({$0.object is AnnotationEditor}).isEmpty
          {
            popUpbuttonAnnotationStyle.isEditable = enabled
            if let rawValue: Int = self.renderTextStyle?.rawValue
            {
              popUpbuttonAnnotationStyle.removeItem(withTitle: NSLocalizedString("Multiple Values", comment: ""))
              
              popUpbuttonAnnotationStyle.selectItem(at: rawValue)
            }
            else
            {
              popUpbuttonAnnotationStyle.setTitle(NSLocalizedString("Multiple Values", comment: ""))
            }
          }
        }
        
        
        // Scaling
        if let textFieldScaling: NSTextField = view.viewWithTag(7) as? NSTextField
        {
          textFieldScaling.isEditable = false
          textFieldScaling.stringValue = ""
          if proxyProject != nil,
             !iRASPAObjects.filter({$0.object is AnnotationEditor}).isEmpty
          {
            textFieldScaling.isEditable = enabled
            if let renderTextScaling: Double = self.renderTextScaling
            {
              textFieldScaling.doubleValue = renderTextScaling
            }
            else
            {
              textFieldScaling.stringValue = NSLocalizedString("Multiple Values", comment: "")
            }
          }
        }
        if let sliderScaling: NSSlider = view.viewWithTag(8) as? NSSlider
        {
          sliderScaling.isEnabled = false
          sliderScaling.minValue = 0.0
          sliderScaling.maxValue = 3.0
          if proxyProject != nil,
             !iRASPAObjects.filter({$0.object is AnnotationEditor}).isEmpty
          {
            sliderScaling.isEnabled = enabled
            if let renderTextScaling: Double = self.renderTextScaling
            {
              sliderScaling.doubleValue = renderTextScaling
            }
          }
        }
        
        if let textFieldAnnotionTextDisplacementX: NSTextField = view.viewWithTag(10) as? NSTextField
        {
          textFieldAnnotionTextDisplacementX.isEditable = false
          textFieldAnnotionTextDisplacementX.stringValue = ""
          if proxyProject != nil,
             !iRASPAObjects.filter({$0.object is AnnotationEditor}).isEmpty
          {
            textFieldAnnotionTextDisplacementX.isEditable = enabled
            if let renderTextOffsetX: Double = self.renderTextOffsetX
            {
              textFieldAnnotionTextDisplacementX.doubleValue =  renderTextOffsetX
            }
            else
            {
              textFieldAnnotionTextDisplacementX.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            }
          }
        }
        
        if let textFieldAnnotionTextDisplacementY: NSTextField = view.viewWithTag(11) as? NSTextField
        {
          textFieldAnnotionTextDisplacementY.isEditable = false
          textFieldAnnotionTextDisplacementY.stringValue = ""
          if proxyProject != nil,
             !iRASPAObjects.filter({$0.object is AnnotationEditor}).isEmpty
          {
            textFieldAnnotionTextDisplacementY.isEditable = enabled
            if let renderTextOffsetY: Double = self.renderTextOffsetY
            {
              textFieldAnnotionTextDisplacementY.doubleValue =  renderTextOffsetY
            }
            else
            {
              textFieldAnnotionTextDisplacementY.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            }
          }
        }
        
        if let textFieldAnnotionTextDisplacementZ: NSTextField = view.viewWithTag(12) as? NSTextField
        {
          textFieldAnnotionTextDisplacementZ.isEditable = false
          textFieldAnnotionTextDisplacementZ.stringValue = ""
          if proxyProject != nil,
             !iRASPAObjects.filter({$0.object is AnnotationEditor}).isEmpty
          {
            textFieldAnnotionTextDisplacementZ.isEditable = enabled
            if let renderTextOffsetZ: Double = self.renderTextOffsetZ
            {
              textFieldAnnotionTextDisplacementZ.doubleValue =  renderTextOffsetZ
            }
            else
            {
              textFieldAnnotionTextDisplacementZ.stringValue = NSLocalizedString("Mult. Val.", comment: "")
            }
          }
        }
        
      }
    default:
      break
    }
  }
  
 
  
  // MARK: NSOutlineView notifications for expanding/collapsing items
  // =====================================================================
  
  
  func outlineViewItemDidExpand(_ notification:Notification)
  {
    if let title: String = (notification.userInfo?["NSObject"] as? OutlineViewItem)?.title
    {
      self.expandedGroupTitles.insert(title)
    }
  }
  
  
  func outlineViewItemDidCollapse(_ notification:Notification)
  {
    if let title: String = (notification.userInfo?["NSObject"] as? OutlineViewItem)?.title
    {
      self.expandedGroupTitles.remove(title)
    }
  }
  
  // MARK: Update outlineView
  // =====================================================================
  
  func updateOutlineView(identifiers: [OutlineViewItem])
  {
    // Update at the next iteration (reloading could be in progress)
    DispatchQueue.main.async(execute: {[weak self] in
      for identifier in identifiers
      {
        if let row: Int = self?.appearanceOutlineView?.row(forItem: identifier), row >= 0
        {
          self?.appearanceOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
        }
      }
    })
  }
  
  
  // MARK: primitive properties
  // =====================================================================
  
  @IBAction func changedPrimitiveEulerAngleX(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode,
      let renderOrientation: simd_quatd = self.renderPrimitiveOrientation
    {
      var angles: SIMD3<Double> = renderOrientation.EulerAngles
      angles.x = sender.doubleValue * Double.pi/180.0
      self.renderPrimitiveOrientation = simd_quatd(EulerAngles: angles)
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure})
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Changed Primitive Euler Angle X", comment: ""))
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
    }
  }
  
  @IBAction func changedPrimitiveEulerAngleY(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode,
      let renderOrientation: simd_quatd = self.renderPrimitiveOrientation
    {
      var angles: SIMD3<Double> = renderOrientation.EulerAngles
      angles.y = sender.doubleValue * Double.pi/180.0
      self.renderPrimitiveOrientation = simd_quatd(EulerAngles: angles)
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure})
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Changed Primitive Euler Angle Y", comment: ""))
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
    }
  }
  
  @IBAction func changedPrimitiveEulerAngleZ(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode,
      let renderOrientation: simd_quatd = self.renderPrimitiveOrientation
    {
      var angles: SIMD3<Double> = renderOrientation.EulerAngles
      angles.z = sender.doubleValue * Double.pi/180.0
      self.renderPrimitiveOrientation = simd_quatd(EulerAngles: angles)
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure})
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Changed Primitive Euler Angle Z", comment: ""))
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
    }
  }
  
  @IBAction func rotatePrimitiveYawPlus(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode,
      let renderRotationDelta = self.renderPrimitiveRotationDelta,
      let renderOrientation: simd_quatd = self.renderPrimitiveOrientation
    {
      let dq: simd_quatd = simd_quatd(yaw: renderRotationDelta)
      
      self.renderPrimitiveOrientation = renderOrientation * dq
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure})
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Rotate Primitive Yaw Plus", comment: ""))
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
    }
  }
  
  
  @IBAction func rotatePrimitiveYawMinus(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode,
      let renderRotationDelta = self.renderPrimitiveRotationDelta,
      let renderOrientation: simd_quatd = self.renderPrimitiveOrientation
    {
      let dq: simd_quatd = simd_quatd(yaw: -renderRotationDelta)
      
      self.renderPrimitiveOrientation = renderOrientation * dq
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure})
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Rotate Primitive Yaw Minus", comment: ""))
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
    }
    
  }
  
  @IBAction func rotatePrimitivePitchPlus(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode,
      let renderRotationDelta = self.renderPrimitiveRotationDelta,
      let renderOrientation: simd_quatd = self.renderPrimitiveOrientation
    {
      let dq: simd_quatd = simd_quatd(pitch: renderRotationDelta)
      
      self.renderPrimitiveOrientation = renderOrientation * dq
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure})
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Rotate Primitive Pitch Plus", comment: ""))
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
    }
  }
  
  
  @IBAction func rotatePrimitivePitchMinus(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode,
      let renderRotationDelta = self.renderPrimitiveRotationDelta,
      let renderOrientation: simd_quatd = self.renderPrimitiveOrientation
    {
      let dq: simd_quatd = simd_quatd(pitch: -renderRotationDelta)
      
      self.renderPrimitiveOrientation = renderOrientation * dq
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure})
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Rotate Primitive Pitch Minus", comment: ""))
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
    }
  }
  
  @IBAction func rotatePrimitiveRollPlus(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode,
      let renderRotationDelta = self.renderPrimitiveRotationDelta,
      let renderOrientation: simd_quatd = self.renderPrimitiveOrientation
    {
      let dq: simd_quatd = simd_quatd(roll: renderRotationDelta)
      
      self.renderPrimitiveOrientation = renderOrientation * dq
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure})
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Rotate Primitive Roll Plus", comment: ""))
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
    }
  }
  
  
  @IBAction func rotatePrimitiveRollMinus(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode,
      let renderRotationDelta = self.renderPrimitiveRotationDelta,
      let renderOrientation: simd_quatd = self.renderPrimitiveOrientation
    {
      let dq: simd_quatd = simd_quatd(roll: -renderRotationDelta)
      
      self.renderPrimitiveOrientation = renderOrientation * dq
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure})
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Rotate Primitive Roll Minus", comment: ""))
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
    }
  }
  
  @IBAction func changePrimitiveRotationYawSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode,
      let renderOrientation = self.renderPrimitiveOrientation
    {
      var angles: SIMD3<Double> = renderOrientation.EulerAngles
      angles.x = sender.doubleValue * Double.pi/180.0
      self.renderPrimitiveOrientation = simd_quatd(EulerAngles: angles)
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        else if endingDrag
        {
          if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure})
          {
            self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
          }
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
          
          self.windowController?.detailTabViewController?.renderViewController?.reloadData()
        }
        else
        {
          self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Rotation Yaw", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveRotationPitchSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode,
      let renderOrientation = self.renderPrimitiveOrientation
    {
      var angles: SIMD3<Double> = renderOrientation.EulerAngles
      angles.z = sender.doubleValue * Double.pi/180.0
      self.renderPrimitiveOrientation = simd_quatd(EulerAngles: angles)
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        else if endingDrag
        {
          if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure})
          {
            self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
          }
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
          self.windowController?.detailTabViewController?.renderViewController?.reloadData()
        }
        else
        {
          self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Rotation Pitch", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveRotationRollSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode,
      let renderOrientation = self.renderPrimitiveOrientation
    {
      var angles: SIMD3<Double> = renderOrientation.EulerAngles
      angles.y = sender.doubleValue * Double.pi/180.0
      self.renderPrimitiveOrientation = simd_quatd(EulerAngles: angles)
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        else if endingDrag
        {
          if let renderStructures = project.sceneList.selectedScene?.movies.flatMap({$0.selectedFrames}).compactMap({$0.renderStructure})
          {
            self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: renderStructures)
          }
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
          self.windowController?.detailTabViewController?.renderViewController?.reloadData()
        }
        else
        {
          self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Rotation Roll", comment: ""))
    }
  }
  
  @IBAction func changedPrimitiveRotationAngle(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveRotationDelta = sender.doubleValue
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Changed Primitive Rotation Angle", comment: ""))
      
      self.updateOutlineView(identifiers: [self.primitiveOrientationPropertiesCell])
    }
  }
  
  
  @IBAction func changeTransformationAXTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode
    {
      self.renderPrimitiveTransformationMatrixAX = sender.doubleValue
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Transformation AX", comment: ""))
    }
  }
  
  @IBAction func changeTransformationAYTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode
    {
      self.renderPrimitiveTransformationMatrixAY = sender.doubleValue
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Transformation AY", comment: ""))
    }
  }
  
  @IBAction func changeTransformationAZTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode
    {
      self.renderPrimitiveTransformationMatrixAZ = sender.doubleValue
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Transformation AZ", comment: ""))
    }
  }
  
  @IBAction func changeTransformationBXTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode
    {
      self.renderPrimitiveTransformationMatrixBX = sender.doubleValue
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Transformation BX", comment: ""))
    }
  }
  
  @IBAction func changeTransformationBYTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode
    {
      self.renderPrimitiveTransformationMatrixBY = sender.doubleValue
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Transformation BY", comment: ""))
    }
  }
  
  @IBAction func changeTransformationBZTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode
    {
      self.renderPrimitiveTransformationMatrixBZ = sender.doubleValue
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Transformation BZ", comment: ""))
    }
  }
  
  @IBAction func changeTransformationCXTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode
    {
      self.renderPrimitiveTransformationMatrixCX = sender.doubleValue
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Transformation CX", comment: ""))
    }
  }
  
  @IBAction func changeTransformationCYTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode
    {
      self.renderPrimitiveTransformationMatrixCY = sender.doubleValue
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Transformation CY", comment: ""))
    }
  }
  
  @IBAction func changeTransformationCZTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let project: ProjectStructureNode = projectTreeNode.representedObject.loadedProjectStructureNode
    {
      self.renderPrimitiveTransformationMatrixCZ = sender.doubleValue
      project.renderCamera?.boundingBox = project.renderBoundingBox
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Transformation CZ", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveOpaquenessSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveOpacity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveOpacityPropertiesCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Opaqueness", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveOpaquenessTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveOpacity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveOpacityPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Opaqueness", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveNumberOfSidesSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveNumberOfSides = max(2,sender.integerValue)
      
      self.updateOutlineView(identifiers: [self.primitiveOpacityPropertiesCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Number Of Sides", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveNumberOfSidesTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveNumberOfSides = max(2,sender.integerValue)
      
      self.updateOutlineView(identifiers: [self.primitiveOpacityPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Number Of Sides", comment: ""))
    }
  }
  
  @IBAction func togglePrimitiveIsCapped(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderPrimitiveIsCapped = (sender.state == NSControl.StateValue.on)
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Primitive Is Capped", comment: ""))
    }
  }
  
  @IBAction func togglePrimitiveIsFractional(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderPrimitiveIsFractional = (sender.state == NSControl.StateValue.on)
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Primitive Is Fractional", comment: ""))
    }
  }
  
  // High dynamic range
  @IBAction func togglePrimitiveFrontSideHDR(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderPrimitiveFrontSideHDR = (sender.state == NSControl.StateValue.on)
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Primitive Front Side HDR", comment: ""))
    }
  }
  
  // Selection style
  @IBAction func changePrimitiveSelectionStyle(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let selectionStyle = RKSelectionStyle(rawValue: sender.indexOfSelectedItem)
    {
      self.renderPrimitiveSelectionStyle = selectionStyle
      
      self.updateOutlineView(identifiers: [self.primitiveSelectionPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Selection Style", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveSelectionFrequencyTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveSelectionFrequency = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveSelectionPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Selection Frequency", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveSelectionDensityTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveSelectionDensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveSelectionPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Selection Density", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveSelectionIntensityField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveSelectionIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveSelectionPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Selection Intensity", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveSelectionIntensity(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveSelectionIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveSelectionPropertiesCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Selection Intensity", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveSelectionScalingTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveSelectionScaling = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveSelectionPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Selection Scaling", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveSelectionScalingSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveSelectionScaling = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveSelectionPropertiesCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Selection Scaling", comment: ""))
    }
  }
  
  
  // Hue textfield
   @IBAction func changePrimitiveHueTextField(_ sender: NSTextField)
   {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
     if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
     {
       self.renderPrimitiveHue = sender.doubleValue
       
       self.updateOutlineView(identifiers: [self.primitiveHSVPropertiesCell])
       
       self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.redraw()
       
       self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Hue", comment: ""))
     }
   }
   
   // Hue slider
   @IBAction func changePrimitiveHueSlider(_ sender: NSSlider)
   {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
     if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
     {
       self.renderPrimitiveHue = sender.doubleValue
       
       self.updateOutlineView(identifiers: [self.primitiveHSVPropertiesCell])
       
       if let event: NSEvent = NSApplication.shared.currentEvent
       {
         let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
         let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
         
         if startingDrag
         {
           self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
         }
         if endingDrag
         {
           self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
         }
       }
       
       self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.redraw()
       
       self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
       self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Hue", comment: ""))
     }
   }
   
   // Saturation textfield
   @IBAction func changePrimitiveSaturationTextField(_ sender: NSTextField)
   {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
     if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
     {
       self.renderPrimitiveSaturation = sender.doubleValue
       
       self.updateOutlineView(identifiers: [self.primitiveHSVPropertiesCell])
       
       self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.redraw()
       
       self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Saturation", comment: ""))
     }
   }
   
   // Saturation slider
   @IBAction func changePrimitiveSaturationSlider(_ sender: NSSlider)
   {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
     if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
     {
       self.renderPrimitiveSaturation = sender.doubleValue
       
       self.updateOutlineView(identifiers: [self.primitiveHSVPropertiesCell])
       
       if let event: NSEvent = NSApplication.shared.currentEvent
       {
         let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
         let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
         
         if startingDrag
         {
           self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
         }
         if endingDrag
         {
           self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
         }
       }
       
       self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.redraw()
       
       self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
       self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Saturation", comment: ""))
     }
   }
   
   // Value textfield
   @IBAction func changePrimitiveValueTextField(_ sender: NSTextField)
   {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
     if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
     {
       self.renderPrimitiveValue = sender.doubleValue
       
       self.updateOutlineView(identifiers: [self.primitiveHSVPropertiesCell])
       
       self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.redraw()
       
       self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Value", comment: ""))
     }
   }
   
   // Value slider
   @IBAction func changePrimitiveValueSlider(_ sender: NSSlider)
   {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
     if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
     {
       self.renderPrimitiveValue = sender.doubleValue
       
       self.updateOutlineView(identifiers: [self.primitiveHSVPropertiesCell])
       
       if let event: NSEvent = NSApplication.shared.currentEvent
       {
         let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
         let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
         
         if startingDrag
         {
           self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
         }
         if endingDrag
         {
           self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
         }
       }
       
       self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.redraw()
       
       self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
       self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Value", comment: ""))
     }
   }
   
   
   
  
  
  @IBAction func changePrimitiveFrontSideHDRExporeTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideHDRExposure = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveFrontPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side HDR Expore", comment: ""))
    }
  }
  
  // Exposure slider
  @IBAction func changePrimitiveFrontSideExposureSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideHDRExposure = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveFrontPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side Exposure", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveFrontSideAmbientTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideAmbientIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveFrontPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side Ambient", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveFrontSideAmbientIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideAmbientIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveFrontPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side Ambient Intensity", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveFrontSideAmbientColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideAmbientColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side Ambient Color", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveFrontSideDiffuseTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveFrontPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side Diffuse", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveFrontSideDiffuseIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveFrontPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side Diffuse Intensity", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveFrontSideDiffuseColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideDiffuseColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side Diffuse Color", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveFrontSideSpecularTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideSpecularIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveFrontPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side Specular", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveFrontSideSpecularIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideSpecularIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveFrontPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side Specular Intensity", comment: ""))
    }
  }
  
  
  
  @IBAction func changePrimitiveFrontSideSpecularColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideSpecularColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side Specular Color", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveFrontSideShininessTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideShininess = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveFrontPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side Shininess", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveFrontSideShininessSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveFrontSideShininess = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveFrontPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Front Side Shininess", comment: ""))
    }
  }
  
  @IBAction func togglePrimitiveBackSideHDR(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderPrimitiveBackSideHDR = (sender.state == NSControl.StateValue.on)
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Primitive Back Side HDR", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveBackSideHDRExporeTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideHDRExposure = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveBackPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side HDR Expore", comment: ""))
    }
  }
  
  // Exposure slider
  @IBAction func changePrimitiveBackSideExposureSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideHDRExposure = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveBackPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side Exposure", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveBackSideAmbientTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideAmbientIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveBackPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side Ambient", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveBackSideAmbientIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideAmbientIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveBackPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side Ambient Intensity", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveBackSideAmbientColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideAmbientColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side Ambient Color", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveBackSideDiffuseTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveBackPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side Diffuse", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveBackSideDiffuseIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveBackPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side Diffuse Intensity", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveBackSideDiffuseColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideDiffuseColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side Diffuse Color", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveBackSideSpecularTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideSpecularIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveBackPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side Specular", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveBackSideSpecularIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideSpecularIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveBackPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side Specular Intensity", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveBackSideSpecularColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideSpecularColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side Specular Color", comment: ""))
    }
  }
  
  
  @IBAction func changePrimitiveBackSideShininessTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideShininess = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveBackPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side Shininess", comment: ""))
    }
  }
  
  @IBAction func changePrimitiveBackSideShininessSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderPrimitiveBackSideShininess = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.primitiveBackPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Primitive Back Side Shininess", comment: ""))
    }
  }
  
  // MARK: Atom actions
  // =====================================================================
  
  // Representation type
  @IBAction func changeRepresentation(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let representationType = Structure.RepresentationType(rawValue: sender.indexOfSelectedItem)
    {
      self.setRepresentationType(type: representationType)
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell, self.atomsScalingCell, self.bondsScalingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: iRASPAObjects.flatMap{$0.selectedRenderFrames})
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: iRASPAObjects.flatMap{$0.selectedRenderFrames})
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Representation", comment: ""))
    }
  }
  
  // Representation style
  /// The cues are drawn over the finished image from a mask the geometry writes as it draws, so
  /// nothing has to be rebuilt: the uniforms carry the choice and the next frame shows it.
  @IBAction func changeAtomEdgeCueing(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    guard let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
          let cueing: RKEdgeCueing = RKEdgeCueing.presets.first(where: {$0.displayName == sender.titleOfSelectedItem})
    else
    {
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell])
      return
    }

    self.setAtomEdgeCueing(cueing)

    self.recheckRepresentationStyle()
    self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell])

    self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    self.windowController?.detailTabViewController?.renderViewController?.redraw()

    self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
    self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Edge Cueing", comment: ""))
  }

  @IBAction func changeRibbonEdgeCueing(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    guard let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
          let cueing: RKEdgeCueing = RKEdgeCueing.presets.first(where: {$0.displayName == sender.titleOfSelectedItem})
    else
    {
      self.updateOutlineView(identifiers: [self.ribbonsRepresentationStyleCell, self.ribbonsDNACartoonCell])
      return
    }

    self.setRibbonEdgeCueing(cueing)

    self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsDNACartoonCell])

    self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    self.windowController?.detailTabViewController?.renderViewController?.redraw()

    self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
    self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Edge Cueing", comment: ""))
  }

  @IBAction func changeRepresentationStyle(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       sender.indexOfSelectedItem >= 0, sender.indexOfSelectedItem < Structure.RepresentationStyle.selectableCases.count
    {
      let representationStyle: Structure.RepresentationStyle = Structure.RepresentationStyle.selectableCases[sender.indexOfSelectedItem]
      self.setRepresentationStyle(style: representationStyle, colorSets: document.colorSets)
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell, self.atomsSelectionCell, self.atomsScalingCell, self.atomsHDRCell, self.atomsLightingCell, self.bondsScalingCell, self.bondsSelectionCell, self.bondsHDRCell, self.bondsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Representation Style", comment: ""))
    }
  }
  
  // Color scheme
  @IBAction func changeColorScheme(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let selectedTitle: String = sender.titleOfSelectedItem,
       selectedTitle != NSLocalizedString("Multiple Values", comment: "")
    {
      self.setRepresentationColorScheme(scheme: selectedTitle, colorSets: document.colorSets)
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Color Scheme", comment: ""))
    }
  }
  
  @IBAction func changeRibbonSecondaryStructureMethod(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let title: String = sender.titleOfSelectedItem,
       let secondaryStructureMethod: ProteinRibbonSecondaryStructureMethod = ProteinRibbonSecondaryStructureMethod.allCases.first(where: {$0.displayName == title})
    {
      self.renderRibbonSecondaryStructureMethod = secondaryStructureMethod
      for treeNode in self.iRASPAObjects
      {
        if let structure: Structure = treeNode.object as? Structure
        {
          structure.proteinRibbon?.rebuildRibbonSecondaryStructureHierarchy()
        }
      }
      self.updateOutlineView(identifiers: [self.ribbonsRepresentationStyleCell])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Secondary Structure Method", comment: ""))
    }
  }
  
  @IBAction func changeRibbonRepresentationStyle(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let title: String = sender.titleOfSelectedItem,
       let representationStyle: ProteinRibbonRepresentationStyle = ProteinRibbonRepresentationStyle.selectableCases.first(where: {$0.displayName == title})
    {
      self.setRibbonRepresentationStyle(representationStyle)
      self.applyRibbonRepresentationChanges(updateIdentifiers: [self.ribbonsRepresentationStyleCell, self.ribbonsHDRCell, self.ribbonsLightingCell], markDirty: false)
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Representation Style", comment: ""))
    }
  }
  
  @IBAction func changeRibbonColorSet(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let colorSet = ProteinRibbonColorSet(rawValue: sender.titleOfSelectedItem ?? ProteinRibbonColorSet.standardAcademic.rawValue)
    {
      self.setRibbonColorSet(colorSet)
      
      self.updateOutlineView(identifiers: [self.ribbonsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Color Set", comment: ""))
    }
  }
  
  @IBAction func toggleDrawRibbons(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      let drawRibbon: Bool = (sender.state == NSControl.StateValue.on)
      self.renderDrawRibbon = drawRibbon
      
      if drawRibbon
      {
        for treeNode in self.iRASPAObjects
        {
          if let editor: RibbonAppearanceEditor = treeNode.object.ribbonAppearanceEditor
          {
            editor.rebuildBackbone()
            editor.rebuildRibbonMesh()
          }
        }
      }
      
      self.updateOutlineView(identifiers: [self.ribbonsScalingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.reloadVisibility()
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      if drawRibbon
      {
        self.windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
      }
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Draw Ribbons", comment: ""))
    }
  }
  
  @IBAction func changeRibbonScalingSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonScaleFactor = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.ribbonsScalingCell])
      
      let eventType = NSApplication.shared.currentEvent?.type
      let startingDrag: Bool = eventType == NSEvent.EventType.leftMouseDown
      let endingDrag: Bool = eventType == NSEvent.EventType.leftMouseUp || (eventType != NSEvent.EventType.leftMouseDown && eventType != NSEvent.EventType.leftMouseDragged)
      
      if startingDrag
      {
        self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
      }
      if endingDrag
      {
        self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        self.applyRibbonMeshChanges(updateIdentifiers: [self.ribbonsScalingCell], markDirty: false)
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Scaling", comment: ""))
    }
  }
  

  @IBAction func changeRibbonSplineType(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let title: String = sender.titleOfSelectedItem,
       let splineType: ProteinRibbonSplineType = ProteinRibbonSplineType.allCases.first(where: {$0.displayName == title})
    {
      self.renderRibbonSplineType = splineType
      self.applyRibbonMeshChanges(updateIdentifiers: [self.ribbonsRepresentationStyleCell], markDirty: false)
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Spline Type", comment: ""))
    }
  }
  
  @IBAction func changeRibbonScalingTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonScaleFactor = sender.doubleValue
      
      self.applyRibbonMeshChanges(updateIdentifiers: [self.ribbonsScalingCell], markDirty: false)
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Scaling", comment: ""))
    }
  }
  
  @IBAction func changeRibbonSelectionStyle(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let selectionStyle = RKSelectionStyle(rawValue: sender.indexOfSelectedItem)
    {
      self.renderRibbonSelectionStyle = selectionStyle
      
      self.updateOutlineView(identifiers: [self.ribbonsSelectionCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Selection Style", comment: ""))
    }
  }
  
  @IBAction func changeRibbonSelectionFrequencyTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonSelectionFrequency = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.ribbonsSelectionCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Selection Frequency", comment: ""))
    }
  }
  
  @IBAction func changeRibbonSelectionDensityTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonSelectionDensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.ribbonsSelectionCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Selection Density", comment: ""))
    }
  }
  
  @IBAction func changeRibbonSelectionIntensityLevelField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonSelectionIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.ribbonsSelectionCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Selection Intensity Level", comment: ""))
    }
  }
  
  @IBAction func changeRibbonSelectionIntensityLevel(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonSelectionIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.ribbonsSelectionCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Selection Intensity Level", comment: ""))
    }
  }
  
  @IBAction func changeRibbonSelectionScalingTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonSelectionScaling = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.ribbonsSelectionCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Selection Scaling", comment: ""))
    }
  }
  
  @IBAction func changeRibbonSelectionScalingSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonSelectionScaling = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.ribbonsSelectionCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Selection Scaling", comment: ""))
    }
  }
  
  @IBAction func toggleRibbonHDR(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderRibbonHDR = (sender.state == NSControl.StateValue.on)
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsHDRCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Ribbon HDR", comment: ""))
    }
  }

  @IBAction func changeRibbonHDRExposureTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonHDRExposure = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsHDRCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon HDR Exposure", comment: ""))
    }
  }

  @IBAction func changeRibbonExposureSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonHDRExposure = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsHDRCell])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Exposure", comment: ""))
    }
  }

  @IBAction func changeRibbonHueTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonHue = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsHDRCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Hue", comment: ""))
    }
  }

  @IBAction func changeRibbonHueSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonHue = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsHDRCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Hue", comment: ""))
    }
  }

  @IBAction func changeRibbonSaturationTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonSaturation = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsHDRCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Saturation", comment: ""))
    }
  }

  @IBAction func changeRibbonSaturationSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonSaturation = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsHDRCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Saturation", comment: ""))
    }
  }

  @IBAction func changeRibbonValueTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonValue = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsHDRCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Value", comment: ""))
    }
  }

  @IBAction func changeRibbonValueSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonValue = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsHDRCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Value", comment: ""))
    }
  }

  @IBAction func toggleRibbonAmbientOcclusion(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderRibbonAmbientOcclusion = (sender.state == NSControl.StateValue.on)
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Ribbon Ambient Occlusion", comment: ""))
    }
  }

  @IBAction func changeRibbonAmbientTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonAmbientIntensity = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Ambient", comment: ""))
    }
  }

  @IBAction func changeRibbonAmbientIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonAmbientIntensity = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Ambient Intensity", comment: ""))
    }
  }

  @IBAction func changeRibbonAmbientColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonAmbientColor = sender.color
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Ambient Color", comment: ""))
    }
  }

  @IBAction func changeRibbonDiffuseTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonDiffuseIntensity = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Diffuse", comment: ""))
    }
  }

  @IBAction func changeRibbonDiffuseIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonDiffuseIntensity = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Diffuse Intensity", comment: ""))
    }
  }

  @IBAction func changeRibbonDiffuseColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonDiffuseColor = sender.color
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Diffuse Color", comment: ""))
    }
  }

  @IBAction func changeRibbonSpecularTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonSpecularIntensity = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Specular", comment: ""))
    }
  }

  @IBAction func changeRibbonSpecularIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonSpecularIntensity = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Specular Intensity", comment: ""))
    }
  }

  @IBAction func changeRibbonSpecularColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonSpecularColor = sender.color
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Specular Color", comment: ""))
    }
  }

  @IBAction func changeRibbonShininessTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonShininess = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Shininess", comment: ""))
    }
  }

  @IBAction func changeRibbonShininessSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderRibbonShininess = sender.doubleValue
      
      self.ribbonAppearanceDidChange(updateIdentifiers: [self.ribbonsLightingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ribbon Shininess", comment: ""))
    }
  }
  
  // Force field
  @IBAction func changeForceField(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let selectedTitle: String = sender.titleOfSelectedItem,
       selectedTitle != NSLocalizedString("Multiple Values", comment: "")
    {
      self.setRepresentationForceField(forceField: selectedTitle, forceFieldSets: document.forceFieldSets)
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurface(completionHandler: surfaceUpdateBlock)
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadRenderData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()

      for iRASPAObject in self.iRASPAObjects
      {
        NotificationCenter.default.post(name: Notification.Name(NotificationStrings.AtomsShouldReloadNotification), object: iRASPAObject.object)
      }
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Force", comment: ""))
    }
  }
  
  
  // Color order
  @IBAction func changeRepresentationColorOrder(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let representationColorOrder = SKColorSets.ColorOrder(rawValue: sender.indexOfSelectedItem)
    {
      self.setRepresentationColorOrder(order: representationColorOrder, colorSets: document.colorSets)
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Representation Color Order", comment: ""))
    }
  }
  
  // Force field order
  @IBAction func changeRepresentationForceFieldOrder(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let document: iRASPADocument = self.windowController?.currentDocument,
       let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let representationForceFieldOrder = SKForceFieldSets.ForceFieldOrder(rawValue: sender.indexOfSelectedItem)
    {
      self.setRepresentationForceFieldOrder(order:  representationForceFieldOrder, forceFieldSets: document.forceFieldSets)
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Representation Force Order", comment: ""))
    }
  }
  
  // Selection style
  @IBAction func changeAtomSelectionStyle(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let selectionStyle = RKSelectionStyle(rawValue: sender.indexOfSelectedItem)
    {
      self.renderAtomSelectionStyle = selectionStyle
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsSelectionCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Selection Style", comment: ""))
    }
  }
  
  @IBAction func changeAtomSelectionFrequencyTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomSelectionFrequency = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsSelectionCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Selection Frequency", comment: ""))
    }
  }
  
  @IBAction func changeAtomSelectionDensityTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomSelectionDensity = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsSelectionCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Selection Density", comment: ""))
    }
  }
  
  @IBAction func changeAtomSelectionIntensityLevelField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomSelectionIntensity = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsSelectionCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Selection Intensity Level", comment: ""))
    }
  }
  
  @IBAction func changeAtomSelectionIntensityLevel(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomSelectionIntensity = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsSelectionCell, self.atomsRepresentationStyleCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Selection Intensity Level", comment: ""))
    }
  }
  
  
  @IBAction func changeAtomSelectionScalingTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomSelectionScaling = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsSelectionCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Selection Scaling", comment: ""))
    }
  }
  
  @IBAction func changeAtomSelectionScalingSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomSelectionScaling = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsSelectionCell, self.atomsRepresentationStyleCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Selection Scaling", comment: ""))
    }
  }
  
  
  // High dynamic range
  @IBAction func toggleHDR(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderAtomHDR = (sender.state == NSControl.StateValue.on)
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle HDR", comment: ""))
    }
  }
  
  @IBAction func changeAtomHDRExporeTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomHDRExposure = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsHDRCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom HDR Expore", comment: ""))
    }
  }
  
  // Exposure slider
  @IBAction func changeExposureSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomHDRExposure = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsHDRCell, self.atomsRepresentationStyleCell])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Exposure", comment: ""))
    }
  }
  
  // Hue textfield
  @IBAction func changeHueTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomHue = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsHDRCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Hue", comment: ""))
    }
  }
  
  // Hue slider
  @IBAction func changeHueSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomHue = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsHDRCell, self.atomsRepresentationStyleCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Hue", comment: ""))
    }
  }
  
  // Saturation textfield
  @IBAction func changeSaturationTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomSaturation = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsHDRCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Saturation", comment: ""))
    }
  }
  
  // Saturation slider
  @IBAction func changeSaturationSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomSaturation = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsHDRCell, self.atomsRepresentationStyleCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Saturation", comment: ""))
    }
  }
  
  // Value textfield
  @IBAction func changeValueTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomValue = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsHDRCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Value", comment: ""))
    }
  }
  
  // Value slider
  @IBAction func changeValueSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomValue = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsHDRCell, self.atomsRepresentationStyleCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Value", comment: ""))
    }
  }
  
  @IBAction func changeAtomScalingSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomScaleFactor = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsScalingCell, self.atomsRepresentationStyleCell])
      
      let eventType = NSApplication.shared.currentEvent?.type
      let startingDrag: Bool = eventType == NSEvent.EventType.leftMouseDown
      let endingDrag: Bool = eventType == NSEvent.EventType.leftMouseUp || (eventType != NSEvent.EventType.leftMouseDown && eventType != NSEvent.EventType.leftMouseDragged)
      
      if startingDrag
      {
        self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
      }
      if endingDrag
      {
        self.renderAtomScaleFactorCompleted = sender.doubleValue
        self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        
        let anyHasAO: Bool = self.iRASPAObjects.contains { ($0.object as? AtomStructureEditor)?.atomAmbientOcclusion == true }
        if anyHasAO
        {
          self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [])
          self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
          self.windowController?.detailTabViewController?.renderViewController?.reloadData()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Scaling", comment: ""))
    }
  }
  
  @IBAction func changeAtomScalingTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomScaleFactorCompleted = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsScalingCell, self.atomsRepresentationStyleCell])
      
      let anyHasAO: Bool = self.iRASPAObjects.contains { ($0.object as? AtomStructureEditor)?.atomAmbientOcclusion == true }
      if anyHasAO
      {
        self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [])
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
        self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Scaling", comment: ""))
    }
  }
  
 
  @IBAction func toggleAmbientOcclusion(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderAtomAmbientOcclusion = (sender.state == NSControl.StateValue.on)
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: [])
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Ambient Occlusion", comment: ""))
    }
  }
  
  @IBAction func changeAmbientTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomAmbientIntensity = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ambient", comment: ""))
    }
  }
  
  
  @IBAction func changeAmbientIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomAmbientIntensity = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Ambient Intensity", comment: ""))
    }
  }
  
  @IBAction func changeAtomAmbientColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomAmbientColor = sender.color
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Ambient Color", comment: ""))
    }
  }
  
  
  @IBAction func changeDiffuseTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomDiffuseIntensity = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Diffuse", comment: ""))
    }
  }
  
  @IBAction func changeDiffuseIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomDiffuseIntensity = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Diffuse Intensity", comment: ""))
    }
  }
  
  @IBAction func changeAtomDiffuseColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomDiffuseColor = sender.color
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Diffuse Color", comment: ""))
    }
  }
  
  @IBAction func changeSpecularTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomSpecularIntensity = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Specular", comment: ""))
    }
  }
  
  
  @IBAction func changeSpecularIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomSpecularIntensity = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Specular Intensity", comment: ""))
    }
  }
  
  @IBAction func changeAtomSpecularColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomSpecularColor = sender.color
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Specular Color", comment: ""))
    }
  }
  
  @IBAction func changeShininessTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomShininess = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Shininess", comment: ""))
    }
  }
  
  @IBAction func changeShininessSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAtomShininess = sender.doubleValue
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Shininess", comment: ""))
    }
  }
  
  
  
  
  @IBAction func toggleAtomBonds(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderDrawAtoms=(sender.state == NSControl.StateValue.on)
      
      self.recheckRepresentationStyle()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Atom Bonds", comment: ""))
    }
  }
  
  
  
  // MARK: bond actions
  // =====================================================================
  
  @IBAction func toggleDrawBonds(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderDrawBonds = (sender.state == NSControl.StateValue.on)
      
      self.recheckRepresentationStyleBond()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.updateAmbientOcclusion()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Draw Bonds", comment: ""))
    }
  }
  
  
  @IBAction func changeBondColorMode(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let renderBondColorMode = RKBondColorMode(rawValue: sender.indexOfSelectedItem)
    {
      self.renderBondColorMode = renderBondColorMode
      
      self.recheckRepresentationStyleBond()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Color Mode", comment: ""))
    }
  }
  
  @IBAction func changeBondScalingSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondScaleFactor = sender.doubleValue
      
      self.recheckRepresentationStyleBond()
      self.updateOutlineView(identifiers: [self.bondsScalingCell, self.atomsRepresentationStyleCell])
      
      let eventType = NSApplication.shared.currentEvent?.type
      let startingDrag: Bool = eventType == NSEvent.EventType.leftMouseDown
      let endingDrag: Bool = eventType == NSEvent.EventType.leftMouseUp || (eventType != NSEvent.EventType.leftMouseDown && eventType != NSEvent.EventType.leftMouseDragged)
      
      if startingDrag
      {
        self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
      }
      if endingDrag
      {
        self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadRenderData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Scaling", comment: ""))
    }
  }
  
  @IBAction func changeBondScalingTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondScaleFactor = sender.doubleValue
      
      self.recheckRepresentationStyleBond()
      self.updateOutlineView(identifiers: [self.bondsScalingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateCachedAmbientOcclusionTexture(cachedAmbientOcclusionTextures: [])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadRenderData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Scaling", comment: ""))
    }
  }
  
  // Selection style
  @IBAction func changeBondSelectionStyle(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let selectionStyle = RKSelectionStyle(rawValue: sender.indexOfSelectedItem)
    {
      self.renderBondSelectionStyle = selectionStyle
      
      self.recheckRepresentationStyleBond()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell, self.bondsSelectionCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Selection Style", comment: ""))
    }
  }
  
  @IBAction func changeBondSelectionFrequencyTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondSelectionFrequency = sender.doubleValue
      
      self.recheckRepresentationStyleBond()
      self.updateOutlineView(identifiers: [self.bondsSelectionCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Selection Frequency", comment: ""))
    }
  }
  
  @IBAction func changeBondSelectionDensityTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondSelectionDensity = sender.doubleValue
      
      self.recheckRepresentationStyleBond()
      self.updateOutlineView(identifiers: [self.bondsSelectionCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Selection Density", comment: ""))
    }
  }
  
  @IBAction func changeBondSelectionIntensityField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondSelectionIntensity = sender.doubleValue
      
      self.recheckRepresentationStyleBond()
      self.updateOutlineView(identifiers: [self.bondsSelectionCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Selection Intensity", comment: ""))
    }
  }
  
  @IBAction func changeBondSelectionIntensity(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondSelectionIntensity = sender.doubleValue
      
      self.recheckRepresentationStyleBond()
      self.updateOutlineView(identifiers: [self.bondsSelectionCell, self.atomsRepresentationStyleCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Selection Intensity", comment: ""))
    }
  }
  
  
  @IBAction func changeBondSelectionScalingTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondSelectionScaling = sender.doubleValue
      
      self.recheckRepresentationStyleBond()
      self.updateOutlineView(identifiers: [self.bondsSelectionCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Selection Scaling", comment: ""))
    }
  }
  
  @IBAction func changeBondSelectionScalingSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondSelectionScaling = sender.doubleValue
      
      self.recheckRepresentationStyleBond()
      self.updateOutlineView(identifiers: [self.bondsSelectionCell, self.atomsRepresentationStyleCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Selection Scaling", comment: ""))
    }
  }
  
  
  
  // High dynamic range
  @IBAction func toggleBondHDR(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondHDR = (sender.state == NSControl.StateValue.on)
      
      self.recheckRepresentationStyleBond()
      self.updateOutlineView(identifiers: [self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Bond HDR", comment: ""))
    }
  }
  
  // Exposure slider
  @IBAction func changeBondExposureSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondHDRExposure = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsHDRCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Exposure", comment: ""))
    }
  }
  
  // Hue textfield
  @IBAction func changeBondHueTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondHue = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsHDRCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Hue", comment: ""))
    }
  }
  
  // Hue slider
  @IBAction func changeBondHueSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondHue = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsHDRCell, self.atomsRepresentationStyleCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Hue", comment: ""))
    }
  }
  
  // Saturation textfield
  @IBAction func changeBondSaturationTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondSaturation = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsHDRCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Saturation", comment: ""))
    }
  }
  
  // Saturation slider
  @IBAction func changeBondSaturationSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondSaturation = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsHDRCell, self.atomsRepresentationStyleCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Saturation", comment: ""))
    }
  }
  
  // Value textfield
  @IBAction func changeBondValueTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondValue = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsHDRCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Value", comment: ""))
    }
  }
  
  // Value slider
  @IBAction func changeBondValueSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondValue = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsHDRCell, self.atomsRepresentationStyleCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Value", comment: ""))
    }
  }
  

  @IBAction func changeBondAmbientTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondAmbientIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Ambient", comment: ""))
    }
  }
  
  
  @IBAction func changeBondAmbientIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondAmbientIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Ambient Intensity", comment: ""))
    }
  }
  
  @IBAction func changeBondAmbientColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondAmbientColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Ambient Color", comment: ""))
    }
  }
  
  
  @IBAction func changeBondDiffuseTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Diffuse", comment: ""))
    }
  }
  
  @IBAction func changeBondDiffuseIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Diffuse Intensity", comment: ""))
    }
  }
  
  @IBAction func changeBondDiffuseColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondDiffuseColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Diffuse Color", comment: ""))
    }
  }
  
  @IBAction func changeBondSpecularTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondSpecularIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Specular", comment: ""))
    }
  }
  
  
  @IBAction func changeBondSpecularIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondSpecularIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Specular Intensity", comment: ""))
    }
  }
  
  @IBAction func changeBondSpecularColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondSpecularColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Specular Color", comment: ""))
    }
  }
  
  @IBAction func changeBondShininessTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondShininess = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Shininess", comment: ""))
    }
  }
  
  @IBAction func changeBondShininessSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBondShininess = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.bondsLightingCell, self.atomsRepresentationStyleCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Bond Shininess", comment: ""))
    }
  }
  
  
  
  // MARK: unitcell actions
  // =====================================================================
  
  
  @IBAction func toggleDrawUnitCell(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderDrawUnitCell = (sender.state == NSControl.StateValue.on)
      
      if let project: ProjectStructureNode = self.proxyProject?.representedObject.loadedProjectStructureNode
      {
        project.allObjects.forEach{$0.reComputeBoundingBox()}
        (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera?.resetForNewBoundingBox(project.renderBoundingBox)
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.reloadBoundingBoxData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Draw Unit Cell", comment: ""))
    }
  }
  
  @IBAction func changeUnitCellScalingSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderUnitCellScaleFactor = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.unitCellScalingCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Unit Cell Scaling", comment: ""))
    }
  }
  
  @IBAction func changeUnitCellScalingTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderUnitCellScaleFactor = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.unitCellScalingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Unit Cell Scaling", comment: ""))
    }
  }
  
  
  @IBAction func changeUnitCellDiffuseTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderUnitCellDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.unitCellScalingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Unit Cell Diffuse", comment: ""))
    }
  }
  
  @IBAction func changeUnitCellDiffuseIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderUnitCellDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.unitCellScalingCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Unit Cell Diffuse Intensity", comment: ""))
    }
  }
  
  @IBAction func changeUnitCellDiffuseColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderUnitCellDiffuseColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Unit Cell Diffuse Color", comment: ""))
    }
  }
  
  
  // MARK: local axes actions
  // =====================================================================
  
  @IBAction func changeLocalAxesPosition(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let position: RKLocalAxes.Position = RKLocalAxes.Position(rawValue: sender.indexOfSelectedItem)
    {
      self.renderLocalAxesPosition = position
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Local Axes Position", comment: ""))
    }
  }
  
  @IBAction func changeLocalAxesStyle(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let presentationStyle: RKLocalAxes.Style = RKLocalAxes.Style(rawValue: sender.indexOfSelectedItem)
    {
      self.renderLocalAxesStyle = presentationStyle
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadLocalAxesSystem()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Local Axes Style", comment: ""))
    }
  }
  
  @IBAction func changeLocalAxesScalingStyle(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let scalingsType: RKLocalAxes.ScalingType = RKLocalAxes.ScalingType(rawValue: sender.indexOfSelectedItem)
    {
      self.renderLocalAxesScalingType = scalingsType
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadLocalAxesSystem()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Local Axes Scaling Style", comment: ""))
    }
  }
  
  @IBAction func changeLocalAxisLengthTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderLocalAxesLength  = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.localAxesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadLocalAxesSystem()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Local Axis Length", comment: ""))
    }
  }
  
  @IBAction func changeLocalAxesLengthSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderLocalAxesLength = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.localAxesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadLocalAxesSystem()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Local Axes Length", comment: ""))
    }
  }
  
  @IBAction func changeLocalAxisWidthTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderLocalAxesWidth  = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.localAxesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadLocalAxesSystem()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Local Axis Width", comment: ""))
    }
  }
  
  @IBAction func changeLocalAxesWidthSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderLocalAxesWidth = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.localAxesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadLocalAxesSystem()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Local Axes Width", comment: ""))
    }
  }
  
  
  @IBAction func changeLocalAxisOffsetXTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderLocalAxesOffsetX  = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.localAxesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Local Axis Offset X", comment: ""))
    }
  }
  
  @IBAction func changeLocalAxisOffsetYTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderLocalAxesOffsetY  = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.localAxesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Local Axis Offset Y", comment: ""))
    }
  }
  
  @IBAction func changeLocalAxisOffsetZTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderLocalAxesOffsetZ  = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.localAxesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Local Axis Offset Z", comment: ""))
    }
  }
  
  @IBAction func updateStepperLocalAxisOffsetX(_ sender: NSStepper)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    let deltaValue: Double = sender.doubleValue
    
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let renderTextOffsetX: Double = self.renderLocalAxesOffsetX
    {
      let newValue: Double = renderTextOffsetX + deltaValue * 0.5
      self.renderLocalAxesOffsetX = newValue
      
      self.updateOutlineView(identifiers: [self.localAxesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Update Stepper Local Axis Offset X", comment: ""))
    }
    
    sender.doubleValue = 0
  }
  
  @IBAction func updateStepperLocalAxisOffsetY(_ sender: NSStepper)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    let deltaValue: Double = sender.doubleValue
    
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let renderTextOffsetY: Double = self.renderLocalAxesOffsetY
    {
      let newValue: Double = renderTextOffsetY + deltaValue * 0.5
      self.renderLocalAxesOffsetY = newValue
      
      self.updateOutlineView(identifiers: [self.localAxesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Update Stepper Local Axis Offset Y", comment: ""))
    }
    
    sender.doubleValue = 0
  }
  
  @IBAction func updateStepperLocalAxisOffsetZ(_ sender: NSStepper)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    let deltaValue: Double = sender.doubleValue
    
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let renderTextOffsetZ: Double = self.renderLocalAxesOffsetZ
    {
      let newValue: Double = renderTextOffsetZ + deltaValue * 0.5
      self.renderLocalAxesOffsetZ = newValue
      
      self.updateOutlineView(identifiers: [self.localAxesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Update Stepper Local Axis Offset Z", comment: ""))
    }
    
    sender.doubleValue = 0
  }
  
  // MARK: Adsorption surface
  // =====================================================================
  
  @IBAction func toggleAdsorptionSurface(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderAdsorptionSurfaceOn = (sender.state == NSControl.StateValue.on)
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurface(completionHandler: surfaceUpdateBlock)
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Adsorption Surface", comment: ""))
      
      self.updateOutlineView(identifiers: [self.adsorptionPropertiesCell, self.adsorptionHSVCell, self.adsorptionFrontSurfaceCell, self.adsorptionBackSurfaceCell])
    }
  }
  
  @IBAction func changeAdsorptionRenderingType(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       sender.titleOfSelectedItem != NSLocalizedString("Multiple Values", comment: ""),
       let adsorptionSurfaceRenderingMethod = RKEnergySurfaceType(rawValue: sender.indexOfSelectedItem)
    {
      self.renderAdsorptionRenderingMethod = adsorptionSurfaceRenderingMethod
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: iRASPAObjects.flatMap{$0.selectedRenderFrames})
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurface(completionHandler: surfaceUpdateBlock)
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.updateOutlineView(identifiers: [self.adsorptionPropertiesCell])
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Rendering Type", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceProbeMolecule(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       sender.titleOfSelectedItem != NSLocalizedString("Multiple Values", comment: ""),
       sender.indexOfSelectedItem >= 0,
       sender.indexOfSelectedItem < Structure.ProbeMolecule.selectableCases.count
    {
      self.renderAdsorptionSurfaceProbeMolecule = Structure.ProbeMolecule.selectableCases[sender.indexOfSelectedItem]
      self.recomputeAdsorptionIsosurface()
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Probe Molecule", comment: ""))
    }
  }
  
  @IBAction func setAdsorptionSurfaceProbeEpsilon(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceProbeEpsilon = sender.doubleValue
      self.recomputeAdsorptionIsosurface()
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Set Adsorption Surface Probe Epsilon", comment: ""))
    }
  }
  
  @IBAction func setAdsorptionSurfaceProbeSigma(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceProbeSigma = sender.doubleValue
      self.recomputeAdsorptionIsosurface()
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Set Adsorption Surface Probe Sigma", comment: ""))
    }
  }
  
  private func recomputeAdsorptionIsosurface()
  {
    self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: iRASPAObjects.flatMap{$0.selectedRenderFrames})
    self.windowController?.detailTabViewController?.renderViewController?.updateIsosurface(completionHandler: surfaceUpdateBlock)
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    
    self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
    self.updateOutlineView(identifiers: [self.adsorptionPropertiesCell])
  }
  
  @IBAction func toggleShowBlockingPockets(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderDrawBlockingPockets = (sender.state == NSControl.StateValue.on)

      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Show Blocking Pockets", comment: ""))
      
      // the material is only editable while the pockets are shown
      self.updateOutlineView(identifiers: [self.blockingPocketsPropertiesCell, self.blockingPocketsFrontSurfaceCell])
    }
  }
  
  @IBAction func toggleApplyBlockingPockets(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderApplyBlockingPockets = (sender.state == NSControl.StateValue.on)
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: iRASPAObjects.flatMap{$0.selectedRenderFrames})
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurface(completionHandler: surfaceUpdateBlock)
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Apply Blocking Pockets", comment: ""))
      
      self.updateOutlineView(identifiers: [self.adsorptionPropertiesCell])
    }
  }
  
  @IBAction func toggleBlockingPocketsFrontSideHDR(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderBlockingPocketsFrontSideHDR = (sender.state == NSControl.StateValue.on)
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Blocking Pockets Front Side HDR", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideHDRExposureTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideHDRExposure = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.blockingPocketsFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side HDR Exposure", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideExposureSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideHDRExposure = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.blockingPocketsFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side Exposure", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideAmbientTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideAmbientIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.blockingPocketsFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side Ambient", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideAmbientIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideAmbientIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.blockingPocketsFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side Ambient Intensity", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideAmbientColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideAmbientColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side Ambient Color", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideDiffuseTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.blockingPocketsFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side Diffuse", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideDiffuseIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.blockingPocketsFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side Diffuse Intensity", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideDiffuseColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideDiffuseColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side Diffuse Color", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideSpecularTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideSpecularIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.blockingPocketsFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side Specular", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideSpecularIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideSpecularIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.blockingPocketsFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side Specular Intensity", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideSpecularColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideSpecularColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side Specular Color", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideShininessTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideShininess = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.blockingPocketsFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side Shininess", comment: ""))
    }
  }
  
  @IBAction func changeBlockingPocketsFrontSideShininessSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderBlockingPocketsFrontSideShininess = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.blockingPocketsFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateBlockingPocketUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Blocking Pockets Front Side Shininess", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionTransferFunction(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let adsorptionVolumeTransferFunction = RKPredefinedVolumeRenderingTransferFunction(rawValue: sender.indexOfSelectedItem)
    {
      self.renderAdsorptionVolumeTransferFunction = adsorptionVolumeTransferFunction
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Transfer Function", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionVolumeStepLengthTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionVolumeStepLength = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionPropertiesCell])
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurface(completionHandler: surfaceUpdateBlock)
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Volume Step Length", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceIsovalueSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceIsovalue = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionPropertiesCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
        else
        {
          
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurface(completionHandler: surfaceUpdateBlock)
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Isovalue", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceIsovalueTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceIsovalue = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurface(completionHandler: surfaceUpdateBlock)
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Isovalue", comment: ""))
    }
  }
  
  
  
  @IBAction func changeAdsorptionSurfaceOpaquenessSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceOpacity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionPropertiesCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Opaqueness", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceOpaquenessTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceOpacity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Opaqueness", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionTransparencyThresholdSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionTransparencyThreshold = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionPropertiesCell])
      
      if let event: NSEvent = NSApplication.shared.currentEvent
      {
        let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
        let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
        
        if startingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
        }
        if endingDrag
        {
          self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
        }
      }
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Transparency Threshold", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionTransparencyThresholdTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionTransparencyThreshold = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Transparency Threshold", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceSize(_ sender: NSPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       sender.titleOfSelectedItem != NSLocalizedString("Multiple Values", comment: ""),
       sender.indexOfSelectedItem >= 0
    {
      self.renderEncompassingPowerOfTwoCubicGridSize = sender.indexOfSelectedItem
      
      self.updateOutlineView(identifiers: [self.adsorptionPropertiesCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.invalidateIsosurface(cachedIsosurfaces: iRASPAObjects.flatMap{$0.selectedRenderFrames})
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurface(completionHandler: surfaceUpdateBlock)
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Size", comment: ""))
    }
  }
  
  // Hue textfield
   @IBAction func changeAdsorptionSurfaceHueTextField(_ sender: NSTextField)
   {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
     if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
     {
       self.renderAdsorptionSurfaceHue = sender.doubleValue
       
       self.updateOutlineView(identifiers: [self.adsorptionHSVCell])
       
       self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.redraw()
       
       self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Hue", comment: ""))
     }
   }
   
   // Hue slider
   @IBAction func changeAdsorptionSurfaceHueSlider(_ sender: NSSlider)
   {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
     if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
     {
       self.renderAdsorptionSurfaceHue = sender.doubleValue
       
       self.updateOutlineView(identifiers: [self.adsorptionHSVCell])
       
       if let event: NSEvent = NSApplication.shared.currentEvent
       {
         let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
         let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
         
         if startingDrag
         {
           self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
         }
         if endingDrag
         {
           self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
         }
       }
       
       self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.redraw()
       
       self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
       self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Hue", comment: ""))
     }
   }
   
   // Saturation textfield
   @IBAction func changeAdsorptionSurfaceSaturationTextField(_ sender: NSTextField)
   {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
     if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
     {
       self.renderAdsorptionSurfaceSaturation = sender.doubleValue
       
       self.updateOutlineView(identifiers: [self.adsorptionHSVCell])
       
       self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.redraw()
       
       self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Saturation", comment: ""))
     }
   }
   
   // Saturation slider
   @IBAction func changeAdsorptionSurfaceSaturationSlider(_ sender: NSSlider)
   {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
     if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
     {
       self.renderAdsorptionSurfaceSaturation = sender.doubleValue
       
       self.updateOutlineView(identifiers: [self.adsorptionHSVCell])
       
       if let event: NSEvent = NSApplication.shared.currentEvent
       {
         let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
         let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
         
         if startingDrag
         {
           self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
         }
         if endingDrag
         {
           self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
         }
       }
       
       self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.redraw()
       
       self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
       self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Saturation", comment: ""))
     }
   }
   
   // Value textfield
   @IBAction func changeAdsorptionSurfaceValueTextField(_ sender: NSTextField)
   {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
     if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
     {
       self.renderAdsorptionSurfaceValue = sender.doubleValue
       
       self.updateOutlineView(identifiers: [self.adsorptionHSVCell])
       
       self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.redraw()
       
       self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Value", comment: ""))
     }
   }
   
   // Value slider
   @IBAction func changeAdsorptionSurfaceValueSlider(_ sender: NSSlider)
   {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
     if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
     {
       self.renderAdsorptionSurfaceValue = sender.doubleValue
       
       self.updateOutlineView(identifiers: [self.adsorptionHSVCell])
       
       if let event: NSEvent = NSApplication.shared.currentEvent
       {
         let startingDrag: Bool = event.type == NSEvent.EventType.leftMouseDown
         let endingDrag: Bool = event.type == NSEvent.EventType.leftMouseUp
         
         if startingDrag
         {
           self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
         }
         if endingDrag
         {
           self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
         }
       }
       
       self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
       self.windowController?.detailTabViewController?.renderViewController?.redraw()
       
       self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
       self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Value", comment: ""))
     }
   }
   
  
  // High dynamic range
  @IBAction func toggleAdsorptionSurfaceFrontSideHDR(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderAdsorptionSurfaceFrontSideHDR = (sender.state == NSControl.StateValue.on)
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Adsorption Surface Front Side HDR", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceFrontSideHDRExporeTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideHDRExposure = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side HDR Expore", comment: ""))
    }
  }
  
  // Exposure slider
  @IBAction func changeAdsorptionSurfaceFrontSideExposureSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideHDRExposure = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side Exposure", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceFrontSideAmbientTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideAmbientIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side Ambient", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionSurfaceFrontSideAmbientIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideAmbientIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side Ambient Intensity", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceFrontSideAmbientColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideAmbientColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side Ambient Color", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceFrontSideDiffuseTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side Diffuse", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionSurfaceFrontSideDiffuseIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side Diffuse Intensity", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionSurfaceFrontSideDiffuseColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideDiffuseColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side Diffuse Color", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceFrontSideSpecularTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideSpecularIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side Specular", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionSurfaceFrontSideSpecularIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideSpecularIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side Specular Intensity", comment: ""))
    }
  }
  
  
  
  @IBAction func changeAdsorptionSurfaceFrontSideSpecularColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideSpecularColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side Specular Color", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceFrontSideShininessTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideShininess = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side Shininess", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceFrontSideShininessSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceFrontSideShininess = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionFrontSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Front Side Shininess", comment: ""))
    }
  }
  
  @IBAction func toggleAdsorptionSurfaceBackSideHDR(_ sender: NSButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      sender.allowsMixedState = false
      self.renderAdsorptionSurfaceBackSideHDR = (sender.state == NSControl.StateValue.on)
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Toggle Adsorption Surface Back Side HDR", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceBackSideHDRExporeTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideHDRExposure = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionBackSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side HDR Expore", comment: ""))
    }
  }
  
  // Exposure slider
  @IBAction func changeAdsorptionSurfaceBackSideExposureSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideHDRExposure = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionBackSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side Exposure", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionSurfaceBackSideAmbientTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideAmbientIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionBackSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side Ambient", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionSurfaceBackSideAmbientIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideAmbientIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionBackSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side Ambient Intensity", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionSurfaceBackSideAmbientColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideAmbientColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side Ambient Color", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceBackSideDiffuseTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionBackSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side Diffuse", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionSurfaceBackSideDiffuseIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideDiffuseIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionBackSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side Diffuse Intensity", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionSurfaceBackSideDiffuseColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideDiffuseColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side Diffuse Color", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceBackSideSpecularTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideSpecularIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionBackSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side Specular", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionSurfaceBackSideSpecularIntensitySlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideSpecularIntensity = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionBackSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side Specular Intensity", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionSurfaceBackSideSpecularColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideSpecularColor = sender.color
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side Specular Color", comment: ""))
    }
  }
  
  
  @IBAction func changeAdsorptionSurfaceBackSideShininessTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideShininess = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionBackSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side Shininess", comment: ""))
    }
  }
  
  @IBAction func changeAdsorptionSurfaceBackSideShininessSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderAdsorptionSurfaceBackSideShininess = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.adsorptionBackSurfaceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateIsosurfaceUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Adsorption Surface Back Side Shininess", comment: ""))
    }
  }
  
  // MARK: Annotation
  // =====================================================================
  
  @IBAction func changeAtomTextAnnotationStyle(_ sender: iRASPAPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       sender.titleOfSelectedItem != NSLocalizedString("Multiple Values", comment: ""),
       let renderTextType = RKTextType(rawValue: sender.indexOfSelectedItem)
    {
      self.renderTextType = renderTextType
      
      self.updateOutlineView(identifiers: [self.annotationVisualAppearanceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Text Annotation Style", comment: ""))
    }
  }
  
  @IBAction func changeAtomTextColor(_ sender: NSColorWell)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderTextColor = sender.color
      
      self.updateOutlineView(identifiers: [self.annotationVisualAppearanceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Text Color", comment: ""))
    }
  }
  
  @IBAction func changeAtomTextAnnotationFontFamily(_ sender: iRASPAPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let family = sender.titleOfSelectedItem,
       family != NSLocalizedString("Multiple Values", comment: "")
    {
      self.renderTextFont = NSFontManager.shared.font(withFamily: family, traits: .unitalicFontMask, weight: 5, size: 12.0)?.fontName ?? family
      
      self.updateOutlineView(identifiers: [self.annotationVisualAppearanceCell])
      
      LogQueue.shared.info(destination: self.windowController, message: "Creating new font-atlas for font \(family)", completionHandler: { [weak self] in
        self?.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
        self?.windowController?.detailTabViewController?.renderViewController?.reloadData()
        self?.windowController?.detailTabViewController?.renderViewController?.redraw()
      })
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Text Annotation Font Family", comment: ""))
    }
  }
  
  
  @IBAction func changeAtomTextAnnotationFontMember(_ sender: iRASPAPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       sender.titleOfSelectedItem != NSLocalizedString("Multiple Values", comment: "")
    {
      if let fontFamilyName = self.renderTextFontFamily,
         let availableMembers: [[Any]] = NSFontManager.shared.availableMembers(ofFontFamily: fontFamilyName)
      {
        let fontNames = availableMembers.compactMap{$0.first as? String}
        let selectedIndex = sender.indexOfSelectedItem
        guard selectedIndex >= 0 && selectedIndex < fontNames.count else { return }
        let selectedFontName = fontNames[selectedIndex]
        self.renderTextFont = selectedFontName
        
        LogQueue.shared.info(destination: self.windowController, message: "Creating new font-atlas for font \(selectedFontName)", completionHandler: { [weak self] in
          self?.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
          self?.windowController?.detailTabViewController?.renderViewController?.reloadData()
          self?.windowController?.detailTabViewController?.renderViewController?.redraw()
        })
        
        self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
        self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Text Annotation Font Member", comment: ""))
      }
    }
  }
  
  @IBAction func changeAtomTextAnnotationAlignment(_ sender: iRASPAPopUpButton)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       sender.titleOfSelectedItem != NSLocalizedString("Multiple Values", comment: ""),
       let renderTextAlignment = RKTextAlignment(rawValue: sender.indexOfSelectedItem)
    {
      self.renderTextAlignment = renderTextAlignment
      
      self.updateOutlineView(identifiers: [self.annotationVisualAppearanceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      
      self.windowController?.detailTabViewController?.renderViewController?.reloadData()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Atom Text Annotation Alignment", comment: ""))
    }
  }
  
  
  @IBAction func changeTextScalingTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderTextScaling = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.annotationVisualAppearanceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()

      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Text Scaling", comment: ""))
    }
  }
  
  // Text scaling slider
  @IBAction func changeTextScalingSlider(_ sender: NSSlider)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderTextScaling = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.annotationVisualAppearanceCell])
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.windowController?.window?.makeFirstResponder(self.appearanceOutlineView)
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Text Scaling", comment: ""))
    }
  }
  
  
  @IBAction func changeTextOffsetXTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderTextOffsetX = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.annotationVisualAppearanceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Text Offset X", comment: ""))
    }
  }
  
  @IBAction func updateStepperOffsetX(_ sender: NSStepper)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    let deltaValue: Double = sender.doubleValue
    
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let renderTextOffsetX: Double = self.renderTextOffsetX
    {
      let newValue: Double = renderTextOffsetX + deltaValue * 0.1
      self.renderTextOffsetX = newValue
      
      self.updateOutlineView(identifiers: [self.annotationVisualAppearanceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
    
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Update Stepper Offset X", comment: ""))
    }
    
    sender.doubleValue = 0
  }
  
  @IBAction func changeTextOffsetYTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderTextOffsetY = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.annotationVisualAppearanceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Text Offset Y", comment: ""))
    }
  }
  
  @IBAction func updateStepperOffsetY(_ sender: NSStepper)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    let deltaValue: Double = sender.doubleValue
    
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
      let renderTextOffsetY: Double = self.renderTextOffsetY
    {
      let newValue: Double = renderTextOffsetY + deltaValue * 0.1
      self.renderTextOffsetY = newValue
      
      self.updateOutlineView(identifiers: [self.annotationVisualAppearanceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Update Stepper Offset Y", comment: ""))
    }
    
    sender.doubleValue = 0
  }
  
  @IBAction func changeTextOffsetZTextField(_ sender: NSTextField)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    if let projectTreeNode = self.proxyProject, projectTreeNode.isEnabled
    {
      self.renderTextOffsetZ = sender.doubleValue
      
      self.updateOutlineView(identifiers: [self.annotationVisualAppearanceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Change Text Offset Z", comment: ""))
    }
  }
  
  @IBAction func updateStepperOffsetZ(_ sender: NSStepper)
  {
    let undoBefore = self.captureAppearanceUndoIfNeeded(for: sender)
    let deltaValue: Double = sender.doubleValue
    
    if let projectTreeNode: ProjectTreeNode = self.proxyProject, projectTreeNode.isEnabled,
       let renderTextOffsetZ: Double = self.renderTextOffsetZ
    {
      let newValue: Double = renderTextOffsetZ + deltaValue * 0.1
      self.renderTextOffsetZ = newValue
      
      self.updateOutlineView(identifiers: [self.annotationVisualAppearanceCell])
      
      self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      
      self.finishAppearanceUndo(before: undoBefore, for: sender, actionName: NSLocalizedString("Update Stepper Offset Z", comment: ""))
    }
    
    sender.doubleValue = 0
  }
  
 
  
  // MARK: Primitive Visual Appearance
  //===================================================================================================================================================
  
  public var renderPrimitiveOrientation: simd_quatd?
  {
    get
    {
      let origin: [simd_quatd] = self.iRASPAObjects.compactMap{($0.object as? PrimitiveEditor)?.primitiveOrientation}
      let q: simd_quatd = origin.reduce(simd_quatd()){return simd_add($0, $1)}
      let averaged_vector: simd_quatd = simd_quatd(ix: q.vector.x / Double(origin.count), iy: q.vector.y / Double(origin.count), iz: q.vector.z / Double(origin.count), r: q.vector.w / Double(origin.count))
      return origin.isEmpty ? nil : averaged_vector
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? PrimitiveEditor)?.primitiveOrientation = newValue ?? simd_quatd(ix: 0.0, iy: 0.0, iz: 0.0, r: 1.0)
        $0.object.reComputeBoundingBox()
      }
    }
  }
  
  public var renderPrimitiveRotationDelta: Double?
  {
    get
    {
      let origin: [Double] = self.iRASPAObjects.compactMap{($0.object as? PrimitiveEditor)?.primitiveRotationDelta}
      return origin.isEmpty ? nil : origin.reduce(0.0){return $0 + $1} / Double(origin.count)
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? PrimitiveEditor)?.primitiveRotationDelta = newValue ?? 5.0}
    }
  }
  
  public var renderPrimitiveEulerAngleX: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveOrientation.EulerAngles.x}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        if let primitive = $0.object as? PrimitiveEditor
        {
          primitive.primitiveOrientation.EulerAngles = SIMD3<Double>(newValue ?? 0.0, primitive.primitiveOrientation.EulerAngles.y, primitive.primitiveOrientation.EulerAngles.z)
          $0.object.reComputeBoundingBox()
        }
      }
    }
  }
  
  public var renderPrimitiveEulerAngleY: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveOrientation.EulerAngles.y}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        if let primitive = $0.object as? PrimitiveEditor
        {
          primitive.primitiveOrientation.EulerAngles = SIMD3<Double>(primitive.primitiveOrientation.EulerAngles.x, newValue ?? 0.0, primitive.primitiveOrientation.EulerAngles.z)
          $0.object.reComputeBoundingBox()
        }
      }
    }
  }
  
  public var renderPrimitiveEulerAngleZ: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveOrientation.EulerAngles.z}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        if let primitive = $0.object as? PrimitiveEditor
        {
          primitive.primitiveOrientation.EulerAngles = SIMD3<Double>(primitive.primitiveOrientation.EulerAngles.x, primitive.primitiveOrientation.EulerAngles.y, newValue ?? 0.0)
          $0.object.reComputeBoundingBox()
        }
      }
    }
  }
  
  
  public var renderPrimitiveTransformationMatrix: double3x3?
  {
    get
    {
      let set: Set<double3x3> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix = newValue ?? double3x3(1.0)
        $0.object.reComputeBoundingBox()
      }
    }
  }
  
  public var renderPrimitiveTransformationMatrixAX: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[0].x}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[0].x = newValue ?? 1.0
        $0.object.reComputeBoundingBox()
      }
    }
  }
  
  public var renderPrimitiveTransformationMatrixAY: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[0].y}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[0].y = newValue ?? 1.0
        $0.object.reComputeBoundingBox()
      }
    }
  }
  
  public var renderPrimitiveTransformationMatrixAZ: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[0].z}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[0].z = newValue ?? 1.0
        $0.object.reComputeBoundingBox()
      }
    }
  }
  
  public var renderPrimitiveTransformationMatrixBX: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[1].x}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[1].x = newValue ?? 1.0
        $0.object.reComputeBoundingBox()
      }
    }
  }
  
  public var renderPrimitiveTransformationMatrixBY: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[1].y}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[1].y = newValue ?? 1.0
        $0.object.reComputeBoundingBox()
      }
    }
  }
  
  public var renderPrimitiveTransformationMatrixBZ: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[1].z}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[1].z = newValue ?? 1.0
        $0.object.reComputeBoundingBox()
      }
    }
  }
  
  public var renderPrimitiveTransformationMatrixCX: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[2].x}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[2].x = newValue ?? 1.0
        $0.object.reComputeBoundingBox()
      }
    }
  }
  
  public var renderPrimitiveTransformationMatrixCY: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[2].y}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[2].y = newValue ?? 1.0
        $0.object.reComputeBoundingBox()
      }
    }
  }
  
  public var renderPrimitiveTransformationMatrixCZ: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[2].z}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? PrimitiveEditor)?.primitiveTransformationMatrix[2].z = newValue ?? 1.0
        $0.object.reComputeBoundingBox()
      }
    }
  }
  
  public var renderPrimitiveOpacity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveOpacity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveOpacity = newValue ?? 1.0})
    }
  }
  
  public var renderPrimitiveNumberOfSides: Int?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveNumberOfSides}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveNumberOfSides = newValue ?? 6})
    }
  }
  
  public var renderPrimitiveIsCapped: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveIsCapped}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveIsCapped = newValue ?? false})
    }
  }
  
  public var renderPrimitiveIsFractional: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveIsFractional}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveIsFractional = newValue ?? false})
    }
  }
  
  public var renderPrimitiveThickness: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveThickness}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveThickness = newValue ?? 0.05})
    }
  }
  
  public var renderPrimitiveSelectionStyle: RKSelectionStyle?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveSelectionStyle.rawValue}))
      return Set(set).count == 1 ? RKSelectionStyle(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveSelectionStyle = newValue ?? .WorleyNoise3D})
    }
  }
  
  public var renderPrimitiveSelectionFrequency: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.renderPrimitiveSelectionFrequency}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.renderPrimitiveSelectionFrequency = newValue ?? 4.0})
    }
  }
  
  public var renderPrimitiveSelectionDensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.renderPrimitiveSelectionDensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.renderPrimitiveSelectionDensity = newValue ?? 4.0})
    }
  }
  
  public var renderPrimitiveSelectionIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveSelectionIntensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveSelectionIntensity = newValue ?? 1.0})
    }
  }
  
  public var renderPrimitiveSelectionScaling: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveSelectionScaling}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveSelectionScaling = newValue ?? 1.0})
    }
  }
  
  
  public var renderPrimitiveHue: Double?
   {
     get
     {
       let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveHue}))
       return Set(set).count == 1 ? set.first! : nil
     }
     set(newValue)
     {
       self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveHue = newValue ?? 1.0})
     }
   }
   
   public var renderPrimitiveSaturation: Double?
   {
     get
     {
       let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveSaturation}))
       return Set(set).count == 1 ? set.first! : nil
     }
     set(newValue)
     {
       self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveSaturation = newValue ?? 1.0})
     }
   }
   
   public var renderPrimitiveValue: Double?
   {
     get
     {
       let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveValue}))
       return Set(set).count == 1 ? set.first! : nil
     }
     set(newValue)
     {
       self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveValue = newValue ?? 1.0})
     }
   }
  
  public var renderPrimitiveFrontSideHDR: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveFrontSideHDR}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveFrontSideHDR = newValue ?? true})
    }
  }
  
  public var renderPrimitiveFrontSideHDRExposure: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveFrontSideHDRExposure}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveFrontSideHDRExposure = newValue ?? 1.5})
    }
  }
  
  public var renderPrimitiveFrontSideAmbientIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveFrontSideAmbientIntensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveFrontSideAmbientIntensity = newValue ?? 0.2})
    }
  }
  
  
  public var renderPrimitiveFrontSideAmbientColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveFrontSideAmbientColor}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveFrontSideAmbientColor = newValue ?? NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)})
    }
  }
  
  public var renderPrimitiveFrontSideDiffuseIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveFrontSideDiffuseIntensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveFrontSideDiffuseIntensity = newValue ?? 1.0})
    }
  }
  
  public var renderPrimitiveFrontSideDiffuseColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveFrontSideDiffuseColor}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveFrontSideDiffuseColor = newValue ?? NSColor(red: 0.588235, green: 0.670588, blue: 0.729412, alpha: 1.0)})
    }
  }
  
  public var renderPrimitiveFrontSideSpecularIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveFrontSideSpecularIntensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveFrontSideSpecularIntensity = newValue ?? 1.0})
    }
  }
  
  public var renderPrimitiveFrontSideSpecularColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveFrontSideSpecularColor}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveFrontSideSpecularColor = newValue ?? NSColor(red: 0.9, green: 0.9, blue: 0.9, alpha: 1.0)})
    }
  }
  
  public var renderPrimitiveFrontSideShininess: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveFrontSideShininess}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveFrontSideShininess = newValue ?? 4.0})
    }
  }
  
  public var renderPrimitiveBackSideHDR: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveBackSideHDR}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveBackSideHDR = newValue ?? true})
    }
  }
  
  public var renderPrimitiveBackSideHDRExposure: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveBackSideHDRExposure}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveBackSideHDRExposure = newValue ?? 1.5})
    }
  }
  
  
  public var renderPrimitiveBackSideAmbientIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveBackSideAmbientIntensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveBackSideAmbientIntensity = newValue ?? 0.2})
    }
  }
  
  public var renderPrimitiveBackSideAmbientColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveBackSideAmbientColor}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveBackSideAmbientColor = newValue ?? NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)})
    }
  }
  
  
  public var renderPrimitiveBackSideDiffuseIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveBackSideDiffuseIntensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveBackSideDiffuseIntensity = newValue ?? 1.0})
    }
  }
  
  public var renderPrimitiveBackSideDiffuseColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveBackSideDiffuseColor}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveBackSideDiffuseColor = newValue ?? NSColor(red: 0.588235, green: 0.670588, blue: 0.729412, alpha: 1.0)})
    }
  }
  
  public var renderPrimitiveBackSideSpecularIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveBackSideSpecularIntensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveBackSideSpecularIntensity = newValue ?? 1.0})
    }
  }
  
  public var renderPrimitiveBackSideSpecularColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveBackSideSpecularColor}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveBackSideSpecularColor = newValue ?? NSColor(red: 0.9, green: 0.9, blue: 0.9, alpha: 1.0)})
    }
  }
  
  public var renderPrimitiveBackSideShininess: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? PrimitiveEditor)?.primitiveBackSideShininess}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? PrimitiveEditor)?.primitiveBackSideShininess = newValue ?? 4.0})
    }
  }
  
  // MARK: Atom Visual Appearance
  //===================================================================================================================================================
  
  public func recheckRepresentationStyle()
  {
    self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.recheckRepresentationStyle()}
  }
  
  public func recheckRibbonRepresentationStyle()
  {
    self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.recheckRibbonRepresentationStyle()}
  }
  
  public func getRepresentationType() -> Structure.RepresentationType?
  {
    let set: Set<Int> = Set(self.iRASPAObjects.compactMap{ return ($0.object as? AtomStructureEditor)?.getRepresentationType()?.rawValue })
    return Set(set).count == 1 ? Structure.RepresentationType(rawValue: set.first!) : nil
  }
  
  public func setRepresentationType(type: Structure.RepresentationType?)
  {
    self.iRASPAObjects.forEach{
      ($0.object as? AtomStructureEditor)?.setRepresentationType(type: type)
      $0.object.reComputeBoundingBox()
    }
  }
  
  
  public func getRepresentationStyle() -> Structure.RepresentationStyle?
  {
    let set: Set<Int> = Set(self.iRASPAObjects.compactMap{ return ($0.object as? AtomStructureEditor)?.getRepresentationStyle()?.rawValue })
    return Set(set).count == 1 ? Structure.RepresentationStyle(rawValue: set.first!) : nil
  }
  
  public func getAtomEdgeCueing() -> RKEdgeCueing?
  {
    let set: Set<Int> = Set(self.iRASPAObjects.compactMap{($0.object as? Structure)?.atomEdgeCueing.rawValue})
    guard set.count == 1, let rawValue: Int = set.first else {return nil}
    return RKEdgeCueing(rawValue: rawValue)
  }

  public func setAtomEdgeCueing(_ cueing: RKEdgeCueing)
  {
    self.iRASPAObjects.forEach{($0.object as? Structure)?.atomEdgeCueing = cueing}
  }

  public func getRibbonEdgeCueing() -> RKEdgeCueing?
  {
    let set: Set<Int> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonEdgeCueing.rawValue})
    guard set.count == 1, let rawValue: Int = set.first else {return nil}
    return RKEdgeCueing(rawValue: rawValue)
  }

  public func setRibbonEdgeCueing(_ cueing: RKEdgeCueing)
  {
    self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonEdgeCueing = cueing}
  }

  public func setRepresentationStyle(style: Structure.RepresentationStyle?, colorSets: SKColorSets)
  {
    self.iRASPAObjects.forEach{
      ($0.object as? AtomStructureEditor)?.setRepresentationStyle(style: style, colorSets: colorSets)
      $0.object.reComputeBoundingBox()
    }
  }
  
  public func getRepresentationColorScheme() -> String?
  {
    let set: Set<String> = Set(self.iRASPAObjects.compactMap{ return ($0.object as? AtomStructureEditor)?.getRepresentationColorScheme() })
    return Set(set).count == 1 ?  set.first! : nil
  }
  
  public func setRepresentationColorScheme(scheme: String?, colorSets: SKColorSets)
  {
  self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.setRepresentationColorScheme(scheme: scheme ?? "Default", colorSets: colorSets)}
  }
  
  public func getRibbonColorSet() -> ProteinRibbonColorSet?
  {
    let set: Set<String> = Set(self.iRASPAObjects.compactMap{ return $0.object.proteinRibbonEditor?.ribbonColorSet.rawValue })
    return Set(set).count == 1 ? ProteinRibbonColorSet(rawValue: set.first!) : nil
  }
  
  public func getRibbonSecondaryStructureMethod() -> ProteinRibbonSecondaryStructureMethod?
  {
    let set: Set<String> = Set(self.iRASPAObjects.compactMap{$0.object.proteinRibbonEditor?.ribbonSecondaryStructureMethod.rawValue})
    guard set.count == 1, let rawValue: String = set.first else {return nil}
    return ProteinRibbonSecondaryStructureMethod(rawValue: rawValue)
  }
  
  public var renderRibbonSecondaryStructureMethod: ProteinRibbonSecondaryStructureMethod?
  {
    get { return getRibbonSecondaryStructureMethod() }
    set(newValue)
    {
      guard let newValue: ProteinRibbonSecondaryStructureMethod = newValue else {return}
      self.iRASPAObjects.forEach{$0.object.proteinRibbonEditor?.ribbonSecondaryStructureMethod = newValue}
    }
  }
  
  public func getRibbonRepresentationStyle() -> ProteinRibbonRepresentationStyle?
  {
    let set: Set<String> = Set(self.iRASPAObjects.compactMap{$0.object.proteinRibbonEditor?.ribbonRepresentationStyle.rawValue})
    guard set.count == 1, let rawValue: String = set.first else {return nil}
    return ProteinRibbonRepresentationStyle(rawValue: rawValue)
  }
  
  public func setRibbonRepresentationStyle(_ style: ProteinRibbonRepresentationStyle)
  {
    self.iRASPAObjects.forEach{$0.object.proteinRibbonEditor?.applyRibbonRepresentationStyle(style)}
  }
  
  public func setRibbonColorSet(_ colorSet: ProteinRibbonColorSet)
  {
    self.iRASPAObjects.forEach{$0.object.proteinRibbonEditor?.ribbonColorSet = colorSet}
  }
  
  public func getRibbonSplineType() -> ProteinRibbonSplineType?
  {
    let set: Set<String> = Set(self.iRASPAObjects.compactMap{$0.object.proteinRibbonEditor?.ribbonSplineType.rawValue})
    guard set.count == 1, let rawValue: String = set.first else {return nil}
    return ProteinRibbonSplineType(rawValue: rawValue)
  }
  
  public var renderRibbonSplineType: ProteinRibbonSplineType?
  {
    get { return getRibbonSplineType() }
    set(newValue)
    {
      guard let newValue = newValue else {return}
      self.iRASPAObjects.forEach{$0.object.proteinRibbonEditor?.ribbonSplineType = newValue}
    }
  }
  
  public var renderDrawRibbon: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.drawRibbon})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.drawRibbon = newValue ?? true}
    }
  }
  
  public var renderRibbonScaleFactor: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonScaleFactor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonScaleFactor = newValue ?? 1.2}
    }
  }
  
  public var renderRibbonScaleFactorCompleted: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonScaleFactor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        $0.object.ribbonAppearanceEditor?.ribbonScaleFactor = newValue ?? 1.2
        $0.object.rkRibbonSource?.rebuildRibbonMesh()
      }
    }
  }
  
  public var renderRibbonSelectionStyle: RKSelectionStyle?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap{
        guard $0.object.ribbonAppearanceEditor != nil else {return nil}
        return ($0.object as? AtomStructureEditor)?.atomSelectionStyle.rawValue
      })
      return Set(set).count == 1 ? RKSelectionStyle(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        guard $0.object.ribbonAppearanceEditor != nil else {return}
        ($0.object as? AtomStructureEditor)?.atomSelectionStyle = newValue ?? .WorleyNoise3D
      }
    }
  }
  
  public var renderRibbonSelectionFrequency: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{
        guard $0.object.ribbonAppearanceEditor != nil else {return nil}
        return ($0.object as? AtomStructureEditor)?.renderAtomSelectionFrequency
      })
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        guard $0.object.ribbonAppearanceEditor != nil else {return}
        ($0.object as? AtomStructureEditor)?.renderAtomSelectionFrequency = newValue ?? 4.0
      }
    }
  }
  
  public var renderRibbonSelectionDensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{
        guard $0.object.ribbonAppearanceEditor != nil else {return nil}
        return ($0.object as? AtomStructureEditor)?.renderAtomSelectionDensity
      })
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        guard $0.object.ribbonAppearanceEditor != nil else {return}
        ($0.object as? AtomStructureEditor)?.renderAtomSelectionDensity = newValue ?? 4.0
      }
    }
  }
  
  public var renderRibbonSelectionIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{
        guard $0.object.ribbonAppearanceEditor != nil else {return nil}
        return ($0.object as? AtomStructureEditor)?.atomSelectionIntensity
      })
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        guard $0.object.ribbonAppearanceEditor != nil else {return}
        ($0.object as? AtomStructureEditor)?.atomSelectionIntensity = newValue ?? 1.0
      }
    }
  }
  
  public var renderRibbonSelectionScaling: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{
        guard $0.object.ribbonAppearanceEditor != nil else {return nil}
        return ($0.object as? AtomStructureEditor)?.atomSelectionScaling
      })
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        guard $0.object.ribbonAppearanceEditor != nil else {return}
        ($0.object as? AtomStructureEditor)?.atomSelectionScaling = newValue ?? 1.0
      }
    }
  }
  public var renderRibbonHDR: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonHDR})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonHDR = newValue ?? false}
    }
  }

  public var renderRibbonHDRExposure: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonHDRExposure})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonHDRExposure = newValue ?? 1.5}
    }
  }

  public var renderRibbonHue: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonHue})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonHue = newValue ?? 1.0}
    }
  }

  public var renderRibbonSaturation: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonSaturation})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonSaturation = newValue ?? 1.0}
    }
  }

  public var renderRibbonValue: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonValue})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonValue = newValue ?? 1.0}
    }
  }

  public var renderRibbonAmbientOcclusion: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonAmbientOcclusion})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonAmbientOcclusion = newValue ?? true}
    }
  }

  public var renderRibbonAmbientColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonAmbientColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonAmbientColor = newValue ?? NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)}
    }
  }

  public var renderRibbonDiffuseColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonDiffuseColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonDiffuseColor = newValue ?? NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)}
    }
  }

  public var renderRibbonSpecularColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonSpecularColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonSpecularColor = newValue ?? NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)}
    }
  }

  public var renderRibbonAmbientIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonAmbientIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonAmbientIntensity = newValue ?? 0.2}
    }
  }

  public var renderRibbonDiffuseIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonDiffuseIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonDiffuseIntensity = newValue ?? 1.0}
    }
  }

  public var renderRibbonSpecularIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonSpecularIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonSpecularIntensity = newValue ?? 1.0}
    }
  }

  public var renderRibbonShininess: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.ribbonAppearanceEditor?.ribbonShininess})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.ribbonAppearanceEditor?.ribbonShininess = newValue ?? 4.0}
    }
  }
  
  public func getRepresentationColorOrder() -> SKColorSets.ColorOrder?
  {
    let set: Set<Int> = Set(self.iRASPAObjects.compactMap{ return ($0.object as? AtomStructureEditor)?.getRepresentationColorOrder()?.rawValue })
    return Set(set).count == 1 ?  SKColorSets.ColorOrder(rawValue: set.first!) : nil
  }
  
  public func setRepresentationColorOrder(order: SKColorSets.ColorOrder?, colorSets: SKColorSets)
  {
    self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.setRepresentationColorOrder(order: order ?? SKColorSets.ColorOrder.elementOnly, colorSets: colorSets)}
  }
  
  public func getRepresentationForceField() -> String?
  {
    let set: Set<String> = Set(self.iRASPAObjects.compactMap{ return ($0.object as? AtomStructureEditor)?.getRepresentationForceField() })
      return Set(set).count == 1 ?  set.first! : nil
  }
  
  public func setRepresentationForceField(forceField: String?, forceFieldSets: SKForceFieldSets)
  {
    self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.setRepresentationForceField(forceField: forceField ?? "Default", forceFieldSets: forceFieldSets)}
  }
  
  public func getRepresentationForceFieldOrder() -> SKForceFieldSets.ForceFieldOrder?
  {
    let set: Set<Int> = Set(self.iRASPAObjects.compactMap{ return ($0.object as? AtomStructureEditor)?.getRepresentationForceFieldOrder()?.rawValue })
    return Set(set).count == 1 ?  SKForceFieldSets.ForceFieldOrder(rawValue: set.first!) : nil
  }
  
  public func setRepresentationForceFieldOrder(order: SKForceFieldSets.ForceFieldOrder?, forceFieldSets: SKForceFieldSets)
  {
    self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.setRepresentationForceFieldOrder(order: order, forceFieldSets: forceFieldSets)}
  }
  
  public var renderAtomHue: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomHue})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomHue = newValue ?? 1.0}
    }
  }
  
  public var renderAtomSaturation: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomSaturation})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomSaturation = newValue ?? 1.0}
    }
  }
  
  public var renderAtomValue: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomValue})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomValue = newValue ?? 1.0}
    }
  }
  
  public var renderAtomScaleFactor: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomScaleFactor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? AtomStructureEditor)?.atomScaleFactor = newValue ?? 1.0
      }
    }
  }
  
  public var renderAtomScaleFactorCompleted: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomScaleFactor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? AtomStructureEditor)?.atomScaleFactor = newValue ?? 1.0
        $0.object.reComputeBoundingBox()
      }
    }
  }
  
  public var renderDrawAtoms: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.drawAtoms})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.drawAtoms = newValue ?? true}
    }
  }
  
  public var renderAtomAmbientOcclusion: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomAmbientOcclusion})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomAmbientOcclusion = newValue ?? true}
    }
  }
  
  public var renderAtomHDR: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomHDR})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomHDR = newValue ?? true}
    }
  }
  
  
  public var renderAtomHDRExposure: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomHDRExposure})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomHDRExposure = newValue ?? 1.0}
    }
  }
  
  public var renderAtomAmbientColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomAmbientColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomAmbientColor = newValue ?? NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)}
    }
  }
  
  public var renderAtomDiffuseColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomDiffuseColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomDiffuseColor = newValue ?? NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)}
    }
  }
  
  public var renderAtomSpecularColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomSpecularColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomSpecularColor = newValue ?? NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)}
    }
  }
  
  
  public var renderAtomAmbientIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomAmbientIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomAmbientIntensity = newValue ?? 0.2}
    }
  }
  
  public var renderAtomDiffuseIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomDiffuseIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomDiffuseIntensity = newValue ?? 1.0}
    }
  }
  
  public var renderAtomSpecularIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomSpecularIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomSpecularIntensity = newValue ?? 1.0}
    }
  }
  
  public var renderAtomShininess: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomShininess})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomShininess = newValue ?? 4.0}
    }
  }
  
  public var renderAtomSelectionStyle: RKSelectionStyle?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomSelectionStyle.rawValue})
      return Set(set).count == 1 ? RKSelectionStyle(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomSelectionStyle = newValue ?? .WorleyNoise3D}
    }
  }
  
  public var renderAtomSelectionFrequency: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.renderAtomSelectionFrequency})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.renderAtomSelectionFrequency = newValue ?? 4.0}
    }
  }
  
  public var renderAtomSelectionDensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.renderAtomSelectionDensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.renderAtomSelectionDensity = newValue ?? 4.0}
    }
  }
  
  public var renderAtomSelectionIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomSelectionIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomSelectionIntensity = newValue ?? 1.0}
    }
  }
  
  public var renderAtomSelectionScaling: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AtomStructureEditor)?.atomSelectionScaling})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AtomStructureEditor)?.atomSelectionScaling = newValue ?? 1.0}
    }
  }
  
  // MARK: Bond Visual Appearance
  //===================================================================================================================================================
  
  public func recheckRepresentationStyleBond()
  {
    self.iRASPAObjects.forEach{($0.object as? BondStructureEditor)?.recheckRepresentationStyle()}
  }
  
  public var renderDrawBonds: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.drawBonds}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.drawBonds = newValue ?? false})
    }
  }
  
  public var renderBondScaleFactor: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondScaleFactor}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{
        ($0.object as? BondStructureEditor)?.bondScaleFactor = newValue ?? 1.0
        //if(($0.object as? BondVisualAppearanceViewer)?.atomRepresentationType == .unity)
        //{
        //  let asymmetricAtoms: [SKAsymmetricAtom] = ($0.object as? BondVisualAppearanceViewer)?.atomTreeController.flattenedLeafNodes().compactMap{$0.representedObject}
        //  asymmetricAtoms.forEach{($0.object as? BondVisualAppearanceViewer)?.drawRadius = newValue ?? 1.0}
        //}
      }
    }
  }
  
  public var renderBondColorMode: RKBondColorMode?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondColorMode.rawValue}))
      return Set(set).count == 1 ? RKBondColorMode(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondColorMode = newValue ?? .split})
    }
  }
  
  public var renderBondAmbientOcclusion: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondAmbientOcclusion}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondAmbientOcclusion = newValue ?? false})
    }
  }
  
  public var renderBondHDR: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondHDR}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondHDR = newValue ?? false})
    }
  }
  
  public var renderBondHDRExposure: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondHDRExposure}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondHDRExposure = newValue ?? 1.5})
    }
  }
  
  public var renderBondHue: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondHue}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondHue = newValue ?? 1.0})
    }
  }
  
  public var renderBondSaturation: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondSaturation}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondSaturation = newValue ?? 1.0})
    }
  }
  
  public var renderBondValue: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondValue}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondValue = newValue ?? 1.0})
    }
  }
  
  public var renderBondAmbientColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondAmbientColor}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondAmbientColor = newValue ?? NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)})
    }
  }
  
  public var renderBondDiffuseColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondDiffuseColor}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondDiffuseColor = newValue ?? NSColor(red: 0.8, green: 0.8, blue: 0.8, alpha: 1.0)})
    }
  }
  
  public var renderBondSpecularColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondSpecularColor}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondSpecularColor = newValue ?? NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)})
    }
  }
  
  public var renderBondAmbientIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondAmbientIntensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondAmbientIntensity = newValue ?? 0.2})
    }
  }
  
  public var renderBondDiffuseIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondDiffuseIntensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondDiffuseIntensity = newValue ?? 1.0})
    }
  }
  
  public var renderBondSpecularIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondSpecularIntensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondSpecularIntensity = newValue ?? 1.0})
    }
  }
  
  public var renderBondShininess: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondShininess}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondShininess = newValue ?? 4.0})
    }
  }
  
  public var renderBondSelectionStyle: RKSelectionStyle?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondSelectionStyle.rawValue}))
      return Set(set).count == 1 ? RKSelectionStyle(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondSelectionStyle = newValue ?? .WorleyNoise3D})
    }
  }
  
  public var renderBondSelectionFrequency: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.renderBondSelectionFrequency}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.renderBondSelectionFrequency = newValue ?? 4.0})
    }
  }
  
  public var renderBondSelectionDensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.renderBondSelectionDensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.renderBondSelectionDensity = newValue ?? 4.0})
    }
  }
  
  public var renderBondSelectionIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondSelectionIntensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondSelectionIntensity = newValue ?? 1.0})
    }
  }
  
  public var renderBondSelectionScaling: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({($0.object as? BondStructureEditor)?.bondSelectionScaling}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({($0.object as? BondStructureEditor)?.bondSelectionScaling = newValue ?? 1.0})
    }
  }

  
  // MARK: Unit Cell Visual Appearance
  //===================================================================================================================================================
  
  public var renderDrawUnitCell: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap({$0.object.unitCellViewer?.drawUnitCell}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({$0.object.unitCellViewer?.drawUnitCell = newValue ?? false})
    }
  }
  
  public var renderUnitCellScaleFactor: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({$0.object.unitCellEditor?.unitCellScaleFactor}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({$0.object.unitCellEditor?.unitCellScaleFactor = newValue ?? 1.0})
    }
  }
  
  public var renderUnitCellDiffuseColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap({$0.object.unitCellEditor?.unitCellDiffuseColor}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({$0.object.unitCellEditor?.unitCellDiffuseColor = newValue ?? NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)})
    }
  }
  
  public var renderUnitCellDiffuseIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap({$0.object.unitCellEditor?.unitCellDiffuseIntensity}))
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach({$0.object.unitCellEditor?.unitCellDiffuseIntensity = newValue ?? 1.0})
    }
  }
  
  // MARK: Local Axes Visual Appearance
  //===================================================================================================================================================
  
  public var renderLocalAxesPosition: RKLocalAxes.Position?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap{ return $0.object.renderLocalAxis.position.rawValue })
      return Set(set).count == 1 ? RKLocalAxes.Position(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.renderLocalAxis.position = newValue ?? .none}
    }
  }
  
  public var renderLocalAxesStyle: RKLocalAxes.Style?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap{ return $0.object.renderLocalAxis.style.rawValue })
      return Set(set).count == 1 ? RKLocalAxes.Style(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.renderLocalAxis.style = newValue ?? .default}
    }
  }
  
  public var renderLocalAxesScalingType: RKLocalAxes.ScalingType?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap{ return $0.object.renderLocalAxis.scalingType.rawValue })
      return Set(set).count == 1 ? RKLocalAxes.ScalingType(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.renderLocalAxis.scalingType = newValue ?? .absolute}
    }
  }
  
  public var renderLocalAxesLength: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{ return $0.object.renderLocalAxis.length })
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.renderLocalAxis.length = newValue ?? 5.0}
    }
  }
  
  public var renderLocalAxesWidth: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{ return $0.object.renderLocalAxis.width })
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.renderLocalAxis.width = newValue ?? 5.0}
    }
  }
  
  public var renderLocalAxesOffsetX: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{ return $0.object.renderLocalAxis.offset.x })
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.renderLocalAxis.offset.x = newValue ?? 5.0}
    }
  }
  
  public var renderLocalAxesOffsetY: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{ return $0.object.renderLocalAxis.offset.y })
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.renderLocalAxis.offset.y = newValue ?? 5.0}
    }
  }
  
  public var renderLocalAxesOffsetZ: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{ return $0.object.renderLocalAxis.offset.z })
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.renderLocalAxis.offset.z = newValue ?? 5.0}
    }
  }
  
  
  // MARK: Adsorption SurfaceVisual Appearance
  //===================================================================================================================================================
  

  public var renderGridRangeMinimum: Double?
  {
    let set: Set<(Double)> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.range.0})
    return Set(set).count == 1 ? set.first! : nil
  }
  
  public var renderGridRangeMaximum: Double?
  {
    let set: Set<(Double)> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.range.1})
    return Set(set).count == 1 ? set.first! : nil
  }
  
  public var renderAdsorptionSurfaceOn: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.drawAdsorptionSurface})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.drawAdsorptionSurface = newValue ?? false}
    }
  }
  
  public var renderAdsorptionSurfaceOpacity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceOpacity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceOpacity = newValue ?? 1.0}
    }
  }
  
  public var renderAdsorptionTransparencyThreshold: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionTransparencyThreshold})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionTransparencyThreshold = newValue ?? 1.0}
    }
  }
  
  public var renderAdsorptionSurfaceIsovalue: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceIsoValue})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceIsoValue = newValue ?? 0.0}
    }
  }
  
  public var renderAdsorptionSurfaceMinimumValue: Double?
  {
    let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.range.0})
    return Set(set).count == 1 ? set.first! : nil
  }
  
  public var renderAdsorptionSurfaceMaximumValue: Double?
  {
    let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.range.1})
    return Set(set).count == 1 ? set.first! : nil
  }
  
  public var renderEncompassingPowerOfTwoCubicGridSize: Int?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.encompassingPowerOfTwoCubicGridSize})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataEditor?.encompassingPowerOfTwoCubicGridSize = newValue ?? 6}
    }
  }
  
  public var renderGridDimension: SIMD3<Int32>?
  {
    let set: Set<SIMD3<Int32>> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.dimensions})
    return Set(set).count == 1 ? set.first! : nil
  }
  
  public var renderAdsorptionRenderingMethod: RKEnergySurfaceType?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceRenderingMethod.rawValue})
      return Set(set).count == 1 ? RKEnergySurfaceType(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceRenderingMethod = newValue ?? RKEnergySurfaceType.isoSurface}
    }
  }
  
  public var renderAdsorptionVolumeTransferFunction: RKPredefinedVolumeRenderingTransferFunction?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionVolumeTransferFunction.rawValue})
      return Set(set).count == 1 ? RKPredefinedVolumeRenderingTransferFunction(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionVolumeTransferFunction = newValue ?? RKPredefinedVolumeRenderingTransferFunction.CoolWarmDiverging}
    }
  }
  
  public var renderAdsorptionVolumeStepLength: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionVolumeStepLength})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionVolumeStepLength = newValue ?? 1.0}
    }
  }
  
  public var renderAdsorptionSurfaceProbeMolecule: Structure.ProbeMolecule?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceProbeMolecule.rawValue})
      return Set(set).count == 1 ? Structure.ProbeMolecule(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.applyAdsorptionSurfaceProbeMolecule(newValue ?? .helium)}
    }
  }
  
  public var renderAdsorptionSurfaceProbeEpsilon: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceProbeEpsilon})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.setAdsorptionSurfaceProbeEpsilon(newValue ?? 0.0)}
    }
  }
  
  public var renderAdsorptionSurfaceProbeSigma: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceProbeSigma})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.setAdsorptionSurfaceProbeSigma(newValue ?? 0.0)}
    }
  }
  
  public var renderDrawBlockingPockets: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap{($0.object as? Structure)?.drawBlockingPockets})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? Structure)?.drawBlockingPockets = newValue ?? false}
    }
  }
  
  public var renderApplyBlockingPockets: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap{($0.object as? Structure)?.applyBlockingPockets})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? Structure)?.applyBlockingPockets = newValue ?? false}
    }
  }
  
  public var renderBlockingPocketsFrontSideHDR: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap{($0.object as? Structure)?.blockingPocketsFrontSideHDR})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? Structure)?.blockingPocketsFrontSideHDR = newValue ?? true}
    }
  }
  
  public var renderBlockingPocketsFrontSideHDRExposure: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? Structure)?.blockingPocketsFrontSideHDRExposure})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? Structure)?.blockingPocketsFrontSideHDRExposure = newValue ?? 1.5}
    }
  }
  
  public var renderBlockingPocketsFrontSideAmbientIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? Structure)?.blockingPocketsFrontSideAmbientIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? Structure)?.blockingPocketsFrontSideAmbientIntensity = newValue ?? 0.2}
    }
  }
  
  public var renderBlockingPocketsFrontSideDiffuseIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? Structure)?.blockingPocketsFrontSideDiffuseIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? Structure)?.blockingPocketsFrontSideDiffuseIntensity = newValue ?? 1.0}
    }
  }
  
  public var renderBlockingPocketsFrontSideSpecularIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? Structure)?.blockingPocketsFrontSideSpecularIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? Structure)?.blockingPocketsFrontSideSpecularIntensity = newValue ?? 0.5}
    }
  }
  
  public var renderBlockingPocketsFrontSideShininess: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? Structure)?.blockingPocketsFrontSideShininess})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? Structure)?.blockingPocketsFrontSideShininess = newValue ?? 4.0}
    }
  }
  
  public var renderBlockingPocketsFrontSideAmbientColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{($0.object as? Structure)?.blockingPocketsFrontSideAmbientColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? Structure)?.blockingPocketsFrontSideAmbientColor = newValue ?? NSColor.black}
    }
  }
  
  public var renderBlockingPocketsFrontSideDiffuseColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{($0.object as? Structure)?.blockingPocketsFrontSideDiffuseColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? Structure)?.blockingPocketsFrontSideDiffuseColor = newValue ?? NSColor(red: 0.20, green: 0.65, blue: 0.85, alpha: 1.0)}
    }
  }
  
  public var renderBlockingPocketsFrontSideSpecularColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{($0.object as? Structure)?.blockingPocketsFrontSideSpecularColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? Structure)?.blockingPocketsFrontSideSpecularColor = newValue ?? NSColor(red: 0.92, green: 0.92, blue: 0.92, alpha: 1.0)}
    }
  }
  
  public var renderAdsorptionSurfaceHue: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceHue})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceHue = newValue ?? 1.0}
    }
  }
    
  public var renderAdsorptionSurfaceSaturation: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceSaturation})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceSaturation = newValue ?? 1.0}
    }
  }
    
  public var renderAdsorptionSurfaceValue: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceValue})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceValue = newValue ?? 1.0}
    }
  }
   
  
  public var renderAdsorptionSurfaceFrontSideHDR: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideHDR})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideHDR = newValue ?? true}
    }
  }
  
  public var renderAdsorptionSurfaceFrontSideHDRExposure: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideHDRExposure})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideHDRExposure = newValue ?? 1.5}
    }
  }
  
  public var renderAdsorptionSurfaceFrontSideAmbientIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideAmbientIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideAmbientIntensity = newValue ?? 0.2}
    }
  }
  
  public var renderAdsorptionSurfaceFrontSideDiffuseIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideDiffuseIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideDiffuseIntensity = newValue ?? 1.0}
    }
  }
  
  public var renderAdsorptionSurfaceFrontSideSpecularIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideSpecularIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideSpecularIntensity = newValue ?? 1.0}
    }
  }
  
  public var renderAdsorptionSurfaceFrontSideShininess: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideShininess})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideShininess = newValue ?? 4.0}
    }
  }
  
  public var renderAdsorptionSurfaceFrontSideAmbientColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideAmbientColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideAmbientColor = newValue ?? NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)}
    }
  }
  
  public var renderAdsorptionSurfaceFrontSideDiffuseColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideDiffuseColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideDiffuseColor = newValue ?? NSColor(red: 0.588235, green: 0.670588, blue: 0.729412, alpha: 1.0)}
    }
  }
  
  public var renderAdsorptionSurfaceBackSideHDR: Bool?
  {
    get
    {
      let set: Set<Bool> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideHDR})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideHDR = newValue ?? true}
    }
  }
  
  public var renderAdsorptionSurfaceBackSideHDRExposure: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideHDRExposure})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideHDRExposure = newValue ?? 1.5}
    }
  }
  
  public var renderAdsorptionSurfaceBackSideAmbientIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideAmbientIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideAmbientIntensity = newValue ?? 0.2}
    }
  }
  
  public var renderAdsorptionSurfaceBackSideDiffuseIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideDiffuseIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideDiffuseIntensity = newValue ?? 1.0}
    }
  }
  
  public var renderAdsorptionSurfaceBackSideSpecularIntensity: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideSpecularIntensity})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideSpecularIntensity = newValue ?? 1.0}
    }
  }
  
  public var renderAdsorptionSurfaceBackSideShininess: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideShininess})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideShininess = newValue ?? 4.0}
    }
  }
  
  public var renderAdsorptionSurfaceFrontSideSpecularColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideSpecularColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceFrontSideSpecularColor = newValue ?? NSColor(red: 0.9, green: 0.9, blue: 0.9, alpha: 1.0)}
    }
  }
  
  public var renderAdsorptionSurfaceBackSideAmbientColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideAmbientColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideAmbientColor = newValue ?? NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)}
    }
  }
  
  public var renderAdsorptionSurfaceBackSideDiffuseColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideDiffuseColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideDiffuseColor = newValue ?? NSColor(red: 0.588235, green: 0.670588, blue: 0.729412, alpha: 1.0)}
    }
  }
  
  public var renderAdsorptionSurfaceBackSideSpecularColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideSpecularColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{$0.object.volumetricDataViewer?.adsorptionSurfaceBackSideSpecularColor = newValue ?? NSColor(red: 0.9, green: 0.9, blue: 0.9, alpha: 1.0)}
    }
  }

  
  // MARK: Annotation Visual Appearance
  //===================================================================================================================================================
  
  public var renderTextType: RKTextType?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap{($0.object as? AnnotationEditor)?.atomTextType.rawValue})
      return Set(set).count == 1 ? RKTextType(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AnnotationEditor)?.atomTextType = newValue ?? .none}
    }
  }
  
  public var renderTextStyle: RKTextStyle?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap{($0.object as? AnnotationEditor)?.atomTextStyle.rawValue})
      return Set(set).count == 1 ? RKTextStyle(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AnnotationEditor)?.atomTextStyle = newValue ?? .flatBillboard}
    }
  }
  
  public var renderTextAlignment: RKTextAlignment?
  {
    get
    {
      let set: Set<Int> = Set(self.iRASPAObjects.compactMap{($0.object as? AnnotationEditor)?.atomTextAlignment.rawValue})
      return Set(set).count == 1 ? RKTextAlignment(rawValue: set.first!) : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AnnotationEditor)?.atomTextAlignment = newValue ?? .center}
    }
  }
  
  public var renderTextFont: String?
  {
    get
    {
      let set: Set<String> = Set(self.iRASPAObjects.compactMap{($0.object as? AnnotationEditor)?.atomTextFont})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AnnotationEditor)?.atomTextFont = newValue ?? "Helvetica"}
    }
  }
  
  public var renderTextFontFamily: String?
  {
    get
    {
      let set: Set<String> = Set(self.iRASPAObjects.compactMap({ (structure) -> String? in
        if let font: NSFont = NSFont(name: (structure.object as? AnnotationEditor)?.atomTextFont ?? "Helvetica", size: 32)
        {
          return font.familyName
        }
        return nil
      }))
      return Set(set).count == 1 ? set.first! : nil
    }
  }
  
  public var renderTextColor: NSColor?
  {
    get
    {
      let set: Set<NSColor> = Set(self.iRASPAObjects.compactMap{($0.object as? AnnotationEditor)?.atomTextColor})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AnnotationEditor)?.atomTextColor = newValue ?? NSColor.black}
    }
  }
  
  public var renderTextScaling: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AnnotationEditor)?.atomTextScaling})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AnnotationEditor)?.atomTextScaling = newValue ?? 1.0}
    }
  }
  
  public var renderTextOffsetX: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AnnotationEditor)?.atomTextOffset.x})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AnnotationEditor)?.atomTextOffset.x = newValue ?? 0.0}
    }
  }
  
  public var renderTextOffsetY: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AnnotationEditor)?.atomTextOffset.y})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AnnotationEditor)?.atomTextOffset.y = newValue ?? 0.0}
    }
  }
  
  public var renderTextOffsetZ: Double?
  {
    get
    {
      let set: Set<Double> = Set(self.iRASPAObjects.compactMap{($0.object as? AnnotationEditor)?.atomTextOffset.z})
      return Set(set).count == 1 ? set.first! : nil
    }
    set(newValue)
    {
      self.iRASPAObjects.forEach{($0.object as? AnnotationEditor)?.atomTextOffset.z = newValue ?? 0.0}
    }
  }
}
