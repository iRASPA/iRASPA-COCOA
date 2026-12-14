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
//

import Cocoa
import simd
import LogViewKit
import SymmetryKit
import RenderKit
import iRASPAKit
import MathKit
import Dispatch


class StructureCameraDetailViewController: NSViewController, NSOutlineViewDelegate, WindowControllerConsumer, ProjectConsumer, Reloadable
{
  weak var windowController: iRASPAWindowController?
  
  @IBOutlet private weak var cameraOutlineView: NSStaticViewBasedOutlineView?
  
  var heights: [String : CGFloat] = [:]
  private var rowHeightCacheWidth: CGFloat = 0
  private weak var observedRenderView: NSView? = nil
  private var cameraSliderDragStart: CameraStateSnapshot? = nil
  private var lightingSliderDragStart: LightingStateSnapshot? = nil
  private var backgroundSliderDragStart: BackgroundStateSnapshot? = nil
  
  let cameraOrientationCell: OutlineViewItem = OutlineViewItem("CameraOrientationCell")
  let cameraRotationCell: OutlineViewItem = OutlineViewItem("CameraRotationCell")
  let cameraViewMatrixCell: OutlineViewItem = OutlineViewItem("CameraViewMatrixCell")
  let cameraVirtualPositionCell: OutlineViewItem = OutlineViewItem("CameraVirtualPositionCell")
  
  let cameraSelectionCell: OutlineViewItem = OutlineViewItem("CameraSelectionCell")
  
  let cameraAxesCell: OutlineViewItem = OutlineViewItem("CameraAxesCell")
  let cameraAxesBackgroundCell: OutlineViewItem = OutlineViewItem("CameraAxesBackgroundCell")
  let cameraAxesTextCell: OutlineViewItem = OutlineViewItem("CameraAxesTextCell")
  
  let cameraLightStyleCell: OutlineViewItem = OutlineViewItem("CameraLightStyleCell")

  /// One cell per light, in the order of `RKRenderLight.Role`. The control tags within a cell are offset
  /// by a hundred times the light index, so a handler can recover which light it belongs to.
  let cameraLightCells: [OutlineViewItem] = (1...RKLightUniforms.numberOfLights).map { OutlineViewItem("CameraLight\($0)Cell") }

  /// Holds the occlusion strength, which grades the whole scene rather than belonging to one light.
  let cameraLightsCell: OutlineViewItem = OutlineViewItem("CameraLightsCell")

  /// Depth cues drawn over the finished image. Kept beside occlusion, the two being the pair of cues
  /// the Fancy styles are built on.
  
  let cameraRaytracingCell: OutlineViewItem = OutlineViewItem("CameraRaytracingCell")

  let cameraPictureRayTracingCell: OutlineViewItem = OutlineViewItem("CameraPictureRayTracingCell")
  let cameraPictureCell: OutlineViewItem = OutlineViewItem("CameraPictureCell")
  let cameraPictureDimensionsCell: OutlineViewItem = OutlineViewItem("CameraPictureDimensionsCell")
  
  let cameraMovieCell: OutlineViewItem = OutlineViewItem("CameraMovieCell")
  let cameraMoviePlaybackCell: OutlineViewItem = OutlineViewItem("CameraMoviePlaybackCell")
  let cameraBackgroundCell: OutlineViewItem = OutlineViewItem("CameraBackgroundCell")
  private weak var moviePlayerPanelView: MoviePlayerPanel? = nil

  
  var movieTimer: DispatchSourceTimer? = nil
  
  // MARK: protocol ProjectConsumer
  // =====================================================================
  
  weak var proxyProject: ProjectTreeNode?
  {
    didSet
    {
      self.stopMovieTimer()
      self.cameraSliderDragStart = nil
      self.lightingSliderDragStart = nil
      self.backgroundSliderDragStart = nil
      if let project: ProjectStructureNode = proxyProject?.representedObject.loadedProjectStructureNode
      {
        self.representedObject = project
        self.reloadData()
      }
      else
      {
        self.representedObject = nil
        self.reloadData()
      }
    }
  }

  deinit
  {
    self.stopMovieTimer()
    NotificationCenter.default.removeObserver(self)
  }
  
  // ViewDidLoad: bounds are not yet set (do not do geometry-related etup here)
  override func viewDidLoad()
  {
    super.viewDidLoad()
    
    // check that it works with strong-references off (for compatibility with 'El Capitan')
    self.cameraOutlineView?.stronglyReferencesItems = false
    
    // add viewMaxXMargin: necessary to avoid LAYOUT_CONSTRAINTS_NOT_SATISFIABLE during swiping
    self.view.autoresizingMask = [.height, .width, .maxXMargin]
    
    let cameraItem: OutlineViewItem = OutlineViewItem(title: "CameraGroup", children: [cameraOrientationCell, cameraRotationCell, cameraViewMatrixCell, cameraVirtualPositionCell])
    let cameraSelectionItem: OutlineViewItem = OutlineViewItem(title: "CameraSelectionGroup", children: [cameraSelectionCell])
    let cameraAxesItem: OutlineViewItem = OutlineViewItem(title: "CameraAxesGroup", children: [cameraAxesCell, cameraAxesBackgroundCell, cameraAxesTextCell])
    let cameraLightsItem: OutlineViewItem = OutlineViewItem(title: "CameraLightsGroup", children: [cameraLightStyleCell, cameraLightsCell] + cameraLightCells)
    let cameraRaytracingItem: OutlineViewItem = OutlineViewItem(title: "CameraRaytracingGroup", children: [cameraRaytracingCell])
    let cameraPictureItem: OutlineViewItem = OutlineViewItem(title: "CameraPictureGroup", children: [cameraPictureRayTracingCell, cameraPictureCell, cameraPictureDimensionsCell, cameraMovieCell, cameraMoviePlaybackCell])
    let cameraBackgroundItem: OutlineViewItem = OutlineViewItem(title: "CameraBackgroundGroup",children: [cameraBackgroundCell])

    self.cameraOutlineView?.items = [cameraItem, cameraSelectionItem, cameraAxesItem, cameraLightsItem, cameraRaytracingItem, cameraPictureItem, cameraBackgroundItem]
  }
  
  override func viewWillAppear()
  {
    self.cameraOutlineView?.needsLayout = true
    self.refreshCameraRowHeightsIfNeeded()
    super.viewWillAppear()
    self.cameraOutlineView?.reloadData()
  }
  
  override func viewDidAppear()
  {
    super.viewDidAppear()

    if let renderView: NSView = self.windowController?.detailTabViewController?.renderViewController?.view
    {
      renderView.postsFrameChangedNotifications = true
      renderView.postsBoundsChangedNotifications = true
      self.observedRenderView = renderView
      NotificationCenter.default.addObserver(self, selector: #selector(StructureCameraDetailViewController.updateAspectRatioView), name: NSView.frameDidChangeNotification, object: renderView)
      NotificationCenter.default.addObserver(self, selector: #selector(StructureCameraDetailViewController.updateAspectRatioView), name: NSView.boundsDidChangeNotification, object: renderView)
    }
    
    // update the camera view-matrix data in the Camera-views when the camera direction or distance changes
    NotificationCenter.default.addObserver(self, selector: #selector(StructureCameraDetailViewController.updateCameraViews), name: NSNotification.Name(rawValue: CameraNotificationStrings.didChangeNotification), object: windowController)
    
    // update the camera Projection Camera-views when the camera direction or distance changes
    NotificationCenter.default.addObserver(self, selector: #selector(StructureCameraDetailViewController.updateCameraOrientationView), name: NSNotification.Name(rawValue: CameraNotificationStrings.projectionDidChangeNotification), object: windowController)
  }
  
  // the windowController still exists when the view is there
  override func viewWillDisappear()
  {
    super.viewWillDisappear()
    self.stopMovieTimer()
    self.windowController?.detailTabViewController?.renderViewController?.stopMoviePlayback(syncUI: true)

    if let renderView = self.observedRenderView
    {
      NotificationCenter.default.removeObserver(self, name: NSView.frameDidChangeNotification, object: renderView)
      NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: renderView)
      self.observedRenderView = nil
    }

    NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: CameraNotificationStrings.didChangeNotification), object: windowController)
    
    NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: CameraNotificationStrings.projectionDidChangeNotification), object: windowController)
  }
  
  func reloadData()
  {
    refreshCameraRowHeightsIfNeeded()
    self.cameraOutlineView?.reloadData()
  }
  
  private func cameraRowHeightIdentifiers() -> [String]
  {
    return (self.cameraOutlineView?.items ?? []).flatMap { $0.allTitles }
  }
  
  private func refreshCameraRowHeightsIfNeeded()
  {
    guard let outlineView = self.cameraOutlineView else { return }
    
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
    
    for identifier in cameraRowHeightIdentifiers() where heights[identifier] == nil
    {
      if identifier == MoviePlayerTableCellView.cellIdentifier.rawValue
      {
        heights[identifier] = MoviePlayerPanel.inspectorHeight
      }
      else
      {
        heights[identifier] = outlineView.measuredPrototypeRowHeight(identifier: identifier, owner: self, width: width)
      }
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

    if title == MoviePlayerTableCellView.cellIdentifier.rawValue
    {
      return MoviePlayerPanel.inspectorHeight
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
  
  func getSubviewsOfView(_ v:NSView) -> [NSView]
  {
    var circleArray = [NSView]()
    
    for subview in v.subviews
    {
      circleArray += getSubviewsOfView(subview)
      
      circleArray.append(subview)
    }
    
    return circleArray
  }
  
  func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView?
  {
    if let string: String = (item as? OutlineViewItem)?.title,
       string == MoviePlayerTableCellView.cellIdentifier.rawValue
    {
      let cellView: MoviePlayerTableCellView = (outlineView.makeView(withIdentifier: MoviePlayerTableCellView.cellIdentifier, owner: self) as? MoviePlayerTableCellView) ?? MoviePlayerTableCellView(frame: .zero)
      let renderVC: RenderTabViewController? = self.windowController?.detailTabViewController?.renderViewController
      cellView.playerPanel.delegate = renderVC
      self.moviePlayerPanelView = cellView.playerPanel
      if let project: ProjectStructureNode = self.representedObject as? ProjectStructureNode
      {
        cellView.playerPanel.update(
          frameIndex: project.sceneList.currentMovieFrameIndex,
          frameCount: project.sceneList.totalMovieFrameCount,
          direction: renderVC?.moviePlaybackDirection ?? .paused,
          mode: renderVC?.moviePlaybackMode ?? .loop,
          fps: project.numberOfFramesPerSecond
        )
      }
      else
      {
        cellView.playerPanel.update(frameIndex: 0, frameCount: 0, direction: .paused, mode: .loop, fps: 30)
      }
      return cellView
    }
    if let string: String = (item as? OutlineViewItem)?.title,
      let view: NSTableCellView = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: string), owner: self) as? NSTableCellView
    {
      setPropertiesCameraTableCells(on: view, identifier: string)
      setPropertiesSelectionTableCells(on: view, identifier: string)
      setPropertiesAxesTableCells(on: view, identifier: string)
      setPropertiesLightsTableCells(on: view, identifier: string)
      setPropertiesRaytracingTableCells(on: view, identifier: string)
      setPropertiesExportMediaTableCells(on: view, identifier: string)
      setPropertiesBackgroundTableCells(on: view, identifier: string)
      
      return view
    }
    return nil
  }
  
  func setPropertiesCameraTableCells(on view: NSTableCellView, identifier: String)
  {
    switch(identifier)
    {
    case "CameraOrientationCell":
      if let textFieldResetPercentage: NSTextField = view.viewWithTag(1) as? NSTextField
      {
        textFieldResetPercentage.isEnabled = false
        if let camera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
        {
          textFieldResetPercentage.isEnabled = true
          textFieldResetPercentage.doubleValue = camera.resetPercentage
        }
      }
      
      if let buttonMinusX: NSButton = view.viewWithTag(2) as? NSButton,
         let buttonMinusY: NSButton = view.viewWithTag(3) as? NSButton,
         let buttonMinusZ: NSButton = view.viewWithTag(4) as? NSButton,
         let buttonPlusX: NSButton = view.viewWithTag(5) as? NSButton,
         let buttonPlusY: NSButton = view.viewWithTag(6) as? NSButton,
         let buttonPlusZ: NSButton = view.viewWithTag(7) as? NSButton
      {
        buttonMinusX.isEnabled = false
        buttonMinusY.isEnabled = false
        buttonMinusZ.isEnabled = false
        buttonPlusX.isEnabled = false
        buttonPlusY.isEnabled = false
        buttonPlusZ.isEnabled = false
        if let camera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
        {
          buttonMinusX.isEnabled = true
          buttonMinusY.isEnabled = true
          buttonMinusZ.isEnabled = true
          buttonPlusX.isEnabled = true
          buttonPlusY.isEnabled = true
          buttonPlusZ.isEnabled = true
          switch(camera.resetDirectionType)
          {
          case RKCamera.ResetDirectionType.minus_X:
            buttonMinusX.state = NSControl.StateValue.on
          case RKCamera.ResetDirectionType.minus_Y:
            buttonMinusY.state = NSControl.StateValue.on
          case RKCamera.ResetDirectionType.minus_Z:
            buttonMinusZ.state = NSControl.StateValue.on
          case RKCamera.ResetDirectionType.plus_X:
            buttonPlusX.state = NSControl.StateValue.on
          case RKCamera.ResetDirectionType.plus_Y:
            buttonPlusY.state = NSControl.StateValue.on
          case RKCamera.ResetDirectionType.plus_Z:
            buttonPlusZ.state = NSControl.StateValue.on
          }
        }
      }
      
     
      
      if let buttonPerspective: NSButton = view.viewWithTag(9) as? NSButton,
         let buttonOrthogonal: NSButton = view.viewWithTag(10) as? NSButton
      {
        buttonPerspective.isEnabled = false
        buttonOrthogonal.isEnabled = false
        if let camera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
        {
          buttonPerspective.isEnabled = true
          buttonOrthogonal.isEnabled = true
          switch(camera.frustrumType)
          {
          case RKCamera.FrustrumType.perspective:
            buttonPerspective.state = NSControl.StateValue.on
          case RKCamera.FrustrumType.orthographic:
            buttonOrthogonal.state = NSControl.StateValue.on
          }
        }
      }
      
      if let textFieldFieldOfField: NSTextField = view.viewWithTag(11) as? NSTextField
      {
        textFieldFieldOfField.isEnabled = false
        if let camera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
        {
          textFieldFieldOfField.isEnabled = true
          textFieldFieldOfField.doubleValue = camera.angleOfView * 180.0 / Double.pi
        }
      }
      
      if let textFieldCenterOfSceneX: NSTextField = view.viewWithTag(13) as? NSTextField,
         let textFieldCenterOfSceneY: NSTextField = view.viewWithTag(14) as? NSTextField,
         let textFieldCenterOfSceneZ: NSTextField = view.viewWithTag(15) as? NSTextField
      {
        textFieldCenterOfSceneX.isEnabled = false
        textFieldCenterOfSceneY.isEnabled = false
        textFieldCenterOfSceneZ.isEnabled = false
        if let camera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
        {
          textFieldCenterOfSceneX.isEnabled = true
          textFieldCenterOfSceneY.isEnabled = true
          textFieldCenterOfSceneZ.isEnabled = true
          textFieldCenterOfSceneX.doubleValue = camera.centerOfScene.x
          textFieldCenterOfSceneY.doubleValue = camera.centerOfScene.y
          textFieldCenterOfSceneZ.doubleValue = camera.centerOfScene.z
        }
      }
    case "CameraRotationCell":
      if let textFieldRotationDelta: NSTextField = view.viewWithTag(1) as? NSTextField,
         let textFieldYawPlusX: NSButton = view.viewWithTag(2) as? NSButton,
         let textFieldYawPlusY: NSButton = view.viewWithTag(3) as? NSButton,
         let textFieldYawPlusZ: NSButton = view.viewWithTag(4) as? NSButton,
         let textFieldYawMinusX: NSButton = view.viewWithTag(5) as? NSButton,
         let textFieldYawMinusY: NSButton = view.viewWithTag(6) as? NSButton,
         let textFieldYawMinusZ: NSButton = view.viewWithTag(7) as? NSButton
      {
        textFieldRotationDelta.isEnabled = false
        textFieldYawPlusX.isEnabled = false
        textFieldYawPlusY.isEnabled = false
        textFieldYawPlusZ.isEnabled = false
        textFieldYawMinusX.isEnabled = false
        textFieldYawMinusY.isEnabled = false
        textFieldYawMinusZ.isEnabled = false
        if let rotationDelta: Double = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera?.rotationDelta
        {
          textFieldRotationDelta.isEnabled = true
          textFieldYawPlusX.isEnabled = true
          textFieldYawPlusY.isEnabled = true
          textFieldYawPlusZ.isEnabled = true
          textFieldYawMinusX.isEnabled = true
          textFieldYawMinusY.isEnabled = true
          textFieldYawMinusZ.isEnabled = true
          
          let formatter = MeasurementFormatter()
          formatter.unitStyle = .short
          formatter.unitOptions = .providedUnit
          let minusString = formatter.string(from: Measurement(value: -rotationDelta, unit: UnitAngle.degrees))
          let plusString = formatter.string(from: Measurement(value: rotationDelta, unit: UnitAngle.degrees))

          textFieldRotationDelta.doubleValue =  rotationDelta
          textFieldYawPlusX.title =  String.localizedStringWithFormat(NSLocalizedString("Rotate (%@)", comment: ""), plusString)
          textFieldYawPlusY.title =  String.localizedStringWithFormat(NSLocalizedString("Rotate (%@)", comment: ""), plusString)
          textFieldYawPlusZ.title =  String.localizedStringWithFormat(NSLocalizedString("Rotate (%@)", comment: ""), plusString)
          textFieldYawMinusX.title =  String.localizedStringWithFormat(NSLocalizedString("Rotate (%@)", comment: ""), minusString)
          textFieldYawMinusY.title =  String.localizedStringWithFormat(NSLocalizedString("Rotate (%@)", comment: ""), minusString)
          textFieldYawMinusZ.title =  String.localizedStringWithFormat(NSLocalizedString("Rotate (%@)", comment: ""), minusString)
        }
      }
      
      if let textFieldEulerAngleX: NSTextField = view.viewWithTag(8) as? NSTextField,
         let textFieldEulerAngleZ: NSTextField = view.viewWithTag(9) as? NSTextField,
         let textFieldEulerAngleY: NSTextField = view.viewWithTag(10) as? NSTextField,
         let sliderEulerAngleX: NSSlider = view.viewWithTag(11) as? NSSlider,
         let sliderEulerAngleZ: NSSlider = view.viewWithTag(12) as? NSSlider,
         let sliderEulerAngleY: NSSlider = view.viewWithTag(13) as? NSSlider
      {
        textFieldEulerAngleX.isEnabled = false
        sliderEulerAngleX.isEnabled = false
        textFieldEulerAngleZ.isEnabled = false
        sliderEulerAngleZ.isEnabled = false
        textFieldEulerAngleY.isEnabled = false
        sliderEulerAngleY.isEnabled = false
        if let EulerAngles: SIMD3<Double> = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera?.EulerAngles
        {
          textFieldEulerAngleX.isEnabled = true
          sliderEulerAngleX.isEnabled = true
          textFieldEulerAngleZ.isEnabled = true
          sliderEulerAngleZ.isEnabled = true
          textFieldEulerAngleY.isEnabled = true
          sliderEulerAngleY.isEnabled = true
          textFieldEulerAngleX.doubleValue =  EulerAngles.x * 180.0/Double.pi
          sliderEulerAngleX.doubleValue = (EulerAngles.x * 180.0/Double.pi)
          textFieldEulerAngleZ.doubleValue =  EulerAngles.z * 180.0/Double.pi
          sliderEulerAngleZ.doubleValue = EulerAngles.z * 180.0/Double.pi
          textFieldEulerAngleY.doubleValue =  EulerAngles.y * 180.0/Double.pi
          sliderEulerAngleY.doubleValue = EulerAngles.y * 180.0/Double.pi
        }
      }
    case "CameraViewMatrixCell":
      if let fieldM11: NSTextField = view.viewWithTag(1) as? NSTextField,
         let fieldM21: NSTextField = view.viewWithTag(2) as? NSTextField,
         let fieldM31: NSTextField = view.viewWithTag(3) as? NSTextField,
         let fieldM41: NSTextField = view.viewWithTag(4) as? NSTextField,
         let fieldM12: NSTextField = view.viewWithTag(5) as? NSTextField,
         let fieldM22: NSTextField = view.viewWithTag(6) as? NSTextField,
         let fieldM32: NSTextField = view.viewWithTag(7) as? NSTextField,
         let fieldM42: NSTextField = view.viewWithTag(8) as? NSTextField,
         let fieldM13: NSTextField = view.viewWithTag(9) as? NSTextField,
         let fieldM23: NSTextField = view.viewWithTag(10) as? NSTextField,
         let fieldM33: NSTextField = view.viewWithTag(11) as? NSTextField,
         let fieldM43: NSTextField = view.viewWithTag(12) as? NSTextField,
         let fieldM14: NSTextField = view.viewWithTag(13) as? NSTextField,
         let fieldM24: NSTextField = view.viewWithTag(14) as? NSTextField,
         let fieldM34: NSTextField = view.viewWithTag(15) as? NSTextField,
         let fieldM44: NSTextField = view.viewWithTag(16) as? NSTextField
      {
        fieldM11.isEnabled = false
        fieldM21.isEnabled = false
        fieldM31.isEnabled = false
        fieldM41.isEnabled = false
        
        fieldM12.isEnabled = false
        fieldM22.isEnabled = false
        fieldM32.isEnabled = false
        fieldM42.isEnabled = false
        
        fieldM13.isEnabled = false
        fieldM23.isEnabled = false
        fieldM33.isEnabled = false
        fieldM43.isEnabled = false
        
        fieldM14.isEnabled = false
        fieldM24.isEnabled = false
        fieldM34.isEnabled = false
        fieldM44.isEnabled = false
        if let viewMatrix: double4x4 = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera?.modelViewMatrix
        {
          fieldM11.isEnabled = true
          fieldM21.isEnabled = true
          fieldM31.isEnabled = true
          fieldM41.isEnabled = true
          
          fieldM12.isEnabled = true
          fieldM22.isEnabled = true
          fieldM32.isEnabled = true
          fieldM42.isEnabled = true
          
          fieldM13.isEnabled = true
          fieldM23.isEnabled = true
          fieldM33.isEnabled = true
          fieldM43.isEnabled = true
          
          fieldM14.isEnabled = true
          fieldM24.isEnabled = true
          fieldM34.isEnabled = true
          fieldM44.isEnabled = true
          
          fieldM11.doubleValue = viewMatrix[0][0]
          fieldM21.doubleValue = viewMatrix[0][1]
          fieldM31.doubleValue = viewMatrix[0][2]
          fieldM41.doubleValue = viewMatrix[0][3]
          
          fieldM12.doubleValue = viewMatrix[1][0]
          fieldM22.doubleValue = viewMatrix[1][1]
          fieldM32.doubleValue = viewMatrix[1][2]
          fieldM42.doubleValue = viewMatrix[1][3]
          
          fieldM13.doubleValue = viewMatrix[2][0]
          fieldM23.doubleValue = viewMatrix[2][1]
          fieldM33.doubleValue = viewMatrix[2][2]
          fieldM43.doubleValue = viewMatrix[2][3]
          
          fieldM14.doubleValue = viewMatrix[3][0]
          fieldM24.doubleValue = viewMatrix[3][1]
          fieldM34.doubleValue = viewMatrix[3][2]
          fieldM44.doubleValue = viewMatrix[3][3]
        }
      }
    case "CameraVirtualPositionCell":
      if let textFieldCameraPositionX: NSTextField = view.viewWithTag(1) as? NSTextField,
         let textFieldCameraPositionY: NSTextField = view.viewWithTag(2) as? NSTextField,
         let textFieldCameraPositionZ: NSTextField = view.viewWithTag(3) as? NSTextField,
         let textFieldCameraDistance: NSTextField = view.viewWithTag(4) as? NSTextField
      {
        if let position: SIMD3<Double> = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera?.position
        {
          textFieldCameraPositionX.isEnabled = true
          textFieldCameraPositionY.isEnabled = true
          textFieldCameraPositionZ.isEnabled = true
          textFieldCameraDistance.isEnabled = true
          textFieldCameraPositionX.doubleValue = position.x
          textFieldCameraPositionY.doubleValue = position.y
          textFieldCameraPositionZ.doubleValue = position.z
          textFieldCameraDistance.doubleValue = length(position)
        }
        else
        {
          textFieldCameraPositionX.isEnabled = false
          textFieldCameraPositionY.isEnabled = false
          textFieldCameraPositionZ.isEnabled = false
          textFieldCameraDistance.isEnabled = false
          textFieldCameraPositionX.stringValue = ""
          textFieldCameraPositionY.stringValue = ""
          textFieldCameraPositionZ.stringValue = ""
          textFieldCameraDistance.stringValue = ""
        }
      }
    default:
      break
    }
  }
  
  func setPropertiesSelectionTableCells(on view: NSTableCellView, identifier: String)
  {
    switch(identifier)
    {
    case "CameraSelectionCell":
      // Overall bloom level
      if let textFieldAtomSelectionIntensityLevel: NSTextField = view.viewWithTag(1) as? NSTextField
      {
        textFieldAtomSelectionIntensityLevel.isEditable = false
        if let camera: RKCamera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
        {
          textFieldAtomSelectionIntensityLevel.isEditable = true
          textFieldAtomSelectionIntensityLevel.doubleValue = camera.bloomLevel
        }
      }
      if let sliderAtomSelectionIntensityLevel: NSSlider = view.viewWithTag(2) as? NSSlider
      {
        sliderAtomSelectionIntensityLevel.isEnabled = false
        sliderAtomSelectionIntensityLevel.minValue = 0.0
        sliderAtomSelectionIntensityLevel.maxValue = 2.0
        if let camera: RKCamera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
        {
          sliderAtomSelectionIntensityLevel.isEnabled = true
          sliderAtomSelectionIntensityLevel.doubleValue = camera.bloomLevel
        }
      }
    default:
      break
    }
  }
  
  func setPropertiesAxesTableCells(on view: NSTableCellView, identifier: String)
  {
    switch(identifier)
    {
      case "CameraAxesCell":
        if let popUpbuttonPositionType: NSPopUpButton = view.viewWithTag(1) as? NSPopUpButton
        {
          popUpbuttonPositionType.isEnabled = false
          if let project = representedObject as? ProjectStructureNode
          {
            popUpbuttonPositionType.isEnabled = true
            popUpbuttonPositionType.selectItem(at: project.renderAxes.position.rawValue)
          }
        }
        
        if let popUpbuttonStyleType: NSPopUpButton = view.viewWithTag(2) as? NSPopUpButton
        {
          popUpbuttonStyleType.isEnabled = false
          if let project = representedObject as? ProjectStructureNode
          {
            popUpbuttonStyleType.isEnabled = true
            popUpbuttonStyleType.selectItem(at: project.renderAxes.style.rawValue)
          }
        }
        
        if let textFieldAxesSize: NSTextField = view.viewWithTag(3) as? NSTextField
        {
          textFieldAxesSize.isEnabled = false
          if let project = representedObject as? ProjectStructureNode
          {
            textFieldAxesSize.isEnabled = true
            textFieldAxesSize.doubleValue = 100.0 * project.renderAxes.sizeScreenFraction
          }
        }
        
        if let textFieldAxesBorderOffset: NSTextField = view.viewWithTag(4) as? NSTextField
        {
          textFieldAxesBorderOffset.isEnabled = false
          if let project = representedObject as? ProjectStructureNode
          {
            textFieldAxesBorderOffset.isEnabled = true
            textFieldAxesBorderOffset.doubleValue = 100.0 * project.renderAxes.borderOffsetScreenFraction
          }
        }
    case "CameraAxesBackgroundCell":
      if let popupBackgroundType: NSPopUpButton = view.viewWithTag(1) as? NSPopUpButton,
         let colorWellBackground: NSColorWell = view.viewWithTag(2) as? NSColorWell,
         let textFieldAdditionalSize: NSTextField = view.viewWithTag(3) as? NSTextField
      {
        popupBackgroundType.isEnabled = false
        colorWellBackground.isEnabled = false
        textFieldAdditionalSize.isEnabled = false
        if let project = representedObject as? ProjectStructureNode
        {
          popupBackgroundType.isEnabled = true
          colorWellBackground.isEnabled = true
          textFieldAdditionalSize.isEnabled = true
          popupBackgroundType.selectItem(at: project.renderAxes.axesBackgroundStyle.rawValue)
          colorWellBackground.color = project.renderAxes.axesBackgroundColor
          textFieldAdditionalSize.doubleValue = project.renderAxes.axesBackgroundAdditionalSize
        }
      }
    case "CameraAxesTextCell":
      if let textFieldScaleX: NSTextField = view.viewWithTag(1) as? NSTextField,
         let textFieldScaleY: NSTextField = view.viewWithTag(2) as? NSTextField,
         let textFieldScaleZ: NSTextField = view.viewWithTag(3) as? NSTextField
      {
        textFieldScaleX.isEnabled = false
        textFieldScaleY.isEnabled = false
        textFieldScaleZ.isEnabled = false
        if let project = representedObject as? ProjectStructureNode
        {
          textFieldScaleX.isEnabled = true
          textFieldScaleY.isEnabled = true
          textFieldScaleZ.isEnabled = true
          textFieldScaleX.doubleValue = project.renderAxes.textScale.x
          textFieldScaleY.doubleValue = project.renderAxes.textScale.y
          textFieldScaleZ.doubleValue = project.renderAxes.textScale.z
        }
      }
      if let textFieldOffsetX: NSTextField = view.viewWithTag(4) as? NSTextField,
         let textFieldOffsetY: NSTextField = view.viewWithTag(5) as? NSTextField,
         let textFieldOffsetZ: NSTextField = view.viewWithTag(6) as? NSTextField,
         let colorWell: NSColorWell = view.viewWithTag(7) as? NSColorWell
      {
        textFieldOffsetX.isEnabled = false
        textFieldOffsetY.isEnabled = false
        textFieldOffsetZ.isEnabled = false
        colorWell.isEnabled = false
        if let project = representedObject as? ProjectStructureNode
        {
          textFieldOffsetX.isEnabled = true
          textFieldOffsetY.isEnabled = true
          textFieldOffsetZ.isEnabled = true
          colorWell.isEnabled = true
          textFieldOffsetX.doubleValue = project.renderAxes.textDisplacementX.x
          textFieldOffsetY.doubleValue = project.renderAxes.textDisplacementX.y
          textFieldOffsetZ.doubleValue = project.renderAxes.textDisplacementX.z
          colorWell.color = project.renderAxes.textColorX
        }
      }
      if let textFieldOffsetX: NSTextField = view.viewWithTag(8) as? NSTextField,
         let textFieldOffsetY: NSTextField = view.viewWithTag(9) as? NSTextField,
         let textFieldOffsetZ: NSTextField = view.viewWithTag(10) as? NSTextField,
         let colorWell: NSColorWell = view.viewWithTag(11) as? NSColorWell
      {
        textFieldOffsetX.isEnabled = false
        textFieldOffsetY.isEnabled = false
        textFieldOffsetZ.isEnabled = false
        colorWell.isEnabled = false
        if let project = representedObject as? ProjectStructureNode
        {
          textFieldOffsetX.isEnabled = true
          textFieldOffsetY.isEnabled = true
          textFieldOffsetZ.isEnabled = true
          colorWell.isEnabled = true
          textFieldOffsetX.doubleValue = project.renderAxes.textDisplacementY.x
          textFieldOffsetY.doubleValue = project.renderAxes.textDisplacementY.y
          textFieldOffsetZ.doubleValue = project.renderAxes.textDisplacementY.z
          colorWell.color = project.renderAxes.textColorY
        }
      }
      if let textFieldOffsetX: NSTextField = view.viewWithTag(12) as? NSTextField,
         let textFieldOffsetY: NSTextField = view.viewWithTag(13) as? NSTextField,
         let textFieldOffsetZ: NSTextField = view.viewWithTag(14) as? NSTextField,
         let colorWell: NSColorWell = view.viewWithTag(15) as? NSColorWell
      {
        textFieldOffsetX.isEnabled = false
        textFieldOffsetY.isEnabled = false
        textFieldOffsetZ.isEnabled = false
        colorWell.isEnabled = false
        if let project = representedObject as? ProjectStructureNode
        {
          textFieldOffsetX.isEnabled = true
          textFieldOffsetY.isEnabled = true
          textFieldOffsetZ.isEnabled = true
          colorWell.isEnabled = true
          textFieldOffsetX.doubleValue = project.renderAxes.textDisplacementZ.x
          textFieldOffsetY.doubleValue = project.renderAxes.textDisplacementZ.y
          textFieldOffsetZ.doubleValue = project.renderAxes.textDisplacementZ.z
          colorWell.color = project.renderAxes.textColorZ
        }
      }
      break
      default:
        break
    }
  }
  
  func setPropertiesLightsTableCells(on view: NSTableCellView, identifier: String)
  {
    if identifier == "CameraLightStyleCell"
    {
      if let popUpButton: NSPopUpButton = view.viewWithTag(1) as? NSPopUpButton
      {
        let project: ProjectStructureNode? = representedObject as? ProjectStructureNode

        popUpButton.isEnabled = (project != nil)
        popUpButton.selectItem(withTitle: (project?.renderLightStyle ?? RKLightStyle.default).displayName)
        popUpButton.toolTip = "A named set of lights. The emulations follow the documented defaults of those viewers and are a starting point rather than a match. Editing any light turns this to Custom"
      }
      return
    }

    if identifier == "CameraLightsCell"
    {
      if let sceneAmbientIntensity: NSTextField = view.viewWithTag(16) as? NSTextField,
         let sliderSceneAmbientIntensity: NSSlider = view.viewWithTag(17) as? NSSlider,
         let sceneAmbientColor: NSColorWell = view.viewWithTag(18) as? NSColorWell
      {
        let project: ProjectStructureNode? = representedObject as? ProjectStructureNode

        sceneAmbientIntensity.isEnabled = (project != nil)
        sliderSceneAmbientIntensity.isEnabled = (project != nil)
        sceneAmbientColor.isEnabled = (project != nil)
        sceneAmbientIntensity.toolTip = "Light reaching the structure from the environment as a whole, which is why it is not part of any one light: switching every light off leaves this. It scales each material's own ambient, which the representation style sets, so one leaves that style as intended and less than one darkens all of them"

        sliderSceneAmbientIntensity.minValue = 0.0
        sliderSceneAmbientIntensity.maxValue = 1.0
        sceneAmbientIntensity.doubleValue = project?.renderSceneAmbientIntensity ?? 1.0
        sliderSceneAmbientIntensity.doubleValue = project?.renderSceneAmbientIntensity ?? 1.0
        sceneAmbientColor.color = project?.renderSceneAmbientColor ?? NSColor.white
      }

      if let ambientOcclusionStrength: NSTextField = view.viewWithTag(12) as? NSTextField,
         let sliderAmbientOcclusionStrength: NSSlider = view.viewWithTag(13) as? NSSlider
      {
        let project: ProjectStructureNode? = representedObject as? ProjectStructureNode

        ambientOcclusionStrength.isEnabled = (project != nil)
        sliderAmbientOcclusionStrength.isEnabled = (project != nil)
        ambientOcclusionStrength.toolTip = "How strongly occlusion darkens the direct lighting as well as the ambient light. Zero is physically correct, one matches the older Fancy look. Used by both the rasterizer and the path tracer"

        sliderAmbientOcclusionStrength.minValue = 0.0
        sliderAmbientOcclusionStrength.maxValue = 1.0
        ambientOcclusionStrength.doubleValue = project?.renderAmbientOcclusionStrength ?? 0.0
        sliderAmbientOcclusionStrength.doubleValue = project?.renderAmbientOcclusionStrength ?? 0.0
      }

      if let shadows: NSButton = view.viewWithTag(19) as? NSButton
      {
        let project: ProjectStructureNode? = representedObject as? ProjectStructureNode
        let supported: Bool = MTLCreateSystemDefaultDevice().map{MetalPathTracerShader.isSupported(device: $0)} ?? false

        shadows.isEnabled = (project != nil) && supported
        shadows.state = (project?.renderShadows ?? false) ? NSControl.StateValue.on : NSControl.StateValue.off
        shadows.toolTip = supported
            ? "Darkens the surfaces a light cannot reach, by tracing the scene the way ray tracing does. A light sitting on the camera casts no shadow, so this only shows with a style whose lights are off to one side. Pictures and movies follow this; whether the render view does is set under Raytracing/Shadows"
            : "This graphics card cannot trace rays, so shadows are unavailable"
      }
      return
    }

    if let lightIndex: Int = self.cameraLightCells.firstIndex(where: { $0.title == identifier })
    {
      self.setPropertiesLightCell(on: view, lightIndex: lightIndex)
    }
  }

  private func setPropertiesLightCell(on view: NSTableCellView, lightIndex: Int)
  {
    let project: ProjectStructureNode? = representedObject as? ProjectStructureNode
    let light: RKRenderLight? = (project != nil && lightIndex < project!.renderLights.count) ? project!.renderLights[lightIndex] : nil

    // everything but the checkbox is pointless while the light is off, so it follows the checkbox
    let base: Int = lightIndex * 100
    let isOn: Bool = light?.isEnabled ?? false

    if let checkbox: NSButton = view.viewWithTag(base + 14) as? NSButton
    {
      checkbox.isEnabled = (light != nil)
      checkbox.state = isOn ? NSControl.StateValue.on : NSControl.StateValue.off
      checkbox.toolTip = lightIndex == 0
          ? "On the view axis, and the only light on by default. Switching it off leaves the scene lit by whichever other lights are on"
          : "Placed for its photographic role, relative to the camera rather than to the structure"
    }

    if let popUpButton: NSPopUpButton = view.viewWithTag(base + 15) as? NSPopUpButton
    {
      popUpButton.isEnabled = isOn
      popUpButton.selectItem(at: light?.type.rawValue ?? 0)
      popUpButton.toolTip = "Directional lights are placed by direction and do not fall off with distance. Point and spot lights are placed by position"
    }

    // diffuse and specular each pair an intensity field and slider with a colour well. Ambient is absent
    // because it belongs to the scene, and is edited once in the cell above rather than per light
    let terms: [(field: Int, slider: Int, color: Int, intensity: Double?, color2: NSColor?)] =
        [(base + 4, base + 5, base + 6, light?.diffuseIntensity, light?.diffuse),
         (base + 7, base + 8, base + 9, light?.specularIntensity, light?.specular)]

    for term in terms
    {
      if let field: NSTextField = view.viewWithTag(term.field) as? NSTextField
      {
        field.isEnabled = isOn
        field.doubleValue = term.intensity ?? 0.0
      }
      if let slider: NSSlider = view.viewWithTag(term.slider) as? NSSlider
      {
        slider.isEnabled = isOn
        slider.minValue = 0.0
        slider.maxValue = 1.0
        slider.doubleValue = term.intensity ?? 0.0
      }
      if let colorWell: NSColorWell = view.viewWithTag(term.color) as? NSColorWell
      {
        colorWell.isEnabled = isOn
        colorWell.color = term.color2 ?? NSColor.white
      }
    }

    if let shininess: NSTextField = view.viewWithTag(base + 10) as? NSTextField
    {
      shininess.isEnabled = isOn
      shininess.doubleValue = light?.shininess ?? 0.0
    }
    if let sliderShininess: NSSlider = view.viewWithTag(base + 11) as? NSSlider
    {
      sliderShininess.isEnabled = isOn
      sliderShininess.minValue = 0.1
      sliderShininess.maxValue = 128.0
      sliderShininess.doubleValue = light?.shininess ?? 0.1
    }
  }

  func setPropertiesRaytracingTableCells(on view: NSTableCellView, identifier: String)
  {
    switch(identifier)
    {
    case "CameraRaytracingCell":
      if let checkboxRayTracing: NSButton = view.viewWithTag(20) as? NSButton,
         let textFieldSampleCount: NSTextField = view.viewWithTag(21) as? NSTextField,
         let textFieldRotatingSampleCount: NSTextField = view.viewWithTag(22) as? NSTextField,
         let textFieldMaximumBounces: NSTextField = view.viewWithTag(23) as? NSTextField
      {
        // these are application-wide settings rather than project properties: how many samples a
        // frame can afford says more about the machine than about the structure. They are still
        // meaningless without a project to render.
        let isRayTracingSupported: Bool = RKRenderSettings.isRayTracingSupported
        let hasProject: Bool = (representedObject as? ProjectStructureNode) != nil
        let isRayTracing: Bool = RKRenderSettings.shared.interactiveRenderMode == .rayTracing

        checkboxRayTracing.isEnabled = hasProject && isRayTracingSupported
        checkboxRayTracing.state = isRayTracing ? NSControl.StateValue.on : NSControl.StateValue.off
        checkboxRayTracing.toolTip = isRayTracingSupported
            ? "Draw the render view with the path tracer instead of the rasterizer"
            : "This GPU does not support ray tracing"

        let enabled: Bool = checkboxRayTracing.isEnabled && isRayTracing

        textFieldSampleCount.isEnabled = enabled
        textFieldSampleCount.integerValue = RKRenderSettings.shared.interactiveSampleCount
        textFieldSampleCount.toolTip = "Paths traced per pixel while the camera is at rest"

        textFieldRotatingSampleCount.isEnabled = enabled
        textFieldRotatingSampleCount.integerValue = RKRenderSettings.shared.interactiveRotatingSampleCount
        textFieldRotatingSampleCount.toolTip = "Paths traced per pixel while the camera is being moved. Fewer samples mean a noisier but faster frame; the colours do not change"

        textFieldMaximumBounces.isEnabled = enabled
        textFieldMaximumBounces.integerValue = RKRenderSettings.shared.interactiveMaximumBounces
        textFieldMaximumBounces.toolTip = "How often light may bounce between surfaces, at most \(RKRenderSettings.maximumSupportedInteractiveBounces). Zero is direct lighting only"

        if let checkboxShadows: NSButton = view.viewWithTag(24) as? NSButton
        {
          // The path tracer casts its own shadow rays, so with ray-tracing on this is always on and
          // cannot be turned off. It only chooses whether the rasterizer spends a mask pass.
          if isRayTracing
          {
            checkboxShadows.isEnabled = false
            checkboxShadows.state = NSControl.StateValue.on
            checkboxShadows.toolTip = "Shadows are always included when the render view is path-traced"
          }
          else
          {
            checkboxShadows.isEnabled = hasProject && isRayTracingSupported
            checkboxShadows.state = RKRenderSettings.shared.interactiveShadows ? NSControl.StateValue.on : NSControl.StateValue.off
            checkboxShadows.toolTip = isRayTracingSupported
                ? (RKRenderSettings.tracesRaysInHardware
                    ? "Trace shadows for the render view. Pictures and movies follow the scene's own Shadows setting instead"
                    : "Trace shadows for the render view. This GPU traces rays in a shader rather than in hardware, so every frame pays for them; pictures and movies follow the scene's own Shadows setting and are unaffected")
                : "This GPU cannot trace rays, so shadows are unavailable"
          }
        }
      }
    default:
      break
    }
  }

  func setPropertiesExportMediaTableCells(on view: NSTableCellView, identifier: String)
  {
    switch(identifier)
    {
    case "CameraPictureRayTracingCell":
      if let checkboxRayTracing: NSButton = view.viewWithTag(7) as? NSButton,
         let textFieldSampleCount: NSTextField = view.viewWithTag(8) as? NSTextField,
         let textFieldMaximumBounces: NSTextField = view.viewWithTag(9) as? NSTextField
      {
        checkboxRayTracing.isEnabled = false
        textFieldSampleCount.isEnabled = false
        textFieldMaximumBounces.isEnabled = false

        // the checkbox reflects what the document asks for, which stays visible even on a machine
        // that cannot honour it; the tracer itself falls back to rasterizing
        let isRayTracingSupported: Bool = RKRenderSettings.isRayTracingSupported

        checkboxRayTracing.toolTip = isRayTracingSupported
            ? "Render exported pictures and movies with the path tracer"
            : "This GPU does not support ray tracing, so exports will be rasterized"
        textFieldSampleCount.toolTip = "Paths traced per pixel, at most \(RKRenderSettings.maximumSupportedPictureSamples). More samples mean less noise and a longer render"
        textFieldMaximumBounces.toolTip = "How often light may bounce between surfaces, at most \(RKRenderSettings.maximumSupportedPictureBounces). Zero is direct lighting only, and the image stops changing noticeably after a handful"

        if let project: ProjectStructureNode = representedObject as? ProjectStructureNode
        {
          let settings: RKPathTracerSettings = project.picturePathTracerSettings

          checkboxRayTracing.isEnabled = isRayTracingSupported
          checkboxRayTracing.state = project.renderPictureRayTracing ? NSControl.StateValue.on : NSControl.StateValue.off

          let enabled: Bool = isRayTracingSupported && project.renderPictureRayTracing
          textFieldSampleCount.isEnabled = enabled
          textFieldSampleCount.integerValue = settings.sampleCount
          textFieldMaximumBounces.isEnabled = enabled
          textFieldMaximumBounces.integerValue = settings.maximumBounces
        }
      }
    case "CameraPictureCell":
      if let popUpbuttonDPI: NSPopUpButton = view.viewWithTag(1) as? NSPopUpButton,
         let popUpbuttonPictureQuality: NSPopUpButton = view.viewWithTag(2) as? NSPopUpButton,
         let textFieldPhysicalDimensionsX: NSTextField = view.viewWithTag(3) as? NSTextField,
         let textFieldPhysicalDimensionsY: NSTextField = view.viewWithTag(4) as? NSTextField,
         let textFieldNumberOfPixelsX: NSTextField = view.viewWithTag(5) as? NSTextField,
         let textFieldNumberOfPixelsY: NSTextField = view.viewWithTag(6) as? NSTextField
      {
        popUpbuttonDPI.isEnabled = false
        textFieldPhysicalDimensionsX.isEnabled = false
        textFieldPhysicalDimensionsY.isEnabled = false
        popUpbuttonPictureQuality.isEnabled = false
        textFieldNumberOfPixelsX.isEnabled = false
        textFieldNumberOfPixelsY.isEnabled = false
        
        if let project = representedObject as? ProjectStructureNode
        {
          popUpbuttonDPI.isEnabled = true
          textFieldPhysicalDimensionsX.isEnabled = true
          textFieldPhysicalDimensionsY.isEnabled = true
          popUpbuttonPictureQuality.isEnabled = true
          textFieldNumberOfPixelsX.isEnabled = true
          textFieldNumberOfPixelsY.isEnabled = true
          
          popUpbuttonDPI.selectItem(at: project.imageDPI.rawValue)
          
          switch(project.imageUnits)
          {
          case .inch:
            textFieldPhysicalDimensionsX.doubleValue = Double(project.renderImagePhysicalSizeInInches)
          case .cm:
            textFieldPhysicalDimensionsX.doubleValue = Double(2.54 * project.renderImagePhysicalSizeInInches)
          }
          
          let aspectRatioValue: Double = self.windowController?.detailTabViewController?.renderViewController?.aspectRatioValue ?? 1.0
          
          switch(project.imageUnits)
          {
          case .inch:
            textFieldPhysicalDimensionsY.doubleValue = Double(project.renderImagePhysicalSizeInInches / aspectRatioValue)
          case .cm:
            textFieldPhysicalDimensionsY.doubleValue = Double(2.54 * project.renderImagePhysicalSizeInInches / aspectRatioValue)
          }
          
          popUpbuttonPictureQuality.selectItem(at: project.renderImageQuality.rawValue)
          
          textFieldNumberOfPixelsX.doubleValue = Double(project.renderImageNumberOfPixels)
          textFieldNumberOfPixelsY.doubleValue = rint(Double(project.renderImageNumberOfPixels) / aspectRatioValue)
          
          switch(project.imageDimensions)
          {
          case ProjectStructureNode.Dimensions.physical:
            textFieldPhysicalDimensionsX.isEnabled = true
            textFieldPhysicalDimensionsY.isEnabled = false
            textFieldNumberOfPixelsX.isEnabled = false
            textFieldNumberOfPixelsY.isEnabled = false
          case ProjectStructureNode.Dimensions.pixels:
            textFieldPhysicalDimensionsX.isEnabled = false
            textFieldPhysicalDimensionsY.isEnabled = false
            textFieldNumberOfPixelsX.isEnabled = true
            textFieldNumberOfPixelsY.isEnabled = false
          }
        }
      }
    case "CameraPictureDimensionsCell":
      if let buttonPhysical: NSButton = view.viewWithTag(1) as? NSButton,
         let buttonPixels: NSButton = view.viewWithTag(2) as? NSButton,
         let buttonUnitInch: NSButton = view.viewWithTag(3) as? NSButton,
         let buttonUnitCM: NSButton = view.viewWithTag(4) as? NSButton
      {
        buttonPhysical.isEnabled = false
        buttonPixels.isEnabled = false
        buttonUnitInch.isEnabled = false
        buttonUnitCM.isEnabled = false
        
        if let project = representedObject as? ProjectStructureNode
        {
          buttonPhysical.isEnabled = true
          buttonPixels.isEnabled = true
          buttonUnitInch.isEnabled = true
          buttonUnitCM.isEnabled = true
          
          
          switch(project.imageDimensions)
          {
          case ProjectStructureNode.Dimensions.physical:
            buttonPhysical.state = NSControl.StateValue.on
          case ProjectStructureNode.Dimensions.pixels:
            buttonPixels.state = NSControl.StateValue.on
          }
          
          switch(project.imageUnits)
          {
          case ProjectStructureNode.Units.inch:
            buttonUnitInch.state = NSControl.StateValue.on
          case ProjectStructureNode.Units.cm:
            buttonUnitCM.state = NSControl.StateValue.on
          }
        }
      }
    case "CameraMovieCell":
      if let framesPerSecondTextField: NSTextField = view.viewWithTag(1) as? NSTextField
      {
        framesPerSecondTextField.isEditable = false
        if let project = representedObject as? ProjectStructureNode
        {
          framesPerSecondTextField.isEditable = true
          framesPerSecondTextField.integerValue = project.numberOfFramesPerSecond
        }
      }
      if let popUpbuttonMovieType: NSPopUpButton = view.viewWithTag(2) as? NSPopUpButton
      {
        popUpbuttonMovieType.isEnabled = false
        if let project = representedObject as? ProjectStructureNode
        {
          popUpbuttonMovieType.isEnabled = true
          popUpbuttonMovieType.selectItem(at: project.movieType.rawValue)
        }
      }
    default:
      break
    }
  }
  
  func setPropertiesBackgroundTableCells(on view: NSTableCellView, identifier: String)
  {
    switch(identifier)
    {
    case "CameraBackgroundCell":
      if let tabView: NSTabView = getSubviewsOfView(view).filter({$0.identifier?.rawValue == "BackgroundTabView"}).first as? NSTabView,
         let buttonColor: NSButton = view.viewWithTag(1) as? NSButton,
         let buttonLinearGradient: NSButton = view.viewWithTag(2) as? NSButton,
         let buttonRadialGradient: NSButton = view.viewWithTag(3) as? NSButton,
         let buttonImage: NSButton = view.viewWithTag(4) as? NSButton
      {
        let hasProject: Bool = (representedObject as? ProjectStructureNode) != nil
        buttonColor.isEnabled = hasProject
        buttonLinearGradient.isEnabled = hasProject
        buttonRadialGradient.isEnabled = hasProject
        buttonImage.isEnabled = hasProject
        (view.viewWithTag(10) as? NSColorWell)?.isEnabled = hasProject
        (view.viewWithTag(20) as? NSColorWell)?.isEnabled = hasProject
        (view.viewWithTag(21) as? NSColorWell)?.isEnabled = hasProject
        (view.viewWithTag(22) as? NSSlider)?.isEnabled = hasProject
        (view.viewWithTag(23) as? NSTextField)?.isEnabled = hasProject
        (view.viewWithTag(30) as? NSColorWell)?.isEnabled = hasProject
        (view.viewWithTag(31) as? NSColorWell)?.isEnabled = hasProject
        (view.viewWithTag(32) as? NSSlider)?.isEnabled = hasProject
        (view.viewWithTag(33) as? NSTextField)?.isEnabled = hasProject
        (view.viewWithTag(40) as? NSButton)?.isEnabled = hasProject

        if let project = representedObject as? ProjectStructureNode
        {
          switch(project.renderBackgroundType)
          {
          case RKBackgroundType.color:
            tabView.selectTabViewItem(at: 0)
            if let imageViewColor: NSColorWell = view.viewWithTag(10) as? NSColorWell
            {
              buttonColor.state = NSControl.StateValue.on
              imageViewColor.color = project.renderBackgroundColor
            }
          case RKBackgroundType.linearGradient:
            tabView.selectTabViewItem(at: 1)
            if let fromColorLinearGradient: NSColorWell = view.viewWithTag(20) as? NSColorWell,
              let toColorLinearGradient: NSColorWell = view.viewWithTag(21) as? NSColorWell,
              let sliderLinearGradient: NSSlider = view.viewWithTag(22) as? NSSlider,
              let textFieldLinearGradient: NSTextField = view.viewWithTag(23) as? NSTextField
            {
              buttonLinearGradient.state = NSControl.StateValue.on
              fromColorLinearGradient.color = project.backgroundLinearGradientFromColor
              toColorLinearGradient.color = project.backgroundLinearGradientToColor
              sliderLinearGradient.doubleValue = project.backgroundLinearGradientAngle
              textFieldLinearGradient.doubleValue = project.backgroundLinearGradientAngle
            }
          case RKBackgroundType.radialGradient:
            tabView.selectTabViewItem(at: 2)
            if let  fromColorRadialGradient: NSColorWell = view.viewWithTag(30) as? NSColorWell,
              let toColorRadialGradient: NSColorWell = view.viewWithTag(31) as? NSColorWell,
              let sliderRadialGradient: NSSlider = view.viewWithTag(32) as? NSSlider,
              let textFieldRadialGradient: NSTextField = view.viewWithTag(33) as? NSTextField
            {
              buttonRadialGradient.state = NSControl.StateValue.on
              fromColorRadialGradient.color = project.backgroundRadialGradientFromColor
              toColorRadialGradient.color = project.backgroundRadialGradientToColor
              sliderRadialGradient.doubleValue = project.backgroundRadialGradientRoundness
              textFieldRadialGradient.doubleValue = project.backgroundRadialGradientRoundness
            }
          case RKBackgroundType.image:
            tabView.selectTabViewItem(at: 3)
            if let imageView: NSButton = view.viewWithTag(40) as? NSButton
            {
              buttonImage.state = NSControl.StateValue.on
              if (project.renderBackgroundImage != nil),
                 let renderBackgroundImage = project.renderBackgroundImage
              {
                imageView.image = NSImage(cgImage: renderBackgroundImage, size: NSSize(width: 100.0, height: 100.0))
              }
              else
              {
                imageView.image = nil
              }
            }
          }
        }
      }
    default:
      break
    }
  }
  
  func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView?
  {
    if let rowView: CameraTableRowView = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(rawValue: "cameraTableRowView"), owner: self) as? CameraTableRowView
    {
      return rowView
    }
    return nil
  }
  
  // MARK: Update outlineView
  // =====================================================================
  
  func updateOutlineView(identifiers: [OutlineViewItem])
  {
    // Update at the next iteration (reloading could be in progress)
    DispatchQueue.main.async(execute: {[weak self] in
      for identifier in identifiers
      {
        if let row: Int = self?.cameraOutlineView?.row(forItem: identifier), row >= 0
        {
          self?.cameraOutlineView?.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
        }
      }
    })
  }
  
  // MARK: Undo snapshots
  // =====================================================================

  private struct CameraStateSnapshot
  {
    let worldRotation: simd_quatd
    let resetDirectionType: RKCamera.ResetDirectionType
    let frustrumType: RKCamera.FrustrumType
    let angleOfView: Double
    let resetPercentage: Double
    let rotationDelta: Double
    let bloomLevel: Double
    let boundingBox: SKBoundingBox
    let centerOfScene: SIMD3<Double>
    let distance: SIMD3<Double>
    let panning: SIMD3<Double>
    let trucking: SIMD3<Double>
    let orthoScale: Double

    init(camera: RKCamera)
    {
      self.worldRotation = camera.worldRotation
      self.resetDirectionType = camera.resetDirectionType
      self.frustrumType = camera.frustrumType
      self.angleOfView = camera.angleOfView
      self.resetPercentage = camera.resetPercentage
      self.rotationDelta = camera.rotationDelta
      self.bloomLevel = camera.bloomLevel
      self.boundingBox = camera.boundingBox
      self.centerOfScene = camera.centerOfScene
      self.distance = camera.distance
      self.panning = camera.panning
      self.trucking = camera.trucking
      self.orthoScale = camera.orthoScale
    }

    func apply(to camera: RKCamera)
    {
      camera.boundingBox = self.boundingBox
      camera.centerOfScene = self.centerOfScene
      camera.panning = self.panning
      camera.trucking = self.trucking
      camera.orthoScale = self.orthoScale
      camera.distance = self.distance
      camera.resetDirectionType = self.resetDirectionType
      camera.resetPercentage = self.resetPercentage
      camera.rotationDelta = self.rotationDelta
      camera.bloomLevel = self.bloomLevel
      camera.worldRotation = self.worldRotation
      switch self.frustrumType
      {
      case .perspective:
        camera.setCameraToPerspective()
      case .orthographic:
        camera.setCameraToOrthographic()
      }
      camera.updateFieldOfView(newAngle: self.angleOfView)
      camera.distance = self.distance
      camera.orthoScale = self.orthoScale
    }
  }

  private struct AxesStateSnapshot
  {
    let style: RKGlobalAxes.Style
    let position: RKGlobalAxes.Position
    let borderOffsetScreenFraction: Double
    let sizeScreenFraction: Double
    let axesBackgroundColor: NSColor
    let axesBackgroundAdditionalSize: Double
    let axesBackgroundStyle: RKGlobalAxes.BackgroundStyle
    let textScale: SIMD3<Double>
    let textColorX: NSColor
    let textColorY: NSColor
    let textColorZ: NSColor
    let textDisplacementX: SIMD3<Double>
    let textDisplacementY: SIMD3<Double>
    let textDisplacementZ: SIMD3<Double>

    init(axes: RKGlobalAxes)
    {
      self.style = axes.style
      self.position = axes.position
      self.borderOffsetScreenFraction = axes.borderOffsetScreenFraction
      self.sizeScreenFraction = axes.sizeScreenFraction
      self.axesBackgroundColor = axes.axesBackgroundColor
      self.axesBackgroundAdditionalSize = axes.axesBackgroundAdditionalSize
      self.axesBackgroundStyle = axes.axesBackgroundStyle
      self.textScale = axes.textScale
      self.textColorX = axes.textColorX
      self.textColorY = axes.textColorY
      self.textColorZ = axes.textColorZ
      self.textDisplacementX = axes.textDisplacementX
      self.textDisplacementY = axes.textDisplacementY
      self.textDisplacementZ = axes.textDisplacementZ
    }

    func apply(to axes: RKGlobalAxes)
    {
      axes.style = self.style
      axes.setStyle(style: self.style)
      axes.position = self.position
      axes.borderOffsetScreenFraction = self.borderOffsetScreenFraction
      axes.sizeScreenFraction = self.sizeScreenFraction
      axes.axesBackgroundColor = self.axesBackgroundColor
      axes.axesBackgroundAdditionalSize = self.axesBackgroundAdditionalSize
      axes.axesBackgroundStyle = self.axesBackgroundStyle
      axes.textScale = self.textScale
      axes.textColorX = self.textColorX
      axes.textColorY = self.textColorY
      axes.textColorZ = self.textColorZ
      axes.textDisplacementX = self.textDisplacementX
      axes.textDisplacementY = self.textDisplacementY
      axes.textDisplacementZ = self.textDisplacementZ
    }
  }

  private struct LightingStateSnapshot
  {
    let renderLights: [RKRenderLight]
    let renderLightStyle: RKLightStyle
    let renderSceneAmbientIntensity: Double
    let renderSceneAmbientColor: NSColor
    let renderAmbientOcclusionStrength: Double
    let renderShadows: Bool

    init(project: ProjectStructureNode)
    {
      self.renderLights = project.renderLights
      self.renderLightStyle = project.renderLightStyle
      self.renderSceneAmbientIntensity = project.renderSceneAmbientIntensity
      self.renderSceneAmbientColor = project.renderSceneAmbientColor
      self.renderAmbientOcclusionStrength = project.renderAmbientOcclusionStrength
      self.renderShadows = project.renderShadows
    }

    func apply(to project: ProjectStructureNode)
    {
      project.renderLights = self.renderLights
      project.renderLightStyle = self.renderLightStyle
      project.renderSceneAmbientIntensity = self.renderSceneAmbientIntensity
      project.renderSceneAmbientColor = self.renderSceneAmbientColor
      project.renderAmbientOcclusionStrength = self.renderAmbientOcclusionStrength
      project.renderShadows = self.renderShadows
    }
  }

  private struct BackgroundStateSnapshot
  {
    let renderBackgroundType: RKBackgroundType
    let renderBackgroundColor: NSColor
    let backgroundLinearGradientFromColor: NSColor
    let backgroundLinearGradientToColor: NSColor
    let backgroundLinearGradientAngle: Double
    let backgroundRadialGradientFromColor: NSColor
    let backgroundRadialGradientToColor: NSColor
    let backgroundRadialGradientRoundness: Double
    let renderBackgroundImage: CGImage?

    init(project: ProjectStructureNode)
    {
      self.renderBackgroundType = project.renderBackgroundType
      self.renderBackgroundColor = project.renderBackgroundColor
      self.backgroundLinearGradientFromColor = project.backgroundLinearGradientFromColor
      self.backgroundLinearGradientToColor = project.backgroundLinearGradientToColor
      self.backgroundLinearGradientAngle = project.backgroundLinearGradientAngle
      self.backgroundRadialGradientFromColor = project.backgroundRadialGradientFromColor
      self.backgroundRadialGradientToColor = project.backgroundRadialGradientToColor
      self.backgroundRadialGradientRoundness = project.backgroundRadialGradientRoundness
      self.renderBackgroundImage = project.renderBackgroundImage
    }

    func apply(to project: ProjectStructureNode)
    {
      project.renderBackgroundType = self.renderBackgroundType
      project.renderBackgroundColor = self.renderBackgroundColor
      project.backgroundLinearGradientFromColor = self.backgroundLinearGradientFromColor
      project.backgroundLinearGradientToColor = self.backgroundLinearGradientToColor
      project.backgroundLinearGradientAngle = self.backgroundLinearGradientAngle
      project.backgroundRadialGradientFromColor = self.backgroundRadialGradientFromColor
      project.backgroundRadialGradientToColor = self.backgroundRadialGradientToColor
      project.backgroundRadialGradientRoundness = self.backgroundRadialGradientRoundness
      project.renderBackgroundImage = self.renderBackgroundImage
      project.renderBackgroundCachedImage = (self.renderBackgroundType == .image && self.renderBackgroundImage != nil)
        ? self.renderBackgroundImage
        : project.drawGradientCGImage()
    }
  }

  private struct ExportSettingsSnapshot
  {
    let renderPictureRayTracing: Bool
    let renderPictureSampleCount: Int
    let renderPictureMaximumBounces: Int
    let imageDimensions: ProjectStructureNode.Dimensions
    let imageUnits: ProjectStructureNode.Units
    let imageDPI: ProjectStructureNode.DPI
    let renderImageQuality: RKImageQuality
    let renderImagePhysicalSizeInInches: Double
    let renderImageNumberOfPixels: Int
    let numberOfFramesPerSecond: Int
    let movieType: ProjectStructureNode.MovieType

    init(project: ProjectStructureNode)
    {
      self.renderPictureRayTracing = project.renderPictureRayTracing
      self.renderPictureSampleCount = project.renderPictureSampleCount
      self.renderPictureMaximumBounces = project.renderPictureMaximumBounces
      self.imageDimensions = project.imageDimensions
      self.imageUnits = project.imageUnits
      self.imageDPI = project.imageDPI
      self.renderImageQuality = project.renderImageQuality
      self.renderImagePhysicalSizeInInches = project.renderImagePhysicalSizeInInches
      self.renderImageNumberOfPixels = project.renderImageNumberOfPixels
      self.numberOfFramesPerSecond = project.numberOfFramesPerSecond
      self.movieType = project.movieType
    }

    func apply(to project: ProjectStructureNode)
    {
      project.renderPictureRayTracing = self.renderPictureRayTracing
      project.renderPictureSampleCount = self.renderPictureSampleCount
      project.renderPictureMaximumBounces = self.renderPictureMaximumBounces
      project.imageDimensions = self.imageDimensions
      project.imageUnits = self.imageUnits
      project.imageDPI = self.imageDPI
      project.renderImageQuality = self.renderImageQuality
      project.renderImagePhysicalSizeInInches = self.renderImagePhysicalSizeInInches
      project.renderImageNumberOfPixels = self.renderImageNumberOfPixels
      project.numberOfFramesPerSecond = self.numberOfFramesPerSecond
      project.movieType = self.movieType
    }
  }

  private func sliderEventPhase() -> (isStarting: Bool, isEnding: Bool, isContinuousDrag: Bool)
  {
    guard let event: NSEvent = NSApplication.shared.currentEvent else
    {
      return (true, true, false)
    }
    switch event.type
    {
    case .leftMouseDown:
      return (true, false, true)
    case .leftMouseDragged:
      return (false, false, true)
    case .leftMouseUp:
      return (false, true, true)
    default:
      return (true, true, false)
    }
  }

  private func applyCameraSnapshot(
    _ snapshot: CameraStateSnapshot,
    to project: ProjectStructureNode,
    actionName: String,
    refreshCells: [OutlineViewItem] = [])
  {
    guard let camera: RKCamera = project.renderCamera else { return }
    let previous: CameraStateSnapshot = CameraStateSnapshot(camera: camera)
    project.undoManager.registerUndo(withTarget: self, handler: { target in
      target.applyCameraSnapshot(previous, to: project, actionName: actionName, refreshCells: refreshCells)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    snapshot.apply(to: camera)
    if (self.representedObject as? ProjectStructureNode) === project
    {
      self.updateCameraOrientationView()
      self.updateCameraViews()
      if !refreshCells.isEmpty
      {
        self.updateOutlineView(identifiers: refreshCells)
      }
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
    }
    project.isEdited = true
    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }

  private func mutateCamera(actionName: String, refreshCells: [OutlineViewItem] = [], _ mutate: (ProjectStructureNode, RKCamera) -> Void)
  {
    guard let project: ProjectStructureNode = self.representedObject as? ProjectStructureNode,
          let camera: RKCamera = project.renderCamera else { return }
    let before: CameraStateSnapshot = CameraStateSnapshot(camera: camera)
    mutate(project, camera)
    let after: CameraStateSnapshot = CameraStateSnapshot(camera: camera)
    before.apply(to: camera)
    self.applyCameraSnapshot(after, to: project, actionName: actionName, refreshCells: refreshCells)
  }

  private func mutateCameraSlider(actionName: String, refreshCells: [OutlineViewItem] = [], _ mutate: (RKCamera) -> Void)
  {
    guard let project: ProjectStructureNode = self.representedObject as? ProjectStructureNode,
          let camera: RKCamera = project.renderCamera else { return }
    let phase = self.sliderEventPhase()
    if phase.isStarting || self.cameraSliderDragStart == nil
    {
      self.cameraSliderDragStart = CameraStateSnapshot(camera: camera)
    }
    mutate(camera)
    self.updateCameraViews()
    if !refreshCells.isEmpty
    {
      self.updateOutlineView(identifiers: refreshCells)
    }
    self.windowController?.detailTabViewController?.renderViewController?.redraw()

    if phase.isEnding, let startSnapshot: CameraStateSnapshot = self.cameraSliderDragStart
    {
      self.cameraSliderDragStart = nil
      project.undoManager.registerUndo(withTarget: self, handler: { target in
        target.applyCameraSnapshot(startSnapshot, to: project, actionName: actionName, refreshCells: refreshCells)
      })
      if !project.undoManager.isUndoing
      {
        project.undoManager.setActionName(actionName)
      }
      project.isEdited = true
      self.proxyProject?.representedObject.isEdited = true
      self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
    }
  }

  private func applyAxesSnapshot(_ snapshot: AxesStateSnapshot, to project: ProjectStructureNode, actionName: String, refreshCells: [OutlineViewItem])
  {
    let previous: AxesStateSnapshot = AxesStateSnapshot(axes: project.renderAxes)
    project.undoManager.registerUndo(withTarget: self, handler: { target in
      target.applyAxesSnapshot(previous, to: project, actionName: actionName, refreshCells: refreshCells)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    snapshot.apply(to: project.renderAxes)
    if (self.representedObject as? ProjectStructureNode) === project
    {
      self.updateOutlineView(identifiers: refreshCells)
      self.windowController?.detailTabViewController?.renderViewController?.reloadGlobalAxesSystem()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
    }
    project.isEdited = true
    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }

  private func mutateAxes(actionName: String, refreshCells: [OutlineViewItem], _ mutate: (RKGlobalAxes) -> Void)
  {
    guard let project: ProjectStructureNode = self.representedObject as? ProjectStructureNode else { return }
    let before: AxesStateSnapshot = AxesStateSnapshot(axes: project.renderAxes)
    mutate(project.renderAxes)
    let after: AxesStateSnapshot = AxesStateSnapshot(axes: project.renderAxes)
    before.apply(to: project.renderAxes)
    self.applyAxesSnapshot(after, to: project, actionName: actionName, refreshCells: refreshCells)
  }

  private func applyLightingSnapshot(
    _ snapshot: LightingStateSnapshot,
    to project: ProjectStructureNode,
    actionName: String,
    refreshCells: [OutlineViewItem],
    updateLights: Bool,
    updateStructures: Bool)
  {
    let previous: LightingStateSnapshot = LightingStateSnapshot(project: project)
    project.undoManager.registerUndo(withTarget: self, handler: { target in
      target.applyLightingSnapshot(previous, to: project, actionName: actionName, refreshCells: refreshCells, updateLights: updateLights, updateStructures: updateStructures)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    snapshot.apply(to: project)
    if (self.representedObject as? ProjectStructureNode) === project
    {
      self.updateOutlineView(identifiers: refreshCells)
      if updateLights
      {
        self.windowController?.detailTabViewController?.renderViewController?.updateLightUniforms()
      }
      if updateStructures
      {
        self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      }
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
    }
    project.isEdited = true
    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }

  private func mutateLighting(
    actionName: String,
    refreshCells: [OutlineViewItem],
    updateLights: Bool,
    updateStructures: Bool,
    isSlider: Bool = false,
    _ mutate: (ProjectStructureNode) -> Void)
  {
    guard let project: ProjectStructureNode = self.representedObject as? ProjectStructureNode else { return }
    if isSlider
    {
      let phase = self.sliderEventPhase()
      if phase.isStarting || self.lightingSliderDragStart == nil
      {
        self.lightingSliderDragStart = LightingStateSnapshot(project: project)
      }
      mutate(project)
      self.updateOutlineView(identifiers: refreshCells)
      if updateLights
      {
        self.windowController?.detailTabViewController?.renderViewController?.updateLightUniforms()
      }
      if updateStructures
      {
        self.windowController?.detailTabViewController?.renderViewController?.updateStructureUniforms()
      }
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      if phase.isEnding, let startSnapshot: LightingStateSnapshot = self.lightingSliderDragStart
      {
        self.lightingSliderDragStart = nil
        project.undoManager.registerUndo(withTarget: self, handler: { target in
          target.applyLightingSnapshot(startSnapshot, to: project, actionName: actionName, refreshCells: refreshCells, updateLights: updateLights, updateStructures: updateStructures)
        })
        if !project.undoManager.isUndoing
        {
          project.undoManager.setActionName(actionName)
        }
        project.isEdited = true
        self.proxyProject?.representedObject.isEdited = true
        self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      }
    }
    else
    {
      let before: LightingStateSnapshot = LightingStateSnapshot(project: project)
      mutate(project)
      let after: LightingStateSnapshot = LightingStateSnapshot(project: project)
      before.apply(to: project)
      self.applyLightingSnapshot(after, to: project, actionName: actionName, refreshCells: refreshCells, updateLights: updateLights, updateStructures: updateStructures)
    }
  }

  private func applyBackgroundSnapshot(_ snapshot: BackgroundStateSnapshot, to project: ProjectStructureNode, actionName: String)
  {
    let previous: BackgroundStateSnapshot = BackgroundStateSnapshot(project: project)
    project.undoManager.registerUndo(withTarget: self, handler: { target in
      target.applyBackgroundSnapshot(previous, to: project, actionName: actionName)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    snapshot.apply(to: project)
    if (self.representedObject as? ProjectStructureNode) === project
    {
      self.updateOutlineView(identifiers: [self.cameraBackgroundCell])
      self.windowController?.detailTabViewController?.renderViewController?.reloadBackgroundImage()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
    }
    project.isEdited = true
    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }

  private func mutateBackground(actionName: String, isSlider: Bool = false, _ mutate: (ProjectStructureNode) -> Void)
  {
    guard let project: ProjectStructureNode = self.representedObject as? ProjectStructureNode else { return }
    if isSlider
    {
      let phase = self.sliderEventPhase()
      if phase.isStarting || self.backgroundSliderDragStart == nil
      {
        self.backgroundSliderDragStart = BackgroundStateSnapshot(project: project)
      }
      mutate(project)
      project.renderBackgroundCachedImage = (project.renderBackgroundType == .image && project.renderBackgroundImage != nil)
        ? project.renderBackgroundImage
        : project.drawGradientCGImage()
      self.updateOutlineView(identifiers: [self.cameraBackgroundCell])
      self.windowController?.detailTabViewController?.renderViewController?.reloadBackgroundImage()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
      if phase.isEnding, let startSnapshot: BackgroundStateSnapshot = self.backgroundSliderDragStart
      {
        self.backgroundSliderDragStart = nil
        project.undoManager.registerUndo(withTarget: self, handler: { target in
          target.applyBackgroundSnapshot(startSnapshot, to: project, actionName: actionName)
        })
        if !project.undoManager.isUndoing
        {
          project.undoManager.setActionName(actionName)
        }
        project.isEdited = true
        self.proxyProject?.representedObject.isEdited = true
        self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
      }
    }
    else
    {
      let before: BackgroundStateSnapshot = BackgroundStateSnapshot(project: project)
      mutate(project)
      let after: BackgroundStateSnapshot = BackgroundStateSnapshot(project: project)
      before.apply(to: project)
      self.applyBackgroundSnapshot(after, to: project, actionName: actionName)
    }
  }

  private func applyExportSettingsSnapshot(_ snapshot: ExportSettingsSnapshot, to project: ProjectStructureNode, actionName: String, refreshCells: [OutlineViewItem])
  {
    let previous: ExportSettingsSnapshot = ExportSettingsSnapshot(project: project)
    project.undoManager.registerUndo(withTarget: self, handler: { target in
      target.applyExportSettingsSnapshot(previous, to: project, actionName: actionName, refreshCells: refreshCells)
    })
    if !project.undoManager.isUndoing
    {
      project.undoManager.setActionName(actionName)
    }

    snapshot.apply(to: project)
    if (self.representedObject as? ProjectStructureNode) === project
    {
      if self.movieTimer != nil
      {
        self.startMovieTimer(fps: project.numberOfFramesPerSecond)
      }
      self.windowController?.detailTabViewController?.renderViewController?.syncMoviePlayerFPS()
      self.updateOutlineView(identifiers: refreshCells)
    }
    project.isEdited = true
    self.proxyProject?.representedObject.isEdited = true
    self.windowController?.currentDocument?.recordProjectChange(undoManager: project.undoManager)
  }

  private func mutateExportSettings(actionName: String, refreshCells: [OutlineViewItem], _ mutate: (ProjectStructureNode) -> Void)
  {
    guard let project: ProjectStructureNode = self.representedObject as? ProjectStructureNode else { return }
    let before: ExportSettingsSnapshot = ExportSettingsSnapshot(project: project)
    mutate(project)
    let after: ExportSettingsSnapshot = ExportSettingsSnapshot(project: project)
    before.apply(to: project)
    self.applyExportSettingsSnapshot(after, to: project, actionName: actionName, refreshCells: refreshCells)
  }

  // MARK: Camera actions
  // =====================================================================
  
  @IBAction func changedCameraDefaultViewPosition(_ sender: NSButtonCell)
  {
    let direction: RKCamera.ResetDirectionType
    switch sender.tag
    {
    case 2: direction = .minus_X
    case 3: direction = .minus_Y
    case 4: direction = .minus_Z
    case 5: direction = .plus_X
    case 6: direction = .plus_Y
    case 7: direction = .plus_Z
    default:
      LogQueue.shared.error(destination: self.windowController, message: "Undefined camera-direction in 'changedCameraDefaultViewPosition'")
      return
    }
    self.mutateCamera(actionName: NSLocalizedString("Change Camera Reset Direction", comment: ""), refreshCells: [self.cameraOrientationCell]) { _, camera in
      camera.resetDirectionType = direction
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func resetCamera(_ sender: NSButtonCell)
  {
    self.mutateCamera(actionName: NSLocalizedString("Reset Camera", comment: ""), refreshCells: [self.cameraOrientationCell]) { project, camera in
      camera.boundingBox = project.renderBoundingBox
      camera.resetCameraToDirection()
      camera.resetCameraDistance()
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func switchCameraProjection(_ sender: NSButtonCell)
  {
    guard sender.tag == 9 || sender.tag == 10 else { return }
    self.mutateCamera(actionName: NSLocalizedString("Change Camera Projection", comment: ""), refreshCells: [self.cameraOrientationCell]) { _, camera in
      if sender.tag == 9
      {
        camera.setCameraToPerspective()
      }
      else
      {
        camera.setCameraToOrthographic()
      }
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @objc func updateCameraOrientationView()
  {
    if let row: Int = self.cameraOutlineView?.row(forItem: self.cameraOrientationCell), row >= 0,
       let outlineView: NSOutlineView = self.cameraOutlineView,
       let view: NSTableCellView = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView
    {
      setPropertiesCameraTableCells(on: view, identifier: "CameraOrientationCell")
      outlineView.setNeedsDisplay(outlineView.rect(ofRow: row))
    }
  }
 
  @objc func updateCameraViews()
  {
    if let row: Int = self.cameraOutlineView?.row(forItem: self.cameraRotationCell), row >= 0,
       let outlineView: NSOutlineView = self.cameraOutlineView,
       let view: NSTableCellView = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView
    {
      setPropertiesCameraTableCells(on: view, identifier: "CameraRotationCell")
      outlineView.setNeedsDisplay(outlineView.rect(ofRow: row))
    }
    
    if let row: Int = self.cameraOutlineView?.row(forItem: self.cameraViewMatrixCell), row >= 0,
       let outlineView: NSOutlineView = self.cameraOutlineView,
       let view: NSTableCellView = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView
    {
      setPropertiesCameraTableCells(on: view, identifier: "CameraViewMatrixCell")
      outlineView.setNeedsDisplay(outlineView.rect(ofRow: row))
    }
      
    if let row: Int = self.cameraOutlineView?.row(forItem: self.cameraVirtualPositionCell), row >= 0,
       let outlineView: NSOutlineView = self.cameraOutlineView,
       let view: NSTableCellView = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView
    {
      setPropertiesCameraTableCells(on: view, identifier: "CameraVirtualPositionCell")
      outlineView.setNeedsDisplay(outlineView.rect(ofRow: row))
    }
  }
  
  @IBAction func changedAngleOfView(_ sender: NSTextField)
  {
    if let renderCamera: RKCamera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
    {
      if let nf: NumberFormatter = sender.formatter as? NumberFormatter,
         let number: NSNumber = nf.number(from: sender.stringValue),
         number.doubleValue > 0.0 && number.doubleValue < 180.0
      {
        let newValue: Double = number.doubleValue
        self.mutateCamera(actionName: NSLocalizedString("Change Field of View", comment: ""), refreshCells: [self.cameraOrientationCell]) { _, camera in
          camera.updateFieldOfView(newAngle: newValue * Double.pi / 180.0)
        }
      }
      else
      {
        sender.doubleValue = renderCamera.angleOfView * 180.0 / Double.pi
      }
    }
  }
  
  @IBAction func updateStepperAngleOfView(_ sender: NSStepper)
  {
    if let renderCamera: RKCamera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
    {
      var deltaValue: Double = Double(sender.intValue)
      if deltaValue < 0 && Int(rint(renderCamera.angleOfView * 180.0 / Double.pi)) <= 10
      {
        deltaValue /= 5.0
      }
      if deltaValue > 0 && Int(rint(renderCamera.angleOfView * 180.0 / Double.pi)) < 10
      {
        deltaValue /= 5.0
      }
    
      let newAngle: Int = Int(rint(renderCamera.angleOfView * 180.0 / Double.pi + deltaValue))
      if newAngle >= 2 && newAngle < 180
      {
        self.mutateCamera(actionName: NSLocalizedString("Change Field of View", comment: ""), refreshCells: [self.cameraOrientationCell]) { _, camera in
          camera.updateFieldOfView(newAngle: Double(newAngle) * Double.pi / 180.0)
        }
        self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
      }
      else
      {
        self.updateOutlineView(identifiers: [self.cameraOrientationCell])
      }
    }

    sender.intValue = 0
  }

  @IBAction func changedResetPercentage(_ sender: NSTextField)
  {
    let newValue: Double = sender.doubleValue
    if let renderCamera: RKCamera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
    {
      guard newValue.isFinite && newValue > 0.0 else
      {
        sender.doubleValue = renderCamera.resetPercentage
        return
      }
      self.mutateCamera(actionName: NSLocalizedString("Change Reset Percentage", comment: ""), refreshCells: [self.cameraOrientationCell]) { _, camera in
        camera.resetPercentage = newValue
      }
    }
  }
  
  // MARK: Rotation
  // =====================================================================
  
  @IBAction func changedEulerAngleX(_ sender: NSTextField)
  {
    if let renderCamera: RKCamera = (self.proxyProject?.representedObject.project as? ProjectStructureNode)?.renderCamera
    {
      if let nf: NumberFormatter = sender.formatter as? NumberFormatter,
         let number: NSNumber = nf.number(from: sender.stringValue)
      {
        let newValue: Double = number.doubleValue
        self.mutateCamera(actionName: NSLocalizedString("Rotate Camera", comment: "")) { _, camera in
          let eulerAngles: SIMD3<Double> = camera.EulerAngles
          camera.worldRotation = simd_quatd(EulerAngles: SIMD3<Double>(x: newValue * Double.pi / 180.0, y: eulerAngles.y, z: eulerAngles.z))
        }
      }
      else
      {
        sender.doubleValue = renderCamera.EulerAngles.x * 180.0 / Double.pi
      }
    }
  }
  
  @IBAction func changeRotationYawSlider(_ sender: NSSlider)
  {
    let newValue: Double = sender.doubleValue
    self.mutateCameraSlider(actionName: NSLocalizedString("Rotate Camera", comment: "")) { camera in
      let eulerAngles: SIMD3<Double> = camera.EulerAngles
      camera.worldRotation = simd_quatd(EulerAngles: SIMD3<Double>(x: newValue * Double.pi / 180.0, y: eulerAngles.y, z: eulerAngles.z))
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changedEulerAngleZ(_ sender: NSTextField)
  {
    let newValue: Double = sender.doubleValue
    self.mutateCamera(actionName: NSLocalizedString("Rotate Camera", comment: "")) { _, camera in
      let eulerAngles: SIMD3<Double> = camera.EulerAngles
      camera.worldRotation = simd_quatd(EulerAngles: SIMD3<Double>(x: eulerAngles.x, y: eulerAngles.y, z: newValue * Double.pi / 180.0))
    }
  }
  
  @IBAction func changeRotationPitchSlider(_ sender: NSSlider)
  {
    let newValue: Double = sender.doubleValue
    self.mutateCameraSlider(actionName: NSLocalizedString("Rotate Camera", comment: "")) { camera in
      let eulerAngles: SIMD3<Double> = camera.EulerAngles
      camera.worldRotation = simd_quatd(EulerAngles: SIMD3<Double>(x: eulerAngles.x, y: eulerAngles.y, z: newValue * Double.pi / 180.0))
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changedEulerAngleY(_ sender: NSTextField)
  {
    let newValue: Double = sender.doubleValue
    self.mutateCamera(actionName: NSLocalizedString("Rotate Camera", comment: "")) { _, camera in
      let eulerAngles: SIMD3<Double> = camera.EulerAngles
      camera.worldRotation = simd_quatd(EulerAngles: SIMD3<Double>(x: eulerAngles.x, y: newValue * Double.pi / 180.0, z: eulerAngles.z))
    }
  }
  
  @IBAction func changeRotationRollSlider(_ sender: NSSlider)
  {
    let newValue: Double = sender.doubleValue
    self.mutateCameraSlider(actionName: NSLocalizedString("Rotate Camera", comment: "")) { camera in
      let eulerAngles: SIMD3<Double> = camera.EulerAngles
      camera.worldRotation = simd_quatd(EulerAngles: SIMD3<Double>(x: eulerAngles.x, y: newValue * Double.pi / 180.0, z: eulerAngles.z))
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func rotateYawPlus(_ sender: NSButton)
  {
    self.mutateCamera(actionName: NSLocalizedString("Rotate Camera", comment: "")) { _, camera in
      let dq: simd_quatd = simd_quatd(yaw: camera.rotationDelta)
      camera.worldRotation = simd_mul(camera.worldRotation, dq)
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func rotateYawMinus(_ sender: NSButton)
  {
    self.mutateCamera(actionName: NSLocalizedString("Rotate Camera", comment: "")) { _, camera in
      let dq: simd_quatd = simd_quatd(yaw: -camera.rotationDelta)
      camera.worldRotation = simd_mul(camera.worldRotation, dq)
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func rotatePitchPlus(_ sender: NSButton)
  {
    self.mutateCamera(actionName: NSLocalizedString("Rotate Camera", comment: "")) { _, camera in
      let dq: simd_quatd = simd_quatd(pitch: camera.rotationDelta)
      camera.worldRotation = simd_mul(camera.worldRotation, dq)
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func rotatePitchMinus(_ sender: NSButton)
  {
    self.mutateCamera(actionName: NSLocalizedString("Rotate Camera", comment: "")) { _, camera in
      let dq: simd_quatd = simd_quatd(pitch: -camera.rotationDelta)
      camera.worldRotation = simd_mul(camera.worldRotation, dq)
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func rotateRollPlus(_ sender: NSButton)
  {
    self.mutateCamera(actionName: NSLocalizedString("Rotate Camera", comment: "")) { _, camera in
      let dq: simd_quatd = simd_quatd(roll: camera.rotationDelta)
      camera.worldRotation = simd_mul(camera.worldRotation, dq)
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func rotateRollMinus(_ sender: NSButton)
  {
    self.mutateCamera(actionName: NSLocalizedString("Rotate Camera", comment: "")) { _, camera in
      let dq: simd_quatd = simd_quatd(roll: -camera.rotationDelta)
      camera.worldRotation = simd_mul(camera.worldRotation, dq)
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changedRotationAngle(_ sender: NSTextField)
  {
    let newValue: Double = sender.doubleValue
    self.mutateCamera(actionName: NSLocalizedString("Change Rotation Angle", comment: ""), refreshCells: [self.cameraRotationCell]) { _, camera in
      camera.rotationDelta = newValue
    }
  }
  
  // MARK: Selection
  // =====================================================================
  
  @IBAction func changeBloomLevelField(_ sender: NSTextField)
  {
    let newValue: Double = sender.doubleValue
    self.mutateCamera(actionName: NSLocalizedString("Change Bloom Level", comment: ""), refreshCells: [self.cameraSelectionCell]) { _, camera in
      camera.bloomLevel = newValue
    }
  }
  
  @IBAction func changeBloomLevel(_ sender: NSSlider)
  {
    let phase = self.sliderEventPhase()
    if phase.isStarting
    {
      self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToMedium()
    }
    let newValue: Double = sender.doubleValue
    self.mutateCameraSlider(actionName: NSLocalizedString("Change Bloom Level", comment: ""), refreshCells: [self.cameraSelectionCell]) { camera in
      camera.bloomLevel = newValue
    }
    if phase.isEnding
    {
      self.windowController?.detailTabViewController?.renderViewController?.setRenderQualityToHigh()
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  // MARK: Global axes
  // =====================================================================
  
  @IBAction func changeAxesPosition(_ sender: NSPopUpButton)
  {
    guard let position: RKGlobalAxes.Position = RKGlobalAxes.Position(rawValue: sender.indexOfSelectedItem) else { return }
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Position", comment: ""), refreshCells: [self.cameraAxesCell]) { axes in
      axes.position = position
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeAxesStyle(_ sender: NSPopUpButton)
  {
    guard let style: RKGlobalAxes.Style = RKGlobalAxes.Style(rawValue: sender.indexOfSelectedItem) else { return }
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Style", comment: ""), refreshCells: [self.cameraAxesCell]) { axes in
      axes.style = style
      axes.setStyle(style: style)
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeAxesSize(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue / 100.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Size", comment: ""), refreshCells: [self.cameraAxesCell]) { axes in
      axes.sizeScreenFraction = value
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeAxesBorderOffset(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue / 100.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Border Offset", comment: ""), refreshCells: [self.cameraAxesCell]) { axes in
      axes.borderOffsetScreenFraction = value
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeAxesBackgroundStyle(_ sender: NSPopUpButton)
  {
    guard let axesBackgroundStyle = RKGlobalAxes.BackgroundStyle(rawValue: sender.indexOfSelectedItem) else { return }
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Background Style", comment: ""), refreshCells: [self.cameraAxesBackgroundCell]) { axes in
      axes.axesBackgroundStyle = axesBackgroundStyle
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setAxesBackgroundColor(_ sender: NSColorWell)
  {
    let color: NSColor = sender.color
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Background Color", comment: ""), refreshCells: [self.cameraAxesBackgroundCell]) { axes in
      axes.axesBackgroundColor = color
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeBackgroundAdditionalSize(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Background Size", comment: ""), refreshCells: [self.cameraAxesBackgroundCell]) { axes in
      axes.axesBackgroundAdditionalSize = value
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperBackgroundAdditionalSize(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Background Size", comment: ""), refreshCells: [self.cameraAxesBackgroundCell]) { axes in
      axes.axesBackgroundAdditionalSize += delta
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeTextScalingAxesX(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Scale", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textScale.x = value }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperTextScalingAxesX(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Scale", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textScale.x += delta }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeTextScalingAxesY(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Scale", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textScale.y = value }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperTextScalingAxesY(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Scale", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textScale.y += delta }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeTextScalingAxesZ(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Scale", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textScale.z = value }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperTextScalingAxesZ(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Scale", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textScale.z += delta }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeTextOffsetXAxesX(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementX.x = value }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperTextOffsetXAxesX(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementX.x += delta }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeTextOffsetXAxesY(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementX.y = value }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperTextOffsetXAxesY(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementX.y += delta }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeTextOffsetXAxesZ(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementX.z = value }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperTextOffsetXAxesZ(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementX.z += delta }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeTextOffsetYAxesX(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementY.x = value }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperTextOffsetYAxesX(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementY.x += delta }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeTextOffsetYAxesY(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementY.y = value }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperTextOffsetYAxesY(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementY.y += delta }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeTextOffsetYAxesZ(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementY.z = value }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperTextOffsetYAxesZ(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementY.z += delta }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeTextOffsetZAxesX(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementZ.x = value }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperTextOffsetZAxesX(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementZ.x += delta }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeTextOffsetZAxesY(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementZ.y = value }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperTextOffsetZAxesY(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementZ.y += delta }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeTextOffsetZAxesZ(_ sender: NSTextField)
  {
    let value: Double = sender.doubleValue
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementZ.z = value }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func updateStepperTextOffsetZAxesZ(_ sender: NSStepper)
  {
    let delta: Double = sender.doubleValue
    sender.doubleValue = 0.0
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Offset", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textDisplacementZ.z += delta }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setAxesTextColorX(_ sender: NSColorWell)
  {
    let color: NSColor = sender.color
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Color", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textColorX = color }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setAxesTextColorY(_ sender: NSColorWell)
  {
    let color: NSColor = sender.color
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Color", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textColorY = color }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setAxesTextColorZ(_ sender: NSColorWell)
  {
    let color: NSColor = sender.color
    self.mutateAxes(actionName: NSLocalizedString("Change Axes Text Color", comment: ""), refreshCells: [self.cameraAxesTextCell]) { $0.textColorZ = color }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  // MARK: Global light
  // =====================================================================

  @IBAction func changeDiffuseTextField(_ sender: NSTextField)
  {
    self.updateLight(forTag: sender.tag, actionName: NSLocalizedString("Change Light Diffuse Intensity", comment: ""), isSlider: false) { $0.diffuseIntensity = min(max(sender.doubleValue, 0.0), 1.0) }
  }

  @IBAction func changeDiffuseIntensitySlider(_ sender: NSSlider)
  {
    self.updateLight(forTag: sender.tag, actionName: NSLocalizedString("Change Light Diffuse Intensity", comment: ""), isSlider: true) { $0.diffuseIntensity = sender.doubleValue }
  }

  @IBAction func changeDiffuseColor(_ sender: NSColorWell)
  {
    self.updateLight(forTag: sender.tag, actionName: NSLocalizedString("Change Light Diffuse Color", comment: ""), isSlider: false) { $0.diffuse = sender.color }
  }

  @IBAction func changeSpecularTextField(_ sender: NSTextField)
  {
    self.updateLight(forTag: sender.tag, actionName: NSLocalizedString("Change Light Specular Intensity", comment: ""), isSlider: false) { $0.specularIntensity = min(max(sender.doubleValue, 0.0), 1.0) }
  }

  @IBAction func changeSpecularIntensitySlider(_ sender: NSSlider)
  {
    self.updateLight(forTag: sender.tag, actionName: NSLocalizedString("Change Light Specular Intensity", comment: ""), isSlider: true) { $0.specularIntensity = sender.doubleValue }
  }

  @IBAction func changeSpecularColor(_ sender: NSColorWell)
  {
    self.updateLight(forTag: sender.tag, actionName: NSLocalizedString("Change Light Specular Color", comment: ""), isSlider: false) { $0.specular = sender.color }
  }

  @IBAction func changeShininessSlider(_ sender: NSSlider)
  {
    self.updateLight(forTag: sender.tag, actionName: NSLocalizedString("Change Light Shininess", comment: ""), isSlider: true) { $0.shininess = sender.doubleValue }
  }

  @IBAction func changeShininessTextField(_ sender: NSTextField)
  {
    self.updateLight(forTag: sender.tag, actionName: NSLocalizedString("Change Light Shininess", comment: ""), isSlider: false) { $0.shininess = min(max(sender.doubleValue, 0.1), 128.0) }
  }
  
  // MARK: Background actions
  // =====================================================================
  
  @IBAction func setBackground(_ sender: NSButtonCell)
  {
    let type: RKBackgroundType
    switch sender.tag
    {
    case 1: type = .color
    case 2: type = .linearGradient
    case 3: type = .radialGradient
    case 4: type = .image
    default:
      return
    }
    self.mutateBackground(actionName: NSLocalizedString("Change Background Type", comment: "")) { project in
      project.renderBackgroundType = type
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setBackgroundColor(_ sender: NSColorWell)
  {
    let color: NSColor = sender.color
    self.mutateBackground(actionName: NSLocalizedString("Change Background Color", comment: "")) { project in
      project.renderBackgroundColor = color
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setBackgroundLinearGradientFromColor(_ sender: NSColorWell)
  {
    let color: NSColor = sender.color
    self.mutateBackground(actionName: NSLocalizedString("Change Background Gradient Color", comment: "")) { project in
      project.backgroundLinearGradientFromColor = color
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setBackgroundLinearGradientToColor(_ sender: NSColorWell)
  {
    let color: NSColor = sender.color
    self.mutateBackground(actionName: NSLocalizedString("Change Background Gradient Color", comment: "")) { project in
      project.backgroundLinearGradientToColor = color
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setBackgroundLinearGradientAngle(_ sender: NSSlider)
  {
    let angle: Double = sender.doubleValue
    self.mutateBackground(actionName: NSLocalizedString("Change Background Gradient Angle", comment: ""), isSlider: true) { project in
      project.backgroundLinearGradientAngle = angle
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setBackgroundLinearGradientAngleText(_ sender: NSTextField)
  {
    if let crystals: ProjectStructureNode = self.representedObject as? ProjectStructureNode
    {
      if sender.doubleValue >= 0.0 && sender.doubleValue <= 360.0
      {
        let angle: Double = max(sender.doubleValue, 0.0001)
        self.mutateBackground(actionName: NSLocalizedString("Change Background Gradient Angle", comment: "")) { project in
          project.backgroundLinearGradientAngle = angle
        }
      }
      else
      {
        sender.doubleValue = crystals.backgroundLinearGradientAngle
      }
    }
  }
  
  @IBAction func setBackgroundRadialGradientFromColor(_ sender: NSColorWell)
  {
    let color: NSColor = sender.color
    self.mutateBackground(actionName: NSLocalizedString("Change Background Gradient Color", comment: "")) { project in
      project.backgroundRadialGradientFromColor = color
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setBackgroundRadialGradientToColor(_ sender: NSColorWell)
  {
    let color: NSColor = sender.color
    self.mutateBackground(actionName: NSLocalizedString("Change Background Gradient Color", comment: "")) { project in
      project.backgroundRadialGradientToColor = color
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setBackgroundRadialGradientRoundness(_ sender: NSSlider)
  {
    let roundness: Double = sender.doubleValue
    self.mutateBackground(actionName: NSLocalizedString("Change Background Gradient Roundness", comment: ""), isSlider: true) { project in
      project.backgroundRadialGradientRoundness = roundness
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setBackgroundRadialGradientRoundnessText(_ sender: NSTextField)
  {
    if let crystals: ProjectStructureNode = self.representedObject as? ProjectStructureNode
    {
      if sender.doubleValue >= 0.0 && sender.doubleValue < 4.0
      {
        let roundness: Double = max(sender.doubleValue, 0.0001)
        self.mutateBackground(actionName: NSLocalizedString("Change Background Gradient Roundness", comment: "")) { project in
          project.backgroundRadialGradientRoundness = roundness
        }
      }
      else
      {
        sender.doubleValue = crystals.backgroundRadialGradientRoundness
      }
    }
  }
  
  @IBAction func setBackgroundImage(_ sender: NSButton)
  {
    if let crystals: ProjectStructureNode = self.representedObject as? ProjectStructureNode
    {
      let openPanel: NSOpenPanel = NSOpenPanel()
      openPanel.canChooseDirectories = false
      openPanel.allowsMultipleSelection = false
      openPanel.canChooseFiles = true
      openPanel.allowedFileTypes = NSImage.imageTypes
      openPanel.isReleasedWhenClosed = true
      
      openPanel.begin { [weak self, weak crystals, weak sender] (result) -> Void in
        guard let self = self, let crystals = crystals else { return }
        if result == NSApplication.ModalResponse.OK
        {
          if let url = openPanel.url,
             let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil),
             let image = CGImageSourceCreateImageAtIndex(imageSource, 0, nil)
          {
            let before: BackgroundStateSnapshot = BackgroundStateSnapshot(project: crystals)
            crystals.renderBackgroundImage = image
            crystals.renderBackgroundType = .image
            let after: BackgroundStateSnapshot = BackgroundStateSnapshot(project: crystals)
            before.apply(to: crystals)
            self.applyBackgroundSnapshot(after, to: crystals, actionName: NSLocalizedString("Change Background Image", comment: ""))

            if (self.representedObject as? ProjectStructureNode) === crystals
            {
              sender?.image = NSImage(cgImage: image, size: NSSize(width: 128.0, height: 128.0))
              self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
            }
          }
          else
          {
            LogQueue.shared.error(destination: self.windowController, message: "Unable to use selected picture as background")
          }
        }
      }
    }
  }
  
  @IBAction func clearBackgroundImage(_ sender: NSButton)
  {
    self.mutateBackground(actionName: NSLocalizedString("Clear Background Image", comment: "")) { project in
      project.renderBackgroundImage = nil
      project.renderBackgroundType = .color
    }
  }
  
  // MARK: Raytracing actions
  // =====================================================================

  @IBAction func setInteractiveRayTracing(_ sender: NSButton)
  {
    RKRenderSettings.shared.interactiveRenderMode = (sender.state == NSControl.StateValue.on) ? RKRenderMode.rayTracing : RKRenderMode.rasterization
    self.updateOutlineView(identifiers: [self.cameraRaytracingCell])
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  @IBAction func setInteractiveSampleCount(_ sender: NSTextField)
  {
    RKRenderSettings.shared.interactiveSampleCount = sender.integerValue
    sender.integerValue = RKRenderSettings.shared.interactiveSampleCount
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  @IBAction func setInteractiveRotatingSampleCount(_ sender: NSTextField)
  {
    RKRenderSettings.shared.interactiveRotatingSampleCount = sender.integerValue
    sender.integerValue = RKRenderSettings.shared.interactiveRotatingSampleCount
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  @IBAction func setInteractiveMaximumBounces(_ sender: NSTextField)
  {
    RKRenderSettings.shared.interactiveMaximumBounces = sender.integerValue
    sender.integerValue = RKRenderSettings.shared.interactiveMaximumBounces
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  @IBAction func setInteractiveShadows(_ sender: NSButton)
  {
    RKRenderSettings.shared.interactiveShadows = (sender.state == NSControl.StateValue.on)
    self.windowController?.detailTabViewController?.renderViewController?.redraw()
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  // MARK: Picture actions
  // =====================================================================
  
  @objc func updateAspectRatioView()
  {
    self.updateOutlineView(identifiers: [self.cameraPictureCell])
  }
  
  @IBAction func setPictureRayTracing(_ sender: NSButton)
  {
    let enabled: Bool = (sender.state == NSControl.StateValue.on)
    self.mutateExportSettings(actionName: NSLocalizedString("Toggle Picture Ray Tracing", comment: ""), refreshCells: [self.cameraPictureRayTracingCell]) { project in
      project.renderPictureRayTracing = enabled
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  @IBAction func setPictureSampleCount(_ sender: NSTextField)
  {
    let value: Int = sender.integerValue
    self.mutateExportSettings(actionName: NSLocalizedString("Change Picture Sample Count", comment: ""), refreshCells: [self.cameraPictureRayTracingCell]) { project in
      project.renderPictureSampleCount = value
      sender.integerValue = project.picturePathTracerSettings.sampleCount
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  @IBAction func setPictureMaximumBounces(_ sender: NSTextField)
  {
    let value: Int = sender.integerValue
    self.mutateExportSettings(actionName: NSLocalizedString("Change Picture Maximum Bounces", comment: ""), refreshCells: [self.cameraPictureRayTracingCell]) { project in
      project.renderPictureMaximumBounces = value
      sender.integerValue = project.picturePathTracerSettings.maximumBounces
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  // MARK: Light actions
  // =====================================================================

  @IBAction func setLightStyle(_ sender: NSPopUpButton)
  {
    guard let style: RKLightStyle = RKLightStyle.presets.first(where: { $0.displayName == sender.titleOfSelectedItem }) else
    {
      self.updateOutlineView(identifiers: [self.cameraLightStyleCell])
      return
    }
    self.mutateLighting(
      actionName: NSLocalizedString("Change Light Style", comment: ""),
      refreshCells: [self.cameraLightStyleCell] + self.cameraLightCells + [self.cameraLightsCell],
      updateLights: true,
      updateStructures: true) { project in
        project.setLightStyle(style)
      }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  @IBAction func toggleLight(_ sender: NSButton)
  {
    self.updateLight(forTag: sender.tag, actionName: NSLocalizedString("Toggle Light", comment: ""), isSlider: false)
    {
      $0.isEnabled = (sender.state == NSControl.StateValue.on)
    }
  }

  @IBAction func setLightType(_ sender: NSPopUpButton)
  {
    guard let type: RKLightType = RKLightType(rawValue: sender.indexOfSelectedItem) else { return }
    self.updateLight(forTag: sender.tag, actionName: NSLocalizedString("Change Light Type", comment: ""), isSlider: false)
    {
      $0.type = type
    }
  }

  private func updateLight(forTag tag: Int, actionName: String, isSlider: Bool, _ change: (inout RKRenderLight) -> ())
  {
    let index: Int = tag / 100
    guard let project: ProjectStructureNode = self.representedObject as? ProjectStructureNode,
          index >= 0, index < project.renderLights.count, index < self.cameraLightCells.count else { return }

    self.mutateLighting(
      actionName: actionName,
      refreshCells: [self.cameraLightCells[index], self.cameraLightStyleCell],
      updateLights: true,
      updateStructures: false,
      isSlider: isSlider) { project in
        change(&project.renderLights[index])
        project.recheckLightStyle()
      }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  // MARK: Scene ambient actions
  // =====================================================================

  @IBAction func changeSceneAmbientIntensityTextField(_ sender: NSTextField)
  {
    self.applySceneAmbient(intensity: sender.doubleValue, color: nil, isSlider: false)
  }

  @IBAction func changeSceneAmbientIntensitySlider(_ sender: NSSlider)
  {
    self.applySceneAmbient(intensity: sender.doubleValue, color: nil, isSlider: true)
  }

  @IBAction func changeSceneAmbientColor(_ sender: NSColorWell)
  {
    self.applySceneAmbient(intensity: nil, color: sender.color, isSlider: false)
  }

  private func applySceneAmbient(intensity: Double?, color: NSColor?, isSlider: Bool)
  {
    self.mutateLighting(
      actionName: NSLocalizedString("Change Scene Ambient Light", comment: ""),
      refreshCells: [self.cameraLightsCell, self.cameraLightStyleCell],
      updateLights: true,
      updateStructures: false,
      isSlider: isSlider) { project in
        if let intensity: Double = intensity
        {
          project.renderSceneAmbientIntensity = min(max(intensity, 0.0), 1.0)
        }
        if let color: NSColor = color
        {
          project.renderSceneAmbientColor = color
        }
        project.recheckLightStyle()
      }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  // MARK: Ambient occlusion actions
  // =====================================================================

  @IBAction func changeAmbientOcclusionStrengthTextField(_ sender: NSTextField)
  {
    self.applyAmbientOcclusionStrength(sender.doubleValue, isSlider: false)
  }

  @IBAction func changeAmbientOcclusionStrengthSlider(_ sender: NSSlider)
  {
    self.applyAmbientOcclusionStrength(sender.doubleValue, isSlider: true)
  }

  @IBAction func toggleShadows(_ sender: NSButton)
  {
    let enabled: Bool = (sender.state == NSControl.StateValue.on)
    self.mutateLighting(
      actionName: NSLocalizedString("Toggle Shadows", comment: ""),
      refreshCells: [self.cameraLightsCell],
      updateLights: false,
      updateStructures: false) { project in
        project.renderShadows = enabled
      }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  private func applyAmbientOcclusionStrength(_ strength: Double, isSlider: Bool)
  {
    self.mutateLighting(
      actionName: NSLocalizedString("Change Ambient Occlusion Strength", comment: ""),
      refreshCells: [self.cameraLightsCell, self.cameraLightStyleCell],
      updateLights: false,
      updateStructures: true,
      isSlider: isSlider) { project in
        project.renderAmbientOcclusionStrength = min(max(strength, 0.0), 1.0)
        project.recheckLightStyle()
      }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }

  @IBAction func setPictureEditDimensions(_ sender: NSButtonCell)
  {
    let dimensions: ProjectStructureNode.Dimensions
    switch sender.tag
    {
    case 1: dimensions = .physical
    case 2: dimensions = .pixels
    default: return
    }
    self.mutateExportSettings(actionName: NSLocalizedString("Change Picture Dimensions Mode", comment: ""), refreshCells: [self.cameraPictureCell, self.cameraPictureDimensionsCell]) { project in
      project.imageDimensions = dimensions
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setPictureUnits(_ sender: NSButtonCell)
  {
    let units: ProjectStructureNode.Units
    switch sender.tag
    {
    case 3: units = .inch
    case 4: units = .cm
    default: return
    }
    self.mutateExportSettings(actionName: NSLocalizedString("Change Picture Units", comment: ""), refreshCells: [self.cameraPictureCell, self.cameraPictureDimensionsCell]) { project in
      project.imageUnits = units
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setPicturePhysicalSizeX(_ sender: NSTextField)
  {
    if let crystals: ProjectStructureNode = self.representedObject as? ProjectStructureNode
    {
      if sender.doubleValue.isFinite && sender.doubleValue > 0.0
      {
        let inputValue: Double = sender.doubleValue
        self.mutateExportSettings(actionName: NSLocalizedString("Change Picture Physical Size", comment: ""), refreshCells: [self.cameraPictureCell]) { project in
          switch project.imageUnits
          {
          case .inch:
            project.renderImagePhysicalSizeInInches = inputValue
          case .cm:
            project.renderImagePhysicalSizeInInches = inputValue / 2.54
          }
          project.renderImageNumberOfPixels = max(1, Int(rint(project.ImageDotsPerInchValue * Double(project.renderImagePhysicalSizeInInches))))
        }
      }
      else
      {
        switch crystals.imageUnits
        {
        case .inch:
          sender.doubleValue = Double(crystals.renderImagePhysicalSizeInInches)
        case .cm:
          sender.doubleValue = Double(2.54 * crystals.renderImagePhysicalSizeInInches)
        }
        self.updateOutlineView(identifiers: [self.cameraPictureCell])
      }
    }
  }
  
  @IBAction func setPictureNumberOfPixelsX(_ sender: NSTextField)
  {
    if let crystals: ProjectStructureNode = self.representedObject as? ProjectStructureNode
    {
      if sender.doubleValue.isFinite && sender.doubleValue >= 1.0
      {
        let pixels: Int = Int(rint(sender.doubleValue))
        self.mutateExportSettings(actionName: NSLocalizedString("Change Picture Pixel Width", comment: ""), refreshCells: [self.cameraPictureCell]) { project in
          project.renderImageNumberOfPixels = pixels
          project.renderImagePhysicalSizeInInches = Double(project.renderImageNumberOfPixels) / Double(project.ImageDotsPerInchValue)
        }
      }
      else
      {
        sender.doubleValue = Double(crystals.renderImageNumberOfPixels)
        self.updateOutlineView(identifiers: [self.cameraPictureCell])
      }
    }
  }
  
  @IBAction func changeDPI(_ sender: NSPopUpButton)
  {
    guard let imageDPI = ProjectStructureNode.DPI(rawValue: sender.indexOfSelectedItem) else { return }
    self.mutateExportSettings(actionName: NSLocalizedString("Change Picture DPI", comment: ""), refreshCells: [self.cameraPictureCell]) { project in
      project.imageDPI = imageDPI
      switch project.imageDimensions
      {
      case .physical:
        project.renderImageNumberOfPixels = max(1, Int(rint(project.ImageDotsPerInchValue * Double(project.renderImagePhysicalSizeInInches))))
      case .pixels:
        project.renderImagePhysicalSizeInInches = Double(project.renderImageNumberOfPixels) / Double(project.ImageDotsPerInchValue)
      }
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func changeOfflineImageQuality(_ sender: NSPopUpButton)
  {
    guard let renderImageQuality = RKImageQuality(rawValue: sender.indexOfSelectedItem) else { return }
    self.mutateExportSettings(actionName: NSLocalizedString("Change Picture Quality", comment: ""), refreshCells: [self.cameraPictureCell]) { project in
      project.renderImageQuality = renderImageQuality
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func makePicture(_ sender: NSButtonCell)
  {
    self.windowController?.detailTabViewController?.renderViewController?.makePicture()
  }
  
  // MARK: Movie actions
  // =====================================================================

  private func startMovieTimer(fps: Int)
  {
    self.stopMovieTimer()
    let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.main)
    let timeInterval: Double = 1.0 / Double(max(1, fps))
    timer.schedule(wallDeadline: DispatchWallTime.now() + timeInterval, repeating: timeInterval)
    timer.setEventHandler(handler: { [weak self] in
      self?.increaseCurrentFrame()
      self?.updateCameraMovieCell()
    })
    self.movieTimer = timer
    self.windowController?.isPlayingMovie = true
    timer.resume()
  }

  private func stopMovieTimer()
  {
    self.movieTimer?.setEventHandler(handler: nil)
    self.movieTimer?.cancel()
    self.movieTimer = nil
    self.windowController?.isPlayingMovie = false
  }
  
  @IBAction func setNumberOfFramesPerSeconds(_ sender: NSTextField)
  {
    if let project: ProjectStructureNode = self.representedObject as? ProjectStructureNode
    {
      if sender.integerValue > 0
      {
        let fps: Int = max(1, Int(rint(sender.doubleValue)))
        self.mutateExportSettings(actionName: NSLocalizedString("Change Frames Per Second", comment: ""), refreshCells: [self.cameraMovieCell]) { node in
          node.numberOfFramesPerSecond = fps
        }
      }
      else
      {
        sender.integerValue = project.numberOfFramesPerSecond
      }
    }
  }
  
  @IBAction func changeMovieType(_ sender: NSPopUpButton)
  {
    guard let movieType: ProjectStructureNode.MovieType = ProjectStructureNode.MovieType(rawValue: sender.indexOfSelectedItem) else { return }
    self.mutateExportSettings(actionName: NSLocalizedString("Change Movie Type", comment: ""), refreshCells: [self.cameraMovieCell]) { project in
      project.movieType = movieType
    }
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func makeMovie(_ sender: NSButtonCell)
  {
    self.windowController?.detailTabViewController?.renderViewController?.makeMovie()
  }
  
  @IBAction func changeMovieIndex(_ sender: NSSlider)
  {
    let newValue: Int = sender.integerValue
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
    self.windowController?.detailTabViewController?.renderViewController?.seekToMovieFrame(newValue, syncInspector: true)
  }
  
  func increaseCurrentFrame()
  {
    DispatchQueue.main.async(execute: { [weak self] in
      guard let self = self, self.movieTimer != nil,
            let project: ProjectStructureNode = self.representedObject as? ProjectStructureNode else { return }
      project.sceneList.advanceAllMovieFrames()
      self.windowController?.detailTabViewController?.renderViewController?.reloadMovieFrame()
      self.windowController?.detailTabViewController?.renderViewController?.redraw()
    })
  }
  
  @objc func updateCameraMovieCell()
  {
    self.updateOutlineView(identifiers: [self.cameraMovieCell])
  }

  func updateMoviePlaybackControls(frameIndex: Int, frameCount: Int, direction: MoviePlaybackDirection, mode: MoviePlaybackMode, fps: Int)
  {
    self.moviePlayerPanelView?.delegate = self.windowController?.detailTabViewController?.renderViewController
    self.moviePlayerPanelView?.update(frameIndex: frameIndex, frameCount: frameCount, direction: direction, mode: mode, fps: fps)
  }
  
  @IBAction func startMovieMove(_ sender: NSButtonCell)
  {
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
    self.stopMovieTimer()
    self.windowController?.detailTabViewController?.renderViewController?.setMoviePlaying(sender.state == .on)
    self.updateCameraMovieCell()
  }
  
  @IBAction func setMovieToBeginning(sender: NSButtonCell)
  {
    self.windowController?.detailTabViewController?.renderViewController?.jumpToFirstMovieFrame()
    updateCameraMovieCell()
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
  
  @IBAction func setMovieToEnd(_ sender: NSButtonCell)
  {
    self.windowController?.detailTabViewController?.renderViewController?.jumpToLastMovieFrame()
    updateCameraMovieCell()
    self.windowController?.window?.makeFirstResponder(self.cameraOutlineView)
  }
}
