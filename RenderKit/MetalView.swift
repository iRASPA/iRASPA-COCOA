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
import MetalKit
import MathKit
import SimulationKit
import simd


public class MetalView: MTKView
{
  var edrSupport: CGFloat = 1.0
  weak var renderCameraSource: RKRenderCameraSource?
  var renderQuality: RKRenderQuality = .high
  var onCycleRibbonAODebugMode: (() -> Void)? = nil
  #if os(macOS)
  /// When non-nil and returning true for a plain left-click, `MetalView` skips camera trackball
  /// rotation so superviews/controllers (e.g. the 3D Transform Gizmo) can handle the drag exclusively.
  public var shouldInterceptLeftMouseDown: ((CGPoint, NSEvent) -> Bool)? = nil
  #endif
  #if os(iOS)
  public var onTapPoint: ((CGPoint) -> Void)? = nil
  #endif
  #if os(macOS)
  private var ribbonDebugOverlay: NSTextField? = nil
  #endif
  
  #if os(macOS)
  func updateRibbonDebugOverlay(text: String?, visible: Bool)
  {
    if ribbonDebugOverlay == nil
    {
      let field: NSTextField = NSTextField(labelWithString: "")
      field.isBezeled = false
      field.isEditable = false
      field.drawsBackground = true
      field.backgroundColor = NSColor.white.withAlphaComponent(0.85)
      field.font = NSFont.monospacedSystemFont(ofSize: 11.0, weight: .regular)
      field.translatesAutoresizingMaskIntoConstraints = false
      addSubview(field)
      NSLayoutConstraint.activate([
        field.topAnchor.constraint(equalTo: topAnchor, constant: 4.0),
        field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4.0),
        field.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4.0)
      ])
      ribbonDebugOverlay = field
    }
    ribbonDebugOverlay?.stringValue = text ?? ""
    ribbonDebugOverlay?.isHidden = !visible
  }
  #endif
  
  var trackball: RKTrackBall = RKTrackBall()
  var startPoint: CGPoint? = CGPoint()
  var panStartPoint: CGPoint? = CGPoint()
  
  enum Tracking
  {
    case none
    case panning
    case trucking
    case addToSelection
    case newSelection
    case draggedAddToSelection
    case draggedNewSelection
    case backgroundClick
    case measurement
    case translateSelection
    case other
  }
  
  var tracking: Tracking = .none

  #if os(macOS)
  private static let clickDragThresholdSquared: CGFloat = 8.0 * 8.0

  private func isClick(notDragFrom start: CGPoint, to end: CGPoint) -> Bool
  {
    let dx: CGFloat = end.x - start.x
    let dy: CGFloat = end.y - start.y
    return dx * dx + dy * dy <= Self.clickDragThresholdSquared
  }
  #endif
 
  /// Opts the layer into extended dynamic range. Without this the compositor clips at standard white
  /// whatever the drawable is able to hold, which is why an XDR display shows nothing extra until it
  /// is asked for. It only grants permission: how much headroom the display can actually deliver
  /// varies from frame to frame with its brightness and preset, so that figure is read per frame and
  /// carried in the frame uniforms instead of being decided here.
  func configureExtendedDynamicRange()
  {
    guard let metalLayer: CAMetalLayer = self.layer as? CAMetalLayer else {return}
    
    #if os(macOS)
    metalLayer.wantsExtendedDynamicRangeContent = true
    // set through the view rather than straight onto the layer, MTKView owning the colour space on
    // this platform and reapplying its own over anything written behind its back
    self.colorspace = RKMetal.extendedDynamicRangeColorSpace
    #else
    if #available(iOS 16.0, *)
    {
      metalLayer.wantsExtendedDynamicRangeContent = true
      metalLayer.colorspace = RKMetal.extendedDynamicRangeColorSpace
    }
    #endif
  }
 
  #if os(macOS)
  // the MetalView is initialized from the XIB file
  required init(coder: NSCoder)
  {
    super.init(coder: coder)

    self.isPaused = true
    self.enableSetNeedsDisplay = true
    self.autoResizeDrawable = true
    self.autoresizesSubviews = true
    
    self.colorPixelFormat = RKMetal.extendedDynamicRangePixelFormat
    self.depthStencilPixelFormat = MTLPixelFormat.invalid

    self.framebufferOnly = true
    self.clearColor = MTLClearColorMake(1.0, 1.0, 1.0, 1)
    
    configureExtendedDynamicRange()
    
    NotificationCenter.default.addObserver(self, selector: #selector(screenParametersDidChange), name: NSApplication.didChangeScreenParametersNotification, object: NSApplication.shared)
  }
  
  deinit
  {
    NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: NSApplication.shared)
    NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeScreenNotification, object: nil)
  }
  
  // The screen under the window decides how much brightness headroom there is, and two separate
  // notifications between them cover the ways that can change: the application-level one fires when
  // a display itself changes (connected, disconnected, resolution or reference mode), but stays
  // silent when the window is dragged from one display to another — that is the window-level one,
  // which can only be subscribed to once there is a window.
  public override func viewDidMoveToWindow()
  {
    super.viewDidMoveToWindow()
    
    NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeScreenNotification, object: nil)
    if let window: NSWindow = self.window
    {
      NotificationCenter.default.addObserver(self, selector: #selector(screenParametersDidChange), name: NSWindow.didChangeScreenNotification, object: window)
    }
    updateExtendedDynamicRangeForCurrentScreen()
  }
  
  @objc func screenParametersDidChange(notification: NSNotification)
  {
    updateExtendedDynamicRangeForCurrentScreen()
  }
  
  func updateExtendedDynamicRangeForCurrentScreen()
  {
    if #available(macOS 10.15, *)
    {
      self.edrSupport = self.window?.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1.0
    }
    else
    {
      // Fallback on earlier versions
      self.edrSupport = 1.0
    }
    
    configureExtendedDynamicRange()
    
    // the view is paused and draws only when asked; the frame uniforms read the screen's current
    // headroom while drawing, so a single redraw is all it takes to take on the new screen's look
    self.layer?.setNeedsDisplay()
  }
  #else
  public override init(frame frameRect: CGRect, device: MTLDevice?)
  {
    super.init(frame: frameRect, device: device)
    configureMetal()
    addCameraGestures()
  }
  
  public required init(coder: NSCoder)
  {
    super.init(coder: coder)
    configureMetal()
    addCameraGestures()
  }
  
  private func configureMetal()
  {
    self.isPaused = false
    self.enableSetNeedsDisplay = false
    self.autoResizeDrawable = true
    self.autoresizesSubviews = true
    self.colorPixelFormat = RKMetal.extendedDynamicRangePixelFormat
    self.depthStencilPixelFormat = MTLPixelFormat.invalid
    self.framebufferOnly = true
    self.clearColor = MTLClearColorMake(1.0, 1.0, 1.0, 1)
    self.isMultipleTouchEnabled = true
    configureExtendedDynamicRange()
  }
  
  private func addCameraGestures()
  {
    let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
    pan.maximumNumberOfTouches = 1
    addGestureRecognizer(pan)
    let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
    addGestureRecognizer(pinch)
    let twoFinger = UIPanGestureRecognizer(target: self, action: #selector(handleTwoFingerPan(_:)))
    twoFinger.minimumNumberOfTouches = 2
    twoFinger.maximumNumberOfTouches = 2
    addGestureRecognizer(twoFinger)
    let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
    addGestureRecognizer(tap)
  }
  
  @objc private func handlePan(_ gesture: UIPanGestureRecognizer)
  {
    let location = trackballPoint(from: gesture.location(in: self))
    switch gesture.state
    {
    case .began:
      startPoint = location
      self.renderCameraSource?.renderCamera?.trackBallRotation = simd_quatd(ix: 0.0, iy: 0.0, iz: 0.0, r: 1.0)
      trackball.start(x: location.x, y: location.y, originX: 0.0, originY: 0.0, width: self.bounds.size.width, height: self.bounds.size.height)
      tracking = .other
      self.renderQuality = RKRenderQuality.medium
    case .changed:
      if startPoint != nil
      {
        self.renderCameraSource?.renderCamera?.trackBallRotation = trackball.rollToTrackball(x: location.x, y: location.y)
        self.setNeedsDisplay()
      }
    case .ended, .cancelled:
      if startPoint != nil
      {
        self.renderCameraSource?.renderCamera?.trackBallRotation = trackball.rollToTrackball(x: location.x, y: location.y)
        if let trackBallRotation = self.renderCameraSource?.renderCamera?.trackBallRotation,
           let worldRotation = self.renderCameraSource?.renderCamera?.worldRotation
        {
          self.renderCameraSource?.renderCamera?.worldRotation = simd_normalize(simd_mul(trackBallRotation, worldRotation))
        }
      }
      self.renderCameraSource?.renderCamera?.trackBallRotation = simd_quatd(ix: 0.0, iy: 0.0, iz: 0.0, r: 1.0)
      startPoint = nil
      tracking = .none
      self.renderQuality = RKRenderQuality.high
      self.setNeedsDisplay()
    default:
      break
    }
  }

  private func trackballPoint(from location: CGPoint) -> CGPoint
  {
    return CGPoint(x: location.x, y: bounds.height - location.y)
  }
  
  @objc private func handleTwoFingerPan(_ gesture: UIPanGestureRecognizer)
  {
    let location = trackballPoint(from: gesture.location(in: self))
    switch gesture.state
    {
    case .began:
      panStartPoint = location
    case .changed:
      if let panStartPoint = panStartPoint,
         let distance = self.renderCameraSource?.renderCamera?.distance
      {
        let panX = Double(panStartPoint.x - location.x) * distance.z / 1500.0
        let panY = Double(panStartPoint.y - location.y) * distance.z / 1500.0
        self.renderCameraSource?.renderCamera?.pan(x: panX, y: panY)
      }
      panStartPoint = location
      self.setNeedsDisplay()
    default:
      panStartPoint = nil
    }
  }
  
  @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer)
  {
    if gesture.state == .changed
    {
      let delta = Double((gesture.scale - 1.0) * 8.0)
      self.renderCameraSource?.renderCamera?.increaseDistance(delta)
      gesture.scale = 1.0
      self.setNeedsDisplay()
    }
  }
  
  @objc private func handleTap(_ gesture: UITapGestureRecognizer)
  {
    onTapPoint?(gesture.location(in: self))
    self.setNeedsDisplay()
  }
  #endif
  
  
  #if os(macOS)
  // MARK: Mouse control
  // =====================================================================
   
  
  override public func rightMouseDown(with event: NSEvent)
  {
    startPoint = nil
    panStartPoint = self.convert(event.locationInWindow, from: nil)

    if event.modifierFlags.contains(.option)
    {
      tracking = .panning
    }
    else
    if event.modifierFlags.contains(.command)
    {
      tracking = .trucking
    }
    else
    {
      // else pass on for context-menu
      super.rightMouseDown(with: event)
    }
  }
   
   
  override public func mouseDown(with theEvent: NSEvent)
  {
    window?.makeFirstResponder(self)
     
    self.renderCameraSource?.renderCamera?.trackBallRotation = simd_quatd(ix: 0.0, iy: 0.0, iz: 0.0, r: 1.0)
     
    startPoint = self.convert(theEvent.locationInWindow, from: nil)
    
    let modifiers: NSEvent.ModifierFlags = theEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
    if modifiers.contains(NSEvent.ModifierFlags.shift)
    {
      tracking = .newSelection
    }
    else if modifiers.contains(NSEvent.ModifierFlags.command) &&
            !modifiers.contains(NSEvent.ModifierFlags.option)
    {
      tracking = .addToSelection
    }
    else if modifiers.contains(NSEvent.ModifierFlags.option) &&
            modifiers.contains(NSEvent.ModifierFlags.command)
    {
      tracking = .translateSelection
    }
    else if modifiers.contains(NSEvent.ModifierFlags.option) &&
            !modifiers.contains(NSEvent.ModifierFlags.command)
    {
      tracking = .measurement
      trackball.start(x: startPoint!.x, y: startPoint!.y, originX: 0.0, originY: 0.0, width: self.bounds.size.width, height: self.bounds.size.height)
    }
    else if let intercept = shouldInterceptLeftMouseDown, intercept(startPoint!, theEvent)
    {
      tracking = .none
    }
    else
    {
      tracking = .backgroundClick
      trackball.start(x: startPoint!.x, y: startPoint!.y, originX: 0.0, originY: 0.0, width: self.bounds.size.width, height: self.bounds.size.height)
    }
     
    super.mouseDown(with: theEvent)
  }
   
  override public func rightMouseDragged(with event: NSEvent)
  {
    switch(tracking)
    {
    case .panning:
      let location: CGPoint  = self.convert(event.locationInWindow, from: nil)
      if let panStartPoint = panStartPoint,
         let distance: SIMD3<Double> = self.renderCameraSource?.renderCamera?.distance
      {
        let panX: Double = Double(panStartPoint.x - location.x) * distance.z / 1500.0
        let panY: Double = Double(panStartPoint.y - location.y) * distance.z / 1500.0
         
        self.renderCameraSource?.renderCamera?.pan(x: panX, y: panY)
      }
      panStartPoint = location
       
      self.layer?.setNeedsDisplay()
    case .trucking:
      let location: CGPoint  = self.convert(event.locationInWindow, from: nil)
      if let panStartPoint = panStartPoint,
         let distance: SIMD3<Double> = self.renderCameraSource?.renderCamera?.distance
      {
        let panX: Double = Double(panStartPoint.x - location.x) * distance.z / 1500.0
        let panY: Double = Double(panStartPoint.y - location.y) * distance.z / 1500.0
         
        self.renderCameraSource?.renderCamera?.truck(x: panX, y: panY)
      }
      panStartPoint = location
       
      self.layer?.setNeedsDisplay()
    default:
      break
    }
    super.rightMouseDragged(with: event)
  }
   
  override public func mouseDragged(with theEvent: NSEvent)
  {
    let location: CGPoint  = self.convert(theEvent.locationInWindow, from: nil)
     
    switch(tracking)
    {
    case .newSelection:
      if let start = startPoint, !isClick(notDragFrom: start, to: location)
      {
        tracking = .draggedNewSelection
      }
    case .addToSelection:
      if let start = startPoint, !isClick(notDragFrom: start, to: location)
      {
        tracking = .draggedAddToSelection
      }
    case .draggedNewSelection:
      tracking = .draggedNewSelection
    case .draggedAddToSelection:
      tracking = .draggedAddToSelection
    case .translateSelection:
      self.renderQuality = RKRenderQuality.medium
    case .measurement:
      break
    case .backgroundClick:
      if let start = startPoint, !isClick(notDragFrom: start, to: location)
      {
        autoRotationTimer?.cancel()
        tracking = .other
        self.renderQuality = RKRenderQuality.medium
        // restart the trackball where the drag threshold is crossed, so the rotation starts from zero instead of jumping
        trackball.start(x: location.x, y: location.y, originX: 0.0, originY: 0.0, width: self.bounds.size.width, height: self.bounds.size.height)
      }
    case .other:
      self.renderQuality = RKRenderQuality.medium
      if let _ = startPoint
      {
        self.renderCameraSource?.renderCamera?.trackBallRotation = trackball.rollToTrackball(x: location.x, y: location.y)
      }
      self.layer?.setNeedsDisplay()
    case .none, .panning, .trucking:
      break
    }
    super.mouseDragged(with: theEvent)
  }
  
  override public func mouseUp(with theEvent: NSEvent)
  {
    let location: CGPoint  = self.convert(theEvent.locationInWindow, from: nil)
    let needsRedraw: Bool
    
    switch(tracking)
    {
    case .backgroundClick:
      autoRotationTimer?.cancel()
      needsRedraw = (self.renderQuality != RKRenderQuality.high)
    case .other:
      if let _ = startPoint
      {
        self.renderCameraSource?.renderCamera?.trackBallRotation = trackball.rollToTrackball(x: location.x, y: location.y)
        
        if let trackBallRotation = self.renderCameraSource?.renderCamera?.trackBallRotation,
           let worldRotation = self.renderCameraSource?.renderCamera?.worldRotation
        {
          self.renderCameraSource?.renderCamera?.worldRotation = simd_normalize(simd_mul(trackBallRotation, worldRotation))
        }
      }
      self.renderCameraSource?.renderCamera?.trackBallRotation = simd_quatd(ix: 0.0, iy: 0.0, iz: 0.0, r: 1.0)
      needsRedraw = true
    default:
      needsRedraw = (self.renderQuality != RKRenderQuality.high)
    }
    
    startPoint = nil
    panStartPoint = nil
    tracking = .none
    self.renderQuality = RKRenderQuality.high
    
    if needsRedraw
    {
      self.layer?.setNeedsDisplay()
    }
    super.mouseUp(with: theEvent)
  }
  
  var timer: DispatchSourceTimer?
  var timerLastStamp: UInt64 = 0
  var timerRunning: Bool = false
  
  let timerQueue = DispatchQueue(label: "nl.darkwing.metalview.timer", attributes: .concurrent)
  
  private func startTimer()
  {
    timer?.cancel()        // cancel previous timer if any
    
    timer = DispatchSource.makeTimerSource(queue: timerQueue)
    
    timer?.schedule(deadline: .now(), repeating: .milliseconds(500), leeway: .milliseconds(10))
    
    timer?.setEventHandler { [weak self] in
      DispatchQueue.main.async(execute: {
        
        if let strongSelf = self
        {
          let stamp: UInt64  = mach_absolute_time()
        
          if ((stamp - strongSelf.timerLastStamp) > 5 * NSEC_PER_SEC/10)
          {
            // wheel did end scroll
            if (strongSelf.timerRunning)
            {
              strongSelf.timer?.cancel()
              strongSelf.timer=nil
              strongSelf.renderQuality = RKRenderQuality.high
              strongSelf.timerRunning = false
            }
        
            // if not rotating already, then update display
            if strongSelf.tracking != .other
            {
              strongSelf.renderQuality = RKRenderQuality.high
              strongSelf.layer?.setNeedsDisplay()
            }
          }
        }
      })
    }
    
    timer?.resume()
  }
  
  private func stopTimer()
  {
    timer?.cancel()
    timer = nil
  }
  
  override public func scrollWheel(with theEvent: NSEvent)
  {
    let phase: NSEvent.Phase  = theEvent.phase
    
    timerLastStamp = mach_absolute_time()
    
    if (!timerRunning)
    {
      self.startTimer()
      
      timerRunning = true
      self.renderQuality = RKRenderQuality.medium
    }
    
    if (phase == NSEvent.Phase.began)
    {
      self.renderQuality = RKRenderQuality.medium
    }
    
    let wheelDelta: Double = Double(theEvent.deltaX + theEvent.deltaY + theEvent.deltaZ)
    
    self.renderCameraSource?.renderCamera?.increaseDistance(wheelDelta)
    
    // Bug: quits while the mouse events are still coming through
    //if (phase == NSEvent.Phase.ended || phase == NSEvent.Phase.cancelled)
    //{
    //  self.renderQuality = RKRenderQuality.high
    //  self.stopTimer()
    //}
    
    self.layer?.setNeedsDisplay()
    super.scrollWheel(with: theEvent)
  }
  
  public override func keyDown(with theEvent: NSEvent)
  {
    if theEvent.modifierFlags.contains(.option),
       theEvent.charactersIgnoringModifiers?.lowercased() == "d"
    {
      onCycleRibbonAODebugMode?()
      return
    }

    let flags: NSEvent.ModifierFlags = theEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
    if flags.isEmpty,
       let ch: String = theEvent.charactersIgnoringModifiers?.lowercased(),
       (ch == "r" || ch == "t")
    {
      super.keyDown(with: theEvent)
      return
    }
    
    self.interpretKeyEvents([theEvent])

    super.keyDown(with: theEvent)
  }
  #endif
  
  let autoRotationTimerQueue = DispatchQueue(label: "nl.darkwing.timer.autorotation", attributes: .concurrent)
  var autoRotationTimer: DispatchSourceTimer?
  
  private func cameraDidChange()
  {
    #if os(macOS)
    let notification: Notification = Notification(name: Notification.Name(CameraNotificationStrings.didChangeNotification), object: self.window?.windowController)
    #else
    let notification: Notification = Notification(name: Notification.Name(CameraNotificationStrings.didChangeNotification), object: self)
    #endif
    NotificationQueue(notificationCenter: NotificationCenter.default).enqueue(notification, postingStyle: NotificationQueue.PostingStyle.whenIdle)
  }
  
  #if os(macOS)
  public override func cancelOperation(_ sender: Any?)
  {
    // cancel previous timer if any
    autoRotationTimer?.cancel()
  }
  
  // shift-option-up
  public override func moveParagraphBackwardAndModifySelection(_ sender: Any?)
  {
    // cancel previous timer if any
    autoRotationTimer?.cancel()
    
    autoRotationTimer = DispatchSource.makeTimerSource(queue: autoRotationTimerQueue)
    
    autoRotationTimer?.schedule(deadline: .now(), repeating: .milliseconds(5), leeway: .milliseconds(10))
    
    autoRotationTimer?.setEventHandler { [weak self] in
      DispatchQueue.main.async(execute: {
        if let strongSelf = self
        {
          if let camera = strongSelf.renderCameraSource?.renderCamera
          {
            let theta: Double = -0.05 * Double.pi/180.0
            camera.rotateCameraAroundAxisX(angle: theta)
            
            strongSelf.renderQuality = RKRenderQuality.low
            strongSelf.layer?.setNeedsDisplay()
            strongSelf.cameraDidChange()
          }
        }
      })
    }
    
    autoRotationTimer?.resume()
  }
  
  // shift-option-down
  public override func moveParagraphForwardAndModifySelection(_ sender: Any?)
  {
    // cancel previous timer if any
    autoRotationTimer?.cancel()
    
    autoRotationTimer = DispatchSource.makeTimerSource(queue: autoRotationTimerQueue)
    
    autoRotationTimer?.schedule(deadline: .now(), repeating: .milliseconds(5), leeway: .milliseconds(10))
    
    autoRotationTimer?.setEventHandler { [weak self] in
      DispatchQueue.main.async(execute: {
        if let strongSelf = self
        {
          if let camera = strongSelf.renderCameraSource?.renderCamera
          {
            let theta: Double = 0.05 * Double.pi/180.0
            camera.rotateCameraAroundAxisX(angle: theta)
            
            strongSelf.renderQuality = RKRenderQuality.low
            strongSelf.layer?.setNeedsDisplay()
            strongSelf.cameraDidChange()
          }
        }
      })
    }
    
    autoRotationTimer?.resume()
  }
  
  // shift-option-left
  public override func moveWordLeftAndModifySelection(_ sender: Any?)
  {
    // cancel previous timer if any
    autoRotationTimer?.cancel()
    
    autoRotationTimer = DispatchSource.makeTimerSource(queue: autoRotationTimerQueue)
    
    autoRotationTimer?.schedule(deadline: .now(), repeating: .milliseconds(5), leeway: .milliseconds(10))
    
    autoRotationTimer?.setEventHandler { [weak self] in
      DispatchQueue.main.async(execute: {
        if let strongSelf = self
        {
          if let camera = strongSelf.renderCameraSource?.renderCamera
          {
            let theta: Double = -0.05 * Double.pi/180.0
            camera.rotateCameraAroundAxisY(angle: theta)
            
            strongSelf.renderQuality = RKRenderQuality.low
            strongSelf.layer?.setNeedsDisplay()
            strongSelf.cameraDidChange()
          }
        }
      })
    }
    
    autoRotationTimer?.resume()
  }
  
  // shift-option-right
  public override func moveWordRightAndModifySelection(_ sender: Any?)
  {
    // cancel previous timer if any
    autoRotationTimer?.cancel()
    
    autoRotationTimer = DispatchSource.makeTimerSource(queue: autoRotationTimerQueue)
    
    autoRotationTimer?.schedule(deadline: .now(), repeating: .milliseconds(5), leeway: .milliseconds(10))
    
    autoRotationTimer?.setEventHandler { [weak self] in
      DispatchQueue.main.async(execute: {
        if let strongSelf = self
        {
          if let camera = strongSelf.renderCameraSource?.renderCamera
          {
            let theta: Double = 0.05 * Double.pi/180.0
            camera.rotateCameraAroundAxisY(angle: theta)
            
            strongSelf.renderQuality = RKRenderQuality.low
            strongSelf.layer?.setNeedsDisplay()
            strongSelf.cameraDidChange()
          }
        }
      })
    }
    
    autoRotationTimer?.resume()
  }
  
  public override var isOpaque: Bool { return true }

  public override var acceptsFirstResponder: Bool { return true }
  public override func becomeFirstResponder() -> Bool
  {
    return true
  }
  
  public override func resignFirstResponder() -> Bool
  {
    return true
  }
  #endif
}
